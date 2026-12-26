// SPDX-License-Identifier: GPL-3.0-or-later
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { compare } from '../addon/delta.mjs'

const runner = fileURLToPath(new URL('../addon/runner.mjs', import.meta.url))
function run(input) {
  return spawnSync(process.execPath, [runner], { input, encoding: 'utf8', timeout: 10000 })
}

test('stdin/stdout preserve the nine values and zero-based indices', () => {
  const result = run(JSON.stringify({
    a: [0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
    b: [3, 0, 0, 6, 0, 0, -2, 0, 0, 5, 0, 0],
    points: 2,
  }))
  assert.equal(result.status, 0, result.stderr)
  assert.deepEqual(JSON.parse(result.stdout), [5, 0, 1, 6, 1, 0, 4, 0, 0])
})

test('bad JSON, wrong sizes and invalid numbers never produce a zero score', () => {
  for (const input of [
    '{bad json',
    '{"a":[0,0,0],"b":[1e999,0,0],"points":1}',
    '{"a":[0,0,0],"b":[1e300,0,0],"points":1}',
    '{"a":[0,0,0],"b":[0,0,"1"],"points":1}',
    '{"a":[0,0,0],"b":[],"points":1}',
    '{"a":[0,0,0],"b":[0,0,0],"points":0.5}',
    '{"a":[0,0,0],"b":[0,0,0],"points":4294967297}',
  ]) {
    const result = run(input)
    assert.equal(result.status, 1)
    assert.equal(result.stdout, '')
    assert.ok(result.stderr)
  }
})

test('known displacement injected at each point and each noninitial frame', () => {
  const points = 4
  const frames = 5
  const shift = [2, -3, 1]
  const original = Float64Array.from({ length: points * frames * 3 }, (_, i) => i / 8)
  for (let frame = 1; frame < frames; frame++) {
    for (let point = 0; point < points; point++) {
      const after = original.map((x, i) => x + shift[i % 3])
      const offset = 3 * (frame * points + point)
      after[offset] += 3
      after[offset + 2] += 4
      const values = Array.from(compare(original, after, points))
      assert.deepEqual(values.slice(1), [frame, point, 5, frame, point, ...shift])
      assert.ok(Math.abs(values[0] - Math.sqrt(59)) < 1e-12)
    }
  }
})
