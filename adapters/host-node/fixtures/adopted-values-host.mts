import {generateKeyPairSync} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {adoptNativeLocalForTest} from '../../../scripts/fixtures/native-local-adoption.mjs';
import {canonicalText} from '../../../scripts/check-canonical-json.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../../../scripts/test-native-local-source-result.mjs';

type ValuesPolicy = Pick<Parameters<typeof writeFiniteValuesOperatorFixture>[0],
  'cancellation' | 'configuredHttps' | 'omitRead' | 'resultNames' | 'resultBytes' | 'resultFormats' |
  'storeObjects' | 'journalRecordLimit' | 'sourceFreeMaxWork' | 'requestMemory' | 'valuesMaxRows' |
  'numericRows' | 'readAnsweringAuthorities' | 'delegateResult'> &
  {maxArtifactRows?: number; maxNestedValueBytes?: number; signedPreparation?: boolean | 'registered' | 'missing-key'};

export async function adoptValuesHost(directory: string, {maxArtifactRows, maxNestedValueBytes, signedPreparation = false, ...policy}: ValuesPolicy,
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
    ...(signedPreparation ? {computeOutcome: 'delegate'} : {}),
  });
  if (signedPreparation) {
    const configPath = join(configurationDirectory, 'config.json');
    const accountPath = join(configurationDirectory, 'account.json');
    const config = JSON.parse(await readFile(configPath, 'utf8'));
    const account = JSON.parse(await readFile(accountPath, 'utf8'));
    const local = config.native.local;
    const resource = 'key/initial-host-attestation';
    local.initial_host_signing = {principal: local.principal, connection: local.connection, resource};
    local.effect_review_readers = [local.principal];
    local.installation_files = [...local.installation_files, 'host.json'].sort();
    account.entries.push(residentSourceFixturePermission('host-attestation', resource, 'sign'),
      residentSourceFixturePermission('reviewer-run', 'run', 'resolve'));
    if (signedPreparation === 'registered' || signedPreparation === 'missing-key') {
      const key = generateKeyPairSync('ed25519');
      const {principal, connection} = local;
      const reviewer = {principal, connection, enabled: true, key_id: 'preparation-key',
        public_key_pem: key.publicKey.export({type: 'spki', format: 'pem'})};
      const write = async (file: string, native: object) => {
        await writeFile(join(configurationDirectory, file), canonicalText({version: 'actql-config/0.1', native}),
          {flag: 'wx', mode: 0o600});
        local.installation_files.push(file);
      };
      local.reviewer_file = 'reviewer.json';
      await write(local.reviewer_file, {effect_reviewer: {...reviewer, reviewer_id: 'preparation-reviewer'}});
      await write('issuer.json', {credential_issuer: {enabled: true, principal, connection,
        issuer_authority: 'preparation-issuer', max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'}});
      account.entries.push(residentSourceFixturePermission('preparation-issue', 'credential/preparation-issuer', 'issue'));
      if (signedPreparation === 'registered') {
        const privateFile = 'preparation.pem';
        await writeFile(join(configurationDirectory, privateFile), key.privateKey.export({type: 'pkcs8', format: 'pem'}),
          {flag: 'wx', mode: 0o600});
        await write('preparation-key.json', {signing_key: {...reviewer, private_key_file: privateFile,
          checkpoint_kinds: ['run_scope'], purpose: 'reviewer_proof', resource: 'key/preparation-key'}});
      }
      local.installation_files.sort();
    }
    account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
    await writeFile(join(configurationDirectory, 'host.json'), canonicalText({version: 'actql-host/0.1'}),
      {flag: 'wx', mode: 0o600});
    await writeFile(configPath, canonicalText(config));
    await writeFile(accountPath, canonicalText(account));
  }
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory, initializeSigning: Boolean(signedPreparation)});
  return join(configurationDirectory, 'account.json');
}

// The packed process opens the installed Host. Fixture provisioning stays
// with the checkout and its staged Native producer.
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const [directory, policy, artifactDirectory] = process.argv.slice(2);
  process.stdout.write(await adoptValuesHost(directory, JSON.parse(policy), artifactDirectory));
}
