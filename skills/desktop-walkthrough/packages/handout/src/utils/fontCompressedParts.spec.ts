import { brotliCompressSync, deflateSync } from 'node:zlib'

import { expect, test } from 'vitest'

import { bigEndian, woff, woff2 } from '../builder/fixtures/fonts'
import { fontCompressedParts } from './fontCompressedParts'

test('a WOFF gives each table it stores compressed and its metadata, as zlib data', () => {
  // Arrange
  const table = deflateSync(new TextEncoder().encode('Copyright 書体'.repeat(8)))
  const metadata = deflateSync(new TextEncoder().encode('<metadata/>'))
  const font = woff(table, 200, metadata)

  // Act
  const result = fontCompressedParts(font)

  // Assert
  expect(result).toEqual({
    ok: true,
    parts: [
      { format: 'deflate', bytes: new Uint8Array(table) },
      { format: 'deflate', bytes: new Uint8Array(metadata) },
    ],
  })
})

test('a WOFF table stored at its real length is stored as it is: it is no compressed part', () => {
  // Arrange
  const table = new TextEncoder().encode('Copyright')
  const font = woff(table, table.length, new Uint8Array())

  // Act
  const result = fontCompressedParts(font)

  // Assert
  expect(result).toEqual({ ok: true, parts: [] })
})

test('a WOFF2 gives the one stream that holds its tables, found after a directory of entries of every shape, and its metadata', () => {
  // Arrange: a known tag (name, 5), a tag of its own (63), a transformed glyf (10, version 0) with
  // two lengths of two bytes each, and a loca (11) stored untransformed (version 3)
  const knownTag = [5, 0x20]
  const ownTag = [63, 0x44, 0x57, 0x20, 0x20, 0x07]
  const transformedGlyf = [10, 0x81, 0x00, 0x81, 0x01]
  const untransformedLoca = [0xc0 | 11, 0x10]
  const directory = [...knownTag, ...ownTag, ...transformedGlyf, ...untransformedLoca]
  const stream = brotliCompressSync(new TextEncoder().encode('Copyright 書体'))
  const metadata = brotliCompressSync(new TextEncoder().encode('<metadata/>'))
  const font = woff2({ flavor: 0x00010000, tableCount: 4, directory, stream, metadata })

  // Act
  const result = fontCompressedParts(font)

  // Assert
  expect(result).toEqual({
    ok: true,
    parts: [
      { format: 'brotli', bytes: new Uint8Array(stream) },
      { format: 'brotli', bytes: new Uint8Array(metadata) },
    ],
  })
})

test('a WOFF2 whose glyf and loca name themselves in full follow the same rule as ones named by number', () => {
  // Arrange: glyf written out (63, "glyf") and transformed at version 0, so two lengths follow; loca
  // written out (63, "loca") and stored untransformed (version 3), so one does
  const glyfInFull = [63, 0x67, 0x6c, 0x79, 0x66, 0x81, 0x00, 0x81, 0x01]
  const locaInFull = [0xc0 | 63, 0x6c, 0x6f, 0x63, 0x61, 0x10]
  const stream = brotliCompressSync(new TextEncoder().encode('Copyright 書体'))
  const font = woff2({
    flavor: 0x00010000,
    tableCount: 2,
    directory: [...glyfInFull, ...locaInFull],
    stream,
    metadata: new Uint8Array(),
  })

  // Act
  const result = fontCompressedParts(font)

  // Assert
  expect(result).toEqual({ ok: true, parts: [{ format: 'brotli', bytes: new Uint8Array(stream) }] })
})

test('a WOFF2 collection gives its stream after the collection’s own directory', () => {
  // Arrange: one table, then a collection of two fonts (version, 2 fonts; each: 1 table, flavor, table 0)
  const oneTable = [5, 0x20]
  const fontOfOneTable = [1, ...bigEndian(0x00010000, 4), 0]
  const directory = [...oneTable, ...bigEndian(0x00020000, 4), 2, ...fontOfOneTable, ...fontOfOneTable]
  const stream = brotliCompressSync(new TextEncoder().encode('Copyright 書体'))
  const font = woff2({ flavor: 0x74746366, tableCount: 1, directory, stream, metadata: new Uint8Array() })

  // Act
  const result = fontCompressedParts(font)

  // Assert
  expect(result).toEqual({ ok: true, parts: [{ format: 'brotli', bytes: new Uint8Array(stream) }] })
})

test('a font stored as it is (TrueType, OpenType) has no compressed part', () => {
  // Arrange
  const trueType = new Uint8Array([0x00, 0x01, 0x00, 0x00, 0x00, 0x04, 0x43, 0x6f])
  const openType = new Uint8Array([0x4f, 0x54, 0x54, 0x4f, 0x00, 0x04, 0x43, 0x6f])

  // Act
  const results = [trueType, openType].map(fontCompressedParts)

  // Assert
  expect(results).toEqual([
    { ok: true, parts: [] },
    { ok: true, parts: [] },
  ])
})

test('a WOFF or WOFF2 that ends before its parts do is told as one whose layout cannot be followed', () => {
  // Arrange
  const table = deflateSync(new TextEncoder().encode('Copyright 書体'.repeat(8)))
  const cutWoff = woff(table, 200, new Uint8Array()).slice(0, 70)
  const cutWoff2 = new Uint8Array([0x77, 0x4f, 0x46, 0x32, 0x00, 0x01, 0x00, 0x00])
  const stream = brotliCompressSync(new TextEncoder().encode('Copyright'))
  const longDirectory = woff2({
    flavor: 0x00010000,
    tableCount: 3,
    directory: [5, 0x20],
    stream,
    metadata: new Uint8Array(),
  }).slice(0, 50)

  // Act
  const results = [cutWoff, cutWoff2, longDirectory].map(fontCompressedParts)

  // Assert
  expect(results).toEqual([
    { ok: false, reason: 'is cut off or not laid out as a WOFF font' },
    { ok: false, reason: 'is cut off or not laid out as a WOFF font' },
    { ok: false, reason: 'is cut off or not laid out as a WOFF font' },
  ])
})
