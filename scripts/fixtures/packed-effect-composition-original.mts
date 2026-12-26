import assert from 'node:assert/strict';
import {createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {RunReference} from '@actql/sdk';
import {contentCid} from './configuration-wire.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../../adapters/store-local/local-sqlite-format.generated.mjs';

const cid = /^sha256:[a-f0-9]{64}$/u;
const members = ['save_0', 'save_1'];

export function packedCompositionSigner(directory: string, reviewerId: string, authorityScopeCid: string) {
  const key = createPrivateKey(readFileSync(join(directory, localSqliteCombinedFormat.storeLocation.stateDirectory,
    'local-signing-key.pem')));
  const publicKey = createPublicKey(key).export({type: 'spki', format: 'der'}).subarray(-32);
  const keyId = contentCid({algorithm: 'ed25519', public_key: publicKey.toString('base64'),
    version: 'actql-local-signing-public-key/0.1'});
  return {keyId, reviewerId, authorityScopeCid, sign: (bytes: Uint8Array) => sign(null, bytes, key)};
}

function records(database: DatabaseSync, namespace: string) {
  return database.prepare('SELECT record_key AS key, revision, CAST(body AS TEXT) AS wire ' +
    'FROM actql_records WHERE namespace = ? ORDER BY record_key').all(namespace).map(row => ({
    key: String(row.key), revision: Number(row.revision), wire: String(row.wire),
  }));
}

function single(database: DatabaseSync, namespace: string) {
  const rows = records(database, namespace);
  assert.equal(rows.length, 1, namespace);
  return rows[0];
}

function waitingOwner(database: DatabaseSync, directory: string) {
  const runs = records(database, 'client_runs');
  if (runs.length === 0) return;
  assert.equal(runs.length, 1);
  const run = runs[0];
  const original = JSON.parse(run.wire);
  if (typeof original.checkpoint !== 'string') return;
  const saved = JSON.parse(original.checkpoint);
  const checkpoint = JSON.parse(saved.checkpoint);
  assert.equal(checkpoint.kind, 'effect_set');
  assert.equal(checkpoint.run_definition_cid, JSON.parse(original.run_definition).run_definition_cid);
  assert.equal(saved.resolution_cid, null);
  assert.deepEqual(saved.effect_ledger, []);

  const owner = single(database, 'effect_result_payload_owner');
  const payload = single(database, 'publication_payload');
  const sealed = JSON.parse(payload.wire);
  const request = JSON.parse(sealed.request_json);
  assert.match(owner.key, cid);
  assert.equal(owner.revision, 0);
  assert.equal(payload.key, owner.key);
  assert.deepEqual(JSON.parse(owner.wire), ['actql-native-effect-result-payload-owner/0.1',
    checkpoint.run_definition_cid, run.key, checkpoint.checkpoint_cid, sealed.request_cid]);
  assert.equal(sealed.state, 'sealed');
  assert.equal(request.material_generation_cid, owner.key);
  assert.equal(Number(request.row_count), 2);
  assert.equal(single(database, 'publication_payload_allocation').key, owner.key);
  assert.equal(single(database, 'client_effect_custody').key, run.key);
  assert.equal(single(database, 'effect_capture_custody').key, request.publication_attempt_cid);
  for (const namespace of ['effect_checkpoint_custody', 'effect_continuation_custody', 'effect_review_custody']) {
    const row = single(database, namespace);
    assert.equal(row.key, checkpoint.checkpoint_cid);
    assert.equal(row.revision, 0);
  }
  assert.equal(single(database, 'effect_preview_custody').revision, 0);
  const reservations = database.prepare('SELECT reserved_bytes, reserved_objects FROM actql_capacity ' +
    "WHERE namespace = 'publication_payload' AND reservation_key = ?").all(owner.key);
  assert.equal(reservations.length, 1);
  assert.equal(Number(reservations[0].reserved_bytes), Number(sealed.actual_bytes));
  assert.equal(Number(reservations[0].reserved_objects), 1);
  const bytes = readFileSync(join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory,
    'payload-' + owner.key.slice(7)));
  assert.equal(bytes.byteLength, Number(sealed.actual_bytes));
  assert.equal('sha256:' + createHash('sha256').update(bytes).digest('hex'), sealed.physical_digest);
  return {run: checkpoint.run_definition_cid, checkpoint: checkpoint.checkpoint_cid, owner: owner.key,
    preview: checkpoint.required_artifact.artifact_cid, pid: process.pid};
}

function publishedMembers(database: DatabaseSync, ref: RunReference) {
  const index = database.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'public_index' " +
    "AND json_extract(CAST(body AS TEXT), '$[1][1]') = ? AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?")
    .get(ref.authorityScopeCid, ref.runDefinitionCid);
  if (index === undefined) return;
  const [, , , captureCid] = JSON.parse(String(index.wire));
  assert.match(captureCid, cid);
  const capture = database.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?")
    .get(captureCid);
  assert.ok(capture);
  const context = JSON.parse(String(capture.wire)).effect_context;
  assert.deepEqual(Object.keys(context.effect_source_holding_cids).sort(), members);
  assert.deepEqual(Object.keys(context.effect_source_artifacts).sort(), members);
  const holdings = members.map(id => context.effect_source_holding_cids[id]);
  assert.equal(new Set(holdings).size, 2);
  for (const holding of holdings) assert.match(holding, cid);
  const artifact = context.effect_source_artifacts[members[0]].result_artifact_cid;
  assert.match(artifact, cid);
  assert.equal(context.effect_source_artifacts[members[1]].result_artifact_cid, artifact);

  const run = single(database, 'client_runs');
  const saved = JSON.parse(JSON.parse(run.wire).checkpoint);
  const checkpoint = JSON.parse(saved.checkpoint);
  assert.equal(checkpoint.run_definition_cid, ref.runDefinitionCid);
  assert.match(saved.resolution_cid, cid);
  const preview = checkpoint.required_artifact.artifact_cid;
  const ledger = records(database, 'client_effect_ledger_entries').map(row => JSON.parse(row.wire));
  assert.ok(ledger.every(entry => entry.effect_preview_cid === preview));
  const applied = ledger.filter(entry => entry.state === 'applied');
  const memberIds = [...new Set(applied.map(entry => entry.original_membership_cid))];
  assert.equal(memberIds.length, 2);
  for (const id of memberIds) {
    assert.match(id, cid);
    assert.equal(applied.filter(entry => entry.original_membership_cid === id).length, 2);
  }
  const locators = new Set(applied.map(entry => entry.logical_item_locator_cid));
  assert.equal(locators.size, 4);
  for (const locator of locators) {
    assert.deepEqual(ledger.filter(entry => entry.logical_item_locator_cid === locator)
      .map(entry => entry.state).sort(), ['applied', 'dispatching', 'prepared']);
  }
  const receipts = records(database, 'client_effect_row_receipt').map(row => JSON.parse(row.wire));
  assert.deepEqual(receipts.map(receipt => receipt.receipt_cid).sort(),
    applied.map(entry => entry.outcome_receipt_cid).sort());
  assert.ok(receipts.every(receipt => receipt.typed_outcome.state === 'applied'));
  const owner = single(database, 'effect_result_payload_owner');
  assert.equal(owner.revision, 0);
  return {run: ref.runDefinitionCid, checkpoint: checkpoint.checkpoint_cid, owner: owner.key,
    preview, holdings, captureCid, pid: process.pid};
}

// Observe provisionally inside the owning Write and report only once SQLite
// has committed it. The first matching COMMIT must already carry the proof.
export function observePackedCompositionCommit(directory: string,
  observe: (stage: string, proof: object) => void, ref?: RunReference) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  let observed = false;
  DatabaseSync.prototype.exec = function(sql) {
    let proof;
    if (!observed && sql === 'COMMIT' && this.location('main') === path) {
      if (ref !== undefined) proof = publishedMembers(this, ref);
      else proof = waitingOwner(this, directory);
    }
    const result = execute.call(this, sql);
    if (proof !== undefined) {
      observed = true;
      observe(ref === undefined ? 'review' : 'publication', proof);
    }
    return result;
  };
}
