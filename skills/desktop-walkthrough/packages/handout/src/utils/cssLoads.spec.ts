import { expect, test } from 'vitest'

import { cssLoads, cssUrls } from './cssLoads'

test('a url spelled with CSS escapes is found like a plain one', () => {
  // Arrange
  const css = 'a { background: u\\72l(one.png) } b { background: \\55 RL("two.png") }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['one.png', 'two.png'])
})

test('the strings of an image-set and of @import load too; a reference within the document loads nothing', () => {
  // Arrange
  const css =
    '@import "theme.css"; a { fill: url(#gradient); background: image-set("small.png" 1x, url(large.png) 2x) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['large.png', 'small.png', 'theme.css'])
})

test('a url that is never closed is read to the end of the text, where CSS ends it', () => {
  // Arrange
  const css = 'a { background: url("open.png'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['open.png'])
})

test('a target loses the tabs and line feeds a URL reader drops, escaped ones included', () => {
  // Arrange
  const css = 'a { background: url("im\\a age.png") } b { background: url(da\tta:image/png;base64,iVBOR) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['image.png', 'data:image/png;base64,iVBOR'])
})

test('an @import whose string follows at once or after a comment loads like one after a space', () => {
  // Arrange
  const css = '@import/**/"theme.css"; @import"print.css"; @import /* "left-out.css" */ url(third.css);'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['third.css', 'theme.css', 'print.css'])
})

test('an escaped quote is part of a target and never ends it: the picture is still found', () => {
  // Arrange
  const css = 'a { background: url("\\22 picture.png") } b { background: url(clo\\29 sed.png) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['"picture.png', 'clo)sed.png'])
})

test('a no-break space before a # stays, so the target is an address to load, not a marker of the document', () => {
  // Arrange
  const css = 'a { fill: url("\\a0 #arrow") } b { fill: url("\\a #marker") }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual([' #arrow'])
})

test('a parenthesis inside a comment does not end an image-set: its picture is still found', () => {
  // Arrange
  const css = 'a { background: image-set(/* ) */ "https://example.test/p.png" 1x) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['https://example.test/p.png'])
})

test('the format an image-set names for a picture is no file: only the picture loads', () => {
  // Arrange
  const css =
    'a { background: image-set("photo.avif" type("image/avif") 1x, url(photo.png) type("image/png") 2x) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['photo.png', 'photo.avif'])
})

test('a string inside another function of an image-set still loads: only a type() names a format', () => {
  // Arrange
  const css = 'a { background: image-set(cross-fade("first.png", "second.png") 1x) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['first.png', 'second.png'])
})

test('data written where an image-set names a format is still told, so that it is checked like any other', () => {
  // Arrange
  const css = 'a { background: image-set("photo.png" type(" data:image/png;base64,iVBOR") 1x) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['photo.png', 'data:image/png;base64,iVBOR'])
})

test('data spelled with an escaped tab where an image-set names a format is still told: a URL reader drops the tab', () => {
  // Arrange
  const css = 'a { background: image-set("photo.png" type("da\\9 ta:image/png;base64,iVBOR") 1x) }'

  // Act
  const loads = cssLoads(css)

  // Assert
  expect(loads).toEqual(['photo.png', 'data:image/png;base64,iVBOR'])
})

test('every url() is told with its place in the text, however it is spelled; one with more than its address inside is left out', () => {
  // Arrange
  const written = 'fill: url(#a); stroke: u\\72l( "#b" ); mask: url("m.svg" format("x"))'

  // Act
  const { css, urls } = cssUrls(written)

  // Assert
  expect(css).toBe('fill: url(#a); stroke: u\\72l( "#b" ); mask: url("m.svg" format("x"))')
  expect(urls).toEqual([
    { start: 6, end: 13, target: '#a' },
    { start: 23, end: 36, target: '#b' },
  ])
})

test('the places of url() refer to the text with its line breaks as CSS reads them', () => {
  // Arrange: a carriage return and a line feed are one line feed to CSS
  const written = 'fill:\r\nurl(#a)'

  // Act
  const { css, urls } = cssUrls(written)

  // Assert
  expect(css).toBe('fill:\nurl(#a)')
  expect(urls).toEqual([{ start: 6, end: 13, target: '#a' }])
})
