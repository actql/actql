import assert from 'node:assert/strict';
import {createHash, createPublicKey, verify} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';

const runtime = await loadCheckpointRuntime();

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

// Test-side canonical JSON for ASCII fixtures: sorted keys, no whitespace.
// Cross-checked against the core below before any fixture relies on it.
const canonical = (value: unknown): string => {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value !== null && typeof value === 'object') {
    return `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${canonical((value as Record<string, unknown>)[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
};
const cidOf = (value: unknown) =>
  `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;

const core = (result: string) => {
  const value = JSON.parse(result);
  assert.equal(value.ok, true, value.issue);
  return value;
};

function effectBody({
  runId = 'run-1', checkpointId = 'cp-1', unitId = 'unit-7',
  requirements = ['effect_scope_approved', 'partial_application_accepted'],
  expiresAt = '2026-09-26T10:00:00.000Z',
} = {}) {
  return {
    version: 'actql-execution-checkpoint/0.1',
    checkpoint_id: checkpointId,
    run_id: runId,
    run_definition_cid: cid('1'),
    continuation_state_cid: cid('2'),
    subject: {kind: 'run_unit', run_id: runId, unit_id: unitId,
      continuation: 'resume_unit'},
    phase: 'commit',
    kind: 'effect_set',
    required_artifact: {artifact_type: 'effect_set_preview',
      artifact_cid: cid('3')},
    review_projection_cid: cid('4'),
    requirements,
    reason_code: 'effect_review_required',
    human_summary: 'Apply two ticket updates',
    created_at: '2026-09-25T10:00:00.000Z',
    expires_at: expiresAt,
  };
}

test('test canonical JSON agrees with the core Checkpoint identity', () => {
  const sealed = JSON.parse(runtime.checkpointSealBody(
    JSON.stringify(effectBody())));
  assert.equal(sealed.ok, true);
  assert.equal(sealed.checkpoint_cid, cidOf(effectBody()));
  assert.equal(sealed.checkpoint_wire,
    canonical({...effectBody(), checkpoint_cid: sealed.checkpoint_cid}));
});

// Fixed vectors computed independently of product code
// (portability/corpus/checkpoint-resolution-signatures.json).
test('core signature preimages match the pinned Resolution vectors', () => {
  const corpus = JSON.parse(readFileSync(new URL(
    '../../portability/corpus/checkpoint-resolution-signatures.json',
    import.meta.url), 'utf8'));
  const spki = (raw: string) => createPublicKey({
    key: Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'),
      Buffer.from(raw, 'base64')]),
    format: 'der', type: 'spki',
  });
  assert.equal(corpus.cases.length, 3);
  for (const c of corpus.cases) {
    const wire = JSON.stringify(c.artifact);
    const {preimage} = core(c.kind === 'checkpoint_resolution' ?
      runtime.resolutionProofPreimage(wire) :
      runtime.verifiedAttestationPreimage(wire));
    assert.equal(preimage, c.expected_unsigned_cid, c.id);
    // The Host port verifies Ed25519 over exactly that text.
    const signature = Buffer.from(c.artifact[c.signature_field].signature,
      'base64');
    const key = spki(corpus.public_keys[c.key]);
    assert.equal(verify(null, Buffer.from(preimage, 'utf8'), key, signature),
      true, c.id);
    assert.equal(verify(null, Buffer.from(c.expected_self_cid, 'utf8'), key,
      signature), false, c.id);
    // A Resolution preimage is not accepted as a wrapper preimage.
    const other = JSON.parse(c.kind === 'checkpoint_resolution' ?
      runtime.verifiedAttestationPreimage(wire) :
      runtime.resolutionProofPreimage(wire));
    assert.equal(other.ok, false, c.id);
  }
});
