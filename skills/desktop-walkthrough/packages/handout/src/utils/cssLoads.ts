/**
 * What some CSS loads: the target of each `url(…)`, the strings of `image-set(…)`, and `@import`'s
 * string, quotes trimmed, without the tabs and line feeds a URL drops. A reference within the
 * document (`url(#arrow)`, how a diagram points at its own markers and gradients) loads nothing, and
 * neither does the format an image-set names for a picture (`type("image/png")`). Data written where
 * a format's name goes is still told: a reader of this list checks data wherever it stands.
 *
 * Why it exists: a Handout carries only what was checked, so every reader of CSS has to find what a
 * browser would load, however it is spelled (`u\\72l(` is `url(`). Called by
 * {@link unembeddableResources} for a page's styles, and by {@link embedImages} for the styles of an
 * SVG a page shows.
 *
 * @param written - A style attribute, a presentation attribute or a style sheet, as written.
 * @returns The targets that load something.
 *
 * The text is read a token at a time, as CSS reads it ({@link cssTokens}): an escape is decoded where
 * it stands, so an escaped quote or parenthesis is part of a target and never ends it, and a comment
 * hides nothing.
 *
 * @example
 * cssLoads('fill: url(#gradient); background: image-set("bg.png" 1x)') // ['bg.png']
 * cssLoads('background: image-set("bg.avif" type("image/avif"))')     // ['bg.avif']
 * cssLoads('@import "theme.css";')                                     // ['theme.css']
 * cssLoads('background: url("im\\a age.png")')                         // ['image.png']
 */
export function cssLoads(written: string): string[] {
  const tokens = cssTokens(written)
  const urls: string[] = []
  const sets: string[] = []
  const imports: string[] = []
  // What each function or parenthesis still open is. The strings of an image-set load, also the ones
  // inside a function of its own (an option before a picture may be one, like a gradient); the string
  // of a type() is the name of a format (`type("image/png")`), which loads nothing, unless it is data
  const open: OpenGroup[] = []
  tokens.forEach((token, position) => {
    const next = tokens[position + 1]
    switch (token.kind) {
      case 'url':
        urls.push(token.value)
        break
      case 'function':
        // url("…"): the string right after it is the target
        if (token.name === 'url' && next?.kind === 'string') urls.push(next.value)
        open.push(token.name.endsWith('image-set') ? 'image-set' : token.name === 'type' ? 'type' : 'other')
        break
      case 'open':
        open.push('other')
        break
      case 'close':
        open.pop()
        break
      case 'string':
        if (open.includes('image-set') && (open.at(-1) !== 'type' || isData(token.value)))
          sets.push(token.value)
        break
      case 'at':
        // @import's string may follow at once or after comments, which are no tokens
        if (token.name === 'import' && next?.kind === 'string') imports.push(next.value)
        break
      default:
        break
    }
  })
  return [...urls, ...sets, ...imports]
    .map(asUrlReaderTakesIt)
    .filter((target) => target !== '' && !target.startsWith('#'))
}

/** One `url(…)` of some CSS: where it stands, and the address it names. */
export interface CssUrl {
  /** Where the `url(…)` starts in the text {@link cssUrls} gives back. */
  start: number
  /** Where it ends: after its closing parenthesis, or where the text ends first. */
  end: number
  /** The address it names, its escapes decoded, as a URL reader takes it. */
  target: string
}

/**
 * Every `url(…)` of some CSS with where it stands, quoted or not, however it is spelled
 * (`u\\72l(#p\\61int0)` is `url(#paint0)`).
 *
 * Why it exists: a writer that has to replace a `url(…)` needs its place in the text as well as its
 * address read as CSS reads it. Called by {@link ownDrawingIds}, which gives the ids of a page's
 * drawings new names and points each `url(#…)` at them. A `url("…" …)` with more than its string
 * inside is left out: nothing here could put it back together.
 *
 * @param written - A style attribute or a presentation attribute, as written.
 * @returns `css`, the text with its line breaks as CSS reads them ({@link asCssReadsLines}), which
 *   the positions refer to; and `urls`, each `url(…)` in the order it stands.
 *
 * @example
 * cssUrls('fill: url(#a)')   // { css: 'fill: url(#a)', urls: [{ start: 6, end: 13, target: '#a' }] }
 * cssUrls('fill: url("#a")') // { css: 'fill: url("#a")', urls: [{ start: 6, end: 15, target: '#a' }] }
 */
export function cssUrls(written: string): { css: string; urls: CssUrl[] } {
  const css = asCssReadsLines(written)
  const tokens = cssTokens(css)
  const urls: CssUrl[] = []
  tokens.forEach((token, position) => {
    if (token.kind === 'url') {
      urls.push({ start: token.start, end: token.end, target: asUrlReaderTakesIt(token.value) })
      return
    }
    const address = tokens[position + 1]
    if (token.kind !== 'function' || token.name !== 'url' || address?.kind !== 'string') return
    // url("…"): from the function's name to its closing parenthesis, or to where the text ends first
    const after = tokens[position + 2]
    if (after !== undefined && after.kind !== 'close') return
    urls.push({
      start: token.start,
      end: after?.end ?? address.end,
      target: asUrlReaderTakesIt(address.value),
    })
  })
  return { css, urls }
}

/**
 * A target as the browser's URL parser reads it: the control characters and spaces around it go
 * (U+0000 to U+0020, not a no-break space, which stays part of the address), then the tabs and line
 * feeds inside it. `im\a age.png` loads image.png, `\a #arrow` is the marker #arrow, and
 * `da\9 ta:image/png;base64,…` is data. Called by {@link cssLoads} for every target it tells, and
 * by {@link isData} before it judges one.
 *
 * @param target - A target as CSS holds it, its escapes decoded.
 * @returns The address the browser would load.
 *
 * @example
 * asUrlReaderTakesIt(' im\nage.png ') // 'image.png'
 */
function asUrlReaderTakesIt(target: string): string {
  return withoutEdgeControls(target).replace(/[\t\n\r]/g, '')
}

/**
 * Whether a string of CSS is data written into the document: a `data:` URI as a URL reader takes it
 * ({@link asUrlReaderTakesIt}), so one spelled with a tab or a line feed inside (`da\9 ta:`) is data
 * too. Called by {@link cssLoads} for the string of a `type(…)`.
 *
 * @param target - A string as CSS holds it.
 * @returns Whether it is data rather than a format's name.
 *
 * @example
 * isData(' data:image/png;base64,iVBOR')   // true
 * isData('da\tta:image/png;base64,iVBOR') // true
 * isData('image/png')                      // false
 */
function isData(target: string): boolean {
  return /^data:/i.test(asUrlReaderTakesIt(target))
}

/**
 * What a function or a parenthesis that {@link cssLoads} is inside of is: an `image-set(…)`, whose
 * strings name pictures; a `type(…)`, whose string names a format; or anything else.
 */
type OpenGroup = 'image-set' | 'type' | 'other'

/**
 * A URL without the control characters and spaces around it (U+0000 to U+0020), which a browser's URL
 * parser drops; a no-break space is none of them and stays. Called by {@link cssLoads}.
 *
 * @param target - A URL as CSS holds it.
 * @returns The URL from its first to its last character above U+0020; '' when it has none.
 *
 * @example
 * withoutEdgeControls('\n picture.png ') // 'picture.png'
 * withoutEdgeControls('\u00a0#arrow')    // '\u00a0#arrow'
 */
function withoutEdgeControls(target: string): string {
  const characters = Array.from(target)
  const first = characters.findIndex((character) => character > ' ')
  if (first === -1) return ''
  return characters.slice(first, characters.findLastIndex((character) => character > ' ') + 1).join('')
}

/**
 * What {@link cssTokens} tells apart in CSS text: a quoted string and an unquoted `url(…)` with their
 * escapes decoded, a function's name (lower case) at its opening parenthesis, an at-keyword's name
 * (lower case), a parenthesis, and anything else. White space and comments are no tokens.
 */
type CssTokenKind =
  | { kind: 'string'; value: string }
  | { kind: 'url'; value: string }
  | { kind: 'function'; name: string }
  | { kind: 'at'; name: string }
  | { kind: 'open' }
  | { kind: 'close' }
  | { kind: 'other' }

/**
 * A token and where it stands in the text as CSS reads its lines ({@link asCssReadsLines}): from
 * `start` up to `end`. A function's token ends after its opening parenthesis.
 */
type CssToken = CssTokenKind & { start: number; end: number }

/**
 * CSS text with its line breaks as a browser reads them before anything else: CRLF, CR and form feed
 * are line feeds. Called by {@link cssTokens}, whose positions refer to this text, and by
 * {@link cssUrls}, which gives it back with them.
 *
 * @param written - CSS as written.
 * @returns The same text with line feeds only.
 *
 * @example
 * asCssReadsLines('a\r\nb\fc') // 'a\nb\nc'
 */
function asCssReadsLines(written: string): string {
  return written.replace(/\r\n|[\r\f]/g, '\n')
}

/** Whether a character can be part of a CSS name: a letter, a digit, `_`, `-` or anything not ASCII. */
const isNameCharacter = (character: string): boolean => /[\w-]/.test(character) || character >= '\u0080'

/**
 * CSS text as the tokens a browser reads (CSS Syntax 3, as far as loading goes): comments skipped,
 * escapes decoded where they stand (`u\\72l(` is the function `url`, and `"\\22 x"` is a string that
 * starts with a quote), a string ended by its quote, by the end of its line or by the end of the text,
 * and an unquoted `url(…)` read to its closing parenthesis or the end of the text. A string or URL
 * that CSS would call bad is still told, with what it holds so far: a Handout would rather check one
 * target too many. Called by {@link cssLoads}.
 *
 * @param written - CSS as written.
 * @returns Its tokens in order.
 *
 * @example
 * cssTokens('url( "a.png" )') // [{ kind: 'function', name: 'url' }, { kind: 'string', value: 'a.png' }, { kind: 'close' }]
 * cssTokens('url(a\\29 .png)') // [{ kind: 'url', value: 'a).png' }]
 */
function cssTokens(written: string): CssToken[] {
  // As a browser reads CSS: CRLF, CR and form feed are line feeds before anything else
  const css = asCssReadsLines(written)
  const tokens: CssToken[] = []
  let index = 0
  /** Whether an escape starts at `index`: a backslash followed by anything but a line feed or the end. */
  const atEscape = (): boolean => css[index] === '\\' && index + 1 < css.length && css[index + 1] !== '\n'
  /** Read the escape at `index`: up to six hexadecimal digits and one white space after them, or one character as itself. */
  const escape = (): string => {
    index++
    const hexadecimal = /^[0-9a-fA-F]{1,6}/.exec(css.slice(index, index + 6))?.[0]
    if (hexadecimal === undefined) {
      const character = String.fromCodePoint(css.codePointAt(index) ?? 0xfffd)
      index += character.length
      return character
    }
    index += hexadecimal.length
    if (/[ \t\n]/.test(css[index] ?? '')) index++
    const point = Number.parseInt(hexadecimal, 16)
    // Zero, a surrogate and a number past Unicode's end are the replacement character
    return point === 0 || point > 0x10ffff || (point >= 0xd800 && point <= 0xdfff)
      ? '�'
      : String.fromCodePoint(point)
  }
  /** Read the name at `index`, its escapes decoded. */
  const name = (): string => {
    let value = ''
    while (index < css.length) {
      if (atEscape()) value += escape()
      else if (isNameCharacter(css[index] ?? '')) value += css[index++]
      else break
    }
    return value
  }
  /** Read the string that opens at `index` with QUOTE: to that quote, the end of the line or the end of the text. */
  const string = (quote: string): string => {
    let value = ''
    index++
    while (index < css.length) {
      const character = css[index] ?? ''
      if (character === quote) {
        index++
        break
      }
      // A line feed that is not escaped ends the string (CSS calls it bad); the line feed stays
      if (character === '\n') break
      if (atEscape()) value += escape()
      // A backslash before a line feed continues the string on the next line; one at the end is nothing
      else if (character === '\\') index += 2
      else value += css[index++]
    }
    return value
  }
  /** Read the unquoted URL at `index` to its closing parenthesis (an escaped one is part of it) or the end. */
  const unquotedUrl = (): string => {
    let value = ''
    while (index < css.length) {
      if (css[index] === ')') {
        index++
        break
      }
      if (atEscape()) value += escape()
      else value += css[index++]
    }
    return value
  }
  while (index < css.length) {
    const start = index
    const character = css[index] ?? ''
    // What stands here; nothing for a comment or white space, which are no tokens
    let told: CssTokenKind | null = null
    if (css.startsWith('/*', index)) {
      // A comment runs to its end, or to the end of the text: nothing in it is a token
      const end = css.indexOf('*/', index + 2)
      index = end === -1 ? css.length : end + 2
    } else if (character === '"' || character === "'") {
      told = { kind: 'string', value: string(character) }
    } else if (/\s/.test(character)) {
      index++
    } else if (character === '(' || character === ')') {
      index++
      told = { kind: character === '(' ? 'open' : 'close' }
    } else if (character === '@') {
      index++
      const keyword = name()
      told = keyword === '' ? { kind: 'other' } : { kind: 'at', name: keyword.toLowerCase() }
    } else if (isNameCharacter(character) || atEscape()) {
      const word = name().toLowerCase()
      if (css[index] !== '(') {
        told = { kind: 'other' }
      } else {
        index++
        // url( with a quote after optional white space is a function holding a string; else the URL
        // itself follows, unquoted
        // Sticky, from `index`: no copy of the rest of the text for each function
        const afterSpace = /[ \t\n]*["']/y
        afterSpace.lastIndex = index
        const quoted = afterSpace.test(css)
        told =
          word !== 'url' || quoted ? { kind: 'function', name: word } : { kind: 'url', value: unquotedUrl() }
      }
    } else {
      index++
      told = { kind: 'other' }
    }
    if (told !== null) tokens.push({ ...told, start, end: index })
  }
  return tokens
}
