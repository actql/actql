import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import assert from 'node:assert/strict';
import {build, type Plugin} from 'esbuild';
import {ledgerUsageSnapshotHasPendingResources} from '../host-common/ledger-usage.fixture.mjs';
import {checkWorkerNodeBuiltins, createTestRuntime, runtimeProfile} from './runtime.mjs';

test('local harness explicitly disables optional external Request.cf metadata', () => {
  assert.equal(runtimeProfile.cf, false);
  assert.ok(Object.isFrozen(runtimeProfile));
});

test('real Workerd enables synchronous Node crypto and rejects outbound traffic', async () => {
  let attempts = 0;
  const runtime = createTestRuntime(`
    export default {async fetch() {
      const denied = await fetch('https://must-not-resolve.invalid/');
      return Response.json({crypto:typeof process.getBuiltinModule('node:crypto')?.sign,
        fs:typeof process.getBuiltinModule('node:fs'), status:denied.status});
    }};
  `, {onOutbound: () => attempts++, expectedOutbound: 1});
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    assert.deepEqual(await response.json(), {crypto:'function', fs:'undefined', status:503});
    assert.equal(attempts, 1);
  } finally { await runtime.dispose(); }
});

test('the crypto compatibility profile still refuses node:fs at startup', async () => {
  const runtime = createTestRuntime(`import fs from 'node:fs'; export default {
    fetch() { return new Response(String(fs)); }
  };`);
  let startup: unknown;
  try {
    await assert.rejects(runtime.ready, error => {
      startup = error;
      return (error as NodeJS.ErrnoException).code === 'ERR_RUNTIME_FAILURE' && /node:fs/.test((error as Error).message);
    });
  } finally {
    // This pinned harness also propagates its failed startup through dispose.
    // Only that same startup error is acceptable; other cleanup failures fail.
    try { await runtime.dispose(); }
    catch (error) { assert.equal(error, startup); }
  }
});

test('the installed Worker bundle admits only node:crypto lookups', () => {
  checkWorkerNodeBuiltins("process.getBuiltinModule?.('node:crypto');");
  assert.throws(() => checkWorkerNodeBuiltins("import 'node:os';"), /WorkersBuiltinRejected: node:os/u);
  assert.throws(() => checkWorkerNodeBuiltins("process.getBuiltinModule('node:fs');"), /WorkersBuiltinRejected: node:fs/u);
  assert.throws(() => checkWorkerNodeBuiltins('process.getBuiltinModule(selected);'), /WorkersDynamicModuleRejected/u);
  assert.throws(() => checkWorkerNodeBuiltins('const lookup = process.getBuiltinModule;'), /WorkersIndirectBuiltinLookup/u);
});

test('injected module-initialization I/O fails before a Worker can serve a request', async () => {
  let outgoing = 0;
  const runtime = createTestRuntime(`
    const initialized = await fetch('https://must-not-resolve.invalid/');
    export default { fetch() { return new Response(String(initialized.status)); } };
  `, {onOutbound: () => outgoing++});
  let startup: unknown;
  try {
    await assert.rejects(runtime.ready, error => {
      startup = error;
      return (error as NodeJS.ErrnoException).code === 'ERR_RUNTIME_FAILURE' && /global scope/.test((error as Error).message);
    });
    assert.equal(outgoing,0);
  } finally {
    try { await runtime.dispose(); }
    catch (error) { assert.equal(error,startup); }
  }
});

test('the common SDK port uses one lease on Workerd', async () => {
  const {outputFiles} = await build({
    entryPoints: [fileURLToPath(new URL('./sdk-port.fixture.mjs', import.meta.url))],
    bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    if (!response.ok) assert.fail(await response.text());
    assert.deepEqual(await response.json(), {
      status: 'succeeded', waited: 'succeeded', rows: [{label: '日本'}], cancellation: 'already_satisfied',
      events: ['connect', 'submit', 'status', 'wait', 'read', 'cancel', 'seal', 'release', 'close'],
    });
  } finally { await runtime.dispose(); }
});

test('Workerd returns the original fetch reader on refusal, cancellation and EOF', async () => {
  const link = '<https://original.invalid/data?per_page=2&page=2>; rel="next", ' +
    '<https://original.invalid/data?per_page=2&page=3>; rel="last"';
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {prepareWorkerdFetch} from './host-http.mjs';
      export default {async fetch() {
        const open = (headers = []) => {
          const controller = new AbortController();
          const request = new Request('https://original.invalid/data', {
            signal: controller.signal, redirect: 'manual',
          });
          return prepareWorkerdFetch(request, controller, Date.now() + 10000, 3, headers);
        };
        const stopped = open();
        const before = await stopped.cleanup();
        let refused = false;
        try { await stopped.invoke(); } catch { refused = true; }
        const partial = open();
        const first = (await partial.invoke()).body.getReader();
        const length = (await first.read()).value.length;
        const cancelled = await partial.cleanup();
        const again = await partial.cleanup();
        const outbound = globalThis.fetch;
        let eofReleases = 0;
        let eofBody;
        globalThis.fetch = async request => {
          const response = await outbound(request);
          const headers = new Headers(response.headers);
          headers.set('link', ${JSON.stringify(link)});
          headers.set('etag', 'W/"a,b"');
          const original = new Response(response.body, {status: response.status, headers});
          eofBody = original.body;
          const openReader = eofBody.getReader.bind(eofBody);
          eofBody.getReader = options => {
            const reader = openReader(options);
            const release = reader.releaseLock.bind(reader);
            reader.releaseLock = () => { eofReleases++; release(); };
            return reader;
          };
          return original;
        };
        const complete = open(['content-type', 'link', 'etag']);
        const reply = await complete.invoke();
        const reader = reply.body.getReader();
        const chunks = [];
        for (;;) {
          const item = await reader.read();
          if (item.done) break;
          if (!item.value.length || item.value.length > 3) throw new Error('ReadOutsideWindow');
          chunks.push(...item.value);
        }
        reader.releaseLock();
        let duplicate = false;
        try { await complete.invoke(); } catch { duplicate = true; }
        return Response.json({before, refused, length, cancelled, again, duplicate,
          body: new TextDecoder().decode(new Uint8Array(chunks)),
          link: reply.headers.get('link'), etag: reply.headers.get('etag'), combined: reply.headers.combined,
          status: reply.status, returned: await complete.cleanup(), eofReleases, eofLocked: eofBody.locked});
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const runtime = createTestRuntime(outputFiles[0].text, {expectedOutbound: 2});
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    assert.deepEqual(await response.json(), {before: true, refused: true, length: 3,
      cancelled: true, again: true, duplicate: true, body: 'outbound network forbidden by conformance harness',
      link, etag: 'W/"a,b"', combined: true, status: 503, returned: true,
      eofReleases: 1, eofLocked: false});
  } finally { await runtime.dispose(); }
});

type InstalledCases = typeof import('./installed-host.fixture.mjs');

function checkInstalledRuns(activation: Awaited<ReturnType<InstalledCases['exerciseProtected']>>,
  admission: Awaited<ReturnType<InstalledCases['exercise']>>) {
  assert.deepEqual(activation.beforeAllow, {starts: 0, cleanups: 0});
  assert.equal(activation.missing, 'LocalHostOpeningUnavailable');
  assert.equal(activation.lost, 'LocalHostOpeningUnavailable');
  assert.equal(activation.changed, 'LocalHostOpeningUnavailable');
  assert.equal(activation.first.code, 'ACTQL_E_ACCOUNT_DENIED');
  assert.deepEqual(activation.cold.saved, activation.first);
  assert.equal(activation.cold.next.code, 'ACTQL_E_ACCOUNT_DENIED');
  assert.notEqual(activation.cold.next.submissionRef.nonce, activation.first.submissionRef.nonce);
  assert.equal(activation.cold.next.submissionRef.epoch.authorityScopeCid,
    activation.first.submissionRef.epoch.authorityScopeCid);
  assert.deepEqual(activation.result.rows, [{n: 7}]);
  assert.deepEqual(activation.reopened, activation.result);
  assert.deepEqual(activation.starts, [{ref: activation.result.ref}]);
  assert.deepEqual(activation.failures, []);
  assert.equal(activation.cleanups.length, 1);
  assert.equal((activation.cleanups[0] as {resourceUsage: {attempts: string}}).resourceUsage.attempts, '1');
  const {original, reopened, starts, closed, foreign, maximumSeed} = admission;
  assert.equal(original.planning.accepted, true);
  assert.equal(original.planning.unsupportedVerified, false);
  assert.ok(original.planning.steps > 0);
  assert.equal(original.planning.starts, 0);
  assert.equal(original.aborted, 'SubmissionNotSent');
  assert.equal(original.stopped, 'SubmissionNotSent');
  assert.equal(original.startsBeforeSubmission, 0);
  assert.equal(original.siblingStarts, 1);
  assert.deepEqual(original.siblingRows, [{id: 8}, {id: 8}]);
  assert.equal(original.closeWhileLeased, 'ClientCleanupPending');
  assert.equal(original.durability, 'volatile');
  assert.equal(original.result.status, 'succeeded');
  assert.deepEqual(original.result.rows, [{n: 7}]);
  assert.deepEqual(original.result.sample, {state: 'forbidden'});
  assert.deepEqual(reopened.result, original.result);
  assert.deepEqual(reopened.submission, original.admission);
  for (const reply of [original.admission, reopened.lookup]) {
    assert.equal(reply.durability, 'volatile');
    assert.deepEqual(reply.ref, original.result.ref);
  }
  assert.equal(starts, 1);
  assert.equal(closed, 'ClientConnectionDenied');
  assert.equal(foreign, 'RunStateAccessDenied');
  assert.equal(maximumSeed.original.value.status, 'succeeded');
  assert.equal(maximumSeed.original.stop, 'confirmed');
  assert.deepEqual(maximumSeed.original.value.rows, [{id: 2}]);
  assert.deepEqual(maximumSeed.original.columns, [{name: 'id', type: 'number', nullable: false}]);
  assert.deepEqual(maximumSeed.original.tasks, [0]);
  assert.deepEqual(maximumSeed.reopened, maximumSeed.original);
  assert.deepEqual(maximumSeed.starts, [maximumSeed.original.value.ref]);
  assert.deepEqual(maximumSeed.returns.map(({ref}) => ref), maximumSeed.starts);
  const budget = Object.fromEntries(Object.entries(maximumSeed.returns[0].resourceUsage)
    .map(([name, value]) => [name, BigInt(value)]));
  assert.equal(budget.attempts, 1n);
  assert.equal(ledgerUsageSnapshotHasPendingResources(budget), false);
}

test('the installed SDK on Node enforces the same Worker Account, cancellation and reopening', async () => {
  const {workerdRuntimeOriginals} = await import('../../scripts/native-cli-default-assets.mjs');
  const originals = workerdRuntimeOriginals('a'.repeat(40));
  const {exerciseProtected, exercise} = await import('./installed-host.fixture.mjs');
  checkInstalledRuns(await exerciseProtected(originals), await exercise(originals));
});

test('the installed SDK on workerd reopens one volatile Run under a nested home and refuses another registration', async () => {
  const {workerdRuntimeOriginals} = await import('../../scripts/native-cli-default-assets.mjs');
  const originals = workerdRuntimeOriginals('a'.repeat(40));
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {installWorkersHost} from './installed-host.mjs';
      import exercise, {testInstallation, options, exerciseProtected} from './installed-host.fixture.mjs';
      import {workerdHttp} from './host-http.mjs';
      import {instantiate} from '../../_build/workers/modules/bridge.mjs';
      export default {async fetch(request) {
        if (request.method === 'GET') {
          const http = workerdHttp(instantiate({hashSeed: 1}));
          try {
            await http.prepareModel(new Uint8Array(), 1000, 2000, 4096, 4096);
            return Response.json({prepared: true});
          } catch (error) {
            return Response.json({code: error.code});
          }
        }
        if (new URL(request.url).pathname === '/exercise') return exercise.fetch(request);
        const originals = await request.json();
        if (new URL(request.url).pathname === '/protected') return Response.json(await exerciseProtected(originals));
        const path = new URL(request.url).pathname;
        const installation = testInstallation(originals, () => {});
        const storage = {...installation.storage, stateParent: path === '/replacement-runtime'
          ? installation.storage.stateParent : path};
        const open = installWorkersHost({...installation, storage});
        try {
          const owner = await open(path === '/replacement-runtime'
            ? {...options, installation: {directory: storage.stateParent,
              authorization: {runtime: {}}}}
            : options);
          await owner.close();
          return Response.json({opened: true});
        } catch (error) {
          return Response.json({code: error.code, pending: !!error.cleanupPending});
        }
      }};
    `},
    bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  const attempt = async (input: typeof originals, path: string) => {
    const response = await runtime.dispatchFetch('http://worker.test' + path, {method: 'POST', body: JSON.stringify(input)});
    if (!response.ok) assert.fail(await response.text());
    return response.json();
  };
  try {
    const refusal = {code: 'LocalHostOpeningUnavailable', pending: false};
    assert.deepEqual(await attempt({...originals, sha256: '0'.repeat(64)}, '/home/worker/state'), refusal);
    assert.deepEqual(await attempt(originals, '/missing/state'), refusal);
    assert.deepEqual(await attempt(originals, '/home/worker/state'), {opened: true});
    assert.deepEqual(await attempt({...originals, sourceSha: 'b'.repeat(40)}, '/home/worker/state'), refusal);
    assert.deepEqual(await attempt({...originals, wire: originals.wire + ' '}, '/home/worker/state'), refusal);
    for (const role of ['environment', 'registry', 'values', 'fragment', 'ordered']) {
      const changed = JSON.parse(originals.wire);
      const asset = changed.assets.find((entry: {role: string}) => entry.role === role);
      assert.ok(asset, role);
      const incomplete = JSON.stringify({...changed,
        assets: changed.assets.filter((entry: {role: string}) => entry.role !== role)});
      assert.deepEqual(await attempt({...originals, wire: incomplete,
        sha256: createHash('sha256').update(incomplete).digest('hex')}, '/home/worker/state'), refusal, role);
      asset.sha256 = '0'.repeat(64);
      const wire = JSON.stringify(changed);
      const sha256 = createHash('sha256').update(wire).digest('hex');
      assert.deepEqual(await attempt({...originals, wire, sha256}, '/home/worker/state'), refusal, role);
    }
    assert.deepEqual(await attempt(originals, '/replacement-runtime'),
      {code: 'ClientExecutionProfileUnsupported', pending: false});
    checkInstalledRuns(
      await attempt(originals, '/protected') as Awaited<ReturnType<InstalledCases['exerciseProtected']>>,
      await attempt(originals, '/exercise') as Awaited<ReturnType<InstalledCases['exercise']>>,
    );
    const unsupported = await runtime.dispatchFetch('http://worker.test/model');
    assert.deepEqual(await unsupported.json(), {code: 'MoonBitHostFailure'});
  } finally { await runtime.dispose(); }
});

function observeWorkerdJournal(): Plugin {
  return {
    name: 'observe-workerd-journal',
    setup(build) {
      const installedHttp = fileURLToPath(new URL('./host-http.mjs', import.meta.url));
      const observer = fileURLToPath(new URL('./installed-journal-observer.fixture.mjs', import.meta.url));
      build.onResolve({filter: /\/_build\/workers\/modules\/bridge\.mjs$/}, args =>
        args.importer === installedHttp ? {path: observer} : undefined);
    },
  };
}

test('installed Workerd refuses an independently produced Run without admission or physical start', async () => {
  const {workerdRuntimeOriginals} = await import('../../scripts/native-cli-default-assets.mjs');
  const originals = workerdRuntimeOriginals('a'.repeat(40));
  // The byte-exact independent producer output used by the original receiver probe.
  const material = await readFile(new URL('./fixtures/independent-run-materials.json', import.meta.url), 'utf8');
  assert.equal(createHash('sha256').update(material).digest('hex'),
    '06141e482b9ee4a8c59a6ac98ff1630cae619d0d9a367e5d466a14d44da3e687');
  const originalDefinitionCid = 'sha256:109652410d6a61af10c55151524c178fdfdcdc9550d9a784b9cd4fe516244998';
  const original = JSON.parse(material);
  assert.equal(original.run_id, 'original-run');
  const at = Date.parse(original.created_at) + 1000;
  assert.ok(Number.isFinite(at) && at < Date.parse(original.valid_until));

  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {installWorkersHost} from './installed-host.mjs';
      import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';
      import {observeJournalWrites} from './installed-journal-observer.fixture.mjs';

      export default {async fetch(request) {
        const {originals, material, originalDefinitionCid, at} = await request.json();
        const original = JSON.parse(material);
        const writes = [];
        const stopObserving = observeJournalWrites(namespace => writes.push(namespace));
        const starts = [];
        const installation = testInstallation(originals, (event, detail) => {
          if (event === 'physical_start_reserved') starts.push(detail.ref);
        });
        const open = installWorkersHost({...installation, now: () => at});
        try {
          const attempted = await session(await open(options), async client => {
            const submissionRef = client.newSubmission({nonce: 'raw-external-materials'});
            const code = await refusal(() => client.startSource(material, {format: 'json', submissionRef}));
            return {submissionRef, code, lookup: await client.lookupSubmission(submissionRef)};
          });
          const ref = {namespaceId: original.scope_id,
            authorityScopeCid: attempted.submissionRef.epoch.authorityScopeCid, runDefinitionCid: originalDefinitionCid};
          const reopened = await session(await open(options), async client => ({
            attachCode: await refusal(() => client.attach(ref)),
            lookup: await client.lookupSubmission(attempted.submissionRef),
          }));
          return Response.json({attempted, reopened, writes, starts});
        } finally {stopObserving();}
      }};
    `},
    bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
    plugins: [observeWorkerdJournal()],
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {
      method: 'POST', body: JSON.stringify({originals, material, originalDefinitionCid, at}),
    });
    if (!response.ok) assert.fail(await response.text());
    const {attempted, reopened, writes, starts} = await response.json();
    assert.equal(attempted.code, 'SubmissionNotAccepted');
    assert.equal(attempted.lookup.kind, 'not_accepted');
    assert.deepEqual(attempted.lookup.submissionRef, attempted.submissionRef);
    assert.equal(attempted.lookup.admission, undefined);
    assert.equal(reopened.attachCode, 'RunStateAccessDenied');
    assert.deepEqual(reopened.lookup, attempted.lookup);
    assert.ok(writes.includes('client_submitted_intents'), 'the refusal reached the original Journal');
    assert.ok(!writes.includes('client_runs'), 'no Run was admitted');
    assert.deepEqual(starts, []);
    assert.equal(runtime.outboundAttempts, 0);
  } finally {await runtime.dispose();}
});

test('installed Workerd preserves Native relation Results and isolates refused reads', async t => {
  const {workerdRuntimeOriginals} = await import('../../scripts/native-cli-default-assets.mjs');
  const {
    crossJoinRows, crossJoinLogicalResultCid, groupedJoinRows, groupedJoinLogicalResultCid,
    valuesDeriveRows, valuesDeriveLogicalResultCid,
  } = await import('../../scripts/fixtures/native-workerd-relations.mjs');
  const {outputFiles} = await build({
    entryPoints: [fileURLToPath(new URL('./installed-result-parity.fixture.mjs', import.meta.url))],
    bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
    plugins: [observeWorkerdJournal()],
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {
      method: 'POST', body: JSON.stringify(workerdRuntimeOriginals('a'.repeat(40))),
    });
    if (!response.ok) assert.fail(await response.text());
    const observed = await response.json() as
      Awaited<ReturnType<typeof import('./installed-result-parity.fixture.mjs').exerciseParity>>;
    const {valuesResult, crossResult, groupedResult, retry, directReturn, refs, capacity} = observed;
    for (const [actual, rows, logicalCid, tasks] of [
      [valuesResult, valuesDeriveRows, valuesDeriveLogicalResultCid, [0]],
      [crossResult, crossJoinRows, crossJoinLogicalResultCid, [0, 1, 2, 3]],
      [groupedResult, groupedJoinRows, groupedJoinLogicalResultCid, [0, 1, 2, 3, 4, 5]],
    ] as const) {
      assert.equal(actual.status.control?.physical_stop, 'confirmed');
      assert.deepEqual(actual.rows, rows);
      assert.deepEqual(actual.tasks, tasks);
      assert.ok(actual.publication?.artifact);
      assert.equal(actual.publication.artifact.actual_row_count, rows.length);
      assert.equal(actual.publication.artifact.result_artifact_cid, actual.artifactCid);
      assert.equal(actual.publication.artifact.logical_result_cid, logicalCid);
    }

    assert.notDeepEqual(refs.cross, refs.values);
    assert.deepEqual(retry.bounded, {code: 'ResultRetainedLimit', rowsYielded: 0});
    assert.deepEqual(retry.first, {done: false, value: crossJoinRows[0]});
    assert.deepEqual(retry.refused, {code: 'ResultReadUnknown', rowsYielded: 1});
    assert.equal(retry.delivery.kind, 'found');
    assert.equal(retry.delivery.record?.state, 'cancelled');
    assert.deepEqual(retry.originalDelivery, retry.delivery);
    assert.deepEqual(retry.siblingRows, valuesDeriveRows);
    assert.deepEqual(retry.rows, crossJoinRows);
    assert.deepEqual(directReturn.first, {done: false, value: crossJoinRows[0]});
    assert.deepEqual(directReturn.returned, {done: true});
    assert.deepEqual(directReturn.next, {done: true});
    assert.equal(directReturn.delivery.kind, 'found');
    assert.equal(directReturn.delivery.record?.state, 'cancelled');
    assert.equal(directReturn.snapshot.runId, crossResult.status.run_id);
    assert.equal(directReturn.snapshot.revision, crossResult.status.revision);
    assert.deepEqual(directReturn.snapshot.result.rows, crossJoinRows);
    assert.deepEqual(directReturn.snapshot.result.publication, crossResult.publication);
    for (const [state, original] of [[retry.statuses[0], crossResult.status], [retry.statuses[1], valuesResult.status]]) {
      assert.equal(state.run_id, original.run_id);
      assert.equal(state.revision, original.revision);
      assert.equal(state.status, 'succeeded');
      assert.equal(state.control?.physical_stop, 'confirmed');
    }
    assert.deepEqual(observed.startsBeforeRetry, [refs.values, refs.cross, refs.grouped]);
    assert.deepEqual(observed.startsAfterRetry, observed.startsBeforeRetry);

    assert.equal(capacity.status.status, 'failed');
    assert.equal(capacity.status.control?.physical_stop, 'confirmed');
    assert.equal(capacity.status.result_available, false);
    assert.equal(capacity.status.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
    assert.match(capacity.status.terminal_error?.message ?? '', /cause=rows\.row_limit\./);
    assert.deepEqual(capacity.refused, {code: 'ResultUnavailable', rowsYielded: 0});
    assert.equal(capacity.publication, null);
    assert.deepEqual(observed.starts, [...observed.startsBeforeRetry, refs.bounded]);
    assert.deepEqual(observed.returns.map(record => record.ref), observed.starts);
    assert.deepEqual(observed.returns.slice(0, 3).map(record => record.resourceUsage.attempts), ['1', '4', '6']);
    for (const {resourceUsage} of observed.returns) {
      assert.ok(BigInt(resourceUsage.attempts) > 0n);
      const counters = Object.fromEntries(Object.entries(resourceUsage).map(([key, value]) => [key, BigInt(value)]));
      assert.equal(ledgerUsageSnapshotHasPendingResources(counters), false);
    }

    await t.test('concurrent retries return a busy original Journal once without restarting the Run', async () => {
      const response = await runtime.dispatchFetch('http://worker.test/retry-close', {
        method: 'POST', body: JSON.stringify(workerdRuntimeOriginals('a'.repeat(40))),
      });
      assert.equal(response.status, 200, await response.clone().text());
      const value = await response.json() as
        Awaited<ReturnType<typeof import('./installed-result-parity.fixture.mjs').retryJournalClose>>;
      assert.equal(value.pending, 'ClientCleanupPending');
      assert.equal(value.fenced, 'ClientConnectionDenied');
      assert.deepEqual(value.before, {attempts: 1, returns: 0});
      assert.deepEqual(value.whileSiblingReturned, value.before);
      assert.notDeepEqual(value.independent.ref, value.original.ref);
      assert.deepEqual(value.independent.result.rows, valuesDeriveRows);
      assert.deepEqual(value.siblingStarts, [value.independent.ref]);
      assert.deepEqual(value.recovery, ['fulfilled', 'fulfilled']);
      assert.deepEqual(value.after, {attempts: 2, returns: 1});
      assert.deepEqual(value.restored, value.original);
      assert.deepEqual(value.original.result.rows, valuesDeriveRows);
      assert.deepEqual(value.starts, [value.original.ref]);
    });

    await t.test('the Workerd audit detects ambient traffic during the installed Plan even when caught', async () => {
      const prepare = async (candidate: typeof runtime, outbound?: 'unchecked' | 'caught') => {
        const reply = await candidate.dispatchFetch('http://worker.test/plan-audit', {
          method: 'POST', body: JSON.stringify({originals: workerdRuntimeOriginals('a'.repeat(40)), outbound}),
        });
        assert.equal(reply.status, 200, await reply.clone().text());
        return await reply.json() as {steps: readonly unknown[]; providerIo: number; plans: number; starts: unknown[]};
      };
      const expected = await prepare(runtime);
      assert.ok(expected.steps.length > 0);
      assert.equal(expected.providerIo, 0);
      assert.equal(expected.plans, 1);
      assert.deepEqual(expected.starts, []);
      assert.equal(runtime.outboundAttempts, 0);
      for (const outbound of ['unchecked', 'caught'] as const) {
        const injected = createTestRuntime(outputFiles[0].text);
        try {
          assert.deepEqual(await prepare(injected, outbound), expected, outbound);
          assert.equal(injected.outboundAttempts, 1, outbound);
        } finally {
          await assert.rejects(injected.dispose(), {code: 'UnexpectedOutbound'});
        }
      }
    });

    await t.test('both original Native named Results reopen through the same Workerd Run', async () => {
      const fixture = new URL('../../scripts/fixtures/named-result-publication.json', import.meta.url);
      const {aql, results, logicalResultCids} = JSON.parse(await readFile(fixture, 'utf8')) as {
        aql: string;
        results: Record<string, readonly unknown[]>;
        logicalResultCids: Record<string, string>;
      };
      const names = Object.keys(results);
      const reply = await runtime.dispatchFetch('http://worker.test/named-results', {
        method: 'POST', body: JSON.stringify({originals: workerdRuntimeOriginals('a'.repeat(40)), aql, names}),
      });
      if (!reply.ok) assert.fail(await reply.text());
      const {initial, discardedOriginalObservation, cold, denied, starts, startsAfterPlan, providerIo} = await reply.json() as
        Awaited<ReturnType<typeof import('./installed-named-results.fixture.mjs').reopenNamedResults>>;
      assert.equal(initial.status.status, 'succeeded');
      assert.equal(initial.status.control?.physical_stop, 'confirmed');
      assert.deepEqual(Object.keys(initial.status.result_availability ?? {}).sort(), names.sort());
      assert.deepEqual(Object.fromEntries(initial.results.map(result => [result.name, result.rows])), results);
      const actualLogicalCids = initial.results.map(({name, artifactCid, publication}) => {
        assert.ok(publication?.artifact);
        assert.equal(publication.artifact.result_artifact_cid, artifactCid);
        return [name, publication.artifact.logical_result_cid];
      });
      assert.deepEqual(Object.fromEntries(actualLogicalCids), logicalResultCids);
      assert.equal(new Set(initial.results.map(result => result.artifactCid)).size, names.length);
      assert.equal(discardedOriginalObservation, true);
      assert.equal(denied, 'RunStateAccessDenied');
      assert.deepEqual(cold.ref, initial.ref);
      assert.deepEqual(cold.results, initial.results);
      assert.equal(cold.status.run_id, initial.status.run_id);
      assert.equal(cold.status.revision, initial.status.revision);
      assert.equal(cold.status.status, initial.status.status);
      assert.deepEqual(cold.status.control, initial.status.control);
      assert.deepEqual(Object.keys(cold.status.result_availability ?? {}).sort(), names);
      assert.equal(startsAfterPlan, 0);
      assert.equal(providerIo, 0);
      assert.deepEqual(starts, [initial.ref]);
    });

    const {valuesDocument, countDocument, hundredOrderDocument, sumDocument, numericDocument} =
      await import('./fixtures/relation-documents.mjs');
    const nullable = [{id: 3}, {id: null}, {id: 3}, {id: 1}];
    for (const [name, document, expected] of [
      ['empty', valuesDocument([], true), []],
      ['measured-nullable', valuesDocument([{id: 7}, {id: null}, {id: 7}], true),
        [{id: 7}, {id: null}, {id: 7}]],
      ['nullable', valuesDocument(nullable, true), nullable],
      ['count', countDocument(), [{region: 'east', order_count: 2}, {region: 'west', order_count: 1}]],
      ['hundred', hundredOrderDocument(), [{region: 'central', order_count: 10}, {region: 'east', order_count: 10},
        {region: 'north', order_count: 11}, {region: 'south', order_count: 10}, {region: 'west', order_count: 10}]],
      ['sum', sumDocument(), [{region: 'east', order_count: 2, total: 100}, {region: 'west', order_count: 1, total: 60}]],
      ['plain-count', numericDocument('count'), [{total: 2}]],
      ['plain-sum', numericDocument(), [{total: 3}]],
    ] as const) await t.test(name, async () => {
      const reply = await runtime.dispatchFetch('http://worker.test/reopen', {
        method: 'POST', body: JSON.stringify({originals: workerdRuntimeOriginals('a'.repeat(40)), document}),
      });
      if (!reply.ok) assert.fail(name + ' ' + await reply.text());
      const {original, discardedOriginalObservation, restored, starts} = await reply.json() as
        Awaited<ReturnType<typeof import('./installed-result-parity.fixture.mjs').reopenRelation>>;
      assert.deepEqual(original.result.rows, expected, name);
      const artifact = original.result.publication?.artifact;
      assert.ok(artifact, name);
      assert.equal(artifact.actual_row_count, expected.length, name);
      assert.equal(artifact.result_artifact_cid, original.result.artifactCid, name);
      assert.match(artifact.logical_result_cid, /^sha256:[0-9a-f]{64}$/, name);
      if (name === 'empty' || name === 'measured-nullable' || name === 'nullable') {
        assert.deepEqual(original.result.columns, [{name: 'id', type: 'number', nullable: true}]);
      }
      assert.equal(discardedOriginalObservation, true, name);
      assert.equal(restored.denied, 'RunStateAccessDenied', name);
      assert.deepEqual(restored.publicationFromJournal, original.result.publication, name);
      assert.deepEqual(restored.snapshot, original, name);
      assert.deepEqual(starts, [original.ref], name);
    });
  } finally {await runtime.dispose();}
});

test('a separately staged installed Workerd Host reads its original Run', async t => {
  const stage = await mkdtemp(join(tmpdir(), 'actql-installed-worker-'));
  t.after(() => rm(stage, {recursive: true, force: true}));
  const hostPath = join(stage, 'installed-host.mjs');
  const entryPath = join(stage, 'consumer.mjs');
  const toolchain = {bundle: true, platform: 'browser', format: 'esm',
    target: 'es2022', minify: true, write: false, metafile: true} as const;
  const host = await build({
    ...toolchain,
    entryPoints: [fileURLToPath(new URL('./installed-host.mjs', import.meta.url))],
    outfile: hostPath,
  });
  assert.deepEqual(Object.values(host.metafile.outputs).flatMap(output => output.imports), []);
  const hostInputs = Object.keys(host.metafile.inputs);
  for (const input of hostInputs) {
    assert.doesNotMatch(input, /(?:^|\/)(?:fixtures|node_modules)(?:\/|$)|\bworkers_conformance\b|\.fixture\.mjs$/);
  }
  for (const retired of ['adapters/host-common/runtime-core.mjs',
    'adapters/workers/finite.mjs', 'adapters/workers/finite-runtime.mjs']) {
    assert.ok(!hostInputs.includes(retired), retired);
  }
  const consumer = await build({
    ...toolchain,
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {reopenRelation} from './installed-result-parity.fixture.mjs';
      export default {async fetch(request) {
        return Response.json(await reopenRelation(await request.json()));
      }};
    `},
    outfile: entryPath,
    plugins: [{
      name: 'staged-installed-host',
      setup(build) {
        build.onResolve({filter: /^\.\/installed-host\.mjs$/}, ({path}) => ({path, external: true}));
      },
    }],
  });
  const consumerImports = Object.values(consumer.metafile.outputs).flatMap(output => output.imports);
  assert.deepEqual(new Set(consumerImports.map(entry => entry.path)), new Set(['./installed-host.mjs']));
  const component = host.outputFiles[0].contents;
  const {workerdRuntimeOriginals} = await import('../../scripts/native-cli-default-assets.mjs');
  const {valuesDocument} = await import('./fixtures/relation-documents.mjs');
  const originals = workerdRuntimeOriginals('a'.repeat(40));
  const rows = [{id: 3}, {id: null}, {id: 3}, {id: 1}];
  const inputPath = join(stage, 'original.json');
  await Promise.all([
    writeFile(hostPath, component),
    writeFile(entryPath, consumer.outputFiles[0].contents),
    writeFile(inputPath, JSON.stringify({originals, document: valuesDocument(rows, true)})),
  ]);
  const staged = await readFile(hostPath);
  assert.equal(staged.length, component.length);
  assert.equal(createHash('sha256').update(staged).digest('hex'),
    createHash('sha256').update(component).digest('hex'));
  const runtime = createTestRuntime({modulesRoot: stage, modules: [
    {type: 'ESModule', path: entryPath},
    {type: 'ESModule', path: hostPath},
  ]});
  try {
    const response = await runtime.dispatchFetch('http://worker.test/reopen', {
      method: 'POST', body: await readFile(inputPath, 'utf8'),
    });
    assert.equal(response.status, 200, await response.clone().text());
    const {original, restored, starts} = await response.json() as
      Awaited<ReturnType<typeof import('./installed-result-parity.fixture.mjs').reopenRelation>>;
    assert.deepEqual(original.result.rows, rows);
    assert.deepEqual(original.result.columns, [{name: 'id', type: 'number', nullable: true}]);
    assert.equal(restored.denied, 'RunStateAccessDenied');
    assert.deepEqual(restored.snapshot, original);
    assert.deepEqual(starts, [original.ref]);
  } finally {await runtime.dispose();}
});

test('Workerd disconnect or cancellation during BYOB never adopts a partial response', async () => {
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {prepareWorkerdFetch} from './host-http.mjs';
      async function interrupt(mode) {
        const disconnected = mode.startsWith('disconnect');
        const failure = new Error('OriginalStreamDisconnected');
        let pending, sever, pulls = 0, releases = 0, cancellations = 0, cancelCalls = 0;
        const waiting = new Promise(resolve => { pending = resolve; });
        const stream = new ReadableStream({
          type: 'bytes',
          pull(controller) {
            if (++pulls === 1) controller.enqueue(new Uint8Array([7, 8]));
            else {
              sever = () => controller.error(failure);
              pending();
            }
          },
          cancel() {
            cancellations++;
            if (mode === 'cancel-fails') throw new Error('Unconfirmed');
          },
        });
        const response = new Response(stream);
        const open = response.body.getReader.bind(response.body);
        response.body.getReader = options => {
          const original = open(options);
          const release = original.releaseLock.bind(original);
          const cancel = original.cancel.bind(original);
          original.releaseLock = () => { releases++; release(); };
          original.cancel = () => {
            cancelCalls++;
            return mode === 'disconnect-other-cancel-error'
              ? Promise.reject(new Error(failure.message)) : cancel();
          };
          return original;
        };
        const cancelBody = response.body.cancel.bind(response.body);
        response.body.cancel = () => { cancelCalls++; return cancelBody(); };
        globalThis.fetch = async () => response;
        const controller = new AbortController();
        const request = new Request('https://original.invalid/', {signal: controller.signal});
        const port = prepareWorkerdFetch(request, controller, Date.now() + 10000, 2, []);
        const reader = (await port.invoke()).body.getReader();
        const first = await reader.read();
        const result = reader.read().then(item => item.done ? first.value.length : -1, error => {
          if (disconnected ? error !== failure : error.message !== 'OriginalHttpStopped') throw error;
          return 0;
        }).finally(() => {
          if (!disconnected || mode === 'disconnect-released-reader') reader.releaseLock();
        });
        await waiting;
        if (disconnected) {
          sever();
          await result;
        }
        const stopped = await port.cleanup();
        return {first: first.value.length, adopted: await result, stopped, again: await port.cleanup(),
          locked: response.body.locked, releases, cancellations, cancelCalls};
      }
      export default {async fetch() {
        const cases = ['cancel-succeeds', 'cancel-fails', 'disconnect-with-reader',
          'disconnect-released-reader', 'disconnect-other-cancel-error'];
        const observed = {};
        for (const mode of cases) observed[mode] = await interrupt(mode);
        return Response.json(observed);
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    if (!response.ok) assert.fail(await response.text());
    const expected = (stopped: boolean, cancellations: number) => ({
      first: 2, adopted: 0, stopped, again: stopped, locked: false, releases: 1, cancellations, cancelCalls: 1,
    });
    assert.deepEqual(await response.json(), {
      'cancel-succeeds': expected(true, 1),
      'cancel-fails': expected(false, 1),
      'disconnect-with-reader': expected(true, 0),
      'disconnect-released-reader': expected(true, 0),
      'disconnect-other-cancel-error': expected(false, 0),
    });
  } finally { await runtime.dispose(); }
});

test('Workerd uses the generated SDK bounds at the edge of the wire', async () => {
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {checkpointCandidateLimits, originalHttpDeadline, validClientBody} from '@actql/client-wire';
      import {signedAnswer} from '../../packages/sdk/checkpoints.mjs';
      export default {async fetch() {
        const connection = {mode: 'remote', owner: 'remote', consentRefs: [], runners: []};
        const page = {connection, after: 'c'.repeat(512), limit: 100};
        const review = {connection, checkpointCid: 'sha256:' + 'a'.repeat(64), maxBytes: 1048576};
        const items = Array.from({length: 17}, (_, index) => ({
          checkpointCid: 'sha256:' + index.toString(16).padStart(64, '0'),
          resolutionWire: '{}', approvalEvidenceWire: '',
        }));
        const ref = {namespaceId: 'namespace-a', authorityScopeCid: review.checkpointCid,
          runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
        const description = {connection, ref, resultName: 'answer', attemptId: 'observed',
          format: 'json', maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64};
        let signatures = 0;
        const signer = {keyId: 'fixture-key', reviewerId: 'fixture-reviewer', sign: () => {signatures++;}};
        const candidate = await Promise.all([16382, 16383].map(length =>
          signedAnswer('x'.repeat(length), 'rejected', signer, '2026-11-18T01:00:00.000Z')
            .then(() => 'signed', error => error.cause?.code)));
        return Response.json({
          page: [page, {...page, limit: 101}, {...page, after: page.after + 'c'}]
            .map(input => validClientBody('checkpoints', input)),
          review: [review, {...review, maxBytes: 1048577}]
            .map(input => validClientBody('checkpoint-review', input)),
          timers: [109, 110, 111].map(expiry => originalHttpDeadline(100, expiry, 10, true)),
          resolve: [items.slice(0, 16), items].map(items => validClientBody('resolve', {connection, items})),
          describe: [description, ...['maxWireBytes', 'maxNodes', 'maxDepth'].map(field =>
            ({...description, [field]: description[field] + 1}))]
            .map(input => validClientBody('result-describe', input)),
          candidate, signatures, candidateLimits: checkpointCandidateLimits,
        });
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), {
      page: [true, false, false], review: [true, false],
      timers: [{remaining: 9, keyed: true}, {remaining: 10, keyed: false}, {remaining: 10, keyed: false}],
      resolve: [true, false], describe: [true, false, false, false],
      candidate: ['InvalidShape', 'Encoding'], signatures: 0,
      candidateLimits: {maxWireBytes: 16384, maxNodes: 16384, maxDepth: 64},
    });
  } finally { await runtime.dispose(); }
});

test('Workerd returns the reader when a bounded response overflows and disconnects', async () => {
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {prepareWorkerdFetch} from './host-http.mjs';

      async function overflow(mode) {
        const failure = new Error('OriginalStreamDisconnected');
        let pulls = 0, releases = 0, cancellations = 0, cancelCalls = 0, sever;
        let lockedWhenCancelSettled = null;
        const body = new ReadableStream({
          type: 'bytes',
          pull(controller) {
            if (++pulls > 2) throw new Error('ReadAfterBodyLimit');
            controller.enqueue(new Uint8Array([7, 8]));
            if (mode === 'eof') controller.close();
            sever = () => controller.error(failure);
            if (pulls === 2 && (mode === 'disconnect' || mode === 'different-cancel-error')) sever();
          },
          cancel() {
            cancellations++;
            if (mode === 'cancel-fails') throw new Error('Unconfirmed');
          },
        });
        const response = new Response(body);
        const open = response.body.getReader.bind(response.body);
        response.body.getReader = options => {
          const original = open(options);
          const release = original.releaseLock.bind(original);
          const cancel = original.cancel.bind(original);
          original.releaseLock = () => { releases++; release(); };
          original.cancel = async () => {
            cancelCalls++;
            try {
              if (mode === 'during-cancel') sever();
              if (mode === 'different-cancel-error') throw new Error(failure.message);
              if (mode === 'release-error') throw new Error('CancellationRefusedBeforeUnlock');
              await cancel();
            } finally {
              lockedWhenCancelSettled = response.body.locked;
            }
          };
          return original;
        };
        const cancel = response.body.cancel.bind(response.body);
        let bodyCancelCalls = 0;
        response.body.cancel = () => { bodyCancelCalls++; return cancel(); };
        globalThis.fetch = async () => response;
        const controller = new AbortController();
        const request = new Request('https://original.invalid/', {signal: controller.signal});
        const port = prepareWorkerdFetch(request, controller, Date.now() + 10000, 3, []);
        const reader = (await port.invoke()).body.getReader();
        const first = (await reader.read()).value.length;
        const lastRead = await reader.read();
        const last = lastRead.done ? 0 : lastRead.value.length;
        if (!lastRead.done && first + last <= 3) throw new Error('ExpectedBodyLimit');
        reader.releaseLock();
        const heldUntilCancel = response.body.locked;
        if (mode === 'after-return') sever();
        const [stopped, again] = await Promise.all([port.cleanup(), port.cleanup()]);
        return {first, last, pulls, releases, cancellations, cancelCalls, bodyCancelCalls,
          stopped, again, heldUntilCancel, lockedWhenCancelSettled, locked: response.body.locked};
      }

      export default {async fetch() {
        const results = {};
        for (const mode of ['plain', 'disconnect', 'after-return', 'during-cancel', 'eof', 'cancel-fails',
          'different-cancel-error', 'release-error']) {
          results[mode] = await overflow(mode);
        }
        return Response.json(results);
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    if (!response.ok) assert.fail(await response.text());
    const expected = (stopped: boolean, cancellations: number) => ({
      first: 2, last: 2, pulls: 2, releases: 1, cancellations, cancelCalls: 1, bodyCancelCalls: 0,
      stopped, again: stopped, heldUntilCancel: true, lockedWhenCancelSettled: true, locked: false,
    });
    assert.deepEqual(await response.json(), {
      plain: expected(true, 1),
      disconnect: expected(true, 0),
      'after-return': expected(true, 0),
      'during-cancel': expected(true, 0),
      eof: {...expected(true, 0), last: 0, pulls: 1, cancelCalls: 0, heldUntilCancel: false,
        lockedWhenCancelSettled: null},
      'cancel-fails': expected(false, 1),
      'different-cancel-error': expected(false, 0),
      'release-error': expected(false, 0),
    });
  } finally { await runtime.dispose(); }
});

test('Workerd returns a response that arrives after cleanup starts', async () => {
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {prepareWorkerdFetch} from './host-http.mjs';

      async function stopBeforeResponse(mode) {
        const disconnected = new Error('OriginalStreamDisconnected');
        const controller = new AbortController();
        const pending = Promise.withResolvers();
        const stopped = Promise.withResolvers();
        controller.signal.addEventListener('abort', () => stopped.resolve(), {once: true});
        let fetches = 0, pulls = 0, cancels = 0, readerCancels = 0, releases = 0;
        const response = new Response(new ReadableStream({
          type: 'bytes',
          start(source) {
            if (mode === 'disconnect' || mode === 'different-error') source.error(disconnected);
          },
          pull() { pulls++; },
          cancel() {
            cancels++;
            if (mode === 'cancel-fails') throw new Error('OriginalCancelFailed');
          },
        }));
        const open = response.body.getReader.bind(response.body);
        response.body.getReader = selection => {
          const reader = open(selection);
          const cancel = reader.cancel.bind(reader);
          const release = reader.releaseLock.bind(reader);
          reader.cancel = () => {
            readerCancels++;
            if (mode === 'different-error') return Promise.reject(new Error(disconnected.message));
            return cancel();
          };
          reader.releaseLock = () => { releases++; release(); };
          return reader;
        };
        globalThis.fetch = () => { fetches++; return pending.promise; };
        const request = new Request('https://original.invalid/', {signal: controller.signal});
        const port = prepareWorkerdFetch(request, controller, Date.now() + 10000, 3, []);
        const invoked = port.invoke().then(() => 'adopted', error => error.message);
        const first = port.cleanup();
        const second = port.cleanup();
        await stopped.promise;
        pending.resolve(response);
        return {invoked: await invoked, cleanup: await Promise.all([first, second]), fetches, pulls, cancels,
          readerCancels, releases, locked: response.body.locked};
      }

      export default {async fetch() {
        const results = {};
        for (const mode of ['cancelled', 'disconnect', 'different-error', 'cancel-fails']) {
          results[mode] = await stopBeforeResponse(mode);
        }
        return Response.json(results);
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    if (!response.ok) assert.fail(await response.text());
    const expected = (stopped: boolean, cancels: number) => ({
      invoked: 'OriginalHttpStopped', cleanup: [stopped, stopped], fetches: 1, pulls: 0, cancels,
      readerCancels: 1, releases: 1, locked: false,
    });
    assert.deepEqual(await response.json(), {
      cancelled: expected(true, 1),
      disconnect: expected(true, 0),
      'different-error': expected(false, 0),
      'cancel-fails': expected(false, 1),
    });
    assert.equal(runtime.outboundAttempts, 0);
  } finally { await runtime.dispose(); }
});
