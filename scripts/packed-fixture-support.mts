// Follow authored fixture imports while keeping the real installed product
// graph external. Product source is never copied as a fixture fallback.
import {dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {realpathSync} from 'node:fs';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {build} from 'esbuild';
import {localModuleGraphInputs} from './adapter-module-graph.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';

type FixturePaths = {repository: string; destination: string};
type FixtureRewrite = Pick<FixturePaths, 'repository'> & {
  path: string; support: readonly string[]; installedHost: string;
};

export function packedFixtureSupport(root: string, entries: readonly string[],
  {productEntries}: {productEntries?: readonly string[]} = {}) {
  root = realpathSync(root);
  const {adapterEntries, runtimeFiles} = productEntries === undefined
    ? localNodePackageInputs(root) : {adapterEntries: productEntries, runtimeFiles: []};
  // The installed Host owns these compiled inputs. Discover its adapter
  // sources without requiring the checkout to have built those binaries.
  const runtime = runtimeFiles.map(file => resolve(root, '_build/js/release/build', file));
  const product = localModuleGraphInputs(root, adapterEntries, {external: runtime});
  const modules = localModuleGraphInputs(root, entries.filter(path => path.endsWith('.mjs')), {
    external: [...product.map(path => resolve(root, path)),
      join(root, 'packages/*'), join(root, '_build/*')],
  });
  const support = [...new Set([...entries, ...modules])].sort();
  for (const path of support) {
    const suffix = relative(root, resolve(root, path));
    if (isAbsolute(suffix) || suffix === '..' || suffix.startsWith('..' + sep)) {
      throw new Error(`Unpackaged fixture import: ${path}`);
    }
  }
  return support;
}

export async function stagePackedModelDiagnostic({repository, destination}: FixturePaths) {
  const name = 'packed-infer-preparation-diagnostic.mjs';
  await copyFile(join(repository, 'scripts', 'fixtures', name), join(destination, name));
}

export async function stagePackedQueryJournal({repository, destination}: FixturePaths) {
  const name = 'packed-query-journal.mjs';
  // Keep the generated Journal format with the fixture that observes it.
  await build({
    entryPoints: [join(repository, 'scripts', 'fixtures', name)],
    outfile: join(destination, name),
    bundle: true,
    platform: 'node',
    format: 'esm',
  });
}

const adoptedHostFixtures = ['packed-adopted-source-free.mjs', 'release-sourcefree-io.mjs'] as const;

// The recovery child resolves relative imports beside its own Source observer.
export async function stagePackedInferSourceObserver({repository, destination}: FixturePaths) {
  for (const name of ['two-source-public-query.mjs', 'public-query-input.mjs', ...adoptedHostFixtures]) {
    await copyFile(join(repository, 'scripts', 'fixtures', name), join(destination, name));
  }
}

export async function stagePackedSingleInferFixtures({repository, destination}: FixturePaths) {
  for (const name of ['installed-infer-fixture.mjs', 'installed-acquired-infer-fixture.mjs', 'model-provider-binding-fixture.mjs',
    'model-custody-fixture.mjs', ...adoptedHostFixtures,
    'packed-infer-http-peer.mjs', 'committed-model-settlement.fixture.mjs',
    'packed-single-infer-adopted.mjs', 'graph-original-carrier-cleanup.mjs',
    'graph-graft-source-input.mjs', 'graph-union-source-input.mjs',
    'packed-native-model-capacity.mjs', 'native-remote-connection.mjs']) {
    await copyFile(join(repository, 'scripts', 'fixtures', name), join(destination, name));
  }
  await stagePackedModelDiagnostic({repository, destination});
  const baseEnvironment = await readFile(join(repository, 'spec/local-check-environment.json'), 'utf8');
  await writeFile(join(destination, 'base-environment.json'), baseEnvironment.trimEnd());
}

export async function stageShortQueryFixtures({repository, destination}: FixturePaths) {
  const entry = 'scripts/fixtures/packed-short-queries.mjs';
  const files = [];
  for (const path of packedFixtureSupport(repository, [entry])) {
    const suffix = relative('scripts/fixtures', path);
    if (isAbsolute(suffix) || suffix === '..' || suffix.startsWith('..' + sep)) {
      throw new Error(`Unpackaged short-query fixture: ${path}`);
    }
    const name = path === entry ? 'short-queries.mjs' : suffix;
    const target = join(destination, name);
    await mkdir(dirname(target), {recursive: true});
    await copyFile(join(repository, path), target);
    files.push(name);
  }
  return files;
}

export async function readPackedLocalRuntime(root: string) {
  const entry = join(root, 'node_modules/@actql/local-node/adapters/host-node/local-files-native.mjs');
  const {readNodeLocalRuntime}: typeof import('../adapters/host-node/local-files-native.mjs') =
    await import(pathToFileURL(entry).href);
  const {runtime, artifact} = await readNodeLocalRuntime();
  return {runtime, artifact: JSON.parse(artifact)};
}

export async function prepareShortQueryInstallations(root: string, environment: NodeJS.ProcessEnv) {
  const {writeFiniteValuesOperatorFixture} = await import('./test-native-local-source-result.mjs');
  const {adoptNativeLocalForTest} = await import('./fixtures/native-local-adoption.mjs');
  const {runtime, artifact} = await readPackedLocalRuntime(root);
  // Each Host owns an independent Native adoption. Result reads are granted
  // for the short-query corpus, including its explicit named Result.
  for (const name of ['.actql', 'ordered-inline-string-agg-state', 'short-local', 'short-remote', 'short-held']) {
    const directory = join(root, name);
    const configurationDirectory = await writeFiniteValuesOperatorFixture({
      artifactDirectory: runtime, artifact, directory, configuredHttps: name === 'short-remote',
      resultNames: ['answer', 'main', 'named'], computeOutcome: name === 'short-held' ? 'delegate' : 'allow',
    });
    await adoptNativeLocalForTest({runtime, directory, configurationDirectory, environment});
  }
  return {runtime, artifact};
}

export const packedReadOpeningFixtureInputs = Object.freeze([
  'adapters/host-node/client-read-opening-local.test.mjs',
  'adapters/host-node/client-read-opening-https.test.mjs',
  'adapters/host-node/client-read-current-account.test.mjs',
  'adapters/host-node/client-read-opening-installed.fixture.mjs',
  'adapters/host-node/client-read-opening-adopted.fixture.mjs',
  'adapters/host-node/client-read-run-capacity.test.mjs',
  'adapters/host-node/client-read-terminator.test.mjs',
  'adapters/host-node/client-read-reorder.test.mjs',
  'adapters/host-node/fixtures/read-121.program.json',
  'adapters/host-node/fixtures/read-121.expected.json',
  'adapters/host-node/client-values-row-limit.test.mjs',
  'adapters/host-node/client-values-row-limit.fixture.mjs',
  'adapters/site-node/https-exchange-fixture.mjs',
  'scripts/owned-scratch.mjs',
  'packages/sdk/fixtures/values.json',
  'packages/sdk/fixtures/values.environment.json',
]);

// The isolated copy and its tests use the same installed import decisions.
export function rewritePackedFixtureSource(text: string, {repository, path, support, installedHost}: FixtureRewrite) {
  if (path.endsWith('.mjs') && path !== 'scripts/owned-scratch.mjs') {
    if (path === 'adapters/host-node/client-read-opening-installed.fixture.mjs') {
      for (const relativeModule of ['./client-http.mjs', './in-process-result.mjs']) {
        const target = pathToFileURL(resolve(installedHost, 'adapters/host-node', relativeModule)).href;
        text = text.replace("new URL(" + JSON.stringify(relativeModule) + ", import.meta.url)", "new URL(" + JSON.stringify(target) + ")");
        text = text.replace("new URL('" + relativeModule + "', import.meta.url)", "new URL(" + JSON.stringify(target) + ")");
      }
    }
    text = text.replace(/(from|^[ \t]*import)\s+(['"])([^'"\r\n]+)\2/gmu,
      (original: string, statement: string, quote: string, specifier: string) => {
      if (specifier.startsWith('node:') || specifier.startsWith('@actql/')) return original;
      const target = relative(repository, resolve(repository, path, '..', specifier));
      if (support.includes(target)) return original;
      if (target === 'packages/node/index.mjs') return `${statement} ${quote}@actql/node${quote}`;
      if (target === 'packages/local-node/http-host.mjs') return `${statement} ${quote}@actql/local-node/http-host${quote}`;
      if (target === 'packages/client-wire/index.mjs') return `${statement} ${quote}@actql/client-wire${quote}`;
      if (target === 'packages/sdk/index.mjs') return `${statement} ${quote}@actql/sdk${quote}`;
      if (target === 'packages/sdk/host-port.mjs') return `${statement} ${quote}@actql/sdk/host-port${quote}`;
      if (target === 'packages/sdk/internal/private-source-preparation.mjs') {
        return `${statement} ${quote}@actql/sdk/_internal/source-preparation${quote}`;
      }
      if (target === '_build/js/release/build/connectors/salesforce/host_node/host_node.js') {
        return `${statement} ${quote}${pathToFileURL(join(installedHost, target)).href}${quote}`;
      }
      if (!target.startsWith('adapters/')) throw new Error(`Unpackaged fixture import: ${target}`);
      return `${statement} ${quote}${pathToFileURL(join(installedHost, target)).href}${quote}`;
    }).replace(/new URL\('((?:\.\.\/)+spec\/[^']+)', import.meta.url\)/gu,
      (_original: string, specifier: string) => `new URL(${JSON.stringify(pathToFileURL(join(installedHost,
        relative(repository, resolve(repository, path, '..', specifier)))).href)})`);
  }
  return text;
}
