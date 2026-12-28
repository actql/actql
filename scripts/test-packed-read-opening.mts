// Reuse the exact Client packages for adopted public read acceptance.
// Only test inputs/support are copied; every product import uses the installation.
import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from './owned-scratch.mjs';
import {checkoutState, packClientPackages, packedClientPackage, packedNpmCache} from './packed-client-packages.mjs';
import {nodeTestArguments, assertAllTestsPassed, registeredNodeTestNames} from './test-execution.mjs';
import {packedFixtureSupport, packedReadOpeningFixtureInputs, rewritePackedFixtureSource}
  from './packed-fixture-support.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
if (process.argv.length !== 2) throw new Error('Unknown packed read acceptance selection');
const state = checkoutState(repository);
if (!state.clean) throw new Error('Build inputs differ from HEAD');
const names = ['client-wire', 'sdk', 'local-node', 'node'];
const tarball = (name: string) => `actql-${name}-0.0.0-development.tgz`;
const scratch = await createOwnedScratch({parent: join(repository, '..', '.codex-scratch'),
  prefix: 'packed-read-opening-', label: 'packed original Delivery lookup',
  digests: () => [...names.map(tarball), 'packed-client-packages.json']});
const root = scratch.path;
const environment: NodeJS.ProcessEnv = {...process.env, npm_config_cache: packedNpmCache(root)};
function run(command: string, args: readonly string[], cwd: string, timeout = 120000) {
  const result = spawnSync(command, args, {cwd, env: environment, encoding: 'utf8', timeout});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} failed (${result.status}):\n${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}
if (!process.env.ACTQL_PACKED_CLIENT_PACKAGES) {
  const producer = join(root, 'producer');
  await packClientPackages({repository, destination: producer, names,
    pack: name => run('npm', ['pack', '--pack-destination', producer, '--json'],
      join(repository, 'packages', name), 180000)});
  process.env.ACTQL_PACKED_CLIENT_PACKAGES = producer;
}
for (const name of names) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => {throw new Error('Missing exact package manifest');}});
}
await copyFile(join(process.env.ACTQL_PACKED_CLIENT_PACKAGES, 'packed-client-packages.json'),
  join(root, 'packed-client-packages.json'));
await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', '--no-audit', '--no-fund',
  ...names.map(name => join(root, tarball(name)))], root);

const installedHost = join(root, 'node_modules/@actql/local-node');
const fixtureDirectory = join(root, 'adapters/host-node');
await mkdir(fixtureDirectory, {recursive: true});
const support = packedFixtureSupport(repository, packedReadOpeningFixtureInputs);
for (const path of support) {
  const output = join(root, path);
  await mkdir(join(output, '..'), {recursive: true});
  let text = await readFile(join(repository, path), 'utf8');
  text = rewritePackedFixtureSource(text, {repository, path, support, installedHost});
  await writeFile(output, text);
}
environment.ACTQL_TEST_VALUES_HOST_ADOPTER = join(repository, 'adapters/host-node/fixtures/adopted-values-host.mjs');
const httpsFile = 'client-read-opening-https.test.mjs';
const httpsNames = registeredNodeTestNames([`adapters/host-node/${httpsFile}`], {cwd: root, env: environment});
const damagedHttpsOriginal = /^https: a (?:foreign|missing) saved delivery /u;
const httpsGroups = [
  {name: 'opening-and-receipt-https', tests: httpsNames.filter(name => !damagedHttpsOriginal.test(name))},
  {name: 'foreign-and-missing-originals-https', tests: httpsNames.filter(name => damagedHttpsOriginal.test(name))},
].map(({name, tests}) => {
  const names = tests.map(value => value.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&'));
  // Use positive exact names. Node also matches the containing suite against a pattern.
  return {name, file: httpsFile, pattern: `^(?:${names.join('|')})$`, expectedTests: tests.length};
});
const groups: {name: string; file: string; pattern?: string; expectedTests?: number}[] = [
  {name: 'opening-and-receipt-local', file: 'client-read-opening-local.test.mjs'},
  ...httpsGroups,
  {name: 'current-account-https', file: 'client-read-current-account.test.mjs', expectedTests: 1},
  {name: 'interrupted-121-run', file: 'client-read-run-capacity.test.mjs'},
  {name: 'lost-terminator', file: 'client-read-terminator.test.mjs'},
  {name: 'explicit-reordered-read', file: 'client-read-reorder.test.mjs'},
  {name: 'installed-capacity', file: 'client-values-row-limit.test.mjs'},
];
const logs = [];
const cases: Record<string, number> = {};
// Reuse one installation and the existing per-invocation bound. Preserve each
// completed group even if a later group fails; do not extend a test's timeout.
for (const group of groups) {
  const args = nodeTestArguments(['--test-concurrency', '1',
    ...(group.pattern === undefined ? [] : ['--test-name-pattern', group.pattern]),
    `adapters/host-node/${group.file}`]);
  const result = spawnSync(process.execPath, args, {cwd: root, env: environment, encoding: 'utf8', timeout: 120000});
  const output = `${result.stdout ?? ''}\n${result.stderr ?? ''}`;
  logs.push(output);
  await writeFile(join(root, `${group.name}.log`), output);
  await writeFile(join(root, 'acceptance.log'), logs.join('\n'));
  console.log(output);
  const checked = assertAllTestsPassed('node', process.execPath, args, result);
  if (group.expectedTests !== undefined) assert.equal(checked.counts!.passed, group.expectedTests, group.name);
  cases[group.name] = checked.counts!.passed;
}
const after = checkoutState(repository);
if (!after.clean || after.revision !== state.revision) throw new Error('Checkout changed during acceptance');
await writeFile(join(root, 'acceptance.json'), `${JSON.stringify({sourceHead: state.revision,
  packageNames: names, productOverlay: false,
  expectedRows: [{id: 1}, {id: 2}],
  expected121Rows: JSON.parse(await readFile(join(root, 'adapters/host-node/fixtures/read-121.expected.json'), 'utf8')),
  selection: 'adopted-read',
  cases,
  passed: true}, null, 2)}\n`);
console.log(`Packed original Delivery lookup passed for ${state.revision}: ${root}`);
scratch.passed();
