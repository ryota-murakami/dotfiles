import type { ImageMime } from './sniffImage'
import { encodeBase64 } from './encodeBase64'

/**
 * Whether the browser can decode some bytes as the picture they are, within a time limit.
 *
 * Why it exists: a cut-off screenshot passes every check of its bytes and shows as a broken image.
 * A picture a page shows is decoded in the finished Handout, where it is shown; one an SVG carries
 * inside it is not, because the drawing around it decodes either way. Called by {@link embedImages}
 * for each raster picture an SVG carries, in the builder's own view (its policy lets it show data).
 *
 * @param mime - The type the bytes are ({@link sniffImage}).
 * @param bytes - The picture's bytes.
 * @param limitMs - How long the decoding may take before the picture counts as broken.
 * @returns
 * - `true` when the picture decodes in time
 * - `false` when the browser refuses it (cut off, damaged) or does not finish in time
 *
 * @example
 * await decodesAsPicture('image/png', wholeScreenshot, 5_000)        // true
 * await decodesAsPicture('image/png', wholeScreenshot.slice(0, 40), 5_000) // false
 */
export async function decodesAsPicture(
  mime: ImageMime,
  bytes: Uint8Array,
  limitMs: number,
): Promise<boolean> {
  const probe = new Image()
  probe.src = `data:${mime};base64,${encodeBase64(bytes)}`
  let timer: ReturnType<typeof setTimeout> | undefined
  const outOfTime = new Promise<boolean>((resolve) => {
    timer = setTimeout(() => resolve(false), limitMs)
  })
  const decoded = probe.decode().then(
    () => true,
    () => false,
  )
  try {
    return await Promise.race([decoded, outOfTime])
  } finally {
    clearTimeout(timer)
  }
}
