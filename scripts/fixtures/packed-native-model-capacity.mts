import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import type {IncomingMessage, ServerResponse} from 'node:http';
import {join} from 'node:path';
import {promisify} from 'node:util';
import type {WireRunRef, WireRunState, WireSubmissionAttempt, WireSubmissionLookup,
  WireSubmissionRef} from '@actql/client-wire';
import {nativeRemoteConnectionArguments} from './native-remote-connection.mjs';

type Ready = Extract<WireSubmissionLookup, {kind: 'ready'}>;
type RunReply = {ref: Ready['admission']['ref']; state: WireRunState};
const execFileAsync = promisify(execFile);

// The CLI waits on the original Run. Observe the original submission reply to
// verify the attempt outcome using the same wire contract as the SDK.
export function observeNativeSubmissions(attempts: WireSubmissionAttempt[]) {
  return (request: IncomingMessage, response: ServerResponse) => {
    if (request.method !== 'POST' || request.url !== '/actql/client/0.1/submit-intent') return;
    const end = response.end;
    response.end = function(body?: string | Uint8Array | (() => void), ...args: unknown[]) {
      if (response.statusCode === 200 && (typeof body === 'string' || body instanceof Uint8Array)) {
        attempts.push(JSON.parse(Buffer.from(body).toString('utf8')));
      }
      return Reflect.apply(end, this, [body, ...args]);
    };
  };
}

export function assertRetainedCapacityQueryState(original: WireRunState, observed: WireRunState) {
  const {answer: initial} = original.result_availability;
  const {answer: later} = observed.result_availability;
  assert(initial && later);
  assert.deepEqual(Object.keys(observed.result_availability), ['answer']);
  assert(Date.parse(observed.updated_at) >= Date.parse(original.updated_at));
  assert(Date.parse(later.observed_at) >= Date.parse(initial.observed_at));
  assert.deepEqual({...observed, updated_at: original.updated_at, result_availability: {
    answer: {...later, observed_at: initial.observed_at},
  }}, original);
}

export async function verifyNativeModelCapacity({binary, directory, endpoint, token, certificate, key,
  programs, query, providerEntries, releaseProvider, providerCalls, physicalStarts, attempts, signal}: {
  binary: string; directory: string; endpoint: string; token: string; certificate: string; key: string;
  programs: readonly [unknown, unknown]; query: string; providerEntries: readonly [Promise<void>, Promise<void>];
  releaseProvider: () => void; providerCalls: () => number; physicalStarts: readonly WireRunRef[];
  attempts: readonly WireSubmissionAttempt[]; signal: AbortSignal;
}) {
  const common = await nativeRemoteConnectionArguments({directory, endpoint, token, certificate, key});
  // The packed owner already admitted this binary from the selected Remote
  // package. Execute it directly to capture the Native PID of each operation.
  const environment = {...process.env};
  delete environment.ACTQL_NATIVE_LOCAL_RUNTIME;
  const run = async (command: string, ...args: string[]) => {
    const child = execFileAsync(binary, [...common, command, ...args], {
      cwd: directory, env: environment, signal, maxBuffer: 1024 * 1024,
    });
    const {stdout} = await child;
    const pid = child.child.pid;
    assert(pid);
    return {pid, stdout};
  };
  const json = async <T,>(command: string, ...args: string[]) => {
    const {pid, stdout} = await run(command, ...args);
    return {pid, value: JSON.parse(stdout) as T};
  };
  const save = async (file: string, text: string) => {
    await writeFile(join(directory, file), text, {flag: 'wx', mode: 0o600});
    return file;
  };
  const newSubmission = async (nonce: string) => {
    const {value} = await json<WireSubmissionRef>('new-submission', '--request-id', nonce);
    assert.equal(value.nonce, nonce);
    return {value, file: await save(`${nonce}-submission.json`, JSON.stringify(value))};
  };
  const models = await Promise.all(programs.map(async (program, index) => {
    const nonce = `model-${index + 1}`;
    return {nonce, submission: await newSubmission(nonce),
      input: await save(`${nonce}-program.json`, JSON.stringify(program))};
  }));
  const querySubmission = await newSubmission('query-while-two-models-wait');
  const queryInput = await save('query.aql', query);
  const submitQuery = (attempt: string) => json<RunReply>('run', '--json', '--format', 'aql-text',
    '--program-file', queryInput, '--submission-ref-file', querySubmission.file, '--operation-attempt-id', attempt);
  const pending: ReturnType<typeof json<RunReply>>[] = [];
  try {
    for (const [index, model] of models.entries()) {
      const submitting = json<RunReply>('run', '--json', '--program-file', model.input, '--format', 'json',
        '--submission-ref-file', model.submission.file, '--operation-attempt-id', `${model.nonce}-start`);
      pending.push(submitting);
      await Promise.race([providerEntries[index], submitting.then(() =>
        assert.fail('Model submit returned before provider entry'))]);
    }
    const waiting = await Promise.all(models.map(async ({nonce, submission}) => {
      const {value: accepted} = await json<WireSubmissionLookup>('lookup-submission', '--submission-ref-file', submission.file);
      assert.equal(accepted.kind, 'ready');
      assert.deepEqual(accepted.submissionRef, submission.value);
      const refFile = await save(`${nonce}-run.json`, JSON.stringify(accepted.admission.ref));
      const {pid, value: state} = await json<WireRunState>('status', '--ref-file', refFile);
      assert.equal(state.status, 'running');
      return {ref: accepted.admission.ref, refFile, pid};
    }));
    assert.notDeepEqual(waiting[0]!.ref, waiting[1]!.ref);

    const accepted = await submitQuery('query-start');
    const refFile = await save('query-run.json', JSON.stringify(accepted.value.ref));
    const {value: state} = await json<WireRunState>('wait', '--ref-file', refFile, '--until', 'terminal');
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(accepted.value.state.run_id, state.run_id);
    assert.equal(accepted.value.state.status, state.status);
    assert.equal(state.control?.physical_stop, 'confirmed');
    const {stdout} = await run('read', '--ref-file', refFile, '--result-name', 'answer', '--attempt-id', 'query-read');
    assert.deepEqual(stdout.trimEnd().split('\n').map(line => JSON.parse(line)), [{id: 17}]);

    releaseProvider();
    const completed = await Promise.all(pending);
    await Promise.all(waiting.map(async (model, index) => {
      const {ref, state} = completed[index]!.value;
      assert.deepEqual(ref, model.ref);
      assert.equal(state.status, 'succeeded');
      const {value} = await json<WireRunState>('wait', '--ref-file', model.refFile, '--until', 'terminal');
      assert.equal(value.status, 'succeeded');
      assert.equal(value.run_id, state.run_id);
    }));
    const replay = await submitQuery('query-retry');
    assert.deepEqual(replay.value.ref, accepted.value.ref);
    assert.equal(replay.value.state.run_id, state.run_id);
    assert.equal(replay.value.state.status, state.status);
    assertRetainedCapacityQueryState(state, (await json<WireRunState>('status', '--ref-file', refFile)).value);
    const queryAttempts = attempts.filter(attempt =>
      attempt.attemptRef.attemptId === 'query-start' || attempt.attemptRef.attemptId === 'query-retry');
    assert.deepEqual(queryAttempts.map(attempt => attempt.kind), ['recorded', 'already_satisfied']);
    for (const attempt of queryAttempts) {
      assert('outcome' in attempt && attempt.outcome.kind === 'ready');
      assert.deepEqual(attempt.outcome.submissionRef, querySubmission.value);
      assert.deepEqual(attempt.outcome.admission.ref, accepted.value.ref);
    }
    assert.deepEqual(physicalStarts, [...waiting.map(model => model.ref), accepted.value.ref]);
    assert.equal(providerCalls(), 2);
    const modelStatusPids = waiting.map(model => model.pid);
    assert.equal(new Set([...modelStatusPids, accepted.pid, replay.pid]).size, 4);
    return {modelStatusPids, queryPid: accepted.pid, retryPid: replay.pid, query: state.status,
      retry: replay.value.ref, calls: providerCalls()};
  } finally {
    releaseProvider();
    await Promise.allSettled(pending);
  }
}
