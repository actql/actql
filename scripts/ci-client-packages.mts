import {mkdir} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {CLIENT_PACKAGES, packClientPackages, packClientTarball} from './packed-client-packages.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const [phase, directory] = process.argv.slice(2);

if (phase === 'prepare' && directory) {
  await mkdir(directory, {recursive: true});
  for (const name of CLIENT_PACKAGES) {
    if (name !== 'local-node') packClientTarball(repository, directory, name);
  }
  await packClientPackages({repository, destination: join(directory, 'optional-provider'), names: ['provider-ai-sdk']});
} else if (phase === 'complete' && directory) {
  await packClientPackages({repository, destination: directory, pack(name) {
    if (name === 'local-node') packClientTarball(repository, directory, name);
  }});
} else {
  throw new Error('Usage: ci-client-packages.mjs <prepare|complete> <directory>');
}
