import {readFile, realpath} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {adoptNativeLocalForTest} from '../../../scripts/fixtures/native-local-adoption.mjs';
import {writeFiniteValuesOperatorFixture} from '../../../scripts/test-native-local-source-result.mjs';

type ValuesPolicy = Pick<Parameters<typeof writeFiniteValuesOperatorFixture>[0],
  'cancellation' | 'configuredHttps' | 'omitRead' | 'resultNames' | 'resultBytes' | 'resultFormats' |
  'storeObjects' | 'valuesMaxRows' | 'readAnsweringAuthorities' | 'delegateResult'> &
  {maxArtifactRows?: number; maxNestedValueBytes?: number};

export async function adoptValuesHost(directory: string, {maxArtifactRows, maxNestedValueBytes, ...policy}: ValuesPolicy,
  artifactDirectory = fileURLToPath(new URL('../../../packages/local-node/_build/local-runtime/', import.meta.url))) {
  const runtime = await realpath(artifactDirectory);
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const capacity = maxArtifactRows === undefined && maxNestedValueBytes === undefined ? undefined : {
    ...JSON.parse(await readFile(join(runtime, 'data/environment.json'), 'utf8')).host_policy_profile.capacity,
    ...(maxArtifactRows === undefined ? {} : {max_artifact_rows: maxArtifactRows}),
    ...(maxNestedValueBytes === undefined ? {} : {max_nested_value_bytes: maxNestedValueBytes}),
  };
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory, ...policy, capacity,
  });
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
  return join(configurationDirectory, 'account.json');
}

// The packed process opens the installed Host. Fixture provisioning stays
// with the checkout and its staged Native producer.
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const [directory, policy, artifactDirectory] = process.argv.slice(2);
  process.stdout.write(await adoptValuesHost(directory, JSON.parse(policy), artifactDirectory));
}
