// Exercise the installed packages with Native-adopted capacity originals.
import assert from 'node:assert/strict';
import {access, mkdtemp, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {adoptCapacityHost, installedCapacity, installedScope} from './host-capacity-policy-scope.mjs';
import test from 'node:test';
import {connect, type HostCapacityPolicy} from '@actql/node';
import type {RunReference} from '@actql/sdk';

const local = {mode: 'local', owner: 'local'} as const;

async function assertOriginalResult(directory: string, ref: RunReference, scope: string) {
  const client = await connect({...local, installation: {directory}});
  try {
    assert.equal(client.profile.scopeRef, scope);
    const attached = await client.attach(ref);
    assert.deepEqual(attached.ref, ref);
    assert.deepEqual(await attached.result('main').all(), [{n: 1}]);
  } finally {await client.close();}
}

test('installed Node package snapshots a matching capacity policy before loading the adopted Host', async t => {
  const selected = {...await installedCapacity(),
    max_effect_items: 1234, max_graph_construction_nodes: 23};
  const supplied = {...selected};
  let reads = 0;
  Object.defineProperty(supplied, 'max_effect_items', {enumerable: true, configurable: true,
    get() {reads++; return 1234;}});
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-packed-host-policy-')));
  t.after(() => rm(root, {recursive: true, force: true}));
  const directory = join(root, 'host');
  adoptCapacityHost(directory, selected);
  const scope = await installedScope(directory);
  const pending = connect({...local,
    installation: {directory, hostCapacityPolicy: supplied}});
  assert.equal(reads, 1, '[host-policy:node-pre-await]');
  Object.defineProperty(supplied, 'max_effect_items', {value: 4321});
  const client = await pending;
  let ref: RunReference;
  try {
    const run = await client.startSource('SELECT 1 AS n', {format: 'sql', requestId: 'packed-policy'});
    assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    assert.deepEqual(await run.result('main').all(), [{n: 1}]);
    assert.equal(run.ref.authorityScopeCid, scope);
    assert.equal(client.profile.scopeRef, scope);
    assert.equal(reads, 1);
    ref = run.ref;
  } finally {await client.close();}
  await assert.rejects(connect({...local, installation:
    {directory, hostCapacityPolicy: {...selected, max_effect_items: 4321}}}),
  {code: 'InstalledHostConfigurationMismatch'});
  await assertOriginalResult(directory, ref, scope);
});

for (const initial of ['absent', 'undefined']) {
  test(`installed Node package captures ${initial} Host policy before loading Local`, async t => {
    const base = await installedCapacity();
    const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-packed-default-policy-')));
    t.after(() => rm(root, {recursive: true, force: true}));
    const directory = join(root, 'host');
    adoptCapacityHost(directory);
    const scope = await installedScope(directory);
    const installation: {directory: string; hostCapacityPolicy?: HostCapacityPolicy} =
      {directory, ...(initial === 'undefined' ? {hostCapacityPolicy: undefined} : {})};
    const pending = connect({...local, installation});
    installation.hostCapacityPolicy = {...base, max_effect_items: 4321};
    const client = await pending;
    let ref: RunReference;
    try {
      const run = await client.startSource('SELECT 1 AS n', {format: 'sql', requestId: 'captured-default'});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('main').all(), [{n: 1}]);
      assert.equal(run.ref.authorityScopeCid, scope, '[host-policy:node-captured-absence]');
      assert.equal(client.profile.scopeRef, scope);
      ref = run.ref;
    } finally {await client.close();}
    await assert.rejects(connect({...local, installation}), {code: 'InstalledHostConfigurationMismatch'});
    await assertOriginalResult(directory, ref, scope);
  });
}

for (const shape of ['class', 'null-prototype', 'array-installation']) {
  test(`installed Node package preserves Host refusal of ${shape} configuration`, async t => {
    const policy = await installedCapacity();
    const root = await mkdtemp(join(tmpdir(), 'actql-packed-policy-shape-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    class Policy {constructor() {Object.assign(this, policy);}}
    const directory = join(root, 'state');
    const selected = shape === 'class' ? new Policy()
      : shape === 'null-prototype' ? Object.assign(Object.create(null), policy) : {...policy};
    const installation = Object.assign(shape === 'array-installation' ? [] : {},
      {directory, hostCapacityPolicy: selected});
    await assert.rejects(async () => {
      const client = await connect({...local, installation});
      await client.close();
    }, shape === 'array-installation' ? {message: 'InvalidInstalledHostOptions'}
      : {code: 'InvalidInstalledHostCapacityPolicy'});
    await assert.rejects(access(directory), {code: 'ENOENT'});
  });
}
