/**
 * A text without the commas at its end, found by reading back from the end.
 *
 * Why it exists: an address in a `srcset` ends before the commas that close its candidate. A pattern
 * (`/,+$/`) finds them too, but tries every comma of a long run that is not at the end as a start, so
 * its work grows with the square of the run; an SVG may carry such a value on purpose. Called by
 * {@link srcsetUrls} and by {@link embedImages}'s reading of the data a `srcset` names.
 *
 * @param text - An address as a `srcset` holds it.
 * @returns The address without its closing commas.
 *
 * @example
 * withoutTrailingCommas('shot.png,,') // 'shot.png'
 * withoutTrailingCommas('a,b.png')    // 'a,b.png'
 */
export function withoutTrailingCommas(text: string): string {
  let length = text.length
  while (length > 0 && text[length - 1] === ',') length--
  return text.slice(0, length)
}
