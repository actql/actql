// Exercise explicit Account admission through the adopted packed Local and HTTPS Hosts.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdir, mkdtemp, readFile, readdir, realpath, rm, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {packedClientPackage, packedNpmCache} from './packed-client-packages.mjs';
import {stagePackedQueryJournal} from './packed-fixture-support.mjs';
import {adoptNativeLocalForTest} from './fixtures/native-local-adoption.mjs';
import {writeFiniteValuesOperatorFixture} from './test-native-local-source-result.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
// The installed application must not resolve files from the source checkout.
const externalScratch = join(repository, '..', '.codex-scratch');
await mkdir(externalScratch, {recursive: true});
const root = await mkdtemp(join(externalScratch,
  'client-checkpoint-package-'));
const environment: NodeJS.ProcessEnv = {...process.env,
  npm_config_cache: packedNpmCache(root)};

function run(command: string, args: string[], cwd = root) {
  const result = spawnSync(command, args, {cwd, env: environment,
    encoding: 'utf8', timeout: command === 'npm' && args[0] === 'pack' ? 180000 : 60000});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

for (const name of ['client-wire', 'sdk', 'local-node',
  'node']) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
      join(repository, 'packages', name))});
}
await writeFile(join(root, 'package.json'),
  '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', '--omit=optional', ...[
  'client-wire', 'sdk', 'local-node', 'node'].map(name =>
  join(root, `actql-${name}-0.0.0-development.tgz`))]);
assert.deepEqual((await readdir(join(root, 'node_modules', '@actql'))).sort(),
  ['client-wire', 'local-node', 'node', 'sdk']);
// The light SDK carries no runtime, DuckDB or Store code.
const sdkFiles = (await readdir(join(root, 'node_modules/@actql/sdk'))).sort();
assert.deepEqual(sdkFiles.filter(name => /\.(m?js|json)$/u.test(name)),
  ['check-presentation.mjs', 'check-reason-catalog.generated.js', 'checkpoints.mjs',
    'connection-string.mjs', 'host-port.mjs', 'index.mjs', 'json-value-wire.generated.mjs',
    'loopback-http-unavailable.mjs', 'loopback-http.mjs', 'operation-formats.mjs',
    'operation-presentation.mjs', 'package.json', 'result-schema.mjs', 'source-query.mjs']);

run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1']);
// Keep npm on the inherited trust configuration. Only now add the generated
// loopback certificate for child clients, retaining any inherited extra roots.
const inheritedCa = environment.NODE_EXTRA_CA_CERTS;
const clientCa = join(root, 'client-ca.pem');
await writeFile(clientCa, Buffer.concat([
  ...(inheritedCa ? [await readFile(inheritedCa), Buffer.from('\n')] : []),
  await readFile(join(root, 'remote.crt')),
]), {flag: 'wx'});
environment.NODE_EXTRA_CA_CERTS = clientCa;

const document = await readFile(join(repository,
  'packages/sdk/fixtures/values.json'), 'utf8');
await writeFile(join(root, 'values.json'), document);
const accountFixture = 'packed-account-host-boundary.mjs';
await writeFile(join(root, accountFixture), await readFile(join(repository, 'scripts/fixtures', accountFixture)));
await stagePackedQueryJournal({repository, destination: root});
const runtime = await realpath(join(root, 'node_modules', '@actql', 'local-node', '_build', 'local-runtime'));
const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
for (const transport of ['local', 'https']) {
  for (const setting of ['omitted', 'empty', 'signing-only', 'allow']) {
    const directory = join(root, `account-boundary-${transport}-${setting}`);
    const configurationDirectory = await writeFiniteValuesOperatorFixture({
      artifactDirectory: runtime, artifact, directory, resultName: 'answer',
    });
    await adoptNativeLocalForTest({runtime, directory, configurationDirectory, environment});
  }
}
console.log(run(process.execPath, ['--test', 'packed-account-host-boundary.mjs']).trimEnd());

const fundedFixture = 'packed-funded-account.mjs';
await writeFile(join(root, fundedFixture), await readFile(join(repository, 'scripts/fixtures', fundedFixture)));
const fundedDirectory = join(root, 'account-boundary-funded');
const fundedConfiguration = await writeFiniteValuesOperatorFixture({
  artifactDirectory: runtime, artifact, directory: fundedDirectory, resultName: 'answer',
});
const accountPath = join(fundedConfiguration, 'account.json');
const account = Buffer.concat([Buffer.alloc(1_048_576, 0x20), await readFile(accountPath)]);
await writeFile(accountPath, account);
await adoptNativeLocalForTest({
  runtime, directory: fundedDirectory, configurationDirectory: fundedConfiguration, environment,
});
assert.deepEqual(await readFile(accountPath), account);
console.log(run(process.execPath, ['--test', fundedFixture]).trimEnd());
if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
  console.error(`packed Account boundary scratch kept: ${root}`);
} else {
  await rm(root, {recursive: true, force: true});
}
