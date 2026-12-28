import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import type {Client, Execution, RunReference, RunState, SubmissionAttempt} from '@actql/sdk';
import {
  sampleRestLogicalResultCid, sampleRestPageBody, sampleRestQuery, sampleRestRows, sampleRestTargets, sampleRestToken,
} from '../../scripts/fixtures/independent-rest/sample-http-pages.fixture.mjs';
import {workerdRuntimeOriginals} from '../../scripts/native-cli-default-assets.mjs';
import {checkWorkerNodeBuiltins, runtimeProfile} from './runtime.mjs';

type Snapshot = Readonly<{
  ref: RunReference;
  runId: string;
  revision: number;
  status: string;
  stop: string;
  resultAvailable: boolean;
  terminalError?: RunState['terminal_error'];
  resultArtifactCid?: string;
  logicalResultCid?: string;
  rows?: unknown[];
}>;

test('an adopted HTTP Project reopens its original named Result without fetching or starting again in Workerd',
  {timeout: 60000}, async t => {
    const installedHost = fileURLToPath(new URL('./installed-host.mjs', import.meta.url));
    const observer = fileURLToPath(new URL('./installed-journal-observer.fixture.mjs', import.meta.url));
    const {outputFiles} = await build({
      entryPoints: [fileURLToPath(new URL('./adopted-project-http.fixture.mjs', import.meta.url))],
      bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
      plugins: [{name: 'observe-source-journal', setup(builder) {
        builder.onResolve({filter: /\/_build\/workers\/modules\/bridge\.mjs$/}, args =>
          args.importer === installedHost ? {path: observer} : undefined);
      }}],
    });
    checkWorkerNodeBuiltins(outputFiles[0].text);
    const definition = await readFile(
      new URL('../../scripts/fixtures/independent-rest/connector.json', import.meta.url), 'utf8');
    const expectedRequests = sampleRestTargets.map(target => ({
      url: 'https://source.example' + target,
      method: 'GET',
      authorization: 'Bearer ' + sampleRestToken,
    }));
    function fixtureRuntime(secondPageBody?: (body: string) => string | ReadableStream<Uint8Array>) {
      const requests: typeof expectedRequests = [];
      const runtime = new Miniflare(convertV4MiniflareOptions({
        ...runtimeProfile, modules: true, script: outputFiles[0].text,
        outboundService(request) {
          const visit = {url: request.url, method: request.method,
            authorization: request.headers.get('authorization') ?? ''};
          const page = requests.length;
          requests.push(visit);
          const expected = expectedRequests[page];
          if (!expected || visit.url !== expected.url || visit.method !== expected.method ||
              visit.authorization !== expected.authorization) {
            return new Response('Unexpected request to the fixture Source', {status: 503});
          }
          const body = sampleRestPageBody(sampleRestRows, page === 0 ? 0 : 1);
          return new Response(page === 1 && secondPageBody ? secondPageBody(body) : body, {
            headers: {'content-type': 'application/json'},
          });
        },
      }));
      return {runtime, requests};
    }
    const {runtime, requests} = fixtureRuntime();
    async function request<T = {snapshot: Snapshot; starts: RunReference[]}>(path: string, value: unknown,
      target = runtime) {
      const response = await target.dispatchFetch('http://worker.test' + path, {method: 'POST',
        body: JSON.stringify(value), signal: AbortSignal.timeout(25000)});
      if (!response.ok) assert.fail(path + ': ' + await response.text());
      return await response.json() as T;
    }
    const originals = workerdRuntimeOriginals('a'.repeat(40));
    const input = {originals, definition};
    try {
      const refused = await runtime.dispatchFetch('http://worker.test/refuse-installation-paths', {method: 'POST',
        body: JSON.stringify(input), signal: AbortSignal.timeout(25000)});
      assert.equal(refused.status, 200, await refused.clone().text());
      assert.deepEqual(await refused.json(), {duplicate: 'LocalHostOpeningUnavailable',
        sibling: 'LocalHostOpeningUnavailable', traversal: 'LocalHostOpeningUnavailable', state: 'LocalHostOpeningUnavailable',
        outsideHome: 'LocalHostOpeningUnavailable'});
      assert.deepEqual(requests, []);
      // Fresh adoption generates the Source key. The first read projects that
      // original key and signs and verifies its grant before making the request.
      const first = await request('/submit', input);
      assert.equal(first.snapshot.status, 'succeeded');
      assert.equal(first.snapshot.stop, 'confirmed');
      assert.ok(first.snapshot.runId);
      assert.ok(Number.isSafeInteger(first.snapshot.revision) && first.snapshot.revision > 0);
      assert.match(first.snapshot.resultArtifactCid ?? '', /^sha256:[a-f0-9]{64}$/u);
      assert.equal(first.snapshot.logicalResultCid, sampleRestLogicalResultCid);
      assert.deepEqual(first.snapshot.rows, sampleRestRows);
      assert.deepEqual(first.starts, [first.snapshot.ref]);
      assert.deepEqual(requests, expectedRequests);
      const initialFetches = requests.length;

      // The previous SDK client and Host are closed before this dispatch.
      const reopened = await request('/reopen', first.snapshot.ref);
      assert.deepEqual(reopened.snapshot, first.snapshot);
      assert.deepEqual(reopened.starts, []);
      assert.deepEqual(requests, expectedRequests);
      t.diagnostic(JSON.stringify({
        bundleSha256: createHash('sha256').update(outputFiles[0].contents).digest('hex'),
        definitionSha256: createHash('sha256').update(definition).digest('hex'),
        programSha256: createHash('sha256').update(sampleRestQuery('sample_api')).digest('hex'),
        responseSha256: ([0, 1] as const).map(page =>
          createHash('sha256').update(sampleRestPageBody(sampleRestRows, page)).digest('hex')),
        runtimeOriginalsSha256: originals.sha256,
        runId: reopened.snapshot.runId,
        revision: reopened.snapshot.revision,
        resultArtifactCid: reopened.snapshot.resultArtifactCid,
        logicalResultCid: reopened.snapshot.logicalResultCid,
        rows: reopened.snapshot.rows,
        initialFetches, initialStarts: first.starts.length,
        additionalFetches: requests.length - initialFetches, additionalStarts: reopened.starts.length,
      }));
    } finally {
      await runtime.dispose();
    }

    await t.test('cancellation while reading the second page leaves the original Run unpublished', async evidence => {
      const entered = Promise.withResolvers<void>();
      const release = Promise.withResolvers<void>();
      let bodyCancelled = false;
      const {runtime: held, requests: visits} = fixtureRuntime(body => {
        const encoded = new TextEncoder().encode(body);
        const boundary = Math.floor(encoded.length / 2);
        return new ReadableStream<Uint8Array>({
          start(controller) {
            controller.enqueue(encoded.subarray(0, boundary));
            entered.resolve();
          },
          async pull(controller) {
            await release.promise;
            if (bodyCancelled) return;
            controller.enqueue(encoded.subarray(boundary));
            controller.close();
          },
          cancel() {
            bodyCancelled = true;
            release.resolve();
          },
        });
      });
      try {
        const pending = request('/submit-held', input, held);
        await Promise.race([entered.promise, pending.then(() => assert.fail('Source settled before the second page was held'))]);
        assert.deepEqual(visits, expectedRequests);
        const cancelled = await request<{ref: RunReference; before: RunState;
          cancellation: Awaited<ReturnType<Execution['cancel']>>}>('/cancel-held', {}, held);
        assert.equal(cancelled.before.status, 'running');
        assert.equal(cancelled.before.result_available, false);
        assert.equal(cancelled.cancellation.kind, 'accepted');
        release.resolve();

        const terminal = await pending;
        assert.deepEqual(terminal.starts, [cancelled.ref]);
        assert.deepEqual(terminal.snapshot.ref, cancelled.ref);
        assert.equal(terminal.snapshot.runId, cancelled.before.run_id);
        assert.equal(terminal.snapshot.status, 'cancelled');
        assert.equal(terminal.snapshot.stop, 'confirmed');
        assert.equal(terminal.snapshot.resultAvailable, false);
        assert.equal(terminal.snapshot.resultArtifactCid, undefined);
        assert.equal(terminal.snapshot.rows, undefined);
        const cold = await request('/reopen', cancelled.ref, held);
        assert.deepEqual(cold.snapshot, terminal.snapshot);
        assert.deepEqual(cold.starts, []);
        assert.deepEqual(visits, expectedRequests);
        evidence.diagnostic(JSON.stringify({runId: cold.snapshot.runId, revision: cold.snapshot.revision,
          status: cold.snapshot.status, stop: cold.snapshot.stop, bodyCancelled,
          requests: visits.length, additionalStarts: cold.starts.length}));
      } finally {
        release.resolve();
        await held.dispose();
      }
    });

    await t.test('reusing an accepted submission while its second page is pending never starts a second Source', async evidence => {
      const entered = Promise.withResolvers<void>();
      const release = Promise.withResolvers<void>();
      const {runtime: held, requests: visits} = fixtureRuntime(body => {
        const encoded = new TextEncoder().encode(body);
        return new ReadableStream<Uint8Array>({
          start(controller) {
            controller.enqueue(encoded.subarray(0, 1));
            entered.resolve();
          },
          async pull(controller) {
            await release.promise;
            controller.enqueue(encoded.subarray(1));
            controller.close();
          },
        });
      });
      type Replay = {
        before: Awaited<ReturnType<Client['lookupSubmission']>>;
        competing: {ref?: RunReference; code?: string; attempt?: SubmissionAttempt};
        ref: RunReference;
        attempt?: SubmissionAttempt;
      };
      try {
        const pending = request('/submit-with-replay', input, held);
        await Promise.race([entered.promise, pending.then(() => assert.fail('The original second page did not stay pending'))]);
        const repeated = request<Replay>('/replay-held', {}, held);
        const submissions = Promise.all([pending, repeated]);
        const submitted = request('/replay-submitted', {}, held);
        assert.deepEqual(await Promise.race([submitted, submissions.then(() => submitted)]), {submitted: true});
        assert.deepEqual(visits, expectedRequests);
        release.resolve();
        const [{snapshot: original, starts}, replay] = await submissions;
        assert.equal(replay.before.kind, 'ready');
        assert.equal(replay.competing.ref, undefined);
        assert.equal(replay.competing.code, 'SubmissionConflict');
        assert.equal(replay.competing.attempt?.kind, 'conflict');
        assert.equal(replay.competing.attempt.reason, 'intent');
        assert.ok('submissionRef' in replay.competing.attempt);
        assert.deepEqual(replay.competing.attempt.submissionRef, replay.before.submissionRef);
        assert.notEqual(replay.competing.attempt.intentCid, replay.before.intentCid);
        assert.equal(replay.attempt?.kind, 'already_satisfied');
        assert.equal(replay.attempt.outcome.kind, 'ready');
        assert.deepEqual(replay.attempt.outcome.submissionRef, replay.before.submissionRef);
        assert.equal(replay.attempt.outcome.intentCid, replay.before.intentCid);
        assert.deepEqual(replay.attempt.outcome.admission, replay.before.admission);
        assert.deepEqual(replay.ref, original.ref);
        assert.deepEqual(replay.before.admission.ref, original.ref);
        assert.deepEqual(starts, [original.ref]);
        assert.equal(original.status, 'succeeded');
        assert.equal(original.stop, 'confirmed');
        assert.equal(original.logicalResultCid, sampleRestLogicalResultCid);
        assert.deepEqual(original.rows, sampleRestRows);
        const cold = await request('/reopen', original.ref, held);
        assert.deepEqual(cold.snapshot, original);
        assert.deepEqual(cold.starts, []);
        assert.deepEqual(visits, expectedRequests);
        evidence.diagnostic(JSON.stringify({runId: original.runId, refusal: replay.competing.attempt.reason,
          replay: replay.attempt.kind, requests: visits.length, starts: starts.length, additionalStarts: cold.starts.length}));
      } finally {
        release.resolve();
        await held.dispose();
      }
    });

    await t.test('the standard Source body limit rejects one extra byte without publishing the Run', async evidence => {
      const standardResponseBytes = 1_000_000;
      for (const overLimit of [false, true]) {
        const responseBytes = standardResponseBytes + Number(overLimit);
        const {runtime: bounded, requests: visits} = fixtureRuntime(body => {
          // Pad the same valid JSON so only the received byte count changes.
          return body + ' '.repeat(responseBytes - Buffer.byteLength(body));
        });
        try {
          const first = await request('/submit', input, bounded);
          assert.equal(first.snapshot.status, overLimit ? 'failed' : 'succeeded', JSON.stringify(first.snapshot));
          assert.equal(first.snapshot.stop, 'confirmed');
          assert.deepEqual(first.snapshot.terminalError, overLimit ? {
            code: 'ACTQL_E_EXECUTION_LIMIT', message: 'Source read exceeded its response capacity',
          } : undefined);
          assert.equal(first.snapshot.resultAvailable, !overLimit);
          assert.equal(first.snapshot.logicalResultCid, overLimit ? undefined : sampleRestLogicalResultCid);
          assert.deepEqual(first.snapshot.rows, overLimit ? undefined : sampleRestRows);
          if (overLimit) assert.equal(first.snapshot.resultArtifactCid, undefined);
          assert.deepEqual(first.starts, [first.snapshot.ref]);
          assert.deepEqual(visits, expectedRequests);

          const cold = await request('/reopen', first.snapshot.ref, bounded);
          assert.deepEqual(cold.snapshot, first.snapshot);
          assert.deepEqual(cold.starts, []);
          assert.deepEqual(visits, expectedRequests);
          evidence.diagnostic(JSON.stringify({responseBytes, runId: cold.snapshot.runId, status: cold.snapshot.status,
            stop: cold.snapshot.stop, terminalError: cold.snapshot.terminalError, requests: visits.length}));
        } finally {
          await bounded.dispose();
        }
      }
    });
  });
