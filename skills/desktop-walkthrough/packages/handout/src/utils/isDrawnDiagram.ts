/** The id page.html gives the svg of a diagram it drew in Handout mode: `p<page>-d<diagram>`. */
const DIAGRAM_SVG_ID = /^p\d+-d\d+$/

/**
 * Whether an svg is a diagram page.html drew in Handout mode: a child of a `.diagram` holder whose
 * id is `p<page>-d<diagram>`.
 *
 * Why it exists: such a diagram is mermaid's, which names every part it refers to after the
 * diagram's own id and scopes its style by it; an SVG the page wrote itself is not, so its style
 * goes ({@link sanitizePage}) and its ids get names of their own ({@link ownDrawingIds}).
 *
 * @param svg - An `<svg>` element of a page's content.
 * @returns Whether page.html drew it for a diagram.
 *
 * @example
 * isDrawnDiagram(svgOf('<div class="diagram"><svg id="p2-d1"></svg></div>')) // true
 * isDrawnDiagram(svgOf('<p><svg id="logo"></svg></p>'))                      // false
 */
export function isDrawnDiagram(svg: Element): boolean {
  return DIAGRAM_SVG_ID.test(svg.id) && svg.parentElement?.classList.contains('diagram') === true
}
