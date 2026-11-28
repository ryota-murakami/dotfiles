// The config reads files beside itself: it runs under Node, as vite runs it, not in a page
// @vitest-environment node
import { expect, test } from 'vitest'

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
  // Act
  const source = controllerSourceFor('build')

  // Assert
  expect(source.length).toBeGreaterThan(1_000)
})
