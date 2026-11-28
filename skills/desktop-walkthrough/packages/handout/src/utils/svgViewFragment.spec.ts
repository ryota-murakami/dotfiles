import { expect, test } from 'vitest'

import { svgViewFragment } from './svgViewFragment'

test('a fragment that names a view of a drawing is carried: an id, or a view spelled out', () => {
  // Arrange
  const addresses = [
    'figure.svg#detail',
    'figure.svg#svgView(viewBox(0,0,10,10))',
    'figure.svg#svgView(viewBox(0,0,1e+2,10))',
    'data:image/svg+xml;base64,PHN2Zy8+#left-half',
  ]

  // Act
  const fragments = addresses.map(svgViewFragment)

  // Assert
  expect(fragments).toEqual([
    '#detail',
    '#svgView(viewBox(0,0,10,10))',
    '#svgView(viewBox(0,0,1e+2,10))',
    '#left-half',
  ])
})

test('an address without a fragment, or with one that is no view, carries nothing', () => {
  // Arrange
  const addresses = [
    'figure.svg',
    'figure.svg#',
    'figure.svg#"><script>alert(1)</script>',
    'figure.svg#svgView(viewBox(0,0,10,10))<b>',
    `figure.svg#${'a'.repeat(300)}`,
  ]

  // Act
  const fragments = addresses.map(svgViewFragment)

  // Assert
  expect(fragments).toEqual(['', '', '', '', ''])
})
