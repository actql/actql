import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {appendFileSync, existsSync, readFileSync, writeFileSync, writeSync} from 'node:fs';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {ClientError, connect} from '@actql/node';
import {program as originalModelProgram} from './installed-infer-fixture.mjs';
import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import {stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';
import {sourceCases, sourceRefusals, sourceRuntimeRefusals}
  from './infer-source-expectation.mjs';

// These authored read-only Sources have no explicit RESULT; the public
// implicit primary is main, independently of the historical JSON fixture.
const resultName = 'main';
const [transport, phase, caseName = 'minimal'] = process.argv.slice(2);
assert.ok(['local', 'remote'].includes(transport));
assert.ok(['success', 'capture', 'replay', 'refusal', 'runtime-refusal',
  'terminal-failure', 'terminal-reread'].includes(phase));
const terminalFailure = phase === 'terminal-failure' || phase === 'terminal-reread';
const inputLimit = terminalFailure && caseName === 'host-infer-items';
const originalPhase = phase === 'replay' ? 'capture' : terminalFailure ? 'terminal-failure' : phase;
const fixture: typeof sourceCases[keyof typeof sourceCases] & {
  inputWire?: string;
  noResponse?: boolean;
} = sourceCases[caseName as keyof typeof sourceCases];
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
const replay = phase === 'replay' || phase === 'terminal-reread';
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
    if (fixture.noResponse) {
      response.writeHead(503, {'content-type': 'text/plain'}).end('Controlled provider unavailable');
    } else {
      response.writeHead(200, {'content-type': 'application/json'}).end(JSON.stringify({
        id: 'packed-source-request', object: 'chat.completion', created: 1, model,
        choices: [{index: 0, message: {role: 'assistant', content: '{"reason":null,"risk":"high"}'}, finish_reason: 'stop'}],
        usage: {prompt_tokens: 1, completion_tokens: 2, total_tokens: 3},
      }));
    }
  } catch (error) {
    peerFailure = error;
    response.destroy();
  }
});
try {
  const port = replay ? new URL(JSON.parse(readFileSync(endpointFile, 'utf8'))).port : '0';
  await new Promise<void>((done, reject) => {
    peer.once('error', reject);
    peer.listen(Number(port), '127.0.0.1', done);
  });
  const endpoint = `https://localhost:${(peer.address() as AddressInfo).port}/v1/chat/completions`;
  if (!replay) {
    const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
    assert(adopter);
    execFileSync(process.execPath, [adopter, root, endpoint, transport, resolve('remote.crt'),
      ...(terminalFailure ? ['--allow-run-cancellation'] : []),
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
  await withPackedAdoptedHost({...ingress, directory: root, realization: 'source-free-values'}, async options => {
    const client = await connect(options);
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
            if (inputLimit) await client.startSource(source, {format: 'aql-text', requestId});
            else await client.start(program, {requestId});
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
        const saved = await run.status();
        assert.equal(saved.status, 'failed');
        assert.equal(saved.terminal_error?.code,
          inputLimit ? 'ACTQL_E_UNPUBLISHED_RUN' : 'ACTQL_E_MODEL_PROVIDER_ERROR');
        assert.ok(saved.control);
        assert.equal(saved.control.physical_stop, 'confirmed');
        assert.equal(saved.result_available, false);
        assert.equal(saved.result_availability?.[resultName]?.reason, 'not_published');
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
        } else {
          writeFileSync(custody, JSON.stringify({ref: run.ref, state: saved}),
            {flag: 'wx', mode: 0o600});
        }
        assert.equal(calls, replay || inputLimit ? 0 : 1);
        console.log(JSON.stringify({transport, phase, caseName, ref: run.ref, status: saved.status,
          terminalError: saved.terminal_error, controlRevision: saved.control.revision, calls}));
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
        await assert.rejects(client.startSource(source, {format: 'aql-text', submissionRef}), error => {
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
        const run = await client.startSource(source, {format: 'aql-text', submissionRef});
        const signal = AbortSignal.timeout(60_000);
        const terminal = await run.wait({signal});
        assertFailedRun(terminal);
        assert.equal(calls, 0, 'failed assertions must not dispatch a Model');
        assert.equal(journalCount(), before + 1, 'runtime refusal must retain one accepted Run');
        assert.deepEqual((await client.checkpoints()).items, []);
        await assert.rejects(run.result(resultName).all({signal}), {code: 'ResultAccessDenied'});
        await assert.rejects(run.result(resultName).describe({signal}), {code: 'ResultAccessDenied'});
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.submissionRef, submissionRef);
        assert.deepEqual(lookup.admission.ref, run.ref);
        const attached = await client.attach(run.ref);
        assertFailedRun(await attached.wait({signal}));
        await assert.rejects(attached.result(resultName).all({signal}), {code: 'ResultAccessDenied'});
        await assert.rejects(attached.result(resultName).describe({signal}), {code: 'ResultAccessDenied'});
        const resent = await client.startSource(source, {format: 'aql-text', submissionRef});
        assert.deepEqual(resent.ref, run.ref);
        assertFailedRun(await resent.wait({signal}));
        assert.equal(journalCount(), before + 1, 'reread, attach and resend must not create another Run');
        assert.equal(calls, 0);
        assert.deepEqual((await client.checkpoints()).items, []);
        console.log(JSON.stringify({transport, phase, caseName, status: terminal.status,
          terminalError: terminal.terminal_error, calls, admittedRuns: 1, ref: run.ref,
          checkpoints: 0}));
      } else {
        const run = await client.startSource(source, {format: 'aql-text', submissionRef});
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
        const resent = await client.startSource(source, {format: 'aql-text', submissionRef});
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
    } finally {
      await client.close();
    }
  });
} finally {
  peer.closeAllConnections();
  if (peer.listening) await new Promise<void>((done, reject) =>
    peer.close(error => error ? reject(error) : done()));
  if (peerFailure !== undefined) throw peerFailure;
}
