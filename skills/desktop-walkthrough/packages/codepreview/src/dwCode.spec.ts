// A document with elements, a stylesheet and a scroll position, as the preview's web view has them
// @vitest-environment jsdom
import { afterEach, describe, expect, test } from 'vitest'

import {
  find,
  findAll,
  mountCodePage,
  scroller,
  unmountCodePage,
  type CodeRequest,
  type MountedCodePage,
} from './mount'
import { CODE_PAGE, declarationsOf, readText, styleOf } from './pages'

/** A request for a file at its linked rows, as the HUD makes it; each spec says what it changes. */
function file(overrides: Partial<CodeRequest> = {}): CodeRequest {
  return {
    id: 1,
    path: 'src/board/Board.tsx',
    text: 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\n',
    lines: null,
    open: [1, 8],
    notice: null,
    note: null,
    ...overrides,
  }
}

/** The source lines of a text, as a reader counts them: the last line break ends a line, it starts none. */
const linesOf = (text: string) => text.replace(/\n$/, '').split('\n')

/** The red, green and blue of a colour, each 0 to 255. A tinted colour holds fractions. */
type Rgb = readonly [number, number, number]

/** The red, green and blue of a colour written as `#rrggbb`. */
const channelsOf = (hex: string): Rgb => [
  parseInt(hex.slice(1, 3), 16),
  parseInt(hex.slice(3, 5), 16),
  parseInt(hex.slice(5, 7), 16),
]

/**
 * What a translucent colour shows over an opaque one.
 *
 * @param share - The translucent colour's alpha, 0 to 1.
 *
 * @example
 * tinted([0, 0, 0], [255, 255, 255], 0.5) // [127.5, 127.5, 127.5]
 */
const tinted = (base: Rgb, tint: Rgb, share: number): Rgb => [
  base[0] + (tint[0] - base[0]) * share,
  base[1] + (tint[1] - base[1]) * share,
  base[2] + (tint[2] - base[2]) * share,
]

/** One channel of a colour, 0 to 255, in linear light as WCAG 2 defines it. */
const linearOf = (channel: number) => {
  const share = channel / 255
  return share <= 0.04045 ? share / 12.92 : ((share + 0.055) / 1.055) ** 2.4
}

/** A colour's relative luminance as WCAG 2 defines it: 0 for black, 1 for white. */
const luminanceOf = ([red, green, blue]: Rgb) =>
  0.2126 * linearOf(red) + 0.7152 * linearOf(green) + 0.0722 * linearOf(blue)

/**
 * The contrast of a text colour on a background, as WCAG 2 defines it (1 to 21).
 *
 * @example
 * contrastOf(channelsOf('#ffffff'), channelsOf('#000000')) // 21
 */
function contrastOf(text: Rgb, background: Rgb): number {
  const lighter = Math.max(luminanceOf(text), luminanceOf(background))
  const darker = Math.min(luminanceOf(text), luminanceOf(background))
  return (lighter + 0.05) / (darker + 0.05)
}

/** The number of each row and its code, in order. */
const drawn = () =>
  findAll('.row').map((row) => [find('.num', row).textContent, find('.code', row).textContent] as const)

let page: MountedCodePage

afterEach(() => {
  unmountCodePage()
})

describe('which rows are marked as linked', () => {
  // Value: protects=the rows a link names, and only those, are marked (the tint and the bar are
  // drawn from the `linked` class); fails_when=the range is off by one at either end, or rows
  // outside it are marked; no_claim=how the mark looks (a stylesheet, not laid out here) and that the
  // numbers the HUD sends are the link's (the HUD's parser decides them)
  test('rows 3 to 5 of eight are the only linked rows for the lines [3, 5]', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ lines: [3, 5] }))

    // Assert
    expect(findAll('.row.linked').map((row) => row.dataset['line'])).toEqual(['3', '4', '5'])
    expect(findAll('.row')).toHaveLength(8)
  })

  // Value: protects=a link that names no lines marks no row; fails_when=a null range marks all
  // rows or the first one; no_claim=nothing about a range
  test('no row is linked when the link names no lines', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ lines: null }))

    // Assert
    expect(findAll('.row.linked')).toHaveLength(0)
  })

  // Value: protects=a single linked line marks one row; fails_when=[a, a] marks none (an open
  // range) or two; no_claim=nothing about longer ranges
  test('the single line [6, 6] marks only row 6', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ lines: [6, 6] }))

    // Assert
    expect(findAll('.row.linked').map((row) => row.dataset['line'])).toEqual(['6'])
  })

  // Value: protects=a range that runs past the end of the file marks the rows that exist and draws
  // nothing else (the HUD sends no lines at all when the whole range is past the end);
  // fails_when=the range makes rows appear, or throws; no_claim=that the HUD tells the reader the lines
  // are missing (its note does)
  test('the lines [7, 20] of an eight-row file mark rows 7 and 8 and add no row', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ lines: [7, 20] }))

    // Assert
    expect(findAll('.row.linked').map((row) => row.dataset['line'])).toEqual(['7', '8'])
    expect(findAll('.row')).toHaveLength(8)
  })
})

describe('what a row holds', () => {
  // Value: protects=each row's number is in a cell of its own and the code cell holds the source
  // line, nothing else (the empty line too), so copying code takes no number;
  // fails_when=a number is put into the code cell, or a line is cut, changed or moved to another row;
  // no_claim=that the number cell cannot be selected (a stylesheet check below, and a web view
  // is needed to see a selection)
  test('rows are numbered from 1, each number in its own cell and each source line in the code cell', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ text: 'alpha\n\nbeta\n  gamma\t(1)\n' }))

    // Assert
    expect(drawn()).toEqual([
      ['1', 'alpha'],
      ['2', ''],
      ['3', 'beta'],
      ['4', '  gamma\t(1)'],
    ])
  })

  // Value: protects=a file with Windows line ends is drawn as the same rows, with no carriage return
  // left in a code cell; fails_when=a carriage return stays (the web view would draw a second line
  // in the row); no_claim=how a web view draws a carriage return (it is gone from the text here)
  test('a file with CRLF line ends has no carriage return in its code cells', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ text: 'let a = 1\r\nlet b = 2\r\n' }))

    // Assert
    expect(drawn()).toEqual([
      ['1', 'let a = 1'],
      ['2', 'let b = 2'],
    ])
  })

  // Value: protects=an empty line is still a line of its own when rows are selected and copied (the
  // web view gives an empty block no line break, so the code cell holds a <br>); fails_when=the
  // cell of an empty line holds nothing at all, and a copied function loses its blank lines;
  // no_claim=that the web view then copies a blank line (headless Chromium and Playwright's WebKit,
  // run by hand outside this suite, kept the blank rows in a selection; the HUD's own web view was not tried)
  test('an empty line has a line break in its code cell, and a line with text has none', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ text: 'a\n\nb\n' }))

    // Assert
    expect(findAll('.row').map((row) => find('.code', row).querySelectorAll('br').length)).toEqual([0, 1, 0])
  })

  // Value: protects=the number cell has the width of the largest row number and no less than two
  // digits (a custom property, in `ch`); fails_when=a file of 120 rows gets the width of two digits
  // (its numbers run into the code), or the width stays that of a longer earlier file; no_claim=the
  // width in pixels (a web view measures it, jsdom does not)
  test('the number cell is as wide as the largest row number: two digits for 8 rows, three for 120', () => {
    // Arrange
    page = mountCodePage()
    const longText = Array.from({ length: 120 }, (_, index) => `row ${index + 1}`).join('\n') + '\n'

    // Act
    page.dwCode(file())
    const short = find('#rows').style.getPropertyValue('--digits')
    page.dwCode(file({ text: longText, open: [1, 10] }))
    const long = find('#rows').style.getPropertyValue('--digits')

    // Assert
    expect([short, long]).toEqual(['2', '3'])
  })
})

describe('what is shown in place of the code, and above it', () => {
  // Value: protects=a notice shows its two rows, first and second, and no code; fails_when=code
  // rows stay from an earlier call, a row of the notice is missing, or the second is shown first;
  // no_claim=their colours and font (a stylesheet check below)
  test('a notice shows its two rows and draws no code row', () => {
    // Arrange
    page = mountCodePage()
    page.dwCode(file({ lines: [2, 3] }))

    // Act
    page.dwCode(
      file({
        text: '',
        open: [1, 2],
        notice: ['このコミットに、このファイルはありません', 'リンクをクリックすると GitHub で開きます'],
      }),
    )

    // Assert
    expect(findAll('.notice-row').map((row) => row.textContent)).toEqual([
      'このコミットに、このファイルはありません',
      'リンクをクリックすると GitHub で開きます',
    ])
    expect(find('.notice-row').classList.contains('notice-title')).toBe(true)
    expect(findAll('.notice-row')[1]?.classList.contains('notice-hint')).toBe(true)
    expect(findAll('.row')).toHaveLength(0)
  })

  // Value: protects=the note row is there when the HUD gives one and is not there when it does not;
  // fails_when=an empty band stays above the code (it would take 20 px the HUD did not size the panel
  // for), or the note is missing; no_claim=that it stays in place when the code scrolls (a
  // stylesheet check below; jsdom does not scroll)
  test('a note row is present only when a note is given', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ note: 'この行はファイルにありません（全 8 行）' }))
    const withNote = document.getElementById('note')?.textContent ?? null
    page.dwCode(file({ note: null }))
    const afterwards = document.getElementById('note')

    // Assert
    expect(withNote).toBe('この行はファイルにありません（全 8 行）')
    expect(afterwards).toBeNull()
  })

  // Value: protects=a note sits above the rows in the document, so the sticky row is the first thing
  // the reader sees and the rows keep their own block; fails_when=the note is put below the rows or
  // inside them (it would be one more numbered row); no_claim=its position on screen
  test('the note row comes before the rows', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ note: 'note' }))

    // Assert
    expect(Array.from(document.body.children).map((element) => element.id)).toEqual(['note', 'rows'])
  })
})

describe('a call replaces what the page showed', () => {
  // Value: protects=the panel is reused for another link, so the second file shows alone: its rows,
  // its marks, no note of the first; fails_when=rows, marks or the note of the first call stay;
  // no_claim=that the HUD sends the calls in order
  test('a second call leaves nothing of the first: rows, marks and note', () => {
    // Arrange
    page = mountCodePage()
    page.dwCode(file({ text: 'a\nb\nc\nd\n', lines: [2, 3], note: 'first note' }))

    // Act
    page.dwCode(file({ id: 2, path: 'lib/Parser.php', text: 'x\ny\n', lines: null, note: null }))

    // Assert
    expect(drawn()).toEqual([
      ['1', 'x'],
      ['2', 'y'],
    ])
    expect(findAll('.row.linked')).toHaveLength(0)
    expect(document.getElementById('note')).toBeNull()
  })

  // Value: protects=a notice after a file, and a file after a notice, each leave only themselves;
  // fails_when=the notice rows or the code rows of the earlier call stay; no_claim=nothing
  // beyond the document's elements
  test('a file after a notice shows the file alone, and a notice after the file shows the notice alone', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ text: '', notice: ['a', 'b'] }))
    const afterNotice = [findAll('.notice-row').length, findAll('.row').length]
    page.dwCode(file({ text: 'x\ny\n' }))
    const afterFile = [findAll('.notice-row').length, findAll('.row').length]

    // Assert
    expect(afterNotice).toEqual([2, 0])
    expect(afterFile).toEqual([0, 2])
  })
})

describe('file content is only ever text', () => {
  /** A file whose lines are markup that would run if it reached the page as HTML. */
  const HOSTILE = '<script>alert(1)</script>\n<img src=x onerror=alert(1)>\n"><svg onload=alert(1)>\n'

  // Value: protects=a file that holds tags, in a language highlight.js knows, in one it does not and
  // with no highlight.js, creates no element of the page, and each code cell's text is the source line;
  // fails_when=markup of a file reaches the page as elements (a script or an image appears);
  // no_claim=that scripts would run in a web view (jsdom here does not load images), only that no such
  // element exists
  test.each([
    { name: 'a .html file (a grammar)', path: 'public/index.html', loaded: true },
    { name: 'a .neon file (no grammar)', path: 'config/common.neon', loaded: true },
    { name: 'a file when highlight.js did not load', path: 'src/a.ts', loaded: false },
  ])('$name: its tags create no element and show as text', ({ path, loaded }) => {
    // Arrange
    page = mountCodePage(loaded ? {} : { hljs: null })

    // Act
    page.dwCode(file({ path, text: HOSTILE }))

    // Assert
    const names = new Set(findAll('#rows *').map((element) => element.localName))
    expect([...names].filter((name) => name !== 'div' && name !== 'span' && name !== 'br')).toEqual([])
    expect(findAll('.code').map((cell) => cell.textContent)).toEqual(linesOf(HOSTILE))
  })

  // Value: protects=the path, a notice and a note, which come from a page and are not trusted, are
  // set as text; fails_when=one of them is put in as HTML, so a tag in it becomes an element;
  // no_claim=that the HUD sends only paths it parsed
  test('a path, a notice and a note that hold tags become text, not elements', () => {
    // Arrange
    page = mountCodePage()
    const tag = '<img src=x onerror=alert(1)>'

    // Act
    page.dwCode(file({ path: `"${tag}.ts`, text: '', notice: [tag, '<b>second</b>'], note: tag }))
    const noticeTexts = findAll('.notice-row').map((row) => row.textContent)
    const noteText = document.getElementById('note')?.textContent
    const elements = findAll('.notice-row *, #note *').map((element) => element.localName)

    // Assert
    expect(noticeTexts).toEqual([tag, '<b>second</b>'])
    expect(noteText).toBe(tag)
    expect(document.title).toBe(`"${tag}.ts`)
    expect(elements).toEqual([])
  })
})

describe('when the page tells the HUD and where it opens', () => {
  // Value: protects=the HUD hears `shown` with its id once per call, after the file is drawn and
  // scrolled (it puts the panel on screen then); fails_when=nothing is posted, the id is not echoed,
  // or it is posted before the scroll (the panel would appear at the top for a moment);
  // no_claim=that the HUD receives the message (the channel is a stand-in)
  test('shown is posted with the id of the call, once, after the page is scrolled to the opening row', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(
      file({
        id: 7,
        text: Array.from({ length: 30 }, (_, i) => `row ${i + 1}`).join('\n') + '\n',
        open: [11, 20],
      }),
    )

    // Assert
    expect(page.posted).toEqual([{ message: { type: 'shown', id: 7 }, scrollTop: 200 }])
  })

  // Value: protects=the file opens with row open[0] first in view: scrollTop is (open[0] - 1) x 20,
  // at once and again at the next animation frame (a web view that is not on screen yet may lay
  // out late); fails_when=the page opens at the top, the row height differs from 20, or the second
  // scroll is missing (a late layout would leave it wherever it was);
  // no_claim=that the row is in view on screen: jsdom does not scroll or clamp, so this checks
  // the number the page sets
  test('scrollTop is (open[0] - 1) x 20 right after drawing and again at the next frame', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ text: 'x\n'.repeat(581), lines: [289, 307], open: [286, 310] }))
    const atOnce = scroller().scrollTop
    scroller().scrollTop = 0 // a web view that laid out late has put it back
    page.runFrames()
    const atFrame = scroller().scrollTop

    // Assert
    expect([atOnce, atFrame]).toEqual([5700, 5700])
  })

  // Value: protects=dwToLines goes back to the opening row with no sideways scroll, wherever the
  // reader scrolled; fails_when=it scrolls to row 1, leaves the sideways scroll, or uses the
  // rows of an earlier call; no_claim=a click on the header's control reaches it (the HUD calls it)
  test('dwToLines scrolls back to row open[0] and to the left, after the reader scrolled away', () => {
    // Arrange
    page = mountCodePage()
    page.dwCode(file({ text: 'x\n'.repeat(100), open: [41, 50] }))
    scroller().scrollTop = 1500
    scroller().scrollLeft = 300

    // Act
    page.dwToLines()

    // Assert
    expect([scroller().scrollTop, scroller().scrollLeft]).toEqual([800, 0])
  })

  // Value: protects=a page opened in a plain browser, where there is no HUD channel, still draws;
  // fails_when=the missing channel makes dwCode throw before or after drawing;
  // no_claim=what a plain browser shows beyond the rows
  test('without a HUD channel the rows are still drawn', () => {
    // Arrange
    page = mountCodePage({ hud: false })

    // Act
    page.dwCode(file())

    // Assert
    expect(findAll('.row')).toHaveLength(8)
  })

  // Value: protects=the code is still shown, as plain text in the same rows, when highlight.js did
  // not load; fails_when=no row is drawn, or a row is dropped; no_claim=that the real library's
  // output differs (the highlighted case is in rules.spec.ts)
  test('without highlight.js the same rows are drawn as plain text', () => {
    // Arrange
    page = mountCodePage({ hljs: null })

    // Act
    page.dwCode(file({ path: 'src/a.ts', text: 'const a = 1\nconst b = 2\n' }))

    // Assert
    expect(drawn()).toEqual([
      ['1', 'const a = 1'],
      ['2', 'const b = 2'],
    ])
    expect(find('#rows').innerHTML).not.toContain('hljs-')
  })

  // Value: protects=a file that highlight.js knows is drawn with its token spans inside the code
  // cell, and the cell's text stays the source line; fails_when=the highlighted HTML is not put in the
  // cell, or its text differs from the line; no_claim=colours
  test('a highlighted file has token spans in its code cells and the same text', () => {
    // Arrange
    page = mountCodePage()

    // Act
    page.dwCode(file({ path: 'src/a.ts', text: 'const a = 1\n' }))

    // Assert
    expect(find('.code').innerHTML).toBe(
      '<span class="hljs-keyword">const</span> a = <span class="hljs-number">1</span>',
    )
    expect(find('.code').textContent).toBe('const a = 1')
  })
})

describe('the numbers the HUD sizes the panel by, as the stylesheet states them', () => {
  const css = styleOf(readText(CODE_PAGE))

  // Value: protects=a row is 20 px high in the font the HUD assumes, so the panel it sizes from N rows
  // (N x 20 + 12 CSS px) shows them whole; fails_when=the row height, line height or font changes,
  // or the rows' block gets another vertical padding or margin; no_claim=that a web view lays the
  // rows out that way (jsdom does not lay out; headless Chromium and Playwright's WebKit, run by hand
  // outside this suite, measured 20px rows and N x 20 + 12; the HUD's own web view was not tried)
  test('a row is 20px high, in 12.5px/20px monospace, and the rows sit between 6px and 6px', () => {
    // Arrange: the page's stylesheet

    // Act
    const row = declarationsOf(css, '.row')
    const cells = declarationsOf(css, '.num, .code')
    const rows = declarationsOf(css, '#rows')
    const body = declarationsOf(css, 'body')

    // Assert
    expect(row['height']).toBe('20px')
    expect(cells['height']).toBe('20px')
    expect(rows['padding']).toBe('6px 0')
    expect(rows['margin']).toBe('0')
    expect(body['font']).toBe('12.5px/20px "SF Mono", Menlo, monospace')
    expect(declarationsOf(css, '.code')['tab-size']).toBe('4')
    expect(row['white-space']).toBe('pre')
  })

  // Value: protects=the note row is 20 px high and stays across the top of the view while the code
  // scrolls, down or sideways, opaque, over the number cells, and the rows start 20 px lower to
  // leave it its place; fails_when=it loses its height, its fixed place from the view's left edge
  // to its right one, its background (code would show through), its place above the sticky number
  // cells, or the rows' 20 px for it; no_claim=that it stays in a web view (headless Chromium and
  // the HUD's own web view, tried by hand outside this suite, kept it in place with the code
  // scrolled sideways)
  test('the note row is 20px high, fixed across the top, opaque and above the number cells, and the rows start under it', () => {
    // Arrange: the page's stylesheet

    // Act
    const note = declarationsOf(css, '#note')
    const num = declarationsOf(css, '.num')
    const rowsUnderNote = declarationsOf(css, '#note + #rows')

    // Assert
    expect(note['position']).toBe('fixed')
    expect([note['top'], note['left'], note['right']]).toEqual(['0', '0', '0'])
    expect(note['height']).toBe('20px')
    expect(note['box-sizing']).toBe('border-box')
    expect(note['background']).toBe('#161b22')
    expect(Number(note['z-index'])).toBeGreaterThan(Number(num['z-index']))
    expect(rowsUnderNote['margin-top']).toBe('20px')
  })

  // Value: protects=the 6 px above the first row of the view and under its last row stay empty, so
  // a preview that opens on a row shows no cut edge of the row before it or after it;
  // fails_when=a band is removed, loses its height, its opaque page colour or its fixed place at
  // the view's edge, takes clicks, drops under the sticky number cells, covers the note, or does
  // not start under the note when there is one; no_claim=how the bands look in a web view
  test('the 6px above the first row and under the last row of the view are empty bands that take no click', () => {
    // Arrange: the page's stylesheet

    // Act
    const bands = declarationsOf(css, '#rows::before, #rows::after')
    const upper = declarationsOf(css, '#rows::before')
    const lower = declarationsOf(css, '#rows::after')
    const upperUnderNote = declarationsOf(css, '#note + #rows::before')
    const num = declarationsOf(css, '.num')
    const note = declarationsOf(css, '#note')

    // Assert
    expect(bands['content']).toBe('""')
    expect(bands['position']).toBe('fixed')
    expect([bands['left'], bands['right']]).toEqual(['0', '0'])
    expect(bands['height']).toBe('6px')
    expect(bands['background']).toBe('#0d1117')
    expect(bands['pointer-events']).toBe('none')
    expect(Number(bands['z-index'])).toBeGreaterThan(Number(num['z-index']))
    expect(Number(bands['z-index'])).toBeLessThan(Number(note['z-index']))
    expect(upper['top']).toBe('0')
    expect(lower['bottom']).toBe('0')
    expect(upperUnderNote['top']).toBe('20px')
  })

  // Value: protects=a notice is two rows of 20 px in the system font, the first at full strength and
  // the second dimmed; fails_when=a notice row's height, font or colour changes, or the HUD's 2 x 20
  // sizing no longer fits; no_claim=how the Japanese text wraps (it never does: white-space is pre)
  test('a notice is two 20px rows in 13px/20px system font, #e6edf3 then #8b949e', () => {
    // Arrange: the page's stylesheet

    // Act
    const row = declarationsOf(css, '.notice-row')
    const title = declarationsOf(css, '.notice-title')
    const hint = declarationsOf(css, '.notice-hint')

    // Assert
    expect(row['height']).toBe('20px')
    expect(row['font']).toBe('13px/20px -apple-system, "Hiragino Sans", sans-serif')
    expect(row['white-space']).toBe('pre')
    expect([title['color'], hint['color']]).toEqual(['#e6edf3', '#8b949e'])
  })

  // Value: protects=a selection (and Command-C) never holds a row number: the number cell cannot be
  // selected, by the unprefixed property and the -webkit- one both, as the page's contract asks;
  // fails_when=either declaration is removed, or the number cell becomes selectable text;
  // no_claim=that a selection is free of the number in a web view (headless Chromium and Playwright's
  // WebKit, run by hand outside this suite, returned the code lines only; the HUD's own web view was not tried)
  test('the number cell is user-select none, with and without the prefix, and sticks to the left', () => {
    // Arrange: the page's stylesheet

    // Act
    const num = declarationsOf(css, '.num')

    // Assert
    expect(num['user-select']).toBe('none')
    expect(num['-webkit-user-select']).toBe('none')
    expect(num['position']).toBe('sticky')
    expect(num['left']).toBe('0')
    expect(num['text-align']).toBe('right')
  })

  // Value: protects=a row number can be read on the page and on a linked row, whose number is the
  // one the reader checks against the link (WCAG AA for text this small is 4.5:1), with and without
  // "Increase contrast"; fails_when=the numbers are dimmed, the page's colour or the tint of a
  // linked row changes so that either ratio falls under 4.5:1, or "Increase contrast" dims them;
  // no_claim=the colours a display shows
  test('a row number has a contrast of 4.5:1 or more on the page and on a linked row', () => {
    // Arrange: the page's colour, and the tint of a linked row laid over it
    const pageColour = channelsOf('#0d1117')
    const linkedRow = tinted(pageColour, [92, 204, 158], 0.13)

    // Act
    const colour = declarationsOf(css, '.num')['color'] ?? ''
    const more =
      /@media \(prefers-contrast: more\) \{\s*\.num \{ color: (#[0-9a-f]{6}); \}/.exec(css)?.[1] ?? ''

    // Assert
    expect(declarationsOf(css, 'html, body')['background']).toBe('#0d1117')
    expect(declarationsOf(css, '.row.linked')['background']).toBe('rgba(92, 204, 158, .13)')
    expect(contrastOf(channelsOf(colour), pageColour)).toBeGreaterThanOrEqual(4.5)
    expect(contrastOf(channelsOf(colour), linkedRow)).toBeGreaterThanOrEqual(4.5)
    expect(colour).toBe('#8b949e')
    expect(more).toBe('#9198a1')
    expect(contrastOf(channelsOf(more), linkedRow)).toBeGreaterThanOrEqual(
      contrastOf(channelsOf(colour), linkedRow),
    )
  })

  // Value: protects=a heading of a Markdown, INI or TOML file can be read on the page and on a linked
  // row: the theme's own blue for it, #1f6feb, reads at 4.1:1 and 3.3:1, so the page states another;
  // fails_when=the page's rule for a heading is removed, or its colour is dimmed so that either
  // ratio falls under 4.5:1; no_claim=the theme's other colours (they are in the theme's file, which
  // this suite does not read; computed by hand from that file on 2026-12-03, each reads at 4.9:1 or
  // more on a linked row), nor the colours a display shows
  test('a heading in the code has a contrast of 4.5:1 or more on the page and on a linked row', () => {
    // Arrange: the page's colour, and the tint of a linked row laid over it
    const pageColour = channelsOf('#0d1117')
    const linkedRow = tinted(pageColour, [92, 204, 158], 0.13)

    // Act
    const colour = declarationsOf(css, '.code .hljs-section')['color'] ?? ''

    // Assert
    expect(contrastOf(channelsOf(colour), pageColour)).toBeGreaterThanOrEqual(4.5)
    expect(contrastOf(channelsOf(colour), linkedRow)).toBeGreaterThanOrEqual(4.5)
    expect(colour).toBe('#58a6ff')
  })

  // Value: protects=a linked row has the tint and, in its number cell, the 3 px bar in #5ccc9e, and
  // the number cell stays opaque (the same tint over the page's colour); fails_when=a colour or the
  // bar's width changes, or the number cell becomes see-through (code would show through it);
  // no_claim=their look on screen
  test('a linked row is tinted rgba(92, 204, 158, .13) and its number cell carries a 3px #5ccc9e bar', () => {
    // Arrange: the page's stylesheet

    // Act
    const linked = declarationsOf(css, '.row.linked')
    const linkedNum = declarationsOf(css, '.row.linked .num')
    const pageStyle = declarationsOf(css, 'html, body')

    // Assert
    expect(linked['background']).toBe('rgba(92, 204, 158, .13)')
    expect(linkedNum['box-shadow']).toBe('inset 3px 0 0 #5ccc9e')
    expect(linkedNum['background']).toBe(
      'linear-gradient(rgba(92, 204, 158, .13), rgba(92, 204, 158, .13)), #0d1117',
    )
    expect(pageStyle['background']).toBe('#0d1117')
  })

  // Value: protects=a row never wraps and the tint reaches the end of what scrolls sideways (the
  // rows' block is as wide as its widest row); fails_when=rows may wrap or the block is only as
  // wide as the view; no_claim=the scroll width in a web view
  test('rows do not wrap and their block is as wide as the widest row', () => {
    // Arrange: the page's stylesheet

    // Act
    const rows = declarationsOf(css, '#rows')
    const row = declarationsOf(css, '.row')

    // Assert
    expect(row['white-space']).toBe('pre')
    expect(rows['width']).toBe('max-content')
    expect(rows['min-width']).toBe('100%')
  })
})

describe('the page loads what the HUD gives it, from its own folder', () => {
  // Value: protects=the page's libraries are the ones in its own `vendor/` folder, relative, and it
  // allows nothing from the network, as explainer/note.html does; fails_when=a library is loaded by
  // an absolute or remote URL, or the policy opens a network source; no_claim=that the web view
  // enforces the policy (not tried here)
  test('it links vendor/highlight.js and vendor/highlight.css by relative paths under the note page policy', () => {
    // Arrange
    const codePage = readText(CODE_PAGE)
    const note = readText(CODE_PAGE.replace('code.html', 'note.html'))
    const policy = /<meta http-equiv="Content-Security-Policy" content="[^"]*">/

    // Act
    const sources = Array.from(codePage.matchAll(/(?:src|href)="([^"]+)"/g), (found) => found[1])

    // Assert
    expect(sources).toEqual(['vendor/highlight.css', 'vendor/highlight.js'])
    expect(policy.exec(codePage)?.[0]).toBe(policy.exec(note)?.[0])
  })
})
