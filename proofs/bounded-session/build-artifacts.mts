import { createHash } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import { join, relative } from 'node:path';

function files(path: string): string[] {
  return readdirSync(path, { withFileTypes: true }).flatMap(entry => entry.isDirectory()
    ? files(join(path, entry.name)) : entry.isFile() ? [join(path, entry.name)] : []);
}
// Digests of the test executables that Moon built for one package and target.
export function artifacts(root: string, target: string, packagePath: string): Readonly<Record<string, string>> {
  const directory = join(root, '_build', target, 'debug/test', packagePath);
  const paths = files(directory).filter(path => /\.(js|wasm|exe)$/.test(path));
  if (paths.length === 0) throw new Error(`No test artifacts for ${target}/${packagePath}`);
  return Object.fromEntries(paths.sort().map(path =>
    [relative(root, path), createHash('sha256').update(readFileSync(path)).digest('hex')]));
}
