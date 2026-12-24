import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import type {Client, Execution, RunState, SubmissionReference} from '@actql/sdk';
import type {Exchange} from '../../adapters/site-node/https-exchange-fixture.mjs';

const scenarios = ['credential', 'http-status', 'duplicate', 'retry', 'retry-at-limit'] as const;
type Scenario = typeof scenarios[number];
type Reply = {status?: number; headers?: Record<string, string>; body: Record<string, unknown>};
type Provider = Pick<Awaited<ReturnType<typeof import('../../adapters/site-node/https-exchange-fixture.mjs').openHttpsExchangeFixture>>, 'seen'>;

function sourceProbe(scenario: Scenario, ordinaryRequests: number, secret: string) {
  let dataRequests = 0;
  let resolutions = 0;
  let firstRow: unknown;
  return {
    // Gmail's duplicate list entry would require an extra detail request.
    // Leave that slot available so the duplicate guard decides the result.
    maxRequests: scenario === 'retry' || scenario === 'duplicate' ? ordinaryRequests + 1 : ordinaryRequests,
    siteCredential: (credentialSecretPath: string) => scenario === 'credential'
      ? {tokenEnvironment: 'ACTQL_HTTP_SOURCE_FIXTURE_SECRET'} : {credentialSecretPath},
    credential: (name = 'authorization', prefix = 'Bearer ') =>
      scenario === 'credential' ? {name, value: prefix + secret} : undefined,
    async resolveSourceSecret() {
      return ++resolutions === 1 ? secret : 'replacement-source-credential';
    },
    credentialResolutions: () => resolutions,
    async page(rowsField: string, normal: () => Reply | PromiseLike<Reply>): Promise<Reply> {
      const index = dataRequests++;
      if (index === 0 && (scenario === 'retry' || scenario === 'retry-at-limit')) {
        return {status: 429, headers: {'retry-after': '0'}, body: {rateLimited: true}};
      }
      const reply = await normal();
      if (scenario === 'http-status' && index === 0) return {...reply, status: 403};
      if (scenario === 'duplicate') {
        const rows = reply.body[rowsField];
        assert(Array.isArray(rows));
        if (index === 0) {
          assert(rows.length > 0);
          firstRow = rows[0];
        } else if (index === 1) {
          assert(firstRow !== undefined);
          return {...reply, body: {...reply.body, [rowsField]: [firstRow, ...rows.slice(1)]}};
        }
      }
      return reply;
    },
  };
}

export type AdoptedHttpSourceProbe = ReturnType<typeof sourceProbe>;

const requestIdentity = ({method, path, body, headers}: Exchange) =>
  ({method, path, body, override: headers['x-http-method-override']});

// Preserve the literal path and escaping, including repeated parameters.
export function unorderedSourceTarget(target: string) {
  const queryStart = target.indexOf('?');
  if (queryStart < 0) return target;
  const parameters = target.slice(queryStart + 1).split('&').sort();
  return target.slice(0, queryStart + 1) + parameters.join('&');
}

type Contract = {
  connector: string;
  connect: typeof import('@actql/node').connect;
  program: string;
  format: 'json' | 'sql';
  result: string;
  secret: string;
  paths: readonly string[];
  unorderedQuery?: true;
  firstPage: number;
  secondPage: number;
  assertRows(rows: unknown): void;
  adopt(t: TestContext, probe: AdoptedHttpSourceProbe): Promise<{
    directory: string;
    provider: Provider;
    scratch: {passed(): void};
  }>;
};

async function observeInterruptedCase(t: TestContext, client: Client,
  submissionRef: SubmissionReference, execution?: Execution) {
  const signal = AbortSignal.timeout(5_000);
  try {
    let run = execution;
    if (run === undefined) {
      const submission = await client.lookupSubmission(submissionRef, {signal});
      if (submission.kind !== 'ready') {
        t.diagnostic(JSON.stringify({afterFailure: 'submission', phase: submission.kind}));
        return;
      }
      run = await client.attach(submission.admission.ref, {signal});
    }
    const state = await run.status({signal});
    t.diagnostic(JSON.stringify({afterFailure: 'status', ref: run.ref, state}));
    const terminal = await run.wait({until: 'terminal', signal});
    t.diagnostic(JSON.stringify({afterFailure: 'terminal', ref: run.ref, state: terminal}));
  } catch (failure) {
    t.diagnostic(JSON.stringify({afterFailure: 'observation-unavailable', failure: String(failure)}));
  }
}

function assertReplayedRun(original: RunState, replayed: RunState) {
  const {updated_at: originalTime, result_availability: originalResults, ...originalState} = original;
  const {updated_at: replayedTime, result_availability: replayedResults, ...replayedState} = replayed;
  assert.deepEqual(replayedState, originalState);
  assert(Date.parse(replayedTime) >= Date.parse(originalTime));
  assert.deepEqual(Object.keys(replayedResults ?? {}).sort(), Object.keys(originalResults ?? {}).sort());
  for (const [name, {observed_at: observedAt, ...availability}] of Object.entries(originalResults ?? {})) {
    const next = replayedResults?.[name];
    assert(next);
    const {observed_at: replayedAt, ...replayedAvailability} = next;
    assert.deepEqual(replayedAvailability, availability);
    assert(Date.parse(replayedAt) >= Date.parse(observedAt));
  }
}

export function testAdoptedHttpSourceContract({
  connector, connect, program, format, result, secret, paths, unorderedQuery, firstPage, secondPage, assertRows, adopt,
}: Contract) {
  for (const scenario of scenarios) {
    test(`Adopted HTTP Source contract ${connector} ${scenario}`, async t => {
      const probe = sourceProbe(scenario, paths.length, secret);
      const {directory, provider, scratch} = await adopt(t, probe);
      assert.deepEqual(provider.seen(), []);
      {
        const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
          installation: {directory, ...(scenario === 'credential'
            ? {resolveSourceSecret: probe.resolveSourceSecret} : {})}});
        let submissionRef: SubmissionReference | undefined;
        let run: Execution | undefined;
        let failed = false;
        try {
          submissionRef = client.newSubmission({nonce: `shared-http-source-${scenario}`});
          run = await client.startSource(program, {format, submissionRef});
          const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
          const observed = provider.seen();
          const retried = [...paths.slice(0, firstPage), paths[firstPage], ...paths.slice(firstPage)];
          const expected = scenario === 'http-status' ? paths.slice(0, firstPage + 1)
            : scenario === 'duplicate' ? paths.slice(0, secondPage + 1)
            : scenario === 'retry' ? retried
            : scenario === 'retry-at-limit' ? retried.slice(0, paths.length) : paths;
          const targets = observed.map(request => request.path);
          if (unorderedQuery) {
            assert.deepEqual(targets.map(path => unorderedSourceTarget(path ?? '')), expected.map(unorderedSourceTarget));
          } else {
            assert.deepEqual(targets, expected);
          }
          assert(observed.every(request => request.authorized));
          assert.equal(state.control?.physical_stop, 'confirmed');
          if (scenario === 'credential' || scenario === 'retry') {
            assert.equal(state.status, 'succeeded', JSON.stringify(state));
            assertRows(await run.result(result).all());
          } else {
            assert.equal(state.status, 'failed', JSON.stringify(state));
            assert.equal(state.result_available, false);
            const code = scenario === 'http-status' ? 'ACTQL_E_SOURCE_HTTP_REJECTED'
              : scenario === 'duplicate' ? 'ACTQL_E_SOURCE_INVALID_RESPONSE' : 'ACTQL_E_EXECUTION_LIMIT';
            assert.equal(state.terminal_error?.code, code);
            if (scenario === 'http-status') {
              assert.equal(state.terminal_error?.message, 'The Source provider rejected the request with HTTP 403');
            }
            if (scenario === 'retry-at-limit') {
              assert.equal(state.terminal_error?.message, 'Source read exceeded its request limit');
            }
            await assert.rejects(run.result(result).all(), {code: 'ResultUnavailable', rowsYielded: 0});
          }
          if (scenario === 'retry' || scenario === 'retry-at-limit') {
            const original = requestIdentity(observed[firstPage]);
            const retry = requestIdentity(observed[firstPage + 1]);
            assert.deepEqual(original, retry);
          }
          const replay = await client.startSource(program, {format, submissionRef});
          assert.deepEqual(replay.ref, run.ref);
          assertReplayedRun(state, await replay.status());
          assert.deepEqual(provider.seen(), observed);
          assert.equal(probe.credentialResolutions(), scenario === 'credential' ? 1 : 0);
          t.diagnostic(JSON.stringify({run: state.run_id, status: state.status,
            requests: observed.length, maxRequests: probe.maxRequests, addedOnReplay: 0,
            credentialResolutions: probe.credentialResolutions()}));
        } catch (failure) {
          failed = true;
          if (submissionRef !== undefined) await observeInterruptedCase(t, client, submissionRef, run);
          else t.diagnostic(JSON.stringify({afterFailure: 'submission-reference-unavailable'}));
          throw failure;
        } finally {
          if (scenario === 'retry' || scenario === 'retry-at-limit') {
            const pair = provider.seen().slice(firstPage, firstPage + 2).map(requestIdentity);
            t.diagnostic(JSON.stringify({retryRequests: pair}));
          }
          try {
            await client.close();
            t.diagnostic(JSON.stringify({close: 'confirmed'}));
          } catch (failure) {
            t.diagnostic(JSON.stringify({close: 'failed', failure: String(failure)}));
            if (!failed) throw failure;
          }
        }
      }
      scratch.passed();
    });
  }
}
