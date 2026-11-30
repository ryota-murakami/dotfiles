/** The script of explainer/page.html between its hover links markers (hoverLinks.ts makes it a module). */
declare module 'virtual:hover-links' {
  /** A ```record block as the element that shows it. */
  export function recordBlock(source: string): HTMLPreElement
  /** Tie the texts of a page to the parts of its drawn diagrams (`data-dw-keys`). */
  export function tieTexts(content: HTMLElement): void
  /** Light a text and the parts it names while the pointer is on one of them. */
  export function startHoverLinks(options?: { native?: boolean }): {
    /** Where the pointer is in the window; no place when it left. */
    at(x?: number, y?: number): void
    /** Bring everything back at once. */
    clear(): void
  }
}
