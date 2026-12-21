// Follow authored fixture imports while keeping the real installed product
// graph external. Product source is never copied as a fixture fallback.
import {dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {realpathSync} from 'node:fs';
import {copyFile, mkdir, readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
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

export async function prepareShortQueryInstallations(root: string, environment: NodeJS.ProcessEnv) {
  const {writeFiniteValuesOperatorFixture} = await import('./test-native-local-source-result.mjs');
  const {adoptNativeLocalForTest} = await import('./fixtures/native-local-adoption.mjs');
  const runtime = join(root, 'node_modules/@actql/local-node/_build/local-runtime');
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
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
}

export const packedReadOpeningFixtureInputs = Object.freeze([
  'adapters/host-node/client-read-opening-local.test.mjs',
  'adapters/host-node/client-read-opening-https.test.mjs',
  'adapters/host-node/client-read-opening-installed.fixture.mjs',
  'adapters/host-node/funded-client-preparation.fixture.mjs',
  'adapters/host-node/client-read-run-capacity.test.mjs',
  'adapters/host-node/client-read-terminator.test.mjs',
  'adapters/host-node/client-read-reorder.test.mjs',
  'adapters/host-node/fixtures/read-121.program.json',
  'adapters/host-node/fixtures/read-121.expected.json',
  'adapters/host-node/client-values-row-limit.test.mjs',
  'adapters/host-node/client-values-row-limit.fixture.mjs',
  'adapters/host-node/client-cancellation-public.test.mjs',
  'adapters/host-node/client-cancellation-attempt-installed.test.mjs',
  'adapters/host-node/client-cancellation-public.fixture.mjs',
  'adapters/host-node/fixtures/installed-owner-cancellation.mjs',
  'adapters/host-node/client-submission-custody-public.test.mjs',
  'adapters/host-node/client-submission-custody-public.fixture.mjs',
  'adapters/host-node/submission-epoch-public.test.mjs',
  'adapters/host-node/client-effect-uncertainty.test.mjs',
  'adapters/host-node/client-owner-observations-public.test.mjs',
  'adapters/host-node/client-effect-cancellation-public.test.mjs',
  'adapters/connectors/salesforce/test/read-compute-effect.fixture.mjs',
  'adapters/connectors/salesforce/test/read-compute-effect.embedded-child.mjs',
  'adapters/connectors/salesforce/test/salesforce-effect-site.fixture.mjs',
  'scripts/fixtures/client-effect-cancellation.child.mjs',
  'adapters/site-node/https-exchange-fixture.mjs',
  'adapters/site-node/combined-journal-close.fixture.mjs',
  'scripts/owned-scratch.mjs',
  'packages/sdk/fixtures/values.json',
  'packages/sdk/fixtures/values.environment.json',
]);

// The isolated copy and its tests use the same installed import decisions.
export function rewritePackedFixtureSource(text: string, {repository, path, support, installedHost}: FixtureRewrite) {
  if (path.endsWith('.mjs') && path !== 'scripts/owned-scratch.mjs') {
    if (path === 'adapters/connectors/salesforce/test/read-compute-effect.fixture.mjs') {
      text = text.replace(
        /import\s+\{\s*openInstalledRemoteHttpHost\s*\}\s+from\s+'\.\.\/\.\.\/\.\.\/host-node\/embedded-local\.mjs';/u,
        "import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';");
      text = text.replace(
        /import\s+\{\s*publishInstalledEffect\s*\}\s+from\s+'\.\.\/\.\.\/\.\.\/host-node\/installed-effect\.mjs';/u,
        "import {publishEffect as publishInstalledEffect} from '@actql/local-node';");
    }
    text = text.replace(/import \{\s*connectEmbeddedLocal\s*\} from ['"](?:\.\.\/)+(?:adapters\/)?host-node\/embedded-local\.mjs['"];/gu,
      "import {connect as connectEmbeddedLocal} from '@actql/local-node';");
    if (path === 'scripts/fixtures/client-effect-cancellation.child.mjs') {
      text = text.replace(
        /import \{\s*openInstalledRemoteHttpHost\s*\} from '\.\.\/\.\.\/adapters\/host-node\/embedded-local\.mjs';/u,
        "import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';");
    }
    if (path === 'adapters/host-node/client-owner-observations-public.test.mjs' ||
        path === 'adapters/host-node/client-values-row-limit.test.mjs' ||
        path === 'adapters/host-node/client-values-row-limit.fixture.mjs' ||
        path === 'adapters/host-node/client-cancellation-public.fixture.mjs') {
      text = text.replace(
        "import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from './embedded-local.mjs';",
        "import {connect as connectEmbeddedLocal} from '@actql/local-node';\n" +
        "import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';");
      text = text.replace(
        "import {connectEmbeddedLocal,openInstalledRemoteHttpHost} from './embedded-local.mjs';",
        "import {connect as connectEmbeddedLocal} from '@actql/local-node';\n" +
        "import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';");
    }
    // These child processes import after registering their fixture hooks.
    text = text.replace(
      /const \{\s*connectEmbeddedLocal,\s*openInstalledRemoteHttpHost\s*\} = await import\('(?:\.\/|(?:\.\.\/)+host-node\/)embedded-local\.mjs'\);/gu,
      "const {connect: connectEmbeddedLocal} = await import('@actql/local-node');\n" +
      "const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');");
    if (path === 'adapters/host-node/client-read-opening-installed.fixture.mjs') {
      for (const relativeModule of ['../connectors/local/site/root-payload-reader.mjs',
        './local-result-authorization.mjs', './in-process-client.mjs']) {
        const target = pathToFileURL(resolve(installedHost, 'adapters/host-node', relativeModule)).href;
        text = text.replace("new URL(" + JSON.stringify(relativeModule) + ", import.meta.url)", "new URL(" + JSON.stringify(target) + ")");
        text = text.replace("new URL('" + relativeModule + "', import.meta.url)", "new URL(" + JSON.stringify(target) + ")");
      }
    }
    if (path === 'adapters/host-node/fixtures/installed-owner-cancellation.mjs') {
      // The fixture hooks the installed Host's imports and opens its public Local entry.
      const host = pathToFileURL(join(installedHost, 'adapters/host-node/embedded-local.mjs')).href;
      text = text.replace("new URL('../embedded-local.mjs', import.meta.url)",
        `new URL(${JSON.stringify(host)})`)
        .replace('await import(installed.href)', "await import('@actql/local-node').then(({connect}) => ({connectEmbeddedLocal: connect}))");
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
      if (target === '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js') {
        return `${statement} ${quote}@actql/local-node/runtime${quote}`;
      }
      if (target === '_build/js/release/build/connectors/salesforce/host_node/host_node.js') {
        return `${statement} ${quote}${pathToFileURL(join(installedHost, target)).href}${quote}`;
      }
      if (!target.startsWith('adapters/')) throw new Error(`Unpackaged fixture import: ${target}`);
      return `${statement} ${quote}${pathToFileURL(join(installedHost, target)).href}${quote}`;
    }).replace(/new URL\('((?:\.\.\/)+spec\/[^']+)', import.meta.url\)/gu,
      (_original: string, specifier: string) => `new URL(${JSON.stringify(pathToFileURL(join(installedHost,
        relative(repository, resolve(repository, path, '..', specifier)))).href)})`);
    text = text.replace(/new URL\(\s*'\.\.\/\.\.\/\.\.\/\.\.\/_build\/js\/release\/build\/connectors_builtin_node\/' \+\s*'connectors_builtin_node\.js', import\.meta\.url\)/gu,
      `new URL(${JSON.stringify(pathToFileURL(join(installedHost,
        '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js')).href)})`);
  }
  return text;
}
