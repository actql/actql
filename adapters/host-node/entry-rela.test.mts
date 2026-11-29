import {checked} from '../host-common/runtime-result.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {runCapturedStrategy} from './entry-rela.mjs';
import {canonicalJson} from './local-account-config.mjs';

type ProfileFlags = [text: boolean, vector: boolean, relation: boolean, graph: boolean,
  tree: boolean, calendar: boolean, rank: boolean];
type RelaFixtureRuntime = {
  clientProgramCheckEnvironment(body: string, cid: string, ...flags: ProfileFlags): object | undefined;
  clientProgramCheckEnvironmentWithNumericProfile(body: string, cid: string,
    ...profile: [...ProfileFlags, numericCid: string]): object | undefined;
  clientProgramCheckEnvironmentWithGraphProfile(body: string, cid: string,
    ...profile: [...ProfileFlags, numericCid: string, graphCid: string]): object | undefined;
  clientProgramPrepareEffectFree(document: string, format: string, environment: object): object | undefined;
  clientPrepareInstalledSequenceContracts(registry: string, values: string,
    graph: undefined, tree: undefined): unknown;
  clientProgramOpenSourceFreeLocalHost(prepared: object, contracts: unknown, values: string,
    slots: bigint, transfer: bigint, retained: bigint, execution: bigint): object | undefined;
};
const runtime = new URL(
  '../../_build/js/release/build/connectors_builtin_node_rela/connectors_builtin_node_rela.js',
  import.meta.url);
const moon = await import(runtime.href) as RelaFixtureRuntime;

test('RelA-only Node bundle executes a checked Local Program', async () => {
  const fixture = new URL('../../packages/sdk/fixtures/', import.meta.url);
  const [document, environmentBody, registry, contract] = await Promise.all([
    readFile(new URL('values.json', fixture), 'utf8'),
    readFile(new URL('values.environment.json', fixture), 'utf8'),
    readFile(new URL('../../spec/dependencies/aoa-pipeline-registry.json',
      import.meta.url), 'utf8'),
    readFile(new URL('../../spec/contracts/actql-aoa.json', import.meta.url),
      'utf8'),
  ]);
  const environment = moon.clientProgramCheckEnvironment(
    environmentBody.trimEnd(),
    'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
    false, false, true, false, false, false, false,
  );
  assert.ok(environment);
  assert.equal(moon.clientProgramCheckEnvironment(
    environmentBody.trimEnd(),
    'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
    false, false, true, true, false, false, false,
  ), undefined);
  const numericBody = JSON.parse(await readFile(new URL(
    '../../spec/contracts/actql-numeric-reduction.json', import.meta.url),
  'utf8'));
  const numericCid = 'sha256:' + createHash('sha256')
    .update(canonicalJson(numericBody)).digest('hex');
  assert.ok(moon.clientProgramCheckEnvironmentWithNumericProfile(
    environmentBody.trimEnd(),
    'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
    false, false, true, false, false, false, false, numericCid));
  assert.equal(moon.clientProgramCheckEnvironmentWithNumericProfile(
    environmentBody.trimEnd(),
    'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
    false, false, true, false, false, false, false, 'sha256:' + '0'.repeat(64)),
  undefined);
  assert.equal(moon.clientProgramCheckEnvironmentWithNumericProfile(
    environmentBody.trimEnd(),
    'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
    false, false, true, true, false, false, false, numericCid), undefined);
  // A matching new law pin cannot install a provider absent from this package.
  assert.equal(moon.clientProgramCheckEnvironmentWithGraphProfile(
    environmentBody.trimEnd(),
    'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
    false, false, true, false, false, false, false, numericCid,
    'sha256:663bbb3096723cb38face189087f79ab37e9b7d34ec994937b3bff8334c405b1'), undefined);
  const prepared = moon.clientProgramPrepareEffectFree(
    document, 'json', environment);
  assert.ok(prepared);
  const values = JSON.stringify(
    JSON.parse(contract).execution_contracts['REL.values']);
  const installedContracts = checked(moon.clientPrepareInstalledSequenceContracts(
    registry, values, undefined, undefined));
  const setup = moon.clientProgramOpenSourceFreeLocalHost(
    prepared, installedContracts, values, 1n, 0n, 0n, 0n);
  assert.ok(setup);
  const execution = await runCapturedStrategy(setup);
  try {
    assert.ok(execution.status === 'host-tasks-completed', execution.status);
    assert.deepEqual(execution.resultInventory.map(result => result.name),
      ['answer']);
    assert.equal(execution.completed[0].outputRows, 2);
  } finally {
    await execution.close();
    assert.equal(execution.cleanupPending(), false);
  }
});
