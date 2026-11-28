/**
 * Fonts made for the specs: the least a WOFF and a WOFF2 hold, laid out as the formats say, so a spec
 * can put a text into a compressed table or the metadata and see it found.
 */

/** How a WOFF starts (`wOFF`), how a WOFF2 starts (`wOF2`), and the tag of the table that holds a font's names. */
const WOFF_START = [0x77, 0x4f, 0x46, 0x46]
const WOFF2_START = [0x77, 0x4f, 0x46, 0x32]
const NAME_TABLE_TAG = [0x6e, 0x61, 0x6d, 0x65]

/** A number as COUNT big-endian bytes. */
export function bigEndian(value: number, count: number): number[] {
  return Array.from({ length: count }, (_, index) => (value >>> (8 * (count - 1 - index))) & 0xff)
}

/**
 * A WOFF with one table stored as TABLE (ORIGINAL_LENGTH long before it was stored) and METADATA as
 * its compressed metadata block.
 */
export function woff(table: Uint8Array, originalLength: number, metadata: Uint8Array): Uint8Array {
  const tableOffset = 44 + 20
  const metadataOffset = tableOffset + table.length
  return new Uint8Array([
    ...WOFF_START,
    ...bigEndian(0x00010000, 4), // flavor: TrueType
    ...bigEndian(metadataOffset + metadata.length, 4), // length
    ...bigEndian(1, 2), // one table
    ...bigEndian(0, 2), // reserved
    ...bigEndian(0, 4), // totalSfntSize
    ...bigEndian(1, 2), // majorVersion
    ...bigEndian(0, 2), // minorVersion
    ...bigEndian(metadata.length > 0 ? metadataOffset : 0, 4), // metaOffset
    ...bigEndian(metadata.length, 4), // metaLength
    ...bigEndian(0, 4), // metaOrigLength
    ...bigEndian(0, 4), // privOffset
    ...bigEndian(0, 4), // privLength
    ...NAME_TABLE_TAG,
    ...bigEndian(tableOffset, 4),
    ...bigEndian(table.length, 4), // compLength
    ...bigEndian(originalLength, 4), // origLength
    ...bigEndian(0, 4), // origChecksum
    ...table,
    ...metadata,
  ])
}

/**
 * A WOFF2 whose table directory is DIRECTORY (its entries, and a collection's directory after them
 * when FLAVOR is a collection's), holding TABLE_COUNT tables in STREAM, with METADATA after it.
 */
export function woff2(options: {
  flavor: number
  tableCount: number
  directory: number[]
  stream: Uint8Array
  metadata: Uint8Array
}): Uint8Array {
  const streamOffset = 48 + options.directory.length
  const metadataOffset = streamOffset + options.stream.length
  return new Uint8Array([
    ...WOFF2_START,
    ...bigEndian(options.flavor, 4),
    ...bigEndian(metadataOffset + options.metadata.length, 4), // length
    ...bigEndian(options.tableCount, 2),
    ...bigEndian(0, 2), // reserved
    ...bigEndian(0, 4), // totalSfntSize
    ...bigEndian(options.stream.length, 4), // totalCompressedSize
    ...bigEndian(1, 2), // majorVersion
    ...bigEndian(0, 2), // minorVersion
    ...bigEndian(options.metadata.length > 0 ? metadataOffset : 0, 4), // metaOffset
    ...bigEndian(options.metadata.length, 4), // metaLength
    ...bigEndian(0, 4), // metaOrigLength
    ...bigEndian(0, 4), // privOffset
    ...bigEndian(0, 4), // privLength
    ...options.directory,
    ...options.stream,
    ...options.metadata,
  ])
}
