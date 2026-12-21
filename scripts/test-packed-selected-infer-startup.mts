import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFile, mkdir, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {mockProjectFiles} from './fixtures/salesforce-approval/mock-project.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {packClientPackages, packedNpmCache} from './packed-client-packages.mjs';

assert.equal(process.platform, 'darwin');
assert.equal(process.arch, 'arm64');

const repository = fileURLToPath(new URL('../', import.meta.url));
const names = ['client-wire', 'sdk', 'provider-ai-sdk', 'node', 'local-node'];
const tarballs = names.map(name => `actql-${name}-0.0.0-development.tgz`);
const scratch = await createOwnedScratch({parent: join(repository, '..', '.codex-scratch'),
  prefix: 'packed-selected-startup-', label: 'packed selected startup',
  digests: () => tarballs});
const {path: root} = scratch;
const source = await packClientPackages({repository, destination: root, names});
console.log(`Packed selected startup from ${source}`);

const env = {...process.env, NODE_OPTIONS: undefined, npm_config_cache: packedNpmCache(root)};
function run(command: string, args: string[], timeout: number, cwd = root) {
  const result = spawnSync(command, args, {cwd, encoding: 'utf8', timeout, env});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed\n${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}
await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', ...tarballs.map(path => join(root, path))], 120_000);
const startup = join(root, 'startup.mjs');
await copyFile(join(repository, 'scripts/fixtures/packed-selected-infer-startup.mjs'), startup);

const mock = join(root, 'mock-project');
for (const [name, body] of Object.entries(mockProjectFiles({
  recordId: '001SelectedStartup', previousName: 'Original name', nextName: 'Unapplied name',
}))) {
  const filename = join(mock, name);
  await mkdir(dirname(filename), {recursive: true});
  await writeFile(filename, body);
}
function checkPhase(label: string, phase: string, cwd: string, preload: string[] = []) {
  const output = run(process.execPath, [...preload, startup, phase], 60_000, cwd);
  const report = JSON.parse(output.trim()) as {phase: string; oldDatabaseOpens: number};
  assert.equal(report.phase, phase);
  assert.equal(report.oldDatabaseOpens, 0);
  console.log(JSON.stringify({case: label, ...report}));
}
for (const [pkg, phase, cwd] of [['node', 'submit', root], ['local-node', 'read', root], ['node', 'mock', mock]]) {
  checkPhase(`selected-${phase}`, phase, cwd, ['--no-lazy', '--require', `@actql/${pkg}/selected-infer-startup`]);
}
checkPhase('stock-reads-selected', 'read', root);
const stock = join(root, 'stock');
await mkdir(stock, {mode: 0o700});
checkPhase('stock-submit', 'submit', stock);
checkPhase('stock-cold-read', 'read', stock);
scratch.passed();
