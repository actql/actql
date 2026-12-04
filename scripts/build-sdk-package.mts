import {execFileSync} from 'node:child_process';
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const sourcePackage = 'client_sdk/export';
const packageFile = 'packages/sdk/internal/client-observation.generated.mjs';

export const sdkRuntimePackage = {
  sources: [sourcePackage], script: 'build-sdk-package', files: [packageFile],
};

export function linkedSdkSource(output: string): string {
  for (const line of output.trim().split('\n')) {
    if (!line) continue;
    const artifact = JSON.parse(line) as {
      $message_type?: string; package?: string; target_backend?: string; path?: string;
    };
    if (artifact.$message_type === 'artifact' && artifact.package === `actql/actql/${sourcePackage}` &&
        artifact.target_backend === 'js' && artifact.path) return artifact.path;
  }
  throw new Error('MissingClientSdkLinkArtifact');
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  const destination = join(root, packageFile);
  const [mode, linked] = process.argv.slice(2);
  // A containing MoonBit workspace relocates the linked file.
  const source = mode === '--prepare' ? linkedSdkSource(execFileSync('moon',
    ['build', '--target', 'js', '--release', '--frozen', '--output-json', `src/${sourcePackage}`],
    {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']})) : linked;
  if (!source) throw new Error('MissingClientSdkLinkArtifact');
  const bytes = readFileSync(source);
  if (mode === '--check') {
    if (!bytes.equals(readFileSync(destination))) throw new Error('StaleClientSdkPackage');
  } else {
    mkdirSync(dirname(destination), {recursive: true});
    writeFileSync(destination, bytes);
  }
}
