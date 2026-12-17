import {execFileSync} from 'node:child_process';
import {lstatSync, mkdirSync, readFileSync, realpathSync, symlinkSync, writeFileSync} from 'node:fs';
import {dirname, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';

const sourcePackage = 'client_sdk/export';
const packageFile = 'packages/sdk/internal/client-observation.generated.mjs';

export const sdkRuntimePackage = {
  sources: [sourcePackage], script: 'build-sdk-package', files: [packageFile],
};

export function linkedSdkSource(output: string): string {
  return linkedMoonJsSource(output, sourcePackage);
}

export function linkedMoonJsSource(output: string, owner: string): string {
  return linkedMoonArtifact(output, owner, 'js');
}

export function linkedMoonArtifact(output: string, owner: string, target: 'js' | 'native'): string {
  for (const line of output.trim().split('\n')) {
    if (!line) continue;
    const artifact = JSON.parse(line) as {
      $message_type?: string; package?: string; target_backend?: string; path?: string;
    };
    if (artifact.$message_type === 'artifact' && artifact.package === `actql/actql/${owner}` &&
        artifact.target_backend === target && artifact.path) return artifact.path;
  }
  throw new Error(target === 'js' && owner === sourcePackage ? 'MissingClientSdkLinkArtifact'
    : `Missing MoonBit ${target === 'js' ? 'JS' : 'Native'} artifact for ${owner}`);
}

export function stageCoreJsFixtures(root: string, linked: string) {
  const checkout = realpathSync(root);
  const artifact = realpathSync(resolve(checkout, linked));
  const location = /^(.*[/\\]js)[/\\]release[/\\]build[/\\]/u.exec(artifact);
  const backend = location?.[1];
  if (!backend?.startsWith(join(checkout, '_build') + sep)) {
    throw new Error('MissingCoreJsFixtureDirectory');
  }
  const supplier = join(checkout, 'adapters', 'host-node', 'ordinary-node-resource-runtime.cjs');
  if (!lstatSync(supplier, {throwIfNoEntry: false})?.isFile()) {
    throw new Error('Core JS requires the checkout TypeScript emit. Run npm ci first.');
  }

  // The compiled tests resolve their existing relative imports from the
  // backend directory. Link the original trees so Node keeps module identity
  // and resolves each module's own dependencies from this checkout.
  const missing = ['adapters', 'scripts', 'spec'].filter(name => {
    const original = join(checkout, name);
    if (realpathSync(original) !== original) {
      throw new Error(`Foreign Core JS fixture source: ${original}`);
    }
    const destination = join(backend, name);
    if (!lstatSync(destination, {throwIfNoEntry: false})) return true;
    if (realpathSync(destination) !== original) {
      throw new Error(`Foreign Core JS fixture location: ${destination}`);
    }
    return false;
  });
  for (const name of missing) {
    symlinkSync(relative(backend, join(checkout, name)), join(backend, name), 'dir');
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  const destination = join(root, packageFile);
  const [mode, linked] = process.argv.slice(2);
  // A containing MoonBit workspace relocates the linked file.
  const prepareCoreJs = mode === '--prepare-core-js';
  const source = mode === '--prepare' || prepareCoreJs ? linkedSdkSource(execFileSync('moon',
    ['build', '--target', 'js', '--release', '--frozen', '--output-json', `src/${sourcePackage}`],
    {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']})) : linked;
  if (!source) throw new Error('MissingClientSdkLinkArtifact');
  const bytes = readFileSync(source);
  if (mode === '--check') {
    if (!bytes.equals(readFileSync(destination))) throw new Error('StaleClientSdkPackage');
  } else {
    if (prepareCoreJs) stageCoreJsFixtures(root, source);
    mkdirSync(dirname(destination), {recursive: true});
    writeFileSync(destination, bytes);
  }
}
