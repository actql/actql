import assert from 'node:assert/strict';
import {readFile, rename, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';
import localSqliteFormat from '../local-sqlite-format.json' with {type: 'json'};
import {writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';

type AdoptionFixture = {
  platformPackage: string; artifact: Parameters<typeof writeFiniteValuesOperatorFixture>[0]['artifact'];
  cli: string; scratch: string;
};
type RunCli = (args: string[], cwd: string, env: NodeJS.ProcessEnv, label: string,
  expectedStatus?: number) => {stdout: string; stderr: string};

export async function checkRefusedInitialAdoption(
  {platformPackage, artifact, cli, scratch}: AdoptionFixture,
  run: RunCli,
) {
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  for (const fault of ['missing-account', 'invalid-signing'] as const) {
    const directory = join(scratch, `refused-adoption-${fault}`);
    const source = await writeFiniteValuesOperatorFixture({artifactDirectory: platformPackage, artifact, directory});
    const config = join(source, 'config.json');
    const account = join(source, 'account.json');
    const originalConfig = await readFile(config);
    const env = {...process.env, HOME: join(directory, 'home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
    const args = [cli, '--mode', 'local', '--config-root', source, '--config-file', 'config.json', 'adopt', '--json'];
    if (fault === 'missing-account') {
      await rename(account, account + '.withheld');
    } else {
      const invalid = JSON.parse(originalConfig.toString('utf8'));
      invalid.native.local.initial_host_signing = {principal: 'operator', connection: 'cli', resource: 1};
      await writeFile(config, canonicalText(invalid));
    }
    const refused = run(fault === 'invalid-signing' ? [...args, '--initialize-signing'] : args,
      directory, env, `adopt-refuse-${fault}`, 1);
    assert.equal(refused.stdout, '');
    assert.match(refused.stderr, fault === 'missing-account'
      ? /adoption-open:adoption-capture:AdoptionOriginal:CustodyLost/u
      : /InvalidLocalHostConfiguration/u);
    const journal = join(directory, stateDirectory, journalDatabaseFile);
    const adoptedAccount = join(directory, stateDirectory, 'account.json');
    await assert.rejects(stat(journal), {code: 'ENOENT'});
    await assert.rejects(stat(adoptedAccount), {code: 'ENOENT'});

    if (fault === 'missing-account') await rename(account + '.withheld', account);
    else await writeFile(config, originalConfig);
    const adopted = run(args, directory, env, `adopt-valid-${fault}`);
    assert.equal(JSON.parse(adopted.stdout).kind, 'local_host_adopted');
    assert((await stat(journal)).isFile());
    assert.deepEqual(await readFile(adoptedAccount), await readFile(account));
  }
}
