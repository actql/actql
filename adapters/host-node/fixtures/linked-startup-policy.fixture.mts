import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {initialControlPackage, linkInitialControlReceiver} from '../../../scripts/client-bridge-mirrors.mjs';

const root = new URL('../../../', import.meta.url);
const policy = fileURLToPath(new URL(
  `_build/js/release/build/${initialControlPackage}/${initialControlPackage}.js`, root));

export function linkedStartupModule(relativePath: string) {
  return linkInitialControlReceiver(readFileSync(new URL(relativePath, root)), policy);
}
