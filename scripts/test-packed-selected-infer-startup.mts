import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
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
function run(command: string, args: string[], timeout: number) {
  const result = spawnSync(command, args, {cwd: root, encoding: 'utf8', timeout, env});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed\n${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}
await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', ...tarballs.map(path => join(root, path))], 120_000);
await copyFile(join(repository, 'scripts/fixtures/packed-selected-infer-startup.mjs'), join(root, 'startup.mjs'));

for (const [pkg, phase] of [['node', 'submit'], ['local-node', 'read']]) {
  const output = run(process.execPath, ['--no-lazy', '--require', `@actql/${pkg}/selected-infer-startup`,
    'startup.mjs', phase], 60_000);
  const report = JSON.parse(output.trim()) as {phase: string; oldDatabaseOpens: number};
  assert.equal(report.phase, phase);
  assert.equal(report.oldDatabaseOpens, 0);
  console.log(output.trim());
}
scratch.passed();
