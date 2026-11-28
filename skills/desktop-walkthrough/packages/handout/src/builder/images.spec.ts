import { brotliCompressSync, deflateSync } from 'node:zlib'

import { afterEach, expect, test, vi } from 'vitest'

import type { HostReply, HostRequest } from '../contract'
import { woff, woff2 } from './fixtures/fonts'
import type { HostPort } from './host'
import { createImageLedger, embedImages } from './images'

/** A host whose files are the given map (path → base64); it records every path asked for. */
function hostWithFiles(files: Record<string, string>): HostPort & { asked: string[] } {
  const asked: string[] = []
  const host = async (request: HostRequest): Promise<HostReply> => {
    if (request.type !== 'read') throw new Error(`unexpected ${request.type}`)
    asked.push(request.path)
    const base64 = files[request.path]
    return base64 === undefined ? { type: 'unreadable', message: 'no such file' } : { type: 'file', base64 }
  }
  return Object.assign(host, { asked })
}

afterEach(() => {
  vi.restoreAllMocks()
})

const page = (markdown: string) => ({
  n: 3,
  title: '画面',
  section: '確認',
  markdown,
  built: 'pages/003.html',
})

test('an image beside the page is embedded, so the Handout works as one file', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const html = '<p><img src="shot.png" alt="一覧の画面"></p>'

  // Act
  const result = await embedImages(page('![一覧の画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result).toEqual({
    html: '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" alt="一覧の画面"></p>',
    diagnostics: [],
  })
})

test('an image named by absolute path or file link is read from that path', async () => {
  // Arrange
  const host = hostWithFiles({ '/Users/u/Desktop/a b.jpg': '/9j/4AAQ', '/tmp/c.svg': 'PHN2Zy8+' })
  const html = '<p><img src="/Users/u/Desktop/a%20b.jpg"><img src="file:///tmp/c.svg"></p>'

  // Act
  const result = await embedImages(page(''), html, '/r', host, createImageLedger())

  // Assert
  expect(result.html).toBe(
    '<p><img src="data:image/jpeg;base64,/9j/4AAQ"><img src="data:image/svg+xml;base64,PHN2Zy8+"></p>',
  )
  expect(host.asked).toEqual(['/Users/u/Desktop/a b.jpg', '/tmp/c.svg'])
})

test('a missing image stops the export at the line that names it', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html = '<p><img src="/tmp/screenshot-1.png" alt="画面"></p>'

  // Act
  const result = await embedImages(
    page('# 画面\n\n![画面](/tmp/screenshot-1.png)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics).toEqual([
    {
      code: 'HANDOUT_IMAGE',
      message: 'page 3:3: the image /tmp/screenshot-1.png could not be read: no such file',
      page: 3,
      line: 3,
    },
  ])
})

test('an image from the web stops the export: the Handout loads nothing from outside', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html = '<p><img src="https://cdn.test/logo.png"></p>'

  // Act
  const result = await embedImages(
    page('![](https://cdn.test/logo.png)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics).toEqual([
    {
      code: 'HANDOUT_IMAGE',
      message: 'page 3:1: the image https://cdn.test/logo.png is not a local file',
      page: 3,
      line: 1,
    },
  ])
  expect(host.asked).toEqual([])
})

test('a file the Handout cannot show as an image stops the export, judged by its bytes', async () => {
  // Arrange
  const host = hostWithFiles({ '/r/pages/notes.pdf': 'JVBERi0=' })
  const html = '<p><img src="notes.pdf"></p>'

  // Act
  const result = await embedImages(page('<img src="notes.pdf">\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image notes.pdf is not an image: its bytes are not png, jpeg, gif, webp, avif or svg',
  ])
})

test('a page without images goes on exactly as rendered', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html =
    '<svg id="p3-d1"><foreignObject width="70" height="24"><div>書き出す</div></foreignObject></svg>'

  // Act
  const result = await embedImages(page(''), html, '/r', host, createImageLedger())

  // Assert
  expect(result).toEqual({ html, diagnostics: [] })
})

test('an image with a short name is located at the line that writes it as an image, not at any line with its letters', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html = '<p><img src="x"></p>'

  // Act
  const result = await embedImages(
    page('# 画面\n\nexport const x = 1\n\n<img src="x">\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.line)).toEqual([5])
})

/** Base64 of a text, as the host sends file contents. */
function toBase64(text: string): string {
  return btoa(String.fromCharCode(...new TextEncoder().encode(text)))
}

// A fake signature is assembled at run time so secret scanners do not flag this public file.
const SIGNATURE = '0f3a'.repeat(16)

test('a file named like an image whose bytes are not one stops the export instead of shipping its contents', async () => {
  // Arrange
  const host = hostWithFiles({ '/r/pages/shot.png': toBase64('{"error":"the link expired"}') })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result).toEqual({
    html,
    diagnostics: [
      {
        code: 'HANDOUT_IMAGE',
        message:
          'page 3:1: the image shot.png is not an image: its bytes are not png, jpeg, gif, webp, avif or svg',
        page: 3,
        line: 1,
      },
    ],
  })
})

test('an image saved under the wrong extension is embedded as the type its bytes are', async () => {
  // Arrange
  const host = hostWithFiles({ '/r/pages/shot.png': '/9j/4AAQ' })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result).toEqual({ html: '<p><img src="data:image/jpeg;base64,/9j/4AAQ"></p>', diagnostics: [] })
})

test('an SVG carrying a signed link in its metadata stops the export as a secret, never printing it', async () => {
  // Arrange
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><metadata>https://docs.test/a?signature=${SIGNATURE}</metadata></svg>`
  const host = hostWithFiles({ '/r/pages/flow.svg': toBase64(svg) })
  const html = '<p><img src="flow.svg"></p>'

  // Act
  const result = await embedImages(page('![流れ](flow.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics).toEqual([
    {
      code: 'HANDOUT_SECRET',
      message:
        'page 3:1: the image flow.svg carries a secret shape (signed-url-parameter); remove the value from the file',
      page: 3,
      line: 1,
    },
  ])
  expect(JSON.stringify(result.diagnostics)).not.toContain(SIGNATURE)
})

test('an image written into the page as data is checked like a file: an SVG with a signed link stops the export', async () => {
  // Arrange
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><desc>https://docs.test/a?signature=${SIGNATURE}</desc></svg>`
  const source = `data:image/svg+xml;base64,${toBase64(svg)}`
  const host = hostWithFiles({})
  const html = `<p><img src="${source}"></p>`

  // Act
  const result = await embedImages(page(`<img src="${source}">\n`), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.line])).toEqual([
    ['HANDOUT_SECRET', 1],
  ])
})

test('an image path with a broken %-escape stops the export with a reason instead of an exception', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html = '<p><img src="shot%zz.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot%zz.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image shot%zz.png has a malformed %-escape in its path',
  ])
  expect(host.asked).toEqual([])
})

test('an image an inline SVG draws is embedded too, so the finished file shows it under its CSP', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const html = '<svg viewBox="0 0 10 10"><image href="shot.png" width="10" height="10"></image></svg>'

  // Act
  const result = await embedImages(
    page('<svg viewBox="0 0 10 10"><image href="shot.png"/></svg>\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result).toEqual({
    html: '<svg viewBox="0 0 10 10"><image href="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" width="10" height="10"></image></svg>',
    diagnostics: [],
  })
})

// An AWS access key id of the documented example shape, assembled at run time like the values above
const ACCESS_KEY_ID = ['AKIA', 'IOSFODNN7EXAMPLE'].join('')

/** Base64 of some bytes, as the host sends file contents. */
function bytesToBase64(bytes: Uint8Array): string {
  return btoa(Array.from(bytes, (byte) => String.fromCharCode(byte)).join(''))
}

/** A PNG made of the signature and the given chunks (type, data); CRCs are left zero, as nothing here reads them. */
function pngWith(chunks: Array<[string, Uint8Array]>): Uint8Array {
  const parts: number[] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
  for (const [type, data] of [...chunks, ['IEND', new Uint8Array()] as [string, Uint8Array]]) {
    parts.push(
      (data.length >>> 24) & 0xff,
      (data.length >>> 16) & 0xff,
      (data.length >>> 8) & 0xff,
      data.length & 0xff,
    )
    parts.push(...Array.from(type, (character) => character.charCodeAt(0)), ...data, 0, 0, 0, 0)
  }
  return new Uint8Array(parts)
}

test('a picture without an image extension is embedded by what its bytes are', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/capture':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const html = '<p><img src="capture"></p>'

  // Act
  const result = await embedImages(page('![画面](capture)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result).toEqual({
    html: '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>',
    diagnostics: [],
  })
})

test('a data URL whose base64 padding is percent-escaped (%3D) is read as the picture it is, not refused', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html =
    '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg%3D%3D"></p>'

  // Act
  const result = await embedImages(
    page('![画面](data:image/png;base64,…)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics).toEqual([])
  expect(host.asked).toEqual([])
})

test('an SVG that spells a key with character references stops the export, as the drawing shows it decoded', async () => {
  // Arrange
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><text>&#65;${ACCESS_KEY_ID.slice(1)}</text></svg>`
  const host = hostWithFiles({ '/r/pages/key.svg': toBase64(svg) })
  const html = '<p><img src="key.svg"></p>'

  // Act
  const result = await embedImages(page('![鍵](key.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics).toEqual([
    {
      code: 'HANDOUT_SECRET',
      message:
        'page 3:1: the image key.svg carries a secret shape (aws-access-key-id); remove the value from the file',
      page: 3,
      line: 1,
    },
  ])
})

test('an SVG link whose signature follows &amp;amp; stops the export, as an XML reader decodes it', async () => {
  // Arrange
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><a href="https://docs.test/a?expires=1&amp;signature=${SIGNATURE}"><text>メモ</text></a></svg>`
  const host = hostWithFiles({ '/r/pages/link.svg': toBase64(svg) })
  const html = '<p><img src="link.svg"></p>'

  // Act
  const result = await embedImages(page('![メモ](link.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image link.svg carries a secret shape (signed-url-parameter); remove the value from the file',
    ],
  ])
})

test('a key an SVG splits across the spans of one text stops the export', async () => {
  // Arrange
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><text>${ACCESS_KEY_ID.slice(0, 4)}<tspan>${ACCESS_KEY_ID.slice(4)}</tspan></text></svg>`
  const host = hostWithFiles({ '/r/pages/split.svg': toBase64(svg) })
  const html = '<p><img src="split.svg"></p>'

  // Act
  const result = await embedImages(page('![図](split.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.code)).toEqual(['HANDOUT_SECRET'])
})

test('an SVG that is not well-formed XML stops the export: its text cannot be checked, and no browser shows it', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/broken.svg': toBase64('<svg xmlns="http://www.w3.org/2000/svg"><text>未完</svg>'),
  })
  const html = '<p><img src="broken.svg"></p>'

  // Act
  const result = await embedImages(page('![図](broken.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image broken.svg is not a well-formed SVG: a browser would not show it either',
  ])
})

test('a key in a PNG’s text metadata stops the export: the bytes travel with the picture', async () => {
  // Arrange
  const png = pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]])
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(png) })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics).toEqual([
    {
      code: 'HANDOUT_SECRET',
      message:
        'page 3:1: the image shot.png carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
      page: 3,
      line: 1,
    },
  ])
  expect(JSON.stringify(result.diagnostics)).not.toContain(ACCESS_KEY_ID)
})

test('a key in a PNG’s compressed text metadata stops the export once it is inflated', async () => {
  // Arrange
  const compressed = deflateSync(new TextEncoder().encode(`URL https://docs.test/a?signature=${SIGNATURE}`))
  const zTXt = new Uint8Array([...new TextEncoder().encode('Comment'), 0, 0, ...compressed])
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(pngWith([['zTXt', zTXt]])) })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image shot.png carries a secret shape (signed-url-parameter) in its metadata; save the picture again without it',
    ],
  ])
})

test('a key in UTF-16 metadata of a JPEG (as Windows writes comments) stops the export', async () => {
  // Arrange
  const utf16 = Array.from(ACCESS_KEY_ID, (character) => [character.charCodeAt(0), 0]).flat()
  const jpeg = new Uint8Array([
    0xff,
    0xd8,
    0xff,
    0xe1,
    0x00,
    0x30,
    ...new TextEncoder().encode('Exif'),
    0,
    0,
    0x20,
    ...utf16,
    0,
    0,
  ])
  const host = hostWithFiles({ '/r/pages/photo.jpg': bytesToBase64(jpeg) })
  const html = '<p><img src="photo.jpg"></p>'

  // Act
  const result = await embedImages(page('![写真](photo.jpg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.code)).toEqual(['HANDOUT_SECRET'])
})

test('an image written into the page as data larger than 20 MB stops the export before it is decoded', async () => {
  // Arrange
  const source = `data:image/png;base64,${'A'.repeat(28 * 1024 * 1024)}`
  const host = hostWithFiles({})
  const html = `<p><img src="${source}"></p>`

  // Act
  const result = await embedImages(
    page('<img src="data:image/png;base64,…">\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.code)).toEqual(['HANDOUT_IMAGE'])
  expect(result.diagnostics[0]?.message).toContain('is larger than 20 MB, the most a Handout embeds')
})

test('a picture shown on two pages is read once for the whole export', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const ledger = createImageLedger()
  const html = '<p><img src="shot.png"></p>'

  // Act
  await embedImages(page('![画面](shot.png)\n'), html, '/r', host, ledger)
  const second = await embedImages({ ...page('![画面](shot.png)\n'), n: 4 }, html, '/r', host, ledger)

  // Assert
  expect(host.asked).toEqual(['/r/pages/shot.png'])
  expect(second.html).toBe(
    '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>',
  )
})

test('pictures past the export’s total stop it, naming the one that crossed the line', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/a.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    '/r/pages/b.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  // Each picture is 67 bytes: the first fits in 100, the second crosses it
  const ledger = createImageLedger(100)
  const html = '<p><img src="a.png"><img src="b.png"></p>'

  // Act
  const result = await embedImages(page('![一](a.png)\n![二](b.png)\n'), html, '/r', host, ledger)

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:2: the image b.png would take the pictures of the Handout past 100 bytes in all: use fewer or smaller pictures',
  ])
})

test('a file link to another computer is refused without reading a local file of the same path', async () => {
  // Arrange
  const host = hostWithFiles({
    '/share/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const html = '<p><img src="file://fileserver/share/shot.png"></p>'

  // Act
  const result = await embedImages(
    page('![画面](file://fileserver/share/shot.png)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image file://fileserver/share/shot.png names a file on another computer: copy the picture to this Mac and point at it there',
  ])
  expect(host.asked).toEqual([])
})

test('an SVG image naming its picture twice (href and xlink:href) has both checked', async () => {
  // Arrange
  const hidden = `<svg xmlns="http://www.w3.org/2000/svg"><desc>${ACCESS_KEY_ID}</desc></svg>`
  const host = hostWithFiles({
    '/r/pages/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const html = `<svg viewBox="0 0 10 10"><image href="shot.png" xlink:href="data:image/svg+xml;base64,${toBase64(hidden)}"></image></svg>`

  // Act
  const result = await embedImages(page(''), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.code)).toEqual(['HANDOUT_SECRET'])
})

test('a signed link a JPEG keeps in its XMP with an escaped & stops the export, as an XMP reader decodes it', async () => {
  // Arrange
  const xmp = `<x:xmpmeta><rdf:Description dc:source="https://docs.test/a?expires=1&amp;signature=${SIGNATURE}"/></x:xmpmeta>`
  const jpeg = new Uint8Array([
    0xff,
    0xd8,
    0xff,
    0xe1,
    0x00,
    0x10,
    ...new TextEncoder().encode(`http://ns.adobe.com/xap/1.0/\0${xmp}`),
  ])
  const host = hostWithFiles({ '/r/pages/photo.jpg': bytesToBase64(jpeg) })
  const html = '<p><img src="photo.jpg"></p>'

  // Act
  const result = await embedImages(page('![写真](photo.jpg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image photo.jpg carries a secret shape (signed-url-parameter) in its metadata; save the picture again without it',
    ],
  ])
})

test('a screenshot an SVG carries inside it is checked like one on its own: a key in its metadata stops the export', async () => {
  // Arrange
  const png = pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]])
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><image href="data:image/png;base64,${bytesToBase64(png)}" width="10" height="10"/></svg>`
  const host = hostWithFiles({ '/r/pages/diagram.svg': toBase64(svg) })
  const html = '<p><img src="diagram.svg"></p>'

  // Act
  const result = await embedImages(page('![図](diagram.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image diagram.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    ],
  ])
})

test('an image written into the page as data is embedded as its checked bytes alone: no other text of the source travels', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html =
    '<p><img src="data:image/png;name=&quot;x&quot;;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>'

  // Act
  const result = await embedImages(
    page('<img src="data:image/png;base64,…">\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result).toEqual({
    html: '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>',
    diagnostics: [],
  })
})

test('once the pictures pass the total, the files after them are not read at all', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/a.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    '/r/pages/b.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    '/r/pages/c.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  // Each picture is 67 bytes: the first fits in 100, the second crosses it
  const ledger = createImageLedger(100)
  const html = '<p><img src="a.png"><img src="b.png"><img src="c.png"></p>'

  // Act
  const result = await embedImages(
    page('![一](a.png)\n![二](b.png)\n![三](c.png)\n'),
    html,
    '/r',
    host,
    ledger,
  )

  // Assert
  expect(host.asked).toEqual(['/r/pages/a.png', '/r/pages/b.png'])
  expect(result.diagnostics.map((diagnostic) => diagnostic.line)).toEqual([2, 3])
})

test('compressed metadata that cannot be inflated stops the export: its text could not be checked', async () => {
  // Arrange
  const zTXt = new Uint8Array([...new TextEncoder().encode('Comment'), 0, 0, 1, 2, 3, 4])
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(pngWith([['zTXt', zTXt]])) })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image shot.png carries compressed text that cannot be checked for secrets (broken); save the picture again without its metadata',
  ])
})

test('compressed metadata whose chunks inflate past 20 MB together stops the export, however small each one is', async () => {
  // Arrange
  const chunk = new Uint8Array([
    ...new TextEncoder().encode('Comment'),
    0,
    0,
    ...deflateSync(new Uint8Array(12 * 1024 * 1024)),
  ])
  const host = hostWithFiles({
    '/r/pages/shot.png': bytesToBase64(
      pngWith([
        ['zTXt', chunk],
        ['zTXt', chunk],
      ]),
    ),
  })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image shot.png carries compressed text that cannot be checked for secrets (too-large); save the picture again without its metadata',
  ])
})

test('a key in a PNG’s compressed color profile stops the export: the profile is text a reader can recover', async () => {
  // Arrange
  const iCCP = new Uint8Array([
    ...new TextEncoder().encode('ICC'),
    0,
    0,
    ...deflateSync(new TextEncoder().encode(`desc ${ACCESS_KEY_ID}`)),
  ])
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(pngWith([['iCCP', iCCP]])) })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.code)).toEqual(['HANDOUT_SECRET'])
})

test('the ledger counts the raster pictures embedded, whose pixels no check reads', async () => {
  // Arrange
  const host = hostWithFiles({
    '/r/pages/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    '/r/pages/flow.svg': 'PHN2Zy8+',
  })
  const ledger = createImageLedger()
  const html = '<p><img src="shot.png"><img src="flow.svg"><img src="shot.png"></p>'

  // Act
  await embedImages(page(''), html, '/r', host, ledger)

  // Assert
  expect(ledger.rasterPictures).toBe(2)
})

test('a file: link with a single slash names a local file like file:///', async () => {
  // Arrange
  const host = hostWithFiles({
    '/tmp/shot.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  })
  const html = '<p><img src="file:/tmp/shot.png"></p>'

  // Act
  const result = await embedImages(
    page('![画面](file:/tmp/shot.png)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result).toEqual({
    html: '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>',
    diagnostics: [],
  })
})

test('an SVG that draws a picture by linking it stops the export: a picture shown as an image loads no link', async () => {
  // Arrange
  const svg = '<svg xmlns="http://www.w3.org/2000/svg"><image href="shot.png" width="10" height="10"/></svg>'
  const host = hostWithFiles({ '/r/pages/linked.svg': toBase64(svg) })
  const html = '<p><img src="linked.svg"></p>'

  // Act
  const result = await embedImages(page('![図](linked.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image linked.svg draws a picture it links to (shot.png), which it cannot show inside the Handout: embed that picture in the SVG',
  ])
})

test('an SVG that draws a shape from another file with <use> stops the export: a picture shown as an image loads no file', async () => {
  // Arrange
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg"><symbol id="own"/><use href="#own"/><use href="parts.svg#symbol"/></svg>'
  const host = hostWithFiles({ '/r/pages/reused.svg': toBase64(svg) })
  const html = '<p><img src="reused.svg"></p>'

  // Act
  const result = await embedImages(page('![図](reused.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image reused.svg draws a picture it links to (parts.svg#symbol), which it cannot show inside the Handout: embed that picture in the SVG',
  ])
})

test('an SVG that loads a picture through a style or an HTML image stops the export like a linked <image>', async () => {
  // Arrange
  const styled =
    '<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10" style="fill: url(texture.png)"/></svg>'
  const labelled =
    '<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><img xmlns="http://www.w3.org/1999/xhtml" src="shot.png"/></foreignObject></svg>'
  const host = hostWithFiles({
    '/r/pages/styled.svg': toBase64(styled),
    '/r/pages/labelled.svg': toBase64(labelled),
  })
  const html = '<p><img src="styled.svg"><img src="labelled.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](styled.svg)\n![二](labelled.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image styled.svg draws a picture it links to (texture.png), which it cannot show inside the Handout: embed that picture in the SVG',
    'page 3:2: the image labelled.svg draws a picture it links to (shot.png), which it cannot show inside the Handout: embed that picture in the SVG',
  ])
})

test('a picture written as percent-encoded data (%89PNG…) is embedded as its bytes', async () => {
  // Arrange
  const host = hostWithFiles({})
  const html = '<p><img src="data:image/png,%89PNG%0D%0A%1A%0A"></p>'

  // Act
  const result = await embedImages(
    page('<img src="data:image/png,…">\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result).toEqual({
    html: '<p><img src="data:image/png;base64,iVBORw0KGgo="></p>',
    diagnostics: [],
  })
})

test('a key in the text of an SVG saved as UTF-16 stops the export like one in a UTF-8 SVG', async () => {
  // Arrange
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><text>${ACCESS_KEY_ID}</text></svg>`
  const utf16 = new Uint8Array([
    0xff,
    0xfe,
    ...Array.from(svg).flatMap((character) => [character.charCodeAt(0), 0]),
  ])
  const host = hostWithFiles({ '/r/pages/key.svg': bytesToBase64(utf16) })
  const html = '<p><img src="key.svg"></p>'

  // Act
  const result = await embedImages(page('![鍵](key.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics).toEqual([
    {
      code: 'HANDOUT_SECRET',
      message:
        'page 3:1: the image key.svg carries a secret shape (aws-access-key-id); remove the value from the file',
      page: 3,
      line: 1,
    },
  ])
})

test('a key at the end of a PNG text chunk stops the export even when the CRC after it starts with a letter', async () => {
  // Arrange
  const text = new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)
  const png = pngWith([['tEXt', text]])
  // The chunk's real CRC (0x72EF62F0) starts with "r", which runs into the key read as text
  png.set([0x72, 0xef, 0x62, 0xf0], 8 + 8 + text.length)
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(png) })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image shot.png carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a key at the start of a GIF comment stops the export even when the length byte before it is a letter', async () => {
  // Arrange
  // The comment is 65 bytes long: its length byte is "A", which runs into the key read as text
  const comment = Array.from(`${ACCESS_KEY_ID} is the deploy key`.padEnd(65, '.'), (character) =>
    character.charCodeAt(0),
  )
  const screen = [0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00]
  const gif = new Uint8Array([...screen, 0x21, 0xfe, comment.length, ...comment, 0x00, 0x3b])
  const host = hostWithFiles({ '/r/pages/flow.gif': bytesToBase64(gif) })
  const html = '<p><img src="flow.gif"></p>'

  // Act
  const result = await embedImages(page('![流れ](flow.gif)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image flow.gif carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a key at the start of a JPEG comment stops the export even when the length byte before it is a digit', async () => {
  // Arrange
  // 46 bytes of text: the segment's length (48, its own 2 bytes counted) ends in 0x30, "0"
  const comment = Array.from(`${ACCESS_KEY_ID} rotate`.padEnd(46, '.'), (character) =>
    character.charCodeAt(0),
  )
  const jpeg = new Uint8Array([0xff, 0xd8, 0xff, 0xfe, 0x00, comment.length + 2, ...comment, 0xff, 0xd9])
  const host = hostWithFiles({ '/r/pages/photo.jpg': bytesToBase64(jpeg) })
  const html = '<p><img src="photo.jpg"></p>'

  // Act
  const result = await embedImages(page('![写真](photo.jpg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image photo.jpg carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

/** A WebP chunk: its type, its size (one byte of it used here, little endian) and its data. */
function webpChunk(type: string, data: number[]): number[] {
  return [...Array.from(type, (character) => character.charCodeAt(0)), data.length & 0xff, 0, 0, 0, ...data]
}

test('a key at the end of a WebP chunk stops the export even when the next chunk type follows it', async () => {
  // Arrange
  const text = Array.from(`key ${ACCESS_KEY_ID}`, (character) => character.charCodeAt(0))
  const body = [
    ...Array.from('WEBP', (character) => character.charCodeAt(0)),
    ...webpChunk('XMP ', text),
    ...webpChunk('EXIF', []),
  ]
  const webp = new Uint8Array([0x52, 0x49, 0x46, 0x46, body.length & 0xff, 0, 0, 0, ...body])
  const host = hostWithFiles({ '/r/pages/shot.webp': bytesToBase64(webp) })
  const html = '<p><img src="shot.webp"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.webp)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image shot.webp carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a key at the start of a PNG chunk cut off by the end of the file still stops the export', async () => {
  // Arrange
  const png = pngWith([['tEXt', new TextEncoder().encode(`${ACCESS_KEY_ID}\0note`)]])
  const cut = png.subarray(0, png.length - 12 - 6)
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(cut) })
  const html = '<p><img src="shot.png"></p>'

  // Act
  const result = await embedImages(page('![画面](shot.png)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image shot.png carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a screenshot an SVG label carries as an HTML image (src or srcset) is checked like one on its own', async () => {
  // Arrange
  const png = pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]])
  const label = (attribute: string) =>
    `<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><img xmlns="http://www.w3.org/1999/xhtml" ${attribute}="data:image/png;base64,${bytesToBase64(png)}"/></foreignObject></svg>`
  const host = hostWithFiles({
    '/r/pages/src.svg': toBase64(label('src')),
    '/r/pages/srcset.svg': toBase64(label('srcset')),
  })
  const html = '<p><img src="src.svg"><img src="srcset.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](src.svg)\n![二](srcset.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image src.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    'page 3:2: the image srcset.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a screenshot an SVG carries counts among the pictures to look at before sharing; a plain drawing does not', async () => {
  // Arrange
  const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='
  const withShot = `<svg xmlns="http://www.w3.org/2000/svg"><image href="data:image/png;base64,${png}" width="1" height="1"/></svg>`
  const plain = '<svg xmlns="http://www.w3.org/2000/svg"><rect width="1" height="1"/></svg>'
  const host = hostWithFiles({
    '/r/pages/shot.svg': toBase64(withShot),
    '/r/pages/plain.svg': toBase64(plain),
  })
  const ledger = createImageLedger()

  // Act
  const result = await embedImages(
    page('![一](shot.svg)\n![二](plain.svg)\n'),
    '<p><img src="shot.svg"><img src="plain.svg"></p>',
    '/r',
    host,
    ledger,
  )

  // Assert
  expect(result.diagnostics).toEqual([])
  expect(ledger.rasterPictures).toBe(1)
})

test('a screenshot an SVG style loads is checked however CSS spells it: an escaped url, a style sheet, an image-set', async () => {
  // Arrange
  const png = pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]])
  const data = `data:image/png;base64,${bytesToBase64(png)}`
  const escaped = `<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10" style="background-image:u\\72l(${data})"/></svg>`
  const sheet = `<svg xmlns="http://www.w3.org/2000/svg"><style>rect { fill: \\75 rl("${data}") }</style><rect width="10" height="10"/></svg>`
  const set = `<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10" style="mask-image: image-set('${data}' 1x)"/></svg>`
  const host = hostWithFiles({
    '/r/pages/escaped.svg': toBase64(escaped),
    '/r/pages/sheet.svg': toBase64(sheet),
    '/r/pages/set.svg': toBase64(set),
  })
  const html = '<p><img src="escaped.svg"><img src="sheet.svg"><img src="set.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](escaped.svg)\n![二](sheet.svg)\n![三](set.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image escaped.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    ],
    [
      'HANDOUT_SECRET',
      'page 3:2: the image sheet.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    ],
    [
      'HANDOUT_SECRET',
      'page 3:3: the image set.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    ],
  ])
})

test('a screenshot an SVG carries under another type’s name is checked by its bytes, as a browser shows it', async () => {
  // Arrange
  const png = bytesToBase64(pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]]))
  const mistyped = `<svg xmlns="http://www.w3.org/2000/svg"><image href="data:application/octet-stream;base64,${png}" width="10" height="10"/></svg>`
  const spaced = `<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10" style="fill: url(data: image/png;base64,${png})"/></svg>`
  const poster = `<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><video xmlns="http://www.w3.org/1999/xhtml" poster="data:;base64,${png}"/></foreignObject></svg>`
  const host = hostWithFiles({
    '/r/pages/mistyped.svg': toBase64(mistyped),
    '/r/pages/spaced.svg': toBase64(spaced),
    '/r/pages/poster.svg': toBase64(poster),
  })
  const html = '<p><img src="mistyped.svg"><img src="spaced.svg"><img src="poster.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](mistyped.svg)\n![二](spaced.svg)\n![三](poster.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image mistyped.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    'page 3:2: the image spaced.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    'page 3:3: the image poster.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a font an SVG carries for its text does not stop the export, and is no picture to look at', async () => {
  // Arrange: a WOFF2 font whose one table holds a family name
  const font = bytesToBase64(
    woff2({
      flavor: 0x00010000,
      tableCount: 1,
      directory: [5, 0x20],
      stream: brotliCompressSync(new TextEncoder().encode('Hand Regular')),
      metadata: new Uint8Array(),
    }),
  )
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><style>@font-face { font-family: Hand; src: url(data:font/woff2;base64,${font}) }</style><text font-family="Hand">図</text></svg>`
  const host = hostWithFiles({ '/r/pages/lettered.svg': toBase64(svg) })
  const ledger = createImageLedger()

  // Act
  const result = await embedImages(
    page('![図](lettered.svg)\n'),
    '<p><img src="lettered.svg"></p>',
    '/r',
    host,
    ledger,
  )

  // Assert
  expect(result.diagnostics).toEqual([])
  expect(ledger.rasterPictures).toBe(0)
})

test('a font an SVG carries with a signed link among its names stops the export as a secret, never printing it', async () => {
  // Arrange: how a TrueType font starts, then a name record stored as UTF-16 (big-endian)
  const signature = '0f3a'.repeat(16)
  const name = `https://fonts.test/f?sig=${signature}`
  const utf16 = Array.from(name).flatMap((character) => [0x00, character.charCodeAt(0)])
  const font = bytesToBase64(new Uint8Array([0x00, 0x01, 0x00, 0x00, 0x00, 0x04, ...utf16]))
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><style>@font-face { font-family: Hand; src: url(data:font/ttf;base64,${font}) }</style><text font-family="Hand">図</text></svg>`
  const host = hostWithFiles({ '/r/pages/lettered.svg': toBase64(svg) })

  // Act
  const result = await embedImages(
    page('![図](lettered.svg)\n'),
    '<p><img src="lettered.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )
  const messages = result.diagnostics.map((diagnostic) => diagnostic.message)

  // Assert
  expect(messages).toEqual([
    'page 3:1: the image lettered.svg carries a secret shape (signed-url-parameter) in a font it carries; save the picture again without it',
  ])
  expect(messages.join('\n')).not.toContain(signature.slice(0, 8))
})

test('data an SVG carries that is neither a picture nor a font stops the export: a style sheet imported as data could load pictures unchecked', async () => {
  // Arrange
  const sheet = toBase64('rect { fill: red }')
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><style>@import url("data:text/css;base64,${sheet}");</style><rect width="10" height="10"/></svg>`
  const host = hostWithFiles({ '/r/pages/imported.svg': toBase64(svg) })
  const html = '<p><img src="imported.svg"></p>'

  // Act
  const result = await embedImages(page('![図](imported.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_IMAGE',
      'page 3:1: the image imported.svg carries data that is neither a picture (png, jpeg, gif, webp, avif or svg) nor a font, which cannot be checked: take it out of the SVG',
    ],
  ])
})

test('an SVG whose style loads a file stops the export however CSS spells it: an escaped url, an @import', async () => {
  // Arrange
  const escaped =
    '<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10" style="fill: u\\72l(texture.png)"/></svg>'
  const imported =
    '<svg xmlns="http://www.w3.org/2000/svg"><style>@import "theme.css";</style><rect width="10" height="10"/></svg>'
  const host = hostWithFiles({
    '/r/pages/escaped.svg': toBase64(escaped),
    '/r/pages/imported.svg': toBase64(imported),
  })
  const html = '<p><img src="escaped.svg"><img src="imported.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](escaped.svg)\n![二](imported.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image escaped.svg draws a picture it links to (texture.png), which it cannot show inside the Handout: embed that picture in the SVG',
    'page 3:2: the image imported.svg draws a picture it links to (theme.css), which it cannot show inside the Handout: embed that picture in the SVG',
  ])
})

test('a screenshot whose data URI an SVG breaks across lines is still checked: a browser drops the line feeds', async () => {
  // Arrange
  const png = bytesToBase64(pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]]))
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><video xmlns="http://www.w3.org/1999/xhtml" poster="da&#10;ta:image/png;base64,${png}"/></foreignObject></svg>`
  const host = hostWithFiles({ '/r/pages/broken.svg': toBase64(svg) })
  const html = '<p><img src="broken.svg"></p>'

  // Act
  const result = await embedImages(page('![図](broken.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image broken.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('a screenshot in a srcset whose candidates are split by a comma alone is still checked', async () => {
  // Arrange
  const png = bytesToBase64(pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]]))
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><img xmlns="http://www.w3.org/1999/xhtml" srcset="data:image/gif;base64,R0lGODlhAQABAAAAACw= 1x,data:image/png;base64,${png} 2x"/></foreignObject></svg>`
  const host = hostWithFiles({ '/r/pages/dense.svg': toBase64(svg) })
  const html = '<p><img src="dense.svg"></p>'

  // Act
  const result = await embedImages(page('![図](dense.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image dense.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
  ])
})

test('an SVG that links a style sheet before its root stops the export: the sheet is neither loaded nor checked', async () => {
  // Arrange
  const sheet = toBase64('rect { fill: red }')
  const svg = `<?xml-stylesheet type="text/css" href="data:text/css;base64,${sheet}"?><svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10"/></svg>`
  const host = hostWithFiles({ '/r/pages/styled.svg': toBase64(svg) })
  const html = '<p><img src="styled.svg"></p>'

  // Act
  const result = await embedImages(page('![図](styled.svg)\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_IMAGE',
      'page 3:1: the image styled.svg links a style sheet (<?xml-stylesheet?>), which a Handout neither loads nor checks: write its rules in a <style> of the SVG',
    ],
  ])
})

test('an SVG label that names its picture only in srcset stops the export: the picture would be missing from the Handout', async () => {
  // Arrange
  const byImage =
    '<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><img xmlns="http://www.w3.org/1999/xhtml" srcset="small.png 1x, large.png 2x"/></foreignObject></svg>'
  const bySource =
    '<svg xmlns="http://www.w3.org/2000/svg"><foreignObject width="10" height="10"><picture xmlns="http://www.w3.org/1999/xhtml"><source srcset="wide.png 800w"/></picture></foreignObject></svg>'
  const host = hostWithFiles({
    '/r/pages/by-image.svg': toBase64(byImage),
    '/r/pages/by-source.svg': toBase64(bySource),
  })
  const html = '<p><img src="by-image.svg"><img src="by-source.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](by-image.svg)\n![二](by-source.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image by-image.svg draws a picture it links to (small.png), which it cannot show inside the Handout: embed that picture in the SVG',
    'page 3:2: the image by-source.svg draws a picture it links to (wide.png), which it cannot show inside the Handout: embed that picture in the SVG',
  ])
})

test('an SVG whose gradient, pattern or text path takes a part from another file stops the export: that part would be missing', async () => {
  // Arrange
  const gradient =
    '<svg xmlns="http://www.w3.org/2000/svg"><linearGradient id="warm" href="theme.svg#warm"/><rect width="10" height="10" fill="url(#warm)"/></svg>'
  const pattern =
    '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"><pattern id="dots" xlink:href="tiles.svg#dots"/><rect width="10" height="10" fill="url(#dots)"/></svg>'
  const path =
    '<svg xmlns="http://www.w3.org/2000/svg"><text><textPath href="paths.svg#curve">図</textPath></text></svg>'
  const host = hostWithFiles({
    '/r/pages/gradient.svg': toBase64(gradient),
    '/r/pages/pattern.svg': toBase64(pattern),
    '/r/pages/path.svg': toBase64(path),
  })
  const html = '<p><img src="gradient.svg"><img src="pattern.svg"><img src="path.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](gradient.svg)\n![二](pattern.svg)\n![三](path.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image gradient.svg takes a part from a file it links to (theme.svg#warm), which it cannot load inside the Handout: put that part in the SVG itself',
    'page 3:2: the image pattern.svg takes a part from a file it links to (tiles.svg#dots), which it cannot load inside the Handout: put that part in the SVG itself',
    'page 3:3: the image path.svg takes a part from a file it links to (paths.svg#curve), which it cannot load inside the Handout: put that part in the SVG itself',
  ])
})

test('an SVG whose text only mentions a url(…) is embedded: an aria-label or a title is no style that loads a file', async () => {
  // Arrange
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" aria-label="the fill is url(texture.png)"><title>background: url(texture.png)</title><g href="https://license.test/by"><rect width="10" height="10" data-note="url(texture.png)"/></g></svg>'
  const host = hostWithFiles({ '/r/pages/described.svg': toBase64(svg) })

  // Act
  const result = await embedImages(
    page('![図](described.svg)\n'),
    '<p><img src="described.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result).toEqual({
    html: `<p><img src="data:image/svg+xml;base64,${toBase64(svg)}"></p>`,
    diagnostics: [],
  })
})

test('an SVG that names the format of a picture it carries in an image-set is embedded: type("image/png") is no file', async () => {
  // Arrange
  const png = bytesToBase64(pngWith([]))
  const svg = `<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10" style="background-image: image-set(url(data:image/png;base64,${png}) type('image/png') 1x)"/></svg>`
  const host = hostWithFiles({ '/r/pages/typed.svg': toBase64(svg) })
  const ledger = createImageLedger()

  // Act
  const result = await embedImages(
    page('![図](typed.svg)\n'),
    '<p><img src="typed.svg"></p>',
    '/r',
    host,
    ledger,
  )

  // Assert
  expect(result.diagnostics).toEqual([])
  expect(ledger.rasterPictures).toBe(1)
})

test('an SVG whose animation gives a style a file to load stops the export like the style itself', async () => {
  // Arrange
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10"><set attributeName="fill" to="url(theme.svg#warm)"/></rect></svg>'
  const host = hostWithFiles({ '/r/pages/animated.svg': toBase64(svg) })

  // Act
  const result = await embedImages(
    page('![図](animated.svg)\n'),
    '<p><img src="animated.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image animated.svg draws a picture it links to (theme.svg#warm), which it cannot show inside the Handout: embed that picture in the SVG',
  ])
})

test('a screenshot an SVG carries where no style is read (an aria-label) is still checked: a key in its metadata stops the export', async () => {
  // Arrange
  const png = pngWith([['tEXt', new TextEncoder().encode(`Comment\0${ACCESS_KEY_ID}`)]])
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" aria-label="url(data:image/png;base64,${bytesToBase64(png)})"><rect width="10" height="10"/></svg>`
  const host = hostWithFiles({ '/r/pages/labelled-data.svg': toBase64(svg) })

  // Act
  const result = await embedImages(
    page('![図](labelled-data.svg)\n'),
    '<p><img src="labelled-data.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image labelled-data.svg carries a picture that carries a secret shape (aws-access-key-id) in its metadata; save the picture again without it',
    ],
  ])
})

/** An SVG that carries PICTURE (a PNG's bytes) as the data of an <image>. */
function svgCarrying(picture: Uint8Array): string {
  return `<svg xmlns="http://www.w3.org/2000/svg"><image href="data:image/png;base64,${bytesToBase64(picture)}" width="10" height="10"/></svg>`
}

test('a cut-off picture an SVG carries stops the export: the drawing would show with a hole where it is', async () => {
  // Arrange: the browser decodes the whole picture and refuses the one cut after 20 bytes
  const whole = pngWith([['tEXt', new TextEncoder().encode('Comment\0whole')]])
  const cutOff = whole.slice(0, 20)
  const decode = vi.spyOn(HTMLImageElement.prototype, 'decode').mockImplementation(function (
    this: HTMLImageElement,
  ) {
    return this.src === `data:image/png;base64,${bytesToBase64(cutOff)}`
      ? Promise.reject(new Error('EncodingError'))
      : Promise.resolve()
  })
  const host = hostWithFiles({
    '/r/pages/whole.svg': toBase64(svgCarrying(whole)),
    '/r/pages/cut.svg': toBase64(svgCarrying(cutOff)),
  })
  const html = '<p><img src="whole.svg"><img src="cut.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](whole.svg)\n![二](cut.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_IMAGE',
      'page 3:2: the image cut.svg carries a picture that the browser cannot decode (it is cut off or damaged): save that picture again and put it back into the SVG',
    ],
  ])
  expect(decode).toHaveBeenCalledTimes(2)
})

test('a picture a page shows is not decoded while it is checked: the finished Handout decodes it where it is shown', async () => {
  // Arrange
  const decode = vi.spyOn(HTMLImageElement.prototype, 'decode').mockResolvedValue()
  const host = hostWithFiles({ '/r/pages/shot.png': bytesToBase64(pngWith([])) })

  // Act
  const result = await embedImages(
    page('![画面](shot.png)\n'),
    '<p><img src="shot.png"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics).toEqual([])
  expect(decode).not.toHaveBeenCalled()
})

/** An SVG whose text is set in FONT, carried as data under the type DECLARED. */
function svgLetteredIn(font: Uint8Array, declared: string): string {
  return `<svg xmlns="http://www.w3.org/2000/svg"><style>@font-face { font-family: Hand; src: url(data:${declared};base64,${bytesToBase64(font)}) }</style><text font-family="Hand">図</text></svg>`
}

test('a key in a table or the metadata a WOFF font stores compressed stops the export: it is inflated and read', async () => {
  // Arrange
  const text = new TextEncoder().encode(`Copyright ${ACCESS_KEY_ID} `.repeat(4))
  const inTable = woff(deflateSync(text), text.length, new Uint8Array())
  const plainTable = new TextEncoder().encode('Hand Regular')
  const inMetadata = woff(plainTable, plainTable.length, deflateSync(text))
  const host = hostWithFiles({
    '/r/pages/table.svg': toBase64(svgLetteredIn(inTable, 'font/woff')),
    '/r/pages/metadata.svg': toBase64(svgLetteredIn(inMetadata, 'font/woff')),
  })
  const html = '<p><img src="table.svg"><img src="metadata.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](table.svg)\n![二](metadata.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image table.svg carries a secret shape (aws-access-key-id) in a font it carries; save the picture again without it',
    ],
    [
      'HANDOUT_SECRET',
      'page 3:2: the image metadata.svg carries a secret shape (aws-access-key-id) in a font it carries; save the picture again without it',
    ],
  ])
})

test('a key in the tables a WOFF2 font compresses stops the export: the stream is inflated and read', async () => {
  // Arrange
  const font = woff2({
    flavor: 0x00010000,
    tableCount: 1,
    directory: [5, 0x20],
    stream: brotliCompressSync(new TextEncoder().encode(`Copyright ${ACCESS_KEY_ID} `)),
    metadata: new Uint8Array(),
  })
  const host = hostWithFiles({ '/r/pages/lettered.svg': toBase64(svgLetteredIn(font, 'font/woff2')) })

  // Act
  const result = await embedImages(
    page('![図](lettered.svg)\n'),
    '<p><img src="lettered.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_SECRET',
      'page 3:1: the image lettered.svg carries a secret shape (aws-access-key-id) in a font it carries; save the picture again without it',
    ],
  ])
})

test('fonts one drawing carries that inflate past 20 MB together stop the export, however small each one is', async () => {
  // Arrange: two fonts of a few kilobytes, each with one table that inflates to 12 MB
  const firstTable = new Uint8Array(12 * 1024 * 1024)
  const secondTable = new Uint8Array(12 * 1024 * 1024 + 1)
  const first = bytesToBase64(woff(deflateSync(firstTable), firstTable.length, new Uint8Array()))
  const second = bytesToBase64(woff(deflateSync(secondTable), secondTable.length, new Uint8Array()))
  const drawing = `<svg xmlns="http://www.w3.org/2000/svg"><style>@font-face { font-family: Hand; src: url(data:font/woff;base64,${first}) } @font-face { font-family: Brush; src: url(data:font/woff;base64,${second}) }</style><text font-family="Hand">図</text></svg>`
  const host = hostWithFiles({ '/r/pages/lettered.svg': toBase64(drawing) })

  // Act
  const result = await embedImages(
    page('![図](lettered.svg)\n'),
    '<p><img src="lettered.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image lettered.svg carries a font whose compressed text cannot be checked for secrets (too-large): carry the font as OTF or TTF, or leave it out',
  ])
})

test('a picture inside a drawing inflates within the drawing’s limit: with the drawing’s font past 20 MB, the export stops', async () => {
  // Arrange: a font whose table inflates to 12 MB, and a PNG whose compressed text inflates to 12 MB
  const table = new Uint8Array(12 * 1024 * 1024)
  const font = bytesToBase64(woff(deflateSync(table), table.length, new Uint8Array()))
  const comment = new Uint8Array([
    ...new TextEncoder().encode('Comment'),
    0,
    0,
    ...deflateSync(new Uint8Array(12 * 1024 * 1024)),
  ])
  const picture = bytesToBase64(pngWith([['zTXt', comment]]))
  const drawing = `<svg xmlns="http://www.w3.org/2000/svg"><style>@font-face { font-family: Hand; src: url(data:font/woff;base64,${font}) }</style><image href="data:image/png;base64,${picture}"/></svg>`
  const host = hostWithFiles({ '/r/pages/nested.svg': toBase64(drawing) })

  // Act
  const result = await embedImages(
    page('![図](nested.svg)\n'),
    '<p><img src="nested.svg"></p>',
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => diagnostic.message)).toEqual([
    'page 3:1: the image nested.svg carries a picture that carries compressed text that cannot be checked for secrets (too-large); save the picture again without its metadata',
  ])
})

test('a font whose compressed parts cannot be found or inflated stops the export: its text could not be checked', async () => {
  // Arrange: a WOFF2 cut after its signature, and one whose stream is no Brotli data
  const cutOff = new Uint8Array([0x77, 0x4f, 0x46, 0x32, 0x00, 0x01, 0x00, 0x00])
  const broken = woff2({
    flavor: 0x00010000,
    tableCount: 1,
    directory: [5, 0x20],
    stream: new Uint8Array([0xff, 0xff, 0xff, 0xff]),
    metadata: new Uint8Array(),
  })
  const host = hostWithFiles({
    '/r/pages/cut.svg': toBase64(svgLetteredIn(cutOff, 'font/woff2')),
    '/r/pages/broken.svg': toBase64(svgLetteredIn(broken, 'font/woff2')),
  })
  const html = '<p><img src="cut.svg"><img src="broken.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](cut.svg)\n![二](broken.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  expect(result.diagnostics.map((diagnostic) => [diagnostic.code, diagnostic.message])).toEqual([
    [
      'HANDOUT_IMAGE',
      'page 3:1: the image cut.svg carries a font that is cut off or not laid out as a WOFF font, so its text cannot be checked for secrets: carry the font as OTF or TTF, or leave it out',
    ],
    [
      'HANDOUT_IMAGE',
      'page 3:2: the image broken.svg carries a font whose compressed text cannot be checked for secrets (broken): carry the font as OTF or TTF, or leave it out',
    ],
  ])
})

test('a drawing shown through one of its views keeps that view in the Handout: the fragment goes with the embedded drawing', async () => {
  // Arrange
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10"><view id="detail" viewBox="10 0 10 10"/><rect width="20" height="10"/></svg>'
  const host = hostWithFiles({ '/r/pages/figure.svg': toBase64(svg) })
  const html =
    '<p><img src="figure.svg#detail"><img src="figure.svg#svgView(viewBox(0,0,10,10))"><img src="figure.svg"></p>'

  // Act
  const result = await embedImages(
    page('![一](figure.svg#detail)\n![二](figure.svg#svgView(viewBox(0,0,10,10)))\n![三](figure.svg)\n'),
    html,
    '/r',
    host,
    createImageLedger(),
  )

  // Assert
  const embedded = `data:image/svg+xml;base64,${toBase64(svg)}`
  expect(result).toEqual({
    html: `<p><img src="${embedded}#detail"><img src="${embedded}#svgView(viewBox(0,0,10,10))"><img src="${embedded}"></p>`,
    diagnostics: [],
  })
  expect(host.asked).toEqual(['/r/pages/figure.svg'])
})

test('a drawing written into the page as data with a view after it is embedded with that view, where it was refused as undecodable', async () => {
  // Arrange
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10"><view id="detail" viewBox="10 0 10 10"/></svg>'
  const html = `<p><img src="data:image/svg+xml;base64,${toBase64(svg)}#detail"></p>`

  // Act
  const result = await embedImages(page('本文\n'), html, '/r', hostWithFiles({}), createImageLedger())

  // Assert
  expect(result).toEqual({
    html: `<p><img src="data:image/svg+xml;base64,${toBase64(svg)}#detail"></p>`,
    diagnostics: [],
  })
})

test('a fragment that is no view, and any fragment of a raster picture, stays behind: the embedded picture is its checked bytes alone', async () => {
  // Arrange
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10"><rect width="20" height="10"/></svg>'
  const png = bytesToBase64(pngWith([]))
  const host = hostWithFiles({ '/r/pages/figure.svg': toBase64(svg), '/r/pages/shot.png': png })
  const html = '<p><img src="figure.svg#a b&quot;onload=&quot;x"><img src="shot.png#detail"></p>'

  // Act
  const result = await embedImages(page('本文\n'), html, '/r', host, createImageLedger())

  // Assert
  expect(result).toEqual({
    html: `<p><img src="data:image/svg+xml;base64,${toBase64(svg)}"><img src="data:image/png;base64,${png}"></p>`,
    diagnostics: [],
  })
})
