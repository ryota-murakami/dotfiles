import { vi } from 'vitest'

import { hljs as realHljs, type Hljs } from './hljs'
import { CODE_PAGE, bodyWithoutScripts, inlineScripts, readText, styleOf } from './pages'

/** What the HUD hands `dwCode` for one file or one notice. */
export type CodeRequest = {
  id: number
  path: string
  text: string
  lines: [number, number] | null
  open: [number, number]
  notice: [string, string] | null
  note: string | null
}

/** A message the page posted to the HUD, with where the page was scrolled when it did. */
export type Posted = { message: unknown; scrollTop: number }

/** The page of the Code preview, loaded into the specs' DOM, and what the HUD sees of it. */
export type MountedCodePage = {
  /** `window.dwCode`, as the page defines it. */
  dwCode(request: CodeRequest): void
  /** `window.dwToLines`, as the page defines it. */
  dwToLines(): void
  /** Everything the page posted on the `dw` channel, in order. */
  posted: Posted[]
  /** The animation frames the page asked for and that have not run. */
  frames: (() => void)[]
  /** Run the animation frames that are waiting, as the web view does at its next frame. */
  runFrames(): void
}

/** The element the document scrolls with. */
export function scroller(): Element {
  return document.scrollingElement ?? document.documentElement
}

/**
 * Load explainer/code.html into the DOM of the spec and run its scripts, as the HUD's web view does.
 *
 * Why it exists: `dwCode` draws into a document, so the specs need that document. The page's own
 * `<style>` and body markup are put into the spec's document and its two inline scripts are run, the
 * rules first (the second uses them as globals). The HUD's side is stood in for: the `dw` message
 * channel, highlight.js as `window.hljs`, and the animation frames the specs run by hand.
 *
 * @param options.hljs - highlight.js as the page sees it: the real build by default, `null` for a
 *   page whose library did not load.
 * @param options.hud - `false`: no `window.webkit`, as in a plain browser.
 * @returns The page's two entry points and what it posted.
 * @throws When code.html does not hold exactly the two inline scripts.
 */
export function mountCodePage(options: { hljs?: Hljs | null; hud?: boolean } = {}): MountedCodePage {
  const page = readText(CODE_PAGE)
  const scripts = inlineScripts(page)
  if (scripts.length !== 2)
    throw new Error(`code.html has ${scripts.length} inline scripts, not the rules and the page's own`)
  document.head.innerHTML = `<style>${styleOf(page)}</style>`
  document.body.innerHTML = bodyWithoutScripts(page)

  const posted: Posted[] = []
  const frames: (() => void)[] = []
  vi.stubGlobal(
    'webkit',
    options.hud === false
      ? undefined
      : {
          messageHandlers: {
            dw: {
              postMessage: (message: unknown) => posted.push({ message, scrollTop: scroller().scrollTop }),
            },
          },
        },
  )
  vi.stubGlobal('hljs', options.hljs === null ? undefined : (options.hljs ?? realHljs))
  vi.stubGlobal('requestAnimationFrame', (callback: () => void) => frames.push(callback))

  // The rules and the page's own script in one function: the second reads the first's declarations
  new Function(scripts.join('\n'))()

  const dwCode = Reflect.get(globalThis, 'dwCode') as MountedCodePage['dwCode']
  const dwToLines = Reflect.get(globalThis, 'dwToLines') as MountedCodePage['dwToLines']
  if (typeof dwCode !== 'function' || typeof dwToLines !== 'function') {
    throw new Error('the page defines no window.dwCode and window.dwToLines')
  }
  return {
    dwCode,
    dwToLines,
    posted,
    frames,
    runFrames: () => {
      for (const frame of frames.splice(0)) frame()
    },
  }
}

/** Take the page out of the spec's DOM and give back what it stood in for. */
export function unmountCodePage(): void {
  vi.unstubAllGlobals()
  Reflect.deleteProperty(globalThis, 'dwCode')
  Reflect.deleteProperty(globalThis, 'dwToLines')
  document.head.innerHTML = ''
  document.body.innerHTML = ''
  document.title = ''
  scroller().scrollTop = 0
  scroller().scrollLeft = 0
}

/** The first element that matches, or an error that names the selector. */
export function find<T extends Element = HTMLElement>(selector: string, root: ParentNode = document): T {
  const element = root.querySelector<T>(selector)
  if (element === null) throw new Error(`nothing matches ${selector}`)
  return element
}

/** Every element that matches. */
export function findAll<T extends Element = HTMLElement>(selector: string, root: ParentNode = document): T[] {
  return Array.from(root.querySelectorAll<T>(selector))
}
