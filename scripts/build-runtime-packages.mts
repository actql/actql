// Build from this checkout, never from committed runtime output. Package users
// receive these files in the tarball and do not need MoonBit or install hooks.
import {execFileSync} from 'node:child_process';
import {existsSync, readFileSync, readdirSync} from 'node:fs';
import {dirname, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';
import {linkedSdkSource, sdkRuntimePackage} from './build-sdk-package.mjs';
import {occurrences, repositoryOccurrences, violations} from './check-owned-contract-versions.mjs';
import {assertGeneratedOwnedContracts} from './generated-owned-contracts.mjs';
import {checkPreparedRuntimeLinks, linkedRuntimeFile, runtimePackageInputs} from './runtime-package-inputs.mjs';
import {packageMetadata} from './connector-build-inputs.mjs';

import type {ExternalLocalNodePackageInputs} from './local-node-package-inputs.mjs';
import type {checkInterfaceOwners} from './check-interface-owners.mjs';

type PackageInputs = ReturnType<typeof runtimePackageInputs>;
type RuntimePackage = PackageInputs[keyof PackageInputs] & {args?: readonly string[]};
type InterfaceOptions = NonNullable<Parameters<typeof checkInterfaceOwners>[1]>;
type RuntimeOptions = {jobs?: number; preparedLinkDigest?: string;
  checkInterfaces?: (root: string, options: InterfaceOptions) => unknown | PromiseLike<unknown>};

const root = fileURLToPath(new URL('../', import.meta.url));
const packages: Record<string, RuntimePackage> = runtimePackageInputs(root);
// A resolved external Host compiles only the inventory's exact package
// targets. Its workspace is supplied by the trusted build harness; this
// function never resolves modules from a registry or rewrites Core inputs.
export async function buildExternalLocalNodeRuntime({inputs, destination, compiledDirectory}: {inputs: ExternalLocalNodePackageInputs; destination: string; compiledDirectory: string}) {
  const {buildLocalNodeAssets} = await import('./build-local-node-assets.mjs');
  const resolved = inputs.buildInputs;
  if (resolved === undefined || existsSync(compiledDirectory)) {
    throw new Error('ExternalLocalNodeBuildNeedsFreshOutput');
  }
  resolved.outputPath(relative(resolved.host.root, join(compiledDirectory, 'sentinel')));
  const inventory = JSON.parse(readFileSync(join(inputs.coreRoot,
    'scripts/owned-contract-version-legacy.json'), 'utf8')) as Parameters<typeof violations>[1];
  const source = repositoryOccurrences(inputs.coreRoot);
  // Core's reviewed contexts do not grant an external Source writer the same
  // token. Package inputs need not have their own Git checkout.
  const external: ReturnType<typeof occurrences> = [];
  const inspectText = (path: string, ownerPath: string) => {
    const bytes = readFileSync(path);
    if (bytes.includes(0)) return;
    let text;
    try {text = new TextDecoder('utf-8', {fatal: true}).decode(bytes);} catch {return;}
    external.push(...occurrences(text, ownerPath));
  };
  const pending = inputs.runtimeInputs.map(entry => ({name: entry.qualifiedPackage,
    from: resolved.host.namespace})), inspected = new Set();
  while (pending.length) {
    const {name, from} = pending.pop()!;
    if (name.startsWith('moonbitlang/core/') || inspected.has(name)) continue;
    inspected.add(name);
    const owner = resolved.modules.find(module => name === module.namespace || name.startsWith(module.namespace + '/'));
    if (owner?.root === inputs.coreRoot) continue;
    const manifest = resolved.resolvePackage(name, from), directory = dirname(manifest);
    for (const imported of packageMetadata(manifest).productionImports) {
      pending.push({name: imported, from: owner!.namespace});
    }
    for (const entry of readdirSync(directory, {withFileTypes: true})) {
      const path = join(directory, entry.name);
      if (entry.name.endsWith('.mbt') && !/_(?:wb)?test\.mbt$/u.test(entry.name)) {
        if (!entry.isFile()) throw new Error('AliasedExternalContractSource');
        inspectText(path, `${owner!.namespace}:${relative(owner!.root, path)}`);
      }
    }
  }
  const {localNodeAdapterSourceInputs} = await import('./build-local-node-adapters.mjs');
  const adapterSources = await localNodeAdapterSourceInputs({root: resolved.host.root, inputs});
  for (const item of [...adapterSources, ...inputs.dataInputs]) {
    const owner = resolved.modules.find(module => item.source.startsWith(module.root + sep));
    if (owner?.root !== inputs.coreRoot) {
      if (owner === undefined) throw new Error('ForeignExternalContractSource');
      inspectText(item.source, `${owner!.namespace}:${relative(owner!.root, item.source)}`);
    }
  }
  const rejected = violations(external, inventory);
  if (rejected.length) throw new Error('Unadmitted external source contract contexts:\n' +
    rejected.map(item => `${item.path}:${item.line}: ${item.token}`).join('\n'));
  assertGeneratedOwnedContracts({source, generated: [], inventory});
  const byModule = new Map<string, string[]>();
  for (const entry of inputs.runtimeInputs) {
    const targets = byModule.get(entry.moduleRoot) ?? [];
    targets.push(entry.target);
    byModule.set(entry.moduleRoot, targets);
  }
  for (const [moduleRoot, targets] of byModule) {
    execFileSync('moon', ['build', '--frozen', '--target', 'js', '--release',
      '--target-dir', compiledDirectory, ...targets], {cwd: moduleRoot, stdio: 'inherit'});
  }
  buildLocalNodeAssets({root: resolved.host.root, inputs, destination, compiledDirectory});
  buildLocalNodeAssets({root: resolved.host.root, inputs, destination, compiledDirectory, check: true});
  const generated = inputs.runtimeFiles.flatMap(path => {
    const file = join(destination, '_build/js/release/build', path);
    return occurrences(readFileSync(file, 'utf8'), file);
  });
  assertGeneratedOwnedContracts({source, generated, inventory});
}

// The normal CLI always resolves the real source-side gate. An imported
// scheduling fixture may supply an explicit admission/refusal port; that
// result is not an interface-Owner proof or a product admission capability.
async function checkSourceInterfaces(root: string, options: InterfaceOptions) {
  const {checkInterfaceOwners} = await import('./check-interface-owners.mjs');
  await checkInterfaceOwners(root, options);
}

export async function prepareRuntimePackages(requested: readonly string[],
  {checkInterfaces = checkSourceInterfaces, jobs, preparedLinkDigest}: RuntimeOptions = {}) {
if (jobs !== undefined && jobs !== 1) throw new Error('Runtime package construction requires one selected build slot');
const inventory = JSON.parse(readFileSync(join(root,
  'scripts/owned-contract-version-legacy.json'), 'utf8')) as Parameters<typeof violations>[1];
const source = repositoryOccurrences(root);
assertGeneratedOwnedContracts({source, generated: [], inventory});
for (const name of requested) {
  if (!Object.hasOwn(packages, name)) throw new Error(`Unknown runtime package: ${name}`);
}
const selected = new Set(requested.length ? requested : Object.keys(packages));
const entries = [...selected].map(name => packages[name]);
await checkInterfaces(root, {manifests: [...selected].map(name => `packages/${name}/package.json`)});
const linksSdk = selected.has('sdk');
const owners = [...new Set(entries.flatMap(item => item.sources))];
let sdkSource;
if (preparedLinkDigest !== undefined) {
  checkPreparedRuntimeLinks(root, owners, preparedLinkDigest);
  if (linksSdk) sdkSource = join(root, linkedRuntimeFile(sdkRuntimePackage.sources[0]));
} else {
  const buildOutput = execFileSync('moon', ['build', '--target', 'js', '--release',
    ...(jobs === undefined ? [] : ['-j', String(jobs)]),
    ...(linksSdk ? ['--output-json'] : []),
    ...owners.map(path => `src/${path}`)],
  {cwd: root, encoding: 'utf8', stdio: linksSdk ? ['ignore', 'pipe', 'inherit'] : 'inherit'});
  if (linksSdk) sdkSource = linkedSdkSource(buildOutput);
}
for (const item of entries) {
  const linked = item.script === sdkRuntimePackage.script ? sdkSource : undefined;
  execFileSync(process.execPath, [`scripts/${item.script}.mjs`, ...(linked ? ['--stage', linked] : item.args ?? [])],
    {cwd: root, stdio: 'inherit'});
  // Tracked wrapper copies still have to match their source; preparation must
  // not repair them silently and hide a source/wrapper mismatch from CI.
  execFileSync(process.execPath, [`scripts/${item.script}.mjs`, '--check', ...(linked ? [linked] : [])],
    {cwd: root, stdio: 'inherit'});
}
const generated = entries.flatMap(item => item.files.flatMap(path =>
  occurrences(readFileSync(join(root, path), 'utf8'), path)));
assertGeneratedOwnedContracts({source, generated, inventory});
}

// The actual CLI and scheduling controls share this closed argument boundary.
// Its default still resolves the real source-side interface gate.
export async function runRuntimePackageCommand(args: readonly string[], options: RuntimeOptions = {}) {
  const requested = [...args];
  let jobs;
  if (requested[0] === '--moon-jobs') {
    if (requested[1] !== '1') throw new Error('Runtime package construction requires one selected build slot');
    jobs = 1;
    requested.splice(0, 2);
  }
  await prepareRuntimePackages(requested, {...options, jobs});
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  await runRuntimePackageCommand(process.argv.slice(2),
    {preparedLinkDigest: process.env.ACTQL_PREPACK_LINK_DIGEST});
}
