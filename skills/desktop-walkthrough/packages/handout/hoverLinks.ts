import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

import type { Plugin } from 'vite'

/** Comment in page.html before the script of its recorded logs and hover links. */
export const HOVER_LINKS_BEGIN = '<!-- handout: hover links begin -->'

/** Comment in page.html after that script. */
export const HOVER_LINKS_END = '<!-- handout: hover links end -->'

/** What the script defines for others: the rest of it is its own. */
const EXPORTS = ['recordBlock', 'tieTexts', 'startHoverLinks']

/** The Explainer's page template. */
const PAGE = fileURLToPath(new URL('../../explainer/page.html', import.meta.url))

/**
 * The script of page.html between its two markers, as a module.
 *
 * Why it exists: the reader points at a text in the HUD's page and in the Handout, and both must light
 * the same things the same way. One script does it, kept in page.html, which the HUD loads as it is;
 * the controller, the only script a Handout may run, is built from it. Called by {@link hoverLinks}.
 *
 * @param page - The text of explainer/page.html.
 * @returns The script's code, its functions exported.
 * @throws When page.html holds no script between the markers.
 *
 * @example
 * hoverLinksModule('… <!-- handout: hover links begin -->\n<script>\nfunction tieTexts() {}\n</script>\n<!-- handout: hover links end --> …')
 * // 'function tieTexts() {}\nexport { recordBlock, tieTexts, startHoverLinks }\n'
 */
export function hoverLinksModule(page: string): string {
  const begin = page.indexOf(HOVER_LINKS_BEGIN)
  const end = page.indexOf(HOVER_LINKS_END)
  const script = /<script>\n([\s\S]*)<\/script>/.exec(page.slice(begin, end))?.[1]
  if (begin < 0 || end < begin || script === undefined) {
    throw new Error('explainer/page.html holds no script between its hover links markers')
  }
  return `${script}export { ${EXPORTS.join(', ')} }\n`
}

/** Vite plugin: `virtual:hover-links` is page.html's script, for the controller and the specs. */
export function hoverLinks(): Plugin {
  const id = 'virtual:hover-links'
  return {
    name: 'dw-handout-hover-links',
    resolveId: (source) => (source === id ? `\0${id}` : undefined),
    load(resolved) {
      if (resolved !== `\0${id}`) return undefined
      this.addWatchFile(PAGE)
      return hoverLinksModule(readFileSync(PAGE, 'utf8'))
    },
  }
}
