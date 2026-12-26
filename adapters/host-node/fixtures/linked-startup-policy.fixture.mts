import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {initialControlPackage, linkInitialControlReceiver} from '../../../scripts/client-bridge-mirrors.mjs';

const root = new URL('../../../', import.meta.url);
const policy = fileURLToPath(new URL(
  `_build/js/release/build/actql/actql/${initialControlPackage}/${initialControlPackage}.js`, root));

export function linkedStartupModule(relativePath: string) {
  return linkInitialControlReceiver(readFileSync(new URL(relativePath, root)), policy);
}

export function requireLinkedStartupModule<T>(relativePath: string): T {
  const directory = mkdtempSync(join(tmpdir(), 'actql-linked-startup-module-'));
  try {
    const module = join(directory, basename(relativePath));
    writeFileSync(module, linkedStartupModule(relativePath));
    return createRequire(import.meta.url)(module) as T;
  } finally {
    rmSync(directory, {recursive: true});
  }
}
