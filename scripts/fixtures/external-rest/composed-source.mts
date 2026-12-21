import assert from 'node:assert/strict';
import {cp, mkdir, mkdtemp, readFile, realpath, rm, symlink, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {resolveConnectorBuildInputs} from '../../connector-build-inputs.mjs';
import {checkNodeAssembly} from '../../connector-node-bundles.mjs';
import {localNodePackageInputs} from '../../local-node-package-inputs.mjs';
import {buildLocalNodeAssets} from '../../build-local-node-assets.mjs';
import {buildLocalNodeAdapters} from '../../build-local-node-adapters.mjs';
import {withHttpsSiteSourceFixture} from '../native-https-site-adoption.mjs';
import {stagePreparedMoonDependencies} from '../prepared-moon-dependencies.mjs';

const coreRoot = fileURLToPath(new URL('../../../', import.meta.url));
const namespace = 'fixture/external_rest_host';
const stockHost = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
const jsBuild = '_build/js/release/build';

// A generated REST connector ships JS and data. Reuse the already compiled
// Core, then let the normal external asset builders select and link its manifest.
export async function composeRestSourceHost({connectorRoot, stockPackage = stockHost}: {
  connectorRoot: string; stockPackage?: string;
}) {
  const scratch = await mkdtemp(join(await realpath(join(coreRoot, '..')), 'rest-composed-'));
  const close = () => rm(scratch, {recursive: true, force: true});
  try {return {...await stageRestSourceHost(scratch, connectorRoot, stockPackage), close};}
  catch (error) {await close(); throw error;}
}

async function stageRestSourceHost(scratch: string, connectorRoot: string, stockPackage: string) {
  const hostRoot = join(scratch, 'host'), providerRoot = join(scratch, 'connector');
  await mkdir(join(hostRoot, 'src'), {recursive: true});
  await cp(connectorRoot, providerRoot, {recursive: true});
  await writeFile(join(hostRoot, 'moon.mod'), `name = "${namespace}"\nversion = "0.0.1"\nsource = "src"\nsupported_targets = "js"\nimport { "actql/actql@0.0.1" }\n`, {flag: 'wx'});
  const {name, version} = JSON.parse(await readFile(join(connectorRoot, 'package.json'), 'utf8'));
  assert.equal(name, '@actql-connectors/acme');
  const buildInputs = resolveConnectorBuildInputs({target: 'js', host: namespace,
    modules: [{namespace, version: '0.0.1', root: hostRoot},
      {namespace: 'actql/actql', version: '0.0.1', root: await realpath(coreRoot)},
      ...stagePreparedMoonDependencies(coreRoot, scratch)],
    packages: [{name, version, root: providerRoot}],
    connectors: [{name: 'acme', package: name, directory: 'src/connectors/acme'}]});
  checkNodeAssembly(hostRoot, true, {buildInputs, installations: true, assembly: 'compute', bridge: 'runtime'});
  const inputs = localNodePackageInputs(hostRoot, {buildInputs});
  const [entry] = inputs.installations;
  assert(entry?.source && entry.effect === undefined && entry.providerBundle === undefined);
  const compiledDirectory = join(hostRoot, 'compiled');
  const modules = join(hostRoot, 'node_modules');
  const destination = join(hostRoot, 'package');
  const nodePackage = join(modules, '@actql/node');
  await mkdir(destination);
  await mkdir(nodePackage, {recursive: true});
  await symlink(destination, join(modules, '@actql/local-node'), 'dir');
  const stockRequire = createRequire(join(stockPackage, 'package.json'));
  for (const name of ['@actql/sdk', '@actql/client-wire', 'undici']) {
    await symlink(dirname(stockRequire.resolve(name)), join(modules, name), 'dir');
  }
  for (const file of ['package.json', 'index.mjs']) {
    await cp(join(stockPackage, '../node', file), join(nodePackage, file));
  }
  const runtime = 'client_values_host_abi';
  const runtimeFiles = inputs.runtimeInputs.filter(input => input.package === runtime).map(input => input.file);
  for (const input of inputs.runtimeInputs) {
    if (input.package === runtime || input.package === 'initial_control_bootstrap') {
      const compiled = join(compiledDirectory, 'js/release/build', input.compiledFile);
      await mkdir(dirname(compiled), {recursive: true});
      await cp(join(coreRoot, jsBuild, input.compiledFile), compiled);
    } else {
      const output = join(destination, jsBuild, input.file);
      await mkdir(dirname(output), {recursive: true});
      await cp(join(stockPackage, jsBuild, input.file), output);
    }
  }
  for (const file of ['package.json', 'index.mjs', 'shared-local-host.mjs', 'connector-installation.mjs',
    'explanation-narrative.mjs', 'observation.mjs']) {
    await cp(join(stockPackage, file), join(destination, file));
  }
  const artifactDirectory = join(destination, '_build/local-runtime');
  await cp(join(stockPackage, '_build/local-runtime'), artifactDirectory, {recursive: true, dereference: true});
  buildLocalNodeAssets({root: hostRoot, inputs: {...inputs, runtimeFiles}, destination, compiledDirectory});
  await buildLocalNodeAdapters({root: hostRoot, inputs, destination, compiledDirectory});
  return {packageDirectory: destination, nodeEntry: join(nodePackage, 'index.mjs'), artifactDirectory, registration: entry.registration,
    profileVersion: entry.source.profileVersion};
}

export async function generatedRestEnvironment(host: Awaited<ReturnType<typeof composeRestSourceHost>>, profilePath: string) {
  const siteFile = 'rest-site.json';
  const profile = await readFile(profilePath, 'utf8');
  const site = await readFile(join(dirname(profilePath), siteFile));
  return withHttpsSiteSourceFixture({profilePath, packageDirectory: host.packageDirectory,
    adoptedSource: {profile, site, siteFile, registration: host.registration},
    resolveSecret() {assert.fail('Source declaration requested a credential');}}, source => source.environmentWire);
}
