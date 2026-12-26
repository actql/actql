// Packaging must work when a checkout contains no prebuilt runtime bundles.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, rmSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {packClientPackages, packClientTarball, parseNpmPackJson} from './packed-client-packages.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
execFileSync(process.execPath, ['--test', 'scripts/build-runtime-packages.test.mjs'],
  {cwd: root, stdio: 'inherit'});
const expected: Record<string, readonly string[]> = {
  'run-host-core': ['dist/client_values_host_abi.js',
    'dist/checkpoint_runtime_node.js', 'dist/workers_finite.js',
    'dist/workers_finite_payload.js'],
  'coordinator-core': ['dist/remote_coordinator_abi.js'],
  'transfer-core': ['dist/remote_transfer_abi.js'],
  'local-node': localNodePackageInputs(root).runtimeFiles
    .map(path => `_build/js/release/build/${path}`),
};
mkdirSync(join(root, '_build'), {recursive: true});
const shared = process.argv[2];
const destination = shared === undefined
  ? mkdtempSync(join(root, '_build/runtime-package-build-'))
  : resolve(shared);
for (const [name, paths] of Object.entries(expected)) {
  for (const path of paths) rmSync(join(root, 'packages', name, path), {force: true});
}
function pack(name: string) {
  const started = performance.now();
  const output = packClientTarball(root, destination, name);
  const metadata = parseNpmPackJson(output) as Record<string, {files: {path: string; size: number}[]}>;
  const packed = metadata[0] ?? metadata[`@actql/${name}`];
  for (const path of expected[name] ?? []) {
    assert(packed.files.some(file => file.path === path && file.size > 0),
      `${name}: missing runtime payload ${path}`);
  }
  console.log(`Packed ${name} in ${Math.round((performance.now() - started) / 1000)}s`);
}
if (shared === undefined) {
  for (const name of Object.keys(expected)) pack(name);
} else {
  await packClientPackages({repository: root, destination, names: [...Object.keys(expected), 'client-wire'], pack});
}
console.log('All four runtime packages build and pack without prebuilt bundles.');
