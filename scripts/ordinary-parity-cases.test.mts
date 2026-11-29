import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, symlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {test} from 'node:test';
import {summarizeCurrentness, type CurrentnessEvent} from './ordinary-currentness-observation.mjs';
import {admittedReportedRows, compareOrdinaryReportedRows, ordinaryParityComparisonCases, readOrdinaryParityCorpus}
  from './ordinary-parity-cases.mjs';
import {describeNativeClientCommand, readNativeWorkloadCounters, requireNativeSelectOneProcesses, selectNativeWorkloadSavedNames}
  from './ordinary-parity-workload-native.mjs';
import {admitOrdinaryClientOperations, observeProcessOrdinaryWorkload, stageOrdinaryNodeObservations}
  from './ordinary-parity-workload-process.mjs';
import {currentnessSelectOne, observeOrdinaryWorkloads, ordinaryWorkloadRequests, requireOrdinaryCheckRefusal, type Workload}
  from './ordinary-parity-workloads.mjs';

const manifestDigests = {node: '2'.repeat(64), native: '3'.repeat(64), python: '4'.repeat(64)};
const source = '1'.repeat(40);

test('W0 preserves the original ARRAY input and reported rows while requiring typed public refusal before Submission', async () => {
  const corpus = ordinaryParityComparisonCases(await readOrdinaryParityCorpus());
  const original = corpus.cases[22]!;
  assert.equal(original.id, 'compat-23');
  assert.deepEqual(original.oracle.rows, [{dot: 0, dist: 2, cos: 1}]);
  const selected = ordinaryWorkloadRequests(corpus, source, manifestDigests, original.id);
  assert.equal(selected.length, 4);
  assert(selected.every(point => point.text === original.input.text &&
    point.sqlSha256 === original.input.sha256 && point.expectedCheck === 'ordinary-array-refused'));
  const report = {outcome: 'completed', report: {runnable: {verdict: 'no'}, reasons: [{code: 'program_invalid'}]}};
  assert.deepEqual(requireOrdinaryCheckRefusal(report, 0), {
    verdict: 'no', reasonCodes: ['program_invalid'], submissionCalls: 0, innerMismatch: null,
  });
  assert.throws(() => requireOrdinaryCheckRefusal(report, 1), /must not reach Submission/u);
  assert.throws(() => requireOrdinaryCheckRefusal({outcome: 'failure', code: 'generic'}, 0), /public Check refusal/u);
  assert.throws(() => requireOrdinaryCheckRefusal({...report, report: {...report.report, reasons: []}}, 0),
    /public Check refusal reasons/u);
  assert.throws(() => requireOrdinaryCheckRefusal({...report, report: {...report.report, reasons: [{code: 'query_syntax_invalid'}]}}, 0),
    /Changed public Check refusal reason/u);
});

test('Node W0 admits selected catalog bytes and resolves sites only in original Local package members', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-w0-node-catalog-')));
  t.after(() => rm(root, {recursive: true, force: true}));
  const hash = (value: string) => createHash('sha256').update(value).digest('hex');
  const local = join(root, 'node_modules', '@actql', 'local-node');
  await mkdir(local, {recursive: true});
  const statement = 'export const observed = 1;';
  const body = statement + '\n';
  await writeFile(join(local, 'observed.mjs'), body);
  await writeFile(join(root, 'foreign.mjs'), body);
  await symlink(join(root, 'foreign.mjs'), join(local, 'outside.mjs'));
  const member = {path: 'observed.mjs', sha256: hash(body)};
  const pkg = {name: '@actql/local-node', sha256: '1'.repeat(64),
    files: [member, {...member, path: 'outside.mjs'}]};
  const point = {...member, name: 'site', category: 'disk_file_read', line: 1, statement};
  async function select(points: unknown) {
    const bytes = JSON.stringify(points);
    const path = join(root, 'selected.json');
    await writeFile(path, bytes);
    return {path, sha256: hash(bytes)};
  }
  const selection = await select([point]);
  await assert.rejects(stageOrdinaryNodeObservations(root, {...selection, sha256: '0'.repeat(64)}, pkg), /catalog changed/u);
  await assert.rejects(stageOrdinaryNodeObservations(root, await select([{...point, path: '../foreign.mjs'}]), pkg), /Invalid Node observation member/u);
  await assert.rejects(stageOrdinaryNodeObservations(root, await select([{...point, path: 'outside.mjs'}]), pkg), /escaped its package/u);
  await assert.rejects(stageOrdinaryNodeObservations(root, await select([{...point, sha256: '2'.repeat(64)}]), pkg), /Foreign Node observation member/u);
  await assert.rejects(stageOrdinaryNodeObservations(root, await select([{...point, line: 2}]), pkg), /statement changed/u);
  await assert.rejects(stageOrdinaryNodeObservations(root, await select([point, point]), pkg), /Invalid Node observation identity/u);
  assert.equal(await readFile(join(local, member.path), 'utf8'), body);
  const admitted = await stageOrdinaryNodeObservations(root, await select([point]), pkg);
  const staged = await readFile(admitted.path, 'utf8');
  assert.equal(admitted.sha256, hash(staged));
  assert.equal(admitted.catalogSha256, selection.sha256);
  assert.equal(admitted.packageSha256, pkg.sha256);
  assert.equal(admitted.members, 1);
  assert.deepEqual(JSON.parse(staged), [{...point, path: join(local, member.path), displayPath: member.path}]);
});

test('the process supervisor binds fresh and Saved currentness to their original first-close receipts', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-w0-process-currentness-')));
  t.after(() => rm(root, {recursive: true, force: true}));
  const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
  const child = `
    import assert from 'node:assert/strict';
    import {createHash} from 'node:crypto';
    import {readFileSync, statSync, writeFileSync} from 'node:fs';
    import {join} from 'node:path';
    import {createInterface} from 'node:readline';
    import {DatabaseSync} from 'node:sqlite';
    const [control, mode, state, request, receipt] = process.argv.slice(1);
    const path = join(state, 'currentness.sqlite3');
    const db = new DatabaseSync(path);
    if (mode === 'fresh') db.exec("CREATE TABLE item (key TEXT PRIMARY KEY); INSERT INTO item VALUES ('row')");
    const material = statSync(path, {bigint: true});
    const database = {device: String(material.dev), inode: String(material.ino)};
    const tape = [];
    const record = event => tape.push({sequence: tape.length + 1, operation: 'result', ...event});
    const scope = {connection: 'original', snapshot: 'read'};
    record({kind: 'open', connection: scope.connection, database, ownCommit: '0'});
    db.exec('BEGIN');
    record({kind: 'begin-read', ...scope});
    const {data_version: dataVersion} = db.prepare('PRAGMA main.data_version').get();
    record({kind: 'marker', ...scope, mark: {database, dataVersion, ownCommit: '0'}});
    const read = db.prepare('SELECT key FROM item WHERE key = ?');
    for (const acquisition of ['first', 'second']) {
      const {key} = read.get('row');
      record({kind: 'row', ...scope, namespace: 'item', key, acquisition});
    }
    db.exec('COMMIT');
    record({kind: 'end-read', ...scope});
    db.close();
    record({kind: 'close', connection: scope.connection});
    record({kind: 'operation-ended'});
    const pid = process.pid;
    const inputBytes = readFileSync(request);
    const selectedRequest = JSON.parse(inputBytes);
    const isControl = selectedRequest.id === 'currentness-select-1';
    const node = selectedRequest.facade === 'node';
    let operations = ['result'];
    if (isControl && control !== 'missing-operation' && control !== 'partial-operations') {
      operations = mode === 'fresh' ? ['open', 'new-submission', 'start', 'wait', 'result', 'close']
        : ['open', ...(node || control === 'missing-python-lookup' ? [] : ['lookup-original']),
          'saved', 'status', 'result', 'close'];
      if (control === 'wrong-saved-order' && mode === 'saved') operations.reverse();
      const expanded = operations.flatMap(operation => operation === 'result' ? tape :
        [{operation, kind: 'operation-ended'}]);
      tape.splice(0, tape.length, ...expanded.map((event, i) => ({...event, sequence: i + 1})));
    }
    const contract = ['contract-currentness', 'foreign-contract-phase', 'partial-contract'].includes(control);
    let clientOperationPhases;
    let proof;
    if (contract) {
      const phaseNames = mode === 'fresh' ? ['open', 'new-submission', 'start', 'wait'] : ['open', 'saved', 'saved', 'status'];
      const wireNames = mode === 'fresh' ? [null, null, 'submit-intent', 'wait'] : [null, 'lookup-submission', 'attach', 'status'];
      const result = mode === 'fresh' ? ['result-describe', 'read', 'delivery-attempt'] :
        ['result-describe', 'delivery-attempt', 'read', 'delivery-attempt'];
      phaseNames.push(...result.map(() => 'result'), 'close');
      wireNames.push(...result, null);
      clientOperationPhases = wireNames.map((operation, index) => ({ordinal: index + 1,
        sdkPhase: phaseNames[index], operation, phase: (operation ?? phaseNames[index]) + ':' + (index + 1)}));
      proof = {dropped: 0, events: [], sites: [],
        phases: clientOperationPhases.map(row => ({phase: row.phase, operation: selectedRequest.id, counts: {}}))};
      if (control !== 'foreign-contract-phase') {
        const physicalRead = tape.filter(event => event.operation === 'result');
        const selected = control === 'partial-contract' ? clientOperationPhases.filter(row => row.operation === 'read') : clientOperationPhases;
        operations = selected.map(row => row.phase);
        const bound = selected.flatMap(row => row.operation === 'read'
          ? physicalRead.map(event => ({...event, operation: row.phase}))
          : [{kind: 'operation-ended', operation: row.phase}]);
        tape.splice(0, tape.length, ...bound.map((event, i) => ({...event, sequence: i + 1})));
      }
    }
    const currentness = control === 'absent' || control === 'absent-select' ? undefined : {
      pid: control === 'foreign' ? pid + 1 : pid, operations,
      completeCapture: !['partial-operations', 'partial-contract'].includes(control), tape
    };
    const requestSha256 = createHash('sha256').update(inputBytes).digest('hex');
    const result = {ref: 'same-run', status: 'succeeded', submissionCalls: mode === 'fresh' ? 1 : 0};
    if (isControl) {
      const rowsFile = node ? mode + '.json.0.rows.jsonl' : mode + '-result-0.jsonl';
      const row = control === 'changed-saved' && mode === 'saved' ? {n: 2} : {n: 1};
      writeFileSync(join(state, '..', rowsFile), JSON.stringify(row) + '\\n');
      if (node) result.named = [{rowsFile}];
      else result.results = [{output: rowsFile}];
    }
    if (control === 'reported-values' || control === 'missing-reported-delivery') {
      const rowsFile = mode + '.json.0.rows.jsonl';
      const original = '{"id":2,"score":23}\\n{"id":1,"score":12}\\n';
      const delivered = mode === 'fresh' ? original : original.replace('23', '24');
      const digest = createHash('sha256').update(delivered).digest('hex');
      if (control !== 'missing-reported-delivery' || mode === 'fresh')
        writeFileSync(join(state, '..', rowsFile), delivered);
      result.named = [{rowsFile, attempt: {hostReleaseReceipt: {delivered_sha256: digest}}}];
    }
    writeFileSync(receipt, JSON.stringify({pid, mode, requestSha256, firstClose: true, currentness, result,
      clientOperationPhases, proof}));
    const input = createInterface({input: process.stdin});
    console.log(JSON.stringify({stage: 'closed', pid, clientCloseReturned: true, hostCloseReturned: true}));
    const observed = await input[Symbol.asyncIterator]().next();
    assert.equal(observed.value, 'observed');
    console.log(JSON.stringify({stage: 'close-observation-ack', pid}));
    input.close();
  `;
  const corpus = ordinaryParityComparisonCases(await readOrdinaryParityCorpus());
  const request = ordinaryWorkloadRequests(corpus, source, manifestDigests, 'compat-01')[0]!;
  const requestBytes = Buffer.from(JSON.stringify(request));
  const requestSha256 = hash(requestBytes);
  async function observe(control: string, selected = request, reportedRows?: Workload['reportedRows']) {
    const directory = join(root, control);
    await mkdir(directory);
    const requestPath = join(directory, 'request.json');
    const bytes = Buffer.from(JSON.stringify(selected));
    await writeFile(requestPath, bytes);
    return observeProcessOrdinaryWorkload({root: directory, request: selected, requestPath, requestSha256: hash(bytes),
      ...(reportedRows === undefined ? {} : {reportedRows})},
      {executable: process.execPath, arguments: ['--input-type=module', '--eval', child, '--', control],
        env: ['contract-currentness', 'foreign-contract-phase', 'partial-contract'].includes(control)
          ? {...process.env, ACTQL_S0_NODE_OBSERVE: '1'} : process.env});
  }
  const observed = await observe('actual');
  assert.equal(observed.kind, 'observed');
  assert.equal(observed.currentness?.requestSha256, requestSha256);
  const processes = observed.currentness?.processes;
  assert(processes && processes.length === 2);
  assert.notEqual(processes[0]!.pid, processes[1]!.pid);
  for (const [index, mode] of (['fresh', 'saved'] as const).entries()) {
    const capture = processes[index]!;
    const raw = await readFile(join(root, 'actual', `${mode}.json`));
    assert.deepEqual(capture.receipt, {mode, path: `${mode}.json`, sha256: hash(raw)});
    const command = JSON.parse(await readFile(join(root, 'actual', `${mode}-child.json`), 'utf8'));
    assert.equal(capture.pid, command.pid);
    assert.equal(command.close.scopedStateFd0, true);
    assert.deepEqual(capture.tape, JSON.parse(raw.toString()).currentness.tape);
    const count = summarizeCurrentness(capture.operations, capture.completeCapture, capture.tape).result;
    assert.deepEqual([count?.markerSql, count?.returnedRows, count?.repeatCount], [1, 2, 1]);
  }
  await assert.rejects(observe('foreign'), /different child process/u);
  assert.equal(JSON.parse(await readFile(join(root, 'foreign', 'fresh-child.json'), 'utf8')).close.scopedStateFd0, true);
  assert.equal(Object.hasOwn(await observe('absent'), 'currentness'), false);
  const reported = await observe('reported-values', request, admittedReportedRows(corpus.cases[0]!.oracle));
  assert.equal(reported.kind, 'observed');
  const reportedEvidence = reported.evidence as {fresh: {reportedRows: {status: string}};
    saved: {reportedRows: {status: string}}};
  assert.equal(reportedEvidence.fresh.reportedRows.status, 'matches');
  assert.equal(reportedEvidence.saved.reportedRows.status, 'differs');
  const missingDelivery = await observe('missing-reported-delivery', request, admittedReportedRows(corpus.cases[0]!.oracle));
  assert.equal(missingDelivery.kind, 'observed');
  const retained = missingDelivery.evidence as {fresh: {reportedRows: {status: string}};
    saved: {reportedRows: {status: string; reason: string}}};
  assert.equal(retained.fresh.reportedRows.status, 'matches');
  assert.deepEqual(retained.saved.reportedRows, {status: 'unavailable', reason: 'unverified-delivery'});
  const missingRoot = join(root, 'missing-reported-delivery');
  const childReceipts = await Promise.all((['fresh', 'saved'] as const).map(async mode => {
    const receiptBytes = await readFile(join(missingRoot, `${mode}.json`));
    const receipt = JSON.parse(receiptBytes.toString());
    const command = JSON.parse(await readFile(join(missingRoot, `${mode}-child.json`), 'utf8'));
    assert.equal(receipt.firstClose, true);
    assert.equal(command.close.scopedStateFd0, true);
    assert.equal(command.pid, receipt.pid);
    const capture = missingDelivery.currentness?.processes.find(process => process.pid === receipt.pid);
    assert.equal(capture?.receipt?.sha256, hash(receiptBytes));
    return receipt;
  }));
  assert.notEqual(childReceipts[0]?.pid, childReceipts[1]?.pid);
  assert.equal(childReceipts[0]?.result.ref, childReceipts[1]?.result.ref);
  assert.equal(childReceipts[1]?.result.submissionCalls, 0);
  const {originalId: _originalId, corpusSha256: _corpusSha256, ...original} = request;
  const text = 'SELECT 1 AS n';
  const select = {...original, id: currentnessSelectOne, text, format: 'sql' as const,
    sqlSha256: hash(Buffer.from(text))};
  const positive = await observe('select', select);
  assert.equal(positive.kind, 'observed');
  assert.deepEqual(positive.currentness?.processes.map(process => process.operations), [
    ['open', 'new-submission', 'start', 'wait', 'result', 'close'],
    ['open', 'saved', 'status', 'result', 'close'],
  ]);
  await assert.rejects(observe('missing-operation', select), /do not cover the original public phase selection/u);
  await assert.rejects(observe('wrong-saved-order', select), /do not cover the original public phase selection/u);
  const contracted = await observe('contract-currentness', select);
  assert(contracted.kind === 'observed' && contracted.currentness);
  for (const process of contracted.currentness.processes) {
    const read = process.operations.find(operation => operation.startsWith('read:'))!;
    assert.equal(summarizeCurrentness(process.operations, process.completeCapture, process.tape)[read]?.repeatCount, 1);
  }
  assert.equal(contracted.currentness?.processes.length, 2);
  await assert.rejects(observe('foreign-contract-phase', select), /does not match the original Client operation phases/u);
  const incomplete = await observe('partial-contract', select);
  assert(incomplete.kind === 'observed' && incomplete.currentness);
  assert.equal(incomplete.currentness.processes.length, 2);
  for (const process of incomplete.currentness.processes) {
    assert.equal(process.operations.length, 1);
    assert.equal(summarizeCurrentness(process.operations, process.completeCapture, process.tape)[process.operations[0]!]?.repeatCount, null);
  }
  const python = {...select, facade: 'python-async' as const};
  const pythonObserved = await observe('python-select', python);
  assert.equal(pythonObserved.kind, 'observed');
  assert.deepEqual(pythonObserved.currentness?.processes[1]?.operations,
    ['open', 'lookup-original', 'saved', 'status', 'result', 'close']);
  await assert.rejects(observe('missing-python-lookup', python), /do not cover the original public phase selection/u);
  const partial = await observe('partial-operations', select);
  assert.equal(partial.kind, 'observed');
  for (const process of partial.currentness?.processes ?? [])
    assert.equal(summarizeCurrentness(process.operations, process.completeCapture, process.tape).result?.repeatCount, null);
  assert.equal(partial.currentness?.processes.length, 2);
  const absent = await observe('absent-select', select);
  assert.equal(absent.kind, 'observed');
  assert.equal(Object.hasOwn(absent, 'currentness'), false);
  await assert.rejects(observe('changed-saved', select), /SELECT 1 delivered a different row/u);
  assert.equal(JSON.parse(await readFile(join(root, 'changed-saved', 'saved-child.json'), 'utf8')).close.scopedStateFd0, true);
});

test('the SELECT 1 currentness control selects the exact original SQL outside W0 across the installed facades', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-currentness-select-one-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const observed: Workload['request'][] = [];
  async function observe(workload: Workload) {
    observed.push(workload.request);
    return {kind: 'observed', evidence: {}} as const;
  }
  const result = await observeOrdinaryWorkloads(root, source, manifestDigests, {
    node: observe, native: observe, 'python-sync': observe, 'python-async': observe,
  }, currentnessSelectOne);
  assert.equal(result.selectedCase, currentnessSelectOne);
  assert.equal(result.corpusSha256, null);
  assert.equal(result.scheduledInvocations, 4);
  assert.deepEqual(observed.map(request => [request.facade, request.packageManifestSha256]), [
    ['node', manifestDigests.node], ['native', manifestDigests.native],
    ['python-sync', manifestDigests.python], ['python-async', manifestDigests.python],
  ]);
  for (const request of observed) {
    assert.deepEqual(request, {id: currentnessSelectOne, text: 'SELECT 1 AS n', format: 'sql',
      sqlSha256: '4531145a17146f204d164309a09b612492206350c23629e0d82d71d72f3eebd1',
      profile: 'default', facade: request.facade, source, packageManifestSha256: request.packageManifestSha256,
      outputKind: 'result'});
  }
});

test('Native W0 keeps SQLite method calls and nested phases distinct from unobserved operation counts', () => {
  const names = new Map([[0, 'sqlite_open_calls'], [1, 'sqlite_prepare_calls'], [2, 'sqlite_step_calls'],
    [3, 'sqlite_exec_calls'], [18, 'current_calls'], [23, 'captured_read_authorize_calls'],
    [24, 'publisher_authorize_calls']]);
  const row = (prefix: string, record: unknown) => prefix + ' ' + JSON.stringify(record);
  const metadata = {pid: 42, origin: 'first_hook', clock_current: true, nested_inclusive: true,
    child_process_counters: false, counter_slots: 70, phase_slots: 39, initializing_drops: 0,
    invalid_tags: 0, invalid_amounts: 0, clock_failures: 0, overflow: false, stack_overflows: 0};
  const phases = Array.from({length: 39}, (_, tag) => ({
    tag, name: tag === 5 ? 'close' : 'test_phase', begins: tag === 5 ? 1 : 0, ends: tag === 5 ? 1 : 0,
    active: 0, unmatched_end: 0, sql_prepares: tag === 5 ? 2 : 0, current_calls: 0,
  }));
  const counters = Array.from({length: 70}, (_, tag) => ({tag, name: names.get(tag) ?? 'private_counter', count: tag}));
  const launcher = {units: 'nanoseconds', preparation: 1, child: 8, total: 9};
  const tape = (counterRows = counters, phaseRows = phases, meta = metadata) =>
    [row('ACTQL_NATIVE_TIMINGS', meta), ...phaseRows.map(value => row('ACTQL_NATIVE_PHASE', value)),
      ...counterRows.map(value => row('ACTQL_NATIVE_COUNTER', value)),
      row('ACTQL_NATIVE_LAUNCHER_TIMINGS', launcher), ''].join('\n');
  const observed = readNativeWorkloadCounters(tape(), 41);
  assert.deepEqual(describeNativeClientCommand(['init', 'project']),
    {operation: null, kind: 'lifecycle', operationCounters: null});
  assert.deepEqual(describeNativeClientCommand(['run', 'query.sql', '--json']),
    {operation: null, kind: 'composite', operationCounters: null});
  assert.deepEqual(describeNativeClientCommand(['check', 'query.aql']),
    {operation: 'check', kind: 'selected-client-operation', operationCounters: null});
  assert.deepEqual(describeNativeClientCommand(['result', 'original-run', '--result', 'answer']),
    {operation: 'read', kind: 'selected-client-operation', operationCounters: null});
  assert.throws(() => describeNativeClientCommand(['unreviewed']), /Unclassified ordinary Native command/u);
  assert.deepEqual(observed.sqliteAdapterCalls, {open: 0, prepare: 1, step: 2, exec: 3});
  assert.deepEqual(observed.currentness, {mixedChecks: 18, additionalPreparedReadFullChecks: 32,
    capturedReadAuthorization: 23, publisherAuthorization: 24});
  assert.deepEqual(observed.inclusivePhases,
    [{tag: 5, name: 'close', invocations: 1, sqlitePrepares: 2, currentCalls: 0}]);
  assert.deepEqual([observed.hostRoundTrips, observed.sqliteReads, observed.sqliteWrites,
    observed.completeCurrentnessChecks, observed.diskObservations], [null, null, null, null, null]);
  assert.throws(() => readNativeWorkloadCounters(tape(), 42), /distinct Native process/u);
  assert.throws(() => readNativeWorkloadCounters(tape(counters.slice(1)), 41), /counter tape/u);
  assert.throws(() => readNativeWorkloadCounters(tape([counters[1]!, ...counters.slice(1)]), 41), /counter tape/u);
  assert.throws(() => readNativeWorkloadCounters(tape([{...counters[0]!, name: 'different'}, ...counters.slice(1)]), 41),
    /counter tag changed/u);
  assert.throws(() => readNativeWorkloadCounters(tape(counters, phases.slice(0, -1)), 41), /phase tape/u);
  assert.throws(() => readNativeWorkloadCounters(tape(counters, phases, {...metadata, overflow: true}), 41),
    /Incomplete original Native close/u);

  const operation = (label: string, launcherPid: number, nativePid: number, activeTags: readonly number[] = []) => {
    const scoped = phases.map(value => activeTags.includes(value.tag)
      ? {...value, begins: 1, ends: 1} : value);
    return {label, launcherPid, nativePid, code: 0, signal: null, firstClose: true,
      counters: readNativeWorkloadCounters(tape(counters, scoped, {...metadata, pid: nativePid}), launcherPid)};
  };
  const open = operation('open', 40, 41);
  const fresh = operation('start-wait', 42, 43, [3, 4]);
  const saved = operation('saved-0', 44, 45);
  assert.doesNotThrow(() => requireNativeSelectOneProcesses([open, fresh, saved]));
  assert.throws(() => requireNativeSelectOneProcesses([fresh, saved]), /original Native command sequence/u);
  assert.throws(() => requireNativeSelectOneProcesses([saved, fresh, open]), /original Native command sequence/u);
  assert.throws(() => requireNativeSelectOneProcesses([{...open, counters: null}, fresh, saved]),
    /original Native first-close observation/u);
  assert.throws(() => requireNativeSelectOneProcesses([{...open, firstClose: false}, fresh, saved]),
    /original Native first-close observation/u);
  assert.throws(() => requireNativeSelectOneProcesses([open, fresh, operation('saved-0', 42, 45)]),
    /distinct Native and launcher processes/u);
  for (const tag of [2, 3, 4]) {
    assert.throws(() => requireNativeSelectOneProcesses([open, fresh, operation('saved-0', 44, 45, [tag])]),
      /Native Saved repeated original preparation, execution or publication/u);
  }
});

test('Native Saved selection retains a Result acknowledged after its captured Run status', () => {
  const pending = {answer: {state: 'unknown', reason: 'verification_pending'}};
  assert.deepEqual(selectNativeWorkloadSavedNames(pending, 'answer'), ['answer']);
  assert.deepEqual(selectNativeWorkloadSavedNames(pending), []);
  const available = {answer: {state: 'available'}, original: {state: 'available'}, foreign: {state: 'unknown'}};
  assert.deepEqual(selectNativeWorkloadSavedNames(available, 'answer'), ['answer', 'original']);
});

test('W0 compares admitted row bytes with source row order, columns and multiplicity', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-w0-reported-rows-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'result.jsonl');
  const selected = ordinaryParityComparisonCases(await readOrdinaryParityCorpus());
  const original = admittedReportedRows(selected.cases[0]!.oracle)!;
  const retained = (rows: readonly unknown[]) => rows.map(row => JSON.stringify(row)).join('\n') + '\n';
  async function compare(raw: string, oracle = original, digest?: string) {
    await writeFile(path, raw);
    return compareOrdinaryReportedRows(oracle, {path, sha256: digest ?? createHash('sha256').update(raw).digest('hex')});
  }
  const actual = retained(original.rows);
  assert.equal((await compare(actual)).status, 'matches');
  const reordered = retained([...original.rows].reverse());
  assert.equal((await compare(reordered)).status, 'differs');
  const multiset = {...original, rowOrder: 'multiset' as const};
  assert.equal((await compare(reordered, multiset)).status, 'matches');
  assert.equal((await compare(retained([original.rows[0], original.rows[0]]), multiset)).status, 'differs');
  const columns = await compare(retained([{score: 23, id: 2}, original.rows[1]]));
  assert(columns.status === 'differs' && columns.matchesColumnOrder === false && columns.matchesRows === true);
  assert.deepEqual(await compare(actual, original, '0'.repeat(64)),
    {status: 'unavailable', reason: 'unverified-delivery'});
  assert.deepEqual(await compare('{"id":2', original), {status: 'unavailable', reason: 'invalid-jsonl'});
  assert.deepEqual(await compareOrdinaryReportedRows(original), {status: 'unavailable', reason: 'no-delivered-result'});
});

test('W0 retains every original input and oracle in ordinary and two-profile large selections', async () => {
  const corpus = await readOrdinaryParityCorpus();
  const selection = ordinaryParityComparisonCases(corpus);
  assert.equal(selection.corpusSha256, corpus.digest);
  assert.deepEqual(selection.cases.map(({profiles: _profiles, ...item}) => item), corpus.cases);
  assert.equal(selection.cases.length, 88);
  assert(selection.cases.slice(0, 73).every(item => item.profiles.length === 1 && item.profiles[0] === 'default'));
  assert(selection.cases.slice(73).every(item => item.profiles.join(',') === 'default,explicit_large'));
  assert.equal(selection.cases.flatMap(item => item.profiles).length, 103);
  assert.equal(selection.cases[24]?.oracle.kind, 'missing_in_original');
  assert.equal(selection.cases[26]?.oracle.kind, 'no_publication');
  assert.equal(selection.cases[71]?.oracle.kind, 'jsonl_bytes');
  assert.deepEqual(selection.sameHostSequence.originalPrefix, selection.cases.slice(0, 13).map(item => item.id));
});

test('W0 refuses omitted or relabelled cases, changed SQL, and incomplete large or same-Host selections', async () => {
  const corpus = await readOrdinaryParityCorpus();
  const cases = [...corpus.cases];
  const first = cases[0]!, last = cases.at(-1)!;
  assert.throws(() => ordinaryParityComparisonCases({...corpus, cases: cases.slice(1)}), /Incomplete W0/u);
  assert.throws(() => ordinaryParityComparisonCases({...corpus, cases: [last, ...cases.slice(1)]}), /case order/u);
  assert.throws(() => ordinaryParityComparisonCases({...corpus,
    cases: [{...first, id: last.id}, ...cases.slice(1)]}), /case identity/u);
  assert.throws(() => ordinaryParityComparisonCases({...corpus,
    cases: [{...first, input: {...first.input, text: first.input.text + '\n'}}, ...cases.slice(1)]}), /SQL bytes/u);
  assert.throws(() => ordinaryParityComparisonCases({...corpus,
    cases: [...cases.slice(0, -1), {...last, oracle: {...last.oracle, profiles: ['default']}}]}), /large profiles/u);
  assert.throws(() => ordinaryParityComparisonCases({...corpus,
    sameHostSequence: {...corpus.sameHostSequence, originalPrefix: ['compat-13']}}), /same-Host sequence/u);
});

test('one W0 run binds every input and profile to each admitted package and facade', async () => {
  const corpus = ordinaryParityComparisonCases(await readOrdinaryParityCorpus());
  const requests = ordinaryWorkloadRequests(corpus, source, manifestDigests);
  assert.equal(requests.length, 412);
  assert.equal(new Set(requests.map(({id, profile, facade}) => `${id}/${profile}/${facade}`)).size, 412);
  assert.deepEqual(requests.filter(request => request.outputKind === 'content').map(request => request.originalId),
    [72, 72, 72, 72, 73, 73, 73, 73]);
  for (const facade of ['node', 'native', 'python-sync', 'python-async'] as const) {
    const selected = requests.filter(request => request.facade === facade);
    assert.equal(selected.length, 103);
    assert(selected.every(request => request.source === source && request.corpusSha256 === corpus.corpusSha256 &&
      request.packageManifestSha256 === manifestDigests[facade.startsWith('python-') ? 'python' : facade as 'node' | 'native']));
    assert.deepEqual(selected.filter(request => request.profile === 'explicit_large').map(request => request.inputRows),
      [10000, 10000, 10000, 10000, 10000, 100000, 100000, 100000, 100000, 100000,
        1000000, 1000000, 1000000, 1000000, 1000000]);
  }
});

test('the W0 scheduler retains observed, refused, and failed cells without dropping the next facade', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-w0-workload-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
  const observe = async (point: Workload) => {
    assert.equal(hash(await readFile(point.requestPath)), point.requestSha256);
    if (point.request.facade === 'native' && point.request.profile === 'default') throw new Error('original guard failure');
    return {kind: point.request.profile === 'default' ? 'observed' : 'capability-unavailable', evidence: {pid: 42}} as const;
  };
  const result = await observeOrdinaryWorkloads(root, source, manifestDigests,
    {node: observe, native: observe, 'python-sync': observe, 'python-async': observe}, 'compat-74');
  assert.equal(result.scheduledInvocations, 8);
  assert.deepEqual(result.records.map(row => row.kind), ['observed', 'harness-failure', 'observed', 'observed',
    'capability-unavailable', 'capability-unavailable', 'capability-unavailable', 'capability-unavailable']);
  for (const row of result.records) {
    const receipt = await readFile(join(root, row.path));
    assert.equal(hash(receipt), row.sha256);
    assert.equal(JSON.parse(receipt.toString()).requestSha256, row.requestSha256);
  }
});

test('an unresolved SQLite Write reconciles only its own original disposition', () => {
  const database = {device: '1', inode: '2'};
  const connection = 'open-db';
  const scoped = {connection, snapshot: 'read'};
  const read = (ownCommit: string, reconcile = true) => {
    const row = {operation: 'result', kind: 'row', ...scoped, namespace: 'delivery', key: 'result'} as const;
    const tape = [
      {operation: 'write', kind: 'open', connection, database, ownCommit: '0'},
      {operation: 'write', kind: 'invalidated', connection, reason: 'unknown-commit'},
      ...(reconcile ? [{operation: 'write', kind: 'reconciled', connection, ownCommit} as const] : []),
      {operation: 'write', kind: 'operation-ended'},
      {operation: 'result', kind: 'begin-read', ...scoped},
      {operation: 'result', kind: 'marker', ...scoped, mark: {database, ownCommit, dataVersion: 1}},
      {...row, acquisition: 'header'},
      {...row, acquisition: 'body'},
      {operation: 'result', kind: 'end-read', ...scoped},
      {operation: 'result', kind: 'close', connection},
      {operation: 'result', kind: 'operation-ended'},
    ] as const;
    const sequenced: CurrentnessEvent[] = tape.map((event, index) => ({...event, sequence: index + 1}));
    return summarizeCurrentness(['write', 'result'], true, sequenced).result;
  };
  for (const ownCommit of ['0', '1']) assert.equal(read(ownCommit)?.repeatCount, 1);
  assert.equal(read('0', false)?.repeatCount, null);
  assert.throws(() => read('2'), /Reconciliation does not bind a known original commit/u);
});

test('the currentness reducer binds observed phases to the declared public order', () => {
  const database = {device: '10', inode: '20'};
  const connection = 'original';
  const timeline = (order: readonly string[], omitEnded?: string) => {
    const tape: CurrentnessEvent[] = [{kind: 'open', operation: order[0]!, sequence: 1,
      connection, database, ownCommit: '0'}];
    for (const operation of order) {
      const scope = {connection, snapshot: operation};
      tape.push(
        {kind: 'begin-read', operation, sequence: tape.length + 1, ...scope},
        {kind: 'marker', operation, sequence: tape.length + 2, ...scope,
          mark: {database, ownCommit: '0', dataVersion: 1}},
        {kind: 'row', operation, sequence: tape.length + 3, ...scope,
          namespace: 'runs', key: 'same-run', acquisition: operation},
        {kind: 'end-read', operation, sequence: tape.length + 4, ...scope},
      );
      if (operation === order.at(-1))
        tape.push({kind: 'close', operation, sequence: tape.length + 1, connection});
      if (operation !== omitEnded)
        tape.push({kind: 'operation-ended', operation, sequence: tape.length + 1});
    }
    return tape;
  };
  const phases = ['wait', 'result'];
  const counts = summarizeCurrentness(phases, true, timeline(phases));
  assert.equal(counts.wait?.repeatCount, 0);
  assert.equal(counts.result?.repeatCount, 1);
  assert.equal(counts.result?.fromEarlierOperation, 1);
  assert.throws(() => summarizeCurrentness(phases, true, timeline(['result', 'wait'])),
    /Currentness events are out of public operation order/u);
  assert.equal(summarizeCurrentness(phases, true, timeline(phases, 'wait')).result?.repeatCount, null);
});

test('contract operation receipts bind observed phase labels and original process without granting full capture', () => {
  const id = currentnessSelectOne;
  const saved = [
    ['open', null], ['saved', 'lookup-submission'], ['saved', 'attach'], ['status', 'status'],
    ['result', 'result-describe'], ['result', 'delivery-attempt'], ['result', 'read'], ['result', 'delivery-attempt'],
    ['close', null],
  ] as const;
  type ObservedPhase = (typeof saved)[number] | readonly ['lookup-original', 'lookup-submission'];
  const receipt = (selection: readonly ObservedPhase[]) => {
    const clientOperationPhases = selection.map(([sdkPhase, operation], index) =>
      ({sdkPhase, operation, ordinal: index + 1, phase: `${operation ?? sdkPhase}:${index + 1}`}));
    const site = {name: 'read-site', path: 'node:sqlite', category: 'sqlite_execute', status: 'observed'} as const;
    const phases = clientOperationPhases.map(row => ({phase: row.phase, operation: id, counts: {[site.name]: 1}}));
    const events = phases.map(({phase, operation}, index) =>
      ({phase, operation, pid: 1701, sequence: index + 1, site: site.name, counter: 'sqlite_select'}));
    return {pid: 1701, mode: 'saved' as const, clientOperationPhases, proof: {dropped: 0, phases, sites: [site], events}};
  };
  const node = receipt(saved);
  const observedNode = admitOrdinaryClientOperations(node, id, true);
  assert.equal(observedNode.counterCapture, 'partial');
  assert.deepEqual(observedNode.phases.find(phase => phase.operation === 'read')?.observedCounters, {sqlite_select: 1});
  assert.deepEqual(observedNode.phases.filter(phase => phase.purpose === 'scenario').map(phase => phase.operation),
    ['attach', 'status', 'read']);
  const readbacks = observedNode.phases.filter(phase => phase.purpose === 'fixture-evidence');
  assert.deepEqual(readbacks.map(phase => phase.operation),
    ['lookup-submission', 'result-describe', 'delivery-attempt', 'delivery-attempt']);
  assert(readbacks.every(phase => phase.observedCounters?.sqlite_select === 1));
  assert.deepEqual(observedNode.phases.filter(phase => phase.purpose === 'lifecycle').map(phase => phase.sdkPhase),
    ['open', 'close']);
  const missingEvent = {...node, proof: {...node.proof, events: node.proof.events.slice(0, -1)}};
  assert.throws(() => admitOrdinaryClientOperations(missingEvent, id, true), /counter summary differs/u);
  const foreign = {...node, pid: 1702};
  assert.throws(() => admitOrdinaryClientOperations(foreign, id, true), /Foreign or reordered Node/u);
  const reordered = receipt([saved[0], saved[2], saved[1], ...saved.slice(3)]);
  assert.throws(() => admitOrdinaryClientOperations(reordered, id, true), /original Client operation sequence/u);
  const lostEvents = {...node, proof: {...node.proof, dropped: 1}};
  assert.throws(() => admitOrdinaryClientOperations(lostEvents, id, true), /Incomplete original Node/u);

  const {clientOperationPhases: labels} = receipt([saved[0], ['lookup-original', 'lookup-submission'], saved[2],
    ...saved.slice(3).filter(row => row[1] !== 'result-describe')]);
  const operations = Object.fromEntries(labels.map(row => [row.phase, {}]));
  const python = {pid: 1701, mode: 'saved' as const, clientOperationPhases: labels,
    proof: {pid: 1701, operations, instrumented: false}};
  const unobservedPython = admitOrdinaryClientOperations(python, id, false);
  assert.equal(unobservedPython.counterCapture, 'unavailable');
  assert(unobservedPython.phases.every(phase => phase.observedCounters === null));
  const read = labels.find(row => row.operation === 'read')!.phase;
  const measured = {...python, proof: {...python.proof, instrumented: true,
    operations: {...operations, [read]: {sqlite_statement_read: 3, host_import: 2}}}};
  assert.deepEqual(admitOrdinaryClientOperations(measured, id, false).phases.find(item => item.phase === read)?.observedCounters,
    {sqlite_statement_read: 3, host_import: 2});
  assert.throws(() => admitOrdinaryClientOperations({...measured, proof: {...measured.proof,
    operations: {...operations, [read]: {sqlite_statement_read: -1}}}}, id, false), /Invalid Python operation counter/u);
  assert.throws(() => admitOrdinaryClientOperations({...python, proof: {...python.proof, operations: {}}}, id, false),
    /Python observation does not match/u);
});

test('the ordinary scheduler binds a currentness tape to one request and distinct process histories', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-w0-currentness-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const checked = {pid: 42, operations: ['check'], completeCapture: true,
    tape: [{sequence: 1, operation: 'check', kind: 'operation-ended'}]} as const;
  const observed = {kind: 'observed', evidence: {original: 'retained'}} as const;
  const result = await observeOrdinaryWorkloads(root, source, manifestDigests, {
    async node(point) {
      return {...observed, currentness: {requestSha256: point.requestSha256,
        processes: [checked, {...checked, pid: 43, completeCapture: false}]}};
    },
    async native() {
      return {...observed, currentness: {requestSha256: 'f'.repeat(64), processes: [checked]}};
    },
    async 'python-sync'() {return observed;},
    async 'python-async'(point) {
      return {...observed, currentness: {requestSha256: point.requestSha256, processes: [checked, checked]}};
    },
  }, 'compat-23');
  assert.deepEqual(result.records.map(row => row.kind), ['observed', 'harness-failure', 'observed', 'harness-failure']);
  const receipts = await Promise.all(result.records.map(async row => JSON.parse(await readFile(join(root, row.path), 'utf8'))));
  const [node, native, original, duplicate] = receipts;
  assert.equal(native.error.message, 'Currentness capture belongs to a different workload');
  assert.equal(duplicate.error.message, 'Missing or reused currentness process identity');
  assert.deepEqual(original, {requestSha256: result.records[2]!.requestSha256, ...observed});
  const path = join(root, 'compat-23', 'default', 'node', node.currentness.path);
  const raw = await readFile(path);
  assert.equal(createHash('sha256').update(raw).digest('hex'), node.currentness.sha256);
  const retained = JSON.parse(raw.toString());
  assert.equal(retained.requestSha256, result.records[0]!.requestSha256);
  assert.equal(retained.kind, 'ordinary-workload-currentness');
  assert.deepEqual(retained.processes.map((process: {pid: number; counts: {check: {repeatCount: number | null}}}) =>
    [process.pid, process.counts.check.repeatCount]), [[42, 0], [43, null]]);
  assert.deepEqual(retained.processes[0].tape, checked.tape);
});
