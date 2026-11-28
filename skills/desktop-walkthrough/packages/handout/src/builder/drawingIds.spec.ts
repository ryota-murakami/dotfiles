import { expect, test } from 'vitest'

import { idsOf, ownDrawingIds } from './drawingIds'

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

test('a drawing that takes its gradient from another drawing on the page still finds it', () => {
  // Arrange: one drawing holds the gradient for the page, a second one paints with it
  const content =
    '<svg width="0" height="0"><linearGradient id="brand"></linearGradient></svg>' +
    '<svg><rect fill="url(#brand)"></rect></svg>'

  // Act
  const named = ownDrawingIds(page(2), content)

  // Assert
  expect(named).toBe(
    '<svg width="0" height="0"><linearGradient id="p2-s1-brand"></linearGradient></svg>' +
      '<svg><rect fill="url(#p2-s1-brand)"></rect></svg>',
  )
})

test('a drawing without the id takes the first drawing’s part when two hold it, as it did on the page alone', () => {
  // Arrange
  const content =
    '<svg><pattern id="dots"></pattern></svg>' +
    '<svg><pattern id="dots"></pattern><rect fill="url(#dots)"></rect></svg>' +
    '<svg><rect fill="url(#dots)"></rect></svg>'

  // Act
  const named = ownDrawingIds(page(9), content)

  // Assert
  expect(named).toBe(
    '<svg><pattern id="p9-s1-dots"></pattern></svg>' +
      '<svg><pattern id="p9-s2-dots"></pattern><rect fill="url(#p9-s2-dots)"></rect></svg>' +
      '<svg><rect fill="url(#p9-s1-dots)"></rect></svg>',
  )
})

test('the text around a drawing still reaches the drawing’s parts: a link, an ARIA list, a style that clips by one', () => {
  // Arrange
  const content =
    '<p><a href="#second-step">二つ目の手順へ</a></p>' +
    '<figure aria-labelledby="flow-title"><svg><title id="flow-title">流れ</title><clipPath id="round"></clipPath><g id="second-step"></g></svg></figure>' +
    '<div style="clip-path: url(#round)">角を丸めた枠</div>'

  // Act
  const named = ownDrawingIds(page(7), content)

  // Assert
  expect(named).toBe(
    '<p><a href="#p7-s1-second-step">二つ目の手順へ</a></p>' +
      '<figure aria-labelledby="p7-s1-flow-title"><svg><title id="p7-s1-flow-title">流れ</title><clipPath id="p7-s1-round"></clipPath><g id="p7-s1-second-step"></g></svg></figure>' +
      '<div style="clip-path: url(#p7-s1-round)">角を丸めた枠</div>',
  )
})

test('an id the text has before a drawing does stays the text’s: only that drawing’s own references follow its part', () => {
  // Arrange
  const content =
    '<h2 id="overview">概要</h2><p><a href="#overview">概要へ</a></p>' +
    '<svg><g id="overview"></g><a href="#overview"><text>図の概要</text></a></svg>' +
    '<svg><a href="#overview"><text>概要へ戻る</text></a></svg>'

  // Act
  const named = ownDrawingIds(page(8), content)

  // Assert
  expect(named).toBe(
    '<h2 id="overview">概要</h2><p><a href="#overview">概要へ</a></p>' +
      '<svg><g id="p8-s1-overview"></g><a href="#p8-s1-overview"><text>図の概要</text></a></svg>' +
      '<svg><a href="#overview"><text>概要へ戻る</text></a></svg>',
  )
})

test('a part is never given an id the page already holds: its name gets a number, and its reference follows', () => {
  // Arrange: the text holds the very id the gradient would be renamed to
  const content =
    '<p id="p1-s1-paint0">本文</p><svg><linearGradient id="paint0"></linearGradient><rect fill="url(#paint0)"></rect></svg>'

  // Act
  const named = ownDrawingIds(page(1), content)

  // Assert
  expect(named).toBe(
    '<p id="p1-s1-paint0">本文</p><svg><linearGradient id="p1-s1-paint0-2"></linearGradient><rect fill="url(#p1-s1-paint0-2)"></rect></svg>',
  )
})

test('a reference CSS spells with escapes follows the new name: in the id, in the word url, in a quoted address', () => {
  // Arrange
  const drawing =
    '<svg><linearGradient id="paint0"></linearGradient><clipPath id="my clip"></clipPath>' +
    '<rect fill="url(#p\\61int0)" stroke="u\\72l(#paint0)" clip-path="url(\'#my\\20 clip\')"></rect></svg>'

  // Act
  const named = ownDrawingIds(page(3), drawing)

  // Assert
  expect(named).toBe(
    '<svg><linearGradient id="p3-s1-paint0"></linearGradient><clipPath id="p3-s1-my clip"></clipPath>' +
      '<rect fill="url(#p3-s1-paint0)" stroke="url(#p3-s1-paint0)" clip-path="url(&quot;#p3-s1-my clip&quot;)"></rect></svg>',
  )
})

test('a link written with percent escapes still reaches its part: an escaped letter, and a Japanese id as Markdown writes it', () => {
  // Arrange: the third link's escape is cut off, so it is no id of the page
  const content =
    '<p><a href="#%73tep">手順へ</a> <a href="#%E8%A9%B3%E7%B4%B0">詳細へ</a> <a href="#%E0%A4%A">切れたリンク</a></p>' +
    '<svg><g id="step"></g><g id="詳細"></g></svg>'

  // Act
  const named = ownDrawingIds(page(1), content)

  // Assert
  expect(named).toBe(
    '<p><a href="#p1-s1-step">手順へ</a> <a href="#p1-s1-詳細">詳細へ</a> <a href="#%E0%A4%A">切れたリンク</a></p>' +
      '<svg><g id="p1-s1-step"></g><g id="p1-s1-詳細"></g></svg>',
  )
})

test('an attribute whose text only looks like CSS stays exactly as written', () => {
  // Arrange: a label and a title that explain the reference, a Windows path, and a url() inside a
  // CSS comment and inside a string
  const drawing =
    '<svg><linearGradient id="paint0"></linearGradient>' +
    '<rect aria-label="Use url(#paint0)" title="url(#paint0) で塗る" data-source="C:\\figures\\url(#paint0)"' +
    ' fill="url(#paint0)" style="/* url(#paint0) */ content: \'url(#paint0)\'"></rect></svg>'

  // Act
  const named = ownDrawingIds(page(2), drawing)

  // Assert
  expect(named).toBe(
    '<svg><linearGradient id="p2-s1-paint0"></linearGradient>' +
      '<rect aria-label="Use url(#paint0)" title="url(#paint0) で塗る" data-source="C:\\figures\\url(#paint0)"' +
      ' fill="url(#p2-s1-paint0)" style="/* url(#paint0) */ content: \'url(#paint0)\'"></rect></svg>',
  )
})

test('a part is never given an id another page holds: the pages of a Handout share one document', () => {
  // Arrange: page 1's text holds the very id page 2's gradient would be renamed to
  const firstPage = '<p id="p2-s1-paint0">本文</p>'
  const secondPage =
    '<svg><linearGradient id="paint0"></linearGradient><rect fill="url(#paint0)"></rect></svg>'
  const taken = new Set([...idsOf(firstPage), ...idsOf(secondPage)])

  // Act
  const named = ownDrawingIds(page(2), secondPage, taken)

  // Assert
  expect(named).toBe(
    '<svg><linearGradient id="p2-s1-paint0-2"></linearGradient><rect fill="url(#p2-s1-paint0-2)"></rect></svg>',
  )
})

test('the ids of a page are read as written, in order, without the empty ones', () => {
  // Arrange
  const content = '<h2 id="setup">準備</h2><p id="">本文</p><svg id="figure"><rect id="box"></rect></svg>'

  // Act
  const ids = idsOf(content)

  // Assert
  expect(ids).toEqual(['setup', 'figure', 'box'])
})

test('an ARIA list that names no part of a drawing stays exactly as written, its spacing too', () => {
  // Arrange: two ids of the text, a tab and a line break between them
  const content =
    '<p id="lead">前置き</p><p id="note">注記</p><div aria-labelledby="lead\t\n note"><svg><rect id="box"></rect></svg></div>'

  // Act
  const named = ownDrawingIds(page(4), content)

  // Assert
  expect(named).toBe(
    '<p id="lead">前置き</p><p id="note">注記</p><div aria-labelledby="lead\t\n note"><svg><rect id="p4-s1-box"></rect></svg></div>',
  )
})
