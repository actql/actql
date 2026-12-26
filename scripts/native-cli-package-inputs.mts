// Original Native CLI staging inputs, shared with interface correspondence.
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';

// Historical launchers used directory entries in their authored manifests.
// Keep their exact staging projection for verification against that source.
const historicalBin = ['bin/actql.mjs'];
const historicalLib = ['lib/local-runtime.mjs', 'lib/product-members.mjs',
  'lib/project-template.mjs', 'lib/project-scaffold.mjs', 'lib/startup-platform.generated.mjs'];

export const nativeCliPlatforms = Object.freeze({'darwin-arm64': {os: 'darwin', cpu: 'arm64'},
  'linux-x64-gnu': {os: 'linux', cpu: 'x64', libc: 'glibc'}});

// The producer owns these source-to-stage copies. Discovery consumes this
// exact projection rather than treating the entry import graph as all files.
export function nativeCliPackageInputs(root: string) {
  const manifest = 'packages/native-cli/package.json';
  const path = join(root, manifest);
  if (!existsSync(path)) return undefined;
  const {files} = JSON.parse(readFileSync(path, 'utf8')) as {files?: string[]};
  assert(Array.isArray(files));
  const members = files.filter(member => member !== 'platforms.json' && member !== 'LICENSE')
    .flatMap(member => member === 'bin' ? historicalBin : member === 'lib' ? historicalLib : [member]);
  for (const member of members) {
    assert(/^[a-zA-Z0-9_.-]+(?:\/[a-zA-Z0-9_.-]+)*$/u.test(member) &&
      member.split('/').every(part => part !== '.' && part !== '..'), 'Invalid launcher source member');
  }
  assert.equal(new Set(members).size, members.length, 'Duplicate launcher source member');
  return {manifest, copies: members.map(member => ({
    member, source: `packages/native-cli/${member}`}))};
}
