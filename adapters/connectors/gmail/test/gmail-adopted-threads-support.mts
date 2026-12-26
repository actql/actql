import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import type {TestContext} from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import type {RunState} from '@actql/sdk';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {unorderedSourceTarget, type AdoptedHttpSourceProbe}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';

const installedConsumer = process.env.ACTQL_TEST_GMAIL_CONSUMER;
assert(installedConsumer);
export const consumer = installedConsumer;
export const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
export const installedLocalRuntime = fileURLToPath(new URL('_build/local-runtime', local));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const mailbox = 'support+box@example.test';
const item = 'a/+';
const subject = 'Original e\u0301';
const collection = '/gmail/v1/users/support%2Bbox%40example.test/threads';
export const list = unorderedSourceTarget(`${collection}?maxResults=2&fields=threads%28id%2Csnippet%2ChistoryId%29%2CnextPageToken%2CresultSizeEstimate`);
export const metadata = unorderedSourceTarget(`${collection}/a%2F%2B?format=metadata&metadataHeaders=Subject&metadataHeaders=Date&fields=id%2Cmessages%28id%2CthreadId%2ClabelIds%2CinternalDate%2Cpayload%28headers%28name%2Cvalue%29%29%29`);
export const continuation = unorderedSourceTarget(`${list}&pageToken=opaque%2F%2B%20%3D`);
export const rows = [{id: item, subject}];
const schemaWire = '{"id":{"nullable":false,"type":"string"},"labels":{"items":{"nullable":false,"type":"string"},"nullable":false,"type":"array"},"last_message_date":{"nullable":true,"type":"timestamp"},"message_count":{"nullable":false,"type":"int64"},"subject":{"nullable":true,"type":"string"}}';
const labelSchemaWire = '{"id":{"nullable":false,"type":"string"},"name":{"nullable":false,"type":"string"},"type":{"nullable":false,"type":"string"}}';
const fields = ['id', 'subject'];
export const resultName = 'threads';
export const connection = 'gmail:mailbox';
export const sdkSql = 'SELECT id, subject FROM gmail.threads';

export function threadProgram(id: string) {
  return {
    version: 'actql/0.1', id, stages: [{id: 'scan',
      inputs: {inbox: {connector: 'mailbox', resource: 'threads', view: 'records'}},
      steps: [{filter: 'true', as: 'all'}, {select: fields, as: 'selected'}],
      results: {threads: {from: 'selected', fields}}}],
    results: {threads: {from: {stage: 'scan', result: 'threads'}}},
  };
}

export function assertTerminal(state: RunState) {
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.terminal_error, undefined);
}

async function sourceEnvironment(resource: 'threads' | 'labels') {
  const [runtime, publication, base]: [
    typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
    typeof import('../../../host-node/installed-row-source-environment.mjs'), string,
  ] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
  ]);
  const wire = resource === 'threads' ? schemaWire : labelSchemaWire;
  const declaration = checked(runtime.clientProgramRowSourceRestoreRelationDeclaration(
    'mailbox', 'gmail', 'gmail/0.1', JSON.stringify({views: [{
      resource, resource_kind: `gmail_${resource}`, schema_wire: wire,
      schema_cid: 'sha256:' + createHash('sha256').update(wire).digest('hex'),
      facts_wire: '{"relation_keys":{"candidate_keys":[["id"]]}}',
    }]}), undefined));
  return publication.rowSourceCheckEnvironment(base.trimEnd(),
    JSON.parse(runtime.clientProgramRowSourceDeclarationJson(declaration))).wire;
}

export async function adoptGmail(t: TestContext, probe?: AdoptedHttpSourceProbe,
  onFirstList?: () => Promise<void>, artifactDirectory?: string,
  labels?: {path: string; body: unknown}) {
  const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(binary);
  const runtime = artifactDirectory ?? dirname(dirname(binary));
  const nativeArtifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  if (artifactDirectory === undefined) {
    const sdkArtifact = JSON.parse(await readFile(join(installedLocalRuntime, 'artifact.json'), 'utf8'));
    assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
    assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  } else {
    // The staged adopter is a standalone executable. Match it to the supplied runtime.
    const executable = await readFile(binary);
    assert.equal(createHash('sha256').update(executable).digest('hex'), nativeArtifact.binarySha256);
  }
  const resource = labels === undefined ? 'threads' : 'labels';
  const scratch = await createOwnedScratch({parent: await realpath(tmpdir()),
    prefix: 'actql-gmail-adopted-', label: `Adopted Gmail ${resource}`});
  const provider = await openHttpsExchangeFixture(t, {credential: probe?.credential(), routes: labels ? [
    {method: 'GET', pathname: labels.path.split('?')[0]!, handle(request) {
      assert(request.authorized);
      assert.equal(request.path, labels.path);
      return {body: labels.body};
    }},
  ] : [
    {method: 'GET', pathname: collection, async handle(request) {
      assert(request.authorized);
      const page = () => {
        const target = unorderedSourceTarget(request.path ?? '');
        if (target === continuation) return {body: {threads: []}};
        assert.equal(target, list);
        return {body: {threads: [{id: item}], nextPageToken: 'opaque/+ ='}};
      };
      if (unorderedSourceTarget(request.path ?? '') === list) await onFirstList?.();
      return probe ? probe.page('threads', page) : page();
    }},
    {method: 'GET', pathname: `${collection}/a%2F%2B`, handle(request) {
      assert(request.authorized);
      assert.equal(unorderedSourceTarget(request.path ?? ''), metadata);
      return {body: {id: item, messages: [{id: 'message', threadId: item, internalDate: '0',
        payload: {headers: [{name: 'Subject', value: subject}]}}]}};
    }},
  ]});
  const directory = join(scratch.path, 'host');
  const configuration = join(directory, 'source');
  const siteFile = 'gmail-site.json';
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'provider-secret');
  const key = generateKeyPairSync('ed25519').privateKey;
  await Promise.all([
    writeFile(credentialPrivateKeyPath, key.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'}),
    writeFile(credentialSecretPath, 'gmail-fixture-secret', {mode: 0o600, flag: 'wx'}),
  ]);
  const environment = await sourceEnvironment(resource);
  const sourceRef = `connector://mailbox/${resource}#records`;
  const snapshot = (JSON.parse(environment).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  }[]).find(value => value.source_ref === sourceRef);
  assert(snapshot);
  const site = {
    version: 'actql-installed-gmail-site/0.1', apiOrigin: provider.origin,
    credentialAuthorityId: 'gmail-fixture', credentialKeyId: 'key', credentialPrivateKeyPath,
    ...(probe?.siteCredential(credentialSecretPath) ?? {credentialSecretPath}),
    environment: 'test', namespaceId: 'gmail-fixture', siteGeneration: 1, siteKey: 'gmail-fixture',
    caPath: provider.caPath, journalRoot: join(scratch.path, 'credential-journal'),
  };
  const profile = {
    version: 'actql-installed-gmail-source/0.1', connectorId: 'mailbox', mailbox, resource,
    queryAliases: [{name: `gmail.${resource}`, sourceRef,
      sourceViewContractCid: snapshot.source_view_contract_cid, schemaContractCid: snapshot.carrier_schema_contract_cid}],
    siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
      entries: [{entry_id: `${resource}-read`, outcome: 'allow', principal: {any_of: ['operator']},
        connection: {any_of: [connection]}, resource: {any_of: [resource]},
        operation: {any_of: ['read']}, exclusions: []}]}),
    limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 16384, maxNodes: 512, maxDepth: 16,
      perPage: 2, maxPages: 2, maxRows: 2, maxRequests: probe?.maxRequests ?? 4, maxRouteComponentBytes: 128, maxTargetBytes: 2048,
      maxIdentityBytes: 128, maxCursorBytes: 128, maxValueNodes: 32, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: 128, maxRowsWireDepth: 16,
      maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128, maxCaBytes: 16384},
  };
  await adoptHttpsSiteForTest({directory, profile, site, siteFile, environment, artifactDirectory: runtime,
    realization: 'row-source-acquired', sourceConnection: connection, resources: [resource], results: ['main', resource]});
  return {nativeArtifact, scratch, provider, directory, configuration};
}

export {connect};
