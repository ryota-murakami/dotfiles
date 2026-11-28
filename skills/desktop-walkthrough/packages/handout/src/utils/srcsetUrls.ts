import { withoutTrailingCommas } from './withoutTrailingCommas'

/** White space as HTML's srcset reads it: tab, line feed, form feed, return, space. */
const SRCSET_SPACE = /[\t\n\f\r ]/

/**
 * The address of each candidate of a `srcset`, as HTML reads the attribute: an address runs to the next
 * white space, the commas that end it end its candidate, and its descriptors (`2x`, `480w`) run to the
 * next comma outside parentheses. Parentheses do not nest there: the first `)` closes them.
 *
 * Why it exists: a picture named only in `srcset` loads like one named in `src`, so a check that reads
 * `src` alone would let a file the Handout does not carry pass. Called by {@link embedImages}'s check
 * of an SVG's HTML labels.
 *
 * @param written - The attribute's value as written.
 * @returns The addresses in order; empty for a value that names none.
 *
 * @example
 * srcsetUrls('small.png 1x, large.png 2x') // ['small.png', 'large.png']
 * srcsetUrls('a.png,b.png 2x')             // ['a.png,b.png']
 * srcsetUrls('a.png, data:image/png;base64,iVBOR 2x') // ['a.png', 'data:image/png;base64,iVBOR']
 */
export function srcsetUrls(written: string): string[] {
  const urls: string[] = []
  let position = 0
  while (position < written.length) {
    // Between candidates: white space and commas
    while (
      position < written.length &&
      (SRCSET_SPACE.test(written[position] ?? '') || written[position] === ',')
    )
      position++
    // The address: everything up to the next white space
    let addressEnd = position
    while (addressEnd < written.length && !SRCSET_SPACE.test(written[addressEnd] ?? '')) addressEnd++
    const address = written.slice(position, addressEnd)
    position = addressEnd
    const withoutEndingCommas = withoutTrailingCommas(address)
    if (withoutEndingCommas !== '') urls.push(withoutEndingCommas)
    // Commas at the address's end close the candidate: the next address follows at once
    if (withoutEndingCommas !== address) continue
    // Else its descriptors run to the next comma that no parenthesis holds. HTML keeps one state
    // for parentheses, not a depth: the first `)` closes them, however many `(` came before
    let isInsideParentheses = false
    while (position < written.length) {
      const character = written[position]
      if (character === '(') isInsideParentheses = true
      else if (character === ')') isInsideParentheses = false
      else if (character === ',' && !isInsideParentheses) break
      position++
    }
  }
  return urls
}
