import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalJson} from '@actql/sdk/host-port';
import {writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

export function workspaceOperatorAdopter(runtime: string) {
  return async (directory: string) => {
    const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
    const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact, directory});
    const readName = join(source, 'read-installation.json');
    const accountName = join(source, 'account.json');
    const read = JSON.parse(await readFile(readName, 'utf8'));
    const account = JSON.parse(await readFile(accountName, 'utf8'));
    read.native.result_read.result_names = ['answer'];
    const grant = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'result-main-read');
    assert(grant);
    grant.resource.any_of = ['result/answer'];
    const accountWire = canonicalJson(account);
    await Promise.all([
      writeFile(readName, canonicalJson(read)),
      writeFile(accountName, accountWire),
    ]);
    await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source});
    const run = JSON.parse(await readFile(join(source, 'run-installation.json'), 'utf8')).native.run;
    return {accountWire, namespace: run.namespace_id};
  };
}
