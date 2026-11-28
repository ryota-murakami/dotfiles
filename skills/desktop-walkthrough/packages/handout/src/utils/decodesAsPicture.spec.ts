import { afterEach, expect, test, vi } from 'vitest'

import { decodesAsPicture } from './decodesAsPicture'

afterEach(() => {
  vi.restoreAllMocks()
  vi.useRealTimers()
})

test('a picture the browser decodes counts as one it can show, asked for under the type its bytes are', async () => {
  // Arrange
  const sources: string[] = []
  vi.spyOn(HTMLImageElement.prototype, 'decode').mockImplementation(function (this: HTMLImageElement) {
    sources.push(this.src)
    return Promise.resolve()
  })

  // Act
  const decodes = await decodesAsPicture('image/png', new Uint8Array([104, 105]), 5_000)

  // Assert
  expect(decodes).toBe(true)
  expect(sources).toEqual(['data:image/png;base64,aGk='])
})

test('a picture the browser refuses, as it does a cut-off one, counts as broken', async () => {
  // Arrange
  vi.spyOn(HTMLImageElement.prototype, 'decode').mockRejectedValue(new Error('EncodingError'))

  // Act
  const decodes = await decodesAsPicture('image/png', new Uint8Array([104, 105]), 5_000)

  // Assert
  expect(decodes).toBe(false)
})

test('a picture that never finishes decoding counts as broken once its time is up', async () => {
  // Arrange
  vi.useFakeTimers()
  vi.spyOn(HTMLImageElement.prototype, 'decode').mockReturnValue(new Promise(() => {}))

  // Act
  const pending = decodesAsPicture('image/png', new Uint8Array([104, 105]), 5_000)
  await vi.advanceTimersByTimeAsync(5_000)

  // Assert
  await expect(pending).resolves.toBe(false)
})
