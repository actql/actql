// Read the authenticated fixed input and the original Content holding in a
// fresh process. No Source, encoder or Model sender is installed.
import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import {existsSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {readCombinedModelEvidenceFile} from '../../../scripts/fixtures/model-custody-fixture.mjs';
import {loadPrivateEvidenceKey} from './raw-private-evidence-key.fixture.mjs';
import * as moon from '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../../host-common/runtime-core.mjs';
import {createPhysicalHoldingRecordReader, createPhysicalHoldingReaders,
  createPhysicalHoldingObjectVerifier} from '../../store-local/physical-holding-record-reader.mjs';
import {createPublicationObjectConsumer} from '../../store-local/publication-object-consumer.mjs';
import {syncDirectoryPath} from '../../store-local/publication-store-io.mjs';
import {issueStoredGeneratedContent} from '../generated-content-holding.mjs';

const [root, expectedRun] = process.argv.slice(2);
const parse = value => JSON.parse(Buffer.from(value).toString('utf8'));
const cid = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
for (const path of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
  'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3']) {
  assert.equal(existsSync(join(root, path)), false, path);
}
const database = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
let snapshot, run, inputCid, scopeCid;
try {
  const runs = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").all();
  assert.equal(runs.length, 1);
  run = parse(runs[0].body);
  const definition = JSON.parse(run.run_definition);
  assert.equal(definition.run_definition_cid, expectedRun);
  const checkpoint = JSON.parse(JSON.parse(run.checkpoint).checkpoint);
  assert.equal(checkpoint.run_definition_cid, expectedRun);
  assert.equal(checkpoint.kind, 'model_invocation');

  const point = database.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
  const scope = point.get('client_model_call_scopes', expectedRun);
  assert.equal(scope?.revision, 0);
  const scopeWire = Buffer.from(scope.body).toString('ascii');
  assert.match(scopeWire, /^sha256:[0-9a-f]{64}sha256:[0-9a-f]{64}$/u);
  scopeCid = scopeWire.slice(0, 71);
  inputCid = scopeWire.slice(71);
  const holding = `captured-input:${expectedRun}:${inputCid}`;
  const reference = point.get('model_evidence_custody', holding);
  assert.equal(reference?.revision, 0);
  const envelope = parse(readCombinedModelEvidenceFile(root, holding, reference.body));
  assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
  const {key} = await loadPrivateEvidenceKey(join(root, 'checkpoints'));
  try {
    const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
    decipher.setAAD(Buffer.from(`${envelope.version}\0captured_input\0${inputCid}`));
    decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
    const bytes = Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
    assert.equal(cid(bytes), inputCid);
    snapshot = parse(bytes);
  } finally { key.fill(0); }
} finally { database.close(); }

const recovery = snapshot.contentGeneration;
assert.ok(recovery);
const [, storeAuthorityCid] = JSON.parse(run.publication_binding);
assert.equal(recovery.binding.content_store_cid, storeAuthorityCid);
const publication = join(root, 'publication');
const bound = {maxObjectBytes: 1000000, maxObjects: 10000};
const live = () => Date.now() < Date.parse(recovery.binding.expires_at);
const active = () => assert.ok(live());
const hex = value => {
  assert.match(value, /^sha256:[0-9a-f]{64}$/u);
  return value.slice(7);
};
const objectPath = value => join(publication, 'objects', hex(value));
const consume = createPublicationObjectConsumer(bound, objectPath, hex, active, 65536);
const reader = createPhysicalHoldingRecordReader(bound, namespace => namespace === 'content' || namespace === 'publication-private');
const readers = createPhysicalHoldingReaders(active, hex,
  holding => reader.readPhysicalHoldingAt(join(publication, 'physical-holdings', hex(holding) + '.json'), holding),
  holding => reader.readPhysicalHoldingAt(join(publication, 'physical-holding-deletions', hex(holding) + '.json'), holding),
  createPhysicalHoldingObjectVerifier(object => consume(object, () => {})), new Map(), consume);
const store = {storeAuthorityCid, status: () => ({closed: !live()}), ...readers,
  async commitPhysicalHolding(holding, prepared) {
    assert.deepEqual(prepared, []);
    assert.deepEqual(await readers.inspectPhysicalHolding(holding.holding_cid), holding);
    await syncDirectoryPath(join(publication, 'physical-holdings'));
    assert.deepEqual(await readers.inspectPhysicalHolding(holding.holding_cid), holding);
  }};
const read = async holding => {
  const chunks = [];
  await store.consumePhysicalHolding(holding, 0, chunk => chunks.push(Buffer.from(chunk)));
  return Buffer.concat(chunks);
};
const {key} = await loadPrivateEvidenceKey(join(root, 'checkpoints'));
try {
  for (const proof of recovery.bindings) {
    const envelope = parse(await read(proof.holdingCid));
    assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
    const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
    decipher.setAAD(Buffer.from(`${envelope.version}\0${proof.name}\0${proof.semanticCid}`));
    decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
    const body = Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
    assert.equal(body.toString('utf8'), proof.wire);
  }
} finally { key.fill(0); }

const control = runtimeCore(moon).contentGenerationControl;
const limits = {maxBytes: 16384, maxNodes: 256, maxDepth: 32, maxTextUnits: 16384};
const candidate = control.recoveryCandidate(recovery.referenceWire, recovery.binding, limits);
const reference = await issueStoredGeneratedContent({store, control, candidate,
  holdingCid: recovery.byteHoldingCid,
  workspaceScopeCid: recovery.binding.workspace_scope_cid,
  effectiveDataPolicyCid: recovery.binding.effective_data_policy_cid,
  available: live, authorize: live, limits});
assert.ok(reference);
const recovered = await read(recovery.byteHoldingCid);
process.stdout.write(JSON.stringify({runDefinitionCid: expectedRun, scopeCid, inputCid, snapshot,
  recoveredReferenceWire: control.inspect(candidate).wire, recoveredBytes: recovered.toString('utf8')}));
