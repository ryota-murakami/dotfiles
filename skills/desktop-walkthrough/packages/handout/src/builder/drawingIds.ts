import { XLINK_NAMESPACE } from '../constants'
import type { HandoutPage } from '../contract'
import { isDrawnDiagram } from '../utils/isDrawnDiagram'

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

/** A reference to a part of the document in CSS: `url(#id)`, with or without quotes, in any case (`URL(#id)`). */
const URL_REFERENCE = /url\(\s*(["']?)#([^"')\s]+)\1\s*\)/gi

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
 * @returns The content with the ids inside its own drawings renamed, and the page's references to
 *   them with them; unchanged when it holds no such drawing, or none with an id.
 *
 * @example
 * ownDrawingIds(page3, '<svg><linearGradient id="paint0"/><rect fill="url(#paint0)"/></svg>')
 * // '<svg><linearGradient id="p3-s1-paint0"/><rect fill="url(#p3-s1-paint0)"/></svg>'
 */
export function ownDrawingIds(page: HandoutPage, html: string): string {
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
      const name = `${prefix}${id}`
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
    const target = isHref && value.trim().startsWith('#') ? renamed.get(value.trim().slice(1)) : undefined
    if (target !== undefined) {
      attribute.value = `#${target}`
      continue
    }
    if (ID_LIST_ATTRIBUTES.has(attribute.name)) {
      attribute.value = value
        .split(/\s+/)
        .map((id) => renamed.get(id) ?? id)
        .join(' ')
      continue
    }
    // A paint server, a clip, a mask, a marker or a filter of the drawing: `url(#paint0)`, in a
    // presentation attribute or in a style
    if (/url\(/i.test(value)) {
      attribute.value = value.replace(URL_REFERENCE, (whole, _quote, id: string) => {
        const own = renamed.get(id)
        return own === undefined ? whole : `url(#${own})`
      })
    }
  }
}
