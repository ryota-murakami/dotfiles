import type { Hljs } from './hljs'
import { CODE_PAGE, RULES_BEGIN, RULES_END, readText, scriptBetween } from './pages'

/** What the script between the "rules" markers of explainer/code.html defines. */
export type Rules = {
  /** The extension of a path when highlight.js has a grammar for it; null otherwise. */
  languageOf(path: string, hljs: Hljs | undefined): string | null
  /** The highlighted HTML of a whole file cut into one HTML string per row. */
  splitHighlighted(html: string): string[]
  /** The HTML of every row of a file: highlighted when a language is given, escaped text otherwise. */
  rowsHtml(text: string, language: string | null, hljs: Hljs | undefined): string[]
}

/**
 * The rules of explainer/code.html, run as the web view runs them.
 *
 * Why it exists: the rules are top-level functions of a classic script in a page, so the specs take
 * the script from between its markers (as packages/handout/hoverLinks.ts does for page.html) and
 * run it in a function of its own, which keeps its declarations out of the global scope.
 *
 * @returns The three functions the script declares.
 * @throws When code.html holds no script between its markers.
 */
export function loadRules(): Rules {
  const script = scriptBetween(readText(CODE_PAGE), RULES_BEGIN, RULES_END)
  return new Function(`${script}\nreturn { languageOf, splitHighlighted, rowsHtml }`)() as Rules
}
