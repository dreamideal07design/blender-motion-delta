// SPDX-License-Identifier: GPL-3.0-or-later
import { readFileSync } from 'node:fs'
import { compare, review } from './delta.mjs'

// The child process is local and stateless. Carry only numeric data across
// the boundary. Never echo coordinates, file paths or a parser's input excerpt.
class RequestError extends Error {}

function run(request) {
  if (!request || typeof request !== 'object' ||
      Object.keys(request).some(k => !['a', 'b', 'points', 'review'].includes(k))) {
    throw new RequestError('Invalid request fields')
  }
  const { a, b, points } = request
  if (!Number.isInteger(points) || points < 1 || points > 4096 ||
      ![a, b].every(values => Array.isArray(values) && values.every(Number.isFinite))) {
    throw new RequestError('Malformed coordinates or point count')
  }
  const before = new Float64Array(a)
  const after = new Float64Array(b)
  if (Object.hasOwn(request, 'review')) {
    const result = review(before, after, points, JSON.stringify(request.review))
    const parsed = JSON.parse(result)
    if (parsed.error) throw new RequestError(parsed.error)
    return result
  }
  const result = Array.from(compare(before, after, points))
  if (result.length !== 9 || !result.every(Number.isFinite)) {
    throw new RequestError('Cannot compare these snapshots')
  }
  return JSON.stringify(result)
}

try {
  process.stdout.write(run(JSON.parse(readFileSync(0, 'utf8'))))
} catch (error) {
  const message = error instanceof RequestError ? error.message
    : error instanceof SyntaxError ? 'Invalid JSON' : 'Comparison failed'
  process.stderr.write(message + '\n')
  process.exitCode = 1
}
