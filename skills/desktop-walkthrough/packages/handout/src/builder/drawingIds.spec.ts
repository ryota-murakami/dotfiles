import { expect, test } from 'vitest'

import { ownDrawingIds } from './drawingIds'

const page = (n: number) => ({ n, title: '図', section: '', markdown: '', built: `pages/00${n}.html` })

test('two pages whose drawings both call a gradient paint0 each keep their own: an id is a name for the whole Handout', () => {
  // Arrange
  const drawing =
    '<svg><defs><linearGradient id="paint0"></linearGradient></defs><rect fill="url(#paint0)"></rect></svg>'

  // Act
  const first = ownDrawingIds(page(1), drawing)
  const third = ownDrawingIds(page(3), drawing)

  // Assert
  expect(first).toBe(
    '<svg><defs><linearGradient id="p1-s1-paint0"></linearGradient></defs><rect fill="url(#p1-s1-paint0)"></rect></svg>',
  )
  expect(third).toBe(
    '<svg><defs><linearGradient id="p3-s1-paint0"></linearGradient></defs><rect fill="url(#p3-s1-paint0)"></rect></svg>',
  )
})

test('two drawings on one page with the same ids are told apart too', () => {
  // Arrange
  const drawing = '<svg><clipPath id="clip0"></clipPath><g clip-path="url(#clip0)"></g></svg>'

  // Act
  const named = ownDrawingIds(page(2), `<p>${drawing}</p><p>${drawing}</p>`)

  // Assert
  expect(named).toBe(
    '<p><svg><clipPath id="p2-s1-clip0"></clipPath><g clip-path="url(#p2-s1-clip0)"></g></svg></p>' +
      '<p><svg><clipPath id="p2-s2-clip0"></clipPath><g clip-path="url(#p2-s2-clip0)"></g></svg></p>',
  )
})

test('every way a drawing refers to its own parts follows the new name: a style, a quoted url, an href, an ARIA list', () => {
  // Arrange
  const drawing =
    '<svg aria-labelledby="title note"><title id="title">図</title><desc id="note">説明</desc>' +
    '<linearGradient id="base"></linearGradient><linearGradient id="warm" href="#base"></linearGradient>' +
    '<path id="curve"></path><text><textPath xlink:href="#curve">道</textPath></text>' +
    '<rect style="fill: url(\'#warm\'); stroke: url(#base)" filter="url( #blur )"></rect><filter id="blur"></filter></svg>'

  // Act
  const named = ownDrawingIds(page(4), drawing)

  // Assert
  expect(named).toBe(
    '<svg aria-labelledby="p4-s1-title p4-s1-note"><title id="p4-s1-title">図</title><desc id="p4-s1-note">説明</desc>' +
      '<linearGradient id="p4-s1-base"></linearGradient><linearGradient id="p4-s1-warm" href="#p4-s1-base"></linearGradient>' +
      '<path id="p4-s1-curve"></path><text><textPath xlink:href="#p4-s1-curve">道</textPath></text>' +
      '<rect style="fill: url(#p4-s1-warm); stroke: url(#p4-s1-base)" filter="url(#p4-s1-blur)"></rect><filter id="p4-s1-blur"></filter></svg>',
  )
})

test('a diagram page.html drew keeps its ids: mermaid names its parts after the diagram already', () => {
  // Arrange
  const diagram =
    '<div class="diagram"><svg id="p2-d1"><marker id="p2-d1_pointEnd"></marker><path marker-end="url(#p2-d1_pointEnd)"></path></svg></div>'

  // Act
  const named = ownDrawingIds(page(2), diagram)

  // Assert
  expect(named).toBe(diagram)
})

test('ids outside a drawing, a reference to an id the drawing does not hold, and the drawing’s own id stay as written', () => {
  // Arrange
  const content =
    '<h2 id="setup">準備</h2><svg id="figure"><rect id="box" fill="url(#elsewhere)"></rect><a href="#setup"><text>準備へ</text></a></svg>'

  // Act
  const named = ownDrawingIds(page(5), content)

  // Assert
  expect(named).toBe(
    '<h2 id="setup">準備</h2><svg id="figure"><rect id="p5-s1-box" fill="url(#elsewhere)"></rect><a href="#setup"><text>準備へ</text></a></svg>',
  )
})

test('a page without a drawing of its own goes on exactly as it was', () => {
  // Arrange
  const content = '<p id="lead">本文</p><img src="data:image/png;base64,iVBORw0KGgo=">'

  // Act
  const named = ownDrawingIds(page(1), content)

  // Assert
  expect(named).toBe(content)
})

test('a reference spelled URL(…) follows the new name too, and an empty id leaves href="#" alone', () => {
  // Arrange
  const drawing =
    '<svg><linearGradient id="paint0"></linearGradient><g id=""></g><rect fill="URL(#paint0)"></rect><a href="#"><text>上へ</text></a></svg>'

  // Act
  const named = ownDrawingIds(page(6), drawing)

  // Assert
  expect(named).toBe(
    '<svg><linearGradient id="p6-s1-paint0"></linearGradient><g id=""></g><rect fill="url(#p6-s1-paint0)"></rect><a href="#"><text>上へ</text></a></svg>',
  )
})
