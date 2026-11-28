import { XLINK_NAMESPACE } from '../constants'
import type { HandoutPage } from '../contract'
import { isDrawnDiagram } from '../utils/isDrawnDiagram'

/** Attributes whose value is a list of ids, separated by white space. */
const ID_LIST_ATTRIBUTES: ReadonlySet<string> = new Set([
  'aria-labelledby',
  'aria-describedby',
  'aria-controls',
  'aria-owns',
  'aria-details',
  'aria-flowto',
])

/** A reference to a part of the document in CSS: `url(#id)`, with or without quotes, in any case (`URL(#id)`). */
const URL_REFERENCE = /url\(\s*(["']?)#([^"')\s]+)\1\s*\)/gi

/**
 * Give every id inside an SVG a page wrote a name of its own in the Handout (`p<page>-s<drawing>-<id>`),
 * and point the drawing's references at the new names: `url(#…)` in an attribute, `href="#…"`, and
 * the id lists of ARIA attributes.
 *
 * Why it exists: a Handout is one document holding every page, and an id is a name for the whole
 * document. Two drawings exported by the same tool both call their gradient `paint0`, and
 * `url(#paint0)` on page 3 would take page 1's colours. A diagram page.html drew is left alone:
 * mermaid names what it refers to after the diagram's own id. Called by {@link buildHandout} for
 * every page after it is sanitized.
 *
 * @param page - The page the content belongs to (its number goes into the new names).
 * @param html - The page's sanitized content.
 * @returns The content with the ids inside its own drawings renamed, and their references with them;
 *   unchanged when it holds no such drawing.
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
  drawings.forEach((drawing, index) => {
    const prefix = `p${page.n}-s${index + 1}-`
    // An empty id names nothing, and `href="#"` (the top of the page) must not come to point at it
    const parts = Array.from(drawing.querySelectorAll('[id]')).filter((part) => part.id !== '')
    const renamed = new Map(parts.map((part) => [part.id, `${prefix}${part.id}`]))
    if (renamed.size === 0) return
    for (const part of parts) part.id = renamed.get(part.id) ?? part.id
    for (const element of [drawing, ...Array.from(drawing.querySelectorAll('*'))]) {
      renameReferences(element, renamed)
    }
  })
  return holder.innerHTML
}

/**
 * Point one element's references at the new names of the ids it refers to.
 *
 * @param element - An element of a drawing (the drawing itself included).
 * @param renamed - The new name of each id of the drawing.
 *
 * @example
 * renameReferences(rectWith('fill="url(#paint0)"'), new Map([['paint0', 'p3-s1-paint0']]))
 * // the rect now has fill="url(#p3-s1-paint0)"
 */
function renameReferences(element: Element, renamed: ReadonlyMap<string, string>): void {
  for (const attribute of Array.from(element.attributes)) {
    const value = attribute.value
    // A link to a part of the drawing: `href="#curve"`, SVG 2's or XLink's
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
