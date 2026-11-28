/** The most characters a view's name or an `svgView(…)` may have to be carried: longer is no view anyone wrote by hand. */
const VIEW_FRAGMENT_LIMIT_CHARS = 256

/**
 * A fragment that names a view of an SVG: an element's id (`#detail`, a `<view>` or any part to
 * show), or a view spelled out (`#svgView(viewBox(0,0,10,10))`, its numbers written any way SVG
 * writes one: `1e+2`). The id is one of ASCII letters,
 * digits and `_ . : -`: a name in other letters (or its `%` escapes) is not carried, and the Handout
 * shows the whole drawing.
 */
const SVG_VIEW = /^#(?:[A-Za-z_][\w.:-]*|svgView\([\w.,;%()\s+-]*\))$/

/**
 * The fragment of a picture's address that selects a view of an SVG, to be carried onto the data the
 * picture is embedded as.
 *
 * Why it exists: `figure.svg#detail` shows one view of the drawing, and embedded without its
 * fragment the Handout would show the whole drawing instead. Only a fragment shaped like a view is
 * carried (a name, or `svgView(…)` of numbers and letters): anything else of the address is left
 * behind, as the embedded picture is its checked bytes alone. Called by {@link embedImages} for a
 * picture that turns out to be an SVG.
 *
 * @param address - The picture's address as the page wrote it (a path or a data URI).
 * @returns The fragment with its `#`, or '' when the address has none that names a view.
 *
 * @example
 * svgViewFragment('figure.svg#detail')                       // '#detail'
 * svgViewFragment('figure.svg#svgView(viewBox(0,0,10,10))')  // '#svgView(viewBox(0,0,10,10))'
 * svgViewFragment('figure.svg')                              // ''
 * svgViewFragment('figure.svg#"><script>')                   // ''
 */
export function svgViewFragment(address: string): string {
  const start = address.indexOf('#')
  if (start < 0) return ''
  const fragment = address.slice(start)
  return fragment.length <= VIEW_FRAGMENT_LIMIT_CHARS && SVG_VIEW.test(fragment) ? fragment : ''
}
