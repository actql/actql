import {execFileSync} from 'node:child_process';
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {basename, dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const sourcePackage = 'client_sdk/export';
const packageFile = 'packages/sdk/internal/client-observation.generated.mjs';

export const sdkRuntimePackage = {
  sources: [sourcePackage], script: 'build-sdk-package', files: [packageFile],
};

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  const source = join(root, '_build/js/release/build', sourcePackage, basename(sourcePackage) + '.js');
  const destination = join(root, packageFile);
  const mode = process.argv[2];
  if (mode === '--prepare') {
    // The Connector interface checks read their actual SDK dependency.
    execFileSync('moon', ['build', '--target', 'js', '--release', '--frozen',
      `src/${sourcePackage}`], {cwd: root, stdio: 'inherit'});
  }
  const bytes = readFileSync(source);
  if (mode === '--check') {
    if (!bytes.equals(readFileSync(destination))) throw new Error('StaleClientSdkPackage');
  } else {
    mkdirSync(dirname(destination), {recursive: true});
    writeFileSync(destination, bytes);
  }
}
