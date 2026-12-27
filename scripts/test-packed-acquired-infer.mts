// Verify acquired INFER through only installed public exports.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {withPackedQueryEvidence} from './packed-query-evidence.mjs';
import {packedClientPackage, packedNpmCache, pinnedDuckDBPackage} from './packed-client-packages.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const adoptedOnly = process.argv.includes('--adopted-only');
const egressPolicyOnly = process.argv.includes('--egress-policy-only');
const nativeEgressPolicyOnly = process.argv.includes('--native-egress-policy-only');
const revision = spawnSync('git', ['rev-parse', 'HEAD'], {cwd: repository,
  encoding: 'utf8'});
if (revision.status !== 0) throw new Error('PackedAcquiredRevisionUnavailable');
await withPackedQueryEvidence({scratch: join(repository, '..', '.codex-scratch'),
  revision: revision.stdout.trim(), githubOutput: process.env.GITHUB_OUTPUT,
  keepArtifacts: process.argv.includes('--keep-artifacts')},
async ({root, directory, run, recordTarball}) => {
  console.log(`Packed acquired INFER evidence: ${directory}`);
  const env = {...process.env, npm_config_cache: packedNpmCache(root)};
  const names = ['client-wire', 'sdk', 'local-node', 'node'];
  for (const name of names) {
    await packedClientPackage({repository, name, destination: root,
      pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
        {cwd: join(repository, 'packages', name), env, timeout: 600000})});
    recordTarball(join(root, `actql-${name}-0.0.0-development.tgz`));
  }
  await writeFile(join(root, 'package.json'),
    '{"private":true,"type":"module"}\n');
  run('npm', ['install', '--ignore-scripts', '--no-save', await pinnedDuckDBPackage(repository), ...names.map(name =>
    join(root, `actql-${name}-0.0.0-development.tgz`))],
  {cwd: root, env, timeout: 240000});
  for (const [source, name] of [
    ['scripts/fixtures/packed-adopted-acquired-infer.mjs', 'adopted-acceptance.mjs'],
    ['scripts/fixtures/packed-infer-http-peer.mjs', 'packed-infer-http-peer.mjs'],
    ['scripts/fixtures/installed-infer-fixture.mjs', 'installed-infer-fixture.mjs'],
    ['scripts/fixtures/installed-acquired-infer-fixture.mjs',
      'installed-acquired-infer-fixture.mjs'],
    ['adapters/host-node/fixtures/query-amount-environment.json',
      'source-environment.json'],
    ['spec/local-check-environment.json', 'base-environment.json'],
  ]) await writeFile(join(root, name), await readFile(join(repository, source)));
  const home = join(root, 'home');
  await mkdir(join(home, '.config'), {recursive: true, mode: 0o700});
  const runtimeEnv: NodeJS.ProcessEnv = {...env, HOME: home, PATH: `${dirname(process.execPath)}:/usr/bin:/bin`};
  for (const name of ['NODE_PATH', 'NODE_OPTIONS', 'MOON_HOME',
    'ACTQL_LOCAL_SOURCE_PROFILE', 'ACTQL_LOCAL_STATE_DIR', 'XDG_CONFIG_HOME']) delete runtimeEnv[name];
  const runtime = JSON.parse(await readFile(join(root, 'node_modules/@actql/local-node/_build/local-runtime/artifact.json'), 'utf8'));
  assert.equal(runtime.sourceSha, revision.stdout.trim());
  assert(runtimeEnv.ACTQL_TEST_NATIVE_LOCAL_CLI, 'The packed test requires its staged Native adopter');
  run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, env: runtimeEnv, timeout: 30000});
  const adopter = join(repository, 'scripts/fixtures/native-source-infer-adoption.mjs');
  const testAdopted = (transport: string, phase: string, ...egress: string[]) => {
    console.log(run(process.execPath, ['adopted-acceptance.mjs', transport, phase, adopter, ...egress],
      {cwd: root, env: {...runtimeEnv, NODE_EXTRA_CA_CERTS: join(root, 'remote.crt')}, timeout: 120000}).trimEnd());
  };
  const providerPolicyRefusals = ['region', 'retention', 'training'];
  if (nativeEgressPolicyOnly) {
    for (const phase of ['cli-egress-denied', 'cli-egress-denied-reread']) testAdopted('local', phase);
    for (const reason of providerPolicyRefusals) testAdopted('local', 'cli-egress-denied', reason);
    return;
  }
  const adoptedPhases = ['submit', 'reread', 'egress-denied', 'egress-denied-reread'];
  if (!egressPolicyOnly) adoptedPhases.push('usage', 'usage-reread');
  for (const transport of ['local', 'remote']) {
    for (const phase of adoptedPhases) testAdopted(transport, phase);
  }
  for (const reason of providerPolicyRefusals) testAdopted('local', 'egress-denied', reason);
  if (adoptedOnly || egressPolicyOnly) return;

  // The adopted cohort above owns the token-limit case. Preserve the
  // existing post-response cancellation and late capture/replay cases.
  for (const [source, name] of [
    ['scripts/fixtures/packed-acquired-infer.mjs', 'acceptance.mjs'],
    ['scripts/fixtures/committed-model-settlement.fixture.mjs', 'committed-model-settlement.fixture.mjs'],
    ['scripts/fixtures/packed-adopted-source-free.mjs', 'packed-adopted-source-free.mjs'],
    ['scripts/fixtures/public-query-input.mjs', 'public-query-input.mjs'],
    ['scripts/fixtures/release-sourcefree-io.mjs', 'release-sourcefree-io.mjs'],
  ]) await writeFile(join(root, name), await readFile(join(repository, source)));
  const transports = ['local', 'remote'];
  for (const transport of transports) {
    for (const mode of ['success', 'cancel', 'cancel-replay', 'capture', 'replay',
      'capture-change', 'replay-changed']) {
      console.log(run(process.execPath, ['acceptance.mjs', mode, transport, adopter],
        {cwd: root, env: runtimeEnv, timeout: 120000}).trimEnd());
    }
  }
  const calls = (await readFile(join(root, 'provider-calls.jsonl'), 'utf8'))
    .trim().split('\n').map(line => JSON.parse(line));
  assert.deepEqual(calls, transports.flatMap(transport =>
    ['success', 'cancel', 'capture', 'capture-change'].map(mode => ({mode, transport}))));
  for (const transport of transports) {
    for (const capture of ['capture', 'capture-change']) {
      const {boundary, calls, sourceReads, sourceOpens} = JSON.parse(
        await readFile(join(root, transport, capture, 'capture-boundary.json'), 'utf8'));
      assert.deepEqual({boundary, calls, sourceReads, sourceOpens},
        {boundary: 'infer_model_settlement_committed', calls: 1, sourceReads: 1, sourceOpens: 1});
    }
  }
});
