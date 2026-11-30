import { createHash } from 'node:crypto'
import { copyFileSync, existsSync, readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { fileURLToPath } from 'node:url'

import type { Plugin } from 'vite'
import { viteSingleFile } from 'vite-plugin-singlefile'
import { defineConfig } from 'vitest/config'

import { hoverLinks } from './hoverLinks.ts'

/** The controller built by vite.controller.config.ts, which runs first (`pnpm build`). */
const CONTROLLER = fileURLToPath(new URL('dist/controller.js', import.meta.url))

/**
 * The controller's source, which the builder carries into every Handout.
 *
 * Why it exists: a build without the controller would embed an empty one, and every Handout made
 * with that builder would open as a page that pages nowhere. Called once by this file's config,
 * for a build (`vite build`) and for the specs (`vitest`).
 *
 * @param command - What vite was started for: `build`, or `serve` (the specs).
 * @param path - Where the controller build wrote it; `dist/controller.js` by default.
 * @returns The controller's source; '' for the specs when it was never built.
 * @throws When a build finds no controller: `pnpm build` runs the controller's build first.
 *
 * @example
 * controllerSourceFor('build')                       // '(function(){…})()'
 * controllerSourceFor('serve', '/nowhere/controller.js') // ''
 * controllerSourceFor('build', '/nowhere/controller.js') // throws
 */
export function controllerSourceFor(command: 'build' | 'serve', path: string = CONTROLLER): string {
  if (existsSync(path)) return readFileSync(path, 'utf8')
  if (command === 'build') {
    throw new Error(
      `${path} is missing: the builder would carry an empty controller. Run pnpm build, which builds the controller first`,
    )
  }
  return ''
}

/**
 * Copy DOMPurify's browser build to dist/purify.js: the host injects it into the page view, where
 * page.html's Handout mode sanitizes Markdown output before inserting it (eng D6).
 */
function copyPurify(): Plugin {
  return {
    name: 'dw-handout-copy-purify',
    apply: 'build',
    writeBundle() {
      const source = createRequire(import.meta.url).resolve('dompurify/purify.min.js')
      copyFileSync(source, fileURLToPath(new URL('dist/purify.js', import.meta.url)))
    },
  }
}

// The builder as one self-contained HTML file (dist/builder.html): the host loads it from disk into
// a web view, and the skill runs without Node, so the file is committed.
export default defineConfig(({ command }) => {
  const controllerSource = controllerSourceFor(command)
  return {
    // The specs run the controller from its sources, page.html's script among them
    plugins: [viteSingleFile(), copyPurify(), hoverLinks()],
    define: {
      HANDOUT_CONTROLLER_SOURCE: JSON.stringify(controllerSource),
      HANDOUT_CONTROLLER_SHA256: JSON.stringify(
        createHash('sha256').update(controllerSource).digest('base64'),
      ),
    },
    build: {
      target: 'safari15',
      // Committed: keep its bytes stable from build to build
      minify: true,
      sourcemap: false,
      // dist/controller.js was written a moment ago by the controller build
      emptyOutDir: false,
      outDir: 'dist',
      rollupOptions: { input: 'builder.html' },
    },
    test: {
      environment: 'happy-dom',
      // Not `*.test.ts`: `claude plugin test` takes every such file under the plugin for a hooks test
      include: ['src/**/*.spec.ts'],
    },
  }
})
