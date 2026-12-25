import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, verify} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import type {TestContext} from 'node:test';
import {pathToFileURL} from 'node:url';
import {gzipSync} from 'node:zlib';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {decimal38, metadataBody, pending, readLimits, resultBody} from './snowflake-response.fixture.mjs';
import originalConfiguration from './snowflake-public-alias.fixture.json' with {type: 'json'};

const consumerDirectory = process.env.ACTQL_TEST_SNOWFLAKE_CONSUMER;
const nativeBinary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumerDirectory && nativeBinary);
export const consumer = consumerDirectory;
export const binary = nativeBinary;
export const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
const borrowedRuntime = process.env.ACTQL_TEST_SNOWFLAKE_NATIVE_RUNTIME_ARTIFACT;
export const runtime = borrowedRuntime ?? dirname(dirname(binary));
const [nativeArtifact, sdkArtifact] = await Promise.all([
  readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
  readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
]);
if (borrowedRuntime === undefined) {
  assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
}
const connection = 'snowflake:snowflake';
const resource = 'usage_30d';
const selected = {connectorId: 'snowflake', resource, database: 'PRODUCT', schema: 'USAGE', table: 'USAGE_30D'};
const tokenEnvironment = 'ACTQL_TEST_SNOWFLAKE_A9_TOKEN';
const token = 'snowflake-fixture-secret';
export const sql = 'SELECT ACCOUNT_ID, ACTIVE_USERS, TREND FROM snowflake.usage_30d WHERE TRUE |> RESULT records';
export const collection = '/api/v2/statements';
const handle = 'original-accepted-statement';
export const path = collection + '/' + handle;
const rows = [['a1', decimal38, 'down'], ['a2', '0', null], ['a3', '1', 'flat']];
export const expected = rows.map(([ACCOUNT_ID, ACTIVE_USERS, TREND]) => ({ACCOUNT_ID, ACTIVE_USERS, TREND}));
type Scenario = 'post-refused' | 'observe-refused' | 'observe-lost' | 'empty-partition' |
  'preissued-keypair' | 'signed-empty-partition';

async function sourceEnvironment() {
  const [moon, publication, runtimeResult, base]: [
    {
      clientProgramRowSourceRestoreRelationDeclaration(connector: string, registration: string,
        version: string, views: string, expectedCatalogCid: string | undefined): unknown;
      clientProgramRowSourceDeclarationJson(declaration: unknown): string;
    },
    typeof import('../../../host-node/installed-row-source-environment.mjs'),
    typeof import('../../../host-common/runtime-result.mjs'), string,
  ] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    import(new URL('adapters/host-common/runtime-result.mjs', local).href),
    readFile(new URL('spec/local-check-environment.json', local), 'utf8'),
  ]);
  const schema = canonicalJson({
    ACCOUNT_ID: {type: 'string', nullable: false},
    ACTIVE_USERS: {type: 'decimal', precision: 38, scale: 0, nullable: false},
    TREND: {type: 'string', nullable: true},
  });
  const original = runtimeResult.checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
    selected.connectorId, 'snowflake', 'snowflake/0.1', JSON.stringify({views: [{
      resource, resource_kind: 'relation', schema_wire: schema,
      schema_cid: 'sha256:' + createHash('sha256').update(schema).digest('hex'),
    }]}), undefined));
  return publication.rowSourceCheckEnvironment(base.trimEnd(),
    JSON.parse(moon.clientProgramRowSourceDeclarationJson(original))).wire;
}

export async function adopt(t: TestContext, scenario: Scenario, {resultName = 'records'} = {}) {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'adopted-snowflake-a9-', label: 'Adopted Snowflake statement'});
  let submittedId: string | undefined;
  let originalToken: string | undefined;
  const keyPair = scenario === 'signed-empty-partition' ? generateKeyPairSync('rsa', {modulusLength: 2048}) : undefined;
  const authenticationType = keyPair !== undefined || scenario === 'preissued-keypair' ? 'KEYPAIR_JWT' : 'OAUTH';
  const keyEnvironment = 'ACTQL_TEST_SNOWFLAKE_A9_KEY';
  const passphraseEnvironment = 'ACTQL_TEST_SNOWFLAKE_A9_PASSPHRASE';
  const passphrase = 'test-only-encrypted-key';
  const retryHeader: Record<string, string> = {'retry-after': '0'};
  const gzipHeader: Record<string, string> = {'content-encoding': 'gzip'};
  const environment = keyPair === undefined
    ? [{name: tokenEnvironment, value: token}]
    : [{name: keyEnvironment, value: keyPair.privateKey.export(
      {type: 'pkcs8', format: 'pem', cipher: 'aes-256-cbc', passphrase}).toString()},
    {name: passphraseEnvironment, value: passphrase}];
  const provider = await openHttpsExchangeFixture(t, {
    credential: keyPair === undefined ? {name: 'authorization', value: 'Bearer ' + token}
      : {name: 'authorization', verify(value) {
        try {
          if (!value.startsWith('Bearer ') || (originalToken !== undefined && value !== originalToken)) return false;
          const [header, claims, signature] = value.slice(7).split('.');
          assert(header && claims && signature);
          assert.equal(JSON.parse(Buffer.from(header, 'base64url').toString()).alg, 'RS256');
          const payload = JSON.parse(Buffer.from(claims, 'base64url').toString());
          const fingerprint = createHash('sha256').update(keyPair.publicKey.export({type: 'spki', format: 'der'})).digest('base64');
          assert.equal(payload.iss, 'TESTORG-TESTACCOUNT.OPERATOR.SHA256:' + fingerprint);
          assert.equal(payload.sub, 'TESTORG-TESTACCOUNT.OPERATOR');
          assert.equal(payload.exp - payload.iat, 3540);
          assert(payload.exp > Math.floor(Date.now() / 1000));
          assert(verify('RSA-SHA256', Buffer.from(header + '.' + claims),
            keyPair.publicKey, Buffer.from(signature, 'base64url')));
          originalToken = value;
          return true;
        } catch {
          return false;
        }
      }},
    faults: scenario === 'observe-lost' ? [{kind: 'lose-reply', method: 'GET', pathname: path}] : [],
    routes: [
      {method: 'POST', pathname: collection, handle(request) {
        assert.equal(submittedId, undefined, 'statement POST must be one-shot');
        assert.equal(request.headers['x-snowflake-authorization-token-type'], authenticationType);
        assert.equal(request.headers['content-type'], 'application/json');
        const id = request.query.requestId;
        assert(id);
        assert.match(id, /^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/u);
        assert.deepEqual(request.query, {requestId: id});
        assert.deepEqual(JSON.parse(request.body), {
          parameters: {multi_statement_count: '1'}, role: 'READER', timeout: 60, warehouse: 'ANALYTICS',
          statement: 'SELECT "ACCOUNT_ID","ACTIVE_USERS","TREND" FROM "PRODUCT"."USAGE"."USAGE_30D"',
        });
        submittedId = id;
        return scenario === 'post-refused'
          ? {status: 429, headers: retryHeader}
          : {status: 202, body: pending(handle).toString('utf8')};
      }},
      {method: 'GET', pathname: path, handle(request) {
        assert(submittedId, 'a GET uses only the original accepted handle');
        if (scenario === 'observe-refused') {
          assert.deepEqual(request.query, {});
          return {status: 429, headers: retryHeader};
        }
        if (request.query.partition === '1') {
          assert.deepEqual(request.query, {partition: '1'});
          return {body: {data: []}};
        }
        assert.deepEqual(request.query, {});
        const result = resultBody({handle, parts: [3, 0], rows});
        if (keyPair !== undefined) {
          return {headers: gzipHeader, rawBody: gzipSync(result)};
        }
        return {body: result.toString('utf8')};
      }},
    ],
  });
  const env = await sourceEnvironment();
  const [view] = JSON.parse(env).schema_snapshots;
  assert.deepEqual({name: 'snowflake.usage_30d', sourceRef: view.source_ref,
    sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid},
  originalConfiguration.alias);
  const directory = join(scratch.path, 'host'), configuration = join(directory, 'source');
  const metadataFile = 'snowflake-metadata.json', siteFile = 'snowflake-site.json';
  const privateKey = join(scratch.path, 'authority.key');
  await writeFile(privateKey, generateKeyPairSync('ed25519').privateKey.export({format: 'pem', type: 'pkcs8'}),
    {mode: 0o600, flag: 'wx'});
  const site = {version: 'actql-installed-snowflake-site/0.1', apiOrigin: provider.origin,
    warehouse: 'ANALYTICS', role: 'READER', authenticationType,
    ...(keyPair === undefined ? {tokenEnvironment} : {keyPair: {
      accountIdentifier: 'testorg-testaccount', user: 'operator', privateKeyEnvironment: keyEnvironment,
      passphraseEnvironment,
    }}),
    credentialAuthorityId: 'snowflake-fixture', credentialKeyId: 'key', credentialPrivateKeyPath: privateKey,
    environment: 'test', journalRoot: join(scratch.path, 'credential-journal'), namespaceId: 'snowflake-fixture',
    siteGeneration: 1, siteKey: 'snowflake-fixture', caPath: await realpath(provider.caPath)};
  const limits = {
    maxResponseBytes: readLimits.maxBytes, maxTotalResponseBytes: readLimits.maxRequests * readLimits.maxBytes,
    maxNodes: readLimits.maxNodes, maxDepth: readLimits.maxDepth, maxColumns: readLimits.maxColumns,
    maxNameBytes: readLimits.maxNameUnits, maxDescriptionBytes: 4096,
    maxPartitions: readLimits.maxPartitions, maxRows: 3, perPage: 3,
    maxPages: readLimits.maxRequests, maxRequests: readLimits.maxRequests,
    maxIdentityBytes: readLimits.maxHandleUnits, maxCursorBytes: readLimits.maxHandleUnits,
    maxTargetBytes: readLimits.maxRequestBytes, maxRouteComponentBytes: readLimits.maxHandleUnits,
    maxRequestBytes: readLimits.maxRequestBytes, maxContractPairs: readLimits.maxContractPairs,
    timeoutSeconds: readLimits.timeoutSeconds, pollDelayMs: readLimits.pollDelayMs,
    maxSecretBytes: keyPair === undefined ? readLimits.maxSecretBytes : 4096,
    maxDeclarationBytes: 200000, maxDeclarationNodes: 20000,
    maxValueNodes: readLimits.maxNodes, maxValueTextBytes: readLimits.maxBytes,
    maxRowsWireBytes: readLimits.maxBytes, maxRowsWireNodes: readLimits.maxNodes, maxRowsWireDepth: readLimits.maxDepth,
    maxCaBytes: 8192,
  };
  const profile = {version: 'actql-installed-snowflake-source/0.1', ...selected,
    metadataPath: join(configuration, metadataFile), siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: originalConfiguration.sourceAccountWire,
    queryAliases: [originalConfiguration.alias], limits};
  const metadata = JSON.stringify({version: 'actql-snowflake-read-metadata/0.1', ...selected,
    apiOrigin: provider.origin, bodies: [metadataBody().toString('base64')]});
  const account = await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment: env, profile, siteFile, site,
    realization: 'row-source-acquired', sourceConnection: connection, resources: [resource], results: [resultName],
    selectedConfiguration: {[metadataFile]: metadata}, sourceInOperatorConfig: true});
  assert.deepEqual(provider.seen(), []);
  return {directory, scratch, environment, account,
    requests: () => provider.seen().map(request => [request.method, request.pathname, request.query])};
}
