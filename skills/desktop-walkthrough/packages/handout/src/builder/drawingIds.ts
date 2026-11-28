import { CSS_ATTRIBUTES, XLINK_NAMESPACE } from '../constants'
import type { HandoutPage } from '../contract'
import { cssUrls } from '../utils/cssLoads'
import { isDrawnDiagram } from '../utils/isDrawnDiagram'
import { percentDecode } from '../utils/percentDecode'

/** Attributes whose value is an id, or a list of ids separated by white space. */
const ID_LIST_ATTRIBUTES: ReadonlySet<string> = new Set([
  'aria-labelledby',
  'aria-describedby',
  'aria-controls',
  'aria-owns',
  'aria-details',
  'aria-flowto',
  'aria-activedescendant',
  'aria-errormessage',
])

/**
 * Give every id inside an SVG a page wrote a name of its own in the Handout (`p<page>-s<drawing>-<id>`),
 * and point the page's references at the new names: `url(#…)` in an attribute, `href="#…"`, and
 * the id lists of ARIA attributes.
 *
 * Why it exists: a Handout is one document holding every page, and an id is a name for the whole
 * document. Two drawings exported by the same tool both call their gradient `paint0`, and
 * `url(#paint0)` on page 3 would take page 1's colours. A diagram page.html drew is left alone:
 * mermaid names what it refers to after the diagram's own id. Called by {@link buildHandout} for
 * every page after it is sanitized.
 *
 * A reference leads where it led on the page alone. Inside a drawing, to the drawing's own part; to
 * an id the drawing does not hold, and from anywhere else on the page (another drawing that takes a
 * gradient from a shared one, a text that links to a part, a style that clips by one), to the first
 * part of the page with that id, as a browser reads it.
 *
 * @param page - The page the content belongs to (its number goes into the new names).
 * @param html - The page's sanitized content.
 * @param taken - The ids no part may be named after: those every page of the Handout holds as written
 *   ({@link idsOf}), since the pages share one document. The names given here are added to it, so
 *   one set serves every page of an export. Left out, only this page's ids count.
 * @returns The content with the ids inside its own drawings renamed, and the page's references to
 *   them with them; unchanged when it holds no such drawing, or none with an id.
 *
 * @example
 * ownDrawingIds(page3, '<svg><linearGradient id="paint0"/><rect fill="url(#paint0)"/></svg>')
 * // '<svg><linearGradient id="p3-s1-paint0"/><rect fill="url(#p3-s1-paint0)"/></svg>'
 */
export function ownDrawingIds(page: HandoutPage, html: string, taken: Set<string> = new Set()): string {
  const holder = document.createElement('template')
  holder.innerHTML = html
  // The page's own drawings: not one inside another (it is renamed with its outer one), and not a
  // diagram page.html drew
  const drawings = Array.from(holder.content.querySelectorAll('svg')).filter(
    (svg) => svg.parentElement?.closest('svg') == null && !isDrawnDiagram(svg),
  )
  if (drawings.length === 0) return html
  // The part each id leads to from anywhere on the page, as a browser reads a reference: the first
  // that has it. Read before any id changes
  const firstWithId = new Map<string, Element>()
  for (const part of Array.from(holder.content.querySelectorAll('[id]'))) {
    if (part.id !== '' && !firstWithId.has(part.id)) firstWithId.set(part.id, part)
  }
  // A new name is none of the ids a page holds as written (one can hold `p1-s1-paint0` itself), nor
  // one given already: this page's ids are among them whether or not the caller listed them
  for (const id of firstWithId.keys()) taken.add(id)
  // Every drawing's ids get their new names; `pageNames` keeps those the rest of the page reaches
  // too (the ids whose first part on the page is inside a drawing)
  const pageNames = new Map<string, string>()
  const named = drawings.map((drawing, index) => {
    const prefix = `p${page.n}-s${index + 1}-`
    const names = new Map<string, string>()
    for (const part of Array.from(drawing.querySelectorAll('[id]'))) {
      const id = part.id
      // An empty id names nothing, and `href="#"` (the top of the page) must not come to point at it
      if (id === '') continue
      // One name for an id of the drawing, also when two of its parts share the id
      const name = names.get(id) ?? freeName(`${prefix}${id}`, taken)
      taken.add(name)
      names.set(id, name)
      if (firstWithId.get(id) === part) pageNames.set(id, name)
      part.id = name
    }
    return { drawing, names }
  })
  if (named.every(({ names }) => names.size === 0)) return html
  const inDrawings = new Set<Element>()
  for (const { drawing, names } of named) {
    // A drawing's reference leads to its own part first, then to the part the page gives that id
    const reachable = new Map([...pageNames, ...names])
    for (const element of [drawing, ...Array.from(drawing.querySelectorAll('*'))]) {
      inDrawings.add(element)
      renameReferences(element, reachable)
    }
  }
  // The rest of the page: a text that links to a part of a drawing, a style that clips by one
  for (const element of Array.from(holder.content.querySelectorAll('*'))) {
    if (!inDrawings.has(element)) renameReferences(element, pageNames)
  }
  return holder.innerHTML
}

/**
 * Point one element's references at the new names of the ids it refers to.
 *
 * @param element - An element of the page: one of a drawing (the drawing itself included), or one
 *   of the text around the drawings.
 * @param renamed - The new name of each id the element can reach.
 *
 * @example
 * renameReferences(rectWith('fill="url(#paint0)"'), new Map([['paint0', 'p3-s1-paint0']]))
 * // the rect now has fill="url(#p3-s1-paint0)"
 */
function renameReferences(element: Element, renamed: ReadonlyMap<string, string>): void {
  for (const attribute of Array.from(element.attributes)) {
    const value = attribute.value
    // A link to a part of a drawing: `href="#curve"`, SVG 2's or XLink's, or a link in the text
    const isHref =
      attribute.localName === 'href' &&
      (attribute.namespaceURI === null || attribute.namespaceURI === XLINK_NAMESPACE)
    const target =
      isHref && value.trim().startsWith('#') ? renamedPart(value.trim().slice(1), renamed) : undefined
    if (target !== undefined) {
      attribute.value = `#${target}`
      continue
    }
    if (ID_LIST_ATTRIBUTES.has(attribute.name)) {
      const ids = value.split(/\s+/)
      // Left exactly as written when none of its ids was renamed
      if (ids.some((id) => renamed.has(id))) {
        attribute.value = ids.map((id) => renamed.get(id) ?? id).join(' ')
      }
      continue
    }
    // A paint server, a clip, a mask, a marker or a filter of a drawing: `url(#paint0)`, in a
    // presentation attribute or in a style, read as CSS reads it (`u\\72l(#p\\61int0)` is the same).
    // Any other attribute holds text (`aria-label="see url(#paint0)"`), which stays as written
    if (!CSS_ATTRIBUTES.has(attribute.name)) continue
    if (!/url\(/i.test(value) && !value.includes('\\')) continue
    const { css, urls } = cssUrls(value)
    let rewritten = css
    // From the last one, so the places of the earlier ones stay
    for (let position = urls.length - 1; position >= 0; position--) {
      const url = urls[position]
      if (url === undefined || !url.target.startsWith('#')) continue
      const own = renamedPart(url.target.slice(1), renamed)
      if (own === undefined) continue
      rewritten = `${rewritten.slice(0, url.start)}${cssUrlTo(own)}${rewritten.slice(url.end)}`
    }
    // Left exactly as written when nothing of it was renamed
    if (rewritten !== css) attribute.value = rewritten
  }
}

/**
 * The ids a page's content holds, as written.
 *
 * Why it exists: a Handout is one document, so a drawing's part must not be named after an id any
 * of its pages holds: page 1 may hold `p2-s1-paint0`, the very name a gradient of page 2 would get.
 * Called by {@link buildHandout} for every sanitized page before any drawing is renamed; the ids of
 * all pages together are what {@link ownDrawingIds} keeps clear of.
 *
 * @param html - A page's sanitized content.
 * @returns Every id in it that names something (an empty one does not), in the order they stand.
 *
 * @example
 * idsOf('<h2 id="setup">準備</h2><svg><rect id="box"></rect></svg>') // ['setup', 'box']
 */
export function idsOf(html: string): string[] {
  const holder = document.createElement('template')
  holder.innerHTML = html
  return Array.from(holder.content.querySelectorAll('[id]'), (part) => part.id).filter((id) => id !== '')
}

/**
 * A name no part of the Handout has yet: the wanted one, else the wanted one with the first number
 * from 2 that makes it free.
 *
 * Why it exists: a page can hold the very id a drawing's part would be renamed to
 * (`<p id="p1-s1-paint0">`), and two parts with one id would have the drawing's reference reach the
 * wrong one. Called by {@link ownDrawingIds} for each id of a drawing.
 *
 * @param wanted - The name the part would get: its drawing's prefix and its id.
 * @param taken - The ids the pages hold as written, and the names given so far.
 * @returns A name that is none of them.
 *
 * @example
 * freeName('p1-s1-paint0', new Set(['paint0']))                 // 'p1-s1-paint0'
 * freeName('p1-s1-paint0', new Set(['paint0', 'p1-s1-paint0'])) // 'p1-s1-paint0-2'
 */
function freeName(wanted: string, taken: ReadonlySet<string>): string {
  if (!taken.has(wanted)) return wanted
  let number = 2
  while (taken.has(`${wanted}-${number}`)) number++
  return `${wanted}-${number}`
}

/**
 * The new name of the part a fragment leads to, looked up as a browser looks a fragment up: the id
 * as written first, then percent-decoded.
 *
 * Why it exists: `#%73tep` leads to the part `step`, and a Markdown link to `#詳細` is written
 * `#%E8%A9%B3%E7%B4%B0`; looked up as written alone, such a link would keep the old id and lead
 * nowhere. Called by {@link renameReferences} for an `href` and for the address of a `url(…)`.
 *
 * @param fragment - What follows the `#`.
 * @param renamed - The new name of each id the element can reach.
 * @returns The new name, or undefined when the fragment leads to none of those ids. An escape
 *   that is no UTF-8 decodes to nothing that is an id, and never throws.
 *
 * @example
 * renamedPart('step', new Map([['step', 'p1-s1-step']]))    // 'p1-s1-step'
 * renamedPart('%73tep', new Map([['step', 'p1-s1-step']]))  // 'p1-s1-step'
 * renamedPart('other', new Map([['step', 'p1-s1-step']]))   // undefined
 */
function renamedPart(fragment: string, renamed: ReadonlyMap<string, string>): string | undefined {
  const asWritten = renamed.get(fragment)
  if (asWritten !== undefined || !fragment.includes('%')) return asWritten
  return renamed.get(new TextDecoder().decode(percentDecode(fragment)))
}

/**
 * `url(#name)` as CSS: plain when the name holds nothing CSS would read as something else, else the
 * name as a quoted string, its quotes, backslashes and line feeds escaped.
 *
 * @param name - A part's new name (its drawing's prefix and the id as the page wrote it).
 * @returns The reference, to stand where the earlier `url(…)` stood.
 *
 * @example
 * cssUrlTo('p1-s1-paint0') // 'url(#p1-s1-paint0)'
 * cssUrlTo('p1-s1-my id')  // 'url("#p1-s1-my id")'
 */
function cssUrlTo(name: string): string {
  // White space, a control character, a quote, a parenthesis or a backslash would end or change an
  // unquoted address
  const isPlain = Array.from(name).every(
    (character) => character > ' ' && !'"\'()\\\u007f'.includes(character),
  )
  if (isPlain) return `url(#${name})`
  return `url("#${name.replace(/[\\"]/g, '\\$&').replace(/\n/g, '\\a ')}")`
}
