import assert from 'node:assert/strict';
import test from 'node:test';
import {execFileSync} from 'node:child_process';
import {createServer} from 'node:https';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {connect, open} from '../../packages/node/index.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {openInstalledRemoteHttpHost as openPublicHttpHost} from '../../packages/local-node/http-host.mjs';

const expected = JSON.parse(await readFile(new URL('./fixtures/read-121.expected.json', import.meta.url), 'utf8'));
const fixture = fileURLToPath(new URL('./client-values-row-limit.fixture.mjs', import.meta.url));

function adopt(directory, policy) {
  const packedAdopter = process.env.ACTQL_TEST_VALUES_HOST_ADOPTER;
  const adopter = packedAdopter ??
    fileURLToPath(new URL('./fixtures/adopted-values-host.mjs', import.meta.url));
  const runtime = packedAdopter === undefined
    ? fileURLToPath(new URL('../../packages/local-node/_build/local-runtime/', import.meta.url))
    : fileURLToPath(new URL('./_build/local-runtime/', import.meta.resolve('@actql/local-node/http-host')));
  return execFileSync(process.execPath, [adopter, directory, JSON.stringify(policy), runtime],
    {encoding: 'utf8', timeout: 15000});
}

async function prepareRestart(directory, entrance) {
  const accountFile = adopt(join(directory, 'host'),
    {configuredHttps: entrance === 'https', resultNames: ['answer'], valuesMaxRows: 121});
  if (entrance === 'https') await fixtureCertificates(directory);
  return accountFile;
}

async function invoke(directory, facts, phase) {
  try {
    const log = execFileSync(process.execPath, [fixture, JSON.stringify(facts)], {timeout: 20000, stdio: 'pipe', encoding: 'utf8'});
    await writeFile(join(directory, `${phase}.log`), log);
  } catch (error) {
    const log = `${error.stdout ?? ''}\n${error.stderr ?? ''}`;
    await writeFile(join(directory, `${phase}.log`), log);
    throw new Error(`${error.code ?? 'InstalledReadFailed'}: ${log}`, {cause: error});
  }
}

test('caller-supplied Values row limits are refused before installing a Host', async () => {
  for (const valuesMaxRows of [121, null, 0, -1, 1.5, 2147483648, Number.MAX_SAFE_INTEGER, NaN, Infinity, '121']) {
    await assert.rejects(connect({mode: 'local', owner: 'local',
      installation: {valuesMaxRows}}), {code: 'ClientExecutionProfileUnsupported'});
  }
  await assert.rejects(openPublicHttpHost({directory: '/unused',
    authenticate: () => 'operator', valuesMaxRows: 121,
    authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: () => undefined}}), {message: 'InvalidInstalledRemoteHost'});
});

test('Local and HTTPS reject memory and work overrides before opening', async () => {
  const directory = '/unused';
  for (const override of [
    {requestMemory: {retainedBytes: -1, executionBytes: 64}},
    {requestMemory: {retainedBytes: 268435456, executionBytes: 268435456}},
    {sourceFreeMaxWork: 30000000},
  ]) {
    await assert.rejects(connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, ...override}}),
    {code: 'ClientExecutionProfileUnsupported', cause: 'installation.' + Object.keys(override)[0]});
    await assert.rejects(openPublicHttpHost({directory, ...override,
      authenticate: () => 'operator',
      authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: () => Buffer.from('{}')}}), {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
  }
});

test('HTTPS fixes options once and checks body bounds before initial authorization', async () => {
  let calls = 0;
  const authorization = {principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount(principal) {assert.equal(principal, 'operator'); calls++; return undefined;}};
  const options = {directory: '/unused', authenticate: () => 'operator', authorization};
  const invalid = {name: 'TypeError', message: 'InvalidInstalledRemoteHost'};
  for (const maxRequestBytes of [0, -1, 1.5, 2147483519, NaN, Infinity, null, '1', 1n]) {
    await assert.rejects(openPublicHttpHost({...options, maxRequestBytes}), invalid);
  }
  await assert.rejects(openPublicHttpHost({...options, [Symbol()]: true}), invalid);
  await assert.rejects(openPublicHttpHost({...options,
    authorization: Object.defineProperty({...authorization}, 'directory', {value: '/unused'})}), invalid);
  for (const fields of [{directory: ''}, {workspaceId: null}, {authenticate: undefined},
    {loopbackHttp: 1}, {authorization: null}]) {
    await assert.rejects(openPublicHttpHost({...options, ...fields}), invalid);
  }
  for (const fields of [{principal: undefined}, {connection: 1}, {realization: null},
    {currentAccount: {}}, {decide: null}]) {
    await assert.rejects(openPublicHttpHost({...options, authorization: {...authorization, ...fields}}), invalid);
  }
  assert.equal(calls, 0);
  for (const maximum of [undefined, 1, 2147483518]) {
    const reads = new Map();
    const once = {get(target, key) {
      assert.equal(reads.has(key), false, String(key));
      reads.set(key, true);
      return Reflect.get(target, key);
    }};
    await assert.rejects(openPublicHttpHost(new Proxy({...options, maxRequestBytes: maximum,
      authorization: new Proxy(authorization, once)}, once)),
    {name: 'TypeError', message: 'InvalidRemoteHostAuthorization'});
  }
  assert.equal(calls, 3);
});

test('HTTPS passes Host capacity and registered transport to the installed options check', async () => {
  const options = {directory: '/unused', authenticate: () => 'operator',
    authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: () => Buffer.from('{}')}};
  await assert.rejects(openPublicHttpHost({...options, hostCapacityPolicy: null}),
    {code: 'InvalidInstalledHostCapacityPolicy', cause: 'installation.hostCapacityPolicy'});
  await assert.rejects(openPublicHttpHost({...options, llm: {transport() {assert.fail('unregistered');}}}),
    {code: 'ClientExecutionProfileUnsupported', cause: 'installation.llm'});
});

// This is policy configuration plus a real small Run, not a 100k-row workload.
for (const valuesMaxRows of [10001, 100000]) {
  test(`Local uses an adopted ${valuesMaxRows}-row Values policy for a single-task Run`, async () => {
    const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-values-policy-',
      label: 'public Values policy configuration'});
    const directory = join(scratch.path, 'host');
    adopt(directory, {resultNames: ['answer'], valuesMaxRows});
    let client;
    try {
      client = await connect({mode: 'local', owner: 'local', installation: {directory}});
      const rows = Array.from({length: 101}, (_, id) => ({id}));
      const run = await client.start({version: 'actql/0.1', id: 'values-policy',
        stages: [{id: 'main', inputs: {}, steps: [{as: 'input', values: {
          schema: {id: {type: 'number', nullable: false}}, rows,
        }}], results: {rows: {from: 'input', fields: ['id']}}}],
        results: {answer: {from: {stage: 'main', result: 'rows'}}}});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), rows);
    } finally {
      await client?.close();
    }
    scratch.passed();
  });
  test(`HTTPS uses an adopted ${valuesMaxRows}-row Values policy for a single-task Run`, async () => {
    const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-http-values-policy-',
      label: 'HTTP Values policy configuration'});
    const directory = join(scratch.path, 'host');
    const accountFile = adopt(directory, {configuredHttps: true, resultNames: ['answer'], valuesMaxRows});
    const account = await readFile(accountFile);
    const {ca, cert, key} = await fixtureCertificates(scratch.path);
    const trust = getCACertificates('default');
    setDefaultCACertificates([...trust, ca.toString('utf8')]);
    let host, server, client;
    try {
      host = await openPublicHttpHost({directory,
        authenticate: header => header === 'Bearer values-policy' ? 'operator' : undefined,
        authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
          currentAccount: principal => principal === 'operator' ? account : undefined}});
      server = createServer({key, cert}, host.handler);
      await new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(0, '127.0.0.1', resolve);
      });
      client = await connect({mode: 'remote', token: 'values-policy',
        endpoint: `https://127.0.0.1:${server.address().port}/`});
      // A default policy allows at most 100 Values rows. Exercise the selected
      // policy without materializing its maximum.
      const rows = Array.from({length: 101}, (_, id) => ({id}));
      const run = await client.start({version: 'actql/0.1', id: 'values-policy',
        stages: [{id: 'main', inputs: {}, steps: [{as: 'input', values: {
          schema: {id: {type: 'number', nullable: false}}, rows,
        }}], results: {rows: {from: 'input', fields: ['id']}}}],
        results: {answer: {from: {stage: 'main', result: 'rows'}}}});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), rows);
    } finally {
      try {await client?.close();}
      finally {
        if (server !== undefined) {
          server.closeAllConnections();
          await new Promise(resolve => server.close(resolve));
        }
        try {await host?.close();}
        finally {setDefaultCACertificates(trust);}
      }
    }
    scratch.passed();
  });
}

test('public open runs a source-free Task and reads the same Run after reopening', async () => {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-source-free-task-',
    label: 'installed source-free Task'});
  const directory = join(scratch.path, 'host');
  adopt(directory, {resultNames: ['main'], maxArtifactRows: 10000, resultBytes: 1048576,
    sourceFreeMaxWork: 30000000, requestMemory: {retainedBytes: 1073741824, executionBytes: 1073741824}});
  const digits = Array.from({length: 10}, (_, n) => `SELECT ${n} AS n`).join(' UNION ALL ');
  const source = `WITH d AS (${digits}) SELECT 0 AS n FROM d a CROSS JOIN d b CROSS JOIN d c CROSS JOIN d e WHERE a.n + 10*b.n + 100*c.n + 1000*e.n < 9999`;
  const options = {stateDir: directory};
  const rows = Array.from({length: 9999}, () => ({n: 0}));
  let client = await open(options);
  let ref;
  try {
    const run = await client.startSource(source, {format: 'sql'});
    const settled = await run.wait({signal: AbortSignal.timeout(20000)});
    assert.equal(settled.status, 'succeeded');
    assert.deepEqual(settled.next_action.results, ['main']);
    assert.deepEqual(await run.result('main').all(), rows);
    ref = run.ref;
  } finally {
    await client.close();
  }
  client = await open(options);
  try {
    const saved = await client.attach(ref);
    assert.deepEqual(saved.ref, ref);
    assert.deepEqual(await saved.result('main').all(), rows);
  } finally {
    await client.close();
  }
  scratch.passed();
});

test('an adopted Result payload limit retains a failed Run for cold reads', async () => {
  const digits = Array.from({length: 10}, (_, n) => `SELECT ${n} AS n`).join(' UNION ALL ');
  await checkPayloadRefusal(`WITH d AS (${digits}) SELECT 0 AS n FROM d a CROSS JOIN d b CROSS JOIN d c`, 'sql', 'main');
});

test('a single oversized cell retains the same byte refusal for cold reads', async () => {
  await checkPayloadRefusal(`SELECT 42 AS id, '${'x'.repeat(2048)}' AS note
|> RESULT answer;`, 'aql-text', 'answer');
});

async function checkPayloadRefusal(source, format, resultName) {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-values-payload-limit-',
    label: 'installed Result payload limit'});
  const directory = join(scratch.path, 'host');
  adopt(directory, {resultNames: [resultName], maxArtifactRows: 10000, resultBytes: 1024});
  let client = await open({stateDir: directory});
  let ref, finalStatus;
  try {
    const run = await client.startSource(source, {format});
    ref = run.ref;
    finalStatus = await run.wait({signal: AbortSignal.timeout(20000)});
    assert.equal(finalStatus.status, 'failed');
    assert.equal(finalStatus.control.physical_stop, 'confirmed');
    assert.equal(finalStatus.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
    assert.equal(finalStatus.result_availability[resultName].state, 'unavailable');
    assert.match(finalStatus.terminal_error?.message ?? '', /byte limit of 1024/u);
  } finally {
    await client.close();
  }
  client = await open({stateDir: directory});
  try {
    const saved = await client.attach(ref);
    assert.deepEqual(await saved.status(), finalStatus);
    await assert.rejects(saved.result(resultName).all(), {code: 'ResultUnavailable'});
  } finally {
    await client.close();
  }
  scratch.passed();
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: installed 121-row Run keeps a 120-row prefix distinct from its original Delivery receipt across process restart`,
    {timeout: 40000}, async () => {
      const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-installed-read-prefix-',
        label: `${entrance} installed interrupted read recovery`});
      const directory = scratch.path;
      const accountFile = await prepareRestart(directory, entrance);
      const initialOutput = join(directory, 'initial.json');
      await invoke(directory, {directory, entrance, accountFile, output: initialOutput, interruptAfterRows: 120}, 'initial');
      // The original Host and execution process have exited before recovery.
      const initial = JSON.parse(await readFile(initialOutput, 'utf8'));
      assert.notEqual(initial.pid, process.pid);
      assert.equal(initial.status.status, 'succeeded');
      assert.equal(initial.starts, 1);
      assert.deepEqual(initial.rows, expected.slice(0, 120));
      assert.equal(initial.rowsYielded, 120);
      assert.equal(initial.readState, 'prefix');
      assert.equal(initial.attempts.length, 1);
      assert.equal(initial.grants.length, 1);
      assert.equal(initial.grants[0].max_uses, 1);
      assert.deepEqual(JSON.parse(await readFile(join(directory, 'submission-ref.json'), 'utf8')),
        initial.submissionRef);
      const originalAttemptId = initial.attempt.attempt.attempt_id;
      const restoredOutput = join(directory, 'restored.json');
      await invoke(directory, {directory, entrance, accountFile, output: restoredOutput, ref: initial.ref,
        submissionRef: initial.submissionRef, originalAttemptId}, 'restored');
      const restored = JSON.parse(await readFile(restoredOutput, 'utf8'));
      assert.notEqual(restored.pid, process.pid);
      assert.deepEqual(restored.ref, initial.ref);
      assert.deepEqual(restored.request.submissionRef, initial.submissionRef);
      assert.deepEqual(restored.request.admission.ref, initial.ref);
      assert.equal(restored.status.status, 'succeeded');
      assert.equal(restored.starts, 0);
      assert.deepEqual(restored.lookupBefore, initial.admissions);
      assert.deepEqual(restored.lookupAfter, restored.lookupBefore);
      assert.deepEqual(restored.originalFirst.attempt, initial.attempt.attempt);
      assert.deepEqual(restored.originalSecond, restored.originalFirst);
      assert.deepEqual(restored.originalAfterRead, restored.originalFirst);
      // The transport can finish before a consumer stops at row 120. Only the
      // Owner's durable record and receipt establish that Delivery's outcome;
      // the consumer's prefix is never upgraded to a complete read.
      assert.ok(['succeeded', 'failed', 'cancelled'].includes(restored.originalFirst.record.state));
      assert.equal(restored.originalFirst.hostReleaseReceipt !== null,
        restored.originalFirst.record.state === 'succeeded');
      assert.deepEqual(restored.rows, expected);
      assert.equal(restored.rowsYielded, 121);
      assert.equal(restored.readState, 'complete');
      assert.deepEqual(restored.description.columns, [{name: 'id', contract: {type: 'number', nullable: false}}]);
      assert.equal(restored.attempt.record.state, 'succeeded');
      assert.notEqual(restored.attempt.hostReleaseReceipt, null);
      assert.notEqual(restored.attempt.attempt.attempt_id, originalAttemptId);
      assert.notEqual(restored.attempt.attempt.result_read_grant_cid,
        initial.attempt.attempt.result_read_grant_cid);
      for (const key of ['run_definition_cid', 'result_name', 'result_manifest_cid',
        'result_artifact_cid', 'serialization_contract_cid']) {
        assert.equal(restored.attempt.attempt[key], initial.attempt.attempt[key], key);
      }
      assert.equal(restored.attempts.length, 2);
      assert.ok(restored.attempts.includes(initial.attempts[0]));
      assert.equal(new Set(restored.grants.map(grant => grant.result_read_grant_cid)).size, 2);
      for (const grant of restored.grants) assert.equal(grant.max_uses, 1);
      // These are the Store's independently persisted original START/grant
      // records, not inferred counts from rows(), deliveryAttempt() or SDK I/O.
      // Lookup alone leaves both issuance wires and consumed grant uses exact.
      for (const observed of [initial, restored]) {
        assert.equal(observed.admissions.length, observed.attempts.length);
        for (const admission of observed.admissions) {
          const attempt = JSON.parse(admission.attempt_wire);
          const grant = JSON.parse(admission.grant_wire);
          assert.equal(admission.run_cid, initial.ref.runDefinitionCid);
          assert.equal(admission.attempt_cid, attempt.delivery_attempt_cid);
          assert.equal(admission.grant_cid, attempt.result_read_grant_cid);
          assert.equal(admission.grant_cid, grant.result_read_grant_cid);
          assert.equal(admission.ready, 1);
          assert.match(admission.initial_cid, /^sha256:[0-9a-f]{64}$/u);
          assert.equal(admission.uses, 1);
        }
      }
      console.log('INSTALLED_READ_PREFIX_EVIDENCE', JSON.stringify({directory, entrance,
        ref: initial.ref, originalAttemptId, prefixRows: initial.rowsYielded,
        originalOwnerState: restored.originalFirst.record.state,
        originalOwnerReceipt: restored.originalFirst.hostReleaseReceipt,
        newAttemptId: restored.attempt.attempt.attempt_id, rows: restored.rowsYielded,
        initialProcess: {pid: initial.pid, exitCode: 0}, restoredProcess: {pid: restored.pid, exitCode: 0},
        initialStarts: initial.starts, restoredStarts: restored.starts}));
      scratch.passed();
    });

  test(`${entrance}: installed explicit row capacity publishes 121 rows and restores the original Run under current defaults`,
    {timeout: 40000}, async () => {
      const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-installed-read-121-', label: `${entrance} installed row capacity`});
      const directory = scratch.path;
      const accountFile = await prepareRestart(directory, entrance);
      const output = join(directory, 'initial.json');
      await invoke(directory, {directory, entrance, accountFile, output}, 'initial');
      const initial = JSON.parse(await readFile(output, 'utf8'));
      assert.equal(initial.status.status, 'succeeded');
      assert.equal(initial.starts, 1);
      assert.deepEqual(initial.rows, expected);
      assert.equal(initial.readState, 'complete');
      assert.equal(initial.attempt.record.state, 'succeeded');
      assert.notEqual(initial.attempt.hostReleaseReceipt, null);
      assert.deepEqual(initial.description.columns, [{name: 'id', contract: {type: 'number', nullable: false}}]);
      const restoredOutput = join(directory, 'restored.json');
      await invoke(directory, {directory, entrance, accountFile,
        output: restoredOutput, ref: initial.ref, submissionRef: initial.submissionRef}, 'restored');
      const restored = JSON.parse(await readFile(restoredOutput, 'utf8'));
      assert.deepEqual(restored.ref, initial.ref);
      assert.deepEqual(restored.request.admission.ref, initial.ref);
      assert.deepEqual(restored.request.submissionRef, initial.submissionRef);
      assert.equal(restored.status.status, 'succeeded');
      assert.equal(restored.starts, 0);
      assert.deepEqual(restored.rows, expected);
      assert.equal(restored.readState, 'complete');
      assert.notEqual(restored.attempt.attempt.attempt_id, initial.attempt.attempt.attempt_id);
      assert.equal(restored.attempt.record.state, 'succeeded');
      assert.notEqual(restored.attempt.hostReleaseReceipt, null);
      console.log('INSTALLED_READ_121_EVIDENCE', JSON.stringify({directory, entrance,
        ref: initial.ref, rows: expected.length, initialStarts: initial.starts,
        restoredStarts: restored.starts}));
      scratch.passed();
    });
}
