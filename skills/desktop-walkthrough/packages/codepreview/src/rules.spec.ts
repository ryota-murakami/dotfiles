import { describe, expect, test } from 'vitest'

import { hljs, vendoredHighlightDigest, type Hljs } from './hljs'
import { DW_SCRIPT, readText } from './pages'
import { loadRules } from './rules'

const { languageOf, rowsHtml, splitHighlighted } = loadRules()

/** The rows of a file as the preview draws them: the grammar its path's extension names, the real highlight.js. */
const rowsOf = (path: string, text: string) => rowsHtml(text, languageOf(path, hljs), hljs)

describe('a file is cut into rows without losing what a token is', () => {
  // Value: protects=a block comment over several rows is drawn as a comment on each of its rows, not
  // only on the first; fails_when=a row after the first loses the span that was open at the line break;
  // no_claim=highlight.js and its colours (the HTML here is written by hand), and any layout
  test('a comment over three rows keeps its comment span on each of the three rows', () => {
    // Arrange
    const html = 'x <span class="hljs-comment">/* one\ntwo\nthree */</span> y'

    // Act
    const rows = splitHighlighted(html)

    // Assert
    expect(rows).toEqual([
      'x <span class="hljs-comment">/* one</span>',
      '<span class="hljs-comment">two</span>',
      '<span class="hljs-comment">three */</span> y',
    ])
  })

  // Value: protects=a span inside a span (a template literal with an expression over two rows) is
  // closed and opened again in the same order on the next row; fails_when=the elements are reopened
  // innermost first, or only the outer one is, which would colour the second row wrongly or leave a
  // closing tag with no start; no_claim=highlight.js (the HTML is written by hand)
  test('two nested spans over a line break are closed on the first row and opened again, outer first, on the second', () => {
    // Arrange
    const html = '<span class="hljs-string">`a <span class="hljs-subst">${x\ny}</span> z`</span>'

    // Act
    const rows = splitHighlighted(html)

    // Assert
    expect(rows).toEqual([
      '<span class="hljs-string">`a <span class="hljs-subst">${x</span></span>',
      '<span class="hljs-string"><span class="hljs-subst">y}</span> z`</span>',
    ])
  })

  // Value: protects=a span with two classes (highlight.js writes `hljs-title function_`) is reopened
  // with both; fails_when=the attributes are rebuilt from the first class only, or dropped;
  // no_claim=highlight.js (the HTML is written by hand)
  test('a span with two classes is reopened on the next row with both of them', () => {
    // Arrange
    const html = '<span class="hljs-title function_">a\nb</span>'

    // Act
    const rows = splitHighlighted(html)

    // Assert
    expect(rows).toEqual([
      '<span class="hljs-title function_">a</span>',
      '<span class="hljs-title function_">b</span>',
    ])
  })

  // Value: protects=an empty line in the middle of a file is a row of its own, so every row after it
  // keeps the number the link names; fails_when=empty rows are dropped (all later rows shift up),
  // or a comment that runs through the empty line stops being a comment there;
  // no_claim=highlight.js (the HTML is written by hand)
  test('an empty line in the middle of a file is a row of its own, also inside a comment', () => {
    // Arrange
    const plain = 'a\n\nb'
    const comment = '<span class="hljs-comment">/* a\n\nb */</span>'

    // Act
    const plainRows = splitHighlighted(plain)
    const commentRows = splitHighlighted(comment)

    // Assert
    expect(plainRows).toEqual(['a', '', 'b'])
    expect(commentRows).toEqual([
      '<span class="hljs-comment">/* a</span>',
      '<span class="hljs-comment"></span>',
      '<span class="hljs-comment">b */</span>',
    ])
  })

  // Value: protects=a file with Windows line ends shows the same rows as one with Unix line ends and
  // no stray carriage return at the end of a row, also when the carriage return is the last character
  // inside a span; fails_when=a carriage return stays in the row (the HTML parser would turn it into
  // a second line of the row), or the carriage return inside a span is taken for a lone one;
  // no_claim=highlight.js (the HTML is written by hand)
  test('a file with CRLF line ends gives the rows of an LF file, with no carriage return left', () => {
    // Arrange
    const plain = 'a\r\nb\r\n'
    const insideSpan = '<span class="hljs-comment">// x\r</span>\ny\r\n'

    // Act
    const plainRows = splitHighlighted(plain)
    const spanRows = splitHighlighted(insideSpan)

    // Assert
    expect(plainRows).toEqual(['a', 'b'])
    expect(spanRows).toEqual(['<span class="hljs-comment">// x</span>', 'y'])
  })

  // Value: protects=a carriage return that is no part of a line break never makes a row two lines
  // high (the preview's rows are all 20 px); fails_when=it stays raw in the HTML, which the parser
  // turns into a line break, or it is taken for a line break and every later row number shifts;
  // no_claim=how a web view draws the character (jsdom draws nothing)
  test('a carriage return in the middle of a line stays in its row as a character reference', () => {
    // Arrange
    const html = 'a\rb\nc'

    // Act
    const rows = splitHighlighted(html)

    // Assert
    expect(rows).toEqual(['a&#13;b', 'c'])
  })

  // Value: protects=a file that ends with a line break has as many rows as lines, and the last line
  // break starts no row; fails_when=an empty row appears after the last line (the preview shows a
  // row number the link cannot name, and the number cell widens), or the last line without a line
  // break is lost; no_claim=highlight.js (the HTML is written by hand)
  test.each([
    { name: 'a last line with a line break', html: 'a\nb\n', expected: ['a', 'b'] },
    { name: 'a last line without a line break', html: 'a\nb', expected: ['a', 'b'] },
    { name: 'an empty last line before the last line break', html: 'a\n\n', expected: ['a', ''] },
    { name: 'a file that is one line break', html: '\n', expected: [''] },
    { name: 'an empty file', html: '', expected: [] },
  ])('$name gives the rows of its lines and no row after the last line break', ({ html, expected }) => {
    // Arrange: the case

    // Act
    const rows = splitHighlighted(html)

    // Assert
    expect(rows).toEqual(expected)
  })

  // Value: protects=a "<" that starts no tag never reaches the page as markup; fails_when=it is kept
  // raw (the HTML parser would start an element with whatever follows); no_claim=highlight.js, which
  // escapes every "<" of a file itself (this is the second line of defence)
  test('a less-than sign that starts no tag is kept as text', () => {
    // Arrange
    const html = 'a < b'

    // Act
    const rows = splitHighlighted(html)

    // Assert
    expect(rows).toEqual(['a &lt; b'])
  })
})

describe('the language of a file is its extension, when highlight.js knows it', () => {
  // Value: protects=the extensions of the files that links point at get a grammar (tsx and jsx are
  // aliases, yml is YAML); fails_when=an extension that highlight.js resolves is refused, or the
  // answer is something highlight.js does not resolve to the same grammar;
  // no_claim=the 36 grammars of the real vendored build are all there (only these are tried), and
  // that other builds know the same aliases
  test.each([
    { path: 'src/board/Board.tsx', extension: 'tsx', grammar: 'TypeScript' },
    { path: 'src/api/client.ts', extension: 'ts', grammar: 'TypeScript' },
    { path: 'lib/Parser.php', extension: 'php', grammar: 'php' },
    { path: '.github/workflows/ci.yml', extension: 'yml', grammar: 'YAML' },
    { path: 'docs/README.md', extension: 'md', grammar: 'Markdown' },
    { path: 'src/legacy.js', extension: 'js', grammar: 'JavaScript' },
  ])('$path is read as $extension, the $grammar grammar', ({ path, extension, grammar }) => {
    // Arrange: the real highlight.js of the vendored release

    // Act
    const language = languageOf(path, hljs)

    // Assert
    expect(language).toBe(extension)
    expect(hljs.getLanguage(extension)?.name).toBe(grammar)
  })

  // Value: protects=an upper-case extension is read as its lower-case one; fails_when=the extension
  // is compared as written, so Board.TSX shows as plain text; no_claim=nothing about the grammar
  // (the real highlight.js only answers whether it knows the extension)
  test('an upper-case extension is read as the lower-case one', () => {
    // Arrange: the real highlight.js of the vendored release

    // Act
    const language = languageOf('src/Board.TSX', hljs)

    // Assert
    expect(language).toBe('tsx')
  })

  // Value: protects=a file highlight.js has no grammar for (neon) is shown as plain text, not
  // highlighted by a guess; fails_when=an unknown extension gets some grammar, or the question
  // throws; no_claim=that a neon grammar will never be added (the vendored build has none)
  test('an extension that highlight.js does not know gives no language', () => {
    // Arrange: the real highlight.js of the vendored release

    // Act
    const language = languageOf('config/common.neon', hljs)

    // Assert
    expect(language).toBeNull()
  })

  // Value: protects=a path with no extension is plain text; fails_when=a dot in a folder name or a
  // file name that is only a dot-name (.env) is taken for an extension, or the whole file name is
  // looked up as one; no_claim=nothing about files that do have an extension
  test.each([
    { path: 'Makefile', why: 'a file name with no dot' },
    { path: 'scripts/Makefile', why: 'a file in a folder' },
    { path: 'v1.2/Makefile', why: 'a dot in a folder name only' },
    { path: '.env', why: 'a name that is only a leading dot' },
    { path: 'notes.', why: 'a name that ends with the dot' },
  ])('$path ($why) gives no language', ({ path }) => {
    // Arrange: the real highlight.js of the vendored release

    // Act
    const language = languageOf(path, hljs)

    // Assert
    expect(language).toBeNull()
  })

  // Value: protects=a page whose highlight.js did not load still gets an answer; fails_when=a missing
  // library makes the question throw; no_claim=that the page then draws plain text (a drawing spec does)
  test('no highlight.js gives no language', () => {
    // Arrange: nothing

    // Act
    const language = languageOf('src/a.ts', undefined)

    // Assert
    expect(language).toBeNull()
  })
})

describe('the rows of a file, with the real highlight.js of the vendored release', () => {
  // Value: protects=a .ts, a .tsx and a .php file are coloured (a keyword has its own span);
  // fails_when=the grammar is not found, the extension is read wrongly, or the file is not
  // highlighted at all; no_claim=colours (a stylesheet) and the other tokens of each grammar
  test.each([
    {
      name: 'a .ts file',
      path: 'src/api/client.ts',
      text: 'export const answer: number = 42\n',
      keyword: '<span class="hljs-keyword">const</span>',
    },
    {
      name: 'a .tsx file',
      path: 'src/board/Board.tsx',
      text: 'export function Board() {\n  return <div className="board" />\n}\n',
      keyword: '<span class="hljs-keyword">function</span>',
    },
    {
      name: 'a .php file',
      path: 'lib/Parser.php',
      text: '<?php\nfinal class Parser {}\n',
      keyword: '<span class="hljs-keyword">class</span>',
    },
  ])('$name has a keyword span', ({ path, text, keyword }) => {
    // Arrange: the case

    // Act
    const rows = rowsOf(path, text)

    // Assert
    expect(rows.join('\n')).toContain(keyword)
  })

  // Value: protects=a .neon file, which the vendored highlight.js has no grammar for, is shown as
  // its own text with no highlighting at all; fails_when=a guess (highlightAuto) colours it, or
  // its tab and its colon are changed; no_claim=that no neon grammar exists anywhere
  test('a .neon file has no hljs class in any row', () => {
    // Arrange
    const text = 'services:\n\tfoo: Foo\n'

    // Act
    const rows = rowsOf('config/common.neon', text)

    // Assert
    expect(rows).toEqual(['services:', '\tfoo: Foo'])
    expect(rows.join('\n')).not.toContain('hljs-')
  })

  // Value: protects=a row in the middle of a template literal that spans rows is coloured as a
  // string, because the file is highlighted whole and never row by row;
  // fails_when=the file is highlighted row by row, which draws those rows as code; no_claim=the
  // same for the grammars of other languages (only TypeScript is tried)
  test('a row in the middle of a template literal over several rows carries hljs-string', () => {
    // Arrange
    const text = 'const sql = `\n  select *\n  from users\n`\nexport default sql\n'

    // Act
    const rows = rowsOf('src/sql.ts', text)

    // Assert
    expect(rows).toEqual([
      '<span class="hljs-keyword">const</span> sql = <span class="hljs-string">`</span>',
      '<span class="hljs-string">  select *</span>',
      '<span class="hljs-string">  from users</span>',
      '<span class="hljs-string">`</span>',
      '<span class="hljs-keyword">export</span> <span class="hljs-keyword">default</span> sql',
    ])
  })

  // Value: protects=a link names a row by the number of its line, so the preview has as many rows
  // as the file has lines, for a file with and without the last line break, with one line, with
  // Windows line ends and for an empty file, highlighted or not; fails_when=a row is added after the
  // last line break, a last line without one is lost, or a carriage return makes a row;
  // no_claim=files over 1 MiB (dw never reads them)
  test.each([
    { name: 'a last line with a line break', text: 'const a = 1\nconst b = 2\nconst c = 3\n', count: 3 },
    { name: 'a last line without a line break', text: 'const a = 1\nconst b = 2\nconst c = 3', count: 3 },
    { name: 'one line without a line break', text: 'const a = 1', count: 1 },
    { name: 'one line with a line break', text: 'const a = 1\n', count: 1 },
    { name: 'Windows line ends', text: 'const a = 1\r\nconst b = 2\r\n', count: 2 },
    { name: 'an empty file', text: '', count: 0 },
  ])('$name has $count rows, highlighted or plain', ({ text, count }) => {
    // Arrange: the case

    // Act
    const highlighted = rowsOf('src/a.ts', text)
    const plain = rowsOf('src/a.neon', text)

    // Assert
    expect([highlighted.length, plain.length]).toEqual([count, count])
  })

  // Value: protects=text that looks like markup is shown as text in the plain rows;
  // fails_when="&", "<" or ">" is not escaped, so a file's own tags become tags of the page;
  // no_claim=highlight.js's escaping, which is the other way markup is kept out
  test('plain rows escape the three characters that start markup', () => {
    // Arrange
    const text = '<script>alert(1)</script> & <img src=x onerror=1>\n'

    // Act
    const rows = rowsOf('config/common.neon', text)

    // Assert
    expect(rows).toEqual(['&lt;script&gt;alert(1)&lt;/script&gt; &amp; &lt;img src=x onerror=1&gt;'])
  })

  // Value: protects=a file in a markup language, which highlight.js writes with many spans, still
  // reaches the page as text inside spans only; fails_when=its tags come through as tags;
  // no_claim=every grammar (only the HTML one is tried)
  test('a .html file with a script and an image tag is highlighted with no tag of its own', () => {
    // Arrange
    const text = '<script>alert(1)</script>\n<img src=x onerror=alert(1)>\n'

    // Act
    const markup = rowsOf('public/index.html', text).join('\n')

    // Assert
    expect(markup).not.toMatch(/<(script|img)/)
    expect(markup).toContain('&lt;')
  })

  // Value: protects=the code is drawn, as plain text, when a grammar throws on a text (highlight.js
  // can raise "0 width match regex" in its own rules); fails_when=the error reaches the page and the
  // preview shows nothing; no_claim=that real highlight.js throws on any text we know of: the
  // highlighter here is a stand-in that always throws
  test('a highlighter that throws gives the plain rows', () => {
    // Arrange
    const failing: Hljs = {
      getLanguage: () => ({ name: 'TypeScript' }),
      highlight: () => {
        throw new Error('0 width match regex')
      },
    }

    // Act
    const rows = rowsHtml('a < b\nc\n', 'ts', failing)

    // Assert
    expect(rows).toEqual(['a &lt; b', 'c'])
  })

  // Value: protects=a page whose highlight.js did not load still shows every row, as plain text;
  // fails_when=a missing library makes the rows disappear or throw; no_claim=that the page's own
  // script falls back the same way (a drawing spec does)
  test('no highlight.js gives the plain rows', () => {
    // Arrange: nothing

    // Act
    const rows = rowsHtml('let a = 1\nlet b = 2\n', 'ts', undefined)

    // Assert
    expect(rows).toEqual(['let a = 1', 'let b = 2'])
  })
})

describe('the highlight.js these specs run', () => {
  // Value: protects=the specs run against the release that dw vendors, byte for byte, so a pass
  // says something about the web view's highlighter; fails_when=dw's pin moves to another release or
  // file and the devDependency stays (or the other way round); no_claim=that the copy in a state
  // folder on a given machine is intact (dw checks that when it fetches the libraries)
  test('is the file dw pins in its EXPLAIN_VENDOR table', () => {
    // Arrange
    const pin =
      /^highlight\.js\|[^|]*\/@highlightjs\/cdn-assets@([0-9.]+)\/highlight\.min\.js\|([0-9a-f]{64})$/m.exec(
        readText(DW_SCRIPT),
      )

    // Act
    const digest = vendoredHighlightDigest()

    // Assert
    expect(pin?.[1]).toBe('11.12.0')
    expect(digest).toBe(pin?.[2])
  })
})
