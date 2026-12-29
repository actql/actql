import assert from 'node:assert/strict';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {canonicalText} from '../check-canonical-json.mjs';
import {residentSourceFixturePermission as permission,
  writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest, nativeSourceResultStore} from './native-local-adoption.mjs';
import {compositeVectorFacts, compositeVectorRows, compositeVectorSchema} from './composite-vector-source-input.mjs';
import {sourceRankingFacts, sourceRankingRows, sourceRankingSchema} from './source-ranking-public-input.mjs';
import {vectorScalarSourceRows, vectorScalarSourceSchema} from './vector-scalar-source-input.mjs';
import {nearestCarrierSourceRows, nearestCarrierSourceSchemas} from './nearest-carrier-source-data.mjs';
import {nearestRequiredSourceRows} from './nearest-required-public-input.mjs';

type FixtureSource = {
  resource: string;
  alias: string;
  schema: Readonly<Record<string, unknown>>;
  facts: object;
  rows: readonly object[];
  identity?: string;
  orderedIdentity?: readonly [string, string, ...string[]];
};

// A declared File locator uses a Text key. Keep the authored candidate keys
// in the Catalog so the query still checks and executes with those keys.
const fileKey = {type: 'string', nullable: false};
const scalarVectorSource: FixtureSource = {
  resource: 'vectors',
  alias: 'vectors',
  schema: {id: vectorScalarSourceSchema.id, key: fileKey,
    left_vector: {...vectorScalarSourceSchema.left_vector, element_type: 'f32'},
    right_vector: {...vectorScalarSourceSchema.right_vector, element_type: 'f32'}},
  facts: {relation_keys: {candidate_keys: [['id'], ['key']]}},
  // File addresses these records by a text key. The query and independent
  // expected rows retain the numeric id and both Vector columns.
  rows: vectorScalarSourceRows.map(row => ({...row, key: String(row.id)})),
};

const compositeSources: FixtureSource[] = Object.entries(compositeVectorRows).map(([resource, rows]) => ({
  resource,
  alias: resource,
  schema: {...compositeVectorSchema, key: fileKey,
    embedding: {...compositeVectorSchema.embedding, element_type: 'f32'}},
  facts: {relation_keys: {candidate_keys: [...compositeVectorFacts.relation_keys.candidate_keys, ['key']]}},
  rows: rows.map(row => ({...row, key: JSON.stringify([row.b, row.a])})),
}));

const rankingSources: FixtureSource[] = [
  {resource: 'left', alias: 'l', rows: sourceRankingRows.left},
  {resource: 'right', alias: 'r', rows: sourceRankingRows.right},
].map(source => ({
  ...source,
  schema: {...sourceRankingSchema, key: fileKey},
  facts: {...sourceRankingFacts,
    relation_keys: {candidate_keys: [...sourceRankingFacts.relation_keys.candidate_keys, ['key']]}},
  rows: source.rows.map(row => ({...row, key: String(row.id)})),
}));

const cancellationSource: FixtureSource = {
  resource: 'records', alias: 'records',
  schema: {key: fileKey, id: {type: 'number', nullable: false},
    label: fileKey, amount: {type: 'decimal', precision: 8, scale: 1, nullable: false},
    occurred: {type: 'timestamp', nullable: false}, maybe: {type: 'number', nullable: true}},
  facts: {relation_keys: {candidate_keys: [['key']]}},
  rows: Array.from({length: 4096}, (_, id) => ({
    key: String(id).padStart(4, '0'), id, label: 'mixed', amount: '0.1',
    occurred: '2026-12-23T00:04:09.000Z', maybe: id % 2 ? id : null,
  })),
};

function nearestProfile(data: typeof nearestCarrierSourceRows) {
  const sourceKeys = {queries: 'request_id', candidates: 'item_id'} as const;
  const sources: FixtureSource[] = (['queries', 'candidates'] as const).map(resource => ({
    resource, alias: resource, identity: sourceKeys[resource],
    schema: nearestCarrierSourceSchemas[resource], rows: data[resource],
    facts: {relation_keys: {candidate_keys: [[sourceKeys[resource]]]}},
  }));
  return {connection: 'files/nearest_fixture', sources};
}

const profiles = {
  'file-cancellation': {connection: 'files/cancellation-fixture', sources: [cancellationSource]},
  'file-vector': {connection: 'files/vector-fixture', sources: [scalarVectorSource]},
  'file-composite-vector': {connection: 'files/composite_fixture', sources: compositeSources},
  'file-source-ranking': {connection: 'files/score_fixture', sources: rankingSources},
  'file-nearest': nearestProfile(nearestCarrierSourceRows),
  'file-nearest-required': nearestProfile(nearestCarrierSourceRows),
  'file-nearest-ties': nearestProfile(nearestRequiredSourceRows.ties),
  'file-nearest-empty': nearestProfile(nearestRequiredSourceRows.empty),
  'file-carrier-peer-scope': nearestProfile(nearestCarrierSourceRows),
};

export async function writeDeclaredQuerySource({source, directory, connection, sources, local, account,
  sourceRead = 'allow'}: {
  source: string; directory: string; connection: string; sources: readonly FixtureSource[];
  local: {source_file?: string; installation_files: string[]};
  account: {entries: ReturnType<typeof permission>[]}; sourceRead?: 'allow' | 'deny';
}) {
  const file = join(directory, 'query-source.json');
  const connections = {version: 'actql-connectors/0.1', connections: {
    [connection]: {connector: connection},
  }};
  const catalog = {connections: {[connection]: {
    views: sources.map(({resource, schema, facts}) =>
      ({resource, resource_kind: 'record', data_classification: 'internal', schema, facts})),
    query_aliases: sources.map(({alias, resource}) => ({name: alias, resource})),
    data: sources.map(({resource, identity = 'key', orderedIdentity}) => ({resource, items_path: [connection, resource, 'rows'],
      key_path: [connection, resource, 'key'], primary_identity: orderedIdentity ? {kind: 'tuple', fields: orderedIdentity} : identity})),
  }}};
  await writeFile(file, canonicalText({[connection]: Object.fromEntries(
    sources.map(({resource, rows, identity = 'key', orderedIdentity}) => [resource, {key: orderedIdentity ?? [identity], rows}]))}), {flag: 'wx'});
  const sourceFile = 'source-installation.json';
  local.source_file = sourceFile;
  local.installation_files = [...local.installation_files, sourceFile].sort();
  account.entries.push(permission('file-https-submit', 'https-source-query', 'write'),
    permission('read-answer', 'result/answer', 'read'),
    ...sources.map(({resource}) => ({...permission(`read-file-${resource}`, resource, 'read'),
      outcome: sourceRead, connection: {any_of: [connection]}})));
  await writeFile(join(source, sourceFile), canonicalText({version: 'actql-config/0.1', native: {source: {
    kind: 'declared_file', connections: canonicalText(connections), catalog: canonicalText(catalog),
    data_file: file,
  }}}));
}

export async function adoptNativeFileQuery({directory, configuredHttps, sourceRead = 'allow', profile,
  cancellation, runtimeDirectory}: {
  directory: string; configuredHttps: boolean; sourceRead?: 'allow' | 'deny';
  profile: keyof typeof profiles; cancellation?: boolean; runtimeDirectory?: string;
}, installation: string) {
  const runtime = await realpath(runtimeDirectory ?? join(installation, 'node_modules/@actql/local-node/_build/local-runtime'));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact,
    directory, configuredHttps, cancellation});
  const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
  const [config, account, run, readInstallation] = await Promise.all([
    read('config.json'), read('account.json'), read('run-installation.json'), read('read-installation.json'),
  ]);
  const {connection, sources} = profiles[profile];
  const local = config.native.local;
  local.submission_ttl_ms = 86400000;
  local.journal_record_limit = 1024;
  await writeDeclaredQuerySource({source, directory, connection, sources, local, account, sourceRead});
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
    left.entry_id.localeCompare(right.entry_id));
  // The legacy cohort used the ordinary Store for all its Runs.
  run.native.run.store_capacity_bytes = nativeSourceResultStore.capacityBytes;
  run.native.run.store_objects = nativeSourceResultStore.maxObjects;
  const {data_policy_cids: _, ...resultRead} = readInstallation.native.result_read;
  readInstallation.native.result_read = {...resultRead, accepted_run_policy: true,
    result_names: ['answer', 'main']};
  await Promise.all(Object.entries({'config.json': config, 'account.json': account,
    'run-installation.json': run, 'read-installation.json': readInstallation,
  }).map(([name, body]) => writeFile(join(source, name), canonicalText(body))));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source});
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const [options, installation] = process.argv.slice(2);
  assert(options && installation);
  await adoptNativeFileQuery(JSON.parse(options), installation);
}
