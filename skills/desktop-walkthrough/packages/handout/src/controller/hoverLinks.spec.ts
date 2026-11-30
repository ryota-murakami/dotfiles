// Tables, text nodes and tree walkers as a browser has them
// @vitest-environment jsdom
import { afterEach, beforeEach, expect, test, vi } from 'vitest'

import { recordBlock, startHoverLinks, tieTexts } from 'virtual:hover-links'

import { assembleHandout } from '../builder/assemble'
import { startHandout } from './controller'

/** A flowchart as mermaid draws it: boxes with their labels, an arrow with its own. */
const FLOWCHART = `<div class="diagram"><svg viewBox="0 0 100 100"><g class="root">
  <g class="edges"><path data-edge="true" data-id="L_A_B_0" id="arrow"></path></g>
  <g class="edgeLabels"><g class="edgeLabel"><g class="label" data-id="L_A_B_0"><text>6 送る</text></g></g></g>
  <g class="nodes"><g class="node" id="box-1"><text>① 一覧</text></g><g class="node" id="box-2"><text>② 詳細</text></g>
    <g class="node" id="numbered"><text>5 保存する</text></g></g>
</g></svg></div>`

/** A sequence diagram as mermaid draws it: ② alone in its coloured box, ③ and ④ together in another. */
const SEQUENCE = `<div class="diagram"><svg viewBox="0 0 400 100">
  <g><rect class="rect" id="frame-2" x="0" width="80"></rect></g>
  <g><rect class="rect" id="frame-3-4" x="100" width="200"></rect></g>
  <g id="foot-2"><text class="actor">② 詳細</text></g>
  <g><line class="actor-line" id="life-2" data-id="P" x1="40"></line><g id="head-2" data-id="P"><text class="actor">② 詳細</text></g></g>
  <g><line class="actor-line" id="life-3" data-id="Q" x1="150"></line><g id="head-3" data-id="Q"><text class="actor">③ 画面</text></g></g>
  <g><line class="actor-line" data-id="R" x1="250"></line><g data-id="R"><text class="actor">④ API</text></g></g>
  <text class="messageText" id="label-1">押す</text><line data-et="message" id="line-1"></line><line id="badge-1"></line><text class="sequenceNumber" id="number-1">1</text>
  <text class="messageText" id="label-2">送る</text><path data-et="message" id="line-2"></path><line id="badge-2"></line><text class="sequenceNumber" id="number-2">2</text>
</svg></div>`

/** Put a page's content into the document, its texts tied. */
function page(html: string): HTMLElement {
  document.body.innerHTML = `<main id="content">${html}</main>`
  const content = document.querySelector<HTMLElement>('#content')
  if (!content) throw new Error('no content')
  tieTexts(content)
  return content
}

/** What the first element that matches is tied to; null when it is tied to nothing. */
const keys = (selector: string) => document.querySelector(selector)?.getAttribute('data-dw-keys') ?? null

/** Every tied text outside the diagrams, with what it is tied to. */
const tiedTexts = () =>
  Array.from(document.querySelectorAll('[data-dw-keys]'))
    .filter((element) => element.closest('svg') === null)
    .map((element) => `${element.textContent} = ${element.getAttribute('data-dw-keys')}`)

/** The ids of what a diagram draws for a key. */
const partsTiedTo = (key: string) =>
  Array.from(document.querySelectorAll(`svg [data-dw-keys="${key}"]`)).map((element) => element.id)

/** Rest the pointer on the first element that matches, for as long as it takes to light it. */
function pointAt(selector: string): void {
  document.querySelector(selector)?.dispatchEvent(new MouseEvent('pointerover', { bubbles: true }))
  vi.advanceTimersByTime(1_000)
}

/** The ids of the elements that match and are not dimmed, neither themselves nor by what they are in. */
const undimmed = (selector: string) =>
  Array.from(document.querySelectorAll(selector))
    .filter((element) => element.closest('.dw-dim') === null)
    .map((element) => element.id)

/** What a spec listens to on the document, taken off after it: the next one starts with a page of its own. */
const added = vi.spyOn(document, 'addEventListener')

beforeEach(() => {
  vi.useFakeTimers()
})

afterEach(() => {
  for (const [type, listener] of added.mock.calls) if (listener) document.removeEventListener(type, listener)
  added.mockClear()
  vi.useRealTimers()
  document.body.innerHTML = ''
  document.documentElement.className = ''
  document.documentElement.removeAttribute('data-handout-ready')
})

test('a line of a recorded log is tied to the arrow its [n] names and to the parts in it', () => {
  // Arrange
  const log = recordBlock('[2] onSubmit：② 詳細（event.target は ③）').outerHTML

  // Act
  page(SEQUENCE + log)

  // Assert
  expect(keys('.record-line')).toBe('1:2 ② ③')
})

test('a line that names nothing is tied by what its tag says, and to nothing without one', () => {
  // Arrange
  const log = recordBlock('    ← POST /orders 200 {blue step=1}\n    表示「保存しました」').outerHTML

  // Act
  page(SEQUENCE + log)

  // Assert
  expect(tiedTexts()).toEqual(['    ← POST /orders 200 = 1:1'])
})

test('a row is tied to the arrows of its 図の矢印 cell: two for 1 → 2, none for a dash', () => {
  // Arrange
  const table = `<table><thead><tr><th>図の矢印</th><th>何か</th></tr></thead><tbody>
    <tr id="both"><td>1 → 2</td><td>押して送る</td></tr>
    <tr id="remark"><td>2（届かない）</td><td>送る</td></tr>
    <tr id="dash"><td>—</td><td>1 件のテスト</td></tr></tbody></table>`

  // Act
  page(SEQUENCE + table)

  // Assert
  expect([keys('#both'), keys('#remark'), keys('#dash')]).toEqual(['1:1 1:2', '1:2', null])
})

test('a row of a 図の番号 column is tied to the numbered box of a flowchart', () => {
  // Arrange
  const table = `<table><thead><tr><th>図の番号</th><th>何か</th></tr></thead><tbody><tr><td>5</td><td>保存</td></tr></tbody></table>`

  // Act
  page(FLOWCHART + table)

  // Assert
  expect(keys('tbody tr')).toBe('1:5')
  expect(keys('#numbered')).toBe('1:5')
})

test('a column with another header ties none of its numbers', () => {
  // Arrange
  const table = `<table><thead><tr><th>章</th><th>何か</th></tr></thead><tbody><tr><td>1</td><td>2 件</td></tr></tbody></table>`

  // Act
  page(SEQUENCE + table)

  // Assert
  expect(tiedTexts()).toEqual([])
})

test('a number in a sentence is tied to nothing', () => {
  // Arrange
  const text = '<p>1 件目を 2 回押すと、[1] のように 5 秒待ちます。</p>'

  // Act
  page(SEQUENCE + FLOWCHART + text)

  // Assert
  expect(tiedTexts()).toEqual([])
})

test('a mark in a sentence is tied alone, and the sentence still reads the same', () => {
  // Arrange
  const text = '<p>③ は ② の中にあります。</p>'

  // Act
  const content = page(SEQUENCE + text)

  // Assert
  expect(tiedTexts()).toEqual(['③ = ③', '② = ②'])
  expect(content.querySelector('p')?.textContent).toBe('③ は ② の中にあります。')
})

test('a phrase set in bold that begins with its one mark is tied as a whole', () => {
  // Arrange
  const text = '<p><strong>② の form</strong> と <strong>③ は ② の中</strong></p>'

  // Act
  page(SEQUENCE + text)

  // Assert
  expect(tiedTexts()).toEqual(['② の form = ②', '③ = ③', '② = ②'])
})

test('a mark or a [n] of another chapter or page is tied to nothing', () => {
  // Arrange
  const text = '<p>5 ② と 5 章 ② と 3 ページ目の ②、4 章の <code>[1]</code></p>'

  // Act
  page(SEQUENCE + text)

  // Assert
  expect(tiedTexts()).toEqual([])
})

test('the number of a heading is tied to nothing, though it looks like a mark', () => {
  // Arrange
  const text = '<h2>② 一覧へ移る前の確認</h2><h3><strong>②</strong> の続き</h3>'

  // Act
  page(SEQUENCE + text)

  // Assert
  expect(tiedTexts()).toEqual([])
})

test('a mark that no diagram of the page has is tied to nothing', () => {
  // Arrange
  const text = '<p>⑧ と Ⓐ</p>'

  // Act
  page(SEQUENCE + FLOWCHART + text)

  // Assert
  expect(tiedTexts()).toEqual([])
})

test('[n] as code means an arrow, never a numbered box', () => {
  // Arrange
  const text = '<p><code>[5]</code> と <code>[6]</code> と <code>items[6]</code></p>'

  // Act
  page(FLOWCHART + text)

  // Assert
  expect(tiedTexts()).toEqual(['[6] = 1:6'])
  expect(keys('#arrow')).toBe('1:6')
})

test('a number means the nearest diagram above that has it, not one further down', () => {
  // Arrange
  const first = '<p id="first"><code>[1]</code></p>'
  const second = '<p id="second"><code>[1]</code></p>'

  // Act
  page(`<p id="before"><code>[1]</code></p>${SEQUENCE}${first}${SEQUENCE}${FLOWCHART}${second}`)

  // Assert
  expect([keys('#before code'), keys('#first code'), keys('#second code')]).toEqual([null, '1:1', '2:1'])
})

test('what is written by hand ties a text the rules cannot know, and data-nolink keeps one out', () => {
  // Arrange
  const text = `<p><span data-part="②" data-step="1">詳細のフォーム</span>と<span data-nolink>②</span></p>`

  // Act
  page(SEQUENCE + text)

  // Assert
  expect(tiedTexts()).toEqual(['詳細のフォーム = ② 1:1'])
})

test('a participant is its box at both ends, its lifeline and the coloured box it is alone in', () => {
  // Arrange
  const text = '<p>② と ③</p>'

  // Act
  page(SEQUENCE + text)

  // Assert
  expect(partsTiedTo('②')).toEqual(['frame-2', 'foot-2', 'life-2', 'head-2'])
  expect(partsTiedTo('③')).toEqual(['life-3', 'head-3'])
})

test('an arrow is its label, its line, its badge and its number', () => {
  // Arrange
  const text = '<p><code>[2]</code></p>'

  // Act
  page(SEQUENCE + text)

  // Assert
  expect(partsTiedTo('1:2')).toEqual(['label-2', 'line-2', 'badge-2', 'number-2'])
})

test('a page whose texts name no part keeps every byte of its content', () => {
  // Arrange
  const html = `${SEQUENCE}${FLOWCHART}<h2>手順</h2><p>1. <strong>2 件</strong>を <code>[0]</code> へ</p><table><thead><tr><th>段階</th></tr></thead><tbody><tr><td>1</td></tr></tbody></table>`
  document.body.innerHTML = `<main id="content">${html}</main>`
  const before = document.body.innerHTML

  // Act
  page(html)

  // Assert
  expect(document.body.innerHTML).toBe(before)
})

test('resting on a log line dims all but that line and what it names, and leaving brings everything back', () => {
  // Arrange
  page(`${SEQUENCE}${recordBlock('[1] 押した\n[2] 送った').outerHTML}<p id="other">ほかの文</p>`)
  startHoverLinks()

  // Act
  pointAt('.record-line:nth-child(2)')
  const lit = undimmed('text.messageText, line[id^=line], path[id^=line], .sequenceNumber, p')
  const line = document.querySelector('.record-line:nth-child(2)')?.className
  pointAt('body')

  // Assert
  expect(lit).toEqual(['label-2', 'line-2', 'number-2'])
  expect(line).toBe('record-line dw-on')
  expect(document.querySelectorAll('.dw-dim, .dw-on, .dw-around, .dw-hovering')).toHaveLength(0)
})

test('a pointer that only crosses a text dims nothing', () => {
  // Arrange
  page(`${SEQUENCE}${recordBlock('[1] 押した').outerHTML}`)
  startHoverLinks()

  // Act
  document.querySelector('.record-line')?.dispatchEvent(new MouseEvent('pointerover', { bubbles: true }))
  vi.advanceTimersByTime(50)
  document.body.dispatchEvent(new MouseEvent('pointerover', { bubbles: true }))
  vi.advanceTimersByTime(1_000)

  // Assert
  expect(document.querySelectorAll('.dw-dim')).toHaveLength(0)
})

test('a pointer with its button down is selecting text: nothing is dimmed', () => {
  // Arrange
  page(`${SEQUENCE}${recordBlock('[1] 押した').outerHTML}`)
  startHoverLinks()

  // Act
  document
    .querySelector('.record-line')
    ?.dispatchEvent(new MouseEvent('pointerover', { bubbles: true, buttons: 1 }))
  vi.advanceTimersByTime(1_000)

  // Assert
  expect(document.querySelectorAll('.dw-dim')).toHaveLength(0)
})

test('resting on a part lights every text that names it and the same part of the other diagram', () => {
  // Arrange
  page(`${FLOWCHART}<p>② と ①</p>${SEQUENCE}${recordBlock('[1] ② 詳細\n[2] ③ 画面').outerHTML}`)
  startHoverLinks()

  // Act
  pointAt('#box-2')

  // Assert
  expect(Array.from(document.querySelectorAll('.dw-on')).map((text) => text.textContent)).toEqual([
    '②',
    '[1] ② 詳細',
  ])
  expect(undimmed('#box-1, #box-2, #frame-2, #head-2, #head-3, #foot-2, #life-2')).toEqual([
    'box-2',
    'frame-2',
    'foot-2',
    'life-2',
    'head-2',
  ])
})

test('resting on a text leaves the other texts that name the same part dimmed', () => {
  // Arrange
  page(`${SEQUENCE}<p id="one">② は</p><p id="two">② も</p>`)
  startHoverLinks()

  // Act
  pointAt('#one [data-dw-keys]')

  // Assert
  expect(Array.from(document.querySelectorAll('.dw-on')).map((text) => text.parentElement?.id)).toEqual([
    'one',
  ])
  expect(undimmed('#two')).toEqual([])
})

test('in the HUD the page follows what the HUD says of the pointer, not the events of a click', () => {
  // Arrange
  page(`${SEQUENCE}${recordBlock('[1] 押した').outerHTML}`)
  const line = document.querySelector('.record-line')
  document.elementFromPoint = (x) => (x === 5 ? line : document.body)
  const links = startHoverLinks({ native: false })

  // Act
  pointAt('.record-line')
  const afterClick = document.querySelectorAll('.dw-dim').length
  links.at(5, 5)
  vi.advanceTimersByTime(1_000)
  const afterMove = line?.classList.contains('dw-on')
  links.at()
  vi.advanceTimersByTime(1_000)

  // Assert
  expect([afterClick, afterMove]).toEqual([0, true])
  expect(document.querySelectorAll('.dw-dim, .dw-on')).toHaveLength(0)
})

test('a recorded log shows its title, its small line and its lines in their colours', () => {
  // Arrange
  const source = '# 修正前 {red}\n## 実演用の記録\n[1] 押した {yellow}\n\n    # 続き\n'

  // Act
  const box = recordBlock(source)

  // Assert
  expect(Array.from(box.children).map((line) => `${line.className}: ${line.textContent}`)).toEqual([
    'record-title record-red: 修正前',
    'record-sub: 実演用の記録',
    'record-line record-yellow: [1] 押した',
    'record-line:  ',
    'record-line:     # 続き',
  ])
})

test('braces a log line ends with are text unless every word in them is a known one', () => {
  // Arrange
  const source = 'body {"unit": 1}\nhead {red alert}\nlast {}'

  // Act
  const box = recordBlock(source)

  // Assert
  expect(Array.from(box.children).map((line) => line.textContent)).toEqual([
    'body {"unit": 1}',
    'head {red alert}',
    'last {}',
  ])
})

test('HTML in a recorded log is shown, never read', () => {
  // Arrange
  const source = '[1] <img src=x onerror=alert(1)> & <b>太字</b>'

  // Act
  const box = recordBlock(source)

  // Assert
  expect(box.querySelector('img, b')).toBeNull()
  expect(box.textContent).toBe('[1] <img src=x onerror=alert(1)> & <b>太字</b>')
})

test('turning the page of a Handout by a key brings back what was dimmed', () => {
  // Arrange: what the builder writes for two pages, the first with its texts tied
  const first = page(`${SEQUENCE}${recordBlock('[1] 押した').outerHTML}`).innerHTML
  const pages = [
    { n: 1, title: '原因', section: '', html: first },
    { n: 2, title: '修正', section: '', html: '<p>修正</p>' },
  ]
  const html = assembleHandout({
    pages,
    pageCss: '',
    highlightCss: '',
    handoutCss: '',
    controller: { source: '', sha256: 'eA==' },
  })
  document.body.innerHTML = new DOMParser().parseFromString(html, 'text/html').body.innerHTML
  startHandout(document, null)
  pointAt('.record-line')
  const dimmedBefore = document.querySelectorAll('.dw-dim').length

  // Act
  document.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight' }))

  // Assert
  expect(dimmedBefore).toBeGreaterThan(0)
  expect(document.querySelectorAll('.dw-dim, .dw-on')).toHaveLength(0)
})
