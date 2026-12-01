import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';

export type ProofRunnerExtension = {
  revision: string;
  parent: string;
  files: Record<string, string>;
  preserved: Record<string, string>;
};

const hash = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');

export const proofRunnerFiles: string[] = ['proofs/relation-chain/check.mjs',
  'proofs/relation-chain/retirement-check.mjs', 'proofs/bounded-session/proof-command.mjs'];

// These authored projections retain the reviewed runner syntax and keep the
// historical Git bytes in the proof receipt.
const sessionProofRunner = 'proofs/bounded-session/check.mjs';
export const sessionProofRunnerProjection: Readonly<{source: string; emitted: string}> = Object.freeze({
  source: '32b0fe354922e5b89870e19aef05a00fbc5679bdc960717bb6ffce392b33392a',
  emitted: '8ae4d8a885d9260ad6b6900f3b4abbdca4e73e27c55eb6325e46035760264bae',
});
const typedRunnerDigests: Readonly<Record<string, Readonly<{source: string; emitted: string}>>> = {
  [sessionProofRunner]: sessionProofRunnerProjection,
  'proofs/relation-chain/check.mjs': {
    source: 'f74f5b0631ad30d3a866f16e1b46ae596fab707edad3c54dd02f0a9745ad615e',
    emitted: 'ce4c0ceac6619da49779d9513995db97f7dd4c3e9f88a8c2d33409739ebcefdc',
  },
  'proofs/relation-chain/retirement-check.mjs': {
    source: 'ab5f45c043bb89960c3388505f8a8d07ef160d21e08b9839b7c53d9785714843',
    emitted: 'f13289af7451b685530287e8e121148822f790c4b89f7b10d5d53ec0ba93dde4',
  },
  'proofs/bounded-session/proof-command.mjs': {
    source: '469c340ad2373aa48e41f4b2d181b1f96715885fa1f6e03f00673bbd458a39be',
    emitted: 'c473cd5d074918309b9bca83f391490b3e7265ac717ade70a2e88be3da28a55a',
  },
};
const authoredPath = (runtime: string) => runtime.slice(0, -4) + '.mts';

function checkTypedProofRunner(path: string, read: (path: string) => Buffer | string): void {
  assert.equal(hash(read(authoredPath(path))), typedRunnerDigests[path].source, 'Changed reviewed runner source');
  assert.equal(hash(read(path)), typedRunnerDigests[path].emitted, 'Changed reviewed runner extension');
}

export function checkCurrentSessionProofRunner(originalDigest: string, read: (path: string) => Buffer | string): void {
  assert.equal(originalDigest, typedRunnerDigests[sessionProofRunner].source,
    'Changed historical Session checker binding');
  checkTypedProofRunner(sessionProofRunner, read);
}

export const preservedProofInputs: string[] = ['proofs/bounded-session/Session.lean',
  'proofs/bounded-session/Claims.lean', 'proofs/relation-chain/Chain.lean',
  'proofs/relation-chain/Claims.lean', 'proofs/relation-chain/StopAccounting.lean',
  'proofs/relation-chain/StopClaims.lean', 'proofs/relation-chain/Retirement.lean',
  'proofs/relation-chain/RetirementClaims.lean', 'proofs/relation-chain/lean-toolchain'];

// The reviewed change is subprocess custody only. Compare the entire checker
// to its original bytes after these exact mechanical substitutions, retaining
// every model, typed claim, theorem inventory, Lean flag and axiom check.
export function custodyChecker(original: string): string {
  const substitutions = [
    ["import { spawnSync } from 'node:child_process';",
      "import {runProofCommand} from '../bounded-session/proof-command.mjs';"],
    ["const version = spawnSync('lean', ['--short-version'], { cwd, encoding: 'utf8' });",
      "const version = await runProofCommand('lean', ['--short-version'], {cwd});\nif (version.error) throw version.error;"],
    ["const result = spawnSync('lean',", "const result = await runProofCommand('lean',"],
    ["cwd, encoding: 'utf8', input:", "cwd, input:"],
  ];
  for (const [before, after] of substitutions) {
    assert.equal(original.split(before).length, 2, 'Missing unique original checker boundary');
    original = original.replace(before, after);
  }
  return original;
}

export function checkProofRunnerExtension(root: string, extension: ProofRunnerExtension, read: (path: string) => Buffer | string): void {
  assert.deepEqual(Object.keys(extension).sort(), ['files', 'parent', 'preserved', 'revision'].sort());
  assert.match(extension.revision, /^[a-f0-9]{40}$/);
  assert.match(extension.parent, /^[a-f0-9]{40}$/);
  const original = '977f59480e4761e654f6360a590caffb878b6899';
  assert.deepEqual(Object.keys(extension.files).sort(), [...proofRunnerFiles].sort());
  assert.deepEqual(Object.keys(extension.preserved).sort(), [...preservedProofInputs].sort());
  const git = (args: string[]) => {
    const result = spawnSync('git', args, {cwd: root});
    assert.equal(result.status, 0, 'Missing actual runner extension history');
    return result.stdout;
  };
  assert.equal(git(['show', '-s', '--format=%P', extension.revision]).toString().trim(), extension.parent);
  git(['merge-base', '--is-ancestor', extension.revision, 'HEAD']);
  git(['merge-base', '--is-ancestor', original, extension.parent]);
  const blob = (revision: string, path: string) => git(['show', `${revision}:${path}`]);
  const tracked = new Set(git(['ls-tree', '--name-only', 'HEAD', '--',
    ...proofRunnerFiles, ...proofRunnerFiles.map(authoredPath)]).toString().trim().split('\n'));
  for (const path of proofRunnerFiles) {
    const current = blob(extension.revision, path);
    assert.equal(hash(current), extension.files[path], 'Unrelated runner extension history');
    const authored = authoredPath(path);
    const typed = tracked.has(authored);
    assert.notEqual(tracked.has(path), typed, 'Expected one reviewed runner original');
    if (typed) checkTypedProofRunner(path, read);
    else assert.equal(hash(read(path)), extension.files[path], 'Changed reviewed runner extension');
    if (path.endsWith('check.mjs')) assert.equal(current.toString(),
      custodyChecker(blob(original, path).toString()), 'Changed checker proof semantics');
  }
  for (const path of preservedProofInputs) {
    const originalBytes = blob(original, path);
    assert.equal(hash(originalBytes), extension.preserved[path], 'Changed original proof input pin');
    assert.equal(hash(blob(extension.revision, path)), hash(originalBytes), 'Changed runner proof input');
    assert.equal(hash(read(path)), hash(originalBytes), 'Changed current runner proof input');
  }
  // Only register the extra custody regression; retain the original tests and
  // their internal 60-second limits byte-for-byte.
  const testPath = 'proofs/relation-chain/proof-check.test.mjs';
  assert.equal(blob(extension.revision, testPath).toString(), blob(original, testPath).toString()
    .replace("import './mutation-retirement.test.mjs';",
      "import './mutation-retirement.test.mjs';\nimport '../bounded-session/proof-command.test.mjs';"));
}
