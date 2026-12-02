import {
  EXPLAINER_PAGE,
  CODE_LINKS_BEGIN,
  CODE_LINKS_END,
  LINKS_FIXTURE,
  readText,
  scriptBetween,
} from './pages'

/** What `startCodeLinks` returns: the pointer is at a point of the viewport, or (no arguments) it is gone. */
export type CodeLinkPointer = { at(x?: number, y?: number): void }

/** What the script between the "code links" markers of explainer/page.html defines. */
export type CodeLinks = {
  /** Whether the HUD should be told about a link: a file on GitHub, by the start of its form only. */
  isCodeLinkHref(href: unknown): boolean
  /** Tell `post` which code link the pointer is on, and where that link is. */
  startCodeLinks(post: (message: unknown) => void): CodeLinkPointer
}

/**
 * The code links script of explainer/page.html, run as the web view runs it.
 *
 * Called inside a DOM environment: the function it returns listens to the window. The script is run
 * in a function of its own, so nothing it declares reaches the global scope.
 *
 * @returns The script's two functions.
 * @throws When page.html holds no script between its markers.
 */
export function loadCodeLinks(): CodeLinks {
  const script = scriptBetween(readText(EXPLAINER_PAGE), CODE_LINKS_BEGIN, CODE_LINKS_END)
  return new Function(`${script}\nreturn { isCodeLinkHref, startCodeLinks }`)() as CodeLinks
}

/** One row of fixtures/code-links/links.tsv. */
export type LinkRow = {
  url: string
  /** `code`: a code link; `other`: not one. */
  kind: string
  owner: string
  repo: string
  ref: string
  path: string
  first: string
  last: string
}

/**
 * The rows of the list of links that dw, the HUD and the page read the same way.
 *
 * @returns Each row, in file order; the header comment and blank lines are left out.
 */
export function readLinkRows(): LinkRow[] {
  const rows: LinkRow[] = []
  for (const line of readText(LINKS_FIXTURE).split('\n')) {
    if (line === '' || line.startsWith('#')) continue
    const [url = '', kind = '', owner = '', repo = '', ref = '', path = '', first = '', last = ''] =
      line.split('\t')
    rows.push({ url, kind, owner, repo, ref, path, first, last })
  }
  return rows
}
