// Nonzero-execution checks for the supported focused wrappers. See development.md.
import {spawnSync} from 'node:child_process';
import {realpathSync} from 'node:fs';
import {constants} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createCommandEvidence, redactCommandEvidence, redactCommandArguments} from './packed-query-evidence.mjs';

import type {SpawnSyncOptions} from 'node:child_process';

type CountField = 'tests' | 'passed' | 'failed' | 'cancelled' | 'skipped' | 'todo';
interface Counts {tests: number; passed: number; failed: number; cancelled: number | null; skipped: number | null; todo: number | null}
interface ProcessResult {
  stdout?: string | null; stderr?: string | null; status: number | null;
  signal?: NodeJS.Signals | null; error?: unknown;
}
interface ParsedExecution {counts: Counts; groups: Counts[]; success: boolean}
interface ExecutionResult {status: number; counts: Counts | null; diagnostic: string}
type FocusedOptions = Omit<SpawnSyncOptions, 'encoding' | 'stdio' | 'cwd'> & {
  cwd?: string; evidenceScratch?: string; expectedTests?: number; requireAllPassed?: boolean;
};
// JSON summaries are still admitted by the original complete field/count checks.
interface UncheckedSummary {success?: boolean; counts?: Counts; file?: unknown}

// This module has no command runner. Reject direct invocation so a mistaken
// verification command cannot report success without executing any tests.
let directInvocation = false;
const evaluating = process.execArgv.some(arg => /^(?:-e|-p|--eval|--print)(?:=|$)/u.test(arg));
if (process.argv[1] && !evaluating) {
  try { directInvocation = realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url)); }
  catch { /* Imported callers may use a non-path argument with node -e. */ }
}
if (directInvocation) {
  process.stderr.write('test-execution.mjs is an import-only library; use scripts/local-checks.mjs test or import runFocusedTests.\n');
  process.exitCode = 1;
}

const fields = ['tests', 'passed', 'failed', 'cancelled', 'skipped', 'todo'] as const;
const empty = (): Counts => Object.fromEntries(fields.map(field => [field, 0])) as unknown as Counts;
const marker = 'ACTQL_TEST_SUMMARY ';

export function nodeTestArguments(args: readonly string[]) {
  if (args.some(arg => /^--(?:test-reporter(?:-destination)?|test-isolation|watch|test-only)(?:=|$)/u.test(arg))) {
    throw new Error('Focused verification owns the reporter and requires normal process-isolated test execution');
  }
  return ['--test', '--test-reporter=' + new URL('./test-execution-reporter.mjs', import.meta.url).href,
    ...args.filter(arg => arg !== '--test')];
}

export function registeredNodeTestNames(files: readonly string[],
  {cwd, env}: Pick<FocusedOptions, 'cwd' | 'env'>) {
  // Discover authored registrations in an isolated process without running test bodies.
  const collect = `
    import {registerHooks} from 'node:module';
    import {resolve} from 'node:path';
    import {pathToFileURL} from 'node:url';
    const module = 'data:text/javascript,' + encodeURIComponent(
      "export {mock} from 'node:test'; export const names = []; export const cleanups = [];" +
      "export function test(name) { names.push(name); }" +
      "export function after(fn) { cleanups.push(fn); }" +
      "Object.assign(test, {skip: test, todo: test, only: test, after}); export default test;"
    );
    const {names, cleanups} = await import(module);
    const hooks = registerHooks({resolve(specifier, context, nextResolve) {
      return specifier === 'node:test' && context.parentURL !== module ? {url: module, shortCircuit: true}
        : nextResolve(specifier, context);
    }});
    try {
      for (const file of process.argv.slice(1)) await import(pathToFileURL(resolve(file)).href);
    } finally {
      hooks.deregister();
      for (const cleanup of cleanups) await cleanup();
    }
    console.log('ACTQL_TEST_REGISTRATIONS ' + JSON.stringify(names));
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', collect, ...files],
    {cwd, env, encoding: 'utf8', timeout: 30_000, killSignal: 'SIGKILL'});
  if (result.error || result.status !== 0) {
    throw new Error(`Unable to discover Node tests: ${result.stderr}`, {cause: result.error});
  }
  const marker = 'ACTQL_TEST_REGISTRATIONS ';
  const rows = result.stdout.split(/\r?\n/u).filter(line => line.startsWith(marker));
  if (rows.length !== 1) throw new Error('Missing or duplicate Node test registrations');
  return JSON.parse(rows[0].slice(marker.length)) as string[];
}

export function countRegisteredNodeTests(files: readonly string[], pattern: RegExp,
  options: Pick<FocusedOptions, 'cwd' | 'env'>) {
  const selected = registeredNodeTestNames(files, options).filter(name => pattern.test(name));
  if (selected.length === 0) throw new Error('No registered Node test matches the selection');
  return selected.length;
}

export function parseTestExecution(kind: string, output: string): ParsedExecution {
  const groups: Counts[] = [];
  let success = true;
  if (kind === 'node') {
    let final = 0;
    const files = new Set();
    for (const line of output.split(/\r?\n/u).filter(line => line.startsWith(marker))) {
      const summary = JSON.parse(line.slice(marker.length)) as UncheckedSummary;
      const counts = summary?.counts;
      if (typeof summary?.success !== 'boolean' || !counts ||
          fields.some(field => !Number.isSafeInteger(counts[field]) || (counts[field] as number) < 0) ||
          counts.tests !== fields.slice(1).reduce((sum, field) => sum + (counts[field] as number), 0)) {
        throw new Error('Malformed Node test summary');
      }
      success &&= summary.success;
      if (summary.file === undefined) {
        final++;
      } else {
        if (typeof summary.file !== 'string' || files.has(summary.file)) {
          throw new Error('Malformed or duplicate Node file summary');
        }
        files.add(summary.file);
        groups.push(Object.fromEntries(fields.map(field => [field, counts[field]])) as unknown as Counts);
      }
    }
    if (final !== 1 || groups.length === 0) throw new Error('Missing or duplicate Node test summaries');
  } else if (kind === 'moon') {
    // Pinned moon 0.1.20260904: --output-json only structures diagnostics,
    // not test totals. Omitted/skipped cases are not included in these totals.
    for (const line of output.split(/\r?\n/u).filter(line => line.startsWith('Total tests:'))) {
      const match = /^Total tests: (\d+), passed: (\d+), failed: (\d+)\.$/u.exec(line);
      if (!match) throw new Error('Malformed MoonBit test summary');
      const [tests, passed, failed] = match.slice(1).map(Number);
      if (![tests, passed, failed].every(Number.isSafeInteger) || tests !== passed + failed) {
        throw new Error('Inconsistent MoonBit test counts');
      }
      groups.push({tests, passed, failed, cancelled: null, skipped: null, todo: null});
    }
    if (groups.length === 0) throw new Error('Missing MoonBit test summary');
  } else {
    throw new Error(`Unknown test kind: ${kind}`);
  }
  const counts = empty();
  for (const group of groups) for (const field of fields) {
    (counts as Record<CountField, number | null>)[field] = group[field] === null ? null : (counts[field] as number) + (group[field] as number);
  }
  return {counts, groups, success};
}

export function testExecutionResult(kind: string, command: string, args: readonly string[], result: ProcessResult): ExecutionResult {
  let evidence: ParsedExecution | undefined;
  let problem: string | undefined;
  try { evidence = parseTestExecution(kind, result.stdout ?? ''); }
  catch (error) { problem = (error as Error).message; }
  const signalStatus = result.signal ? 128 + (constants.signals[result.signal] ?? 0) : 1;
  // A failed process never becomes successful because its output looks green.
  let status = result.status ?? signalStatus;
  if (result.error || result.signal || status !== 0) {
    if (status === 0) status = 1;
    problem = `process failed (${(result.error as {code?: unknown} | null | undefined)?.code ?? result.signal ?? status})` +
      (problem ? `; ${problem}` : '');
  } else if (!problem) {
    if (!evidence!.success || evidence!.counts.failed > 0 || (evidence!.counts.cancelled as number) > 0) {
      problem = 'failed or cancelled test cases';
    } else if (evidence!.counts.passed === 0 ||
        (kind === 'moon' && evidence!.groups.some(group => group.passed === 0))) {
      problem = 'no successfully executed test cases';
    }
  }
  if (problem && status === 0) status = 1;
  const counts = evidence?.counts ?? null;
  const diagnostic = `${JSON.stringify(redactCommandArguments([command, ...args]))}: ${problem ?? 'executed'}; ` +
    `counts=${JSON.stringify(counts)}${counts === null ? ' (summary unavailable)' : ''}`;
  return {status, counts, diagnostic};
}

export function assertTestExecution(kind: string, command: string, args: readonly string[], result: ProcessResult) {
  const checked = testExecutionResult(kind, command, args, result);
  if (checked.status !== 0) {
    throw Object.assign(new Error(`${checked.diagnostic}\n${result.stdout ?? ''}${result.stderr ?? ''}`), {status: checked.status, signal: result.signal});
  }
  return checked;
}

export function assertAllTestsPassed(kind: string, command: string, args: readonly string[], result: ProcessResult) {
  const checked = assertTestExecution(kind, command, args, result);
  if (checked.counts!.tests !== checked.counts!.passed) {
    throw new Error(checked.diagnostic + '; not every discovered case passed');
  }
  return checked;
}

export function runFocusedTests(kind: string, args: readonly string[], options: FocusedOptions = {}) {
  if (kind !== 'node' && kind !== 'moon') throw new Error(`Unknown test kind: ${kind}`);
  const command = kind === 'node' ? process.execPath : 'moon';
  const selected = kind === 'node' ? nodeTestArguments(args) : ['test', ...args];
  const {evidenceScratch = join(options.cwd ?? process.cwd(), '_build', 'focused-evidence'), expectedTests,
    requireAllPassed = false, ...spawnOptions} = options;
  if (expectedTests !== undefined && (!Number.isSafeInteger(expectedTests) || expectedTests < 1)) {
    throw new Error('Expected test count must be a positive safe integer');
  }
  if (typeof requireAllPassed !== 'boolean') {
    throw new Error('Complete discovered-case execution must be a boolean');
  }
  const env = options.env ?? process.env;
  let evidence: ReturnType<typeof createCommandEvidence> | undefined, evidenceError: unknown,
    result: ProcessResult, checked: ExecutionResult;
  try {
    evidence = createCommandEvidence({scratch: evidenceScratch,
      cwd: options.cwd ?? process.cwd(), env, prefix: 'focused-test-'});
  } catch (error) { evidenceError = error; }
  const classify = (result: ProcessResult): ExecutionResult => {
    const checked = testExecutionResult(kind, command, selected, result);
    if (expectedTests !== undefined && checked.counts?.tests !== expectedTests) {
      return {...checked, status: checked.status || 1,
        diagnostic: checked.diagnostic + `; expected tests=${expectedTests}`};
    }
    if (requireAllPassed && checked.status === 0 &&
        checked.counts!.tests !== checked.counts!.passed) {
      return {...checked, status: 1,
        diagnostic: checked.diagnostic + '; not every discovered case passed'};
    }
    return checked;
  };
  if (evidence) {
    const capture = evidence.capture(command, selected,
      {killSignal: 'SIGKILL', ...spawnOptions, maxBuffer: 64 * 1024 * 1024}, classify);
    ({result, checked} = capture);
    evidenceError ??= capture.writeFailure;
    try { evidence.finish(checked.status === 0 ? 'passed' : 'failed'); }
    catch (error) { evidenceError ??= error; }
  } else {
    // A broken evidence destination must not replace the primary test result.
    result = spawnSync(command, selected, {killSignal: 'SIGKILL', ...spawnOptions,
      encoding: 'utf8', stdio: 'pipe', maxBuffer: 64 * 1024 * 1024});
    checked = classify(result);
  }
  process.stdout.write(redactCommandEvidence(result.stdout ?? '', env));
  process.stderr.write(redactCommandEvidence(result.stderr ?? '', env));
  (checked.status === 0 ? process.stdout : process.stderr).write(redactCommandEvidence(checked.diagnostic, env) + '\n');
  if (evidence) process.stderr.write(`Focused test evidence: ${evidence.directory}\n`);
  if (evidenceError) process.stderr.write('Focused test evidence write failed; primary test status: ' +
    checked.status + '; evidence is incomplete\n');
  return checked.status || (evidenceError ? 1 : 0);
}


export function runFocusedNodeTestFiles(files: readonly string[],
  options: Omit<FocusedOptions, 'expectedTests'> = {}) {
  if (files.length === 0) throw new Error('No required Node test files');
  const deadline = options.timeout === undefined ? undefined : performance.now() + options.timeout;
  for (const file of files) {
    const timeout = deadline === undefined ? undefined : Math.floor(deadline - performance.now());
    if (timeout !== undefined && timeout <= 0) {
      process.stderr.write('Required Node test files exhausted the existing deadline\n');
      return 1;
    }
    const status = runFocusedTests('node', [file], {...options, timeout});
    if (status !== 0) return status;
  }
  return 0;
}
