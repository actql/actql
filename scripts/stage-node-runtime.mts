import {execFileSync} from 'node:child_process';
import {copyFileSync, mkdirSync, renameSync, unlinkSync} from 'node:fs';
import {basename, dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {linkedMoonJsSource} from './build-sdk-package.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
export function stageNodeRuntime(owner: string, linked: string, checkout = root,
  profile: 'debug' | 'release' = 'release') {
  const source = resolve(checkout, linked);
  // Source adapter tests use the same relative layout as the Node package.
  const destination = join(checkout, '_build/js', profile, 'build', owner, basename(source));
  if (source === destination) return;
  const directory = dirname(destination);
  mkdirSync(directory, {recursive: true});
  const pending = destination + '.' + process.pid;
  copyFileSync(source, pending);
  try {
    renameSync(pending, destination);
  } catch (error) {
    unlinkSync(pending);
    throw error;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const owners = args[0] === '--local-package'
    ? [...(await import('./local-node-package-inputs.mjs')).localNodePackageInputs(root).runtimePackages,
      ...args.slice(1)]
    : args;
  if (owners.length === 0) throw new Error('Pass the MoonBit package to stage for Node');
  const output = execFileSync('moon',
    ['build', '--target', 'js', '--release', '--frozen', '-j', '2', '--output-json',
      ...owners.map(owner => 'src/' + owner)],
    {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']});
  for (const owner of owners) stageNodeRuntime(owner, linkedMoonJsSource(output, owner));
}
