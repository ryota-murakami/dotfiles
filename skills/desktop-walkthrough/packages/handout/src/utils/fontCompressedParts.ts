import {
  WOFF2_BASE128_BYTES,
  WOFF2_COLLECTION_FLAVOR,
  WOFF2_GLYF_NAME,
  WOFF2_GLYF_TAG,
  WOFF2_HEADER_BYTES,
  WOFF2_LOCA_NAME,
  WOFF2_LOCA_TAG,
  WOFF2_OWN_TAG,
  WOFF2_SIGNATURE,
  WOFF_DIRECTORY_ENTRY_BYTES,
  WOFF_HEADER_BYTES,
  WOFF_SIGNATURE,
} from '../constants'

/** One part of a font that is stored compressed, and how: zlib (`deflate`) in a WOFF, Brotli in a WOFF2. */
export interface FontCompressedPart {
  format: 'deflate' | 'brotli'
  bytes: Uint8Array
}

/** Why a font's compressed parts could not be found: its bytes end early or are not laid out as its kind is. */
const MALFORMED = 'is cut off or not laid out as a WOFF font'

/**
 * The parts of a font that are stored compressed: each compressed table and the metadata of a WOFF,
 * the one stream that holds every table of a WOFF2 and its metadata. A font stored as it is
 * (OpenType, TrueType, a collection) has none.
 *
 * Why it exists: a font's names (family, copyright, a vendor's address) are text, read for secret
 * shapes like a picture's metadata. Compressed, that text is unreadable to the check and still
 * recoverable from the exported file. Called by {@link embedImages} for each font an SVG carries;
 * each part is then inflated within a limit and read.
 *
 * @param bytes - The font's bytes.
 * @returns
 * - `{ ok: true, parts }`: the compressed parts in the order they are stored; empty for a font that
 *   stores nothing compressed
 * - `{ ok: false, reason }`: a WOFF or WOFF2 whose layout cannot be followed, so that its compressed
 *   parts cannot be found
 *
 * @example
 * fontCompressedParts(woffWithCompressedNameTable) // { ok: true, parts: [{ format: 'deflate', bytes: … }] }
 * fontCompressedParts(trueTypeFont)                // { ok: true, parts: [] }
 * fontCompressedParts(woff2CutAfterItsSignature)   // { ok: false, reason: 'is cut off or not laid out as a WOFF font' }
 */
export function fontCompressedParts(
  bytes: Uint8Array,
): { ok: true; parts: FontCompressedPart[] } | { ok: false; reason: string } {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
  const signature = bytes.length >= 4 ? view.getUint32(0) : 0
  const parts =
    signature === WOFF_SIGNATURE
      ? woffParts(bytes, view)
      : signature === WOFF2_SIGNATURE
        ? woff2Parts(bytes, view)
        : []
  return parts === null ? { ok: false, reason: MALFORMED } : { ok: true, parts }
}

/**
 * The bytes of a font from OFFSET, LENGTH long, when the font holds them all.
 *
 * @param bytes - The font's bytes.
 * @param offset - Where the part starts.
 * @param length - How many bytes it has.
 * @returns The part, or null when it reaches past the font's end.
 *
 * @example
 * partAt(new Uint8Array([1, 2, 3, 4]), 1, 2) // Uint8Array [2, 3]
 * partAt(new Uint8Array([1, 2, 3, 4]), 3, 2) // null
 */
function partAt(bytes: Uint8Array, offset: number, length: number): Uint8Array | null {
  return offset + length <= bytes.length ? bytes.subarray(offset, offset + length) : null
}

/**
 * The compressed parts of a WOFF: every table stored shorter than it is, then its metadata.
 *
 * @param bytes - The font's bytes.
 * @param view - The same bytes, read as big-endian numbers.
 * @returns The parts, or null when the header, the directory or a part reaches past the font's end.
 *
 * @example
 * woffParts(woff, viewOf(woff)) // [{ format: 'deflate', bytes: … }]
 */
function woffParts(bytes: Uint8Array, view: DataView): FontCompressedPart[] | null {
  if (bytes.length < WOFF_HEADER_BYTES) return null
  const tableCount = view.getUint16(12)
  if (bytes.length < WOFF_HEADER_BYTES + tableCount * WOFF_DIRECTORY_ENTRY_BYTES) return null
  const parts: FontCompressedPart[] = []
  for (let table = 0; table < tableCount; table++) {
    const entry = WOFF_HEADER_BYTES + table * WOFF_DIRECTORY_ENTRY_BYTES
    const storedLength = view.getUint32(entry + 8)
    // A table stored at its real length is stored as it is: the check of the stored bytes reads it
    if (storedLength >= view.getUint32(entry + 12)) continue
    const stored = partAt(bytes, view.getUint32(entry + 4), storedLength)
    if (stored === null) return null
    parts.push({ format: 'deflate', bytes: stored })
  }
  const metadataLength = view.getUint32(28)
  if (metadataLength > 0) {
    const metadata = partAt(bytes, view.getUint32(24), metadataLength)
    if (metadata === null) return null
    parts.push({ format: 'deflate', bytes: metadata })
  }
  return parts
}

/**
 * The compressed parts of a WOFF2: the one stream that holds every table, found after the table
 * directory (and a collection's own directory), then its metadata.
 *
 * @param bytes - The font's bytes.
 * @param view - The same bytes, read as big-endian numbers.
 * @returns The parts, or null when the header, a directory or a part reaches past the font's end.
 *
 * @example
 * woff2Parts(woff2, viewOf(woff2)) // [{ format: 'brotli', bytes: … }]
 */
function woff2Parts(bytes: Uint8Array, view: DataView): FontCompressedPart[] | null {
  if (bytes.length < WOFF2_HEADER_BYTES) return null
  const tableCount = view.getUint16(12)
  let position: number | null = WOFF2_HEADER_BYTES
  for (let table = 0; table < tableCount && position !== null; table++) {
    if (position >= bytes.length) return null
    const flags = view.getUint8(position)
    const tag = flags & 0x3f
    const transformVersion = flags >> 6
    // A tag of its own is written out in the four bytes after the flags. One that spells glyf or
    // loca is that table all the same, as a reader of the font takes it
    const hasOwnTag = tag === WOFF2_OWN_TAG
    const ownName = hasOwnTag && position + 5 <= bytes.length ? view.getUint32(position + 1) : null
    const isGlyfOrLoca =
      tag === WOFF2_GLYF_TAG ||
      tag === WOFF2_LOCA_TAG ||
      ownName === WOFF2_GLYF_NAME ||
      ownName === WOFF2_LOCA_NAME
    // The flags, then the table's own tag when it has one, then its real length
    position = afterBase128(bytes, position + 1 + (hasOwnTag ? 4 : 0))
    // A transformed table says its transformed length too: glyf and loca are transformed at version
    // 0, every other table at any version but 0
    const isTransformed = isGlyfOrLoca ? transformVersion === 0 : transformVersion !== 0
    if (isTransformed && position !== null) position = afterBase128(bytes, position)
  }
  if (position !== null && view.getUint32(4) === WOFF2_COLLECTION_FLAVOR) {
    position = afterCollectionDirectory(bytes, position)
  }
  if (position === null) return null
  const stream = partAt(bytes, position, view.getUint32(20))
  if (stream === null) return null
  const parts: FontCompressedPart[] = [{ format: 'brotli', bytes: stream }]
  const metadataLength = view.getUint32(32)
  if (metadataLength > 0) {
    const metadata = partAt(bytes, view.getUint32(28), metadataLength)
    if (metadata === null) return null
    parts.push({ format: 'brotli', bytes: metadata })
  }
  return parts
}

/**
 * Where the bytes after a WOFF2 length (UIntBase128: seven bits a byte, the top bit says more follow)
 * start.
 *
 * @param bytes - The font's bytes.
 * @param position - Where the length starts.
 * @returns The position after it, or null when it runs past the font's end or past five bytes.
 *
 * @example
 * afterBase128(new Uint8Array([0x81, 0x00, 0x07]), 0) // 2
 * afterBase128(new Uint8Array([0x81]), 0)             // null
 */
function afterBase128(bytes: Uint8Array, position: number): number | null {
  for (let taken = 0; taken < WOFF2_BASE128_BYTES; taken++) {
    const byte = bytes[position + taken]
    if (byte === undefined) return null
    if ((byte & 0x80) === 0) return position + taken + 1
  }
  return null
}

/**
 * A WOFF2 count (255UInt16: one byte, or a code that says one or two more follow) and where the
 * bytes after it start.
 *
 * @param bytes - The font's bytes.
 * @param position - Where the count starts.
 * @returns The count and the position after it, or null when it runs past the font's end.
 *
 * @example
 * countAt(new Uint8Array([7]), 0)            // { count: 7, next: 1 }
 * countAt(new Uint8Array([253, 1, 44]), 0)   // { count: 300, next: 3 }
 */
function countAt(bytes: Uint8Array, position: number): { count: number; next: number } | null {
  const code = bytes[position]
  const first = bytes[position + 1]
  const second = bytes[position + 2]
  if (code === undefined) return null
  // 253: the two bytes that follow are the count
  if (code === 253) {
    return first === undefined || second === undefined
      ? null
      : { count: first * 256 + second, next: position + 3 }
  }
  // 255 and 254: the byte that follows, plus 253 or twice 253
  if (code === 255 || code === 254) {
    return first === undefined ? null : { count: first + (code === 255 ? 253 : 506), next: position + 2 }
  }
  return { count: code, next: position + 1 }
}

/**
 * Where the bytes after a WOFF2 collection's directory start: its version, how many fonts it holds,
 * and for each font how many tables, its flavor and the number of each table.
 *
 * @param bytes - The font's bytes.
 * @param position - Where the collection directory starts.
 * @returns The position after it, or null when it runs past the font's end.
 *
 * @example
 * afterCollectionDirectory(collection, directoryStart) // where the compressed stream starts
 */
function afterCollectionDirectory(bytes: Uint8Array, position: number): number | null {
  const fonts = countAt(bytes, position + 4)
  if (fonts === null) return null
  let next = fonts.next
  for (let font = 0; font < fonts.count; font++) {
    const tables = countAt(bytes, next)
    if (tables === null) return null
    // The font's flavor, then the number of each of its tables
    next = tables.next + 4
    for (let table = 0; table < tables.count; table++) {
      const number = countAt(bytes, next)
      if (number === null) return null
      next = number.next
    }
  }
  return next
}
