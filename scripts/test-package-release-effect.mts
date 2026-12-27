// Finite Run-scoped approval acceptance through fixed, installed public packages.
// Keep every reduced lifecycle and refusal program on the fixed packages.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {createOwnedScratch} from './owned-scratch.mjs';
import {verifyPackageRelease} from './package-release.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {preparePackedClientInstallCache} from './prepare-packed-client-install-cache.mjs';
import {stageOrdinaryParityTransport, verifyInstalledOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import {effectObservationPrograms} from './fixtures/installed-effect-inventory-acceptance.mjs';

type ProcessReceipt = {
  command: string;
  args: string[];
  code: number | null;
  signal: NodeJS.Signals | null;
  stdout: string;
  stderr: string;
  elapsedMs: number;
};

const repository = fileURLToPath(new URL('../', import.meta.url));
assert(process.argv[2], 'usage: test-package-release-effect.mjs <fixed-RC>');
const directory = resolve(process.argv[2]), manifest = await verifyPackageRelease(directory);
const source = checkoutState(repository);
assert(source.clean, 'Approval acceptance requires clean fixture source');
const fixtureSourceSha = source.revision;
const runtimeSourceDelta = execFileSync('git', ['--no-replace-objects', 'diff', '--name-only', manifest.sourceSha, fixtureSourceSha,
  '--', 'src', 'adapters', 'spec', 'packages', 'moon.mod', 'moon.lock', 'toolchain.json', 'package-lock.json'], {cwd: repository, encoding: 'utf8'}).trim();
assert.equal(runtimeSourceDelta, '', 'Retained RC requires unchanged installed runtime/package inputs');
const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-release-effect-', label: 'Run-scoped installed approval'});
const root = scratch.path, records: ProcessReceipt[] = [], fixtureDigests: Record<string, string> = {};
const cache = join(root, 'transport-cache');
await preparePackedClientInstallCache(cache);
const localTransport = manifest.packages.find(item => item.name === '@actql/local-node')?.dependencies.undici;
const external = await stageOrdinaryParityTransport(root, localTransport, cache, repository);
const registry = await openReleaseTestRegistry([{directory, manifest}, {
  directory: external.directory, manifest: {packages: [external.transport, ...external.duckdb]},
}]);
await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
await writeFile(join(root, 'npmrc'), `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
await writeFile(join(root, 'npmrc-global'), '');
const env: NodeJS.ProcessEnv = {...process.env, npm_config_registry: registry.url, npm_config_userconfig: join(root, 'npmrc'),
  npm_config_globalconfig: join(root, 'npmrc-global'), npm_config_cache: join(root, 'cache'),
  npm_config_proxy: '', npm_config_https_proxy: '', NO_PROXY: '127.0.0.1,localhost', npm_config_update_notifier: 'false'};
delete env.NODE_PATH;
async function run(command: string, args: string[]) {
  const started = Date.now();
  const record = await new Promise<ProcessReceipt>((resolve, reject) => {
    const child = spawn(command, args, {cwd: root, env, stdio: ['ignore', 'pipe', 'pipe']});
    let stdout = '', stderr = '';
    const timer = setTimeout(() => child.kill('SIGTERM'), 120000);
    child.stdout.on('data', bytes => {stdout += bytes;}); child.stderr.on('data', bytes => {stderr += bytes;});
    child.once('error', error => {clearTimeout(timer); reject(error);});
    child.once('close', (code, signal) => {clearTimeout(timer); resolve({command, args, code, signal, stdout, stderr, elapsedMs: Date.now() - started});});
  });
  records.push(record); assert.equal(record.code, 0, JSON.stringify(record));
  console.log(record.stdout.trimEnd()); return record;
}
try {
  await run('npm', ['install', '--no-audit', '--no-fund', `@actql/node@${manifest.cohort.packageVersion}`]);
  await verifyInstalledOrdinaryParityTransport(root, registry, external);
  for (const path of ['scripts/fixtures/installed-effect-inventory-acceptance.mjs',
    'scripts/fixtures/packed-effect-inventory.mjs',
    'adapters/site-node/https-exchange-fixture.mjs', 'adapters/connectors/github/test/github-graphql.fixture.mjs']) {
    const target = join(root, path); await mkdir(dirname(target), {recursive: true});
    await copyFile(join(repository, path), target);
    const source = await readFile(join(repository, path)); assert.deepEqual(await readFile(target), source);
    fixtureDigests[path] = createHash('sha256').update(source).digest('hex');
  }
  const setup = join(repository, 'scripts/fixtures/native-github-effect-inventory-adoption.mjs');
  const successfulPrograms = new Set<string>();
  const failures: Error[] = [];
  for (const program of [...effectObservationPrograms, 'missing-mapping-refusal', 'foreign-mapping-refusal', 'mixed-multistage-approved']) {
    try {
      const child = await run(process.execPath, ['scripts/fixtures/packed-effect-inventory.mjs', setup, program]);
      const receipt = child.stdout.match(/^PACKED_EFFECT_INVENTORY (.+)$/mu);
      assert.ok(receipt);
      const result = JSON.parse(receipt[1]);
      assert.equal(result.program, program);
      assert.equal(result.distinctCredentialJournals, 2);
      successfulPrograms.add(program);
    } catch (cause) {
      failures.push(new Error(program, {cause}));
    }
  }
  if (failures.length > 0) throw new AggregateError(failures, 'Fixed release Effect programs failed');
  const count = (...programs: string[]) => programs.filter(program => successfulPrograms.has(program)).length;
  const result = {
    successfulPluralRuns: count('forward-alpha', 'mixed-multistage-approved'),
    preparationRefusals: count('missing-mapping-refusal', 'foreign-mapping-refusal'),
    cancelledWithoutSend: count('waiting-cancellation'),
    unknownAfterRestart: count('lost-reply'),
  };
  assert.deepEqual(checkoutState(repository), source, 'Fixture source changed during acceptance');
  await writeFile(join(directory, `approval-${process.platform}-${process.arch}-${Date.now()}.json`), JSON.stringify({
    version:'actql-release-run-approval-acceptance/0.1', artifactSourceSha:manifest.sourceSha, fixtureSourceSha,
    runtimeSourceDelta:[], node:process.version, platform:process.platform, arch:process.arch,
    artifacts:manifest.packages.map(({name,version,sha256})=>({name,version,sha256})),
    fixtureDigests, profile:'existing-reduced-observability-lifecycle', provider:'local-independent-HTTPS-fixture',
    publicServiceWrite:false, result, records}, null, 2)+'\n', {flag:'wx'});
  scratch.passed();
} finally {await registry.close();}
