import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import type {IncomingMessage, ServerResponse} from 'node:http';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {promisify} from 'node:util';
import type {WireRunRef, WireRunState, WireSubmissionAttempt, WireSubmissionLookup,
  WireSubmissionRef} from '@actql/client-wire';
import {nativeRemoteConnectionArguments} from './native-remote-connection.mjs';

type Ready = Extract<WireSubmissionLookup, {kind: 'ready'}>;
type RunReply = {ref: Ready['admission']['ref']; state: WireRunState};
const execFileAsync = promisify(execFile);

const observedOperations = ['submit-intent', 'lookup-submission', 'status', 'wait'] as const;
const capacitySubmissions = ['model-1', 'model-2', 'query-while-two-models-wait'] as const;
type ObservedOperation = typeof observedOperations[number];
type PhysicalStop = 'confirmed' | 'unknown';
type ExchangeObservation = {
  operation: ObservedOperation;
  receivedMs: number;
  answeredMs?: number;
  submission?: string;
  ref?: WireRunRef;
  status?: number;
  code?: string;
  kind?: string;
  outcome?: string;
  stop?: PhysicalStop;
};

function closedTag(value: unknown) {
  return typeof value === 'string' && /^[A-Za-z0-9_.:-]{1,128}$/u.test(value) ? value : undefined;
}

function physicalStop(value: unknown): PhysicalStop | undefined {
  return value === 'confirmed' || value === 'unknown' ? value : undefined;
}

function sameOriginalRef(left: WireRunRef | undefined, right: WireRunRef) {
  return left !== undefined && left.namespaceId === right.namespaceId &&
    left.authorityScopeCid === right.authorityScopeCid && left.runDefinitionCid === right.runDefinitionCid;
}

// Borrow bytes returned by the original reader. An observation never pulls
// bytes itself or keeps an authored program after selecting the request identity.
function observeRequestIdentity(request: IncomingMessage, exchange: ExchangeObservation) {
  const length = Number(request.headers['content-length']);
  if (!Number.isSafeInteger(length) || length <= 0 || length > 65_536) return;
  const read = request.read;
  const chunks: Buffer[] = [];
  let received = 0;
  request.read = size => {
    const value = read.call(request, size);
    if (!Buffer.isBuffer(value)) return value;
    received += value.length;
    if (received <= length) chunks.push(value);
    if (received >= length) {
      request.read = read;
      try {
        if (received === length) {
          const original = JSON.parse(Buffer.concat(chunks, length).toString('utf8'));
          exchange.submission = closedTag(original.submissionRef?.nonce);
          const ref = original.ref;
          if (ref && typeof ref.namespaceId === 'string' && typeof ref.authorityScopeCid === 'string' &&
            typeof ref.runDefinitionCid === 'string') exchange.ref = ref;
        }
      } catch { /* An unavailable observation does not alter the real request. */ }
      chunks.length = 0;
    }
    return value;
  };
}

function readSavedModelCapacity(directory: string) {
  try {
    const database = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
    try {
      const original = database.prepare(`
        WITH selected AS (
          SELECT json_extract(json_extract(CAST(body AS TEXT), '$.reference'), '$.nonce') AS submission,
                 json_extract(json_extract(CAST(body AS TEXT), '$.run_admission'), '$.request') AS request,
                 json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS state
          FROM actql_records WHERE namespace = 'client_submitted_intents'
        )
        SELECT selected.submission,
          json_extract(CAST(run.body AS TEXT), '$.physical_start_claimed') AS claimed,
          (SELECT count(*) FROM actql_records
           WHERE namespace = 'client_model_call_originals'
             AND json_extract(CAST(body AS TEXT), '$.request_scope_cid') = run.record_key) AS entries,
          (SELECT count(*) FROM actql_records
           WHERE namespace = 'client_model_call_settlements'
             AND json_extract(CAST(body AS TEXT), '$.request_scope_cid') = run.record_key) AS settlements,
          json_extract(selected.state, '$.control.physical_stop') AS stop
        FROM selected JOIN actql_records AS run
          ON run.namespace = 'client_runs'
          AND run.record_key = json_extract(selected.request, '$.logical_request_scope_cid')
        WHERE selected.submission IN (?, ?, ?)
      `).all(...capacitySubmissions);
      return new Map(capacitySubmissions.map(submission => {
        const matches = original.filter(row => row.submission === submission);
        if (matches.length !== 1) return [submission, undefined] as const;
        const {claimed, entries, settlements, stop} = matches[0]!;
        return [submission, {
          claimed: claimed === 1 ? true : claimed === 0 ? false : undefined,
          entries, settlements, stop: physicalStop(stop),
        }] as const;
      }));
    } finally {database.close();}
  } catch {
    return undefined;
  }
}

// Keep the existing attempt oracle. The other observations are emitted only
// when the original fixture throws, and never include wire bodies or ref bytes.
export function observeNativeModelCapacity(attempts: WireSubmissionAttempt[]) {
  const start = performance.now();
  const exchanges: ExchangeObservation[] = [];
  const waitDiagnostics: {atMs: number; stage: string; reason: string}[] = [];
  const refs = new Map<string, WireRunRef>();
  const elapsed = () => performance.now() - start;
  return {
    beforeRequest(request: IncomingMessage, response: ServerResponse) {
      const operation = observedOperations.find(value => request.url === '/actql/client/0.1/' + value);
      if (request.method !== 'POST' || operation === undefined) return;
      const exchange: ExchangeObservation = {operation, receivedMs: elapsed()};
      if (exchanges.length < 128) exchanges.push(exchange);
      observeRequestIdentity(request, exchange);
      const end = response.end;
      response.end = function(body?: string | Uint8Array | (() => void), ...args: unknown[]) {
        exchange.answeredMs = elapsed();
        exchange.status = response.statusCode;
        if (typeof body === 'string' || body instanceof Uint8Array) {
          const text = Buffer.from(body).toString('utf8');
          const submit = operation === 'submit-intent' && response.statusCode === 200;
          // Keep the original fixture's strict parsing for successful submissions.
          const original = submit ? JSON.parse(text) : undefined;
          if (submit) attempts.push(original);
          try {
            const reply = submit ? original : JSON.parse(text);
            exchange.code = closedTag(reply.code ?? reply.error?.code);
            exchange.kind = closedTag(reply.kind);
            exchange.outcome = closedTag(reply.outcome?.kind);
            exchange.stop = physicalStop((reply.state ?? reply).control?.physical_stop);
            const ready = reply.outcome ?? reply;
            if (ready.kind === 'ready' && ready.admission?.ref &&
              typeof ready.submissionRef?.nonce === 'string') {
              exchange.submission = ready.submissionRef.nonce;
              refs.set(ready.submissionRef.nonce, ready.admission.ref);
            }
          } catch { /* Leave a missing closed observation missing. */ }
        }
        return Reflect.apply(end, this, [body, ...args]);
      };
    },
    observe(name: string, detail: unknown) {
      if (name !== 'run_wait_unavailable' || waitDiagnostics.length >= 32) return;
      const value = detail as {stage?: unknown; reason?: unknown} | undefined;
      const stage = closedTag(value?.stage), reason = closedTag(value?.reason);
      if (stage !== undefined && reason !== undefined) waitDiagnostics.push({atMs: elapsed(), stage, reason});
    },
    reportFailure(directory: string) {
      try {
        const picked = exchanges.filter(({operation}) => operation === 'submit-intent' || operation === 'wait');
        const waits = exchanges.filter(({operation}) => operation === 'wait');
        const refused = waits.filter(({code}) => code === 'RunStateObservationUnavailable');
        // The original observer has no Run reference. Attribute its leaf only
        // for a single refusal when every other wait returned successfully.
        const unique = waitDiagnostics.length === 1 && refused.length === 1 &&
          waits.every(item => item === refused[0] || item.status === 200) ? refused[0] : undefined;
        const projected = (item: ExchangeObservation) => ({
          operation: item.operation, receivedMs: item.receivedMs, answeredMs: item.answeredMs,
          httpStatus: item.status, code: item.code, kind: item.kind, outcome: item.outcome, physicalStop: item.stop,
          closedWait: item === unique ? waitDiagnostics[0] : undefined,
        });
        const attributed = new Set<ExchangeObservation>();
        const savedRuns = readSavedModelCapacity(directory);
        const runs = capacitySubmissions.map(submission => {
          const ref = refs.get(submission);
          const matches = (item: ExchangeObservation) =>
            item.submission === submission || (ref !== undefined && sameOriginalRef(item.ref, ref));
          const observed = picked.filter(matches);
          observed.forEach(item => attributed.add(item));
          const saved = savedRuns?.get(submission);
          const stop = saved?.stop ?? exchanges.findLast(item => matches(item) && item.stop !== undefined)?.stop;
          return {submission, exchanges: observed.map(projected), originalClaim: saved?.claimed ?? null,
            modelEntries: saved?.entries ?? null, settlements: saved?.settlements ?? null, physicalStop: stop ?? null};
        });
        console.error('ACTQL_QUERY_NATIVE_MODEL_CAPACITY_FAILURE ' + JSON.stringify({
          runs, unattributedExchanges: picked.filter(item => !attributed.has(item)).map(projected),
          unattributedWaitDiagnostics: unique === undefined ? waitDiagnostics : [],
        }));
      } catch { /* Keep the original failure and its exit status. */ }
    },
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
