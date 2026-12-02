import { defineConfig } from 'vitest/config'

export default defineConfig({
  test: {
    // Not `*.test.ts`: `claude plugin test` takes every such file under the plugin for a hooks test
    include: ['src/**/*.spec.ts'],
  },
})
