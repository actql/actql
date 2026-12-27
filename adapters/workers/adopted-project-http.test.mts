import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import type {RunReference} from '@actql/sdk';
import {
  sampleRestPageBody, sampleRestQuery, sampleRestRows, sampleRestTargets, sampleRestToken,
} from '../../scripts/fixtures/independent-rest/sample-http-pages.fixture.mjs';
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
    const definition = await readFile(
      new URL('../../scripts/fixtures/independent-rest/connector.json', import.meta.url), 'utf8');
    const expectedRequests = sampleRestTargets.map(target => ({
      url: 'https://source.example' + target,
      method: 'GET',
      authorization: 'Bearer ' + sampleRestToken,
    }));
    const requests: typeof expectedRequests = [];
    const runtime = new Miniflare(convertV4MiniflareOptions({
      ...runtimeProfile, modules: true, script: outputFiles[0].text,
      outboundService(request) {
        const visit = {url: request.url, method: request.method,
          authorization: request.headers.get('authorization') ?? ''};
        const page = requests.length;
        requests.push(visit);
        const expected = expectedRequests[page];
        if (!expected || visit.url !== expected.url ||
            visit.method !== expected.method || visit.authorization !== expected.authorization) {
          return new Response('Unexpected request to the fixture Source', {status: 503});
        }
        return new Response(sampleRestPageBody(sampleRestRows, page === 0 ? 0 : 1), {
          headers: {'content-type': 'application/json'},
        });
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
      const input = {originals, definition};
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
      assert.match(first.snapshot.resultArtifactCid, /^sha256:[a-f0-9]{64}$/u);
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
        rows: reopened.snapshot.rows,
        initialFetches, initialStarts: first.starts.length,
        additionalFetches: requests.length - initialFetches, additionalStarts: reopened.starts.length,
      }));
    } finally {
      await runtime.dispose();
    }
  });
