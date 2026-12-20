import {createRequire} from 'node:module';
import {spawnSync} from 'node:child_process';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {withPackedQueryEvidence} from './packed-query-evidence.mjs';
import {packedClientPackage, packedNpmCache, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {adoptNativeLocalForTest} from './fixtures/native-local-adoption.mjs';
import {adoptNativeDuckDbQueryFixture} from './fixtures/native-duckdb-query-adoption.mjs';
import {writeFiniteValuesOperatorFixture} from './test-native-local-source-result.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const revision = spawnSync('git', ['rev-parse', 'HEAD'], {
  cwd: repository, encoding: 'utf8'});
if (revision.status !== 0) throw new Error('PackedRevisionUnavailable');
await withPackedQueryEvidence({revision: revision.stdout.trim(),
  scratch: join(repository, '..', '.codex-scratch'),
  keepArtifacts: process.argv.includes('--keep-artifacts'),
  githubOutput: process.env.GITHUB_OUTPUT},
async ({root, directory, run, recordTarball}) => {
  console.log(`Result description evidence: ${directory}`);
  const env = {...process.env, npm_config_cache: packedNpmCache(root)};
  const packages = ['client-wire', 'sdk', 'run-host-core', 'local-node', 'node'];
  for (const name of packages) {
    await packedClientPackage({repository, name, destination: root,
      pack: () => run('npm', ['pack', '--pack-destination', root, '--json'], {
        cwd: join(repository, 'packages', name), env})});
    recordTarball(join(root, `actql-${name}-0.0.0-development.tgz`));
  }
  await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
  run('npm', ['install', '--ignore-scripts', '--no-save', ...packages.map(name =>
    join(root, `actql-${name}-0.0.0-development.tgz`)), await pinnedDuckDBPackage(repository)], {env});
  const packageDirectory = join(root, 'node_modules/@actql/local-node');
  const runtime = await realpath(join(packageDirectory, '_build/local-runtime'));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  for (const mode of ['local', 'remote']) {
    const directory = join(root, `description-${mode}`);
    const configurationDirectory = await writeFiniteValuesOperatorFixture({
      artifactDirectory: runtime, artifact, directory, resultName: 'answer',
      resultFormats: ['csv', 'json', 'jsonl'],
      // Keep the existing multi-frame delivery payload above 64 KiB.
      resultBytes: mode === 'local' ? 128 * 1024 : undefined,
      configuredHttps: mode === 'remote',
    });
    await adoptNativeLocalForTest({runtime, directory, configurationDirectory, environment: env});
  }
  const require = createRequire(join(root, 'package.json'));
  const {DuckDBInstance}: typeof import('@duckdb/node-api') = require('@duckdb/node-api');
  const database = join(root, 'description.duckdb');
  const original = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
  try {
    const connection = await original.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
      await connection.run('INSERT INTO records VALUES (1, 10), (2, 20)');
    } finally {connection.closeSync();}
  } finally {original.closeSync();}
  await adoptNativeDuckDbQueryFixture({directory: join(root, 'description-running-source'),
    database, schema: 'main', table: 'records', alias: 'description.records',
    reverseSourceFields: false, resultNames: ['answer']}, packageDirectory);
  await writeFile(join(root, 'acceptance.mjs'), await readFile(join(repository,
    'scripts/fixtures/packed-result-description.mjs')));
  run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
    '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1']);
  const runtimeEnv: NodeJS.ProcessEnv = {...env, PATH: `${dirname(process.execPath)}:/usr/bin:/bin`,
    NODE_EXTRA_CA_CERTS: join(root, 'remote.crt')};
  for (const name of ['MOON_HOME', 'ACTQL_LOCAL_STATE_DIR',
    'ACTQL_LOCAL_SOURCE_PROFILE', 'ACTQL_LOCAL_EFFECT_PROFILE']) {
    delete runtimeEnv[name];
  }
  console.log(run(process.execPath, ['acceptance.mjs'], {
    env: runtimeEnv, timeout: 240000}));
});
