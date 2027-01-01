import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {appendFileSync, existsSync, readFileSync, renameSync, writeFileSync, writeSync} from 'node:fs';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {ClientError, connect} from '@actql/node';
import type {Execution, RunState} from '@actql/sdk';
import {program as originalModelProgram} from './installed-infer-fixture.mjs';
import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import {observeModelProvider, stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';
import {expectedColumns, expectedRows, sourceCases, sourceRefusals, sourceRuntimeRefusals}
  from './infer-source-expectation.mjs';

// These authored read-only Sources have no explicit RESULT; the public
// implicit primary is main, independently of the historical JSON fixture.
const resultName = 'main';
const [transport, phase, caseName = 'minimal'] = process.argv.slice(2);
assert.ok(['local', 'remote'].includes(transport));
assert.ok(['success', 'capture', 'replay', 'refusal', 'runtime-refusal',
  'terminal-failure', 'terminal-reread', 'file-reread', 'cancel', 'cancel-reread',
  'settled-cancel', 'settled-cancel-reread'].includes(phase));
const terminalFailure = phase === 'terminal-failure' || phase === 'terminal-reread';
const inputLimit = terminalFailure && caseName === 'host-infer-items';
const tokenBudget = terminalFailure && ['token-budget', 'file-token-budget'].includes(caseName);
const declaredFile = caseName === 'file-minimal' || caseName === 'file-token-budget';
const settledCancellation = phase === 'settled-cancel' || phase === 'settled-cancel-reread';
const cancellation = settledCancellation || phase === 'cancel' || phase === 'cancel-reread';
if (settledCancellation) assert.ok(transport === 'local' && declaredFile);
const originalPhase = phase === 'replay' ? 'capture' : terminalFailure ? 'terminal-failure' :
  phase === 'file-reread' ? 'success' : settledCancellation ? 'settled-cancel' : cancellation ? 'cancel' : phase;
const fixture: typeof sourceCases[keyof typeof sourceCases] & {
  inputWire?: string;
  noResponse?: boolean;
} = declaredFile ? {
  source: "FROM drive.files |> INFER `model-task:packed-risk.v1` ITEM KEY (id) " +
    'INPUT (text = notes) AS assessment |> SELECT assessment',
  columns: expectedColumns, rows: expectedRows, inputWire: '"urgent"', calls: 1,
} : sourceCases[tokenBudget ? 'minimal' : caseName as keyof typeof sourceCases];
const source = inputLimit
  ? "FROM (SELECT 'ticket-1' AS id UNION ALL SELECT 'ticket-2' AS id) " +
    "|> ASSERT UNIQUE BY (id) |> EXTEND 'urgent' AS text " +
    "|> INFER `model-task:packed-risk.v1` ITEM KEY (id) INPUT (text = text) AS assessment |> SELECT assessment"
  : phase === 'refusal' ? sourceRefusals[caseName as keyof typeof sourceRefusals] :
  phase === 'runtime-refusal' ? sourceRuntimeRefusals[caseName as keyof typeof sourceRuntimeRefusals] : fixture?.source;
assert.equal(typeof source, 'string', 'select one explicitly authored input');
const root = join(process.cwd(), `${transport}-${caseName}-${originalPhase}`);
const requestId = `packed-infer-source-${transport}-${caseName}-${originalPhase}`;
const tls = {cert: readFileSync('remote.crt'), key: readFileSync('remote.key')};
const model = 'packed-risk-model';
const endpointFile = join(root, 'model-peer.json');
const replay = ['replay', 'terminal-reread', 'file-reread', 'cancel-reread', 'settled-cancel-reread'].includes(phase);
const peerEntered = Promise.withResolvers<void>();
const releasePeer = Promise.withResolvers<void>();
const peerRetired = Promise.withResolvers<void>();
const sourceFile = join(root, 'query-source.json');
const withheldSourceFile = join(root, 'query-source-withheld.json');
let fileWithheld = false;
let calls = 0;
let peerFailure: unknown;
const peer = createServer(tls, async (request, response) => {
  calls++;
  try {
    assert.equal(replay, false, 'retained Model work must not redispatch');
    assert.equal(inputLimit, false, 'the installed input limit precedes Model dispatch');
    assert.notEqual(phase, 'refusal', 'invalid Source must not dispatch a Model');
    assert.notEqual(phase, 'runtime-refusal', 'ASSERT UNIQUE must precede Model dispatch');
    assert.equal(request.method, 'POST');
    assert.equal(request.url, '/v1/chat/completions');
    assert.equal(request.headers.authorization, 'Bearer packed-infer-fixture-token');
    let wire = '';
    for await (const chunk of request) {
      wire += chunk;
      assert(Buffer.byteLength(wire) <= 1000);
    }
    const {messages, model: selected} = JSON.parse(wire);
    assert.equal(selected, model);
    assert.equal(typeof fixture.inputWire, 'string');
    assert.deepEqual(messages, [
      {role: 'system', content: 'Classify urgency.'},
      {role: 'user', content: JSON.stringify({text: JSON.parse(fixture.inputWire!)})},
    ]);
    const environment = JSON.parse(readFileSync(join(root, 'source', 'environment.json'), 'utf8'));
    const taskCid = environment.model_task_contracts[0].contract_cid;
    appendFileSync('source-provider-calls.jsonl', JSON.stringify({transport, phase, caseName, taskCid}) + '\n');
    if (cancellation) {
      response.once('close', peerRetired.resolve);
      peerEntered.resolve();
      await releasePeer.promise;
      if (!settledCancellation) return;
    }
    if (fixture.noResponse) {
      response.writeHead(503, {'content-type': 'text/plain'}).end('Controlled provider unavailable');
    } else {
      const completionTokens = tokenBudget ? 1000 : 2;
      response.writeHead(200, {'content-type': 'application/json'}).end(JSON.stringify({
        id: 'packed-source-request', object: 'chat.completion', created: 1, model,
        choices: [{index: 0, message: {role: 'assistant', content: '{"reason":null,"risk":"high"}'}, finish_reason: 'stop'}],
        usage: {prompt_tokens: 1, completion_tokens: completionTokens, total_tokens: 1 + completionTokens},
      }));
    }
  } catch (error) {
    peerFailure = error;
    response.destroy();
  }
});
let provider: ReturnType<typeof observeModelProvider> | undefined;
try {
  const port = replay ? new URL(JSON.parse(readFileSync(endpointFile, 'utf8'))).port : '0';
  await new Promise<void>((done, reject) => {
    peer.once('error', reject);
    peer.listen(Number(port), '127.0.0.1', done);
  });
  if (phase === 'cancel' && declaredFile) provider = observeModelProvider((peer.address() as AddressInfo).port);
  const endpoint = `https://localhost:${(peer.address() as AddressInfo).port}/v1/chat/completions`;
  if (!replay) {
    const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
    assert(adopter);
    execFileSync(process.execPath, [adopter, root, endpoint, transport, resolve('remote.crt'),
      ...(terminalFailure || cancellation ? ['--allow-run-cancellation'] : []),
      ...(declaredFile ? ['--declared-file'] : []),
      ...(cancellation ? ['--hold-provider'] : []),
      ...(inputLimit ? ['--host-infer-items'] : [])], {timeout: 30000, stdio: 'inherit'});
    writeFileSync(endpointFile, JSON.stringify(endpoint), {flag: 'wx'});
  }
  if (phase === 'capture') stopAfterCommittedModelSettlement({
    stop(boundary) {
      assert.equal(calls, 1);
      writeSync(1, JSON.stringify({transport, phase, calls, boundary}) + '\n');
      process.exit(0);
    },
  });
  const ingress = transport === 'local' ? {mode: 'local' as const} : {mode: 'remote' as const, tls};
  if (declaredFile && replay) {
    // Cold readers must serve the retained Run even when its input is absent.
    renameSync(sourceFile, withheldSourceFile);
    fileWithheld = true;
  }
  await withPackedAdoptedHost({...ingress, directory: root,
    realization: declaredFile ? 'https-source-query' : 'source-free-values'}, async options => {
    const client = await connect(options);
    let primary: {error: unknown} | undefined;
    try {
      if (terminalFailure) {
        const stage = originalModelProgram.stages[0];
        const steps = stage.steps.map(step => step.infer
          ? {...step, infer: {...step.infer, on_non_success: 'fail'}}
          : step);
        const program = {...originalModelProgram, stages: [{...stage, steps}],
          results: {[resultName]: originalModelProgram.results.answer}};
        if (!replay) {
          try {
            if (inputLimit || declaredFile) await client.run(source, {format: 'aql-text', requestId});
            else await client.run(program, {requestId});
          } catch (error) {
            // The original Run is addressable even if submit cannot send its
            // success reply on the failed driver's execution path.
            assert.ok(error instanceof ClientError);
            assert.equal(error.code, 'SubmissionUnknown');
          }
        }
        const lookup = await client.lookupRequest(requestId);
        assert.equal(lookup.kind, 'found');
        const run = await client.attach(lookup.ref);
        let inspected: Awaited<ReturnType<typeof run.inspect>> | undefined;
        if (replay && !inputLimit) {
          // Inspect first in this cold process so a prior status or cancellation
          // cannot populate the saved Model proof for it.
          inspected = await run.inspect();
        }
        const saved = await run.status();
        assert.equal(saved.status, 'failed');
        const expectedError = inputLimit ? 'ACTQL_E_EXECUTION_LIMIT'
          : tokenBudget ? 'ACTQL_E_MODEL_BUDGET_EXCEEDED' : 'ACTQL_E_MODEL_PROVIDER_ERROR';
        assert.equal(saved.terminal_error?.code, expectedError);
        if (inputLimit) assert.equal(saved.terminal_error?.message, 'Model input exceeded its item limit');
        assert.ok(saved.control);
        assert.equal(saved.control.physical_stop, 'confirmed');
        assert.equal(saved.result_available, false);
        assert.equal(saved.result_availability?.[resultName]?.reason, 'not_published');
        await assert.rejects(run.result(resultName).all());
        if (inspected !== undefined) {
          assert.deepEqual(inspected.run_ref, run.ref);
          assert.equal(inspected.run_state.run_id, saved.run_id);
          assert.equal(inspected.run_state.status, saved.status);
          assert.equal(inspected.run_state.control_revision, saved.control.revision);
          assert.deepEqual(inspected.run_state.legacy_state, saved);
        }
        const custody = join(root, 'failed-model.json');
        if (replay) {
          assert.deepEqual({ref: run.ref, state: saved}, JSON.parse(readFileSync(custody, 'utf8')));
          const cancelled = await run.cancel();
          assert.equal(cancelled.kind, 'already_satisfied');
          assert.equal(cancelled.cancellation.kind, 'already_terminal');
          assert.equal(cancelled.cancellation.revision, saved.control.revision);
          const requestCancellation = await client.cancelRequest(requestId);
          assert.equal(requestCancellation.kind, 'already_terminal');
          assert.equal(requestCancellation.revision, saved.control.revision);
          assert.deepEqual(requestCancellation.ref, run.ref);
          assert.deepEqual(await run.status(), saved);
          if (inspected !== undefined) assert.deepEqual(await run.inspect(), inspected);
        } else {
          writeFileSync(custody, JSON.stringify({ref: run.ref, state: saved}),
            {flag: 'wx', mode: 0o600});
        }
        assert.equal(calls, replay || inputLimit ? 0 : 1);
        console.log(JSON.stringify({transport, phase, caseName, ref: run.ref, status: saved.status,
          terminalError: saved.terminal_error, controlRevision: saved.control.revision, calls, fileWithheld}));
        return;
      }
      if (declaredFile) {
        await exerciseDeclaredFileModel(client);
        return;
      }
      // Persist the original epoch-bound identity before submit/capture. Replay
      // must use this reference, never create new work under a reconnect's epoch.
      const referenceFile = join(root, 'submission-ref.json');
      const submissionRef = phase === 'replay'
        ? JSON.parse(readFileSync(referenceFile, 'utf8'))
        : client.newSubmission({nonce: requestId});
      if (phase !== 'replay') {
        writeFileSync(referenceFile, JSON.stringify(submissionRef) + '\n',
          {mode: 0o600, flag: 'wx'});
      }
      const journalCount = () => {
        assert.equal(existsSync(join(root, 'requests', 'client-requests.sqlite3')), false);
        const journal = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          return journal.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'client_runs'")
            .get()!.count as number;
        }
        finally { journal.close(); }
      };
      if (phase === 'refusal') {
        const before = journalCount();
        let outcome: Readonly<{kind: string; submissionRef: unknown; problem: {code: string}}> | undefined;
        await assert.rejects(client.run(source, {format: 'aql-text', submissionRef}), error => {
          assert.equal((error as {code: string}).code, 'SubmissionNotAccepted');
          outcome = (error as {outcome: NonNullable<typeof outcome>}).outcome;
          assert.equal(outcome.kind, 'not_accepted');
          assert.deepEqual(outcome.submissionRef, submissionRef);
          assert.ok(['ClientProgramInvalidInput', 'ClientProgramRejected',
            'ClientProgramUnsupported'].includes(outcome.problem.code), outcome.problem.code);
          return true;
        });
        assert.equal(calls, 0);
        assert.equal(journalCount(), before, 'refusal must not accept a Run');
        assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
        console.log(JSON.stringify({transport, phase, caseName, calls, admittedRuns: 0}));
      } else if (phase === 'runtime-refusal') {
        const assertFailedRun = (state: import('@actql/sdk').RunState) => {
          assert.equal(state.status, 'failed', 'ordinary row assertion must fail the admitted Run');
          // This is the existing public unpublished-Run code, not an invented
          // projection of the private AssertionDuplicate/AssertionNullKey causes.
          assert.equal(state.terminal_error!.code, 'ACTQL_E_UNPUBLISHED_RUN');
          assert.equal(state.result_available, false);
          assert.equal(state.result_availability![resultName]!.state, 'unavailable');
          assert.equal(state.result_availability![resultName]!.reason, 'not_published');
          assert.deepEqual(state.next_action, {kind: 'none'});
        };
        const before = journalCount();
        const run = await client.run(source, {format: 'aql-text', submissionRef});
        const signal = AbortSignal.timeout(60_000);
        const terminal = await run.wait({signal});
        assertFailedRun(terminal);
        assert.equal(calls, 0, 'failed assertions must not dispatch a Model');
        assert.equal(journalCount(), before + 1, 'runtime refusal must retain one accepted Run');
        assert.deepEqual((await client.checkpoints()).items, []);
        await assert.rejects(run.result(resultName).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
        await assert.rejects(run.result(resultName).describe({signal}), {code: 'ResultAccessDenied'});
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.submissionRef, submissionRef);
        assert.deepEqual(lookup.admission.ref, run.ref);
        const attached = await client.attach(run.ref);
        assertFailedRun(await attached.wait({signal}));
        await assert.rejects(attached.result(resultName).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
        await assert.rejects(attached.result(resultName).describe({signal}), {code: 'ResultAccessDenied'});
        const resent = await client.run(source, {format: 'aql-text', submissionRef});
        assert.deepEqual(resent.ref, run.ref);
        assertFailedRun(await resent.wait({signal}));
        assert.equal(journalCount(), before + 1, 'reread, attach and resend must not create another Run');
        assert.equal(calls, 0);
        assert.deepEqual((await client.checkpoints()).items, []);
        console.log(JSON.stringify({transport, phase, caseName, status: terminal.status,
          terminalError: terminal.terminal_error, calls, admittedRuns: 1, ref: run.ref,
          checkpoints: 0}));
      } else {
        const run = await client.run(source, {format: 'aql-text', submissionRef});
        const signal = AbortSignal.timeout(60_000);
        const terminal = await run.wait({signal});
        console.log(JSON.stringify({transport, phase, caseName, observation: 'first-wait',
          state: terminal, calls}));
        assert.equal(terminal.status, 'succeeded');
        assert.notEqual(phase, 'capture', 'capture exit boundary was not reached');
        const result = run.result(resultName);
        const description = await result.describe({signal});
        assert.deepEqual(description.ref, run.ref);
        assert.equal(description.resultName, resultName);
        assert.equal(description.serialization.version, 'actql-jsonl/0.1');
        assert.equal(description.serialization.format, 'jsonl');
        assert.deepEqual(description.columns, fixture.columns);
        assert.deepEqual(await result.all({signal}), fixture.rows);
        const reader = result.rows({signal});
        const streamed = [];
        for await (const row of reader) streamed.push(row);
        assert.deepEqual(streamed, fixture.rows);
        assert.equal(reader.state(), 'complete', 'empty and nonempty streams must terminate');
        const attached = await client.attach(run.ref);
        assert.deepEqual(await attached.result(resultName).describe({signal}), description);
        assert.deepEqual(await attached.result(resultName).all({signal}), fixture.rows);
        const resent = await client.run(source, {format: 'aql-text', submissionRef});
        assert.deepEqual(resent.ref, run.ref);
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.submissionRef, submissionRef);
        assert.deepEqual(lookup.admission.ref, run.ref);
        assert.deepEqual(await resent.result(resultName).all({signal}), fixture.rows);
        assert.equal(calls, phase === 'replay' ? 0 : fixture.calls);
        assert.equal(journalCount(), 1, 'reread, attach and resend must not create another Run');
        console.log(JSON.stringify({transport, phase, caseName, status: terminal.status,
          calls, ref: run.ref, columns: description.columns, rows: fixture.rows}));
      }
    } catch (error) {
      primary = {error};
      throw error;
    } finally {
      try {
        await client.close();
      } catch (cleanup) {
        if (primary !== undefined) {
          throw new AggregateError([primary.error, cleanup], 'Model acceptance and Client close failed',
            {cause: primary.error});
        }
        throw cleanup;
      }
    }
  });
} finally {
  provider?.dispose();
  if (fileWithheld) renameSync(withheldSourceFile, sourceFile);
  peer.closeAllConnections();
  if (peer.listening) await new Promise<void>((done, reject) =>
    peer.close(error => error ? reject(error) : done()));
  if (peerFailure !== undefined) throw peerFailure;
}

async function assertSettledFileCancellation(run: Execution, state: RunState, signal: AbortSignal) {
  assert.equal(state.status, 'cancelled');
  assert.equal(state.control?.cancellation_requested, true);
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.equal(state.result_availability?.[resultName]?.reason, 'not_published');
  await assert.rejects(run.result(resultName).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
  console.log(JSON.stringify({transport, phase, caseName, runId: state.run_id,
    physicalStop: state.control?.physical_stop, resultAvailable: state.result_available, pid: process.pid}));
}

async function exerciseDeclaredFileModel(client: Awaited<ReturnType<typeof connect>>) {
  const signal = AbortSignal.timeout(15_000);
  const savedFile = join(root, 'file-model-run.json');
  if (replay) {
    const {ref, terminal, pid} = JSON.parse(readFileSync(savedFile, 'utf8'));
    assert.notEqual(pid, process.pid);
    const run = await client.attach(ref, {signal});
    assert.deepEqual(run.ref, ref);
    const observed = await run.status({signal});
    assert.equal(observed.run_id, terminal.run_id);
    assert.equal(observed.status, terminal.status);
    assert.equal(observed.revision, terminal.revision);
    assert.equal(observed.result_available, terminal.result_available);
    if (settledCancellation) {
      assert.equal(fileWithheld, true);
      assert.deepEqual(observed.control, terminal.control);
      await assertSettledFileCancellation(run, observed, signal);
    } else if (cancellation) {
      assert.deepEqual(observed.control, terminal.control);
      assert.deepEqual(await run.reconcile({signal}), terminal);
      assert.deepEqual(await run.status({signal}), terminal);
    } else {
      assert.equal(observed.result_availability?.[resultName]?.reason, 'confirmed_present');
      assert.deepEqual(await run.result(resultName).all({signal}), fixture.rows);
    }
  } else if (cancellation) {
    const committed = settledCancellation ? Promise.withResolvers<{runId: string; attemptCid: string}>() : undefined;
    let settlementObserved = false;
    if (committed) stopAfterCommittedModelSettlement({
      stop(_boundary, {attemptCid}, runId) {
        settlementObserved = true;
        committed.resolve({runId, attemptCid});
      },
    });
    const submitted = client.run(source, {format: 'aql-text', requestId, signal});
    const outcome = submitted.then(run => ({run}), error => ({error}));
    try {
      await Promise.race([peerEntered.promise, outcome.then(early => {
        if ('error' in early) throw early.error;
        assert.fail('Model submission returned before the provider entered');
      })]);
      if (committed) {
        // Register the cancellation before releasing the real Provider reply.
        // The existing SQLite hook resolves only after its settlement COMMIT.
        const cancel = committed.promise.then(async ({runId, attemptCid}) => {
          assert.equal(calls, 1);
          console.log(JSON.stringify({phase, boundary: 'infer_model_settlement_committed', runId, attemptCid}));
          const cancelled = await client.cancelRequest(requestId, {signal});
          assert.equal(cancelled.kind, 'accepted');
          return {ref: cancelled.ref, runId};
        });
        releasePeer.resolve();
        const original = await Promise.race([cancel, outcome.then(early => {
          if ('error' in early) throw early.error;
          assert(settlementObserved, 'Model submission returned before the settlement was acknowledged');
          return cancel;
        })]);
        const completed = await outcome;
        if ('error' in completed) throw completed.error;
        assert.deepEqual(completed.run.ref, original.ref);
        const run = await client.attach(completed.run.ref, {signal});
        const terminal = await run.status({signal});
        assert.equal(terminal.run_id, original.runId);
        await assertSettledFileCancellation(run, terminal, signal);
        writeFileSync(savedFile, JSON.stringify({ref: run.ref, terminal, pid: process.pid}), {flag: 'wx'});
      } else {
        const lookup = await client.lookupRequest(requestId, {signal});
        assert.equal(lookup.kind, 'found');
        const run = await client.attach(lookup.ref, {signal});
        const active = await run.status({signal});
        assert.equal(active.status, 'running');
        assert(provider);
        const deliverClose = provider.holdProviderClose();
        let pending;
        try {
          const cancelled = await client.cancelRequest(requestId, {signal});
          assert.equal(cancelled.kind, 'accepted');
          assert.deepEqual(cancelled.ref, run.ref);
          pending = await run.status({signal});
          assert.equal(pending.control?.cancellation_requested, true);
          assert.equal(pending.control?.physical_stop, 'unknown');
          assert(pending.control && active.control);
          assert.ok(pending.control.revision > active.control.revision);
        } finally {
          deliverClose();
        }
        releasePeer.resolve();
        await peerRetired.promise;
        await outcome;
        const terminal = await run.status({signal});
        assert.equal(terminal.control?.cancellation_requested, true);
        assert.equal(terminal.status, 'needs_reconciliation');
        assert.deepEqual(terminal.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
        assert.equal(terminal.control?.physical_stop, 'confirmed');
        assert.equal(terminal.control.revision, pending.control.revision + 1);
        assert.equal(terminal.result_available, false);
        assert.equal(terminal.result_availability?.[resultName]?.reason, 'not_published');
        writeFileSync(savedFile, JSON.stringify({ref: run.ref, terminal, pid: process.pid}), {flag: 'wx'});
      }
    } finally {
      releasePeer.resolve();
      await outcome;
    }
  } else {
    const run = await client.run(source, {format: 'aql-text', requestId, signal});
    const terminal = await run.wait({signal});
    assert.equal(terminal.status, 'succeeded');
    assert.deepEqual(await run.result(resultName).all({signal}), fixture.rows);
    assert.deepEqual((await client.checkpoints()).items, []);
    writeFileSync(savedFile, JSON.stringify({ref: run.ref, terminal, pid: process.pid}), {flag: 'wx'});
  }
  assert.equal(calls, replay ? 0 : 1);
  console.log(JSON.stringify({transport, phase, caseName, calls, fileWithheld}));
}
