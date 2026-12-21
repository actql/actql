import {readFile, realpath} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {adoptNativeLocalForTest} from '../../../scripts/fixtures/native-local-adoption.mjs';
import {writeFiniteValuesOperatorFixture} from '../../../scripts/test-native-local-source-result.mjs';

type ValuesPolicy = Pick<Parameters<typeof writeFiniteValuesOperatorFixture>[0],
  'cancellation' | 'configuredHttps' | 'resultNames'>;

export async function adoptValuesHost(directory: string, policy: ValuesPolicy) {
  const runtime = await realpath(fileURLToPath(new URL(
    '../../../packages/local-node/_build/local-runtime/', import.meta.url)));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory, ...policy,
  });
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
  return join(configurationDirectory, 'account.json');
}
