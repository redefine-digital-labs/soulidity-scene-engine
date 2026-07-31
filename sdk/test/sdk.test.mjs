import assert from 'node:assert/strict'
import test from 'node:test'

import {
  RUN_PHASE,
  buildAbortOwnershipChangeTx,
  buildAbortTimeoutTx,
  bytesToHex,
  parseEngineEvent,
  parseMoveObjectFields,
  utf8,
} from '../dist/index.js'

test('parses an engine event and rejects unrelated modules', () => {
  const parsed = parseEngineEvent(
    {
      type: '0xabc::runtime::RunPhaseChanged',
      parsedJson: { phase: RUN_PHASE.LOCKED, run_id: '0x1' },
      id: { txDigest: 'digest', eventSeq: '0' },
    },
    '0xabc',
  )
  assert.equal(parsed?.name, 'RunPhaseChanged')
  assert.equal(parsed?.fields.phase, RUN_PHASE.LOCKED)
  assert.equal(
    parseEngineEvent({ type: '0xabc::other::RunPhaseChanged', parsedJson: {} }),
    null,
  )
})

test('recognizes outcome-neutral random commitment events', () => {
  const parsed = parseEngineEvent({
    type: '0xabc::runtime::RandomCommitted',
    parsedJson: { run_id: '0x1', turn: '0', roll: '42' },
  })
  assert.equal(parsed?.name, 'RandomCommitted')
  assert.equal(parsed?.fields.roll, '42')
})

test('parses typed Move fields and byte helpers', () => {
  const fields = parseMoveObjectFields(
    {
      dataType: 'moveObject',
      type: '0xabc::runtime::SoloRun',
      fields: { phase: RUN_PHASE.LOBBY },
    },
    '::runtime::SoloRun',
  )
  assert.deepEqual(fields, { phase: RUN_PHASE.LOBBY })
  assert.equal(utf8([83, 111, 117, 108]), 'Soul')
  assert.equal(bytesToHex([0, 15, 255]), '0x000fff')
})

test('builds a wallet-callable timeout PTB', () => {
  const tx = buildAbortTimeoutTx({
    packageId: '0xabc',
    runId: '0x123',
    profileId: '0x124',
    vaultId: '0x125',
    treasuryId: '0x126',
  })
  const data = tx.getData()
  assert.equal(data.commands.length, 1)
  assert.equal(data.inputs.length, 5)
  assert.equal(data.commands[0].MoveCall.function, 'abort_after_timeout')
  assert.equal(data.commands[0].MoveCall.arguments.length, 5)
})

test('builds ownership abort with all bound objects', () => {
  const tx = buildAbortOwnershipChangeTx({
    packageId: '0xabc',
    runId: '0x123',
    profileId: '0x124',
    soulStateId: '0x501',
    vaultId: '0x125',
    treasuryId: '0x126',
  })
  const data = tx.getData()
  assert.equal(data.inputs.length, 6)
  assert.equal(data.commands[0].MoveCall.function, 'abort_for_ownership_change')
  assert.equal(data.commands[0].MoveCall.arguments.length, 6)
})
