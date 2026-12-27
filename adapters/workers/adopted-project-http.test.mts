import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import type {RunReference} from '@actql/sdk';
import {workerdRuntimeOriginals} from '../../scripts/native-cli-default-assets.mjs';
import {checkWorkerNodeBuiltins, runtimeProfile} from './runtime.mjs';

type Snapshot = Readonly<{
  ref: RunReference;
  runId: string;
  revision: number;
  status: string;
  stop: string;
  resultArtifactCid: string;
  rows: unknown[];
}>;

test('an adopted HTTP Project reopens its original named Result without fetching or starting again in Workerd',
  {timeout: 60000}, async t => {
    const {outputFiles} = await build({
      entryPoints: [fileURLToPath(new URL('./adopted-project-http.fixture.mjs', import.meta.url))],
      bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
    });
    checkWorkerNodeBuiltins(outputFiles[0].text);
    const rows = [{id: 'one', label: 'first'}, {id: 'two', label: 'second'}];
    const expectedRequest = {
      url: 'https://owned-project-fixture.invalid/v1/entries?limit=2',
      method: 'GET',
      authorization: 'Bearer owned-project-fixture-token',
    };
    const requests: (typeof expectedRequest)[] = [];
    const runtime = new Miniflare(convertV4MiniflareOptions({
      ...runtimeProfile, modules: true, script: outputFiles[0].text,
      outboundService(request) {
        const visit = {url: request.url, method: request.method,
          authorization: request.headers.get('authorization') ?? ''};
        requests.push(visit);
        if (requests.length !== 1 || visit.url !== expectedRequest.url ||
            visit.method !== expectedRequest.method || visit.authorization !== expectedRequest.authorization) {
          return new Response('Unexpected request to the fixture Source', {status: 503});
        }
        return Response.json({entries: rows});
      },
    }));
    const request = async (path: string, value: unknown) => {
      const response = await runtime.dispatchFetch('http://worker.test' + path, {method: 'POST',
        body: JSON.stringify(value), signal: AbortSignal.timeout(25000)});
      if (!response.ok) assert.fail(await response.text());
      return await response.json() as {snapshot: Snapshot; starts: RunReference[]};
    };
    try {
      const originals = workerdRuntimeOriginals('a'.repeat(40));
      const refused = await runtime.dispatchFetch('http://worker.test/refuse-installation-paths', {method: 'POST',
        body: JSON.stringify(originals), signal: AbortSignal.timeout(25000)});
      assert.equal(refused.status, 200, await refused.clone().text());
      assert.deepEqual(await refused.json(), {duplicate: 'LocalHostOpeningUnavailable',
        sibling: 'LocalHostOpeningUnavailable', traversal: 'LocalHostOpeningUnavailable', state: 'LocalHostOpeningUnavailable',
        outsideHome: 'LocalHostOpeningUnavailable'});
      assert.deepEqual(requests, []);
      // Fresh adoption generates the Source key. The first read projects that
      // original key and signs and verifies its grant before making the request.
      const first = await request('/submit', originals);
      assert.equal(first.snapshot.status, 'succeeded');
      assert.equal(first.snapshot.stop, 'confirmed');
      assert.ok(first.snapshot.runId);
      assert.ok(Number.isSafeInteger(first.snapshot.revision) && first.snapshot.revision > 0);
      assert.match(first.snapshot.resultArtifactCid, /^sha256:[a-f0-9]{64}$/u);
      assert.deepEqual(first.snapshot.rows, rows);
      assert.deepEqual(first.starts, [first.snapshot.ref]);
      assert.deepEqual(requests, [expectedRequest]);

      // The previous SDK client and Host are closed before this dispatch.
      const reopened = await request('/reopen', first.snapshot.ref);
      assert.deepEqual(reopened.snapshot, first.snapshot);
      assert.deepEqual(reopened.starts, []);
      assert.deepEqual(requests, [expectedRequest]);
      t.diagnostic(JSON.stringify({
        bundleSha256: createHash('sha256').update(outputFiles[0].contents).digest('hex'),
        runtimeOriginalsSha256: originals.sha256,
        runId: reopened.snapshot.runId,
        revision: reopened.snapshot.revision,
        resultArtifactCid: reopened.snapshot.resultArtifactCid,
        rows: reopened.snapshot.rows,
        initialFetches: 1, initialStarts: first.starts.length,
        additionalFetches: requests.length - 1, additionalStarts: reopened.starts.length,
      }));
    } finally {
      await runtime.dispose();
    }
  });
