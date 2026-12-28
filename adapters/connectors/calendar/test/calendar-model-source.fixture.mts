// Shared inputs for adopted Calendar and registered Effect hosts.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {canonicalJson, contentCid} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import type {AdoptedHttpSourceProbe} from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import declaration from './calendar-read-declaration.fixture.json' with {type: 'json'};

export const connectorId = 'fixture';
export const resource = 'calendars';
export const listPath = '/calendar/v3/users/me/calendarList';
const limits = {maxResponseBytes: 4096, maxTotalResponseBytes: 8192, maxNodes: 512, maxDepth: 16,
  maxPages: 2, maxRows: 2, maxRequests: 2, perPage: 2, maxCursorBytes: 128,
  maxIdentityBytes: 4096, maxTargetBytes: 1024,
  maxValueNodes: 100, maxValueTextBytes: 4096, maxRowsWireBytes: 4096,
  maxRowsWireNodes: 100, maxRowsWireDepth: 8,
  maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128, maxCaBytes: 16384};

// Use the published Unknown fixture as the weak original. Build the independent
// expected classified declaration by rebinding only the policy and its owners.
export function internalCalendarDeclaration() {
  const original = structuredClone(declaration);
  const contracts = original.contracts.map(wire => JSON.parse(wire));
  const policy = contracts.find(contract => contract.kind === 'data_policy');
  assert(policy && policy.body.classification === 'unknown');
  const seal = (document: Record<string, unknown>, key: string) => {
    const {[key]: previous, ...body} = document;
    assert.equal(typeof previous, 'string');
    document[key] = contentCid(body);
  };
  policy.body.classification = 'internal';
  seal(policy, 'cid');
  const [view] = original.view_bodies.map(wire => JSON.parse(wire));
  view.output.data_policy.cid = policy.cid;
  seal(view, 'contract_cid');
  const catalog = JSON.parse(original.catalog);
  catalog.contracts = contracts.toSorted((left, right) => left.cid.localeCompare(right.cid));
  catalog.source_views = [view];
  seal(catalog, 'catalog_cid');
  original.catalog = canonicalJson(catalog);
  original.catalog_cid = catalog.catalog_cid;
  original.contracts = contracts.map(contract => canonicalJson(contract));
  original.view_bodies = [canonicalJson(view)];
  original.views[0] = {...original.views[0], view_cid: view.contract_cid, data_policy_cid: policy.cid};
  original.evidence_capabilities = original.evidence_capabilities.map(wire => canonicalJson({
    ...JSON.parse(wire), source_contract_cid: view.contract_cid, source_view_contract_cid: view.contract_cid,
  }));
  original.evidence_schemas = original.evidence_schemas.map(wire => canonicalJson({
    ...JSON.parse(wire), source_contract_cid: view.contract_cid, source_view_contract_cid: view.contract_cid,
    source_data_policy_cid: policy.cid, data_classification: 'internal',
  }));
  return original;
}

export type CalendarModelSnapshot = {source_ref: string; source_view_contract_cid: string; source_data_policy_cid: string};

export function calendarModelDataPolicy(snapshot: CalendarModelSnapshot, classified: boolean) {
  const response = contentCid({version: 'actql-source-response-policy/0.1',
    classification: classified ? 'internal' : 'unknown', minimum_classification: null,
    source_data_policy_cid: snapshot.source_data_policy_cid, source_ref: snapshot.source_ref,
    source_view_contract_cid: snapshot.source_view_contract_cid});
  return canonicalJson({version: 'actql-effective-data-policy/0.1',
    classification: 'unknown', unknown_provenance: true,
    source_data_policy_cids: [snapshot.source_data_policy_cid], source_response_policy_cids: [response]});
}

export async function calendarSourceSite({root, configuration, provider, environment, classified, probe}: {
  root: string; configuration: string; provider: {origin: string; caPath: string};
  environment: string; classified: boolean; probe?: AdoptedHttpSourceProbe;
}) {
  const siteFile = 'calendar-site.json';
  const credentialPrivateKeyPath = join(root, 'credential-authority.key');
  const credentialPublicKeyPath = join(root, 'credential-authority.pub');
  const credentialSecretPath = join(root, 'provider-secret');
  const keys = generateKeyPairSync('ed25519');
  await Promise.all([
    writeFile(credentialPrivateKeyPath, keys.privateKey.export({format: 'pem', type: 'pkcs8'}),
      {mode: 0o600, flag: 'wx'}),
    writeFile(credentialPublicKeyPath, keys.publicKey.export({format: 'pem', type: 'spki'}),
      {mode: 0o600, flag: 'wx'}),
    writeFile(credentialSecretPath, 'calendar-fixture-secret', {mode: 0o600, flag: 'wx'}),
  ]);
  const site = {
    ...(classified ? {resourceClassifications: {calendars: 'internal'}} : {}),
    version: 'actql-installed-calendar-site/0.1', apiOrigin: provider.origin,
    credentialAuthorityId: 'calendar-fixture', credentialKeyId: 'key',
    credentialPrivateKeyPath, credentialPublicKeyPath,
    ...(probe?.siteCredential(credentialSecretPath) ?? {credentialSecretPath}),
    environment: 'test', namespaceId: 'fixture', siteKey: 'calendar-fixture', siteGeneration: 1,
    caPath: provider.caPath, journalRoot: join(root, 'credential-journal'),
  };
  const connection = `calendar:${connectorId}`;
  const sourceRef = `connector://${connectorId}/${resource}#records`;
  const snapshots = JSON.parse(environment).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string; source_data_policy_cid: string;
  }[];
  const snapshot = snapshots.find(value => value.source_ref === sourceRef);
  assert.ok(snapshot, 'Calendar publishes the adopted view to static Check');
  const profile = {
    queryAliases: [{name: 'calendar.calendars', sourceRef,
      sourceViewContractCid: snapshot.source_view_contract_cid,
      schemaContractCid: snapshot.carrier_schema_contract_cid}],
    version: 'actql-installed-calendar-source/0.1', connectorId,
    siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
      entries: [{entry_id: 'calendar-read', outcome: 'allow', principal: {any_of: ['operator']},
        connection: {any_of: [connection]}, resource: {any_of: [resource]},
        operation: {any_of: ['read']}, exclusions: []}]}), limits: {
      ...limits, maxRequests: probe?.maxRequests ?? limits.maxRequests,
    },
  };
  return {connection, profile, site, siteFile, snapshot};
}

export const calendarModelContentFilename = 'calendar-model.jsonl';
export const calendarModelSerialization = {
  step: {serialize: {format: 'jsonl', fields: ['id', 'outcome'], order_by: [{id: 'desc'}],
    name: calendarModelContentFilename, bounds: {max_rows: 2, max_bytes: 128}}, as: 'artifact'},
  results: {answers: {from: 'artifact', fields: ['name', 'content', 'media_type', 'size_bytes', 'row_count']}},
};

// A single real HTTPS read followed by the registered Host's signed Model.
// The retained Result contains generated Content from this exact invocation.
export async function prepareCalendarModelSource(t: TestContext, root: string, configuration: string) {
  const provider = await openHttpsExchangeFixture(t, {routes: [{method: 'GET', pathname: listPath, handle(request) {
    assert.equal(request.authorized, true);
    return {body: {kind: 'calendar#calendarList',
      items: [{id: 'I_7', summary: 'urgent', timeZone: 'UTC', accessRole: 'reader'}]}};
  }}]});
  const calendar = join(root, 'calendar');
  await mkdir(calendar, {mode: 0o700});
  const path = join(configuration, 'environment.json');
  const {wire} = declaredSourceFixtureEnvironment(await readFile(path, 'utf8'), internalCalendarDeclaration());
  const {connection, profile, site, siteFile, snapshot} = await calendarSourceSite({
    root: calendar, configuration, provider, environment: wire, classified: true,
  });
  await writeFile(path, wire);
  await writeFile(join(configuration, siteFile), canonicalJson(site), {mode: 0o600, flag: 'wx'});
  const program = {version: 'actql/0.1', id: 'calendar-classified-model-content', stages: [{
    id: 'infer', inputs: {calendar: {connector: connectorId, resource, view: 'records'}},
    steps: [{assert_rows: {unique_by: ['id']}},
      {infer: {contract: 'model-task:packed-risk.v1', key: 'id', input: {text: {field: 'summary'}}}, as: 'answers'},
      calendarModelSerialization.step],
    results: calendarModelSerialization.results,
  }], results: {answer: {from: {stage: 'infer', result: 'answers'}}}};
  return {connection, resource, siteFile, profile, program,
    dataPolicy: calendarModelDataPolicy(snapshot, true), reads: () => provider.seen().length};
}
