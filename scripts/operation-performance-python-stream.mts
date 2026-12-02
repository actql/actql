import {createHash} from 'node:crypto';
import {isAbsolute, join} from 'node:path';
import {isDeepStrictEqual} from 'node:util';
import {pythonRunReference} from './operation-performance-python-boundaries.mjs';
import type {RunReference} from './operation-performance-python-boundaries.mjs';
import {digest, integer, nonempty, outcome, requireValue} from './operation-performance-sample-summary.mjs';

type RuntimeIdentity = {moduleSha256?: unknown; imageSha256?: unknown};
type InterpreterIdentity = {python?: unknown; pythonExecutableSha256?: unknown};
type Environment = InterpreterIdentity & {platform?: unknown; architecture?: unknown};
type Stage = {sourceSha: string; python: {manifestSha256: string; interpreter?: string;
  interpreterIdentity?: InterpreterIdentity; runtime?: RuntimeIdentity}};
type Attempt = {sourceSha: unknown; cohortSha256: unknown; operation: unknown; interpreter: unknown;
  environment?: Environment};
type Identity = {source: unknown; phase: unknown; operation: unknown; scope: unknown;
  module: unknown; image: unknown; sizes: unknown; pid: unknown};
type Observation = Attempt & {process?: Identity};
type Wait = {code: unknown; pid: unknown; executable: unknown; cwd: string;
  args: unknown; stdout: unknown; stderr: unknown};
type Segment = {physicalBytes?: unknown; wireBytes: number; eof?: unknown; inputBlocks?: unknown; outputBlocks?: unknown};
type Event = {phase?: unknown; bytes?: unknown; query?: unknown; originalRun?: unknown; rows?: unknown;
  firstClose?: unknown; completionMarkers?: unknown; deliveredSha256?: unknown; physicalSha256?: unknown;
  physicalBytes?: unknown; attemptId?: unknown; chunkBytes?: unknown; segments?: readonly Segment[];
  hostImports?: unknown; scalarBufferExports?: unknown; transportObserver?: unknown; transportOverflow?: unknown;
  delivery?: {kind?: unknown; record?: {state?: unknown}; attempt?: {attempt_id?: unknown};
    hostReleaseReceipt?: {run_definition_cid?: unknown; delivered_byte_count?: unknown; delivered_sha256?: unknown}}};
const fields = ['attempt', 'observation', 'stdout', 'stderr', 'wait'] as const;
const sizes = [1024, 16384, 262144] as const;
const transportMissing = 'original public Saved stream host and scalar call counters';
const scalarImports = ['input_byte', 'journal_byte', 'journal_query_byte', 'publisher_byte'] as const;
type OriginalFiles = Partial<Record<typeof fields[number], Buffer>>;

const hash = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');

export function matchesPythonWheelRuntime(runtime: RuntimeIdentity | null | undefined, module: unknown, image: unknown) {
  return runtime != null && digest(runtime.moduleSha256) && digest(runtime.imageSha256) &&
    runtime.moduleSha256 === module && runtime.imageSha256 === image;
}

export function assessPythonSavedStream(stage: Stage, platform: readonly [string, string],
  report: {environment?: unknown} | undefined, original: OriginalFiles = {}) {
  const artifacts = Object.fromEntries(fields.flatMap(name => {
    const bytes = original[name];
    return bytes === undefined ? [] : [[name, hash(bytes)]];
  }));
  const missing = fields.filter(name => original[name] === undefined)
    .map(name => `original Saved stream ${name}`);
  const interpreter = stage.python.interpreterIdentity;
  if (!interpreter) missing.push('original installed Python interpreter identity');
  const unobservedTransport = outcome([], [transportMissing]);
  if (!interpreter || !original.attempt || !original.stdout)
    return outcome([], missing, {artifacts, transport: unobservedTransport});

  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  const attempt = JSON.parse(decoder.decode(original.attempt)) as Attempt;
  const {environment} = attempt;
  const [system, machine] = platform;
  requireValue(attempt.sourceSha === stage.sourceSha && attempt.cohortSha256 === stage.python.manifestSha256 &&
    attempt.operation === 'warm-result' && environment?.platform === system && environment.architecture === machine &&
    environment.python === interpreter.python && environment.pythonExecutableSha256 === interpreter.pythonExecutableSha256 &&
    (!report || isDeepStrictEqual(environment, report.environment)) && nonempty(stage.python.interpreter) &&
    attempt.interpreter === stage.python.interpreter, 'Foreign public Saved stream installation');

  // A stopped child can leave one unterminated line in the retained file.
  // Only completed records describe progress. A successful wait must name all bytes.
  const end = original.stdout.lastIndexOf(10);
  const lines = end === -1 ? [] : decoder.decode(original.stdout.subarray(0, end)).split('\n');
  const complete = missing.length === 0;
  if (complete) requireValue(end >= 0 && end === original.stdout.length - 1, 'Incomplete original public Saved stream events');
  const identity = lines.length ? JSON.parse(lines[0]!) as Identity : undefined;
  if (!identity && !complete && !original.wait && !original.observation)
    return outcome([], missing, {artifacts, transport: unobservedTransport});
  requireValue(identity?.phase === 'installed' && identity.operation === attempt.operation &&
    identity.scope === 'public-saved-jsonl-stream' && integer(identity.pid) && identity.pid > 0 &&
    identity.source === stage.sourceSha && matchesPythonWheelRuntime(stage.python.runtime, identity.module, identity.image) &&
    isDeepStrictEqual(identity.sizes, sizes), 'Foreign public Saved stream observation');
  if (original.observation) {
    const observation = JSON.parse(decoder.decode(original.observation)) as Observation;
    requireValue(isDeepStrictEqual(observation, {...attempt, process: identity}), 'Foreign public Saved stream observation');
  }
  if (original.wait && original.stderr) {
    const wait = JSON.parse(decoder.decode(original.wait)) as Wait;
    requireValue(typeof wait.code === 'number' && Number.isSafeInteger(wait.code) && (!complete || wait.code === 0) &&
      wait.pid === identity.pid && wait.executable === stage.python.interpreter &&
      isAbsolute(wait.cwd ?? '') && wait.cwd.endsWith('/diagnostic-public-saved-stream') &&
      wait.stdout === decoder.decode(original.stdout) && wait.stderr === decoder.decode(original.stderr) && Array.isArray(wait.args) &&
      wait.args[0] === '-I' && wait.args[1] === '-B' && typeof wait.args[2] === 'string' && isAbsolute(wait.args[2]) &&
      wait.args[2].endsWith('/scripts/fixtures/python-local-saved-continuation.py') &&
      isDeepStrictEqual(wait.args.slice(3), [join(wait.cwd, 'state'), '--observe-public-stream', stage.sourceSha]),
    'Foreign original public Saved stream process');
  }
  const events = lines.slice(1).map(line => {
    const event: unknown = JSON.parse(line);
    requireValue(event && typeof event === 'object' && !Array.isArray(event), 'Invalid original public Saved stream event');
    return event as Event;
  });
  requireValue(events.length <= sizes.length * 3 && (!complete || events.length === sizes.length * 3),
    'Incomplete original public Saved stream events');
  const rows = sizes.flatMap((bytes, index) => {
    const [seed, saved, closed] = events.slice(index * 3, index * 3 + 3);
    if (!seed) return [];
    const value = 'x'.repeat(bytes - Buffer.byteLength('{"s":""}\n'));
    requireValue(seed.phase === 'seed' && seed.bytes === bytes && seed.query === `SELECT REPEAT('x', ${value.length}) AS s`,
      'Invalid original public Saved stream result or close');
    if (!saved) return [];
    requireValue(saved.phase === 'saved' && saved.bytes === bytes && pythonRunReference(saved.originalRun),
      'Invalid original public Saved stream result or close');
    if (!closed) return [];
    return [checkClosedStream(bytes, value, saved.originalRun, closed)];
  });
  const measures = rows.flatMap(row => row.transfer === undefined ? [] : [row.transfer]);
  const transport = outcome(measures.flatMap(value => value.failures),
    complete && measures.length === sizes.length ? [] : [transportMissing]);
  if (complete) return outcome([], [], {artifacts, rows, transport});

  const last = events.at(-1);
  return outcome([], missing, {artifacts, transport, progress: {processPid: identity.pid,
    completed: rows, ...(last ? {lastReportedPhase: {phase: last.phase, bytes: last.bytes}} : {})}});
}

function checkClosedStream(bytes: number, value: string, originalRun: RunReference, row: Event) {
  const object = JSON.stringify({s: value});
  const delivered = hash(object + '\n'), physical = hash('[' + object + ']');
  requireValue(row.phase === 'closed' && row.bytes === bytes &&
    isDeepStrictEqual(originalRun, row.originalRun) && row.rows === 1 && row.firstClose === true &&
    row.completionMarkers === 1 && row.deliveredSha256 === delivered &&
    row.physicalSha256 === physical && row.physicalBytes === bytes + 1, 'Invalid original public Saved stream result or close');
  const delivery = row.delivery;
  const proof = delivery?.hostReleaseReceipt;
  requireValue(nonempty(row.attemptId) && delivery?.kind === 'found' && delivery.record?.state === 'succeeded' &&
    delivery.attempt?.attempt_id === row.attemptId && proof?.run_definition_cid === originalRun.runDefinitionCid &&
    proof.delivered_byte_count === bytes && proof.delivered_sha256 === delivered, 'Foreign original public Saved stream receipt');
  const {chunkBytes, physicalBytes, segments} = row;
  requireValue(integer(chunkBytes) && chunkBytes >= 16384 && chunkBytes <= 65536 && Array.isArray(segments) &&
    segments.length === Math.ceil(physicalBytes / chunkBytes) && segments.every((segment: Segment, part: number) =>
      segment.physicalBytes === Math.min(chunkBytes, physicalBytes - part * chunkBytes) && integer(segment.wireBytes) &&
      segment.eof === (part === segments.length - 1)) && segments.reduce((total: number, segment: Segment) =>
      total + segment.wireBytes, 0) === bytes, 'Invalid original public Saved stream transfer');
  const transfer = checkStreamCalls(row, segments, bytes);
  return {bytes, physicalBytes, chunkBytes, chunks: segments.length, originalRun,
    attemptId: row.attemptId, deliveredSha256: delivered, firstClose: true, transfer};
}

function checkedCounts(value: unknown): value is Record<string, number> {
  return value !== null && typeof value === 'object' && !Array.isArray(value) &&
    Object.entries(value).every(([key, count]) => /^[a-z][a-z0-9_]{0,63}$/u.test(key) && integer(count));
}

function matchesBulkBlocks(bytes: number, observed: unknown) {
  const fixed = 16384;
  return isDeepStrictEqual(observed, Array.from({length: Math.ceil(bytes / fixed)}, (_, index) => {
    const offset = index * fixed, length = Math.min(bytes - offset, fixed);
    return [offset, length, length];
  }));
}

function checkStreamCalls(row: Event, segments: readonly Segment[], bytes: number) {
  const {hostImports, scalarBufferExports, transportObserver, transportOverflow} = row;
  if (hostImports === undefined && scalarBufferExports === undefined && transportObserver === undefined && transportOverflow === undefined &&
      !segments.some(segment => segment.inputBlocks !== undefined || segment.outputBlocks !== undefined)) return undefined;
  requireValue(transportObserver === 'cpython-local-code-monitor' &&
    checkedCounts(hostImports) && checkedCounts(scalarBufferExports) &&
    isDeepStrictEqual(Object.keys(scalarBufferExports).sort(), ['fill', 'read_packed']) &&
    typeof transportOverflow === 'boolean', 'Invalid original public Saved stream ABI counters');
  const totalCalls = Object.values(hostImports).reduce((total, count) => total + count, 0);
  const scalarCalls = scalarImports.reduce((total, name) => total + (hostImports[name] ?? 0), 0) +
    Object.values(scalarBufferExports).reduce((total, count) => total + count, 0);
  const bulkCalls = segments.reduce((count, segment) => count + Math.ceil(Number(segment.physicalBytes) / 16384), 0);
  const failures = [];
  if (transportOverflow) failures.push(`${bytes}: original stream ABI trace overflowed`);
  if (!Number.isSafeInteger(totalCalls) || !Number.isSafeInteger(scalarCalls) || (hostImports.input_copy ?? 0) < bulkCalls ||
      !segments.every(segment => matchesBulkBlocks(Number(segment.physicalBytes), segment.inputBlocks) &&
        matchesBulkBlocks(segment.wireBytes, segment.outputBlocks)))
    failures.push(`${bytes}: original stream lacks the exact bounded bulk transfers`);
  if (scalarCalls !== 0) failures.push(`${bytes}: original stream made scalar byte transfers`);
  return {hostImports, scalarBufferExports, totalCalls, scalarCalls, failures};
}
