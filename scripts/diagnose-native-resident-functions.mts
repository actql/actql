// Failure-only, fresh-state diagnostic. This does not replace the failed
// Native case, its 60-second assertions, or the preparation's original checks.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import type {SpawnSyncOptions} from 'node:child_process';
import {createHash} from 'node:crypto';
import {linkSync, mkdirSync, mkdtempSync, readFileSync, unlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {runLocalCheck} from './local-checks-guard.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const sourceUrl = new URL('./test-native-resident-site.mjs', import.meta.url).href;
const sourceSha = '94024d12359295efbc927b77666304ed5d13f05fa6bf3482f557cfeb39169f63';
const conditions = new Set(['debugger-unavailable', 'permission-denied',
  'debugger-platform-unsupported', 'trace-unavailable', 'registers-unavailable',
  'no-stack', 'stage-not-observed', 'report-unavailable']);

type Original = {python: string; wrapper: string; report: string};
type CaseResult = {status?: number | null; signal?: string | null; error?: Partial<NodeJS.ErrnoException>};
type Launcher = (command: string, args: readonly string[], options: SpawnSyncOptions) => CaseResult;

export function rewriteResidentControlSpawn(source: string, {python, wrapper, report}: Original) {
  assert.equal(createHash('sha256').update(source).digest('hex'), sourceSha,
    'Native diagnostic Source hash differs');
  const original = "const child = spawn(executable, ['run', ...configured,";
  assert.equal(source.split(original).length, 2, 'Native diagnostic spawn differs');
  return source.replace(original, `const child = spawn(${JSON.stringify(python)}, ` +
    `[${JSON.stringify(wrapper)}, ${JSON.stringify(report)}, executable, 'run', ...configured,`);
}

export function functionDiagnosticSummary(result: CaseResult, report: unknown) {
  const selected = report && typeof report === 'object' ? report as Record<string, unknown> : {};
  const functions = Array.isArray(selected.functions) ? selected.functions
    .filter((name: unknown): name is string => typeof name === 'string' && /^[A-Za-z_][A-Za-z_0-9:.$~]{0,179}$/u.test(name))
    .slice(0, 64) : [];
  return {version: 1, diagnosticOnly: true,
    sampleTarget: selected.sampleTarget === 'holder-descendant'
      ? 'holder-descendant' : 'unrecorded',
    caseExit: typeof result.status === 'number' && Number.isInteger(result.status) ? result.status : null,
    caseSignal: typeof result.signal === 'string' &&
      ['SIGTERM', 'SIGKILL', 'SIGABRT', 'SIGSEGV', 'SIGINT'].includes(result.signal) ? result.signal : null,
    timedOut: result.error?.code === 'ETIMEDOUT',
    consumerExecutorEntered: selected.consumerExecutorEntered === true,
    sampleRequested: selected.sampleRequested === true,
    functions,
    conditions: Array.isArray(selected.conditions) ? [...new Set(selected.conditions
      .filter((value: unknown): value is string => typeof value === 'string' && conditions.has(value)))] : ['report-unavailable']};
}

export function runFunctionDiagnosticCase(report: string,
  {execute = spawnSync, env = process.env}: {execute?: Launcher; env?: NodeJS.ProcessEnv} = {}): CaseResult {
  assert(env.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION && env.ACTQL_TEST_NATIVE_HTTP_COMPONENT_RECEIPT,
    'Same-job Native preparation is required; there is no producer fallback');
  const data = {sourceUrl, python: '/usr/bin/python3',
    wrapper: fileURLToPath(new URL('./fixtures/native-resident-function-debugger.py', import.meta.url)), report};
  const registration = `import {register} from 'node:module';register(${JSON.stringify(
    new URL('./fixtures/native-resident-function-loader.mjs', import.meta.url).href)},` +
    `{data:${JSON.stringify(data)}});`;
  // GDB chatter and the original fixture's private errors never enter CI logs
  // or the uploaded JSON. The wrapper still forwards target stdout to its
  // original caller, so the Coordinator protocol is not replaced by a mock.
  return execute(process.execPath, ['--import', 'data:text/javascript,' + encodeURIComponent(registration),
    fileURLToPath(sourceUrl), '--effect-computation-only'], {
    cwd: root, env, stdio: 'ignore', timeout: 285000, killSignal: 'SIGTERM'});
}

function readReport<Value>(path: string): Value | undefined {
  try {
    const wire = readFileSync(path);
    assert(wire.length <= 65536);
    return JSON.parse(wire.toString('utf8'));
  } catch { /* Closed unavailable metadata; never forward raw exceptions. */ }
}

export function publishFunctionDiagnostic(output: string, report: string, supervisorExit: number) {
  const result: CaseResult = readReport<CaseResult>(report + '.case') ?? {status: null};
  if (supervisorExit === 124) result.error = {code: 'ETIMEDOUT'};
  const summary = {...functionDiagnosticSummary(result, readReport(report)), supervisorExit};
  mkdirSync(dirname(output), {recursive: true});
  const temporary = output + '.tmp';
  writeFileSync(temporary, JSON.stringify(summary, null, 2) + '\n', {flag: 'wx', mode: 0o600});
  // Publish a complete file without overwriting a previous diagnostic.
  linkSync(temporary, output);
  unlinkSync(temporary);
  return summary;
}

function executeChild(report: string) {
  let result: CaseResult;
  try { result = runFunctionDiagnosticCase(report); }
  catch { result = {status: 1}; }
  // The outer parent owns final publication. If this child is killed, the
  // already published Python snapshot still survives; caseExit stays unknown.
  writeFileSync(report + '.case', JSON.stringify({status: result.status ?? null,
    signal: result.signal ?? null, error: result.error?.code === 'ETIMEDOUT'
      ? {code: 'ETIMEDOUT'} : undefined}), {flag: 'wx', mode: 0o600});
  return result.error?.code === 'ETIMEDOUT' ? 124 : result.status ?? 1;
}

async function main() {
  assert.equal(process.platform, 'linux');
  assert.equal(process.arch, 'x64');
  assert(['--output', '--child'].includes(process.argv[2]) && process.argv.length === 4);
  const output = resolve(process.argv[3]);
  if (process.argv[2] === '--child') return executeChild(output);
  const report = join(mkdtempSync(join(tmpdir(), 'actql-native-functions-')), 'control.json');
  // Include cleanup in the finite 300-second diagnostic envelope. The real
  // fixture retains its existing watchdog and every original assertion.
  let code = 1;
  try {
    code = await runLocalCheck({root, heavy: false, timeoutSeconds: 295, graceSeconds: 5,
      steps: [{name: 'Failure-only Native consumer function availability', command: process.execPath,
        args: [fileURLToPath(import.meta.url), '--child', report]}]});
  } finally {
    publishFunctionDiagnostic(output, report, code);
  }
  return code;
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main().then(code => { process.exitCode = code; }).catch(() => {
    console.error('NativeFunctionDiagnosticUnavailable'); process.exitCode = 1;
  });
}
