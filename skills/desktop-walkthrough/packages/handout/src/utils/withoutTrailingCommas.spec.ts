import { expect, test } from 'vitest'

import { withoutTrailingCommas } from './withoutTrailingCommas'

test('the commas that close a srcset candidate go; a comma inside the address stays', () => {
  // Arrange
  const addresses = ['shot.png,,', 'a,b.png', ',,,', '']

  // Act
  const cleaned = addresses.map(withoutTrailingCommas)

  // Assert
  expect(cleaned).toEqual(['shot.png', 'a,b.png', '', ''])
})

test('a long run of commas inside an address is read once, however long it is', () => {
  // Arrange: a run a pattern would try from each of its commas
  const address = `a${','.repeat(400_000)}b`

  // Act
  const cleaned = withoutTrailingCommas(address)

  // Assert
  expect(cleaned).toBe(address)
})
