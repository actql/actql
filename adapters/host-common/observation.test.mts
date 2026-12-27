import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostObservationConnection, installHostObservation, observationLimits,
  observationTraceParent, snapshotObservationContext} from './observation.mjs';
import type {ObservationStorage, SelectedRunRowsPort} from './observation.mjs';
import {ledgerResourceObservationAttributes} from './ledger-contract.generated.mjs';
import type {ObservationRecord} from '../../packages/local-node/observation.js';

type Projection = NonNullable<ReturnType<typeof installHostObservation>>;
type CaptureRecord = (record: ObservationRecord) => void;
type ObservationCharge = Parameters<ObservationStorage['consume']>[0];
// These read-only cases intentionally expose just the storage operation exercised by the fixture.
type ConsumeOnlyStorage = Pick<ObservationStorage, 'consume'>;
type DiagnosticFacts = NonNullable<Parameters<Projection['diagnostic']>[1]>;
const trace = {traceId: '1'.repeat(32), spanId: '2'.repeat(16), traceFlags: 1};
const ref = {namespaceId: 'local', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
const turn = () => new Promise<void>(resolve => setImmediate(resolve));

function installSelectedRowObserver(connection: Parameters<typeof installHostObservation>[0],
  options: Parameters<typeof installHostObservation>[1] = {}) {
  return installHostObservation(connection, {...options, openSelectedRows() {
    let ref: ReturnType<SelectedRunRowsPort['reference']>;
    let returned = 0;
    return {
      record(namespaceId, authorityScopeCid, runDefinitionCid, rows) {
        ref ??= {namespaceId, authorityScopeCid, runDefinitionCid};
        returned += rows;
        return true;
      },
      reference: () => ref,
      snapshot: () => ({ref, attributes: {
        'actql.rows.selection': 'run-definition', 'actql.rows.kind': 'run',
        'actql.rows.returned': returned, 'actql.rows.coverage': 'selected-returned',
      }}),
    };
  }});
}

const originalLogicalKey = '{"version":"actql-logical-step-key/0.1","compiled_plan_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","stage_ordinal":2,"occurrence":{"kind":"operation","operation_ordinal":3},"self_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}';

test('observation admission preserves the public defaults and ordered revision', () => {
  const connection = createHostObservationConnection({deliver() { assert.fail('Unexpected delivery'); }});
  const settings = connection.configuration();
  assert.equal(connection.status(), undefined);
  assert.deepEqual(settings, {
    scope: 'local', revision: '85f7a4140410a72ac72118fc100144998826df3ac054a3700906512170e6157b',
    limits: {recordBytes: 4096, queueRecords: 256, queueBytes: 1048576, requestRecords: 128,
      runRecords: 2048, runBytes: 1048576, segmentRecords: 512, activeSegments: 64, shutdownMs: 1000,
      journalRuns: 1024},
    operations: ['run', 'check', 'planning', 'source', 'compute', 'infer', 'effect', 'approval',
      'checkpoint', 'recovery', 'publication', 'cleanup'],
    correlation: true, correlations: ['run', 'task', 'attempt', 'external_trace'],
    measurements: {selected: ['duration', 'rows', 'bytes', 'requests', 'tokens', 'resources'],
      available: ['duration', 'resources', 'rows']},
    attributes: {exclude: []}, events: {level: 'lifecycle'},
  });
  assert.deepEqual(settings.limits, observationLimits);
  for (const value of [settings, observationLimits, settings.limits, settings.operations, settings.correlations,
    settings.measurements.selected, settings.measurements.available, settings.attributes.exclude, settings.events]) {
    assert(Object.isFrozen(value));
  }
});

test('an admitted configuration keeps its own data and public revision without invoking callbacks', () => {
  let calls = 0;
  const excluded = ['actql.rows.returned', 'actql.resource.scope', 'actql.event'];
  const limits = {recordBytes: 1024, queueRecords: 2};
  const options = {
    deliver() { calls++; },
    currentContext() { calls++; return undefined; },
    scope: 'branch.A', revision: 'config/v1', limits,
    include: ['source', 'run', 'effect'], exclude: ['effect'],
    correlation: {include: ['attempt', 'external_trace', 'task'], exclude: ['task']},
    measurements: {include: ['tokens', 'cost', 'requests'], exclude: ['cost']},
    attributes: {exclude: excluded}, events: {level: 'diagnostic'},
  } as const;
  const connection = createHostObservationConnection(options);
  const selected = connection.configuration();
  assert.equal(selected.revision, '2bf4c1ef00d7ec37713f66ef0f761a18bcb10dc253b5863ead59f03779c3882f');
  assert.deepEqual(selected.operations, ['source', 'run']);
  assert.deepEqual(selected.correlations, ['attempt', 'external_trace']);
  assert.deepEqual(selected.measurements.selected, ['tokens', 'requests']);
  assert.deepEqual(selected.attributes.exclude, excluded);
  assert.equal(selected.events.level, 'diagnostic');
  const reordered = createHostObservationConnection({...options, include: ['run', 'source']}).configuration();
  assert.equal(reordered.revision, selected.revision);
  assert.deepEqual(reordered.operations, ['run', 'source']);
  excluded.length = 0;
  limits.recordBytes = 1;
  assert.deepEqual(connection.configuration(), selected);
  assert.equal(calls, 0);
});

test('observation admission preserves configuration, selection, cost and limit refusals', () => {
  let calls = 0;
  const callbacks = {deliver() { calls++; }, currentContext() { calls++; return undefined; }};
  const refuse = (value: object, message: string) => {
    assert.throws(() => createHostObservationConnection(value), {name: 'TypeError', message});
  };
  const invalid = 'InvalidHostObservationConfiguration';
  refuse({}, invalid);
  for (const option of [{unknown: true}, {currentContext: 0}, {scope: 'project/a'}, {scope: 5},
    {revision: 'a'.repeat(65)}, {revision: null}, {exclude: ['run', 'run']}, {include: 'run'},
    {include: [1]}, {include: ['dispatch']}, {limits: {maxBytes: 1}}, {limits: []}]) {
    refuse({...callbacks, ...option}, invalid);
  }
  for (const option of [{correlation: {exclude: ['foreign']}}, {correlation: 'run'},
    {measurements: {include: ['cost', 'cost']}}, {measurements: {exclude: [2]}},
    {attributes: {exclude: ['actql.private']}}, {attributes: {include: []}},
    {events: {level: 'trace'}}, {events: {level: 1}}, {events: {foreign: true}}]) {
    refuse({...callbacks, ...option}, 'InvalidHostObservationSelection');
  }
  refuse({...callbacks, measurements: {include: ['cost']}}, 'UnsupportedObservationCostSource');
  for (const [key, max] of Object.entries(observationLimits)) {
    for (const value of [0, 1.5, max + 1, NaN, Infinity, '1']) {
      refuse({...callbacks, limits: {[key]: value}}, 'InvalidHostObservationLimit');
    }
  }
  assert.equal(calls, 0);
});

test('logical boundary metadata preserves the original key separately from physical task ordinal', async () => {
  const records: ObservationRecord[] = [], observer = installHostObservation(createHostObservationConnection({
    include: ['compute'], correlation: {include: ['task']}, deliver: (record => records.push(record)) as CaptureRecord,
  }))!;
  observer.logicalBoundary({task: 19}, {state: 'projected', keyWire: originalLogicalKey, phase: 'settled'});
  await observer.close();
  assert.equal(records.length, 1);
  assert.equal(records[0].event, 'logical_boundary_observed');
  assert.equal(records[0].attributes['actql.logical_step.key'], originalLogicalKey);
  assert.equal(records[0].attributes['actql.logical_boundary.phase'], 'settled');
  assert.equal(records[0].attributes['actql.task.ordinal'], 19);
  assert.equal(records[0].attributes['actql.step.ordinal'], undefined);
  assert.equal(records[0].attributes['actql.unit.ordinal'], undefined);
});

for (const allowed of [true, false]) {
  test(`logical boundary return retry adds no delivery after ${allowed ? 'dispatch' : 'current access loss'}`, async () => {
    const records: ObservationRecord[] = [];
    const observer = installHostObservation(createHostObservationConnection({
      include: ['compute'],
      correlation: {include: ['task']},
      deliver: record => {records.push(record);},
    }))!;
    const firstReturn = Promise.withResolvers<void>();
    let current = true;
    let currentChecks = 0;
    let returnAttempts = 0;
    const originalLoan = {
      current() {currentChecks++; return current;},
      release() {
        returnAttempts++;
        if (returnAttempts === 1) {
          firstReturn.resolve();
          throw new Error('Original observation return is pending');
        }
      },
    };
    assert.equal(observer.logicalBoundary({task: 19},
      {state: 'projected', keyWire: originalLogicalKey, phase: 'settled'}, originalLoan), true);
    current = allowed;
    await firstReturn.promise;
    assert.equal(observer.status().active, 1);
    assert.equal(observer.status().loss.logicalBoundaryReturnPending, 1);
    assert.equal(observer.status().loss.logicalBoundaryUnavailable, allowed ? undefined : 1);
    const deliveredKeys = () => records.map(record => record.attributes['actql.logical_step.key']);
    const originalDelivery = allowed ? [originalLogicalKey] : [];
    assert.deepEqual(deliveredKeys(), originalDelivery);

    current = true;
    await observer.close();
    await observer.close();
    assert.equal(returnAttempts, 2);
    assert.equal(currentChecks, 1);
    assert.equal(observer.status().cleanupPending, false);
    assert.deepEqual(deliveredKeys(), originalDelivery);
  });
}

test('logical boundary metadata reports explicit unavailable and rejects fabricated completion or reserved-event bypass', async () => {
  const records: ObservationRecord[] = [], observer = installHostObservation(createHostObservationConnection({
    include: ['compute'], correlation: {include: ['task']}, deliver: (record => records.push(record)) as CaptureRecord,
  }))!;
  observer.logicalBoundary({task: 0}, {state: 'not_projected', reason: 'not_projected'});
  for (const boundary of [
    {state: 'not_projected', reason: 'not_projected', keyWire: originalLogicalKey},
    {state: 'not_projected', reason: 'done'},
    {state: 'projected', phase: 'settled'},
    {state: 'projected', keyWire: originalLogicalKey, phase: 'stopped'},
    {state: 'projected', keyWire: originalLogicalKey, phase: 'settled', done: true},
    {state: 'projected', get keyWire() {return assert.fail('Do not invoke a metadata accessor');}, phase: 'settled'},
  ]) observer.logicalBoundary({task: 0}, boundary);
  observer.emit('compute', 'logical_boundary_observed', {task: 0, keyWire: originalLogicalKey} as Parameters<Projection['emit']>[2]);
  await observer.close();
  assert.equal(records.length, 1);
  assert.equal(records[0].event, 'logical_boundary_unavailable');
  assert.equal(records[0].attributes['actql.logical_boundary.reason'], 'not_projected');
  assert.equal(records[0].attributes['actql.logical_step.key'], undefined);
  assert.equal(records[0].attributes['actql.logical_boundary.phase'], undefined);
});

test('logical boundary metadata retains operation correlation attribute and record-size refusals', async () => {
  for (const selected of ['operation', 'correlation', 'key-excluded', 'size']) {
    const records: ObservationRecord[] = [], observer = installHostObservation(createHostObservationConnection({
      include: selected === 'operation' ? ['run'] : ['compute'],
      correlation: selected === 'correlation' ? false : {include: ['task']},
      attributes: {exclude: selected === 'key-excluded' ? ['actql.logical_step.key'] : []},
      deliver: (record => records.push(record)) as CaptureRecord,
    }))!;
    observer.logicalBoundary({task: 0}, {state: 'projected',
      keyWire: selected === 'size' ? 'x'.repeat(4097) : originalLogicalKey, phase: 'before'});
    await observer.close();
    assert.deepEqual(records, []);
  }
});

test('dispatch failure observation forwards typed primary DATA and original occurrence without private bodies', async () => {
  const records: ObservationRecord[] = [], failure = Object.freeze({code: 'MoonBitHostFailure',
    phase: 'original_model_acquired_effect_evidence', kind: 'invocation.foreign_captured_input',
    task: 4, unit: 2, step: 5});
  const observer = installHostObservation(createHostObservationConnection({
    include: ['run'], correlation: {include: ['task']}, events: {level: 'diagnostic'},
    deliver: (record => records.push(record)) as CaptureRecord,
  }))!;
  observer.diagnostic('dispatch_failed', {primaryDiagnostic: failure,
    code: 'private outer message', issueTag: 2, body: 'private body'} as DiagnosticFacts);
  await observer.close();
  assert.equal(records.length, 1);
  assert.equal(records[0].event, 'dispatch_failed');
  assert.deepEqual(records[0].attributes, {
    'actql.operation': 'run', 'actql.event': 'dispatch_failed',
    'actql.observation.version': 'actql-observation/0.1',
    'error.type': failure.code, 'actql.failure.phase': failure.phase,
    'actql.failure.kind': failure.kind, 'actql.task.ordinal': 4,
    'actql.unit.ordinal': 2, 'actql.step.ordinal': 5,
  });
  assert.equal(JSON.stringify(records).includes('private'), false);
  assert.deepEqual(observer.status().loss, {});
});

test('Check, owner and Model diagnostics preserve ordered public attributes and independent ordinals', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    include: ['check', 'run', 'infer'], events: {level: 'diagnostic'},
    deliver: (record => records.push(record)) as CaptureRecord,
  }), {journal: {observationStorage: () => ({
    consume: () => ({accepted: true}),
  } as ConsumeOnlyStorage as ObservationStorage)}, runId: () => 'original-run'})!;
  const attemptCid = 'sha256:' + 'd'.repeat(64);
  observer.checkCompleted('verified', 'succeeded', 4, undefined);
  observer.emit('run', 'owner_observed', {ref, outcome: 'running', physicalStop: 'confirmed',
    cleanupPending: false, revision: Number.MAX_SAFE_INTEGER, task: -1, slot: 1.5, attempt: Number.MAX_SAFE_INTEGER + 1});
  const primaryDiagnostic = {code: 'MoonBitHostFailure', phase: 'original_infer_component', kind: 'unknown', unit: 0};
  observer.diagnostic('dispatch_failed', {ref, primaryDiagnostic, outcome: 'failed', task: 4, slot: 0, attempt: 2,
    attemptCid, body: 'private', revision: 1} as DiagnosticFacts);
  await observer.close();

  const base = (operation: string, event: string) => ({'actql.operation': operation, 'actql.event': event,
    'actql.observation.version': 'actql-observation/0.1'});
  const run = {'actql.run.definition_cid': ref.runDefinitionCid, 'actql.run.id': 'original-run'};
  const diagnostic = {'error.type': primaryDiagnostic.code, 'actql.failure.phase': primaryDiagnostic.phase,
    'actql.failure.kind': primaryDiagnostic.kind, 'actql.unit.ordinal': 0};
  assert.equal(JSON.stringify(records.map(record => record.attributes)), JSON.stringify([
    {...base('check', 'check_completed'), 'actql.outcome': 'succeeded', 'actql.check.verdict': 'verified'},
    {...base('run', 'owner_observed'), 'actql.outcome': 'running', 'actql.owner.revision': Number.MAX_SAFE_INTEGER,
      'actql.cleanup.pending': false, 'actql.physical_stop': 'confirmed', ...run},
    {...base('infer', 'dispatch_failed'), ...diagnostic, ...run},
    {...base('run', 'dispatch_failed'), 'actql.outcome': 'failed', 'actql.task.ordinal': 4, ...diagnostic,
      'actql.attempt.ordinal': 2, 'actql.model.slot.ordinal': 0, ...run, 'actql.model.attempt_cid': attemptCid},
  ]));
});

test('dispatch primary DATA respects lifecycle operation correlation and attribute exclusions', async () => {
  const failure = {code: 'MoonBitHostFailure', phase: 'original_model_acquired_effect_evidence',
    kind: 'invocation.foreign_captured_input', task: 4, unit: 2, step: 5};
  for (const selection of ['lifecycle', 'excluded-operation', 'no-correlation', 'excluded-attributes']) {
    const records: ObservationRecord[] = [], observer = installHostObservation(createHostObservationConnection({
      include: selection === 'excluded-operation' ? ['source'] : ['run'],
      events: {level: selection === 'lifecycle' ? 'lifecycle' : 'diagnostic'},
      correlation: selection === 'no-correlation' ? false : {include: ['task']},
      attributes: {exclude: selection === 'excluded-attributes' ? ['actql.failure.kind', 'actql.step.ordinal'] : []},
      deliver: (record => records.push(record)) as CaptureRecord,
    }))!;
    observer.diagnostic('dispatch_failed', {primaryDiagnostic: failure});
    await observer.close();
    if (selection === 'excluded-operation') {assert.equal(records.length, 0); continue;}
    for (const record of records) {
      const a = record.attributes;
      if (selection === 'lifecycle') assert.equal(a['actql.failure.kind'], undefined);
      if (selection === 'no-correlation') {
        for (const key of ['actql.task.ordinal', 'actql.unit.ordinal', 'actql.step.ordinal']) assert.equal(a[key], undefined);
        assert.equal(a['actql.failure.kind'], failure.kind);
      }
      if (selection === 'excluded-attributes') {
        assert.equal(a['actql.failure.kind'], undefined); assert.equal(a['actql.step.ordinal'], undefined);
        assert.equal(a['actql.failure.phase'], failure.phase);
      }
    }
  }
});

test('physical write diagnostics remain distinct from whole Effect application and Source Model starts', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord, include: ['source', 'infer', 'effect'],
    correlation: false, events: {level: 'diagnostic'},
  }), {runId: () => assert.fail('No identity lookup for uncorrelated counters'),
    journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)}})!;
  observer.diagnostic('acquisition_started', {});
  observer.diagnostic('model_call_entered', {});
  observer.diagnostic('effect_write_observed', {});
  observer.diagnostic('effect_write_observed', {});
  observer.diagnostic('effect_application_observed', {outcome: 'succeeded'});
  await observer.close();
  assert.deepEqual(records.map(value => [value.operation, value.event]), [
    ['source', 'attempt_started'], ['infer', 'attempt_started'],
    ['effect', 'write_observed'], ['effect', 'write_observed'], ['effect', 'application_observed'],
  ]);
  assert.deepEqual(observer.status().loss, {});
  assert.equal(observer.status().dropped, 0);
  assert.equal(observer.status().queued, 0);
});

test('Run identity lookup contributes its actual row before the final selected-row record closes', async () => {
  const records: ObservationRecord[] = []; let lookups = 0, observer!: Projection;
  observer = installSelectedRowObserver(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord, include: ['run'],
    measurements: {include: ['rows']}, events: {level: 'diagnostic'},
  }), {journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
    runId(original) {
      assert.deepEqual(original, ref); lookups++;
      // Explicit original-port fixture: the Host's real resolver performs a
      // selected Journal lookup before deriving this immutable identifier.
      observer.selectedRunRows(ref, 1);
      return 'original-run';
    }})!;
  await observer.run('read', trace, () => observer.selectedRunRows(ref, 1));
  await observer.close();
  const rows = records.filter(record => record.event === 'selected_rows_observed');
  assert.equal(rows.length, 1); assert.equal(rows[0].attributes['actql.rows.returned'], 2);
  assert.equal(rows[0].attributes['actql.run.id'], 'original-run');
  assert.deepEqual(rows[0].parent, trace); assert.equal(lookups, 1);
  assert.deepEqual(observer.status().loss, {});
});

test('positive Run identity is reused only inside the same original operation and exact Run tuple', async () => {
  const records: ObservationRecord[] = [], calls: (typeof ref)[] = [], foreignScope = {...ref, authorityScopeCid: `sha256:${'c'.repeat(64)}`};
  const observer = installHostObservation(createHostObservationConnection({deliver: (record => records.push(record)) as CaptureRecord}), {
    journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
    runId(original) {calls.push({...original}); return original.authorityScopeCid === ref.authorityScopeCid ? 'first-run' : 'other-run';},
  })!;
  await observer.run('submit', trace, () => {
    observer.emit('run', 'dispatch_reserved', {ref});
    observer.emit('run', 'physical_start_reserved', {ref: {...ref}});
    observer.emit('run', 'dispatch_reserved', {ref: foreignScope});
    observer.emit('run', 'owner_observed', {ref});
  });
  assert.deepEqual(calls, [ref, foreignScope]);
  await observer.run('read', trace, () => observer.emit('run', 'owner_observed', {ref}));
  assert.deepEqual(calls, [ref, foreignScope, ref], 'A new operation resolves its own original metadata');
  await observer.close();
  const other = records.find(record => record.attributes['actql.run.definition_cid'] === foreignScope.runDefinitionCid &&
    record.attributes['actql.run.id'] === 'other-run');
  assert(other); assert.equal(observer.status().dropped, 0);
});

test('missing Run identity is not retained as a positive original and disabled correlation performs no lookup', async () => {
  const records: ObservationRecord[] = [], failure = new Error('OriginalRunLookupFailed'); let available = false, calls = 0;
  const observer = installHostObservation(createHostObservationConnection({deliver: (record => records.push(record)) as CaptureRecord}), {
    journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
    runId() {calls++; if (!available) return undefined; return 'now-original';},
  })!;
  await observer.run('submit', trace, () => {
    observer.emit('run', 'dispatch_reserved', {ref}); available = true;
    observer.emit('run', 'physical_start_reserved', {ref});
    observer.emit('run', 'owner_observed', {ref});
  });
  await observer.close(); assert.equal(calls, 2);
  assert.equal(records.find(record => record.event === 'dispatch_reserved')!.attributes['actql.run.id'], undefined);
  assert.equal(records.find(record => record.event === 'physical_start_reserved')!.attributes['actql.run.id'], 'now-original');
  const disabled = installHostObservation(createHostObservationConnection({deliver() {}, correlation: false}), {
    runId() {throw failure;}, journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
  })!;
  assert.equal(await disabled.run('read', trace, () => {disabled.emit('run', 'owner_observed', {ref}); return 7;}), 7);
  await disabled.close(); assert.equal(disabled.status().dropped, 0);
});

test('failed Run identity lookup preserves execution and never becomes a successful retained fact', async () => {
  const records: ObservationRecord[] = [], failure = new Error('OriginalRunLookupFailed'), answer = {};
  let calls = 0, failing = true;
  const observer = installHostObservation(createHostObservationConnection({deliver: (record => records.push(record)) as CaptureRecord}), {
    journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
    runId() {calls++; if (failing) throw failure; return 'original-after-observation';},
  })!;
  assert.strictEqual(await observer.run('read', trace, () => {
    observer.emit('run', 'dispatch_reserved', {ref}); failing = false;
    observer.emit('run', 'physical_start_reserved', {ref});
    observer.emit('run', 'owner_observed', {ref}); return answer;
  }), answer);
  await observer.close();
  assert.equal(calls, 2); assert.equal(observer.status().budgetUnavailable, 1);
  assert.equal(records.some(record => record.event === 'dispatch_reserved'), false);
  assert.equal(records.find(record => record.event === 'physical_start_reserved')!.attributes['actql.run.id'], 'original-after-observation');
});

test('foreign Run identity projections do not borrow the current installation context', async () => {
  const firstRecords: ObservationRecord[] = [], otherRecords: ObservationRecord[] = []; let firstCalls = 0, otherCalls = 0;
  const first = installHostObservation(createHostObservationConnection({deliver: (r => firstRecords.push(r)) as CaptureRecord,
    include: ['run'], measurements: {include: ['rows']}, events: {level: 'diagnostic'}}), {
    runId() {firstCalls++; return 'first-original';},
    journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
  })!;
  const other = installHostObservation(createHostObservationConnection({deliver: (r => otherRecords.push(r)) as CaptureRecord,
    include: ['run'], measurements: {include: ['rows']}, events: {level: 'diagnostic'}}), {
    runId() {otherCalls++; return 'other-original';},
    journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
  })!;
  await first.run('read', trace, () => {
    first.emit('run', 'owner_observed', {ref});
    other.selectedRunRows(ref, 1);
    other.emit('run', 'owner_observed', {ref});
  });
  await first.close(); await other.close();
  assert.equal(firstCalls, 1); assert.equal(otherCalls, 1);
  assert.equal(firstRecords.some(record => record.event === 'selected_rows_observed'), false);
  assert.equal(otherRecords[0].parent, undefined);
  assert.equal(otherRecords[0].attributes['actql.run.id'], 'other-original');
  assert.equal(other.status().loss.rowsUnavailable, 1);
});

test('Run identity lookup is unnecessary for excluded or already limited observation records', async () => {
  for (const options of [{attributes: {exclude: ['actql.event']}}, {limits: {requestRecords: 1}}]) {
    let calls = 0;
    const observer = installHostObservation(createHostObservationConnection({deliver() {}, ...options}), {
      runId() {calls++; return 'must-not-be-needed';},
      journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)},
    })!;
    assert.equal(await observer.run('read', trace, () => {observer.emit('run', 'owner_observed', {ref}); return 7;}), 7);
    await observer.close(); assert.equal(calls, 0);
  }
});

test('selected-row Run identity snapshots cannot be transferred to another installation projection', async () => {
  const firstRecords: ObservationRecord[] = [], otherRecords: ObservationRecord[] = [];
  const options = (deliver: CaptureRecord) => ({deliver, include: ['run'], measurements: {include: ['rows']}, events: {level: 'diagnostic'}} as const);
  const journal = {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)};
  const first = installSelectedRowObserver(createHostObservationConnection(options(r => firstRecords.push(r))), {
    journal, runId: () => 'first-original',
  })!;
  await first.run('read', trace, () => first.selectedRunRows(ref, 1));
  await first.close();
  const snapshot = firstRecords.find(record => record.event === 'selected_rows_observed')!.attributes;
  const other = installSelectedRowObserver(createHostObservationConnection(options(r => otherRecords.push(r))), {
    journal, runId: () => 'other-original',
  })!;
  other.emit('run', 'selected_rows_observed', {ref}, {selectedRows: snapshot});
  await other.close();
  assert.equal(otherRecords.length, 0); assert.equal(other.status().loss.rowsUnavailable, 1);
});

test('retained original work settles without delaying ingress or creating a second observation context', async () => {
  const records: ObservationRecord[] = [], observer = installSelectedRowObserver(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord, include: ['run'], measurements: {include: ['rows']}, events: {level: 'diagnostic'},
  }), {journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)}})!;
  let release!: () => void, child!: Promise<void>;
  const gate = new Promise<void>(resolve => {release = resolve;}), result = {};
  assert.strictEqual(await observer.run('submit', trace, () => {
    observer.selectedRunRows(ref, 1);
    child = gate.then(async () => {await turn(); observer.selectedRunRows(ref, 1);});
    assert.equal(observer.retainOperation(child), undefined);
    observer.retainOperation(child);
    return result;
  }), result);
  assert.equal(observer.status().activeSegments, 1);
  assert.equal(records.filter(r => r.event === 'selected_rows_observed').length, 0);
  release(); await child; await turn();
  assert.equal(observer.status().activeSegments, 0);
  await observer.close();
  const selected = records.filter(r => r.event === 'selected_rows_observed');
  assert.equal(selected.length, 1); assert.equal(selected[0].attributes['actql.rows.returned'], 2);
  assert.deepEqual(selected[0].parent, trace); assert.deepEqual(observer.status().loss, {});
  assert.equal(records.filter(r => r.event === 'segment_started').length, 1);
});

test('retained rejection preserves the original failure and thenables cannot become operation originals', async () => {
  const observer = installHostObservation(createHostObservationConnection({deliver() {}, events: {level: 'diagnostic'}}))!;
  const marker = new Error('OriginalWork'); let reject!: (cause: unknown) => void, child!: Promise<void>, thenReads = 0;
  await observer.run('submit', trace, () => {
    child = new Promise<void>((_, fail) => {reject = fail;}); observer.retainOperation(child);
    observer.retainOperation({get then() {thenReads++; throw new Error('UnownedThen');}});
  });
  assert.equal(thenReads, 0); assert.equal(observer.status().activeSegments, 1);
  reject(marker); await assert.rejects(child, error => error === marker); await turn();
  assert.equal(observer.status().activeSegments, 0); assert.equal(observer.status().loss.rowsUnavailable, 1);
  await observer.close();
});

test('a captured continuation uses the original context once and respects existing lifetime bounds', async () => {
  const records: ObservationRecord[] = [], observer = installSelectedRowObserver(createHostObservationConnection({
    deliver: (value => records.push(value)) as CaptureRecord, include: ['run'], measurements: {include: ['rows']},
    events: {level: 'diagnostic'}, limits: {activeSegments: 1},
  }), {journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)}})!;
  let capture!: NonNullable<ReturnType<Projection['captureCurrentOperation']>>;
  await observer.run('read', trace, () => {capture = observer.captureCurrentOperation()!;});
  let unobservedWork = 0;
  await observer.run('read', trace, () => {unobservedWork++;});
  assert.equal(unobservedWork, 1); assert.equal(observer.status().limited, 1);
  await capture.run(async () => {await turn(); observer.selectedRunRows(ref, 1);});
  capture.release(); capture.release();
  assert.equal(observer.status().activeSegments, 0);
  await observer.close();
  assert.equal(records.filter(r => r.event === 'selected_rows_observed').length, 1);
  assert.equal(observer.captureCurrentOperation(), undefined);
});

test('observation close detaches its bounded metadata without settling original unfinished work', async () => {
  const observer = installHostObservation(createHostObservationConnection({deliver() {}, events: {level: 'diagnostic'}}))!;
  const other = installHostObservation(createHostObservationConnection({deliver() {}, events: {level: 'diagnostic'}}))!;
  let finish!: () => void, settled = false, child!: Promise<void>;
  await observer.run('submit', trace, () => {
    child = new Promise<void>(resolve => {finish = resolve;});
    assert.equal(other.captureCurrentOperation(), undefined);
    other.retainOperation(child); observer.retainOperation(child);
    child.then(() => {settled = true;});
  });
  await observer.close(); assert.equal(settled, false);
  assert.equal(observer.status().activeSegments, 0); assert.equal(observer.status().loss.rowsUnavailable, 1);
  assert.equal(other.status().activeSegments, 0);
  finish(); await child; await turn(); assert.equal(settled, true); assert.equal(observer.status().activeSegments, 0);
  await other.close();
});

test('no-row observation close preserves the pending ingress count until its original settlement', async () => {
  const connection = createHostObservationConnection({deliver() {}, include: ['run'], measurements: {include: ['duration']}});
  const observer = installHostObservation(connection)!, answer = {};
  let release!: () => void;
  const gate = new Promise<void>(resolve => {release = resolve;});
  const original = observer.run('read', trace, () => gate.then(() => answer));
  try {
    assert.equal(observer.status().activeSegments, 1);
    await observer.close();
    release(); assert.strictEqual(await original, answer);
    assert.equal(observer.status().activeSegments, 0);
    const reopened = installHostObservation(connection)!;
    await reopened.close(); assert.equal(reopened.status().activeSegments, 0);
  } finally {release(); await original;}
});

test('selected row diagnostics copy only actual reader scalars and the original operation context', async () => {
  const records: ObservationRecord[] = [], charges: ObservationCharge[] = [];
  const connection = createHostObservationConnection({deliver: (value => records.push(value)) as CaptureRecord,
    events: {level: 'diagnostic'}, measurements: {include: ['rows']}, include: ['run']});
  const observer = installSelectedRowObserver(connection, {journal: {observationStorage: () => ({
    consume(value) {charges.push(value); return {accepted: true};},
  } as ConsumeOnlyStorage as ObservationStorage)}})!;
  const original = {...ref, payload: 'SECRET_ROW', statement: 'SECRET_QUERY'};
  await observer.run('read', trace, () => {
    observer.selectedRunRows(original, 1);
    observer.selectedRunRows(ref, 1);
    assert.equal(charges.length, 0, 'Reader hooks do not consume a durable observation budget per native get');
    original.runDefinitionCid = `sha256:${'f'.repeat(64)}`;
  });
  await observer.close();
  const selected = records.filter(record => record.event === 'selected_rows_observed');
  assert.equal(selected.length, 1); assert.deepEqual(selected[0].parent, trace);
  assert.equal(selected[0].attributes['actql.run.definition_cid'], ref.runDefinitionCid);
  assert.equal(selected[0].attributes['actql.rows.returned'], 2);
  assert.equal(Object.hasOwn(selected[0].attributes, 'actql.rows.unrelated'), false);
  assert.equal(selected[0].attributes['actql.rows.coverage'], 'selected-returned');
  assert.equal(JSON.stringify(records).includes('SECRET_'), false);
  assert(Object.isFrozen(selected[0].attributes));
  assert.equal(charges.filter(charge => charge.ref.runDefinitionCid === ref.runDefinitionCid).length, 2,
    'One aggregate record and the ending segment use the existing Run budget, not each native get');
  assert(connection.configuration().measurements.available.includes('rows'));
});

test('selected row diagnostics stay disabled before reading facts unless explicitly selected', async () => {
  for (const options of [{}, {events: {level: 'diagnostic'}, include: ['compute']},
    {events: {level: 'diagnostic'}, measurements: {exclude: ['rows']}}] as const) {
    let reads = 0;
    const observer = installHostObservation(createHostObservationConnection({deliver() {}, ...options}))!;
    observer.selectedRunRows({...ref, get namespaceId(): never {reads++; throw new Error('MustNotRead');}}, 1);
    await observer.close();
    assert.equal(reads, 0); assert.deepEqual(observer.status().loss, {});
  }
});

test('selected row diagnostics refuse contextless or late facts instead of creating another operation frame', async () => {
  const records: ObservationRecord[] = [];
  const observer = installSelectedRowObserver(createHostObservationConnection({deliver: (value => records.push(value)) as CaptureRecord,
    events: {level: 'diagnostic'}, measurements: {include: ['rows']}}))!;
  observer.selectedRunRows(ref, 1);
  let release!: () => void, late!: Promise<void>;
  const pending = new Promise<void>(resolve => {release = resolve;});
  await observer.run('read', trace, () => {
    late = pending.then(() => observer.selectedRunRows(ref, 1));
  });
  release(); await late; await observer.close();
  assert.equal(observer.status().loss.rowsUnavailable, 2);
  assert.equal(records.filter(record => record.event === 'selected_rows_observed').length, 0);
});

test('selected row diagnostics cannot be forged through generic event attributes', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({deliver: (value => records.push(value)) as CaptureRecord,
    events: {level: 'diagnostic'}}))!;
  observer.emit('run', 'selected_rows_observed', {ref}, {selectedRows: {'actql.rows.returned': 0}});
  assert.equal(observer.status().loss.rowsUnavailable, 1);
  await observer.close(); assert.equal(records.length, 0);
});

test('selected row diagnostics cannot replace the original result when optional custody refuses', async () => {
  const records: ObservationRecord[] = [], result = {};
  const observer = installSelectedRowObserver(createHostObservationConnection({deliver: (value => records.push(value)) as CaptureRecord,
    events: {level: 'diagnostic'}}), {journal: {observationStorage: () => ({consume() {throw new Error('Unavailable');}} as ConsumeOnlyStorage as ObservationStorage)}})!;
  const actual = await observer.run('read', trace, () => {
    observer.selectedRunRows(ref, 1); return result;
  });
  assert.strictEqual(actual, result); assert(observer.status().budgetUnavailable > 0);
  await observer.close();
  assert.equal(records.filter(record => record.event === 'selected_rows_observed').length, 0);
});

test('managed usage retains one original reader and operation correlation across row consumption', async () => {
  const records: ObservationRecord[] = [], charges: ObservationCharge[] = [];
  const connection = createHostObservationConnection({deliver: (value => records.push(value)) as CaptureRecord});
  const observer = installHostObservation(connection, {journal: {observationStorage: () => ({
    consume(value) {charges.push(value); return {accepted: true};},
  } as ConsumeOnlyStorage as ObservationStorage)}})!;
  let wire = JSON.stringify({
    ...managedResourceAttributes(),
    'actql.resource.limit.retained_bytes': '128',
    'actql.resource.usage.held_bytes': '8',
    'actql.resource.usage.peak_retention': '16',
    'actql.resource.usage.live_reservations': '2',
    'actql.resource.usage.live_delegations': '1',
  });
  let reads = 0, complete!: NonNullable<ReturnType<Projection['captureManagedRun']>>;
  await observer.run('read', trace, () => {
    complete = observer.captureManagedRun(ref, () => {reads++; return wire;})!;
    assert.equal(reads, 0, 'No speculative sample before the actual row response finishes');
  });
  complete(); complete(); wire = '';
  await observer.close();
  const usage = records.filter(record => record.event === 'resources_observed');
  assert.equal(reads, 1); assert.equal(usage.length, 1);
  assert.deepEqual(usage[0].parent, trace);
  assert.equal(usage[0].attributes['actql.run.definition_cid'], ref.runDefinitionCid);
  assert.equal(usage[0].attributes['actql.resource.scope'], 'managed-run-ledger');
  assert.equal(usage[0].attributes['actql.resource.limit.retained_bytes'], '128');
  assert.equal(usage[0].attributes['actql.resource.usage.held_bytes'], '8');
  assert.equal(usage[0].attributes['actql.resource.usage.peak_retention'], '16');
  assert.equal(usage[0].attributes['actql.resource.usage.reserved_attempts'], '0');
  assert.equal(usage[0].attributes['actql.resource.usage.live_reservations'], '2');
  assert.equal(usage[0].attributes['actql.resource.usage.live_delegations'], '1');
  assert(Object.isFrozen(usage[0].attributes));
  assert.equal(charges.length, 1, 'The resource record spends the real existing observation allowance');
  assert(connection.configuration().measurements.available.includes('resources'));
});

function managedResourceAttributes() {
  return {...Object.fromEntries(ledgerResourceObservationAttributes.map(name => [name, '0'])),
    'actql.resource.scope': 'managed-run-ledger'};
}

test('managed usage refuses missing or retired observations without zero fill', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({deliver: (value => records.push(value)) as CaptureRecord}))!;
  assert.equal(observer.captureManagedRun(ref, undefined), undefined);
  const attrs = managedResourceAttributes();
  const missing: Record<string, string> = {...attrs};
  delete missing['actql.resource.usage.held_bytes'];
  let reads = 0;
  const retired = Object.defineProperty(Array(19).fill(0n), '8', {get() {reads++; return 0n;}});
  for (const value of [undefined, retired, '{', JSON.stringify(missing),
    JSON.stringify({...attrs, unknown: '0'}),
    JSON.stringify({...attrs, 'actql.resource.usage.held_bytes': 0}),
    JSON.stringify({...attrs, 'actql.resource.usage.held_bytes': 'private data'})]) {
    observer.captureManagedRun(ref, () => value)!();
  }
  observer.captureManagedRun(ref, () => {throw new Error('Retired');})!();
  assert.equal(reads, 0);
  assert.equal(observer.status().loss.resourceUnavailable, 9);
  assert.equal(records.length, 0);
  const excluded = installHostObservation(createHostObservationConnection({deliver() {},
    measurements: {exclude: ['resources']}}))!;
  assert.equal(excluded.captureManagedRun(ref, () => {throw new Error('MustNotRead');}), undefined);
  await excluded.close();
  const afterClose = observer.captureManagedRun(ref, () => {throw new Error('MustNotReadAfterClose');});
  await observer.close(); afterClose!();
  assert.equal(records.length, 0);
});

test('internal Effect projection uses the active scope and defers delivery', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord}))!;
  await observer.run('submit', trace, () => {
    observer.diagnostic('effect_application_observed',
      {outcome: 'needs_reconciliation', receipt: 'SECRET_SENTINEL'} as DiagnosticFacts);
    assert.equal(records.length, 0, 'no processor runs inside completion');
  });
  await observer.close();
  const effects = records.filter(record => record.operation === 'effect');
  assert.equal(effects.length, 1);
  assert.equal(effects[0].attributes['actql.outcome'], 'needs_reconciliation');
  assert.equal(effects[0].durationMs, undefined);
  assert.deepEqual(effects[0].parent, trace);
  assert.equal(JSON.stringify(records).includes('SECRET_SENTINEL'), false);
});

test('metadata projection discards every unapproved value and baggage', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord}))!;
  const sentinel = 'SECRET_SENTINEL';
  await observer.run('check', {...trace, baggage: {password: sentinel}}, async () => {
    observer.emit('check', 'check_completed', {outcome: 'failed',
      query: sentinel, error: sentinel, name: sentinel, resource: sentinel} as Parameters<Projection['emit']>[2],
    {resources: {arbitrary: sentinel}});
  });
  await observer.close();
  assert.equal(records.length, 3);
  assert.equal(JSON.stringify(records).includes(sentinel), false);
  assert.deepEqual(records[0].parent, trace);
  assert.equal(records[1].attributes['actql.outcome'], 'failed');
  assert.equal(records.some(x => x.attributes['actql.run.id'] !== undefined), false);
});

test('strict context parsing is correlation only and retains no baggage', () => {
  assert.deepEqual(observationTraceParent({traceparent:
    `00-${trace.traceId}-${trace.spanId}-01`, baggage: 'secret'} as Parameters<typeof observationTraceParent>[0]), trace);
  for (const value of [undefined, 'invalid', `00-${'0'.repeat(32)}-${trace.spanId}-01`,
    `ff-${trace.traceId}-${trace.spanId}-01`]) {
    assert.equal(observationTraceParent({traceparent: value}), undefined);
  }
  assert.deepEqual(snapshotObservationContext({...trace, traceFlags: 255,
    tracestate: 'secret'}), trace);
});

test('unavailable Run budget stops new observations without changing execution', async () => {
  let called = 0;
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord}), {journal: {
    observationStorage() { throw new Error('failed disk'); },
  }})!;
  await observer.run('submit', trace, async () => {
    observer.accepted({inserted: true, ref}, 'request');
    observer.emit('run', 'owner_observed', {ref, outcome: 'running'});
    called++;
    return 'executed';
  });
  await observer.close();
  assert.equal(called, 1);
  assert.equal(records.length, 1);
  assert.equal(observer.status().budgetUnavailable, 2);
});

test('repeated Owner facts are neither delivered nor reported as observation loss', async () => {
  const records: ObservationRecord[] = [], charges: ObservationCharge[] = [];
  let key: string | undefined;
  const observer = installHostObservation(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord}), {journal: {observationStorage: () => ({
      consume(value) {
        charges.push(value);
        if (key === value.ownerFactKey) return {accepted: false, repeated: true};
        key = value.ownerFactKey;
        return {accepted: true};
      },
    } as ConsumeOnlyStorage as ObservationStorage)}})!;
  const facts = {ref, outcome: 'succeeded', revision: 7, cleanupPending: true};
  observer.emit('run', 'owner_observed', facts, {ownerFactKey: 'succeeded;7;1;?'});
  observer.emit('run', 'owner_observed', facts, {ownerFactKey: 'succeeded;7;1;?'});
  observer.emit('run', 'owner_observed', {...facts, cleanupPending: false,
    physicalStop: 'confirmed'}, {ownerFactKey: 'succeeded;7;0;1'});
  await observer.close();
  assert.equal(records.length, 2);
  assert.equal(records[0].attributes['actql.cleanup.pending'], true);
  assert.equal(records[1].attributes['actql.physical_stop'], 'confirmed');
  assert.equal(observer.status().repeated, 1);
  assert.equal(observer.status().dropped, 0);
  assert.deepEqual(charges.map(value => value.ownerFactKey),
    ['succeeded;7;1;?', 'succeeded;7;1;?', 'succeeded;7;0;1']);
  assert.equal(JSON.stringify(records).includes('succeeded;7;'), false,
    'the internal comparison key is not an exported attribute');
});

test('failed optional storage initialization retains retryable close custody', async () => {
  let closes = 0;
  const connection = createHostObservationConnection({deliver() {}});
  const observer = installHostObservation(connection, {
    journal: {observationStorage() { throw new Error('initialization failed'); },
      closeObservationStorage() { if (++closes === 1) throw new Error('close failed'); }},
  })!;
  assert.equal(await observer.run('check', trace, () => 42), 42);
  await assert.rejects(observer.close(), {message: 'HostObservationCleanupPending'});
  assert.equal(observer.status().budgetUnavailable, 1);
  assert.equal(observer.status().cleanupPending, true);
  assert.throws(() => installHostObservation(connection)!, /HostObservationConnectionInUse/u);
  await observer.close();
  await observer.close();
  assert.equal(closes, 2);
  assert.equal(observer.status().cleanupPending, false);
});

test('queue overflow and delivery failure cannot replace an operation result', async () => {
  let release!: () => void;
  const blocked = new Promise<void>(resolve => { release = resolve; });
  const observer = installHostObservation(createHostObservationConnection({
    limits: {queueRecords: 1, shutdownMs: 20},
    deliver: async () => { await blocked; throw new Error('export failed'); },
  }))!;
  observer.emit('compute', 'task_started');
  await turn();
  assert.equal(observer.status().active, 1);
  observer.emit('compute', 'task_completed');
  observer.emit('cleanup', 'cleanup_completed');
  assert.equal(observer.status().queueOverflow, 1);
  const cause = new Error('original execution cause');
  await assert.rejects(observer.run('submit', trace, () => { throw cause; }),
    error => error === cause);
  await observer.close();
  assert.equal(observer.status().active, 1);
  release();
  await turn();
  assert.equal(observer.status().deliveryFailed, 1);
  assert.equal(observer.status().active, 0);
});

test('disabled signals neither open telemetry storage nor call delivery', async () => {
  let calls = 0;
  const observer = installHostObservation(createHostObservationConnection({
    include: [], deliver: () => { calls++; },
    currentContext: () => { throw new Error('must not be called'); },
  }), {journal: {observationStorage() { throw new Error('must not be read'); }}})!;
  assert.equal(await observer.run('check', trace, () => 42), 42);
  await observer.close();
  assert.equal(calls, 0);
  assert.equal(observer.status().dropped, 0);
});

test('context lookup requires external trace even when Run correlation is enabled', async () => {
  for (const external of [false, true]) {
    let reads = 0;
    const connection = createHostObservationConnection({
      correlation: {exclude: external ? [] : ['external_trace']},
      currentContext() { reads++; return trace; },
      deliver() {},
    });
    assert.equal(connection.configuration().correlation, true);
    const observer = installHostObservation(connection)!;
    await observer.run('check', undefined, () => undefined);
    await observer.close();
    assert.equal(reads, external ? 1 : 0);
  }
});

test('context getters are copied once and cannot inject a later value', () => {
  let reads = 0;
  assert.deepEqual(snapshotObservationContext({...trace,
    get traceId() { return ++reads === 1 ? trace.traceId : 'SECRET_SENTINEL'; },
  }), trace);
  assert.equal(reads, 1);
  assert.equal(snapshotObservationContext({get traceId() { throw new Error('secret'); }}), undefined);
});

test('application callback state changes at actual delivery entry and thrown settlement only', async () => {
  let observer!: Projection, active: ReturnType<Projection['applicationCallbackState']> | undefined;
  observer = installHostObservation(createHostObservationConnection({deliver() {
    active = observer.applicationCallbackState();
    assert.equal(active.active, true);
    throw new Error('original callback rejection');
  }}))!;
  try {
    const idle = observer.applicationCallbackState();
    assert(Object.isFrozen(idle));
    observer.emit('compute', 'task_started');
    assert.equal(observer.applicationCallbackState(), idle, 'enqueueing is not application reentry');
    await turn();
    const settled = observer.applicationCallbackState();
    assert.equal(settled.active, false);
    assert(Object.isFrozen(active));
    assert.notEqual(settled, active);
    assert.notEqual(settled, idle);
    assert.equal(observer.status().deliveryFailed, 1);
    await Promise.resolve();
    assert.equal(observer.applicationCallbackState(), settled, 'internal reads and awaits keep this identity');
  } finally {await observer.close();}
});

test('observation shutdown cannot mark an unsettled application callback idle', async () => {
  let release!: () => void;
  const callback = new Promise<void>(resolve => {release = resolve;});
  const observer = installHostObservation(createHostObservationConnection({
    limits: {shutdownMs: 10}, deliver: () => callback,
  }))!;
  try {
    observer.emit('compute', 'task_started');
    await turn();
    const active = observer.applicationCallbackState();
    assert.equal(active.active, true);
    await observer.close();
    assert.equal(observer.applicationCallbackState(), active, 'timeout is not callback settlement');
    release();
    await turn();
    assert.equal(observer.applicationCallbackState().active, false);
    assert.notEqual(observer.applicationCallbackState(), active);
  } finally {release(); await observer.close();}
});

test('timed-out delivery keeps its connection owned until physical settlement', async () => {
  let release!: () => void;
  const connection = createHostObservationConnection({limits: {shutdownMs: 10},
    deliver: () => new Promise<void>(resolve => { release = resolve; })});
  const observer = installHostObservation(connection)!;
  observer.emit('compute', 'task_started');
  await turn();
  await observer.close();
  assert.throws(() => installHostObservation(connection)!, /HostObservationConnectionInUse/u);
  release();
  await turn();
  await installHostObservation(connection)!.close();
});

test('recovery links saved context, never reopens its caller span', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    deliver: (record => records.push(record)) as CaptureRecord}), {journal: {observationStorage: () => ({
    consume: () => ({accepted: true, context: trace}),
  } as ConsumeOnlyStorage as ObservationStorage)}})!;
  observer.emit('recovery', 'resume_claimed', {ref});
  await observer.close();
  assert.equal(records[0].parent, undefined);
  assert.deepEqual(records[0].link, trace);
});

test('unknown configuration and increased budgets are rejected at installation', () => {
  for (const options of [{transport: 'grpc'}, {limits: {runRecords: 99999}},
    {include: ['unknown']}, {include: ['run', 'run']}, {limits: null}]) {
    assert.throws(() => createHostObservationConnection({deliver() {}, ...options} as Parameters<typeof createHostObservationConnection>[0]), TypeError);
  }
});

test('disabling correlation removes saved links, caller context and Run identity', async () => {
  const records: ObservationRecord[] = [];
  let initialized!: Parameters<ObservationStorage['initialize']>[0];
  const observer = installHostObservation(createHostObservationConnection({
    correlation: false, deliver: (record => records.push(record)) as CaptureRecord}), {
    runId: () => 'owner-run', journal: {observationStorage: () => ({
      initialize: value => { initialized = value; },
      consume: () => ({accepted: true, context: trace}),
    })}})!;
  await observer.run('submit', trace, () => {
    observer.accepted({inserted: true, ref}, 'request');
    observer.emit('run', 'owner_observed', {ref});
  });
  await observer.close();
  assert.equal(initialized.context, undefined);
  for (const record of records) {
    assert.equal(record.parent, undefined);
    assert.equal(record.link, undefined);
    assert.equal(record.attributes['actql.run.id'], undefined);
    assert.equal(record.attributes['actql.run.definition_cid'], undefined);
  }
});

test('unknown event content never enters the queue', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({deliver: (record => records.push(record)) as CaptureRecord}))!;
  observer.emit('run', 'SECRET_SENTINEL');
  await observer.close();
  assert.equal(records.length, 0);
  assert.equal(observer.status().limited, 1);
});

test('measurement and correlation selections preserve facts while narrowing disclosure', async () => {
  const records: ObservationRecord[] = [];
  const connection = createHostObservationConnection({deliver: (record => records.push(record)) as CaptureRecord,
    measurements: {include: ['duration'], exclude: ['duration']},
    correlation: {include: ['task']}, attributes: {exclude: ['actql.task.ordinal']}});
  const observer = installHostObservation(connection, {journal: {observationStorage: () => ({
    consume: () => ({accepted: true, context: trace}),
  } as ConsumeOnlyStorage as ObservationStorage)}, runId: () => 'original-run'})!;
  await observer.run('check', trace, () => observer.emit('compute', 'task_completed',
    {ref, task: 0, slot: 0, attempt: 1, attemptCid: `sha256:${'c'.repeat(64)}`}, {durationMs: 100}));
  await observer.close();
  assert.deepEqual(connection.configuration().measurements.selected, []);
  assert.deepEqual(connection.configuration().measurements.available, ['duration', 'resources', 'rows']);
  for (const record of records) {
    if (record.event === 'task_completed') assert.equal(record.durationMs, 100);
    assert.equal(record.parent, undefined);
    assert.equal(record.link, undefined);
    for (const key of ['actql.task.ordinal', 'actql.run.id', 'actql.model.attempt_cid',
      'actql.model.slot.ordinal', 'actql.attempt.ordinal']) assert.equal(record.attributes[key], undefined);
  }
});

test('excluding required metadata suppresses a record instead of emitting a misleading schema', async () => {
  const records: ObservationRecord[] = [];
  const observer = installHostObservation(createHostObservationConnection({
    attributes: {exclude: ['actql.operation']}, deliver: (record => records.push(record)) as CaptureRecord}))!;
  assert.equal(await observer.run('check', trace, () => 42), 42);
  await observer.close();
  assert.equal(records.length, 0);
  assert.equal(observer.status().loss.requiredAttributeExcluded, 2);
});


test('effect preflight diagnostics carry only the retained typed failure without invented task coordinates', async () => {
  const records: ObservationRecord[] = [], observer = installHostObservation(createHostObservationConnection({
    include: ['effect'], correlation: {include: ['task']}, events: {level: 'diagnostic'}, deliver: (record => records.push(record)) as CaptureRecord}), {journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)}})!;
  const failure = Object.freeze({code: 'EffectTargetVersionMismatch', kind: 'target_version_mismatch', phase: 'effect_apply_preflight'});
  observer.emit('effect', 'dispatch_failed', {ref, primaryDiagnostic: failure});
  await observer.close();
  assert.equal(records.length, 1); assert.equal(records[0].operation, 'effect');
  assert.equal(records[0].event, 'dispatch_failed');
  const attributes = records[0].attributes;
  assert.equal(attributes['error.type'], failure.code); assert.equal(attributes['actql.failure.kind'], failure.kind);
  assert.equal(attributes['actql.failure.phase'], failure.phase);
  for (const name of ['actql.task.ordinal', 'actql.unit.ordinal', 'actql.step.ordinal', 'actql.outcome']) {
    assert.equal(Object.hasOwn(attributes, name), false);
  }
  assert.deepEqual(observer.status().loss, {});
});

test('disabled selection and failed delivery cannot manufacture an effect preflight outcome', async () => {
  const failure = {code: 'EffectTargetVersionMismatch', kind: 'target_version_mismatch', phase: 'effect_apply_preflight'};
  for (const selected of ['disabled', 'delivery-failed']) {
    const records: ObservationRecord[] = [], observer = installHostObservation(createHostObservationConnection({
      include: selected === 'disabled' ? ['source'] : ['effect'], events: {level: 'diagnostic'},
      deliver(record) {if (selected === 'delivery-failed') throw new Error('Optional delivery failed'); records.push(record);}}), {journal: {observationStorage: () => ({consume: () => ({accepted: true})} as ConsumeOnlyStorage as ObservationStorage)}})!;
    assert.doesNotThrow(() => observer.emit('effect', 'dispatch_failed', {ref, primaryDiagnostic: failure}));
    await observer.close(); assert.deepEqual(records, []);
    if (selected === 'delivery-failed') assert.equal(observer.status().deliveryFailed, 1);
  }
});
