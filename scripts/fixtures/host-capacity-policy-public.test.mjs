// Runs unchanged inside the existing normal packed Node installation. No
// repository implementation import, generated expected identity or new owner.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {access, mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {connect} from '@actql/node';

const hash = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');

async function installedScope(directory) {
  const [account, adoption, selection] = await Promise.all([
    readFile(join(directory, 'state', 'account.json')),
    readFile(join(directory, 'state', 'journal-custody.json')),
    readFile(join(directory, 'source', 'sdk-read.json'), 'utf8'),
  ]);
  assert.equal(JSON.parse(adoption).version, 'actql-native-local-journal-custody/0.1');
  const {principal, connection} = JSON.parse(selection);
  assert.equal(principal, userInfo().username);
  return hash(JSON.stringify({account_configuration_cid: hash(account), adoption_cid: hash(adoption),
    connection, principal, version: 'actql-native-local-authority-scope/0.1'}));
}

test('installed Node package snapshots Host policy before loading Local and binds its effective identity', async t => {
  const base = JSON.parse(await readFile(new URL('./spec/local-check-environment.json',
    import.meta.resolve('@actql/local-node')), 'utf8'));
  const selected = {...base.host_policy_profile.capacity,
    max_effect_items: 1234, max_graph_construction_nodes: 23};
  const supplied = {...selected};
  let reads = 0;
  Object.defineProperty(supplied, 'max_effect_items', {enumerable: true, configurable: true,
    get() {reads++; return 1234;}});
  const directory = await mkdtemp(join(tmpdir(), 'actql-packed-host-policy-'));
  let client;
  // Settle the Host's cleanup before removing its original Journal directory.
  t.after(async () => {await client?.close(); await rm(directory, {recursive: true, force: true});});
  const pending = connect({mode: 'local', owner: 'local',
    installation: {directory, hostCapacityPolicy: supplied}});
  assert.equal(reads, 1, '[host-policy:node-pre-await]');
  Object.defineProperty(supplied, 'max_effect_items', {value: 4321});
  client = await pending;
  const scope = await installedScope(directory);
  // A new public SQL Source without RESULT exports main, not an answer alias.
  const run = await client.startSource('SELECT 1 AS n', {format: 'sql', requestId: 'packed-policy'});
  assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  assert.deepEqual(await run.result('main').all(), [{n: 1}]);
  assert.equal(run.ref.authorityScopeCid, scope);
  assert.equal(client.profile.scopeRef, scope);
  assert.equal(reads, 1);
  await assert.rejects(connect({mode: 'local', owner: 'local', installation:
    {directory, hostCapacityPolicy: {...selected, max_effect_items: 4321}}}),
  {message: 'InstalledHostConfigurationMismatch'});
});

for (const initial of ['absent', 'undefined']) {
  test(`installed Node package captures ${initial} Host policy before loading Local`, async t => {
    const base = JSON.parse(await readFile(new URL('./spec/local-check-environment.json',
      import.meta.resolve('@actql/local-node')), 'utf8'));
    const directory = await mkdtemp(join(tmpdir(), 'actql-packed-default-policy-'));
    const installation = {directory, ...(initial === 'undefined' ? {hostCapacityPolicy: undefined} : {})};
    const options = {mode: 'local', owner: 'local', installation};
    const pending = connect(options);
    installation.hostCapacityPolicy = {...base.host_policy_profile.capacity, max_effect_items: 4321};
    options.installation = installation;
    const client = await pending;
    t.after(async () => {await client.close(); await rm(directory, {recursive: true, force: true});});
    const scope = await installedScope(directory);
    const run = await client.startSource('SELECT 1 AS n', {format: 'sql', requestId: 'captured-default'});
    assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    assert.deepEqual(await run.result('main').all(), [{n: 1}]);
    assert.equal(run.ref.authorityScopeCid, scope, '[host-policy:node-captured-absence]');
    assert.equal(client.profile.scopeRef, scope);
    const same = await connect({mode: 'local', owner: 'local', installation: {directory}});
    try {assert.equal(same.profile.scopeRef, scope);}
    finally {await same.close();}
    await assert.rejects(connect({mode: 'local', owner: 'local', installation}),
      {message: 'InstalledHostConfigurationMismatch'});
  });
}

for (const shape of ['class', 'null-prototype', 'array-installation']) {
  test(`installed Node package preserves Host refusal of ${shape} configuration`, async t => {
    const base = JSON.parse(await readFile(new URL('./spec/local-check-environment.json',
      import.meta.resolve('@actql/local-node')), 'utf8'));
    const policy = base.host_policy_profile.capacity;
    const root = await mkdtemp(join(tmpdir(), 'actql-packed-policy-shape-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    class Policy {constructor() {Object.assign(this, policy);}}
    const directory = join(root, 'state');
    const selected = shape === 'class' ? new Policy()
      : shape === 'null-prototype' ? Object.assign(Object.create(null), policy) : {...policy};
    const installation = Object.assign(shape === 'array-installation' ? [] : {},
      {directory, hostCapacityPolicy: selected});
    await assert.rejects(async () => {
      const client = await connect({mode: 'local', owner: 'local', installation});
      await client.close();
    }, shape === 'array-installation' ? {message: 'InvalidInstalledHostOptions'}
      : {code: 'InvalidInstalledHostCapacityPolicy'});
    await assert.rejects(access(directory), {code: 'ENOENT'});
  });
}
