import assert from 'node:assert/strict';
import {copyFile, mkdir, readFile, realpath, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {basename, dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import type {HostCapacityPolicy} from '@actql/node';
import {canonicalText} from '../check-canonical-json.mjs';
import {inspectNativeLocalSourceFixture, residentSourceFixturePermission as permission,
  writeFiniteSourcePolicyFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

type OpenInput = {
  directory: string;
  database: string;
  schema: string;
  table: string;
  alias: string;
  capacity?: HostCapacityPolicy;
  reverseSourceFields: boolean;
  resultNames?: string[];
  cancellation?: boolean;
  store?: {capacityBytes: number; maxObjects: number; maxResultBytes: number};
};

export async function adoptNativeDuckDbQueryFixture({directory, database, schema, table, alias, capacity, reverseSourceFields,
  resultNames = ['main'], cancellation = false, store}: OpenInput, packageDirectory: string) {
  const runtime = await realpath(join(packageDirectory, '_build/local-runtime'));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const require = createRequire(join(packageDirectory, 'package.json'));
  const duckdbApi = createRequire(require.resolve('@duckdb/node-api'));
  const bindings = createRequire(duckdbApi.resolve('@duckdb/node-bindings'));
  const {platform, arch} = process;
  const component = bindings.resolve(`@duckdb/node-bindings-${platform}-${arch}/package.json`);
  const library = join(dirname(component), platform === 'darwin' ? 'libduckdb.dylib' : 'libduckdb.so');
  const configurationDirectory = join(directory, 'source');
  await mkdir(configurationDirectory, {recursive: true, mode: 0o700});
  const {runOriginal: run, readOriginal: read, sourceOriginal: source, environment} =
    await inspectNativeLocalSourceFixture();
  if (store !== undefined) {
    run.native.run.store_capacity_bytes = store.capacityBytes;
    run.native.run.store_objects = store.maxObjects;
    run.native.run.result_payload_bytes = store.maxResultBytes;
  }
  const resident = source.native.source;
  const view = environment.source_views.find(view => view.contract_cid === resident.source_contract_cid);
  assert(view);
  const schemaCid = (view.output as {schema: {cid: string}}).schema.cid;
  Object.assign(resident, {duckdb_library: library, database_file: basename(database), schema, table,
    query_aliases: [{name: alias, source_ref: resident.source_ref, schema_contract_cid: schemaCid}]});
  const written = await writeFiniteSourcePolicyFixture({artifactDirectory: runtime, artifact, root: directory,
    sourceDirectory: configurationDirectory, run, read, source, configured: environment, environmentName: 'environment.json', capacity});
  const {data_policy_cids: _, ...resultRead} = read.native.result_read;
  const retained = {...resultRead, accepted_run_policy: true, result_names: [...resultNames].sort()};
  const account = {version: 'actql-execution-account-config/0.1', account_id: 'operator', entries: [
    ...(cancellation ? [permission('cancel', 'run', 'cancel')] : []),
    permission('publish', 'run', ['publish', 'submit']),
    {...permission('read-result', 'result/main', 'read'),
      resource: {any_of: retained.result_names.map(name => 'result/' + name)}},
    permission('read-run', 'run', 'read'),
    permission('read-source', resident.source_ref, 'read'),
    permission('write-source', 'duckdb-acquired', 'write'),
  ]};
  const boundSource = reverseSourceFields ? Object.fromEntries(Object.entries(resident).reverse()) : resident;
  const documents = {
    'account.json': canonicalText(account),
    'config.json': canonicalText({version: 'actql-config/0.1', account_config: 'account.json', native: {
      check_environment: {file: 'environment.json', evidence_bundle_cid: written.environmentCid},
      local: {account_id: 'operator', principal: 'operator', connection: 'cli',
        state_parent: directory, state_name: 'state', managed_root: directory,
        sqlite_library: written.sqlite, signature_library: written.crypto,
        submission_ttl_ms: 86400000, journal_record_limit: 1024, journal_snapshot_bytes: 8388608,
        installation_files: [...written.files, 'read-installation.json', 'run-installation.json', 'source-installation.json'].sort(),
        run_policy_profile_file: 'profile.json', source_file: 'source-installation.json',
        run_file: 'run-installation.json', read_file: 'read-installation.json'},
    }}),
    'read-installation.json': canonicalText({...read, native: {...read.native, result_read: retained}}),
    'run-installation.json': canonicalText(run),
    // The schema/table are physical identifiers. Preserve their exact spelling.
    'source-installation.json': JSON.stringify({...source, native: {...source.native, source: boundSource}}),
  };
  await mkdir(join(directory, run.native.run.store_name), {mode: 0o700});
  await copyFile(database, join(directory, basename(database)));
  await Promise.all(Object.entries(documents).map(([name, bytes]) =>
    writeFile(join(configurationDirectory, name), bytes, {flag: 'wx'})));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
  return join(configurationDirectory, 'account.json');
}

// The parent harness invokes only setup from the checkout. Submissions and
// result reads run against the external installation.
if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [argument] = process.argv.slice(2);
  assert(argument);
  const installation = process.cwd();
  const request: OpenInput = JSON.parse(argument);
  for (const path of [request.directory, request.database]) {
    const child = relative(installation, path);
    assert(child && !child.startsWith('..') && !child.startsWith('/'));
  }
  await adoptNativeDuckDbQueryFixture(request, join(installation, 'node_modules/@actql/local-node'));
}
