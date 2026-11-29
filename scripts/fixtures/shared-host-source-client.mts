// Independent public CLI client of one installed Remote Host. No Source,
// scheduler, cancellation or Store implementation is supplied by this caller.
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {Execution, RunReference} from '@actql/sdk';
import {publishStandardRestBarrier} from './external-rest/publish-barrier.mjs';

const [configurationPath, phase] = process.argv.slice(2);
assert(process.argv.length === 4 && ['first', 'second', 'first-submit', 'second-submit', 'recover-first', 'observe-second'].includes(phase));
const configuration = JSON.parse(await readFile(configurationPath, 'utf8')) as {
  consumerRoot: string; outputRoot: string; originalRefRoot?: string; endpoint: string; programPath: string;
};
const require = createRequire(join(configuration.consumerRoot, 'package.json'));
const nodePath = require.resolve('@actql/node');
const {connect} = await import(pathToFileURL(nodePath).href) as typeof import('@actql/node');
const sdk = createRequire(nodePath)('@actql/sdk') as typeof import('@actql/sdk');
const save = (name: string, value: unknown) => writeFile(join(configuration.outputRoot, name),
  JSON.stringify(value, null, 2) + '\n', {flag: 'wx', mode: 0o600});
type Failure = {name?: unknown; code?: unknown; message?: unknown};
type Report = {phase: string; passed: boolean; publicAttach?: number; publicStartSource?: number;
  originalRefBeforeWait?: boolean; publicStatus?: number; failure?: Failure; cleanupFailure?: Failure;
  originalPublicAttempt?: ReturnType<typeof sdk.getSubmissionAttempt>;
  originalPublicOutcome?: ReturnType<typeof sdk.getSubmissionOutcome>; clientCloseReturned?: boolean};
function failureFields(error: unknown): Failure {
  const observed = error as Failure | null | undefined;
  return {name: observed?.name, code: observed?.code, message: observed?.message};
}
const report: Report = {phase, passed: false};
let client: Awaited<ReturnType<typeof connect>> | undefined, primary: unknown, failed = false;
try {
  client = await connect({mode: 'remote', endpoint: configuration.endpoint,
    token: 'fixture-token', durability: 'durable'});
  let execution: Execution;
  if (phase === 'recover-first' || phase === 'observe-second') {
    const refPhase = phase === 'recover-first' ? 'first' : 'second';
    const ref = JSON.parse(await readFile(join(configuration.originalRefRoot ?? configuration.outputRoot,
      `source-${refPhase}-run.json`), 'utf8')) as RunReference;
    execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    report.publicAttach = 1; report.publicStartSource = 0;
  } else {
    const program = JSON.parse(await readFile(configuration.programPath, 'utf8'));
    const pending = client.startSource(JSON.stringify(program), {format: 'json',
      attemptId: `shared-source-${phase}`});
    const settled = pending.then(value => ({value}), cause => ({failed: true, cause}));
    const input = sdk.getSubmissionInput(pending); assert(input);
    await save(`source-${phase}-original-input.json`, input);
    const submission = await settled;
    if ('failed' in submission) throw submission.cause;
    execution = submission.value;
    const refPhase = phase.endsWith('-submit') ? phase.slice(0, -7) : phase;
    await publishStandardRestBarrier(join(configuration.outputRoot, `source-${refPhase}-run.json`),
      JSON.stringify(execution.ref) + '\n');
    report.publicStartSource = 1; report.publicAttach = 0;
    report.originalRefBeforeWait = true;
  }
  if (phase === 'observe-second') {
    // Observe the SAME interrupted original only. Its existing recovery profile
    // owns this outcome; no wait, submit, cancellation or replay is requested.
    await save('source-observe-second-status.json', await execution.status());
    report.publicStatus = 1;
  } else if (phase !== 'first-submit' && phase !== 'second-submit') {
    const state = await execution.wait({signal: AbortSignal.timeout(30_000)});
    await save(`source-${phase}-terminal.json`, state);
    assert.ok(state.control);
    if (phase === 'first') {
      assert.equal(state.status, 'cancelled'); assert.equal(state.result_available, false);
      assert.equal(state.control.cancellation_requested, true);
      assert.equal(state.control.physical_stop, 'confirmed');
    } else {
      assert.equal(state.status, 'succeeded'); assert.equal(state.result_available, true);
      assert.equal(state.control.cancellation_requested, false);
      const rows = await execution.result('rows').all();
      await save(`source-${phase}-rows.json`, rows);
      assert.deepEqual(rows, [{id: 'alpha', amount: 7, note: 'e\u0301'},
        {id: 'beta', amount: 2, note: '東京'}, {id: 'gamma', amount: 11, note: ''}]);
    }
  }
  report.passed = true;
} catch (error) {
  failed = true; primary = error;
  report.failure = failureFields(error);
  report.originalPublicAttempt = sdk.getSubmissionAttempt(error);
  report.originalPublicOutcome = sdk.getSubmissionOutcome(error);
} finally {
  if (client !== undefined) {
    try {await client.close(); report.clientCloseReturned = true;}
    catch (cleanup) {
      report.clientCloseReturned = false; report.passed = false;
      report.cleanupFailure = failureFields(cleanup);
      primary = failed ? new AggregateError([primary, cleanup], 'Shared Source client and close failed') : cleanup;
      failed = true;
    }
  }
  await save(`source-${phase}-report.json`, report);
}
if (failed) throw primary;
console.log(JSON.stringify({stage: 'source-client-complete', phase, clientCloseReturned: report.clientCloseReturned}));
