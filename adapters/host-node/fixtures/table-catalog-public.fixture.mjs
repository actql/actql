import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {appendFile, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {withFixtureConnector} from '../../host-common/connector-manifest.fixture.mjs';
import {createInstalledConnectorTable} from '../installed-connectors.mjs';
import {canonicalJson} from '../local-account-config.mjs';
import * as tableProvider from './table-provider.fixture.mjs';

const repository = new URL('../../../', import.meta.url);
const cid = digit => `sha256:${digit.repeat(64)}`;
const contentCid = value => `sha256:${createHash('sha256').update(canonicalJson(value)).digest('hex')}`;

export async function tableCatalogFixture(directory, principal, terminalStatus,
  {sharedSource = false, empty = false, sparse = false, afterLookup, savedResponse} = {}) {
  const effectProfilePath = join(directory, 'table.json');
  const profileVersion = 'actql-installed-example-table-effect/0.1';
  const targetRef = 'connector://table/catalog';
  const mappingRef = 'mapping:table.catalog.v1';
  const accountEntry = (entry_id, connection, resource, operation, outcome) => ({
    entry_id, connection: {any_of: [connection]}, resource: {any_of: resource},
    principal: {any_of: [principal]}, operation: {any_of: [operation]}, outcome, exclusions: [],
  });
  const accountConfiguration = canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'table-catalog', entries: [
      accountEntry('catalog-effect', 'table', ['catalog'], 'effect', 'delegate'),
      accountEntry('catalog-read', 'table', ['catalog'], 'read', 'allow'),
      accountEntry('run-read', 'actql-remote-host', ['result/answer', 'run'], 'read', 'allow'),
      accountEntry('run-write', 'actql-remote-host', ['source-free-values'], 'write', 'allow'),
    ]});
  await writeFile(effectProfilePath, canonicalJson({version: profileVersion, connectorId: 'table'}));

  const readJson = async file => JSON.parse(await readFile(new URL(file, repository), 'utf8'));
  const environment = await readJson('packages/sdk/fixtures/values.environment.json');
  environment.host_policy_profile = (await readJson('spec/local-check-environment.json')).host_policy_profile;
  const manifest = withFixtureConnector(environment, targetRef);
  const targetSchema = {additional_properties: false, nullable: false, type: 'object',
    fields: {Id: {nullable: false, type: 'number'}, Name: {nullable: true, type: 'number'}}};
  const mapping = {connector_manifest_cid: manifest, conversions: [], mapping_ref: mappingRef,
    minimum_approval: 'required', permission_rules: [{effect_kind: 'store', permissions: ['scope:store'],
      selector_class: 'none', write_fields: ['Name']}], primary_identity: 'Id', required_fields: [],
    required_permissions: [], resource_identity_cid: cid('b'),
    row_mapping: {Name: {field: sparse ? 'k' : 'id', null_behavior: 'reject'}},
    schema: 'actql.mapping_contract/0.1', target_ref: targetRef, target_schema: targetSchema,
    target_schema_identity: contentCid(targetSchema), version: 'reference-v1', writable_fields: ['Name']};
  mapping.mapping_contract_cid = contentCid(mapping);
  environment.mapping_contracts = [mapping];
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = contentCid(environment);
  const program = await readJson('packages/sdk/fixtures/values.json');
  const stage = program.stages[0];
  const fullRows = sparse ? [{k: 1, p: 7}, {k: 2, p: null}, {k: 3}] : [{id: 1}, {id: 2}];
  const expectedRows = empty ? [] : fullRows;
  if (empty) stage.steps[0].values.rows = [];
  if (sparse) {
    const nonNullNumber = {type: 'number', nullable: false};
    stage.steps = [
      {values: {schema: {k: nonNullNumber, p: {type: 'number', nullable: true}},
        rows: empty ? [] : [{k: 2, p: null}, {k: 1, p: 7}]}, as: 'persons'},
      {values: {schema: {k: nonNullNumber}, rows: empty ? [] : [{k: 3}]}, as: 'companies'},
      {graph: {version: 'actql-graph-constructor/0.1', nodes: [
        {name: 'Person', from: 'persons', key: ['k'], labels: [
          {name: 'Person', properties: {mode: 'columns', columns: [{from: 'p', to: 'p'}]}}]},
        {name: 'Company', from: 'companies', key: ['k'], labels: []},
      ], edges: []}, as: 'g'},
      {from: 'g', node_rows: true, as: 'graph_rows'},
      {from: 'graph_rows', sort: [{field: 'k', dir: 'asc', nulls: 'first'}], as: 'selected'},
    ];
    stage.results.rows = {from: 'selected', fields: ['k']};
    stage.table_inputs = {rows: {from: 'selected', fields: ['k', 'p']}};
  } else {
    stage.table_inputs = {rows: {...stage.results.rows}};
  }
  const destinations = sharedSource ? {save: 'report', archive: 'archive'} : {save: 'report'};
  stage.effects = Object.fromEntries(Object.keys(destinations).map(effectId =>
    [effectId, {store: {target: targetRef, mapping: mappingRef, from: {table_input: 'rows'}}}]));

  const lookups = [];
  const catalogReceiptPath = join(directory, 'catalog-receipt.json');
  const sendsPath = join(directory, 'catalog-sends.txt');
  const catalogReceipt = async () => JSON.parse(await readFile(catalogReceiptPath, 'utf8'));
  const sentRequests = async () => (await readFile(sendsPath, 'utf8')).trimEnd().split('\n');
  function makeBridge() {
    const held = new WeakMap();
    return {
      supportsOperation: tableProvider.supportsFixtureTableOperation,
      issueStorageMapping: tableProvider.issueFixtureTableMapping,
      admitStorageMapping: tableProvider.admitFixtureTableMapping,
      projectCommitResponse: tableProvider.projectFixtureTableResponse,
      frameLimits: {maxBytes: 4194304, maxNodes: 100000, maxDepth: 32},
      effectPlanConstruction: Object.freeze({
        retained: Object.freeze({nodes: 400000n, text: 33554432n, wire: 8388608n}),
        workspace: Object.freeze({nodes: 200064n, text: 16777216n, wire: 8388616n}),
      }),
      prepareWrite(input) {
        assert.deepEqual(input.rows, expectedRows);
        const prepared = {};
        held.set(prepared, {...input, attempted: false, stopped: false});
        return prepared;
      },
      status(prepared) {
        const {attempted, stopped} = held.get(prepared);
        return {attempted, stopped};
      },
      inspect() {return {ok: true, result: null};},
      cleanup(prepared) {
        held.get(prepared).stopped = true;
        return {ok: true, result: {pending: false}};
      },
      async execute(prepared, {useCid}) {
        const material = held.get(prepared);
        const {operation, rows} = material;
        material.attempted = true;
        material.stopped = true;
        const binding = {request_cid: operation.request_cid, effect_identity_cid: operation.effect_identity_cid,
          catalog_identity_cid: operation.catalog_identity_cid, schema_cid: operation.schema_cid,
          storage_mapping_cid: operation.storage_mapping_cid};
        const committed = terminalStatus === 'succeeded';
        const archive = operation.table_name === 'archive';
        const facts = committed ? {...binding, table_uuid: archive
          ? '12345678-1234-1234-1234-123456789abd' : '12345678-1234-1234-1234-123456789abc',
          generation_cid: cid(archive ? '5' : '4'), row_count: rows.length,
          ...(empty ? {snapshot_id: null} : {})} :
          {...binding, version: 'actql-table-noncommit-receipt/0.1', reason: 'CreateNameConflict'};
        const receipt = {ok: committed, result: {...facts, receipt_cid: contentCid(facts)}};
        await appendFile(sendsPath, (sharedSource ? operation.table_name : operation.request_cid) + '\n');
        if (sharedSource) {
          return {observation: {useCid, statusCode: 200,
            body: Buffer.from(canonicalJson(receipt))}};
        }
        // Keep an independent Catalog result even if the transport returns
        // invalid bytes or loses its response to this physical send.
        await writeFile(catalogReceiptPath, JSON.stringify(receipt), {flag: 'wx'});
        if (savedResponse !== undefined) {
          return {observation: {useCid, statusCode: 200, body: Buffer.from(savedResponse)}};
        }
        throw new Error('FixtureCatalogReplyLost');
      },
      async reconcileOperation(operation) {
        const receipt = await catalogReceipt();
        assert.equal(operation.request_cid, receipt.result.request_cid);
        lookups.push(operation.request_cid);
        if (afterLookup !== undefined) await afterLookup(operation);
        return receipt;
      },
    };
  }
  const connectorModule = {
    check(input) {assert.equal(input.version, profileVersion); return input;},
    identityParts(input) {return [input, environment];},
    async load(_profile, {construction}) {
      construction.preparePublishedEnvironment(canonicalJson(environment));
      return construction.createTableEffect({
        accountConfiguration, createBridge: makeBridge, connection: 'table',
        bindingCid: cid('9'), catalogCid: cid('3'), targets: Object.entries(destinations).map(([effectId, tableName]) => ({effectId,
          resource: 'catalog', targetRef, mappingRef, mappingCid: mapping.mapping_contract_cid,
          action: 'create', catalogCid: cid('3'), namespace: ['analytics'], tableName,
          expectedTable: null, permissions: ['scope:store'],
          footprint: {kind: 'collection', resource_identity_scheme_cid: cid('f'),
            provider_namespace: 'table', provider_boundary_cid: cid(tableName === 'archive' ? '2' : '1'), resource_kind: 'Table',
            provider_object_identity_cids: []}})),
      });
    },
  };
  const connectorTable = createInstalledConnectorTable([{name: 'table', registration: 'table',
    revision: 'table/0.1', effect: {profileVersion, load: () => connectorModule}}]);
  return {document: JSON.stringify(program), accountConfiguration, connectorTable, effectProfilePath, catalogReceipt, sentRequests, lookups};
}
