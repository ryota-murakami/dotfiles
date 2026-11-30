// The config reads files beside itself: it runs under Node, as vite runs it, not in a page
// @vitest-environment node
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

import { expect, test } from 'vitest'

import { hoverLinksModule } from '../hoverLinks'
import { controllerSourceFor } from '../vite.config'

test('a build without the controller stops: the builder would carry an empty one into every Handout', () => {
  // Arrange
  const missing = '/nowhere/dist/controller.js'

  // Act
  const build = () => controllerSourceFor('build', missing)

  // Assert
  expect(build).toThrow('/nowhere/dist/controller.js is missing')
})

test('the specs run without the controller: it is only what a build embeds', () => {
  // Arrange
  const missing = '/nowhere/dist/controller.js'

  // Act
  const source = controllerSourceFor('serve', missing)

  // Assert
  expect(source).toBe('')
})

test('a build carries the controller that was built', () => {
  // Arrange: a controller written for this spec, so it needs no build to have run
  const folder = mkdtempSync(join(tmpdir(), 'dw-controller-'))
  const built = join(folder, 'controller.js')
  writeFileSync(built, '(function () { /* the controller */ })()')

  // Act
  const source = controllerSourceFor('build', built)
  rmSync(folder, { recursive: true })

  // Assert
  expect(source).toBe('(function () { /* the controller */ })()')
})

test('a page template without its hover links stops the build: no Handout would light anything', () => {
  // Arrange
  const template = '<script>\nfunction startHoverLinks() {}\n</script>'

  // Act
  const build = () => hoverLinksModule(template)

  // Assert
  expect(build).toThrow('explainer/page.html holds no script between its hover links markers')
})
