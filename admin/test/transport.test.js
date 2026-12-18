import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { pack, unpack } from '../src/transport.js'

const example = JSON.parse(
  readFileSync(new URL('../../examples/strength.json', import.meta.url), 'utf8'),
)

test('editor preserves the shared wire format, order and repeated steps', () => {
  const doc = unpack(example)
  assert.deepEqual(doc.practices[2].steps, [
    { practiceId: 'a', seconds: 180 },
    { practiceId: 'b', seconds: 60 },
    { practiceId: 'b', seconds: 60 },
  ])
  assert.equal(doc.practices[1].unitLabel, 'повторы')
  assert.deepEqual(pack(doc), example)
})

test('only set fields leave the editor', () => {
  const doc = unpack(example)
  doc.adminUid = 'private'
  doc.practices[0].extra = 'internal'
  assert.deepEqual(pack(doc), example)
})

test('step tick settings stay with each occurrence through editing', () => {
  const doc = unpack(example)
  doc.practices[2].steps[1].tickSeconds = 0
  doc.practices[2].steps[2].tickSeconds = 7
  const wire = pack(doc)
  assert.equal(wire.version, 2)
  assert.deepEqual(wire.steps.rows.map((row) => row[3]), [null, 0, 7])
  assert.deepEqual(pack(unpack(wire)), wire)
})
