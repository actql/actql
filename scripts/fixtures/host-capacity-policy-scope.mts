import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {realpathSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

import type {HostCapacityPolicy} from '@actql/node';

const hash = (bytes: string | Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');

const installedRuntime = () => realpathSync(fileURLToPath(new URL(
  './_build/local-runtime/', import.meta.resolve('@actql/local-node'))));

export async function installedCapacity(): Promise<HostCapacityPolicy> {
  const environment = await readFile(join(installedRuntime(), 'data', 'environment.json'), 'utf8');
  return JSON.parse(environment).host_policy_profile.capacity;
}

export function adoptCapacityHost(directory: string, capacity?: HostCapacityPolicy) {
  const adopter = process.env.ACTQL_TEST_HOST_CAPACITY_ADOPTER;
  assert(adopter, 'The packed capacity fixture needs its checkout-side Native adopter');
  execFileSync(process.execPath, [adopter, directory, installedRuntime(), JSON.stringify(capacity ?? null)],
    {timeout: 20000});
}

export async function installedScope(directory: string) {
  const [account, adoption, selection] = await Promise.all([
    readFile(join(directory, 'state', 'account.json')),
    readFile(join(directory, 'state', 'journal-custody.json')),
    readFile(join(directory, 'source', 'config.json'), 'utf8'),
  ]);
  assert.equal(JSON.parse(adoption.toString('utf8')).version, 'actql-native-local-journal-custody/0.1');
  const {principal, connection, account_id: accountId} = JSON.parse(selection).native.local;
  assert.deepEqual({principal, connection}, {principal: 'operator', connection: 'cli'});
  assert.equal(JSON.parse(account.toString('utf8')).account_id, accountId);
  return hash(JSON.stringify({account_configuration_cid: hash(account), adoption_cid: hash(adoption),
    connection, principal, version: 'actql-native-local-authority-scope/0.1'}));
}

// Provision with the checkout's existing fixture owners. The packed consumer
// executes public operations through its installed packages.
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const [directory, artifactDirectory, wire] = process.argv.slice(2);
  const {writeFiniteValuesOperatorFixture} = await import('../test-native-local-source-result.mjs');
  const {adoptNativeLocalForTest} = await import('./native-local-adoption.mjs');
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory, artifact, directory, capacity: JSON.parse(wire) ?? undefined,
  });
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory, configurationDirectory});
}
