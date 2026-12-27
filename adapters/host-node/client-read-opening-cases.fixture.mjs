// The same opening and receipt cases run through both installed entrances.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {createInstalledReadScratch, createReadScratch, observeAdoptedRead, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

async function observeReadOpening(directory, entrance, phase) {
  const original = await observeInstalledRead(directory, {entrance, phase}, 'original.json');
  assert.equal(original.openingCommitAttempts, 1,
    '[check-mutation:read-opening-no-retry] one COMMIT attempt changes delivery records');
  return original;
}

function readStoredPublicationOriginals(directory, ref) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, 'host', stateDirectory, journalDatabaseFile),
    {readOnly: true, allowExtension: false});
  try {
    const indexed = database.prepare(`SELECT CAST(body AS TEXT) AS wire
      FROM actql_records WHERE namespace = 'publication_contract'
        AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-public-index-entry/0.1'
        AND json_extract(CAST(body AS TEXT), '$.namespace_id') = ?
        AND json_extract(CAST(body AS TEXT), '$.authority_scope_cid') = ?
        AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?`)
      .all(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid);
    assert.equal(indexed.length, 1);
    const {invocation_cid: cid, result_manifest_cid: manifestCid} = JSON.parse(indexed[0].wire);
    const original = database.prepare(`SELECT revision, CAST(body AS TEXT) AS wire
      FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?`);
    const invocation = original.get(cid);
    assert.ok(invocation);
    assert.equal(invocation.revision, 0);
    const decoded = JSON.parse(invocation.wire);
    const {invocation_cid: identity, ...body} = decoded;
    assert.equal(body.version, 'actql-run-invocation/0.1');
    assert.equal(invocation.wire, canonicalJson(decoded));
    assert.equal(identity, cid);
    assert.equal(identity, `sha256:${createHash('sha256').update(canonicalJson(body)).digest('hex')}`);
    const storedManifest = original.get(manifestCid);
    assert.ok(storedManifest);
    const manifest = JSON.parse(storedManifest.wire);
    assert.equal(manifest.run_definition_cid, ref.runDefinitionCid);
    assert.equal(manifest.invocation_cid, identity);
    const resultDefinitionCid = manifest.results.answer.result_definition_cid;
    const definition = original.get(resultDefinitionCid);
    assert.ok(definition);
    assert.equal(definition.revision, 0);
    const result = JSON.parse(definition.wire);
    const {result_definition_cid: resultIdentity, ...resultBody} = result;
    assert.equal(resultBody.version, 'actql-result-definition/0.1');
    assert.equal(resultBody.result_name, 'answer');
    assert.equal(definition.wire, canonicalJson(result));
    assert.equal(resultIdentity, resultDefinitionCid);
    assert.equal(resultIdentity,
      `sha256:${createHash('sha256').update(canonicalJson(resultBody)).digest('hex')}`);
    return {invocation, definition};
  } finally {database.close();}
}

export function readOpeningCases(entrance) {
  const cases = [];
  for (const phase of ['before-commit', 'after-commit']) {
    cases.push({name: `${entrance}: opening reply lost ${phase} is looked up without reopening or consuming another grant`, run: async () => {
      const scratch = await createInstalledReadScratch('actql-read-opening-', `${entrance} ${phase}`);
      const directory = scratch.path;
      const original = await observeReadOpening(directory, entrance, phase);
      const expectedAttempts = phase === 'after-commit' ? 2 : 1;
      assert.equal(original.admissions.rows.length, expectedAttempts, '[check-mutation:read-opening-no-retry]');
      assert.deepEqual(original.counters, {lost: 1, readers: 1, physicalStarts: 1}, '[check-mutation:read-opening-no-retry]');
      const restored = await observeInstalledRead(directory, {entrance, phase,
        ref: original.ref, attemptId: original.attemptId}, 'restart.json');
      assert.deepEqual(restored.ref, original.ref);
      assert.equal(restored.status, 'succeeded');
      assert.deepEqual(restored.first, original.observed);
      assert.deepEqual(restored.second, original.observed);
      assert.deepEqual(restored.admissions, original.admissions);
      assert.deepEqual(restored.counters, {lost: 0, readers: 0, physicalStarts: 0});
      console.log('READ_OPENING_EVIDENCE', JSON.stringify({entrance, phase, ref: original.ref,
        attemptId: original.attemptId, expectedAttempts, lookup: original.observed.kind,
        readers: original.counters.readers, restart: restored.counters}));
      scratch.passed();
      scratch.close();
    }});
  }

  cases.push({name: `${entrance}: a process exit after delivery START preserves the unfinished original without replay`, run: async () => {
    const scratch = await createReadScratch('actql-delivery-start-exit-', `${entrance} delivery START exit`);
    const stopped = await observeAdoptedRead(scratch.path,
      {entrance, exitAfterStartCommit: true}, 'stopped.json', 'stopped.log', 19);
    assert.deepEqual(stopped.counters, {lost: 1, readers: 1, physicalStarts: 1});
    const {ref, attemptId, admissions} = stopped;
    assert.equal(admissions.rows.length, 2, 'one completed baseline and one unfinished delivery');
    const selected = admissions.rows.find(row => row.attempt.attempt_id === attemptId);
    assert.ok(selected);
    assert.equal(selected.grant.max_uses, 1);
    assert.equal(selected.usage.use_count, 1);
    assert.deepEqual(selected.usage.delivery_attempt_cids, [selected.attempt.delivery_attempt_cid]);
    assert.equal(stopped.originalRecord.state, 'streaming');
    assert.equal(stopped.originalRecord.sequence, 0);
    assert.equal(stopped.originalRecord.delivery_attempt_cid, selected.attempt.delivery_attempt_cid);
    assert.ok(stopped.records.length > 0);

    const cold = await observeAdoptedRead(scratch.path, {entrance, ref, attemptId,
      ...(entrance === 'https' ? {replayFormats: true} : {})}, 'restart.json');
    assert.deepEqual(cold.ref, ref);
    assert.equal(cold.status, 'succeeded');
    assert.equal(cold.first.kind, 'found');
    assert.deepEqual(cold.first.attempt, selected.attempt);
    assert.deepEqual(cold.first.record, stopped.originalRecord);
    assert.equal(cold.first.hostReleaseReceipt, null);
    assert.deepEqual(cold.second, cold.first);
    if (entrance === 'https') {
      assert.deepEqual(cold.replays, [
        {format: 'jsonl', status: 500, body: {code: 'ClientHostFailure'}},
        {format: 'csv', status: 500, body: {code: 'ClientHostFailure'}},
      ]);
    }
    assert.deepEqual(cold.admissions, admissions);
    assert.deepEqual(cold.records, stopped.records, 'reopening preserves the committed START without a second acknowledgement');
    assert.deepEqual(cold.counters, {lost: 0, readers: 0, physicalStarts: 0});
    scratch.passed();
    scratch.close();
  }});

  // The same actual published Program and physical Store exercise receipt
  // durability. These two-row cases do not establish the later 121-row Run.
  cases.push({name: `${entrance}: a lost failed-delivery COMMIT reply preserves the failure after restart`, run: async () => {
    const scratch = await createInstalledReadScratch('actql-read-failure-commit-', `${entrance} failed delivery`);
    const directory = scratch.path;
    const original = await observeInstalledRead(directory, {entrance, failedReadCommitLoss: true}, 'original.json');
    assert.deepEqual(original.counters, {lost: 1, readers: 1, physicalStarts: 1});
    const restored = await observeInstalledRead(directory,
      {entrance, ref: original.ref, attemptId: original.attemptId, failedReadCommitLoss: true,
        ...(entrance === 'https' ? {replayFormats: true} : {})}, 'restart.json');
    assert.deepEqual(restored.ref, original.ref);
    assert.equal(restored.status, 'succeeded');
    assert.deepEqual(restored.first, original.observed);
    assert.deepEqual(restored.second, original.observed);
    assert.deepEqual(restored.admissions, original.admissions);
    assert.deepEqual(restored.records, original.records);
    if (entrance === 'https') {
      assert.deepEqual(restored.replays, [
        {format: 'jsonl', status: 500, body: {code: 'ClientHostFailure'}},
        {format: 'csv', status: 500, body: {code: 'ClientHostFailure'}},
      ]);
    }
    assert.deepEqual(restored.counters, {lost: 0, readers: 0, physicalStarts: 0});
    scratch.passed();
    scratch.close();
  }});

  cases.push({name: `${entrance}: the public Result error withholds details of the same failed Reader and return`,
    run: async () => {
      const scratch = await createInstalledReadScratch('actql-read-return-refusal-', `${entrance} original Reader`);
      const original = await observeInstalledRead(scratch.path,
        {entrance, readerAndReturnRefused: true}, 'original.json');
      assert.deepEqual(original.counters, {lost: 0, readers: 1, physicalStarts: 1});
      const cold = await observeInstalledRead(scratch.path,
        {entrance, ref: original.ref, attemptId: original.attemptId, readerAndReturnRefused: true}, 'cold.json');
      assert.deepEqual(cold.ref, original.ref);
      assert.equal(cold.status, 'succeeded');
      assert.equal(cold.first.kind, 'found');
      assert.equal(cold.first.attempt.attempt_id, original.attemptId);
      assert.equal(cold.first.record.state, 'failed');
      assert.equal(cold.first.hostReleaseReceipt, null);
      assert.deepEqual(cold.first, cold.second);
      assert.deepEqual(cold.admissions, original.admissions);
      assert.deepEqual(cold.records, original.records);
      assert.deepEqual(cold.counters, {lost: 0, readers: 0, physicalStarts: 0});
      console.log('PUBLIC_READER_REFUSAL', JSON.stringify({entrance, code: original.readCode,
        sameAttempt: true, restartCounts: cold.counters}));
      scratch.passed();
      scratch.close();
    }});

  for (const completion of ['commit', 'fail', 'lost-reply']) {
    cases.push({name: `${entrance}: published Run read waits for durable receipt record (${completion})`, run: async () => {
      const scratch = await createInstalledReadScratch('actql-read-completion-', `${entrance} ${completion}`);
      const directory = scratch.path;
      const original = await observeInstalledRead(directory, {entrance, completion}, 'original.json');
      const publication = completion === 'commit' ? readStoredPublicationOriginals(directory, original.ref) : undefined;
      assert.deepEqual(original.counters, {lost: completion === 'lost-reply' ? 1 : 0,
        readers: 1, physicalStarts: 1});
      const restored = await observeInstalledRead(directory,
        {entrance, ref: original.ref, attemptId: original.attemptId}, 'restart.json');
      assert.deepEqual(restored.ref, original.ref);
      assert.equal(restored.status, 'succeeded');
      assert.deepEqual(restored.second, restored.first);
      assert.deepEqual(restored.admissions, original.admissions);
      assert.deepEqual(restored.counters, {lost: 0, readers: 0, physicalStarts: 0});
      if (publication !== undefined) assert.deepEqual(readStoredPublicationOriginals(directory, restored.ref), publication);
      if (original.expectCloseRetry) {
        assert.deepEqual(restored.first.attempt, original.observed.attempt);
        assert.equal(restored.first.record.state, 'succeeded');
        assert.notEqual(restored.first.hostReleaseReceipt, null);
      } else {
        assert.deepEqual(restored.first, original.observed);
      }
      console.log('READ_COMPLETION_EVIDENCE', JSON.stringify({entrance, completion,
        ref: original.ref, attemptId: original.attemptId, recordState: restored.first.record.state,
        receiptCid: restored.first.hostReleaseReceipt?.result_delivery_receipt_cid,
        closeRetryConfirmed: original.expectCloseRetry, restartCounts: restored.counters}));
      scratch.passed();
      scratch.close();
    }});
  }

  cases.push({name: `${entrance}: adopted published Run read retains the same receipt after restart`, run: async () => {
    const scratch = await createReadScratch('actql-read-completion-', `${entrance} durable receipt`);
    // The shared saved Result whitebox proves material return, sink finish and
    // the single terminal Write in order. Here both peers observe the public receipt.
    const original = await observeAdoptedRead(scratch.path, {entrance, publicReceipt: true}, 'original.json');
    assert.equal(original.physicalStarts, 1);
    const restored = await observeAdoptedRead(scratch.path, {
      entrance, publicReceipt: true, ref: original.ref, attemptId: original.attemptId,
    }, 'restart.json');
    assert.notEqual(restored.pid, original.pid);
    assert.deepEqual(restored.ref, original.ref);
    assert.equal(restored.status, 'succeeded');
    assert.deepEqual(restored.first, original.observed);
    assert.deepEqual(restored.second, original.observed);
    assert.equal(restored.physicalStarts, 0);
    scratch.passed();
    scratch.close();
  }});

  for (const {part, remove = false} of [
    {part: 'record'}, {part: 'receipt'}, {part: 'grant'}, {part: 'initial record'}, {part: 'unrelated record'},
    {part: 'attempt pointer'},
    {part: 'initial record', remove: true}, {part: 'receipt', remove: true}, {part: 'grant', remove: true},
  ]) {
    const damage = remove ? 'missing' : 'foreign';
    cases.push({name: `${entrance}: a ${damage} saved delivery ${part} does not affect a sibling attempt`, run: async () => {
      const initial = part === 'initial record';
      const retainStreaming = part === 'unrelated record';
      const seedStreaming = initial || retainStreaming;
      const scratch = await createReadScratch('actql-delivery-originals-', `${entrance} ${damage} ${part}`);
      const seeded = seedStreaming
        ? await observeAdoptedRead(scratch.path, {entrance, exitAfterStartCommit: true}, 'stopped.json', 'stopped.log', 19)
        : await observeAdoptedRead(scratch.path, {entrance, completedAttempts: 2}, 'original.json');
      const {ref, admissions} = seeded;
      const deliveries = seedStreaming ? [seeded.observed, seeded.baseline] : seeded.deliveries;
      const [original, sibling] = retainStreaming ? deliveries.toReversed() : deliveries;
      assert.equal(original.record.state, initial ? 'streaming' : 'succeeded');
      assert.deepEqual(seeded.counters, seedStreaming
        ? {lost: 1, readers: 1, physicalStarts: 1}
        : {lost: 0, readers: 2, physicalStarts: 1});
      assert.equal(sibling.record.state, retainStreaming ? 'streaming' : 'succeeded');
      assert.equal(admissions.rows.length, 2);
      assert.notEqual(original.attempt.attempt_id, sibling.attempt.attempt_id);
      assert.equal(original.attempt.run_definition_cid, sibling.attempt.run_definition_cid);
      const pointer = part === 'attempt pointer';
      const namespace = pointer ? 'delivery_attempt'
        : part === 'record' || retainStreaming ? 'delivery_record_head' : 'publication_contract';
      const key = attempt => {
        if (pointer) return createHash('sha256').update(attempt.attempt.attempt_id).digest('hex');
        if (namespace === 'delivery_record_head') return attempt.attempt.delivery_attempt_cid;
        if (part === 'receipt') return attempt.hostReleaseReceipt.result_delivery_receipt_cid;
        if (part === 'grant') return attempt.attempt.result_read_grant_cid;
        return attempt.record.delivery_record_cid;
      };
      const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
      const path = join(scratch.path, 'host', stateDirectory, journalDatabaseFile);
      const select = database => database.prepare(
        'SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
      const database = new DatabaseSync(path, {allowExtension: false});
      let edited, initialHead;
      try {
        const saved = select(database).get(namespace, key(original));
        const foreign = select(database).get(namespace, key(sibling));
        assert.ok(saved && foreign);
        assert.notDeepEqual(saved.body, foreign.body);
        if (pointer) {
          assert.equal(Buffer.from(saved.body).toString('utf8'), original.attempt.delivery_attempt_cid);
          assert.equal(Buffer.from(foreign.body).toString('utf8'), sibling.attempt.delivery_attempt_cid);
        }
        if (initial) {
          initialHead = select(database).get('delivery_record_head', original.attempt.delivery_attempt_cid);
          assert.ok(initialHead);
          if (!remove) {
            assert.equal(initialHead.revision, 0);
            assert.deepEqual(initialHead.body, saved.body);
          }
        }
        if (remove) {
          const deletion = database.prepare(
            'DELETE FROM actql_records WHERE namespace = ? AND record_key = ? AND body = ?');
          assert.equal(deletion.run(namespace, key(original), saved.body).changes, 1);
        } else {
          const update = database.prepare(
            'UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ? AND body = ?');
          assert.equal(update.run(foreign.body, namespace, key(original), saved.body).changes, 1);
          edited = {revision: saved.revision, body: foreign.body};
        }
      } finally {database.close();}

      const reopened = await observeAdoptedRead(scratch.path, {entrance, ref,
        attemptId: sibling.attempt.attempt_id, damagedAttemptId: original.attempt.attempt_id,
        ...(part === 'grant' && remove ? {missingGrant: true} : {})}, 'restart.json');
      assert.deepEqual(reopened.ref, ref);
      assert.equal(reopened.status, 'succeeded');
      assert.equal(reopened.refused, 'ClientHostFailure');
      assert.deepEqual(reopened.first, sibling);
      assert.deepEqual(reopened.second, sibling);
      let expectedAdmissions = admissions;
      if (part === 'grant') {
        expectedAdmissions = {...admissions,
          rows: admissions.rows.map(row => row.attempt.delivery_attempt_cid === original.attempt.delivery_attempt_cid
            ? {...row, grant: remove ? null : JSON.parse(Buffer.from(edited.body).toString('utf8'))}
            : row),
        };
      } else if (pointer) {
        const siblingAdmission = admissions.rows.find(row =>
          row.attempt.delivery_attempt_cid === sibling.attempt.delivery_attempt_cid);
        assert.ok(siblingAdmission);
        expectedAdmissions = {...admissions, rows: [siblingAdmission, siblingAdmission]};
      }
      assert.deepEqual(reopened.admissions, expectedAdmissions);
      assert.deepEqual(reopened.counters, {lost: 0, readers: 0, physicalStarts: 0});
      const readback = new DatabaseSync(path, {readOnly: true, allowExtension: false});
      try {
        const saved = select(readback).get(namespace, key(original));
        if (remove) assert.equal(saved, undefined);
        else {
          assert.equal(saved?.revision, edited.revision);
          assert.deepEqual(saved?.body, edited.body);
        }
        if (initial) assert.deepEqual(
          select(readback).get('delivery_record_head', original.attempt.delivery_attempt_cid), initialHead);
      } finally {readback.close();}
      scratch.passed();
      scratch.close();
    }});
  }
  return cases;
}
