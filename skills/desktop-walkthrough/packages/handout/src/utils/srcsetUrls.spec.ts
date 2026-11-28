import { expect, test } from 'vitest'

import { srcsetUrls } from './srcsetUrls'

test('each candidate of a srcset gives its address, without its descriptor', () => {
  // Arrange
  const srcset = 'small.png 1x, large.png 2x,\n wide.png 480w'

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual(['small.png', 'large.png', 'wide.png'])
})

test('a candidate that ends with a comma has no descriptor: the next address follows at once', () => {
  // Arrange
  const srcset = 'first.png, second.png'

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual(['first.png', 'second.png'])
})

test('a comma inside an address is part of it, as in a data URI', () => {
  // Arrange
  const srcset = 'shot.png 1x,data:image/png;base64,iVBOR 2x'

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual(['shot.png', 'data:image/png;base64,iVBOR'])
})

test('a comma inside a descriptor’s parentheses does not start a candidate', () => {
  // Arrange
  const srcset = 'first.png calc(1x, 2x), second.png 2x'

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual(['first.png', 'second.png'])
})

test('a srcset of white space and commas alone names nothing', () => {
  // Arrange
  const srcset = ' , ,\t'

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual([])
})

test('parentheses in a descriptor do not nest: the first ) closes them, and the candidate after the next comma is found', () => {
  // Arrange
  const srcset = 'first.png ((x), second.png 2x'

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual(['first.png', 'second.png'])
})

test('a srcset whose address holds a long run of commas is read in time that grows with its length', () => {
  // Arrange: a run a pattern for "commas at the end" would try from each of its commas
  const srcset = `first.png${','.repeat(400_000)}x 1x, second.png 2x`

  // Act
  const urls = srcsetUrls(srcset)

  // Assert
  expect(urls).toEqual([`first.png${','.repeat(400_000)}x`, 'second.png'])
})
