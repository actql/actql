// Source state of the tree that the pipeline harness compiles. The digest
// detects a source change during a run and an unrestored mutation; it is not
// compared with any recorded value.
import { readFileSync, readdirSync, lstatSync } from 'node:fs';
import { join, relative } from 'node:path';
import { createHash } from 'node:crypto';
import type { BinaryLike } from 'node:crypto';

type Snapshot = { sources: Record<string, string>; digest: string };

export const hash = (value: BinaryLike): string => createHash('sha256').update(value).digest('hex');
export const snapshotDirectories: readonly string[] = Object.freeze(['src', 'vendor', 'packages/sqlite-binding/src']);
// Build and test-runtime inputs outside the source directories that a
// materialized workspace also needs. Missing members are skipped.
export const snapshotFiles: readonly string[] = Object.freeze(['scripts/native-cxx-link-driver.sh', 'scripts/ar',
  'toolchain.json', 'moon.mod', 'moon.work', 'packages/sqlite-binding/moon.mod', 'package.json', 'package-lock.json',
  'docs/spec/language.md', 'docs/spec/execution.md',
  'scripts/owned-scratch.mjs', 'adapters/host-node/ordinary-node-resource-runtime.cjs']);
const generatedFixture = 'src/query_integration/relation_pipeline_batch_wbtest.mbt';

function files(path: string): string[] {
  return readdirSync(path, { withFileTypes: true }).flatMap(e => e.isDirectory()
    ? files(join(path, e.name)) : e.isFile() ? [join(path, e.name)] : []);
}
export function snapshot(root: string): Snapshot {
  const present = (path: string) => lstatSync(path, {throwIfNoEntry: false}) !== undefined;
  const paths = snapshotDirectories.map(p => join(root, p)).filter(present).flatMap(files)
    .concat(snapshotFiles.map(p => join(root, p)).filter(present))
    .filter(p => relative(root, p) !== generatedFixture).sort();
  const sources = Object.fromEntries(paths.map(p => [relative(root, p), hash(readFileSync(p))]));
  return { sources, digest: hash(JSON.stringify(sources)) };
}
