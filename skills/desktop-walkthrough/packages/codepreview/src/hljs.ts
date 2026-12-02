import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'

/** The part of highlight.js that the page uses. */
export type Hljs = {
  getLanguage(name: string): { name?: string } | undefined
  highlight(code: string, options: { language: string; ignoreIllegals?: boolean }): { value: string }
}

const require = createRequire(import.meta.url)

/** The file of highlight.js 11.12.0 that `dw` vendors (its release of @highlightjs/cdn-assets). */
export const VENDORED_HIGHLIGHT_FILE = require.resolve('@highlightjs/cdn-assets/highlight.min.js')

/** The real highlight.js, built as `dw` vendors it (36 grammars, no `neon`). */
export const hljs = require('@highlightjs/cdn-assets/highlight.min.js') as Hljs

/** The SHA-256 of {@link VENDORED_HIGHLIGHT_FILE}, as hex. */
export function vendoredHighlightDigest(): string {
  return createHash('sha256').update(readFileSync(VENDORED_HIGHLIGHT_FILE)).digest('hex')
}
