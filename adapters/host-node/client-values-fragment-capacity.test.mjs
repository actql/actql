import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, readdir, rename, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getSubmissionAttempt, getSubmissionInput} from '@actql/sdk';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {open} from '../../packages/node/index.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';

function program(rows, steps, fields) {
  return {version: 'actql/0.1', id: 'values-fragment-capacity', stages: [{
    id: 'main', inputs: {}, steps: [{as: 'input', values: {
      schema: {id: {type: 'number', nullable: false}}, rows,
    }}, ...steps], results: {rows: {from: steps.at(-1)?.as ?? 'input', fields}},
  }], results: {answer: {from: {stage: 'main', result: 'rows'}}}};
}

async function withClient(valuesMaxRows, run, {resultNames = ['answer'], storeObjects, journalRecordLimit} = {}) {
  const root = await mkdtemp(join(tmpdir(), 'actql-fragment-capacity-'));
  const directory = join(root, 'host');
  await adoptValuesHost(directory, {resultNames, storeObjects, valuesMaxRows, journalRecordLimit});
  const client = await open({stateDir: directory});
  let closed = false;
  try { await run(client, directory); }
  finally {
    // Retain the original Client while the independent bounded cleanup owner
    // advances. A terminal Run is not evidence that physical release finished.
    for (let attempt = 0; attempt < 256; attempt++) {
      try { await client.close(); closed = true; break; }
      catch (error) {
        if (error.code !== 'ClientCleanupPending') throw error;
        await new Promise(resolve => setTimeout(resolve, 1));
      }
    }
    assert.equal(closed, true, 'original Client cleanup must settle');
    if (closed) await rm(root, {recursive: true, force: true});
  }
}

function records(directory) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    journal.exec('BEGIN');
    const original = journal.prepare(`SELECT record_key, revision, body
      FROM actql_records WHERE namespace = ? ORDER BY record_key`);
    return {
      submissions: journal.prepare(`SELECT record_key, revision, CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace = 'client_submitted_intents' ORDER BY record_key`).all(),
      runs: original.all('client_runs'),
      decisions: original.all('client_run_execution_decisions'),
      usage: journal.prepare(`SELECT namespace, record_key, revision, CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace IN ('client_submitted_intent_usage', 'client_submitted_intent_custody')
        ORDER BY namespace, record_key`).all(),
      committed: original.all('public_index'),
    };
  } finally {journal.close();}
}

// Measure the saved wire at the reserved revision widths, keeping the actual
// Result observations unless the caller selects the all-unknown observation.
function atMaximumWidths(body, {allUnknown = false, unknownReason = 'verification_pending'} = {}) {
  const row = JSON.parse(body);
  const original = JSON.parse(row.run_state_original);
  const state = JSON.parse(original.state);
  const key = JSON.parse(row.run_state_key);
  for (const value of [state, key]) {
    if (allUnknown) {
      value.next_action.kind = 'refresh_availability';
      for (const observation of Object.values(value.result_availability)) {
        observation.reason = unknownReason;
        observation.state = 'unknown';
      }
      value.result_available = false;
    }
    value.control.revision = 2147483647;
  }
  state.revision = Number.MAX_SAFE_INTEGER;
  row.run_state_revision = Number.MAX_SAFE_INTEGER;
  const admission = JSON.parse(row.run_admission);
  admission.admitted_revision = '9223372036854775807';
  row.run_admission = JSON.stringify(admission);
  original.state = JSON.stringify(state);
  row.run_state_key = JSON.stringify(key);
  row.run_state_original = JSON.stringify(original);
  return Buffer.byteLength(JSON.stringify(row));
}

function assertRetainedIntentUsage({submissions, usage}) {
  const bytes = submissions.reduce((total, {body}) =>
    total + Buffer.byteLength(JSON.parse(body).intent), 0);
  const retained = usage.find(row => row.record_key === 'retained');
  assert.equal(retained?.body, `${submissions.length}:${bytes}`);
}

function requireCapacityRefusal(error) {
  assert.equal(error.code, 'SubmissionRefused');
  assert.equal(error.outcome.reason, 'admission_capacity');
  assert.equal(error.outcome.guarantee, 'attempt_uncommitted_unconsumed');
  return true;
}

// Each Named Result contributes a complete artifact to the terminal Manifest.
function exceedingSavedManifest(input) {
  const result = Object.values(input.results)[0];
  const added = Object.fromEntries(Array.from({length: 156}, (_, index) => [`r${index}`, result]));
  return {...input, results: {...input.results, ...added}};
}

const legacySubmittedRowBytes = 262144;

test('Node inline VALUES saves the funded terminal row and refuses a Manifest that cannot fit', async () => {
  await withClient(100000, async (client, directory) => {
    const input = program([{id: 1}, {id: 2}], [], ['id']);
    const source = JSON.stringify(input);
    const submit = padding => client.startSource(' '.repeat(padding) + source, {format: 'json'});

    const baseline = await submit(0);
    assert.equal((await baseline.wait()).status, 'succeeded');
    const first = records(directory).submissions;
    assert.equal(first.length, 1);
    const padding = legacySubmittedRowBytes + 1 - atMaximumWidths(first[0].body, {allUnknown: true});

    const results = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory);
    const existing = new Set(await readdir(results));
    const accepted = await submit(padding);
    for (let attempt = 0; records(directory).committed.length < 2 && attempt < 3000; attempt++) {
      await new Promise(resolve => setTimeout(resolve, 10));
    }
    assert.equal(records(directory).committed.length, 2);
    const added = (await readdir(results)).filter(name => name.startsWith('payload-') && !existing.has(name));
    assert.equal(added.length, 1);
    const payload = join(results, added[0]), hidden = join(directory, 'temporarily-unavailable-payload');
    // A temporary loss of the physical generation exercises the largest
    // first terminal observation. Restore the same inode for the public read.
    await rename(payload, hidden);
    try {
      assert.equal((await accepted.wait()).status, 'succeeded');
      const saved = records(directory).submissions.find(row => row.record_key !== first[0].record_key);
      assert.equal(atMaximumWidths(saved.body, {allUnknown: true}), legacySubmittedRowBytes + 1);
      // The observed Store failure has a shorter reason than the
      // VerificationPending state reserved at submission.
      assert.equal(Buffer.byteLength(saved.body), legacySubmittedRowBytes + 1 - 70);
      const {state} = JSON.parse(JSON.parse(saved.body).run_state_original);
      assert.equal(JSON.parse(state).result_availability.answer.reason, 'store_query_failed');
    } finally {await rename(hidden, payload);}
    assert.deepEqual(await accepted.result('answer').all(), [{id: 1}, {id: 2}]);
    const before = records(directory);
    assert.equal(before.submissions.length, 2);
    assert.equal(before.runs.length, 2);
    assert.equal(before.committed.length, 2);
    assertRetainedIntentUsage(before);

    const overflow = JSON.stringify(exceedingSavedManifest(input));
    for (const options of [{}, {requestId: 'inline-values-overflow'.padEnd(36, 'x')}]) {
      await assert.rejects(client.startSource(overflow, {format: 'json', ...options}), requireCapacityRefusal);
      assert.deepEqual(records(directory), before);
    }
  });
});

test('Node admits a different waiting intent after a capacity refusal leaves the reference unused', async () => {
  const input = program([{id: 7}, {id: 11}], [], ['id']);
  let expected;
  let acceptedDecisions;
  await withClient(100000, async (client, directory) => {
    const run = await client.start(input);
    assert.equal((await run.wait()).status, 'succeeded');
    expected = await run.result('answer').all();
    acceptedDecisions = records(directory).decisions.length;
  });
  await withClient(100000, async (client, directory) => {
    const submissionRef = client.newSubmission({nonce: 'unused-after-capacity'});
    const before = records(directory);
    const overflow = JSON.stringify(exceedingSavedManifest(input));
    const refusesSameReference = error => {
      requireCapacityRefusal(error);
      assert.deepEqual(error.outcome.submissionRef, submissionRef);
      return true;
    };
    await assert.rejects(client.startSource(overflow, {
      format: 'json', submissionRef, attemptId: 'capacity-isolated',
    }), refusesSameReference);
    assert.deepEqual(records(directory), before);

    // Start both calls in one turn. Receipt kinds witness the Host order:
    // a different intent at an already recorded reference returns a conflict.
    const refused = client.startSource(overflow, {
      format: 'json', submissionRef, attemptId: 'capacity-first',
    });
    const waiting = client.start(input, {submissionRef, attemptId: 'capacity-waiting'});
    const [first, second] = await Promise.allSettled([refused, waiting]);
    assert.equal(first.status, 'rejected');
    refusesSameReference(first.reason);
    const refusedAttempt = getSubmissionAttempt(first.reason);
    assert.equal(refusedAttempt?.kind, 'refused');
    assert.deepEqual(refusedAttempt.attemptRef, {operation: 'submit', attemptId: 'capacity-first'});
    const refusedInput = getSubmissionInput(first.reason);
    assert.equal(refusedInput?.kind, 'aql');
    assert.equal(refusedInput.input.text, overflow);

    assert.equal(second.status, 'fulfilled');
    const run = second.value;
    const acceptedAttempt = getSubmissionAttempt(run);
    assert.equal(acceptedAttempt?.kind, 'recorded');
    assert.deepEqual(acceptedAttempt.attemptRef, {operation: 'submit', attemptId: 'capacity-waiting'});
    const acceptedInput = getSubmissionInput(run);
    assert.equal(acceptedInput?.kind, 'program');
    assert.deepEqual(acceptedInput.submissionRef, submissionRef);
    assert.deepEqual(acceptedInput.input, input);
    assert.equal((await run.wait()).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), expected);
    const after = records(directory);
    assert.equal(after.submissions.length - before.submissions.length, 1);
    assert.equal(after.runs.length - before.runs.length, 1);
    assert.equal(after.decisions.length - before.decisions.length, acceptedDecisions);
    assert.equal(after.committed.length - before.committed.length, 1);
    assertRetainedIntentUsage(after);
    const intent = JSON.parse(JSON.parse(after.submissions[0].body).intent);
    assert.equal(intent.kind, 'program');
    assert.deepEqual(intent.input, input);
    const saved = await client.lookupSubmission(submissionRef);
    assert.equal(saved.kind, 'ready');
    assert.deepEqual(saved.submissionRef, submissionRef);
    assert.deepEqual(saved.admission.ref, run.ref);
    assert.equal(saved.intentCid, acceptedAttempt.outcome.intentCid);
    assert.notEqual(saved.intentCid, refusedAttempt.intentCid);

    // Verify the other side of the same admission fence with the same input.
    // The retained Program now owns the reference, so the oversized intent
    // conflicts before reaching the capacity check.
    const beforeReplay = records(directory);
    await assert.rejects(client.startSource(overflow, {
      format: 'json', submissionRef, attemptId: 'capacity-after-admission',
    }), error => {
      assert.equal(error.code, 'SubmissionConflict');
      const conflict = getSubmissionAttempt(error);
      assert.equal(conflict?.kind, 'conflict');
      assert.equal(conflict.reason, 'intent');
      assert.equal(conflict.intentCid, refusedAttempt.intentCid);
      assert.deepEqual(conflict.attemptRef, {operation: 'submit', attemptId: 'capacity-after-admission'});
      assert.deepEqual(conflict.submissionRef, submissionRef);
      return true;
    });
    assert.deepEqual(records(directory), beforeReplay);
  });
});

test('Node funds the largest terminal Journal row for many Results', async () => {
  const names = Array.from({length: 16}, (_, index) => `result${index}`);
  await withClient(100000, async (client, directory) => {
    const input = program([{id: 1}, {id: 2}], [], ['id']);
    input.results = Object.fromEntries(names.map(name => [name, input.results.answer]));
    const source = JSON.stringify(input);
    const submit = padding => client.startSource(' '.repeat(padding) + source, {format: 'json'});
    const verifyAvailable = async run => {
      const state = await run.wait();
      assert.equal(state.status, 'succeeded');
      assert.equal(state.result_available, true);
      assert.deepEqual(Object.keys(state.result_availability).sort(), names.toSorted());
    };

    await verifyAvailable(await submit(0));
    const [original] = records(directory).submissions;
    const available = atMaximumWidths(original.body);
    assert.ok(available > atMaximumWidths(original.body,
      {allUnknown: true, unknownReason: 'store_query_failed'}));
    const verificationPending = atMaximumWidths(original.body, {allUnknown: true});
    const originalMaximum = Math.max(available, verificationPending);
    const run = await submit(legacySubmittedRowBytes);
    await verifyAvailable(run);
    assert.deepEqual(await run.result(names.at(-1)).all(), [{id: 1}, {id: 2}]);

    const before = records(directory);
    const saved = before.submissions.find(row => row.record_key !== original.record_key);
    const state = JSON.parse(JSON.parse(JSON.parse(saved.body).run_state_original).state);
    assert.ok(Object.values(state.result_availability).every(result => result.reason === 'confirmed_present'));
    assert.equal(Math.max(atMaximumWidths(saved.body), atMaximumWidths(saved.body, {allUnknown: true})),
      originalMaximum + legacySubmittedRowBytes);
    assert.ok(Buffer.byteLength(saved.body) > legacySubmittedRowBytes);
    assertRetainedIntentUsage(before);
    await assert.rejects(client.startSource(JSON.stringify(exceedingSavedManifest(input)), {format: 'json'}),
      requireCapacityRefusal);
    assert.deepEqual(records(directory), before);
  }, {resultNames: names.toSorted(), storeObjects: 32});
});

test('Node refuses a second submission for a named Result at the adopted one-record Journal limit before Preparing', async () => {
  await withClient(undefined, async (client, directory) => {
    const chained = program([{id: 1}, {id: 2}], [], ['id']);
    chained.stages.push({id: 'consumer', inputs: {original: {result: {stage: 'main', result: 'rows'}}},
      steps: [], results: {rows: {from: 'original', fields: ['id']}}});
    chained.results.answer.from.stage = 'consumer';
    const admitted = await client.start(chained, {requestId: 'chained-within-capacity'});
    assert.equal((await admitted.wait()).status, 'succeeded');
    assert.deepEqual(await admitted.result('answer').all(), [{id: 1}, {id: 2}]);
    const before = records(directory);
    assert.equal(before.submissions.length, 1);
    assertRetainedIntentUsage(before);
    await assert.rejects(client.startSource(JSON.stringify(chained), {format: 'json', requestId: 'chained-overflow'}),
      requireCapacityRefusal);
    assert.deepEqual(records(directory), before);
  }, {journalRecordLimit: 1});
});

for (const count of [100, 500, 1000]) {
  test(`admitted ${count}-row direct Values remains unchanged`, async () => {
    const rows = Array.from({length: count}, (_, id) => ({id}));
    await withClient(2000, async client => {
      const run = await client.start(program(rows, [], ['id']));
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), rows);
    });
  });

  test(`admitted ${count}-row Values filter retains the configured fragment row ceiling`, async () => {
    const rows = Array.from({length: count}, (_, id) => ({id}));
    await withClient(2000, async client => {
      const input = program(rows, [{from: 'input', filter: 'id >= 50', as: 'filtered'}], ['id']);
      const run = await client.start(input);
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), rows.filter(row => row.id >= 50));
    });
  });
}

for (const count of [500, 1000]) {
  test(`${count}-row multi-column filter/derive/group/sort matches independent totals`, async () => {
    const regions = ['central', 'east', 'north', 'south', 'west'];
    const rows = Array.from({length: count}, (_, index) => ({
      customer_id: index % 100, amount: (index * 17) % 100 + 1,
      quantity: index % 5 + 1, region: regions[index % 5],
    }));
    const input = program(rows, [
      {from: 'input', filter: 'amount >= 50', as: 'filtered'},
      {from: 'filtered', derive: {net: 'amount * quantity'}, as: 'derived'},
      {from: 'derived', group: {by: ['region'], aggregates: {
        order_count: {fn: 'count'}, revenue: {fn: 'sum', field: 'net'},
      }}, as: 'aggregated'},
      {from: 'aggregated', sort: [{field: 'region', dir: 'asc', nulls: 'last'}], as: 'sorted'},
    ], ['region', 'order_count', 'revenue']);
    input.stages[0].steps[0].values.schema = {
      customer_id: {type: 'number', nullable: false},
      amount: {type: 'number', nullable: false},
      quantity: {type: 'number', nullable: false},
      region: {type: 'string', nullable: false},
    };
    // Independent fixed totals for each repeating 100-row input cycle.
    // These are not regenerated from ActQL output or a second query engine.
    const expected = [[10, 735], [10, 1510], [11, 2475], [10, 2980], [10, 3825]]
      .map(([order_count, revenue], index) => ({region: regions[index],
        order_count: order_count * count / 100, revenue: revenue * count / 100}));
    await withClient(2000, async client => {
      const run = await client.start(input);
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), expected);
    });
  });
}

test('ordered derive uses the same admitted row ceiling and independent values', async () => {
  const rows = Array.from({length: 500}, (_, id) => ({id}));
  await withClient(500, async client => {
    const input = program(rows, [{from: 'input', derive: [{twice: 'id * 2'}], as: 'derived'}], ['id', 'twice']);
    const run = await client.start(input);
    assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), rows.map(({id}) => ({id, twice: id * 2})));
  });
});

test('a configured row ceiling still prevents admission of an over-limit Values input', async () => {
  await withClient(100, async client => {
    const input = program(Array.from({length: 101}, (_, id) => ({id})),
      [{from: 'input', filter: 'id >= 50', as: 'filtered'}], ['id']);
    // This capacity regression does not establish the separate submission
    // outcome classification; it must never obtain an accepted Run.
    await assert.rejects(client.start(input));
  });
});

test('a demanded expression failure leaves its Named Result unavailable', async () => {
  await withClient(100, async client => {
    const input = program([{id: 0}], [
      {from: 'input', derive: {quotient: '1 / id'}, as: 'derived'},
    ], ['quotient']);
    const run = await client.start(input);
    const state = await run.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(state.status, 'failed');
    assert.equal(state.result_available, false);
  });
});
