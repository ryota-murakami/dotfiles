import { brotliCompressSync, deflateSync } from 'node:zlib'

import { expect, test, vi } from 'vitest'

import { inflateLimited } from './inflateLimited'

test('compressed text is inflated to its bytes', async () => {
  // Arrange
  const compressed = deflateSync(new TextEncoder().encode('書き出しの設定'))

  // Act
  const result = await inflateLimited(compressed, 1_000)

  // Assert
  expect(result.ok && new TextDecoder().decode(result.bytes)).toBe('書き出しの設定')
})

test('compressed text that inflates past the limit is refused once it passes it', async () => {
  // Arrange
  const compressed = deflateSync(new Uint8Array(64 * 1024))

  // Act
  const result = await inflateLimited(compressed, 1_024)

  // Assert
  expect(result).toEqual({ ok: false, reason: 'too-large' })
})

test('bytes that are no zlib data are refused as broken, never thrown', async () => {
  // Arrange
  const compressed = new Uint8Array([1, 2, 3, 4])

  // Act
  const result = await inflateLimited(compressed, 1_000)

  // Assert
  expect(result).toEqual({ ok: false, reason: 'broken' })
})

test('text compressed with Brotli, as a WOFF2 font stores its tables, is inflated when asked for as Brotli', async () => {
  // Arrange
  const compressed = brotliCompressSync(new TextEncoder().encode('書体の名前'))

  // Act
  const result = await inflateLimited(compressed, 1_000, 'brotli')

  // Assert
  expect(result.ok && new TextDecoder().decode(result.bytes)).toBe('書体の名前')
})

test('a WebKit without an inflater for the format says so, never thrown', async () => {
  // Arrange: a DecompressionStream that refuses every format, as an older WebKit refuses Brotli
  vi.stubGlobal('DecompressionStream', function refuseEveryFormat() {
    throw new TypeError('Unsupported compression format')
  })

  // Act
  const result = await inflateLimited(new Uint8Array([1, 2, 3, 4]), 1_000, 'brotli')
  vi.unstubAllGlobals()

  // Assert
  expect(result).toEqual({ ok: false, reason: 'unavailable' })
})
