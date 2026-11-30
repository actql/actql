import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {basename, isAbsolute, join, posix} from 'node:path';
import {clientHostOperations, type ClientHostOperation} from '../packages/client-wire/client-host.generated.js';
import type {SourcePoint} from './fixtures/observe-node-sqlite.mjs';
import {compareLargeResultFile, compareOrdinaryReportedRows} from './ordinary-parity-cases.mjs';
import {createOrdinaryParityState} from './ordinary-parity-state.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {currentnessSelectOne, currentnessSelectOneRow, requireOrdinaryCheckRefusal,
  type CurrentnessProcess, type Workload, type WorkloadObservation}
  from './ordinary-parity-workloads.mjs';

type Launch = Readonly<{executable: string; arguments: readonly string[]; env: NodeJS.ProcessEnv}>;
type Command = Awaited<ReturnType<typeof runNativeInstallCommand>>;
type ClientOperationPhase = Readonly<{ordinal: number; phase: string; sdkPhase: string; operation: ClientHostOperation | null}>;
type ConsumerProof = {
  kind?: string; pid?: number; codeMismatchOrProfileChanged?: boolean; instrumented?: boolean;
  unavailableReason?: string; members?: Readonly<Record<string, string>>;
  dropped?: number;
  phases?: readonly {phase: string; operation: string; counts: Readonly<Record<string, number | null>>}[];
  events?: readonly {phase: string; operation: string; pid: number; sequence: number; site: string; counter: string}[];
  sites?: readonly {name: string; category: string; path: string; status: 'observed' | 'unresolved'}[];
  operations?: Readonly<Record<string, unknown>>;
};
type Receipt = {requestSha256: string; pid: number; mode: 'fresh' | 'saved'; firstClose: boolean;
  check?: unknown; operations?: readonly {name: string}[];
  currentness?: Omit<CurrentnessProcess, 'receipt'>;
  observerCatalogSha256?: string;
  clientOperationPhases?: readonly ClientOperationPhase[];
  proof?: ConsumerProof;
  result?: {ref: unknown; status?: string | {status: string}; submissionCalls: number;
    named?: readonly {rowsFile: string; attempt?: {hostReleaseReceipt?: {delivered_sha256?: string}}}[];
    results?: readonly {output: string; delivery?: {hostReleaseReceipt?: {delivered_sha256?: string}}}[]}};

const sha = (bytes: Buffer | string) => createHash('sha256').update(bytes).digest('hex');

function isObservationCount(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 && !Object.is(value, -0);
}

const sdkOperation = new Map<string, readonly (ClientHostOperation | null)[]>([
  ['open', [null]], ['new-submission', [null]], ['close', [null]], ['check', ['check']],
  ['start', ['submit-intent']], ['lookup-original', ['lookup-submission']], ['saved', ['lookup-submission', 'attach']],
  ['wait', ['wait']], ['status', ['status']], ['result', ['result-describe', 'read', 'delivery-attempt']],
]);

// These operations verify original custody in the ordinary fixture. Explicit
// lost-response scenarios have their own operations and must not be inferred
// from a routine lookup or delivery receipt.
const fixtureEvidenceOperations = new Set<ClientHostOperation>(['lookup-submission', 'result-describe', 'delivery-attempt']);

export function admitOrdinaryClientOperations(receipt: Pick<Receipt, 'pid' | 'mode' | 'clientOperationPhases' | 'proof'>,
  id: string, node: boolean) {
  const {pid, mode, clientOperationPhases, proof} = receipt;
  assert(Array.isArray(clientOperationPhases) && clientOperationPhases.length > 0 && proof,
    'Missing original Client operation phase receipts');
  for (const [index, row] of clientOperationPhases.entries()) {
    assert(row && typeof row.sdkPhase === 'string' && row.ordinal === index + 1,
      'Client operation phase ordinals differ from observed order');
    const allowed = sdkOperation.get(row.sdkPhase);
    assert(allowed?.includes(row.operation) && (row.operation === null || clientHostOperations.includes(row.operation)) &&
      (node ? row.sdkPhase !== 'lookup-original' :
        row.operation !== 'result-describe' && (row.sdkPhase !== 'saved' || row.operation === 'attach')),
    'Client operation does not match the original SDK boundary');
    assert.equal(row.phase, `${row.operation ?? row.sdkPhase}:${row.ordinal}`, 'Changed Client operation phase label');
  }
  const labels = clientOperationPhases.map(row => row.phase);
  const countsByPhase = new Map<string, Readonly<Record<string, number>>>();
  if (node) {
    assert(proof.dropped === 0 && Array.isArray(proof.phases) && Array.isArray(proof.events) && Array.isArray(proof.sites),
      'Incomplete original Node operation observations');
    assert.deepEqual(proof.phases.map(row => [row.phase, row.operation]), labels.map(label => [label, id]),
      'Node observation does not match the Client operation phase receipts');
    const sites = new Map(proof.sites.map(site => [site.name, site]));
    assert(sites.size === proof.sites.length, 'Duplicate Node observation site');
    const ordinals = new Map(labels.map((label, index) => [label, index]));
    const siteCounts = labels.map(() => new Map<string, number>());
    const categories = labels.map(() => new Map<string, number>());
    let prior = -1;
    for (const [index, event] of proof.events.entries()) {
      assert(event?.pid === pid && event.operation === id && event.sequence === index + 1,
        'Foreign or reordered Node operation observation');
      const ordinal = ordinals.get(event.phase);
      assert(ordinal !== undefined && ordinal >= prior, 'Node observation crossed its Client operation phase');
      const origin = sites.get(event.site);
      assert(origin?.status === 'observed' && typeof event.counter === 'string' && event.counter.length > 0,
        'Node observation does not name a captured source site');
      if (origin.path !== 'node:sqlite' || (origin.category !== 'sqlite_exec' && origin.category !== 'sqlite_execute')) {
        assert.equal(event.counter, origin.category, 'Node observation counter changed at its original site');
      }
      const phaseSites = siteCounts[ordinal]!;
      const phaseCategories = categories[ordinal]!;
      phaseSites.set(event.site, (phaseSites.get(event.site) ?? 0) + 1);
      phaseCategories.set(event.counter, (phaseCategories.get(event.counter) ?? 0) + 1);
      prior = ordinal;
    }
    for (const [ordinal, row] of proof.phases.entries()) {
      const captured = siteCounts[ordinal]!;
      assert.deepEqual(row.counts, Object.fromEntries(proof.sites.map(site =>
        [site.name, site.status === 'observed' ? (captured.get(site.name) ?? 0) : null])),
      'Node counter summary differs from the original operation events');
      countsByPhase.set(row.phase, Object.fromEntries(categories[ordinal]!));
    }
  } else {
    assert(proof.pid === pid && proof.operations && !Array.isArray(proof.operations),
      'Foreign or missing Python operation observations');
    assert.deepEqual(Object.keys(proof.operations), labels,
      'Python observation does not match the Client operation phase receipts');
    for (const [label, counts] of Object.entries(proof.operations)) {
      assert(counts !== null && typeof counts === 'object' && !Array.isArray(counts),
        'Invalid Python operation counter record');
      const verified: [string, number][] = [];
      for (const [name, count] of Object.entries(counts)) {
        assert(isObservationCount(count), 'Invalid Python operation counter');
        verified.push([name, count]);
      }
      if (proof.instrumented === true) countsByPhase.set(label, Object.fromEntries(verified));
      else assert(verified.length === 0, 'Python reported counts without an observer');
    }
  }
  if (id === currentnessSelectOne) {
    const prefix = mode === 'fresh' ? [null, null, 'submit-intent', 'wait'] : [null, 'lookup-submission', 'attach', 'status'];
    const result = [...(node ? ['result-describe'] : []), ...(mode === 'saved' ? ['delivery-attempt'] : []),
      'read', 'delivery-attempt'];
    assert.deepEqual(clientOperationPhases.map(row => row.operation), [...prefix, ...result, null],
      'SELECT 1 did not cover the original Client operation sequence');
    assert.equal(clientOperationPhases[0]?.sdkPhase, 'open', 'Incorrect SELECT 1 setup phase');
    assert.equal(clientOperationPhases.at(-1)?.sdkPhase, 'close', 'Incorrect SELECT 1 first close phase');
    if (mode === 'fresh') assert.equal(clientOperationPhases[1]?.sdkPhase, 'new-submission', 'Incorrect SELECT 1 intent preparation');
  }
  return {phases: clientOperationPhases.map(row => {
    const purpose = row.operation === null ? 'lifecycle' :
      fixtureEvidenceOperations.has(row.operation) ? 'fixture-evidence' : 'scenario';
    return {...row, purpose, observedCounters: countsByPhase.get(row.phase) ?? null};
  }), counterCapture: node || proof.instrumented === true ? 'partial' : 'unavailable'} as const;
}

export type NodeObservationSelection = Readonly<{path: string; sha256: string}>;
type NodeObservationPackage = Readonly<{name: string; sha256: string;
  files: readonly Readonly<{path: string; sha256: string}>[]}>;

export async function stageOrdinaryNodeObservations(root: string, selection: NodeObservationSelection,
  pkg: NodeObservationPackage) {
  assert.equal(pkg.name, '@actql/local-node');
  assert(isAbsolute(selection.path) && /^[a-f0-9]{64}$/u.test(selection.sha256), 'Missing Node observation catalog pin');
  const bytes = await readFile(selection.path);
  assert.equal(sha(bytes), selection.sha256, 'Node observation catalog changed');
  const original: unknown = JSON.parse(bytes.toString('utf8'));
  assert(Array.isArray(original) && original.length > 0, 'Empty Node observation catalog');
  const members = new Map(pkg.files.map(file => [file.path, file.sha256]));
  const installed = join(root, 'node_modules', pkg.name);
  assert.equal(await realpath(installed), installed, 'Node observation package escaped its installed root');
  const memberSources = new Map<string, string[]>();
  const names = new Set<string>();
  const points: SourcePoint[] = [];
  for (const value of original as unknown[]) {
    assert(value !== null && typeof value === 'object' && !Array.isArray(value));
    const point = value as Partial<SourcePoint>;
    const member = point.path;
    assert(typeof member === 'string' && !isAbsolute(member) && !member.startsWith('../') &&
      !member.includes('\\') && posix.normalize(member) === member && member.endsWith('.mjs'), 'Invalid Node observation member');
    assert(typeof point.sha256 === 'string' && members.get(member) === point.sha256, 'Foreign Node observation member');
    assert(typeof point.name === 'string' && point.name.length > 0 && !names.has(point.name) &&
      typeof point.category === 'string' && point.category.length > 0, 'Invalid Node observation identity');
    names.add(point.name);
    assert(point.displayPath === undefined || point.displayPath === member, 'Changed Node observation display path');
    assert(typeof point.line === 'number' && Number.isSafeInteger(point.line) && point.line > 0 &&
      typeof point.statement === 'string' && point.statement.length > 0, 'Invalid Node observation source site');
    const path = join(installed, member);
    let lines = memberSources.get(member);
    if (lines === undefined) {
      assert.equal(await realpath(path), path, 'Node observation member escaped its package');
      const source = await readFile(path);
      assert.equal(sha(source), point.sha256, 'Installed Node observation member changed');
      lines = source.toString('utf8').split('\n');
      memberSources.set(member, lines);
    }
    assert.equal(lines[point.line - 1]?.trim(), point.statement, 'Node observation statement changed');
    points.push({name: point.name, category: point.category, path, displayPath: member,
      sha256: point.sha256, line: point.line, statement: point.statement});
  }
  const path = join(root, 'node-observation-catalog.json');
  const staged = JSON.stringify(points) + '\n';
  await writeFile(path, staged, {mode: 0o600, flag: 'wx'});
  return {path, sha256: sha(staged), catalogSha256: selection.sha256, packageSha256: pkg.sha256,
    members: memberSources.size, points: points.length};
}

export async function observeProcessOrdinaryWorkload(workload: Workload, launch: Launch): Promise<WorkloadObservation> {
  const {root, request, requestPath, requestSha256, reportedRows, largeResult} = workload;
  assert.notEqual(request.facade, 'native');
  if (request.facade.startsWith('python-') && request.profile === 'explicit_large') {
    return {kind: 'capability-unavailable', evidence: {requestedInputRows: request.inputRows, profileSupplied: false,
      reason: 'No admitted Python installation profile was supplied for this explicit large workload'}};
  }
  const {state} = await createOrdinaryParityState(root, 'state');
  const freshPath = join(root, 'fresh.json');
  async function observe(phase: 'fresh' | 'saved', path: string) {
    const argv = [...launch.arguments, phase, state, requestPath, path, ...(phase === 'saved' ? [freshPath] : [])];
    let command: Command;
    let primary: unknown;
    try {command = await runNativeInstallCommand(launch.executable, argv, {cwd: root, env: launch.env, state});}
    catch (error) {
      const original = (error as {commandRecord?: Command}).commandRecord;
      if (!original) throw error;
      command = original;
      primary = error;
    }
    const commandPath = join(root, `${phase}-child.json`);
    const commandBytes = JSON.stringify(command, null, 2) + '\n';
    await writeFile(commandPath, commandBytes, {flag: 'wx', mode: 0o600});
    if (primary !== undefined) throw primary;
    const raw = await readFile(path);
    const receipt = JSON.parse(raw.toString('utf8')) as Receipt;
    assert.equal(receipt.pid, command.pid);
    assert.equal(receipt.mode, phase);
    assert.equal(receipt.firstClose, true);
    assert.equal(receipt.requestSha256, requestSha256);
    if (request.facade === 'node') assert.equal(receipt.observerCatalogSha256, launch.env.ACTQL_S0_NODE_OBSERVER_CATALOG_SHA256);
    if (request.facade.startsWith('python-') && launch.arguments.includes('--workload-observed')) {
      const proof = receipt.proof;
      assert(proof?.kind === 'cpython-installed-operation-observation' && proof.pid === receipt.pid &&
        proof.codeMismatchOrProfileChanged === false &&
        (proof.instrumented === true || proof.instrumented === false && proof.unavailableReason === 'requires_cpython_monitoring'),
      'Invalid Python operation observation');
    }
    assert(command.close && command.closeObservationAcknowledged === true && command.close.scopedStateFd0);
    if (request.id === currentnessSelectOne) {
      const status = receipt.result?.status;
      assert.equal(typeof status === 'object' ? status.status : status, 'succeeded', 'SELECT 1 did not finish successfully');
      assert(receipt.result?.ref !== undefined && receipt.result.ref !== null, 'SELECT 1 has no original Run');
      const rows = request.facade === 'node' ? receipt.result?.named?.map(result => result.rowsFile) :
        receipt.result?.results?.map(result => result.output);
      const expectedPath = request.facade === 'node' ? `${phase}.json.0.rows.jsonl` : `${phase}-result-0.jsonl`;
      assert.deepEqual(rows, [expectedPath], 'SELECT 1 did not deliver exactly one named Result');
      assert.equal(await readFile(join(root, expectedPath), 'utf8'), currentnessSelectOneRow, 'SELECT 1 delivered a different row');
    }
    const identity = {path: basename(path), sha256: sha(raw)};
    const node = request.facade === 'node';
    const observedOperations = node ? launch.env.ACTQL_S0_NODE_OBSERVE === '1' || launch.env.ACTQL_S0_NODE_OBSERVER_CATALOG !== undefined
      : launch.arguments.includes('--workload-observed');
    const clientOperations = observedOperations ? admitOrdinaryClientOperations(receipt, request.id, node) : undefined;
    const capture = receipt.currentness;
    let currentness: CurrentnessProcess | undefined;
    if (capture !== undefined) {
      assert(capture !== null && capture.pid === command.pid, 'Currentness tape belongs to a different child process');
      const {pid, operations, completeCapture, tape} = capture;
      if (clientOperations !== undefined) {
        const expected = clientOperations.phases.map(operation => operation.phase);
        assert(Array.isArray(operations), 'Missing physical Client operation phases');
        assert.deepEqual(operations, completeCapture ? expected : expected.filter(name => operations.includes(name)),
          'Currentness tape does not match the original Client operation phases');
      } else if (request.id === currentnessSelectOne) {
        // The unobserved diagnostic caller uses its original SDK operation labels.
        const expected = phase === 'fresh' ? ['open', 'new-submission', 'start', 'wait', 'result', 'close']
          : request.facade === 'node' ? ['open', 'saved', 'status', 'result', 'close']
            : ['open', 'lookup-original', 'saved', 'status', 'result', 'close'];
        assert(Array.isArray(operations), 'Missing SELECT 1 currentness operations');
        assert.deepEqual(operations, completeCapture ? expected : expected.filter(name => operations.includes(name)),
          'SELECT 1 currentness operations do not cover the original public phase selection');
      }
      currentness = {pid, operations, completeCapture, tape, receipt: {mode: phase, ...identity}};
    }
    const outputs = node ? receipt.result?.named : receipt.result?.results;
    const expectedPath = node ? `${phase}.json.0.rows.jsonl` : `${phase}-result-0.jsonl`;
    const rowPath = node ? receipt.result?.named?.[0]?.rowsFile : receipt.result?.results?.[0]?.output;
    const rowHash = node ? receipt.result?.named?.[0]?.attempt?.hostReleaseReceipt?.delivered_sha256
      : receipt.result?.results?.[0]?.delivery?.hostReleaseReceipt?.delivered_sha256;
    const delivery = outputs?.length === 1 && rowPath === expectedPath && rowHash !== undefined && /^[a-f0-9]{64}$/u.test(rowHash)
      ? {path: join(root, expectedPath), sha256: rowHash} : undefined;
    const comparison = reportedRows === undefined ? undefined : await compareOrdinaryReportedRows(reportedRows, delivery);
    const largeComparison = largeResult === undefined ? undefined : await compareLargeResultFile(largeResult, delivery);
    return {receipt, ...identity, comparison, largeComparison, currentness, clientOperations,
      command: {path: basename(commandPath), sha256: sha(commandBytes)}};
  }
  function observed(evidence: unknown, ...captures: readonly (CurrentnessProcess | undefined)[]): WorkloadObservation {
    const processes = captures.filter(capture => capture !== undefined);
    return processes.length === 0 ? {kind: 'observed', evidence} :
      {kind: 'observed', evidence, currentness: {requestSha256, processes}};
  }
  const fresh = await observe('fresh', freshPath);
  const originalEvidence = {path: fresh.path, sha256: fresh.sha256, pid: fresh.receipt.pid, command: fresh.command,
    ...(fresh.comparison === undefined ? {} : {reportedRows: fresh.comparison}),
    ...(fresh.largeComparison === undefined ? {} : {largeResult: fresh.largeComparison}),
    ...(fresh.clientOperations === undefined ? {} : {clientOperations: fresh.clientOperations})};
  const original = fresh.receipt.result;
  if (request.expectedCheck === 'ordinary-array-refused') {
    assert.equal(original?.ref, undefined, 'Unexpected Run after expected Check refusal');
    if (request.facade.startsWith('python-')) {
      assert.deepEqual(fresh.receipt.operations?.map(operation => operation.name), ['open', 'check', 'close']);
    }
    const checkRefusal = requireOrdinaryCheckRefusal(fresh.receipt.check,
      request.facade === 'node' ? original?.submissionCalls : 0);
    return observed({fresh: originalEvidence, checkRefusal}, fresh.currentness);
  }
  const status = typeof original?.status === 'object' ? original.status.status : original?.status;
  if (status !== 'succeeded') return observed({fresh: originalEvidence}, fresh.currentness);
  assert(original && original.submissionCalls === 1);
  const saved = await observe('saved', join(root, 'saved.json'));
  const reopened = saved.receipt.result;
  assert.notEqual(fresh.receipt.pid, saved.receipt.pid);
  if (request.facade.startsWith('python-') && launch.arguments.includes('--workload-observed')) {
    assert.deepEqual(saved.receipt.proof?.members, fresh.receipt.proof?.members, 'Python operation owners changed across Saved');
  }
  if (reopened) {
    assert.equal(reopened.submissionCalls, 0);
    assert.deepEqual(reopened.ref, original.ref);
  }
  return observed({fresh: originalEvidence, saved: {path: saved.path, sha256: saved.sha256,
    pid: saved.receipt.pid, command: saved.command,
    ...(saved.comparison === undefined ? {} : {reportedRows: saved.comparison}),
    ...(saved.largeComparison === undefined ? {} : {largeResult: saved.largeComparison}),
    ...(saved.clientOperations === undefined ? {} : {clientOperations: saved.clientOperations})}}, fresh.currentness, saved.currentness);
}
