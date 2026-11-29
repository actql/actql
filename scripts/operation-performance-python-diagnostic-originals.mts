import {createHash} from 'node:crypto';
import {isAbsolute, join} from 'node:path';
import {isDeepStrictEqual} from 'node:util';
import {pythonBoundaryDiagnostics} from './operation-performance-python-input.mjs';
import {matchesPythonWheelRuntime} from './operation-performance-python-stream.mjs';
import type {assessPythonSavedStream} from './operation-performance-python-stream.mjs';
import {integer, nonempty, outcome, requireValue} from './operation-performance-sample-summary.mjs';
import {assessChunks} from './operation-performance-work.mjs';

type Stage = Parameters<typeof assessPythonSavedStream>[0];
type ProcessFiles = {stdout?: Buffer; stderr?: Buffer; wait?: Buffer};
type JournalFiles = ProcessFiles & {observation?: Buffer};
type Wait = {code?: unknown; pid?: unknown; cwd?: unknown; executable?: unknown; args?: unknown;
  stdout?: unknown; stderr?: unknown};
type JournalObservation = {sourceSha?: unknown; cohortSha256?: unknown; observed?: unknown;
  environment?: {platform?: unknown; architecture?: unknown; python?: unknown; pythonExecutableSha256?: unknown}};
type JournalProcess = {source?: unknown; module?: unknown; image?: unknown; pid?: unknown; scope?: unknown;
  sqliteClosed?: unknown; rows?: readonly JournalRow[]};
type JournalRow = {bytes?: unknown; bodySha256?: unknown; bodyBlocks?: readonly unknown[];
  keyBlocks: readonly unknown[]; imports: readonly (readonly unknown[])[]; scalarCalls?: readonly unknown[]};

const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');

export function verifyPythonBoundaryOriginals(stage: Stage, operation: keyof typeof pythonBoundaryDiagnostics,
  observed: {pid?: unknown}, original?: ProcessFiles | null) {
  const names = ['stdout', 'stderr', 'wait'] as const;
  const {stdout: originalStdout, stderr: originalStderr, wait: originalWait} = original ?? {};
  if (originalStdout === undefined || originalStderr === undefined || originalWait === undefined) {
    return outcome([], names.filter(name => original?.[name] === undefined)
      .map(name => `original Python ${operation} diagnostic ${name}`));
  }
  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  const wait = JSON.parse(decoder.decode(originalWait)) as Wait | null;
  const stdout = decoder.decode(originalStdout), stderr = decoder.decode(originalStderr);
  const {name, fixture, selection} = pythonBoundaryDiagnostics[operation];
  requireValue(wait && wait.code === 0 && wait.pid === observed.pid && typeof wait.cwd === 'string' && isAbsolute(wait.cwd) &&
    wait.cwd.endsWith('/diagnostic-' + name) && nonempty(stage.python.interpreter) &&
    wait.executable === stage.python.interpreter && Array.isArray(wait.args) &&
    wait.args[0] === '-I' && wait.args[1] === '-B' && typeof wait.args[2] === 'string' &&
    isAbsolute(wait.args[2]) && wait.args[2].endsWith('/scripts/fixtures/' + fixture) &&
    isDeepStrictEqual(wait.args.slice(3), selection(join(wait.cwd, 'state'), stage.sourceSha)) &&
    wait.stdout === stdout && wait.stderr === stderr && stdout.endsWith('\n') &&
    isDeepStrictEqual(JSON.parse(stdout), observed), `Foreign original Python ${operation} diagnostic process`);
  return outcome([], [], {files: {stdout: hash(originalStdout), stderr: hash(originalStderr), wait: hash(originalWait)}});
}

export function assessPythonJournalRowTransport(stage: Stage, platform: readonly [string, string],
  report: {environment?: unknown} | undefined, original?: JournalFiles | null) {
  if (!original || !Object.values(original).some(Boolean)) return undefined;
  const artifacts = Object.fromEntries(Object.entries(original).map(([name, bytes]) => bytes && [name, hash(bytes)])
    .filter(entry => entry !== undefined));
  const names = ['observation', 'stdout', 'stderr', 'wait'] as const;
  const {observation: originalObservation, stdout: originalStdout, stderr: originalStderr, wait: originalWait} = original;
  const interpreter = stage.python.interpreterIdentity;
  if (!interpreter || !originalObservation || !originalStdout || !originalStderr || !originalWait) {
    const missing: string[] = names.filter(name => !original[name]);
    if (!interpreter) missing.push('original installed Python interpreter identity');
    return outcome([], missing, {artifacts});
  }
  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  const observation = JSON.parse(decoder.decode(originalObservation)) as JournalObservation;
  const stdout = decoder.decode(originalStdout), stderr = decoder.decode(originalStderr);
  const wait = JSON.parse(decoder.decode(originalWait)) as Wait | null;
  const observed = JSON.parse(stdout) as JournalProcess;
  const environment = observation.environment;
  const [system, machine] = platform;
  requireValue(observation.sourceSha === stage.sourceSha && observation.cohortSha256 === stage.python.manifestSha256 &&
    environment?.platform === system && environment.architecture === machine &&
    environment.python === interpreter.python && environment.pythonExecutableSha256 === interpreter.pythonExecutableSha256 &&
    (!report || isDeepStrictEqual(environment, report.environment)) && isDeepStrictEqual(observation.observed, observed) &&
    observed.source === stage.sourceSha && matchesPythonWheelRuntime(stage.python.runtime, observed.module, observed.image),
  'Foreign installed Python journal transport observation');
  requireValue(wait?.code === 0 && integer(observed.pid) && observed.pid > 0 && wait.pid === observed.pid &&
    nonempty(stage.python.interpreter) && wait.executable === stage.python.interpreter &&
    typeof wait.cwd === 'string' && isAbsolute(wait.cwd) && wait.cwd.endsWith('/diagnostic-journal-row-transport') &&
    wait.stdout === stdout && wait.stderr === stderr && stdout.endsWith('\n') && Array.isArray(wait.args) &&
    wait.args[0] === '-I' && wait.args[1] === '-B' && typeof wait.args[2] === 'string' && isAbsolute(wait.args[2]) &&
    wait.args[2].endsWith('/packages/python-sdk/tests/test_local_journal_row_transport.py') &&
    isDeepStrictEqual(wait.args.slice(3), ['--installed-diagnostic', stage.sourceSha]) &&
    observed.scope === 'installed-journal-row-transport-component' && observed.sqliteClosed === true &&
    Array.isArray(observed.rows), 'Foreign original Python journal transport process');
  const rows = observed.rows.map((row: JournalRow) => {
    const {bytes, bodySha256, bodyBlocks, keyBlocks, imports, scalarCalls} = row;
    requireValue(typeof bytes === 'number' && [1024, 16384, 262144].includes(bytes) && Array.isArray(bodyBlocks) && Array.isArray(scalarCalls) &&
      isDeepStrictEqual(keyBlocks, [[0, 3]]) && isDeepStrictEqual(imports, [
        ['_journal_current', 0], ['_journal_query_header', 0], ['_journal_copy_row', 0], ['_journal_current', 0],
      ]), 'Invalid original Python journal transport calls');
    const pattern = Buffer.from(Array.from({length: 256}, (_, index) => index));
    const expected = Buffer.alloc(bytes).fill(pattern);
    const chunkBytes = 16384;
    requireValue(bodySha256 === hash(expected) &&
      bodyBlocks.every((block, index) => isDeepStrictEqual(block, [index * chunkBytes, Math.min(chunkBytes, bytes - index * chunkBytes)])),
    'Invalid original Python journal transport bytes');
    return {bytes, chunkBytes, chunks: bodyBlocks.length, rows: keyBlocks.length,
      boundaries: imports.filter(([name]) => name === '_journal_current').length,
      hostCalls: imports.length, scalarByteCalls: scalarCalls.length, complete: true, overflow: false};
  });
  return {...assessChunks(rows), artifacts, scope: observed.scope, ordinaryRouteEligible: false};
}
