// Two source-only, process-owned workspaces. Build outputs are never copied.
import assert from 'node:assert/strict';
import { existsSync, lstatSync, mkdirSync, readFileSync, readdirSync, realpathSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { randomUUID } from 'node:crypto';
import type { Stats } from 'node:fs';
import { stagePreparedMoonDependencies } from '../../scripts/fixtures/prepared-moon-dependencies.mjs';
import { createOwnedScratch } from '../../scripts/owned-scratch.mjs';
import { hash, snapshot, snapshotDirectories } from './inventory.mjs';

type SourceSnapshot = { sources: Record<string, string>; digest: string };
type WorkspaceRole = 'normal' | 'pristine' | 'mutable';
type WorkspaceRef = { root: string; id: string };
export type WorkspaceIdentity<Role extends WorkspaceRole = WorkspaceRole> = Readonly<WorkspaceRef & {
  role: Role;
  check(): SourceSnapshot;
}>;
type MutationWorkspaceSet = Readonly<{
  pristine: WorkspaceIdentity<'pristine'>;
  mutable: WorkspaceIdentity<'mutable'>;
  source: SourceSnapshot;
  evidence: { pristine: WorkspaceRef; mutable: WorkspaceRef };
  passed(): void;
}>;

function rejectLinks(path: string): void {
  const entry = lstatSync(path);
  assert(!entry.isSymbolicLink(), 'Linked source or build path is not isolated');
  if (entry.isDirectory()) for (const child of readdirSync(path)) rejectLinks(join(path, child));
}
// Proof workspaces keep independent regular files under _build. The linked
// whitebox driver resolves its relative import from the JS backend directory.
export function stageProofNodeRuntime(root: string) {
  const name = 'adapters/host-node/ordinary-node-resource-runtime.cjs';
  const body = readFileSync(join(root, name));
  const destination = join(root, '_build/js', name);
  if (existsSync(destination)) {
    assert(lstatSync(destination).isFile(), 'Linked proof runtime input');
    assert.deepEqual(readFileSync(destination), body, 'Proof runtime input changed');
    return;
  }
  mkdirSync(dirname(destination), {recursive: true});
  writeFileSync(destination, body, {flag: 'wx'});
}

export function workspaceIdentity<Role extends WorkspaceRole>(
  root: string, role: Role, expectedSource: SourceSnapshot | null = null,
): WorkspaceIdentity<Role> {
  const path = realpathSync(root);
  const identity = lstatSync(path);
  const id = randomUUID();
  let buildRoot: Stats | null = null;
  return Object.freeze({ root: path, role, id,
    check() {
      const current = lstatSync(path);
      assert(!current.isSymbolicLink() && current.isDirectory() && current.dev === identity.dev && current.ino === identity.ino
        && realpathSync(root) === path, 'Execution workspace was replaced');
      for (const directory of snapshotDirectories) if (existsSync(join(path, directory))) rejectLinks(join(path, directory));
      const build = join(path, '_build');
      if (existsSync(build)) {
        rejectLinks(build);
        const currentBuild = lstatSync(build);
        assert(currentBuild.isDirectory(), 'Build root is not a directory');
        if (buildRoot) assert(currentBuild.dev === buildRoot.dev && currentBuild.ino === buildRoot.ino,
          'Execution build workspace was replaced');
        else buildRoot = currentBuild;
      } else assert(!buildRoot, 'Execution build workspace was removed');
      const source: SourceSnapshot = snapshot(path);
      // Deduplicate shared ancestors only inside this check. Every subsequent
      // check still reads all source bytes and inspects each inventoried prefix.
      const checkedPrefixes = new Set();
      for (const input of Object.keys(source.sources)) {
        const components = input.split('/');
        for (let end = 1; end <= components.length; end++) {
          const prefix = join(path, ...components.slice(0, end));
          if (checkedPrefixes.has(prefix)) continue;
          assert(!lstatSync(prefix).isSymbolicLink(), 'Linked inventoried source input');
          checkedPrefixes.add(prefix);
        }
      }
      if (expectedSource) assert.deepEqual(source, expectedSource, 'Pristine execution source changed');
      return source;
    },
  });
}

export async function mutationWorkspaces(root: string): Promise<MutationWorkspaceSet> {
  const source = workspaceIdentity(root, 'normal').check();
  const scratch = await createOwnedScratch({ parent: join(root, '.artifacts/relation-pipeline/workspaces'),
    prefix: 'mutation-', label: 'relation-pipeline workspaces' });
  const materialize = <Role extends 'pristine' | 'mutable'>(role: Role): WorkspaceIdentity<Role> => {
    const directory = join(scratch.path, role);
    mkdirSync(directory);
    // Keep the original moon.work member path and give each workspace its
    // own copy of the prepared, pinned dependencies.
    const packages = join(directory, 'packages');
    mkdirSync(packages);
    stagePreparedMoonDependencies(root, packages, join(directory, '.mooncakes'));
    for (const [path, expected] of Object.entries(source.sources)) {
      // The staged binding's source is checked with the rest of the snapshot.
      if (path.startsWith('packages/sqlite-binding/')) continue;
      assert(!path.split('/').some(part => part === '..' || part === '.') && !path.startsWith('/'), 'Invalid snapshot path');
      const from = join(root, path);
      assert(lstatSync(from).isFile() && !lstatSync(from).isSymbolicLink(), 'Non-regular workspace input');
      const bytes = readFileSync(from);
      assert.equal(hash(bytes), expected, 'Source changed during workspace materialization');
      const to = resolve(directory, path);
      mkdirSync(dirname(to), { recursive: true });
      writeFileSync(to, bytes, { flag: 'wx', mode: lstatSync(from).mode & 0o777 });
    }
    assert.deepEqual(snapshot(directory), source, 'Materialized source differs');
    return workspaceIdentity(directory, role, role === 'pristine' ? source : null);
  };
  const pristine = materialize('pristine'), mutable = materialize('mutable');
  assert.notEqual(pristine.root, mutable.root);
  assert.deepEqual(snapshot(root), source, 'Original source changed during materialization');
  return Object.freeze({ pristine, mutable, source,
    evidence: { pristine: { id: pristine.id, root: pristine.root }, mutable: { id: mutable.id, root: mutable.root } },
    passed() {
      assert.deepEqual(pristine.check(), source, 'Pristine source not retained');
      assert.deepEqual(mutable.check(), source, 'Mutable source not restored exactly');
      assert.deepEqual(snapshot(root), source, 'Original source not retained');
      scratch.passed();
    },
  });
}
