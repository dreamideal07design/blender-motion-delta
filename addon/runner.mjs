// SPDX-License-Identifier: GPL-3.0-or-later
import { readFileSync } from 'node:fs'
import { compare } from './delta.mjs'

function run({ a, b, points }) {
  if (!Number.isInteger(points) || points < 1 || points > 4096 ||
      ![a, b].every(values => Array.isArray(values) && values.every(Number.isFinite))) {
    throw new Error('Malformed coordinates or point count')
  }
  const result = Array.from(compare(new Float64Array(a), new Float64Array(b), points))
  if (result.length !== 9 || !result.every(Number.isFinite)) {
    throw new Error('Cannot compare these snapshots')
  }
  return result
}

try {
  const result = run(JSON.parse(readFileSync(0, 'utf8')))
  process.stdout.write(JSON.stringify(result))
} catch (error) {
  // Avoid echoing input coordinates if the JSON parser reports a syntax error.
  process.stderr.write(error instanceof SyntaxError ? 'Invalid JSON\n' : error.message + '\n')
  process.exitCode = 1
}
