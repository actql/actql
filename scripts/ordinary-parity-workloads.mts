import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {join, relative} from 'node:path';
import {admittedLargeResult, admittedReportedRows, ordinaryParityComparisonCases, readOrdinaryParityCorpus,
  type LargeResultOracle, type OrdinaryParityProfile, type ReportedRowsOracle} from './ordinary-parity-cases.mjs';
import {summarizeCurrentness, type CurrentnessEvent} from './ordinary-currentness-observation.mjs';

const facades = ['node', 'native', 'python-sync', 'python-async'] as const;
export const currentnessSelectOne = 'currentness-select-1';
export const currentnessSelectOneRow = '{"n":1}\n';
type Facade = typeof facades[number];
type CorpusSelection = ReturnType<typeof ordinaryParityComparisonCases>;
type ManifestDigests = Readonly<{node: string; native: string; python: string}>;
type Request = Readonly<{
  id: string; originalId?: number; text: string; format: 'aql-text' | 'sql'; sqlSha256: string; corpusSha256?: string;
  profile: OrdinaryParityProfile; facade: Facade; source: string; packageManifestSha256: string;
  outputKind: 'content' | 'result'; inputRows?: number;
  expectedCheck?: 'ordinary-array-refused';
}>;
export type Workload = Readonly<{root: string; requestPath: string; requestSha256: string; request: Request;
  reportedRows?: ReportedRowsOracle; largeResult?: LargeResultOracle}>;
export type CurrentnessProcess = Readonly<{
  pid: number; operations: readonly string[]; completeCapture: boolean; tape: readonly CurrentnessEvent[];
  receipt?: Readonly<{mode: 'fresh' | 'saved'; path: string; sha256: string}>;
}>;
type CurrentnessCapture = Readonly<{requestSha256: string; processes: readonly CurrentnessProcess[]}>;
export type WorkloadObservation = Readonly<{kind: 'observed'; evidence: unknown; currentness?: CurrentnessCapture}>
  | Readonly<{kind: 'capability-unavailable'; evidence: unknown}>;
type RetainedCurrentness = Readonly<{path: string; sha256: string; processes: number}>;
type RetainedObservation = Readonly<{kind: 'observed' | 'capability-unavailable'; evidence: unknown;
  currentness?: RetainedCurrentness}>;
type Observe = (workload: Workload) => Promise<WorkloadObservation>;

export function requireOrdinaryCheckRefusal(check: unknown, submissionCalls: unknown) {
  const completed = check as {outcome?: unknown; report?: {runnable?: {verdict?: unknown}; reasons?: unknown}};
  assert.equal(submissionCalls, 0, 'Ordinary ARRAY must not reach Submission');
  assert(completed?.outcome === 'completed' && completed.report?.runnable?.verdict === 'no',
    'Expected public Check refusal for ordinary ARRAY operands');
  const reasons = completed.report.reasons;
  assert(Array.isArray(reasons) && reasons.length > 0, 'Missing original public Check refusal reasons');
  const reasonCodes = reasons.map(reason => {
    assert(reason && typeof reason.code === 'string' && reason.code.length > 0);
    return reason.code as string;
  });
  assert.deepEqual(reasonCodes, ['program_invalid'], 'Changed public Check refusal reason for ordinary ARRAY');
  // Public Check can redact the underlying Common Expression(TypeMismatch).
  return {verdict: 'no', reasonCodes, submissionCalls: 0, innerMismatch: null} as const;
}

async function retain(path: string, value: unknown) {
  const bytes = JSON.stringify(value, null, 2) + '\n';
  await writeFile(path, bytes, {flag: 'wx', mode: 0o600});
  return createHash('sha256').update(bytes).digest('hex');
}

async function retainCurrentness(scope: string, requestSha256: string, capture: CurrentnessCapture) {
  assert(capture.requestSha256 === requestSha256, 'Currentness capture belongs to a different workload');
  const pids = new Set<number>();
  assert(capture.processes.length > 0, 'Currentness capture has no original process');
  const processes = capture.processes.map(process => {
    assert(Number.isSafeInteger(process.pid) && process.pid > 0 && !pids.has(process.pid),
      'Missing or reused currentness process identity');
    pids.add(process.pid);
    return {...process, counts: summarizeCurrentness(process.operations, process.completeCapture, process.tape)};
  });
  const path = 'currentness.json';
  const sha256 = await retain(join(scope, path), {kind: 'ordinary-workload-currentness', requestSha256, processes});
  return {path, sha256, processes: processes.length};
}

function verifyWorkloadSource(source: string, manifests: ManifestDigests) {
  assert.match(source, /^[a-f0-9]{40}$/u, 'Invalid ordinary workload source');
  for (const digest of Object.values(manifests)) assert.match(digest, /^[a-f0-9]{64}$/u, 'Invalid package manifest digest');
}

function packageManifest(facade: Facade, manifests: ManifestDigests) {
  return facade === 'node' ? manifests.node : facade === 'native' ? manifests.native : manifests.python;
}

export function ordinaryWorkloadRequests(corpus: CorpusSelection, source: string, manifests: ManifestDigests,
  selectedCase?: string) {
  verifyWorkloadSource(source, manifests);
  const selected = selectedCase === undefined ? corpus.cases : corpus.cases.filter(item => item.id === selectedCase);
  assert(selected.length, 'Unknown original workload case');
  const requests: Request[] = [];
  for (const item of selected) {
    const expectedCheck = item.id === 'compat-23' ? 'ordinary-array-refused' : undefined;
    if (expectedCheck !== undefined) {
      assert.equal(item.input.sha256, 'd763ca3cb55a128d6e119705040b3a76d822662e88720fd38c63948f3625d016',
        'Original vector-scalar ARRAY query changed');
    }
    for (const profile of item.profiles) {
      if (profile === 'explicit_large') assert(Number.isSafeInteger(item.oracle.inputRows) && item.oracle.inputRows! > 0,
        'Missing original workload input extent for explicit large profile');
      for (const facade of facades) {
        requests.push({id: item.id, originalId: item.originalId, text: item.input.text, format: item.input.format,
          sqlSha256: item.input.sha256, corpusSha256: corpus.corpusSha256, profile, facade, source,
          packageManifestSha256: packageManifest(facade, manifests),
          outputKind: item.id === 'compat-72' || item.id === 'compat-73' ? 'content' : 'result',
          ...(expectedCheck === undefined ? {} : {expectedCheck}),
          ...(item.oracle.inputRows === undefined ? {} : {inputRows: item.oracle.inputRows})});
      }
    }
  }
  return requests;
}

function currentnessRequests(source: string, manifests: ManifestDigests): readonly Request[] {
  verifyWorkloadSource(source, manifests);
  const text = 'SELECT 1 AS n';
  const sqlSha256 = createHash('sha256').update(text).digest('hex');
  return facades.map(facade => ({id: currentnessSelectOne, text, format: 'sql', sqlSha256, profile: 'default',
    facade, source, packageManifestSha256: packageManifest(facade, manifests), outputKind: 'result'}));
}

export async function ordinaryWorkloadPlan(source: string, manifests: ManifestDigests, selectedCase?: string) {
  const corpus = selectedCase === currentnessSelectOne ? undefined :
    ordinaryParityComparisonCases(await readOrdinaryParityCorpus());
  const requests = corpus === undefined ? currentnessRequests(source, manifests) :
    ordinaryWorkloadRequests(corpus, source, manifests, selectedCase);
  return {corpus, requests};
}

export async function observeOrdinaryWorkloads(root: string, source: string, manifests: ManifestDigests,
  observers: Readonly<Record<Facade, Observe>>, selectedCase?: string) {
  const {corpus, requests} = await ordinaryWorkloadPlan(source, manifests, selectedCase);
  const largeResults = new Map<number, LargeResultOracle | undefined>();
  const records = [];
  for (const request of requests) {
    const scope = join(root, request.id, request.profile, request.facade);
    await mkdir(scope, {recursive: true, mode: 0o700});
    const requestPath = join(scope, 'request.json');
    const requestSha256 = await retain(requestPath, request);
    let outcome: RetainedObservation | {kind: 'harness-failure'; error: {name: string; message: string};
      retainedPublicEvidence?: unknown; rejectedCurrentness?: {path: string; sha256: string}};
    let pendingCurrentness: {evidence: unknown; capture: CurrentnessCapture} | undefined;
    try {
      const original = request.originalId === undefined ? undefined : corpus?.cases[request.originalId - 1];
      const reportedRows = original === undefined || request.expectedCheck !== undefined
        ? undefined : admittedReportedRows(original.oracle);
      const id = original?.originalId;
      if (id !== undefined && original && !largeResults.has(id)) largeResults.set(id, admittedLargeResult(original.oracle));
      const largeResult = id === undefined ? undefined : largeResults.get(id);
      const observed = await observers[request.facade]({root: scope, requestPath, requestSha256, request,
        ...(reportedRows === undefined ? {} : {reportedRows}),
        ...(largeResult === undefined ? {} : {largeResult})});
      assert(observed.kind === 'observed' || observed.kind === 'capability-unavailable', 'Invalid workload observation');
      const {kind, evidence} = observed;
      if (kind === 'observed' && observed.currentness !== undefined) {
        pendingCurrentness = {evidence, capture: observed.currentness};
        const currentness = await retainCurrentness(scope, requestSha256, observed.currentness);
        outcome = {kind, evidence, currentness};
      } else outcome = {kind, evidence};
    } catch (error) {
      outcome = {kind: 'harness-failure', error: {name: error instanceof Error ? error.name : 'Error',
        message: error instanceof Error ? error.message : String(error)}};
      if (pendingCurrentness !== undefined) {
        const path = 'rejected-currentness.json';
        const sha256 = await retain(join(scope, path), {
          kind: 'ordinary-workload-currentness-refused',
          requestSha256,
          capture: pendingCurrentness.capture,
        });
        outcome.retainedPublicEvidence = pendingCurrentness.evidence;
        outcome.rejectedCurrentness = {path, sha256};
      }
    }
    const reportPath = join(scope, 'observation.json');
    const reportSha256 = await retain(reportPath, {requestSha256, ...outcome});
    records.push({id: request.id, profile: request.profile, facade: request.facade, requestSha256,
      kind: outcome.kind, path: relative(root, reportPath), sha256: reportSha256});
  }
  return {source, manifests, corpusSha256: corpus?.corpusSha256 ?? null, selectedCase: selectedCase ?? null,
    scheduledInvocations: requests.length, records};
}
