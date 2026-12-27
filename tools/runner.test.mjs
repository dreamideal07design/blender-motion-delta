// SPDX-License-Identifier: GPL-3.0-or-later
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { compare } from '../addon/delta.mjs'

const runner = fileURLToPath(new URL('../addon/runner.mjs', import.meta.url))
function run(input) {
  return spawnSync(process.execPath, [runner], { input, encoding: 'utf8', timeout: 10000 })
}

test('the documented JSON example exercises grouped anchor alignment', () => {
  const guide = readFileSync(new URL('../docs/develop.md', import.meta.url), 'utf8')
  const sample = guide.split('```json')[1].split('```')[0]
  const result = run(sample)
  assert.equal(result.status, 0, result.stderr)
  const data = JSON.parse(result.stdout)
  const peak = { value: 5, frame: 1, point: 1 }
  assert.deepEqual(data.summary.shift, [2, 0, 0])
  assert.deepEqual(data.reference, { frame: 0, within: 2, total: 2 })
  assert.deepEqual(data.summary.adjusted, peak)
  assert.deepEqual(data.intervals, [{ first: 1, last: 1, peak }])
  assert.deepEqual(data.groups[0].intervals, data.intervals)
  const repeat = JSON.parse('{' + guide.match(/`("repeat": \[[^\]]+\])`/)[1] + '}')
  const twice = run(JSON.stringify({ ...JSON.parse(sample), ...repeat }))
  assert.equal(twice.status, 0, twice.stderr)
  const report = JSON.parse(twice.stdout)
  assert.deepEqual(report.intervals, data.intervals)
  assert.deepEqual(report.repeat, {
    first_only: 1, second_only: 0, first_mismatch: 1, spread: peak,
  })
})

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

test('a second, shorter motion is available without altering the global peak', () => {
  const request = {
    a: Array(15).fill(0), points: 1,
    b: [5,0,0, 2,0,0, 4,0,0, 5,0,0, 3,0,0],
    review: { tolerance: 0.125 },
  }
  const result = run(JSON.stringify(request))
  assert.equal(result.status, 0, result.stderr)
  const { summary, frames, points, intervals } = JSON.parse(result.stdout)
  assert.deepEqual(summary.shift, [5,0,0])
  assert.equal(summary.adjusted.frame, 1)
  assert.deepEqual(frames.map(f => f.adjusted.value), [0,3,1,0,2])
  assert.deepEqual(points[0].world, summary.world)
  assert.deepEqual(intervals.map(r => [r.first,r.last,r.peak.frame]), [[1,2,1],[4,4,4]])
  request.review.min_frames = 2
  const longer = JSON.parse(run(JSON.stringify(request)).stdout)
  assert.deepEqual(longer.intervals, intervals.slice(0,1))
  assert.deepEqual(longer.summary, summary)
})

test('invalid review options cannot fall back to the legacy reply or leak input', () => {
  for (const review of [
    null, {}, {tolerance:-1}, {tolerance:0, point:1}, {tolerance:0, frame:2},
    {tolerance:0, min_frames:1.5}, {tolerance:0, space:'private-name'},
    {tolerance:0, translation:[1,2,3], frame:0}, {tolerance:0, private:1},
  ]) {
    const result = run(JSON.stringify({ a:[0,0,0], b:[123456,2,3], points:1, review }))
    assert.equal(result.status, 1)
    assert.equal(result.stdout, '')
    assert.doesNotMatch(result.stderr, /123456|private|\.mjs/)
  }
  assert.doesNotMatch(run('{"private-name":').stderr, /private-name/)
})

test('a replay can disagree on one group despite identical global intervals', () => {
  const request = {
    a: Array(12).fill(0), b: [0,0,0, 0,0,0, 1,0,0, 0,0,0], points: 2,
    review: { tolerance: 0, group_size: 1 },
  }
  const ordinary = JSON.parse(run(JSON.stringify(request)).stdout)
  assert.equal(ordinary.repeat, null)
  const replay = request.b.slice()
  replay[11] = 2
  const result = run(JSON.stringify({ ...request, repeat: replay }))
  assert.equal(result.status, 0, result.stderr)
  const data = JSON.parse(result.stdout)
  for (const k of ['summary', 'frames', 'points', 'intervals', 'reference']) {
    assert.deepEqual(data[k], ordinary[k])
  }
  assert.equal(data.repeat.first_mismatch, null)
  assert.deepEqual(data.second_shift, [0,0,0])
  assert.equal(data.groups[0].repeat.spread.value, 0)
  assert.deepEqual(data.groups[1].intervals, [])
  assert.deepEqual(data.groups[1].repeat, {
    spread: { value: 2, frame: 1, point: 1 },
    first_only: 0, second_only: 1, first_mismatch: 1,
  })
})

test('an invalid second pass cannot degrade to a single comparison', () => {
  const data = { a: [0,0,0], b: [0,0,0], points: 1 }
  const withRepeat = { ...data, repeat: [0,1,0] }
  for (const input of [
    JSON.stringify(withRepeat), ...[null, [], [0,'1',0], [0,0]].map(repeat =>
      JSON.stringify({ ...data, repeat, review: { tolerance: 0 } })),
    '{"a":[0,0,0],"b":[0,0,0],"points":1,"repeat":[0,1e999,0],"review":{"tolerance":0}}',
  ]) {
    const result = run(input)
    assert.equal(result.status, 1)
    assert.equal(result.stdout, '')
    assert.ok(result.stderr)
  }
})
