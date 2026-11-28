/** Version of input.json, the host's messages and its result; each side refuses one it does not know. */
export const HANDOUT_PROTOCOL_VERSION = 1

/** Longest wait for one page's render report before the run stops with HANDOUT_RENDERER (eng D3). */
export const PAGE_RENDER_LIMIT_MS = 30_000

/** Longest whole export, from the host's start to its result, before HANDOUT_RENDERER (eng D3). */
export const RUN_LIMIT_MS = 600_000

/**
 * How much wider or taller than its box a diagram label may lay out before it counts as overflowing
 * (DX D9): sub-pixel rounding differs between the render and the measurement.
 */
export const OVERFLOW_TOLERANCE_PX = 2

/** How long the verify probe waits for the Handout's controller to take over the reopened file (eng D10). */
export const VERIFY_READY_LIMIT_MS = 3_000

/** How many characters of a label or an error a message quotes; the rest is cut with `…`. */
export const MESSAGE_EXCERPT_CHARS = 60

/** How often the verify probe looks for the controller's ready mark. */
export const VERIFY_POLL_MS = 50

/** How long the verify probe waits for the controller to answer `#2`. */
export const VERIFY_HASHCHANGE_LIMIT_MS = 1_000

/** The zoom the Handout's − and + buttons step through, 80% to 160% in steps of 10%. */
export const ZOOM_MIN = 0.8
export const ZOOM_MAX = 1.6
export const ZOOM_STEP = 0.1

/** The panel's narrowest width a drag can reach, before the window's own limit (viewport − margin). */
export const PANEL_MIN_WIDTH_PX = 480

/** Room kept between the panel and the window's sides: 16px on each. */
export const PANEL_VIEWPORT_MARGIN_PX = 32

/** How long a copy button says what happened before it reads コピー again. */
export const COPY_FEEDBACK_MS = 1_200

/** How much larger than its viewBox a diagram shows at natural size, as in the Explainer. */
export const DIAGRAM_NATURAL_SCALE = 1.25

/**
 * What the bytes of each image type a Handout embeds start with: the format's signature, at its offset
 * (WebP and AVIF carry theirs inside a RIFF or ftyp box). A file named like an image whose bytes match
 * none of these is not embedded, whatever its name says.
 */
export const IMAGE_SIGNATURES = [
  { mime: 'image/png', parts: [{ offset: 0, bytes: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a] }] },
  { mime: 'image/jpeg', parts: [{ offset: 0, bytes: [0xff, 0xd8, 0xff] }] },
  { mime: 'image/gif', parts: [{ offset: 0, bytes: [0x47, 0x49, 0x46, 0x38] }] },
  {
    mime: 'image/webp',
    parts: [
      { offset: 0, bytes: [0x52, 0x49, 0x46, 0x46] },
      { offset: 8, bytes: [0x57, 0x45, 0x42, 0x50] },
    ],
  },
  { mime: 'image/avif', parts: [{ offset: 4, bytes: [0x66, 0x74, 0x79, 0x70, 0x61, 0x76, 0x69, 0x66] }] },
  { mime: 'image/avif', parts: [{ offset: 4, bytes: [0x66, 0x74, 0x79, 0x70, 0x61, 0x76, 0x69, 0x73] }] },
] as const

/**
 * What the bytes of a font start with: WOFF2 (`wOF2`), WOFF (`wOFF`), OpenType with CFF outlines
 * (`OTTO`), TrueType as Windows and as Apple write it (`true`), and a collection of them (`ttcf`). An
 * SVG may carry a font as data for its text; no picture a browser shows starts like one of these.
 */
export const FONT_SIGNATURES = [
  [0x77, 0x4f, 0x46, 0x32],
  [0x77, 0x4f, 0x46, 0x46],
  [0x4f, 0x54, 0x54, 0x4f],
  [0x00, 0x01, 0x00, 0x00],
  [0x74, 0x72, 0x75, 0x65],
  [0x74, 0x74, 0x63, 0x66],
] as const

/** How far into a file an SVG's `<svg` element is looked for, after its XML declaration, comments and doctype. */
export const SVG_SNIFF_BYTES = 4_096

/**
 * The largest picture a Handout embeds (20 MB), whether read from a file or written into a page as
 * data: more fills memory once base64 adds its third. The same limit as `imageLimitBytes` in
 * handout/main.swift, which refuses a larger file before reading it.
 */
export const IMAGE_LIMIT_BYTES = 20 * 1024 * 1024

/**
 * The most picture bytes one Handout embeds in all (100 MB), a picture shown twice counted twice:
 * the finished file, and each copy the export makes of it, stay in memory until it is published.
 */
export const IMAGE_TOTAL_LIMIT_BYTES = 100 * 1024 * 1024

/** How long the verify probe waits for one embedded picture to decode before it counts as broken. */
export const VERIFY_IMAGE_DECODE_LIMIT_MS = 5_000

/** How many pictures the verify probe decodes at once: fast enough for a full Handout, without decoding every bitmap together. */
export const VERIFY_IMAGE_DECODE_CONCURRENCY = 4

/** How many bytes go through `String.fromCharCode` at once when bytes are encoded as base64 (its argument limit). */
export const BASE64_CHUNK_BYTES = 32_768

/** How deep pictures may nest inside an SVG (a drawing holding a screenshot): each level is checked like a picture of its own. */
export const NESTED_PICTURE_DEPTH = 2

/**
 * How many compressed bytes go into the inflater at a time: deflate expands at most about 1,000
 * times, so no single step holds more than about a megabyte before the output limit is looked at.
 */
export const INFLATE_INPUT_CHUNK_BYTES = 1_024

/** The byte order marks that start UTF-16 text, little and big endian (UTF-8 is read otherwise). */
export const UTF16_LITTLE_ENDIAN_BOM = [0xff, 0xfe] as const
export const UTF16_BIG_ENDIAN_BOM = [0xfe, 0xff] as const

/** How far a tab moves a line's indentation in Markdown: to the next multiple of 4 columns (CommonMark). */
export const MARKDOWN_TAB_STOP_COLUMNS = 4

/** XLink's namespace: an SVG names a picture in its href, whatever prefix the drawing gives it. */
export const XLINK_NAMESPACE = 'http://www.w3.org/1999/xlink'

/**
 * SVG elements whose `href` names another element they take a part from: a gradient or a pattern
 * that inherits another's stops or tiles, a filter that inherits another's steps (SVG 1.1), and a
 * text or a motion that follows another's path. Named in another file, that part never loads where a
 * Handout shows the drawing. An `href` on any other element (a `<g>`) is one nothing draws from.
 */
export const SVG_PART_BY_HREF_ELEMENTS: ReadonlySet<string> = new Set([
  'linearGradient',
  'radialGradient',
  'pattern',
  'filter',
  'textPath',
  'mpath',
  'tref',
])

/**
 * Attributes whose value is CSS, where `url(…)` loads something: `style`, and the SVG presentation
 * attributes that take a paint server, a filter, a clip, a mask, a marker or a cursor. Any other
 * attribute (an `alt` or an `aria-label` that explains `url(x.png)`) is text, never a file a drawing
 * needs.
 */
export const CSS_ATTRIBUTES: ReadonlySet<string> = new Set([
  'style',
  'fill',
  'stroke',
  'filter',
  'clip-path',
  'mask',
  'marker-start',
  'marker-mid',
  'marker-end',
  'cursor',
])

/** How a WOFF font starts (`wOFF`) and how long its header is: its table directory follows. */
export const WOFF_SIGNATURE = 0x774f4646
export const WOFF_HEADER_BYTES = 44

/** How long one entry of a WOFF font's table directory is: tag, offset, stored length, real length, checksum. */
export const WOFF_DIRECTORY_ENTRY_BYTES = 20

/** How a WOFF2 font starts (`wOF2`) and how long its header is: its table directory follows. */
export const WOFF2_SIGNATURE = 0x774f4632
export const WOFF2_HEADER_BYTES = 48

/** The flavor of a WOFF2 font that holds a collection (`ttcf`): a collection directory follows its tables'. */
export const WOFF2_COLLECTION_FLAVOR = 0x74746366

/** In a WOFF2 table directory: the tag number that says a tag of its own follows, and the two tables (glyf, loca) stored transformed at version 0. */
export const WOFF2_OWN_TAG = 63
export const WOFF2_GLYF_TAG = 10
export const WOFF2_LOCA_TAG = 11

/** The names glyf and loca as the four bytes of a tag written out in full (a WOFF2 table may name itself so). */
export const WOFF2_GLYF_NAME = 0x676c7966
export const WOFF2_LOCA_NAME = 0x6c6f6361

/** The most bytes a WOFF2 length (UIntBase128) takes. */
export const WOFF2_BASE128_BYTES = 5
