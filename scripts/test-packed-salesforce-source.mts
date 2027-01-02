import {adoptSalesforceReadSiteForTest, salesforceReadProfile} from '../adapters/connectors/salesforce/test/adopted-salesforce-source-adoption.fixture.mjs';
// The packed Local Host reading an installed Salesforce source, installed
// outside this checkout and run without MoonBit: publish, a restarted Host
// that restores the publication without provider I/O, discovery, a Program's
// acquisition and computation, and the Named Result. The org is a local HTTPS
// mock; the `sf` CLI is a stand-in that returns a test-only token.
import assert from 'node:assert/strict';
import {execFile, execFileSync, spawnSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {access, appendFile, copyFile, mkdir, mkdtemp, readFile, realpath, rename, rm, writeFile, stat} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {basename, dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import {promisify} from 'node:util';
import {loadTwoSourceFixtures, installTwoSourceFixtures, readCommittedRunSourceEvidence} from
  './fixtures/two-source-public-query.mjs';
import {compositionProgram, compositionExpectations, databaseRows, expectedUpdates, expectedWrites, expectedModelInputs, siteApprovalProgram, twoSourceEffectProgram,
  publicFixtureEnvironment} from
  './fixtures/composed-infer-effect-input.mjs';
import {canonicalJson, contentCid} from './fixtures/configuration-wire.mjs';
import {modelEffectProgram, modelEffectRows, modelEffectWrites} from './fixtures/model-effect-program.mjs';
import {packedClientPackage, packedNpmCache, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {readTwoSourceJournal} from './fixtures/two-source-public-query.mjs';
import type {observeTwoSourceProvider} from './fixtures/public-query-input.mjs';
import {graphCompositionExpectations,
  observeGraphCompositionAcceptance} from './fixtures/graph-infer-effect-input.mjs';
import {compositionModelCredential, compositionModelInstructions, compositionModelPath, compositionModelSelector,
  preparePackedCompositionModel} from './fixtures/packed-composition-model.mjs';
import {optionalEffectCases, optionalEffectFixtureFiles, optionalEffectExpectations} from
  './fixtures/two-source-optional-effect.mjs';
import {admitCompositionRelease, compositionReleaseDirectory} from './composition-release-input.mjs';
import {auditPackedPackages} from './packed-package-boundaries.mjs';
import {stagePackedModelDiagnostic, stagePackedQueryJournal} from './packed-fixture-support.mjs';
import {runPackedCompositionChild} from './packed-composition-child.mjs';
import {assertNoLegacyModelDatabases} from './fixtures/model-resource-cut.fixture.mjs';
import {combineSourceFixtureEnvironments, declaredSourceFixtureEnvironment,
  type FixtureSourceDeclaration} from './fixtures/declared-source-environment.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest, nativeSourceResultStore} from './fixtures/native-local-adoption.mjs';
import {nativeFileModelEffect} from './fixtures/native-file-model-effect.mjs';
import {nativeFileModelEffectPolicy} from './fixtures/native-file-model-effect-policy.mjs';
import {assertSalesforceSourceRead, observePackedCliModelApproval, mixedApprovalProgram, singleApprovalProgram,
  fileHttpPureApprovalProgram, type MixedInput, type PackedCliAdoption} from './fixtures/packed-cli-model-approval.mjs';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {writeNativeDuckDbSources, type AdoptedDuckDbSources} from './fixtures/native-duckdb-query-adoption.mjs';
import {assertModelCallHistory, assertOriginalModelScopeIndex, assertSourceApprovalNotDispatched,
  committedEffectApprovalExit, readApprovalWork,
  readCommittedEffectReceipts, readModelApprovalSourceReservations,
  targetResumeEvidence} from './fixtures/committed-effect-approval.fixture.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from './test-native-local-source-result.mjs';

type RequestTrace = {method: string | undefined; path: string; body?: string};
const immediateTargetIds = ['a00000000000001', 'a00000000000002'];
type SourceReadObservation = ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>;
type CompositionExpectation = (typeof compositionExpectations | ReturnType<typeof graphCompositionExpectations>) & {
  sourceReadSessions?: readonly unknown[];
  effectWriteCounts?: readonly number[];
  restartBoundaries?: readonly string[];
};
type SelectedOutput = {
  namedResultRetention?: unknown; installedSourceProfiles?: number; resultPolicyOriginal?: unknown;
};
type SourceEnvironment = Awaited<ReturnType<typeof loadTwoSourceFixtures>>['environments'][string];
type PublicEnvironment = Parameters<typeof publicFixtureEnvironment>[0];
type CompositionSourceEnvironment = SourceEnvironment & PublicEnvironment &
  NonNullable<AdoptedDuckDbSources['checkedEnvironment']>;
type DuckDbComposition = Omit<AdoptedDuckDbSources, 'directory' | 'sources'> & {
  sources: readonly [string, string];
  leftEnvironment: CompositionSourceEnvironment;
  rightEnvironment: CompositionSourceEnvironment;
  sourceDataPolicy: (mixed?: MixedInput, selected?: 'file' | 'resident') => string;
};
type ProfileEnvironment = NodeJS.ProcessEnv & {ACTQL_LOCAL_STATE_DIR: string};
type Selection = {database: string; sourceRef: string; selectedCandidate: "nativeQuery" | "broadQuery"};
type GraphFamily = Parameters<typeof graphCompositionExpectations>[0];

const repository = fileURLToPath(new URL('../', import.meta.url));
const releaseDirectory = compositionReleaseDirectory(process.argv.slice(2));
// Refuse a foreign, dirty or modified release before creating a Site or Run.
const normalRelease = releaseDirectory === undefined ? undefined
  : await admitCompositionRelease({repository, directory: releaseDirectory});
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
// Outside the checkout: nothing under it can fill in a missing file.
const externalScratch = join(repository, '..', '.codex-scratch');
await mkdir(externalScratch, {recursive: true});
const root = await mkdtemp(join(externalScratch, 'actql-packed-salesforce-'));
// Narrow the existing ordinary Source/Effect positive and admission cases;
// do not construct another product route or weaken their prerequisites.
const admissionHttpsOnly = process.argv.includes('--admission-https-only');
const admissionOnly = admissionHttpsOnly || process.argv.includes('--admission-only');
const immediateEffectOnly = process.argv.includes('--immediate-effect-only');
const immediateAfterApprovalOnly = process.argv.includes('--immediate-effect-after-approval');
const effectCommitRefusalOnly = process.argv.includes('--effect-commit-refusal-only');
const effectApplicationCapacityOnly = process.argv.includes('--effect-application-capacity-only');
const effectRefusalOnly = effectCommitRefusalOnly || effectApplicationCapacityOnly;
const twoSourceEffect = process.argv.includes('--two-source-effect');
const sourceApprovalChain = process.argv.includes('--source-approval-chain');
const twoSourceReadApproval = sourceApprovalChain || process.argv.includes('--two-source-read-approval');
const targetReadCombinedOnly = process.argv.includes('--target-read-combined');
const targetReadLegacyOnly = process.argv.includes('--target-read-approval');
const targetReadFreshOnly = process.argv.includes('--target-read-fresh-roots');
const targetReadOnly = targetReadCombinedOnly || targetReadLegacyOnly || targetReadFreshOnly;
const targetReadModes = targetReadFreshOnly ? ['published-effect', 'published-source-effect']
  : targetReadCombinedOnly ? ['combined']
  : targetReadLegacyOnly ? ['legacy'] : ['legacy', 'combined'];
const modelApprovalCliInitialOnly = process.argv.includes('--model-approval-cli-initial-only');
const unclassifiedSiteModelApproval = process.argv.includes('--model-approval-cli-unclassified-site-only');
const classifiedSiteModelApproval = process.argv.includes('--model-approval-cli-site-only');
const siteModelApprovalCliOnly = classifiedSiteModelApproval || unclassifiedSiteModelApproval;
const fileHttpQueryWholeCliOnly = process.argv.includes('--model-approval-cli-file-http-query-whole');
const fileHttpContentCliOnly = process.argv.includes('--model-approval-cli-file-http-content');
const fileHttpPureCliOnly = fileHttpQueryWholeCliOnly || fileHttpContentCliOnly ||
  process.argv.includes('--model-approval-cli-file-http-pure');
const modelRouteMatrixCliOnly = fileHttpPureCliOnly || process.argv.includes('--model-approval-cli-route-matrix');
const siteModelApprovalSdkOnly = process.argv.includes('--model-approval-sdk-site-only');
const siteModelApprovalOnly = siteModelApprovalCliOnly || siteModelApprovalSdkOnly;
const twice = process.argv.includes('--model-approval-twice');
const inlineSource = process.argv.includes('--model-approval-inline-source');
assert(!inlineSource || ((classifiedSiteModelApproval || siteModelApprovalSdkOnly) && !immediateAfterApprovalOnly));
const modelStoreCapacity = process.argv.includes('--model-approval-store-capacity');
assert(!modelStoreCapacity || (twice && siteModelApprovalSdkOnly));
assert(!twice || ((classifiedSiteModelApproval || siteModelApprovalSdkOnly) &&
  !immediateAfterApprovalOnly && !modelApprovalCliInitialOnly));
const siteImmediateModelApproval = siteModelApprovalSdkOnly && immediateAfterApprovalOnly;
const siteModelWriteRevoked = process.argv.includes('--model-approval-sdk-site-write-revoked');
assert(!(unclassifiedSiteModelApproval &&
  (classifiedSiteModelApproval || modelApprovalCliInitialOnly || modelRouteMatrixCliOnly)));
assert(!siteModelWriteRevoked || (siteModelApprovalSdkOnly && !twice));
assert(!(siteModelApprovalCliOnly && siteModelApprovalSdkOnly));
const modelApprovalCliOnly = modelApprovalCliInitialOnly || siteModelApprovalCliOnly || modelRouteMatrixCliOnly ||
  process.argv.includes('--model-approval-cli-only');
const modelApprovalOnly = modelApprovalCliOnly || siteModelApprovalSdkOnly || process.argv.includes('--model-approval-only');
assert(!modelApprovalCliOnly || !immediateAfterApprovalOnly);
const modelEntryUnknownOnly = process.argv.includes('--model-approval-entry-unknown');
const modelResponseTimeout = process.argv.includes('--model-approval-response-timeout');
const settledFailures = ['infer-rate-limit-pure', 'infer-rate-limit-effect'];
assert(!(modelResponseTimeout && modelEntryUnknownOnly));
assert(!(modelEntryUnknownOnly || modelResponseTimeout) || (modelApprovalOnly && !modelApprovalCliOnly && !siteModelApprovalSdkOnly &&
  !immediateAfterApprovalOnly), 'Select the independent Local and HTTPS SDK Model approval first');
const graphRawCapacityOnly = process.argv.includes('--graph-raw-capacity-only');
const ordinaryLocalOnly = process.argv.includes('--ordinary-infer-local');
const targetReadApprovalEnabled = !ordinaryLocalOnly && !graphRawCapacityOnly && !effectRefusalOnly && !immediateAfterApprovalOnly && !admissionOnly && (targetReadOnly || !(twoSourceEffect || twoSourceReadApproval ||
  modelApprovalOnly || ['--optional-effect-only', '--composed-text', '--composed-infer'].some(flag => process.argv.includes(flag))));
const optionalCases = ordinaryLocalOnly || graphRawCapacityOnly || effectRefusalOnly || immediateEffectOnly || immediateAfterApprovalOnly || admissionOnly || twoSourceReadApproval || targetReadOnly || modelApprovalOnly ? [] : optionalEffectCases(process.argv);
const selectedCompositionCases = ordinaryLocalOnly ? ['infer'] : effectRefusalOnly ? [] : immediateAfterApprovalOnly ? modelApprovalOnly ? ['infer-model-approval']
  : twoSourceReadApproval ? ['read-approval'] : ['read-approval', 'infer-model-approval']
  : immediateEffectOnly ? [] : admissionOnly ? ['source'] : targetReadOnly ? [] : twoSourceReadApproval ? ['read-approval']
  : modelResponseTimeout ? ['infer-timeout-pure', 'infer-timeout-effect', ...settledFailures]
  : modelApprovalOnly ? ['infer-model-approval']
  : process.argv.includes('--optional-effect-only') ? []
  : graphRawCapacityOnly || process.argv.includes('--composed-graph-node') ? ['infer-graph-node']
  : process.argv.includes('--composed-graph-edge') ? ['infer-graph-edge']
  : process.argv.includes('--composed-graph') ? ['infer-graph-node','infer-graph-edge']
  : process.argv.includes('--composed-text') ? ['infer-text']
  : process.argv.includes('--composed-infer') ? ['adopted-query-infer']
  : twoSourceEffect ? ['two-source']
  : ['source', 'infer', 'infer-model-approval', 'infer-text', 'infer-graph-node', 'infer-graph-edge', 'read-approval'];
const adoptedQueryInfer = selectedCompositionCases.includes('adopted-query-infer');
const compositionCases = adoptedQueryInfer ? [] : selectedCompositionCases;
const inferEnabled = compositionCases.some(kind => kind.startsWith('infer'));
const composed = compositionCases.some(kind => kind !== 'source') || optionalCases.length > 0;
const sourceReadApprovalExpected = JSON.parse(await readFile(join(repository,
  'scripts/fixtures/two-source-read-approval.expected.json'), 'utf8'));
const targetReadApprovalExpected = JSON.parse(await readFile(join(repository,
  'scripts/fixtures/effect-target-read-approval.expected.json'), 'utf8'));
const orgId = '00D000000000001EAA';
const token = 'packed-test-only-token';
const admissionReviewReader = 'admission-review-reader';

function run(command: string, args: readonly string[], cwd: string, env: NodeJS.ProcessEnv = {...process.env,
  npm_config_cache: packedNpmCache(root)}) {
  const result = spawnSync(command, args, {cwd, env, encoding: 'utf8',
    timeout: command === 'npm' && args[0] === 'pack' ? 600000 : 120000});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

// A child that talks to the mock org served by this process: it must not
// block this process's event loop.
let childBoundary = {source: 'publication', protocol: 'local'};
function runChild(script: string, env: NodeJS.ProcessEnv, args: readonly string[] = [], expectedExit = 0) {
  const observer = process.env.ACTQL_TEST_SDK085_INITIAL_OBSERVER;
  if (observer !== undefined && process.argv.includes('--model-approval-only') &&
    !immediateAfterApprovalOnly && !siteModelApprovalSdkOnly &&
    childBoundary.source === 'infer-model-approval' && env.PACKED_RCE_TRANSPORT === 'local' &&
    script === 'effect-run.mjs' && args.length === 2 &&
    args[0] === 'rce-submit' && args[1] === 'model-approval') {
    const observation = Object.fromEntries([
      'ACTQL_TEST_SDK085_OBSERVATION_PLAN', 'ACTQL_TEST_SDK085_OBSERVATION_OUT',
    ].map(key => {
      const value = process.env[key];
      assert(value, key + ' is required for the initial observation');
      return [key, value];
    }));
    env = {...env, ...observation, NODE_OPTIONS: [
      env.NODE_OPTIONS, '--import=' + pathToFileURL(observer).href,
    ].filter(Boolean).join(' ')};
  }
  return runPackedCompositionChild({script, cwd: root, env, args, expectedExit,
    ...childBoundary, protocol: env.PACKED_RCE_TRANSPORT ?? childBoundary.protocol});
}

const server = await (async () => {
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'org.key', '-out', 'org.crt', '-days', '1',
    '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {cwd: root, stdio: 'ignore'});
  const seen: RequestTrace[] = [];
  let modelRequests = 0;
  let stoppedResponses = 0;
  // Change only the last approved target, after the Preview has read it.
  // The earlier target must also remain unattempted when this guard fails.
  const target = {name: 'prior-name', loseReply: false,
    previewChange: undefined as {targetId: string; readPreview: boolean} | undefined};
  const prefix = '/services/data/v62.0/';
  const records: Record<string, string>[] = [1, 2, 3].map(index => ({Id: `a0000000000000${index}`,
    Name: `record-${index}`, External_Key__c: `key-${index}`}));
  const https = createServer({key: await readFile(join(root, 'org.key')),
    cert: await readFile(join(root, 'org.crt'))}, (request, response) => {
    if (request.url === compositionModelPath) {
      modelRequests++;
      void (async () => {
        assert.equal(request.method, 'POST');
        assert.equal(request.headers.authorization, 'Bearer ' + compositionModelCredential);
        let body = '';
        for await (const chunk of request) {
          body += chunk;
          assert.ok(Buffer.byteLength(body) <= 1000);
        }
        const {model, messages} = JSON.parse(body);
        assert.equal(model, compositionModelSelector);
        const {score} = JSON.parse(messages[1].content);
        assert.ok(score === 100 || score === 200);
        assert.deepEqual(messages, [{role: 'system', content: compositionModelInstructions},
          {role: 'user', content: JSON.stringify({score})}]);
        if (modelResponseTimeout) {
          assert.equal(response.headersSent, false);
          response.once('close', () => { stoppedResponses++; });
        }
        await appendFile(join(root, 'model-calls.jsonl'), JSON.stringify({score}) + '\n');
        // Consume the actual request and let the installed transport's own
        // operation deadline expire. No process or socket is killed here.
        if (settledFailures.includes(childBoundary.source)) {
          response.writeHead(429, {'content-type': 'application/json'}).end(JSON.stringify({error: {message: 'rate limit'}}));
          return;
        }
        if (modelResponseTimeout) return;
        response.writeHead(200, {'content-type': 'application/json'}).end(JSON.stringify({
          id: 'graph-model-' + score, model, object: 'chat.completion', created: 1,
          choices: [{index: 0, message: {role: 'assistant', content: JSON.stringify({
            risk: score === 200 ? 'high' : 'low'})}, finish_reason: 'stop'}],
          usage: {prompt_tokens: 1, completion_tokens: 2, total_tokens: 3},
        }));
      })().catch(error => {response.destroy(); throw error;});
      return;
    }
    seen.push({method: request.method,
      path: decodeURIComponent(request.url ?? '').split('?')[0]});
    if (request.headers.authorization !== `Bearer ${token}`) {
      response.writeHead(401).end();
      return;
    }
    const json = (value: unknown) => {
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify(value));
    };
    // Test_Record__c is read and written; Other_Record__c, of the same
    // shape, is the second Resource of an Effect Set.
    const described = ['Test_Record__c', 'Other_Record__c'].find(name =>
      request.url === `${prefix}sobjects/${name}/describe`);
    if (described !== undefined) {
      json({name: described, queryable: true, createable: true,
        updateable: true, fields: [
          {name: 'Id', type: 'id', nillable: false, sortable: false},
          {name: 'Name', type: 'string', nillable: false,
            defaultedOnCreate: false, createable: true, updateable: true},
          {name: 'External_Key__c', type: 'string', externalId: true,
            unique: true, caseSensitive: true, nillable: false,
            defaultedOnCreate: false, createable: true, updateable: true},
        ]});
      return;
    }
    const query = /^SELECT ([A-Za-z_,]+) FROM Test_Record__c$/u.exec(
      decodeURIComponent((request.url ?? '').slice(`${prefix}query?q=`
        .length)));
    if (request.url?.startsWith(`${prefix}query?q=`) && query) {
      json({totalSize: records.length, done: true, records: records.map(
        record => Object.fromEntries([['attributes',
          {type: 'Test_Record__c'}], ...query[1].split(',').map(name =>
          [name, record[name]])]))});
      return;
    }
    const record = ['Test_Record__c', 'Other_Record__c'].find(name =>
      request.url?.startsWith(`${prefix}sobjects/${name}/`));
    if (request.method === 'GET' && record !== undefined) {
      const id = decodeURIComponent(request.url!.slice(
        `${prefix}sobjects/${record}/`.length));
      const drift = target.previewChange;
      const matchesDrift = drift?.targetId === id;
      const changed = matchesDrift && drift.readPreview;
      if (matchesDrift) drift.readPreview = true;
      json({Id: id, Name: changed ? 'changed-after-preview' : target.name, External_Key__c: id});
      return;
    }
    if (request.method === 'PATCH' && record !== undefined) {
      const chunks: Buffer[] = [];
      request.on('data', chunk => chunks.push(chunk));
      request.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        seen.at(-1)!.body = text;
        const body = JSON.parse(text);
        assert.deepEqual(Object.keys(body), ['Name']);
        if (target.loseReply) {
          target.loseReply = false;
          target.name = body.Name; // The write happened; its response was lost.
          response.destroy();
          return;
        }
        response.writeHead(204).end();
      });
      return;
    }
    response.writeHead(404).end();
  });
  await new Promise<void>(resolve => https.listen(0, '127.0.0.1', resolve));
  return {seen, target, modelRequests: () => modelRequests, stoppedResponses: () => stoppedResponses,
    origin: `https://127.0.0.1:${(https.address() as AddressInfo).port}`,
    close: () => new Promise(resolve => https.close(resolve))};
})();

let passed = false;
acceptance: try {
  const sourceRevision = run('git', ['rev-parse', 'HEAD'], repository).trim();
  assert.match(sourceRevision, /^[0-9a-f]{40}$/u);
  console.log('packed source revision ' + sourceRevision);
  const artifacts = normalRelease === undefined ? [] : normalRelease.archives;
  if (normalRelease === undefined) {
    for (const name of ['client-wire', 'sdk', 'local-node', 'node']) {
      await packedClientPackage({repository, name, destination: root,
        pack: packageName => run('npm', ['pack', '--pack-destination', root,
          '--json'], join(repository, 'packages', packageName))});
      artifacts.push(join(root, `actql-${name}-0.0.0-development.tgz`));
    }
  } else {
    console.log('normal composition release ' + JSON.stringify({sourceSha: sourceRevision,
      manifestSha256: normalRelease.manifestSha256,
      packageVersion: normalRelease.manifest.cohort.packageVersion}));
  }
  console.log('packed package digests ' + JSON.stringify(
    await Promise.all(artifacts.map(async path => ({
      package: path.split('/').at(-1),
      sha256: createHash('sha256').update(await readFile(path)).digest('hex'),
    })))));
  await writeFile(join(root, 'package.json'),
    '{"private":true,"type":"module"}\n');
  run('npm', ['install', '--ignore-scripts', '--no-save', ...artifacts,
    await pinnedDuckDBPackage(repository)],
    root);
  if (normalRelease !== undefined) auditPackedPackages(root, normalRelease.manifest.cohort.packages);
  if (adoptedQueryInfer) {
    const local = join(root, 'node_modules/@actql/local-node/_build/local-runtime');
    const runtime = JSON.parse(await readFile(join(local, 'artifact.json'), 'utf8'));
    assert.equal(runtime.sourceSha, sourceRevision);
    const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(binary, 'The adopted Query Model test needs the Native CLI from the installed cohort');
    assert.equal(createHash('sha256').update(await readFile(binary)).digest('hex'), runtime.binarySha256);
    const preload = new URL('./fixtures/packed-salesforce-query-model-imports.mjs', import.meta.url);
    const fixture = join(repository,
      'adapters/connectors/salesforce/test/adopted-salesforce-query-model.test.mjs');
    execFileSync(process.execPath, ['--import', preload.href, '--test', fixture], {
      cwd: root, stdio: 'inherit', timeout: 120_000,
      env: {...process.env, ACTQL_TEST_SALESFORCE_PACKED_CONSUMER: root},
    });
    if (normalRelease !== undefined) {
      await normalRelease.verifyUnchanged();
      auditPackedPackages(root, normalRelease.manifest.cohort.packages);
    }
    passed = true;
    break acceptance;
  }
  assert((await readFile(join(root, 'node_modules/@actql/local-node',
    '_build/js/release/build/connectors/salesforce/host_node/host_node.js')))
    .byteLength > 0);

  // The installed Site (secret references only) and the Host source profile.
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  // Publish the same classified Site for every positive Model input, including
  // the HTTP member of the mixed CLI cases. Keep the negative Site unclassified.
  const classifiesModelSource = !unclassifiedSiteModelApproval &&
    (siteModelApprovalOnly || (modelApprovalCliOnly && !modelApprovalCliInitialOnly));
  await writeFile(join(root, 'site.json'), JSON.stringify({
    version: 'actql-installed-salesforce-site/0.1', apiVersion: 'v62.0',
    cliAlias: 'actql-packed', cliUsername: 'packed@example.test',
    connectionRevision: 'packed-connection-a',
    credentialAuthorityId: 'packed-authority', credentialKeyId: 'packed-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    environment: 'packed', apiOrigin: server.origin,
    journalRoot: join(root, 'credential-journal'), orgId, siteGeneration: 1,
    siteKey: 'packed-site', namespaceId: 'packed-namespace',
    ...(classifiesModelSource ? {resourceClassifications: {Test_Record__c: 'internal'}} : {}),
    caPath: join(root, 'org.crt')}));
  await writeFile(join(root, 'source.json'), JSON.stringify({
    version: 'actql-installed-salesforce-source/0.1', ...salesforceReadProfile,
    siteProfilePath: join(root, 'site.json'),
    publicationPath: join(root, 'publication.json'),
    connectorId: 'crm-main',
    resources: ['Test_Record__c', 'Other_Record__c'],
    accountConfigurationWire: canonicalJson({
      version: 'actql-execution-account-config/0.1',
      account_id: 'packed-account', entries: [{entry_id: 'host-read',
        outcome: 'allow', exclusions: [],
        principal: {any_of: [userInfo().username]}, connection: {all: true},
        resource: {any_of: ['result/records', 'run']},
        operation: {any_of: ['read']}}, {entry_id: 'records-read',
        outcome: 'allow', exclusions: [], principal: {all: true},
        connection: {any_of: [`salesforce:${orgId}`]},
        resource: {any_of: ['Other_Record__c', 'Test_Record__c']},
        operation: {any_of: ['read']}}]})}));
  // A stand-in `sf` CLI: the org binding and a test-only token.
  await mkdir(join(root, 'bin'));
  await writeFile(join(root, 'bin', 'sf'), `#!/bin/sh
case "$2" in
  display) printf '%s' '{"status":0,"result":{"alias":"actql-packed","id":"${orgId}","username":"packed@example.test","instanceUrl":"${server.origin}","connectedStatus":"Connected"}}' ;;
  auth) printf '%s' '{"status":0,"result":{"accessToken":"${token}"}}' ;;
  *) exit 1 ;;
esac
`, {mode: 0o755});
  // No MoonBit on PATH and no checkout paths: only the installed packages.
  const childEnvironment = {HOME: process.env.HOME,
    PATH: [join(root, 'bin'), dirname(process.execPath), '/usr/bin', '/bin']
      .join(':'),
    ACTQL_LOCAL_STATE_DIR: join(root, 'state'),
    ACTQL_LOCAL_SOURCE_PROFILE: join(root, 'source.json')};
  await writeFile(join(root, 'publish.mjs'), `
import {publishSource} from '@actql/local-node';
import {fileURLToPath} from 'node:url';
const published = await publishSource({directory: fileURLToPath(new URL('./publication-owner', import.meta.url))});
console.log(JSON.stringify(published));
`);
  const sourceProgram = JSON.stringify({version: 'actql/0.1', id: 'packed-read',
    stages: [
      {id: 'acquire',
        inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
        steps: [{filter: "Name <> 'record-2'", as: 'filtered'},
          {select: ['Id', 'Name', 'External_Key__c'], as: 'captured'}],
        results: {r: {from: 'captured',
          fields: ['Id', 'Name', 'External_Key__c']}}},
      {id: 'compute', inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
        steps: [{select: ['External_Key__c', 'Name'], as: 'out'}],
        results: {r: {from: 'out', fields: ['External_Key__c', 'Name']}}}],
    results: {records: {from: {stage: 'compute', result: 'r'}}}});
  await writeFile(join(root, 'source-program.json'), sourceProgram);
  await writeFile(join(root, 'read.mjs'), `
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {connect} from '@actql/node';
const client = await connect({mode: 'local', owner: 'local',
  durability: 'durable',
  installation: {directory: process.env.ACTQL_LOCAL_STATE_DIR},
});
const [nonce, savedRun] = process.argv.slice(2);
try {
  const listing = await client.resources('salesforce:${orgId}');
  assert.deepEqual(listing.resources,
    [{name: 'Test_Record__c', outcome: 'described'},
      {name: 'Other_Record__c', outcome: 'described'}]);
  process.stdout.write('discovered\\n');
  const program = readFileSync('source-program.json', 'utf8');
  const execution = await client.run(program, {format: 'json',
    submissionRef: client.newSubmission({nonce})});
  assert.equal((await execution.wait()).status, 'succeeded');
  const rows = await execution.result('records').all();
  writeFileSync(savedRun, JSON.stringify(execution.ref), {flag: 'wx', mode: 0o600});
  process.stdout.write(JSON.stringify(rows.map(row =>
    [row.External_Key__c, row.Name]).sort()) + '\\n');
} finally { await client.close(); }
`);
  const published: {generationCid: string; declared: Omit<FixtureSourceDeclaration, 'view_bodies'> & {
    catalog_cid: string; source_views: readonly string[];
  }} = JSON.parse(await runChild('publish.mjs', childEnvironment));
  assert.match(published.declared.catalog_cid, /^sha256:[0-9a-f]{64}$/u);
  const savedPublication = await readFile(join(root, 'publication.json'));
  assert.equal(published.generationCid, 'sha256:' + createHash('sha256').update(savedPublication).digest('hex'));
  assert.equal(JSON.parse(savedPublication.toString('utf8')).catalog_cid, published.declared.catalog_cid);
  assert.deepEqual(server.seen.map(item => item.path), [
    '/services/data/v62.0/sobjects/Test_Record__c/describe',
    '/services/data/v62.0/sobjects/Other_Record__c/describe']);
  const packageDirectory = join(root, 'node_modules/@actql/local-node');
  const profilePath = join(root, 'source.json');
  const principal = userInfo().username;
  const baseSourceEnvironment = await readFile(join(packageDirectory, 'spec/local-check-environment.json'), 'utf8');
  const {source_views: viewBodies, ...declaration} = published.declared;
  const sourceEnvironment = declaredSourceFixtureEnvironment(baseSourceEnvironment,
    {...declaration, view_bodies: viewBodies}).wire;
  const sourceAdoption = {
    profile: JSON.parse(await readFile(profilePath, 'utf8')),
    site: JSON.parse(await readFile(join(root, 'site.json'), 'utf8')),
    siteFile: 'site.json', environment: sourceEnvironment, realization: 'salesforce-acquired',
    sourceConnection: `salesforce:${orgId}`, resources: ['Test_Record__c', 'Other_Record__c'],
    results: ['records'], principal,
    artifactDirectory: await realpath(join(packageDirectory, '_build/local-runtime'))};
  await adoptSalesforceReadSiteForTest({...sourceAdoption, directory: childEnvironment.ACTQL_LOCAL_STATE_DIR});
  const adoptedSourceEnvironment = {HOME: childEnvironment.HOME, PATH: childEnvironment.PATH,
    ACTQL_LOCAL_STATE_DIR: childEnvironment.ACTQL_LOCAL_STATE_DIR};
  // A new process: the Host restores the publication without provider I/O
  // and discovery answers from it; only the Program's acquisition reads.
  const originalSourceRun = 'original-source-run.json';
  const output = (await runChild('read.mjs', adoptedSourceEnvironment, ['packed-read-1', originalSourceRun]))
    .trim().split('\n');
  assert.equal(output[0], 'discovered');
  assert.deepEqual(JSON.parse(output[1]),
    [['key-1', 'record-1'], ['key-3', 'record-3']]);
  assert.deepEqual(server.seen.slice(2).map(item => item.path), [
    '/services/data/v62.0/sobjects/Test_Record__c/describe',
    '/services/data/v62.0/query']);
  console.log('packed Local Host Salesforce publish, restart, discovery and ' +
    'Named Result passed');

  await writeFile(join(root, 'read-original-source.mjs'), `
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {connect} from '@actql/node';
const [savedRun, omitted] = process.argv.slice(2);
const ref = JSON.parse(readFileSync(savedRun, 'utf8'));
const directory = process.env.ACTQL_LOCAL_STATE_DIR;
let client, host, server;
try {
  if (omitted) {
    // Keep the signed original fixed and change only HTTPS's current Account.
    const principal = userInfo().username;
    let current = readFileSync(join(directory, 'source', 'account.json'));
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    host = await openInstalledRemoteHttpHost({directory,
      authorization: {principal, connection: 'cli', realization: 'salesforce-acquired',
        currentAccount: name => name === principal ? current : undefined},
      authenticate: value => value === 'Bearer packed-source-owner' ? principal : undefined});
    server = createServer({key: readFileSync('org.key'), cert: readFileSync('org.crt')}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', durability: 'durable', token: 'packed-source-owner',
      endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
    const account = JSON.parse(current);
    assert.equal(account.entries.filter(entry => entry.entry_id === omitted).length, 1);
    account.entries = account.entries.filter(entry => entry.entry_id !== omitted);
    current = Buffer.from(JSON.stringify(account));
  } else {
    client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
  }
  if (omitted === 'run-read') {
    await assert.rejects(client.attach(ref), {code: 'ClientConnectionDenied', status: 403});
    console.log('attach denied by current Account');
  } else {
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref, 'retained Source ref includes the original scope');
    assert.equal((await execution.status()).status, 'succeeded');
    if (omitted === 'result-0-read') {
      await assert.rejects(execution.result('records').all(), {code: 'ResultAccessDenied', rowsYielded: 0});
      console.log('Result denied by current Account');
    } else {
      const rows = await execution.result('records').all();
      assert.deepEqual(rows.map(row => [row.External_Key__c, row.Name]).sort(),
        [['key-1', 'record-1'], ['key-3', 'record-3']]);
      console.log('original Source Result read');
    }
  }
} finally {
  try { await client?.close(); }
  finally {
    if (server) {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    }
    await host?.close();
  }
}
`);
  const beforeColdRead = server.seen.length;
  assert.equal((await runChild('read-original-source.mjs', adoptedSourceEnvironment, [originalSourceRun])).trim(),
    'original Source Result read');
  assert.equal(server.seen.length, beforeColdRead,
    'cold adopted Source read makes no provider request');

  // The installed Effect's explicit publication: one generation of its
  // declaration, execution Mapping and Check Environment, from the package.
  const effectAccount = canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'packed-effect-account', entries: [
      {entry_id: 'effect-commit', outcome: 'delegate', exclusions: [],
        principal: {all: true},
        connection: {any_of: [`salesforce:${orgId}`]},
        resource: {any_of: ['Other_Record__c', 'Test_Record__c']},
        operation: {any_of: ['effect']}},
      {entry_id: 'host-read', outcome: 'allow', exclusions: [],
        principal: {any_of: [userInfo().username]}, connection: {all: true},
        resource: {any_of: ['result/answer', 'result/classified', 'result/records', 'result/updates', 'run']},
        operation: {any_of: ['read']}},
      {entry_id: 'host-run', outcome: 'allow', exclusions: [],
        principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['write']}},
      {entry_id: 'target-read', outcome: 'allow', exclusions: [],
        principal: {all: true},
        connection: {any_of: [`salesforce:${orgId}`]},
        resource: {any_of: ['Other_Record__c', 'Test_Record__c']},
        operation: {any_of: ['read']}},
    ]});
  await writeFile(join(root, 'authorization.json'), JSON.stringify({
    accountConfiguration: effectAccount,
    reviewReaders: [userInfo().username],
  }));
  await writeFile(join(root, 'effect.json'), JSON.stringify({
    version: 'actql-installed-salesforce-effect/0.1',
    siteProfilePath: join(root, 'site.json'),
    publicationPath: join(root, 'effect-publication.json'),
    connectorId: 'crm-main',
    writes: ['Test_Record__c', 'Other_Record__c'].map(resource =>
      ({resource, kind: 'update', fields: ['Name']})),
    accountConfigurationWire: effectAccount}));
  const targetReadAccount = canonicalJson({...JSON.parse(effectAccount), entries:
    JSON.parse(effectAccount).entries.map((entry: {entry_id: string; outcome: string}) => entry.entry_id === 'target-read'
      ? {...entry, outcome: 'delegate'} : entry)});
  await writeFile(join(root, 'target-read-authorization.json'), JSON.stringify({
    ...JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8')),
    accountConfiguration: targetReadAccount}));
  await writeFile(join(root, 'publish-effect.mjs'), `
import {publishEffect} from '@actql/local-node';
import {fileURLToPath} from 'node:url';
const published = await publishEffect({directory: fileURLToPath(new URL('./publication-owner', import.meta.url))});
console.log(JSON.stringify(published.mappings.map(mapping =>
  [mapping.resource, mapping.kind])));
`);
  const effectEnvironment: NodeJS.ProcessEnv = {...childEnvironment};
  effectEnvironment.ACTQL_LOCAL_EFFECT_PROFILE = join(root, 'effect.json');
  const effect = JSON.parse((await runChild('publish-effect.mjs',
    effectEnvironment)).trim());
  assert.deepEqual(effect, [['Test_Record__c', 'update'],
    ['Other_Record__c', 'update']]);
  const generation = JSON.parse(await readFile(join(root,
    'effect-publication.json'), 'utf8'));
  assert.deepEqual(Object.keys(generation),
    ['environment_cid', 'mappings', 'source', 'version']);
  assert.equal(generation.source.catalog_cid, published.declared.catalog_cid);
  if (classifiesModelSource || unclassifiedSiteModelApproval) {
    assert.equal(modelSiteView().data_classification, classifiesModelSource ? 'internal' : 'unknown');
  }
  assert.deepEqual(server.seen.slice(4).map(item => item.path), [
    '/services/data/v62.0/sobjects/Test_Record__c/describe',
    '/services/data/v62.0/sobjects/Other_Record__c/describe']);
  console.log('packed Local Host Salesforce Effect publication passed');

  async function readRetainedSource(environment: NodeJS.ProcessEnv, savedRun: string, omitted: string | undefined,
    expected: string) {
    const before = server.seen.length;
    const args = omitted === undefined ? [savedRun] : [savedRun, omitted];
    const observed = await runPackedCompositionChild({script: 'read-original-source.mjs', cwd: root,
      env: environment, args, source: 'saved-salesforce-source', protocol: omitted === undefined ? 'local' : 'https',
      expectedExit: 0});
    assert.equal(observed.trim(), expected);
    assert.equal(server.seen.length, before, 'retained Source observation makes no provider request');
    console.log('packed Salesforce Source after Effect publication: ' + expected);
  }
  await readRetainedSource(adoptedSourceEnvironment, originalSourceRun, undefined, 'original Source Result read');

  // The adopted originals are fixed. Select both public declarations before
  // admitting the coinstalled Source Run, using the same signed Site original.
  const coinstalledDirectory = join(root, 'coinstalled-source-effect');
  const coinstalledEnvironment = {...adoptedSourceEnvironment, ACTQL_LOCAL_STATE_DIR: coinstalledDirectory,
    NODE_EXTRA_CA_CERTS: join(root, 'org.crt')};
  const coinstalledProfile = JSON.parse(await readFile(join(root, 'effect.json'), 'utf8'));
  await adoptSalesforceReadSiteForTest({...sourceAdoption, directory: coinstalledDirectory, sourceInOperatorConfig: true,
    async prepareOperator(source) {
      const profileFile = 'effect.json', publicationFile = 'effect-publication.json', issuerFile = 'effect-issuer.json';
      const configPath = join(source, 'config.json'), accountPath = join(source, 'account.json');
      const config = JSON.parse(await readFile(configPath, 'utf8'));
      config.native.local.effect_http_installation = {profile_file: profileFile,
        site_file: sourceAdoption.siteFile, publication_file: publicationFile, issuer_file: issuerFile};
      config.native.local.installation_files.push(profileFile, publicationFile, issuerFile);
      config.native.local.installation_files.sort();
      const account = JSON.parse(await readFile(accountPath, 'utf8'));
      const issuerResource = 'credential/' + sourceAdoption.site.credentialAuthorityId;
      const issue = residentSourceFixturePermission('effect-issuer', issuerResource, 'issue');
      account.entries.push({...issue, principal: {any_of: [principal]}});
      const commit = JSON.parse(effectAccount).entries.find((entry: {entry_id: string}) =>
        entry.entry_id === 'effect-commit');
      assert.ok(commit);
      account.entries.push(commit);
      account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
        left.entry_id.localeCompare(right.entry_id));
      const accountWire = canonicalJson(account);
      await Promise.all([
        writeFile(configPath, canonicalJson(config)),
        writeFile(accountPath, accountWire),
        writeFile(join(source, profileFile), canonicalJson({...coinstalledProfile,
          accountConfigurationWire: accountWire,
          siteProfilePath: join(source, sourceAdoption.siteFile), publicationPath: join(source, publicationFile)})),
        copyFile(join(root, publicationFile), join(source, publicationFile)),
        writeFile(join(source, issuerFile), canonicalJson({version: 'actql-config/0.1', native: {
          credential_issuer: {enabled: true, issuer_authority: sourceAdoption.site.credentialAuthorityId,
            principal, connection: 'cli', max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'},
        }}), {mode: 0o600}),
      ]);
    },
  });
  const beforeCoinstalled = server.seen.length;
  const coinstalledRun = 'coinstalled-source-run.json';
  const coinstalledRead = (await runChild('read.mjs', coinstalledEnvironment,
    ['packed-coinstalled-read', coinstalledRun]))
    .trim().split('\n');
  assert.equal(coinstalledRead[0], 'discovered');
  assert.deepEqual(JSON.parse(coinstalledRead[1]),
    [['key-1', 'record-1'], ['key-3', 'record-3']]);
  assertSalesforceSourceRead(server.seen.slice(beforeCoinstalled));
  console.log('packed Local Host coinstalled Source and Effect read passed');
  await readRetainedSource(coinstalledEnvironment, coinstalledRun, 'run-read', 'attach denied by current Account');
  await readRetainedSource(coinstalledEnvironment, coinstalledRun, 'result-0-read', 'Result denied by current Account');
  await readRetainedSource(coinstalledEnvironment, coinstalledRun, undefined, 'original Source Result read');

  for (const name of ['composed-infer-effect-input.mjs', 'model-effect-program.mjs',
    'composed-infer-effect.program.template.json', 'composed-infer-effect.expected.json',
    'two-source-read-approval.expected.json', 'effect-target-read-approval.expected.json',
    'model-resource-cut.fixture.mjs',
    'composed-infer-effect.aql.template',
    'composed-infer-effect-null-assert.aql.template',
    'graph-infer-effect-input.mjs',
    'graph-node-infer-effect.program.template.json',
    'graph-edge-infer-effect.program.template.json',
    'graph-node-infer-effect-duplicate-key.program.template.json',
    'graph-node-infer-effect-null-property.program.template.json',
    'installed-infer-fixture.mjs', 'model-provider-binding-fixture.mjs',
    'two-source-public-query.mjs',
    'public-query-input.mjs', 'packed-adopted-source-free.mjs', 'release-sourcefree-io.mjs',
    ...optionalEffectFixtureFiles]) {
    await writeFile(join(root, name), await readFile(join(repository,
      'scripts/fixtures', name)));
  }
  await stagePackedModelDiagnostic({repository, destination: root});
  const hostBaseEnvironmentWire = await readFile(
    join(repository, 'spec/local-check-environment.json'), 'utf8');
  const hostBaseEnvironment = JSON.parse(hostBaseEnvironmentWire);
  await writeFile(join(root, 'base-environment.json'), hostBaseEnvironmentWire);
  let duckDbComposition: DuckDbComposition | undefined;
  if (composed) {
    await writeFile(join(root, 'model-calls.jsonl'), '');
    await writeFile(join(root, 'source-calls.jsonl'), '');
    await writeFile(join(root, 'composition-custody.jsonl'), '');
    await writeFile(join(root, 'restart-boundaries.jsonl'), '');
  }
  if (composed && !siteModelApprovalOnly && !modelRouteMatrixCliOnly) {
    const fixture = await loadTwoSourceFixtures(join(repository,
      'adapters/host-node/fixtures/two-source'));
    fixture.rows = {...databaseRows, equal_content: databaseRows.left};
    for (const name of ['left', 'right']) {
      fixture.environments[name] = await publicFixtureEnvironment(
        fixture.environments[name] as CompositionSourceEnvironment, hostBaseEnvironment.host_policy_profile);
    }
    const selected = [fixture.environments.left, fixture.environments.right] as
      [CompositionSourceEnvironment, CompositionSourceEnvironment];
    const originals = selected.flatMap(environment => environment.schema_snapshots).map(snapshot => {
      assert('source_ref' in snapshot && typeof snapshot.source_ref === 'string');
      assert('source_view_contract_cid' in snapshot && typeof snapshot.source_view_contract_cid === 'string');
      return {source_ref: snapshot.source_ref, source_view_contract_cid: snapshot.source_view_contract_cid,
        source_data_policy_cid: snapshot.source_data_policy_cid};
    });
    const unique = <T,>(values: T[]) =>
      [...new Map(values.map(value => [contentCid(value), value])).values()];
    const {evidence_bundle_cid: _, ...originalEnvironment} = fixture.checkedEnvironment;
    const checkedEnvironment = {...originalEnvironment,
      connector_capabilities: selected.flatMap(environment => environment.connector_capabilities),
      connector_catalogs: selected.flatMap(environment => environment.connector_catalogs),
      contract_registry: unique(selected.flatMap(environment => environment.contract_registry)),
      schema_snapshots: selected.flatMap(environment => environment.schema_snapshots),
      source_views: selected.flatMap(environment => environment.source_views),
    };
    assert.equal(originals.length, 2);
    duckDbComposition = {
      checkedEnvironment: {...checkedEnvironment, evidence_bundle_cid: contentCid(checkedEnvironment)},
      capacity: hostBaseEnvironment.host_policy_profile.capacity,
      sources: [originals[0].source_ref, originals[1].source_ref],
      leftEnvironment: selected[0],
      rightEnvironment: selected[1],
      sourceDataPolicy(mixed, selected) {
        const response = (snapshot: typeof originals[number], classification: string) => contentCid({
          version: 'actql-source-response-policy/0.1', classification, minimum_classification: null,
          source_data_policy_cid: snapshot.source_data_policy_cid, source_ref: snapshot.source_ref,
          source_view_contract_cid: snapshot.source_view_contract_cid,
        });
        const data = originals.map(snapshot => snapshot.source_data_policy_cid);
        const responses = originals.map(snapshot => response(snapshot, 'public'));
        if (mixed === 'file') {
          const file = nativeFileModelEffectPolicy().modelRawDataPolicy;
          data[0] = file.source_data_policy_cids[0];
          responses[0] = file.source_response_policy_cids[0];
        } else if (mixed === 'http') {
          const view = modelSiteView();
          data[0] = view.source_data_policy_cid;
          responses[0] = response(view, view.data_classification);
        }
        if (selected) {
          const unused = selected === 'file' ? 1 : 0;
          data.splice(unused, 1);
          responses.splice(unused, 1);
        }
        return modelPublicationPolicy(data, responses);
      },
    };
    const duckdb = createRequire(join(root,
      'node_modules/@actql/local-node/package.json'))('@duckdb/node-api');
    const installed = await installTwoSourceFixtures({root: join(root,
      'composition-sources'), fixture, duckdb});
    await writeFile(join(root, 'composition-databases.json'),
      JSON.stringify(installed.databases));
    if (optionalCases.length > 0) {
      // Retain the pure JOIN's independently authored NULL, duplicate and
      // negative rows. Both members of each pair use these same databases.
      const paired = await loadTwoSourceFixtures(join(repository,
        'adapters/host-node/fixtures/two-source'));
      for (const name of ['left', 'right']) {
        paired.environments[name] = await publicFixtureEnvironment(
          paired.environments[name] as CompositionSourceEnvironment, hostBaseEnvironment.host_policy_profile);
      }
      const sources = await installTwoSourceFixtures({root: join(root,
        'optional-effect-sources'), fixture: paired, duckdb});
      await writeFile(join(root, 'optional-effect-databases.json'), JSON.stringify(sources.databases));
    }
    // Independent bad rows in separate databases: never alter the positive
    // capture or infer that a NULL id rejected by JOIN tests assertion custody.
    if (compositionCases.includes('infer-text')) {
      for (const [variant, rows] of Object.entries({
        duplicate: {left: [{id: 1, amount: 10}, {id: 1, amount: 10},
          {id: 2, amount: 20}], right: databaseRows.right},
        null: {left: databaseRows.left, right: [{id: 1, amount: null},
          {id: 2, amount: 200}, {id: 3, amount: 300}]},
      })) {
        const bad = await installTwoSourceFixtures({root: join(root,
          'composition-' + variant), fixture: {...fixture,
          rows: {...rows, equal_content: rows.left}}, duckdb});
        await writeFile(join(root, 'composition-' + variant + '-databases.json'),
          JSON.stringify(bad.databases));
      }
    }
  }

  await stagePackedQueryJournal({repository, destination: root});
  await writeFile(join(root, 'signed-source-journal.mjs'), `
import {observePackedQueryJournal} from './packed-query-journal.mjs';
export const journal = observePackedQueryJournal();
`);

  // Every step runs in a fresh process with only the installed tarballs.
  // The same public @actql/node connect() path handles submission, review,
  // recovery and the Named Result without a MoonBit toolchain.
  await writeFile(join(root, 'effect-run.mjs'), `
import assert from 'node:assert/strict';
import {createHash, createPrivateKey, generateKeyPairSync, sign} from 'node:crypto';
import {appendFileSync, readFileSync, writeFileSync, writeSync} from 'node:fs';
import {resolve} from 'node:path';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import {mock} from 'node:test';
import {observeTwoSourceProvider} from './two-source-public-query.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens} from './model-resource-cut.fixture.mjs';
import {createInferFailureObserver, effectBoundaryFailureData,
  effectCheckpointTerminalData, graphFailureUsage} from './packed-infer-preparation-diagnostic.mjs';
import {userInfo} from 'node:os';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connect} from '@actql/node';
import {getSubmissionAttempt, getSubmissionOutcome, signCheckpointAnswer} from '@actql/sdk';
import {compositionProgram, compositionText, twoSourceEffectProgram, siteApprovalProgram,
  compositionExpectations, siteApprovalExpectations} from
  './composed-infer-effect-input.mjs';
import {graphCompositionProgram, graphCompositionExpectations,
  graphCompositionRefusalProgram} from './graph-infer-effect-input.mjs';
import {modelEffectProgram, modelEffectRows} from './model-effect-program.mjs';
const composed = process.env.PACKED_COMPOSED_INFER === '1';
const twoSourceEffect = process.env.PACKED_TWO_SOURCE_EFFECT === '1';
const sourceReadApproval = process.env.PACKED_SOURCE_READ_APPROVAL === '1';
const chainedSource = process.env.PACKED_SOURCE_APPROVAL_CHAIN;
const reuseFirstSource = chainedSource === 'repeat';
const targetReadApproval = process.env.PACKED_TARGET_READ_APPROVAL === '1';
const targetReadCombined = process.env.PACKED_TARGET_READ_COMBINED === '1';
const expiredTargetRecovery = process.argv[2] === 'target-resume-expired';
const tamperedTargetRecovery = process.argv[2] === 'target-resume-tampered';
const expiredEffectRecovery = process.env.PACKED_EFFECT_PAST_DEADLINE === '1';
const recordEffectDeadline = process.env.PACKED_RECORD_EFFECT_DEADLINE === '1';
if (expiredTargetRecovery || expiredEffectRecovery) {
  const expiry = expiredTargetRecovery
    ? Number(readFileSync('target-approval-expiry', 'utf8'))
    : Date.parse(JSON.parse(readFileSync('effect-deadline.json', 'utf8')).expiresAt) + 100;
  assert.ok(Number.isSafeInteger(expiry));
  if (expiredTargetRecovery) assert.ok(expiry > Date.now());
  mock.timers.enable({apis: ['Date'], now: Math.max(Date.now(), expiry)});
}
const modelApproval = process.env.PACKED_MODEL_APPROVAL === '1';
const siteOnlyModelApproval = process.env.PACKED_MODEL_SITE_ONLY === '1';
const twoApprovals = process.env.PACKED_MODEL_APPROVAL_TWICE === '1';
const modelEntryUnknown = process.env.PACKED_MODEL_ENTRY_UNKNOWN === '1';
const terminalProgram = process.env.PACKED_MODEL_RESPONSE_TERMINAL;
const rateLimited = process.env.PACKED_MODEL_RATE_LIMIT === '1';
const settlementCapacity = process.env.PACKED_MODEL_APPROVAL_CAPACITY === '1';
const revokeSiteModelWrite = process.env.PACKED_MODEL_SITE_REVOKE_WRITE === '1';
let revokedAfterModelSlots;
const targetReadApprovalExpected = JSON.parse(readFileSync(
  'effect-target-read-approval.expected.json', 'utf8'));
const sourceReadApprovalExpected = JSON.parse(readFileSync(
  'two-source-read-approval.expected.json', 'utf8'));
const composedText = process.env.PACKED_COMPOSED_TEXT === '1';
const ordinaryInfer = process.env.PACKED_ORDINARY_INFER === '1';
const graphFamily = process.env.PACKED_GRAPH_ROWS || undefined;
const {classified:expectedClassified,classifiedColumns,updates,
  updateColumns} = graphFamily ? graphCompositionExpectations(graphFamily)
    : siteOnlyModelApproval ? siteApprovalExpectations : compositionExpectations;
const expectedUpdates = reuseFirstSource
  ? [{id: 2, left_amount: 20, right_amount: 20, risk: 'high',
      target_id: 'a00000000000002', next_name: 'review-required'}] : updates;
import {optionalEffectSubmission, optionalEffectExpectations} from './two-source-optional-effect.mjs';
const optionalKind = process.env.PACKED_OPTIONAL_EFFECT_KIND;
const optionalEnabled = process.env.PACKED_OPTIONAL_EFFECT_ENABLED === '1';
const step = process.argv[2];
const immediateSeed = step === 'immediate-seed-root';
let targetOperation = step;
const immediateAfterApproval = process.env.PACKED_IMMEDIATE_AFTER_APPROVAL === '1';
const immediateAfterModel = immediateAfterApproval && modelApproval;
const independentModelApproval = modelApproval && !immediateAfterModel;
const authorization = immediateSeed ? {} : JSON.parse(readFileSync(process.env.PACKED_EFFECT_AUTHORIZATION ??
  (process.env.PACKED_TARGET_READ_APPROVAL === '1'
    ? 'target-read-authorization.json' : 'authorization.json'), 'utf8'));
const foreignAdmissionActor = process.argv[2] === 'admission-foreign-actor';
const admissionReviewReader = ${JSON.stringify(admissionReviewReader)};
// The Host and credential Site must retain the same account configuration
// identity. The read-only case installs no Model, but removing an unused
// Model rule only here would invalidate the later Effect commit grant.
if (process.env.PACKED_CHECKPOINT_TTL_MS !== undefined) {
  authorization.checkpointTtlMs = Number(process.env.PACKED_CHECKPOINT_TTL_MS);
}
const denyEffect = process.env.PACKED_DENY_EFFECT === '1';
if ((independentModelApproval && step === 'model-resume') ||
    (immediateAfterModel && step === 'finish-immediate-after-approval') ||
    step === 'source-entered-reconcile') {
  mock.timers.enable({apis: ['Date'], now: Date.now()});
} else if ((independentModelApproval && step === 'answer') ||
    (modelApproval && (step === 'rce-resume' || (step === 'model-observe-unknown' && !terminalProgram)))) {
  const afterModelClaim = Number(readFileSync('model-resume-clock', 'utf8'));
  assert.ok(Number.isSafeInteger(afterModelClaim));
  mock.timers.enable({apis: ['Date'], now: Math.max(Date.now(), afterModelClaim)});
}
const resumeFailures = [];
const inferFailureObserver = createInferFailureObserver({emit:value=>console.error(JSON.stringify(value))});
let firstEffectFailure;
let physicalStarts = 0;
const measureEffectCapacity = process.argv[4] === 'measure-effect-capacity';
const effectCapacityObservations = [];
authorization.observe = (name, detail) => {
  // The packed command uploader retains stderr, not arbitrary scratch files.
  // Keep the same bounded Model DATA projection as the standalone consumer;
  // no Error, Run reference, input or current/acceptance decision is exported.
  inferFailureObserver(name,detail);
  if (name === 'physical_start_reserved') physicalStarts++;
  if (measureEffectCapacity && name === 'dispatch_cleanup_completed' &&
      effectCapacityObservations.length < 2) {
    effectCapacityObservations.push({
      ref: detail.ref, retainedCapacity: detail.resourceUsage.peakRetentionBytes,
    });
  }
  if (composed && name === 'physical_start_reserved') {
    appendFileSync('composition-custody.jsonl', JSON.stringify({name}) + '\\n');
  }
  if (name === 'effect_resume_failed' || name === 'source_resume_failed') {
    resumeFailures.push({name, code: detail.code, detail: detail.detail, cause: detail.cause});
    if (resumeFailures.length > 16) resumeFailures.shift();
  }
  if (name === 'effect_start_failed' || name === 'effect_settlement_failed' ||
      name === 'effect_resume_failed' || name === 'source_resume_failed') {
    if (firstEffectFailure === undefined) {
      firstEffectFailure = effectBoundaryFailureData(name, detail);
      console.error(JSON.stringify(firstEffectFailure));
    }
  }
  if (name === 'effect_start_failed' || name === 'effect_settlement_failed') {
    appendFileSync('composition-custody.jsonl', JSON.stringify({name, ...detail}) + '\\n');
  }
  if (name === 'model_resume_failed' || name === 'model_recovery_failed') {
    // Cold Model failures have their own existing Host events. Retain only
    // their bounded code label, never the original Run/scope or Error object.
    const code = Object.getOwnPropertyDescriptor(detail ?? {}, 'code')?.value;
    const failure = {name};
    if (typeof code === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,95}$/.test(code)) failure.code = code;
    resumeFailures.push(failure);
    if (resumeFailures.length > 16) resumeFailures.shift();
  }

};
const installedEffect = process.env.PACKED_ADOPTED_EFFECT === '1';
const adoptedSourceEffect = process.env.PACKED_ADOPTED_SOURCE_EFFECT === '1';
const adoptedSourceOnly = process.env.PACKED_ADOPTED_SOURCE_ONLY === '1';
const adoptedSource = adoptedSourceEffect || adoptedSourceOnly;
const adoptedDuckDb = process.env.PACKED_ADOPTED_DUCKDB === '1';
const installation = immediateSeed ? {directory: process.env.ACTQL_LOCAL_STATE_DIR}
  : installedEffect || adoptedSource ? {
  directory: process.env.ACTQL_LOCAL_STATE_DIR,
  ...(adoptedSourceOnly ? {} : {resolveEffectSecret: async () => ${JSON.stringify(token)}}),
  authorization: {observe: authorization.observe},
} : {directory: process.env.ACTQL_LOCAL_STATE_DIR};
let sourceObservation;
let compositionDatabases;
if (composed) {
  // A Site-only adoption has no database originals. Keep the scan observer
  // armed with no allowed databases; the parent counts the actual Site GET.
  if (siteOnlyModelApproval) assert.equal(adoptedDuckDb, false);
  compositionDatabases = siteOnlyModelApproval ? {} : JSON.parse(readFileSync(
    process.env.PACKED_COMPOSITION_DATABASES ?? 'composition-databases.json', 'utf8'));
  sourceObservation = observeTwoSourceProvider(createRequire(
    new URL('./node_modules/@actql/local-node/package.json', import.meta.url))(
      '@duckdb/node-api'), compositionDatabases);
  assert.equal(installedEffect, true, 'Composition requires an explicitly adopted Project');
  assert.equal(process.env.ACTQL_LOCAL_SOURCE_PROFILE, undefined);
}
let remoteHost;
let remoteServer;
let denyEffectAfterConnect;
let denyChainedSource;
function revokeChainedAccount(account, entryId) {
  const original = JSON.parse(account.toString('utf8'));
  const rule = original.entries.find(entry => entry.entry_id === entryId);
  assert.equal(rule?.outcome, 'delegate');
  rule.outcome = 'deny';
  return Buffer.from(JSON.stringify(original));
}
let deniedAccountReads = 0;
const immediateStep = immediateSeed || step === 'immediate-submit' || step === 'immediate-reopen';
const assertCombinedJournal = targetReadCombined || immediateAfterApproval || immediateStep
  ? observeLegacyModelDatabaseOpens(resolve(installation.directory, 'state', 'client.sqlite3')) : undefined;
const adoptedEffectOriginal = installedEffect || adoptedSourceEffect
  ? await import(${JSON.stringify(new URL('./fixtures/packed-effect-composition-original.mjs', import.meta.url).href)})
  : undefined;
const compositionOriginal = installedEffect && !targetReadApproval && !composed ? adoptedEffectOriginal : undefined;
if (compositionOriginal && (step === 'submit' || step === 'resume')) {
  const ref = step === 'resume' ? JSON.parse(readFileSync('effect-ref.json', 'utf8')) : undefined;
  compositionOriginal.observePackedCompositionCommit(installation.directory, (stage, proof) => {
    writeFileSync('effect-composition-' + stage + '-commit.json', JSON.stringify(proof), {flag: 'wx'});
  }, ref);
}
let connection = {mode: 'local', owner: 'local',
  durability: 'durable', installation};
if (process.env.PACKED_RCE_TRANSPORT === 'https') {
  let remoteInstallation = installation;
  if (installedEffect || adoptedSource) {
    const configuration = resolve(installation.directory, 'source');
    const config = JSON.parse(readFileSync(resolve(configuration, 'config.json'), 'utf8'));
    const {principal, connection} = config.native.local;
    const account = readFileSync(resolve(configuration, config.account_config));
    let currentSourceAccount = account;
    if (chainedSource === 'revoke' || chainedSource === 'distinct') {
      denyChainedSource = (entryId, missing = false) => {
        currentSourceAccount = missing ? undefined : revokeChainedAccount(account, entryId);
        return () => { currentSourceAccount = account; };
      };
    }
    remoteInstallation = {...installation, authorization: {principal, connection,
      realization: adoptedSource ? 'salesforce-acquired'
        : adoptedDuckDb ? 'duckdb-acquired' : 'source-free-values',
      currentAccount: subject => subject === principal ||
        ((targetReadCombined || foreignAdmissionActor) && subject === admissionReviewReader &&
          config.native.local.effect_review_readers?.includes(subject)) ? currentSourceAccount : undefined,
      observe: authorization.observe}};
    if (revokeSiteModelWrite) {
      assert(siteOnlyModelApproval);
      const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
      const revoked = JSON.parse(account.toString('utf8'));
      const rule = revoked.entries.find(entry => entry.entry_id === 'effect-commit');
      assert.equal(rule?.outcome, immediateAfterModel ? 'allow' : 'delegate');
      rule.outcome = 'deny';
      const revokedAccount = Buffer.from(JSON.stringify(revoked));
      const current = remoteInstallation.authorization;
      const originalAccount = current.currentAccount;
      current.currentAccount = subject => {
        if (subject !== principal) return originalAccount(subject);
        if (revokedAfterModelSlots === undefined) {
          // Only committed settlements of the original Run change this fixture's Account.
          const journal = new DatabaseSync(resolve(installation.directory, 'state', 'client.sqlite3'),
            {readOnly: true});
          try {
            const slots = journal.prepare(
              "SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_model_call_settlements'")
              .all().map(row => JSON.parse(row.wire))
              .filter(row => row.run_definition_cid === ref.runDefinitionCid)
              .map(row => row.slot).sort((left, right) => left - right);
            if (slots.length === 2 && slots[0] === 0 && slots[1] === 1) revokedAfterModelSlots = slots;
          } finally {journal.close();}
        }
        return revokedAfterModelSlots === undefined ? originalAccount(subject) : revokedAccount;
      };
    }
    if (composed && denyEffect) {
      const current = remoteInstallation.authorization;
      const observeAccount = current.currentAccount;
      let currentAccount = account;
      current.currentAccount = subject => {
        if (subject !== principal) return observeAccount(subject);
        if (currentAccount !== account) deniedAccountReads++;
        return currentAccount;
      };
      denyEffectAfterConnect = () => {
        const original = JSON.parse(account.toString('utf8'));
        const commit = original.entries.find(entry => entry.entry_id === 'effect-commit');
        assert.equal(commit?.outcome, 'delegate');
        commit.outcome = 'deny';
        currentAccount = Buffer.from(JSON.stringify(original));
      };
    }
  }
  remoteHost = await openInstalledRemoteHttpHost({...remoteInstallation,
    authenticate: header => header === 'Bearer fixture-token'
      ? userInfo().username : header === 'Bearer admission-review-token'
      ? admissionReviewReader : undefined});
  remoteServer = createServer({key: readFileSync('org.key'),
    cert: readFileSync('org.crt')}, remoteHost.handler);
  // The Host and Client share this fixture's event loop. Synchronous Common
  // work can outlive an idle keep-alive socket; do not let its expiry race
  // the next original request. Close after each response, without retries or
  // changing any request, operation, timeout, or product limit.
  remoteServer.maxRequestsPerSocket = 1;
  await new Promise(resolve => remoteServer.listen(0, '127.0.0.1', resolve));
  connection = {mode: 'remote', durability: 'durable',
    endpoint: 'https://127.0.0.1:' + remoteServer.address().port + '/',
    token: foreignAdmissionActor ? 'admission-review-token' : 'fixture-token'};
}
const client = await connect(connection);
if (chainedSource === 'revoke' && denyChainedSource === undefined) {
  const configuration = resolve(installation.directory, 'source');
  const config = JSON.parse(readFileSync(resolve(configuration, 'config.json'), 'utf8'));
  const accountFile = resolve(configuration, config.account_config);
  const account = readFileSync(accountFile);
  denyChainedSource = entryId => {
    writeFileSync(accountFile, revokeChainedAccount(account, entryId));
    return () => writeFileSync(accountFile, account);
  };
}
denyEffectAfterConnect?.();
const signedSourceJournal = process.env.PACKED_SIGNED_SOURCE_JOURNAL === '1'
  ? (await import('./signed-source-journal.mjs')).journal : undefined;
function recordSignedSource() {
  if (signedSourceJournal === undefined) return;
  writeFileSync('signed-source-observation.json', JSON.stringify({
    work: signedSourceJournal.counts(installation.directory),
    databases: signedSourceJournal.databaseFiles(installation.directory),
    ...(foreignAdmissionActor ? {writes: signedSourceJournal.writeCount(installation.directory)} : {}),
  }));
}
function assertModelStoreCapacityState(state) {
  assert.equal(state.status, 'failed');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_UNPUBLISHED_RUN',
    message: 'Result publication exceeded the Store capacity.'});
}
async function waitForCapacityThenReadStatus(execution, expectedCode) {
  const signal = AbortSignal.timeout(observationPolls * observationIntervalMs);
  const failed = await execution.wait({until: 'terminal', signal});
  assert.equal(failed.status, 'failed');
  assert.equal(failed.terminal_error?.code, expectedCode);
  assert.equal(failed.control?.physical_stop, 'confirmed');
  const observed = await execution.status({signal});
  assert.equal(observed.run_id, failed.run_id);
  assert.equal(observed.revision, failed.revision);
  assert.equal(observed.status, failed.status);
  assert.deepEqual(observed.control, failed.control);
  assert.deepEqual(observed.terminal_error, failed.terminal_error);
  return observed;
}
function recordRestartBoundary(boundary, ref) {
  appendFileSync('restart-boundaries.jsonl', JSON.stringify({boundary, ref, pid: process.pid,
    transport: process.env.PACKED_RCE_TRANSPORT}) + '\\n');
  if (sourceObservation) appendFileSync('source-calls.jsonl', JSON.stringify(
    sourceObservation.snapshot()) + '\\n');
}
function readSavedApprovalRun(journal, ref) {
  const rows = journal.prepare("SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'client_runs' AND " +
    "json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?")
    .all(ref.runDefinitionCid);
  assert.equal(rows.length, 1);
  return JSON.parse(rows[0].body);
}
function sourceApprovalJournal(ref) {
  const {stateDirectory, journalDatabaseFile} = ${JSON.stringify(localSqliteFormat.storeLocation)};
  const journal = new DatabaseSync(resolve(installation.directory, stateDirectory, journalDatabaseFile),
    {readOnly: true});
  try {
    const retained = readSavedApprovalRun(journal, ref);
    const saved = JSON.parse(retained.checkpoint);
    return {definition: JSON.parse(retained.run_definition), saved,
      checkpoint: JSON.parse(saved.checkpoint), state: JSON.parse(saved.state),
      claim: JSON.parse(saved.resume_intent ?? 'null')};
  } finally {journal.close();}
}
function sourceApprovalRecoveryEvidence(ref, state) {
  const observed = {runId: state?.run_id, status: state?.status,
    reason: state?.terminal_error?.code ?? state?.next_action?.kind,
    physicalStop: state?.control?.physical_stop ?? 'unobserved', revision: state?.revision};
  try {
    const {definition, saved, checkpoint, state: savedState, claim} = sourceApprovalJournal(ref);
    return {...observed, savedRunId: definition.run_id, savedStatus: savedState.status,
      checkpointCid: checkpoint.checkpoint_cid, signed: typeof saved.verified_wire === 'string',
      claimState: claim?.state, claimGeneration: claim?.generation,
      enteredGeneration: claim?.source_read_entered_generation,
      sourceReadSessions: sourceObservation?.snapshot().sourceReadSessions};
  } catch {
    return {...observed, journal: 'unavailable'};
  }
}
function originalSourceApproval(ref, checkpoint) {
  const original = sourceApprovalJournal(ref);
  assert.equal(original.definition.run_id, checkpoint.subject.runId);
  assert.equal(original.checkpoint.checkpoint_cid, checkpoint.checkpointCid);
  assert.equal(typeof original.saved.verified_wire, 'string');
  assert.equal(typeof original.saved.resolution_cid, 'string');
  return original;
}
async function assertChainedAnswerRevoked(ref, checkpoint, signed, entryId, unavailable = false) {
  const before = sourceApprovalJournal(ref);
  const sessions = sourceObservation?.snapshot().sourceReadSessions;
  assert.equal(before.checkpoint.checkpoint_cid, checkpoint.checkpointCid);
  assert.notEqual(typeof before.saved.verified_wire, 'string');
  assert.equal(before.claim, null);
  for (const missing of unavailable ? [false, true] : [false]) {
    const restore = denyChainedSource(entryId, missing);
    try {
      const reply = await client.resolveCheckpoints([signed]).catch(error => {
        assert.equal(error.code, 'CheckpointAnswerDenied');
        return undefined;
      });
      if (reply !== undefined) assert.deepEqual(reply.results.map(item => item.status), ['invalid']);
    } finally {restore();}
    assert.deepEqual(sourceApprovalJournal(ref), before);
    assert.deepEqual(sourceObservation?.snapshot().sourceReadSessions, sessions);
  }
  assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
}
async function reconcileSourceApproval(execution, checkpoint) {
  const original = originalSourceApproval(execution.ref, checkpoint);
  assert.equal(original.state.status, 'resuming');
  assert.equal(original.claim.state, 'pending');
  assert.equal(original.claim.source_read_entered_generation, undefined);
  const observed = await execution.status();
  assert.equal(observed.run_id, checkpoint.subject.runId);
  assert.equal(observed.status, 'resuming');
  assert.deepEqual(originalSourceApproval(execution.ref, checkpoint), original);
  const recovered = await execution.reconcile();
  assert.equal(recovered.run_id, checkpoint.subject.runId);
}
async function prepareModelApprovalReconciliation(execution) {
  const ref = execution.ref;
  const modelCheckpoint = JSON.parse(readFileSync('model-approval-checkpoint.json', 'utf8'));
  const answer = JSON.parse(readFileSync('model-approval-answer.json', 'utf8'));
  const journal = new DatabaseSync(resolve(installation.directory, 'state', 'client.sqlite3'),
    {readOnly: true});
  let leaseExpiry;
  try {
    const retained = readSavedApprovalRun(journal, ref);
    const original = JSON.parse(retained.checkpoint);
    const claim = JSON.parse(original.resume_intent);
    assert.equal(JSON.parse(retained.run_definition).run_id, modelCheckpoint.subject.runId);
    assert.equal(original.resolution_cid, answer.resolutionCid);
    assert.equal(claim.state, 'claimed');
    leaseExpiry = Number(claim.lease_expires_ms);
  } finally {journal.close();}
  assert.ok(Number.isSafeInteger(leaseExpiry) && leaseExpiry > Date.now());
  const recoveryClock = leaseExpiry + 1;
  assert.ok(recoveryClock < Date.parse(modelCheckpoint.expiresAt));
  targetOperation = 'resolve-duplicate';
  const acknowledged = await client.resolveCheckpoints(answer.signed);
  assert.deepEqual(acknowledged.results.map(item => [item.status, item.resolutionCid]),
    [['duplicate', answer.resolutionCid]]);
  targetOperation = 'status-live-lease';
  const pending = await execution.status();
  targetOperation = 'reconcile-live-lease';
  const busy = await execution.reconcile();
  assert.equal(pending.run_id, modelCheckpoint.subject.runId);
  assert.equal(busy.run_id, pending.run_id);
  assert.equal(busy.status, 'resuming');
  assert.equal(busy.revision, pending.revision);
  assert.ok(Date.now() < leaseExpiry);
  // The answer process already acquired this lease before it exited. Let
  // the separate process reconcile after that lease, under the same grant.
  mock.timers.setTime(recoveryClock);
  writeFileSync('model-resume-clock', String(recoveryClock));
  return {modelCheckpoint, answer};
}
async function reconcileModelApproval(execution) {
  const approved = await prepareModelApprovalReconciliation(execution);
  targetOperation = 'reconcile-after-lease';
  const resumed = await execution.reconcile();
  assert.equal(resumed.run_id, approved.modelCheckpoint.subject.runId);
  return approved;
}
async function observeModelEntryState(execution, ref) {
  targetOperation = 'status-confirm-terminal';
  const state = await execution.status();
  if (settlementCapacity) assertModelStoreCapacityState(state);
  if (rateLimited) assert.equal(state.terminal_error?.code, 'ACTQL_E_MODEL_RATE_LIMIT');
  targetOperation = 'checkpoints-terminal';
  assert.deepEqual((await client.checkpoints()).items, []);
  console.log(JSON.stringify({ref, runId: state.run_id, revision: state.revision, status: state.status,
    physicalStop: state.control?.physical_stop, resultAvailable: state.result_available, pid: process.pid}));
}
async function terminate(boundary, ref) {
  if ((composed && boundary === 'capture-waiting') ||
      (immediateAfterModel && boundary === 'model-waiting')) {
    const original = await client.attach(ref);
    const stopped = await waitFor(async () => {
      const state = await original.status();
      return state.control?.physical_stop === 'confirmed' ? state : undefined;
    });
    assert.equal(stopped.status, 'waiting_checkpoint');
    if (immediateAfterModel) {
      writeFileSync('immediate-model-waiting.json', JSON.stringify({
        pid: process.pid, runId: stopped.run_id, ref,
      }));
    }
  }
  recordRestartBoundary(boundary, ref);
  // Stop the dedicated Host and its execution process without finally or
  // graceful close. The following process must use only durable custody.
  if (immediateAfterApproval) assertCombinedJournal();
  process.stdout.write(boundary.endsWith('-committed') ? 'approved\\n' : 'held\\n',
    () => process.exit(77));
  return new Promise(() => {});
}
async function recordSourceReadCheckpoint(checkpoint, ref, index) {
  assert.equal(checkpoint.kind, 'read_access');
  assert.equal(checkpoint.phase, 'preflight');
  assert.equal(checkpoint.subject.kind, 'run_unit');
  assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
  assert.equal(checkpoint.requiredArtifact.type, 'read_scope');
  const projection = JSON.parse(new TextDecoder().decode((await client.reviewCheckpoint(checkpoint)).bytes));
  const occurrence = projection.scope.occurrence;
  assert.deepEqual([occurrence.stage, occurrence.input, occurrence.task], [index, 0, index]);
  const side = reuseFirstSource || index === 0 ? 'left' : 'right';
  assert.equal(occurrence.checkedSource.sourceRef,
    side === 'left' ? 'connector://crm/main/r#v' : 'connector://crm/right/r#v');
  assert.equal(typeof compositionDatabases?.[side], 'string');
  assert.deepEqual(occurrence.readTuple, {connection: 'local-database',
    resource: compositionDatabases[side], operation: 'read'});
  writeFileSync('source-checkpoint.json', JSON.stringify(checkpoint));
  if (chainedSource === 'entered' && index === 0) {
    writeFileSync('first-source-checkpoint.json', JSON.stringify(checkpoint));
  }
}
const observationPolls = 400;
const observationIntervalMs = 50;
const pause = () => new Promise(resolve => setTimeout(resolve, observationIntervalMs));
async function waitFor(check, onTimeout) {
  for (let attempt = 0; attempt < observationPolls; attempt++) {
    const value = await check();
    if (value) return value;
    await pause();
  }
  const evidence = onTimeout?.();
  throw new Error('PackedEffectTimeout: ' + JSON.stringify(
    evidence === undefined ? resumeFailures : {resumeFailures, evidence}));
}
async function printImmediateTargetRefusal(submissionRef, expected) {
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'not_accepted');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  assert.equal(lookup.problem.code, 'ClientProgramRejected');
  assert.equal(lookup.problem.classification, 'operation_failed');
  if (expected !== undefined) {
    assert.deepEqual(lookup.problem, expected.problem);
    assert.equal(lookup.intentCid, expected.intentCid);
  }
  const journal = new DatabaseSync(resolve(installation.directory, 'state', 'client.sqlite3'),
    {readOnly: true});
  try {
    const counts = journal.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace IN " +
      "('client_runs','client_effect_custody','client_effect_ledger_entries','client_effect_row_receipt','public_index')").get();
    assert.equal(counts.count, 0);
  } finally {journal.close();}
  console.log(JSON.stringify({pid: process.pid, status: lookup.kind, error: lookup.problem.code,
    intentCid: lookup.intentCid, resultAvailable: false}));
}
async function printImmediateEffectOutcome(execution, waitForEnd = false) {
  const state = waitForEnd ? await waitFor(async () => {
    const current = await execution.status();
    return ['succeeded', 'failed', 'needs_reconciliation', 'waiting_checkpoint',
      'cancelled'].includes(current.status) ? current : undefined;
  }) : await execution.status();
  console.log(JSON.stringify({
    runId: state.run_id,
    pid: process.pid,
    status: state.status,
    error: state.terminal_error?.code,
    nextAction: state.next_action,
    physicalStop: state.control?.physical_stop,
    resultAvailable: state.result_available,
    rows: state.status === 'succeeded' ? await execution.result('answer').all() : undefined,
    checkpoints: state.status === 'succeeded' && authorization.reviewReaders !== undefined
      ? (await client.checkpoints()).items.length : undefined,
  }));
}
async function effectCapacityObservation(ref) {
  if (!measureEffectCapacity) return {};
  await waitFor(() => effectCapacityObservations.length === 0 ? undefined : true);
  assert.equal(effectCapacityObservations.length, 1);
  const [observed] = effectCapacityObservations;
  assert.deepEqual(observed.ref, ref);
  assert.equal(typeof observed.retainedCapacity, 'string');
  assert.ok(Number.isSafeInteger(Number(observed.retainedCapacity)));
  assert.ok(Number(observed.retainedCapacity) > 1);
  return {retainedCapacity: Number(observed.retainedCapacity)};
}
async function printEffectCapacityPreview(execution, expected) {
  assert.ok(expected === 'waiting_checkpoint' || expected === 'failed');
  const state = await waitFor(async () => {
    const status = await execution.status();
    return status.status === 'waiting_checkpoint' ||
      effectCheckpointTerminalData(status) !== undefined ? status : undefined;
  });
  assert.equal(state.status, expected, JSON.stringify({
    status: state.status, revision: state.revision, physicalStop: state.control?.physical_stop,
    terminalCode: state.terminal_error?.code, firstEffectFailure,
  }));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.equal(state.terminal_error?.code, expected === 'failed' ? 'ACTQL_E_EXECUTION_LIMIT' : undefined);
  const {items} = await client.checkpoints();
  assert.deepEqual(items.map(item => item.kind), expected === 'failed' ? [] : ['effect_set']);
  if (expected === 'waiting_checkpoint') assert.equal(items[0].subject.runId, state.run_id);
  console.log(JSON.stringify({ref: execution.ref, pid: process.pid, id: state.run_id,
    status: state.status, revision: state.revision, error: state.terminal_error?.code,
    physicalStop: state.control.physical_stop, physicalStarts,
    ...await effectCapacityObservation(execution.ref)}));
}
try {
  if (step === 'target-seed-root') {
    assert.ok(targetReadApproval);
    assert.equal(process.env.ACTQL_LOCAL_SOURCE_PROFILE, undefined);
    assert.equal(process.env.ACTQL_LOCAL_EFFECT_PROFILE, undefined);
    console.log('combined-root-ready');
  } else if (immediateSeed) {
    assert.equal(connection.mode, 'local');
    assert.deepEqual(installation, {directory: process.env.ACTQL_LOCAL_STATE_DIR});
    console.log('combined-root-ready');
  } else if (step === 'submit' || step === 'immediate-submit' || step === 'commit-refusal-submit' ||
      step === 'application-capacity-submit') {
    const denied = step === 'commit-refusal-submit';
    const immediate = step === 'immediate-submit';
    const generation = JSON.parse(readFileSync(process.env.PACKED_EFFECT_PUBLICATION ??
      'effect-publication.json', 'utf8'));
    // The immediate comparison updates two rows of one Resource.
    const mappings = immediate ? generation.mappings.filter(entry =>
      entry.write.resource === 'Test_Record__c') : generation.mappings;
    assert.ok(!immediate || mappings.length === 1);
    const effects = Object.fromEntries(mappings.map(
      (entry, index) => ['save_' + index, {update: {
        target: 'connector://crm-main/' + entry.write.resource,
        mapping: entry.mapping_ref, from: {result: 'rows'}, id: 'id',
        set: {Name: {field: 'id'}}}}]));
    const program = {version: 'actql/0.1', id: 'packed-effect', stages: [{
      id: 'source', inputs: {},
      steps: [{values: {schema: {id: {type: 'string', nullable: false}},
        rows: step === 'application-capacity-submit' ? [{id: 'a00000000000001'}]
          : ${JSON.stringify(immediateTargetIds)}.map(id => ({id}))},
        as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id']}},
      effects,
    }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
    const submissionRef = client.newSubmission({nonce:
      targetReadApproval && process.argv[3] === 'after-target-rejection'
        ? 'packed-effect-after-target-rejection' : 'packed-effect-1'});
    writeFileSync('effect-submission.json', JSON.stringify(submissionRef));
    const submit = () => client.run(JSON.stringify(program), {format: 'json', submissionRef});
    if (immediate && process.argv[3] === 'target-denied') {
      let refusal;
      await assert.rejects(submit(), error => {
        assert.equal(error.code, 'SubmissionNotAccepted');
        refusal = getSubmissionOutcome(error);
        assert.equal(refusal?.kind, 'not_accepted');
        return true;
      });
      await printImmediateTargetRefusal(submissionRef, refusal);
    } else {
      const execution = await submit();
      if (immediate) {
        writeFileSync('effect-ref.json', JSON.stringify(execution.ref));
        await printImmediateEffectOutcome(execution, true);
      } else if (denied) {
        writeFileSync('effect-ref.json', JSON.stringify(execution.ref));
        const state = await execution.wait();
        console.log(JSON.stringify({id: state.run_id, ref: execution.ref, pid: process.pid, status: state.status,
          error: state.terminal_error?.code}));
      } else if (step === 'application-capacity-submit') {
        writeFileSync('effect-ref.json', JSON.stringify(execution.ref));
        await printEffectCapacityPreview(execution, process.argv[3]);
      } else {
        await waitFor(async () => {
          const status = await execution.status();
          const terminal = effectCheckpointTerminalData(status);
          if (terminal !== undefined) {
            const report = {...terminal, firstEffectFailure};
            const failure = new Error('PackedEffectFailed: ' + JSON.stringify(report));
            try {console.error('packed Effect capture terminal ' + JSON.stringify(report));} catch {}
            throw failure;
          }
          return status.status === 'waiting_checkpoint';
        });
        writeFileSync('effect-ref.json', JSON.stringify(execution.ref));
        console.log('held');
      }
    }
  } else if (step === 'immediate-reopen') {
    if (process.argv[3] === 'target-denied') {
      const submissionRef = JSON.parse(readFileSync('effect-submission.json', 'utf8'));
      await printImmediateTargetRefusal(submissionRef);
    } else {
      const execution = await client.attach(JSON.parse(readFileSync('effect-ref.json', 'utf8')));
      if (process.argv[3] === 'reconcile') {
        assert.equal((await execution.reconcile()).status, 'needs_reconciliation');
      }
      await printImmediateEffectOutcome(execution);
    }
  } else if (step === 'commit-refusal-reopen' || step === 'target-changed-resume') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    if (step === 'target-changed-resume') await execution.reconcile();
    const state = await execution.status();
    if (targetReadApproval) {
      assert.equal(state.status, 'failed');
      assert.equal(state.control.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      assert.equal(state.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
    }
    console.log(JSON.stringify({id: state.run_id, ref: execution.ref, pid: process.pid, status: state.status,
      error: state.terminal_error?.code}));
  } else if (step === 'target-source-read') {
    const program = readFileSync('source-program.json', 'utf8');
    const execution = await client.run(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'published-source-before-effect'})});
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('records').all(), [
      {External_Key__c: 'key-1', Name: 'record-1'},
      {External_Key__c: 'key-3', Name: 'record-3'},
    ]);
    console.log('source-read');
  } else if (expiredTargetRecovery || tamperedTargetRecovery) {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const execution = await client.attach(ref);
    const before = await execution.status();
    assert.equal(before.status, 'resuming');
    if (tamperedTargetRecovery) {
      await assert.rejects(execution.reconcile(), {code: 'RunStateObservationUnavailable'});
      const after = await execution.status();
      assert.equal(after.run_id, before.run_id);
      assert.equal(after.revision, before.revision);
      assert.equal(after.status, before.status);
      assert.equal(after.result_available, false);
      assert.deepEqual(after.control, before.control);
    }
    assert.deepEqual((await client.checkpoints()).items, []);
    console.log(expiredTargetRecovery ? 'expired-approval-refused' : 'changed-continuation-refused');
  } else if (step === 'target-reject' || step === 'target-rejected-replay') {
    assert.ok(targetReadApproval && targetReadCombined);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const execution = await client.attach(ref);
    const {items} = await client.checkpoints();
    assert.equal(items.length, 1);
    const [checkpoint] = items;
    assert.equal(checkpoint.kind, 'read_access');
    assert.equal(checkpoint.subject.kind, 'run_unit');
    assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
    if (step === 'target-reject') {
      const signer = adoptedEffectOriginal.packedCompositionSigner(installation.directory,
        userInfo().username, ref.authorityScopeCid);
      const {signCheckpointAnswer} = await import('@actql/node');
      const signed = [await signCheckpointAnswer(checkpoint, 'rejected', signer)];
      const answer = await client.resolveCheckpoints(signed);
      assert.deepEqual(answer.results.map(item => item.status), ['committed']);
      const stopped = await waitFor(async () => {
        const status = await execution.status();
        return status.status === 'cancelled' && status.control?.physical_stop === 'confirmed'
          ? status : undefined;
      });
      assert.equal(stopped.result_available, false);
      assert.deepEqual((await client.checkpoints()).items, []);
      writeFileSync('target-rejection-original.json', JSON.stringify({ref, signed,
        runId: stopped.run_id, revision: stopped.revision, pid: process.pid}));
      console.log('target-rejection-committed');
    } else {
      const original = JSON.parse(readFileSync('target-rejection-original.json', 'utf8'));
      assert.notEqual(process.pid, original.pid);
      assert.notDeepEqual(ref, original.ref);
      assert.notEqual(checkpoint.checkpointCid, original.signed[0].checkpointCid);
      const current = await execution.status();
      assert.equal(current.status, 'waiting_checkpoint');
      assert.notEqual(current.run_id, original.runId);
      const replay = await client.resolveCheckpoints(original.signed);
      assert.deepEqual(replay.results.map(item => [item.checkpointCid, item.status]),
        [[original.signed[0].checkpointCid, 'duplicate']]);
      const rejected = await (await client.attach(original.ref)).status();
      assert.equal(rejected.run_id, original.runId);
      assert.equal(rejected.revision, original.revision);
      assert.equal(rejected.status, 'cancelled');
      assert.equal(rejected.control?.physical_stop, 'confirmed');
      assert.equal(rejected.result_available, false);
      const waiting = await execution.status();
      assert.equal(waiting.run_id, current.run_id);
      assert.equal(waiting.revision, current.revision);
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
      console.log('target-rejection-not-carried');
    }
  } else if (step === 'target-capacity-answer' || step === 'target-capacity-reopen') {
    assert.ok(targetReadApproval && targetReadCombined);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    let state;
    if (step === 'target-capacity-answer') {
      const {items: [checkpoint]} = await client.checkpoints();
      assert.equal(checkpoint.kind, 'read_access');
      assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
      const signer = adoptedEffectOriginal.packedCompositionSigner(installation.directory,
        userInfo().username, ref.authorityScopeCid);
      const acknowledged = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
      assert.deepEqual(acknowledged.results.map(item => [item.checkpointCid, item.status]),
        [[checkpoint.checkpointCid, 'committed']]);
      assert.equal(typeof acknowledged.results[0].resolutionCid, 'string');
      writeFileSync('target-capacity-approval.json', JSON.stringify({
        resolutionCid: acknowledged.results[0].resolutionCid, checkpointCid: checkpoint.checkpointCid,
      }));
      state = await waitForCapacityThenReadStatus(execution, 'ACTQL_E_UNPUBLISHED_RUN');
      assert.equal(state.run_id, checkpoint.subject.runId);
    } else {
      state = await execution.status();
    }
    assert.equal(state.status, 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_UNPUBLISHED_RUN',
      message: 'Saving the Effect review exceeded the Store capacity.'});
    assert.equal(state.result_available, false);
    assert.deepEqual((await client.checkpoints()).items, []);
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({ref, runId: state.run_id, revision: state.revision,
      control: state.control, terminalError: state.terminal_error, pid: process.pid}));
  } else if (step === 'target-answer' || step === 'target-resume') {
    assert.ok(targetReadApproval);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const submissionRef = JSON.parse(readFileSync('effect-submission.json', 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    const execution = await client.attach(ref);
    if (step === 'target-resume' && process.argv[3] === '2') await execution.reconcile();
    await waitFor(async () => {
      const state = await execution.status();
      if (['failed', 'cancelled', 'needs_reconciliation'].includes(state.status)) {
        throw new Error('PackedTargetReadApprovalFailed: ' + JSON.stringify(state));
      }
      return state.status === 'waiting_checkpoint';
    });
    const [checkpoint] = (await client.checkpoints()).items;
    const index = Number(process.argv[3]);
    assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
    assert.equal(checkpoint.subject.kind, 'run_unit');
    assert.equal(checkpoint.kind, index < 2 ? 'read_access' : 'effect_set');
    if (index < 2) {
      assert.equal(checkpoint.requiredArtifact.type, 'read_scope');
      assert.ok(checkpoint.checkpointId.endsWith('-target-' + index));
      if (targetReadCombined) {
        const review = await client.reviewCheckpoint(checkpoint);
        assert.equal('sha256:' + createHash('sha256').update(review.bytes).digest('hex'), checkpoint.reviewProjectionCid);
      }
    }
    if (step === 'target-answer') {
      assert.ok(index < 2);
      const verifyReviewReader = targetReadCombined && index === 0 && connection.mode === 'remote';
      const signer = adoptedEffectOriginal.packedCompositionSigner(installation.directory,
        userInfo().username, ref.authorityScopeCid);
      if (targetReadCombined && index === 0) {
        const foreign = JSON.parse(readFileSync('ordinary-effect-answer.json', 'utf8'));
        assert.deepEqual((await client.resolveCheckpoints(foreign)).results.map(item => item.status), ['invalid']);
        const wrongActor = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
          signer: {...signer, reviewerId: 'foreign-reviewer'}});
        assert.deepEqual(wrongActor.results.map(item => item.status), ['invalid']);
        const wrongScope = {...checkpoint, requiredArtifact: {...checkpoint.requiredArtifact,
          cid: 'sha256:' + 'f'.repeat(64)}};
        const scoped = await client.resolveCheckpoints([{checkpoint: wrongScope, decision: 'approved'}], {signer});
        assert.deepEqual(scoped.results.map(item => item.status), ['invalid']);
        const foreignKey = generateKeyPairSync('ed25519').privateKey;
        const untrusted = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
          signer: {...signer, sign: bytes => sign(null, bytes, foreignKey)}});
        assert.deepEqual(untrusted.results.map(item => item.status), ['invalid']);
        assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
      }
      const {signCheckpointAnswer} = await import('@actql/node');
      const signed = [await signCheckpointAnswer(checkpoint, 'approved', signer)];
      if (verifyReviewReader) {
        const reader = await connect({...connection, token: 'admission-review-token'});
        try {
          const review = await reader.reviewCheckpoint(checkpoint);
          assert.equal('sha256:' + createHash('sha256').update(review.bytes).digest('hex'), checkpoint.reviewProjectionCid);
        } finally {await reader.close();}
      }
      if (targetReadCombined) {
        writeFileSync('target-answer-' + index + '.json', JSON.stringify(signed));
        if (index === 0) writeFileSync('target-approval-expiry', String(Date.parse(checkpoint.expiresAt)));
      }
      // The Host may resume before returning an approval. Stop at the
      // original Journal COMMIT so the next child owns the first target GET.
      if (index === 1 || process.env.PACKED_TARGET_READ_COMMIT_CUT === '1') {
        const {stopAfterCommittedEffectApproval} = await import(
          ${JSON.stringify(new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href)});
        stopAfterCommittedEffectApproval(installation.directory, ref.runDefinitionCid);
      }
      const answered = await client.resolveCheckpoints(signed);
      assert.deepEqual(answered.results.map(item => item.status), ['committed']);
      if (targetReadCombined) {
        // The first resume can already have parked on the second read.
        // Inspect the signed first checkpoint, not the newer Run observation.
        const journal = new DatabaseSync(resolve(installation.directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const [prior] = journal.prepare(
            "SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace='client_run_checkpoint_archives'"
          ).all();
          const saved = JSON.parse(prior.wire);
          assert.equal(JSON.parse(saved.checkpoint).checkpoint_id, checkpoint.checkpointId);
          assert.equal(JSON.parse(saved.state).status, 'resuming');
          assert.equal(JSON.parse(saved.resume_intent).state, 'claimed');
        } finally { journal.close(); }
        const repeated = await client.resolveCheckpoints(answered.signed);
        assert.deepEqual(repeated.results.map(item => item.status), ['duplicate']);
        if (verifyReviewReader) {
          const foreign = await connect({...connection, token: 'admission-review-token'});
          try {
            const before = await waitFor(async () => {
              const state = await execution.status();
              return state.status === 'waiting_checkpoint' ? state : undefined;
            });
            const journal = new DatabaseSync(resolve(installation.directory, 'state', 'client.sqlite3'), {readOnly: true});
            try {
              const rows = journal.prepare("SELECT namespace, record_key, revision, body FROM actql_records " +
                "WHERE namespace IN ('client_runs', 'client_run_checkpoint_archives', 'effect_continuation_custody', " +
                "'client_effect_ledger_entries', 'client_effect_row_receipt') ORDER BY namespace, record_key");
              const snapshot = () => rows.all().map(({body, ...record}) => ({...record,
                digest: createHash('sha256').update(body).digest('hex')}));
              const version = journal.prepare('PRAGMA data_version');
              const beforeVersion = version.get();
              const saved = snapshot();
              await assert.rejects(foreign.resolveCheckpoints(answered.signed),
                {code: 'CheckpointAnswerDenied', status: 403});
              assert.deepEqual(version.get(), beforeVersion);
              assert.deepEqual(snapshot(), saved);
            } finally {journal.close();}
            const after = await execution.status();
            assert.equal(after.run_id, before.run_id);
            assert.equal(after.revision, before.revision);
          } finally {await foreign.close();}
        }
      }
      console.log('approved');
    } else {
      if (targetReadCombined && index === 2) {
        for (const approved of [0, 1]) {
          const signed = JSON.parse(readFileSync('target-answer-' + approved + '.json', 'utf8'));
          const repeated = await client.resolveCheckpoints(signed);
          assert.deepEqual(repeated.results.map(item => item.status), ['duplicate']);
        }
        assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
      }
      console.log('held');
    }
  } else if (step === 'source-entered-reconcile' || step === 'source-entered-recheck') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const read = JSON.parse(readFileSync('source-checkpoint.json', 'utf8'));
    const first = JSON.parse(readFileSync('first-source-checkpoint.json', 'utf8'));
    const {readEnteredSourceApproval} = await import(
      ${JSON.stringify(new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href)});
    const {revision, ...entry} = readEnteredSourceApproval(installation.directory, ref, [first, read]);
    assert.equal(entry.runId, read.subject.runId);
    const execution = await client.attach(ref);
    if (step === 'source-entered-reconcile') {
      assert.equal(String(revision), entry.progress[0][4]);
      const afterExpiry = Math.max(Date.now(), entry.leaseExpiry + 1);
      assert.ok(afterExpiry < Math.min(Date.parse(first.expiresAt), Date.parse(read.expiresAt)));
      mock.timers.setTime(afterExpiry);
    }
    const observed = await execution.reconcile();
    assert.equal(observed.run_id, read.subject.runId);
    assert.equal(observed.status, 'needs_reconciliation');
    assert.equal(observed.control?.physical_stop, 'unknown');
    assert.equal(observed.result_available, false);
    assert.deepEqual((await client.checkpoints()).items, []);
    const {revision: observedRevision, ...preserved} =
      readEnteredSourceApproval(installation.directory, ref, [first, read]);
    assert.equal(observedRevision, observed.revision);
    assert.deepEqual(preserved, entry);
    if (step === 'source-entered-recheck') assert.equal(observedRevision, revision);
    console.log(JSON.stringify({ref, runId: observed.run_id, revision: observed.revision,
      status: observed.status, stop: observed.control.physical_stop, pid: process.pid}));
  } else if (step === 'source-chain-cancel' || step === 'source-chain-cold-cancel') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const read = JSON.parse(readFileSync('source-checkpoint.json', 'utf8'));
    const execution = await client.attach(ref);
    if (step === 'source-chain-cancel') {
      assert.deepEqual((await client.checkpoints()).items, [read]);
      assert.equal((await execution.cancel()).kind, 'accepted');
    }
    const stopped = await waitFor(async () => {
      const state = await execution.status();
      return state.status === 'cancelled' && state.control?.physical_stop === 'confirmed' ? state : undefined;
    });
    assert.equal(stopped.run_id, read.subject.runId);
    assert.equal(stopped.result_available, false);
    assert.deepEqual((await client.checkpoints()).items, []);
    console.log(JSON.stringify({ref, runId: stopped.run_id, revision: stopped.revision, pid: process.pid}));
  } else if (step === 'source-answer' || step === 'source-resume' || step === 'source-chain-revoke') {
    assert.ok(sourceReadApproval);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const submission = JSON.parse(readFileSync('rce-submission.json', 'utf8'));
    const read = JSON.parse(readFileSync('source-checkpoint.json', 'utf8'));
    const lookup = await client.lookupSubmission(submission.submissionRef);
    assert.deepEqual(lookup.submissionRef, submission.submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref, 'read approval retains the same Run');
    const execution = await client.attach(ref);
    if (step === 'source-resume') {
      const enterAfterApprovals = process.argv[3] === 'enter-after-approvals';
      if (enterAfterApprovals) {
        const first = JSON.parse(readFileSync('first-source-checkpoint.json', 'utf8'));
        const {stopAfterCommittedSourceEntry} = await import(
          ${JSON.stringify(new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href)});
        const second = originalSourceApproval(ref, read);
        stopAfterCommittedSourceEntry(installation.directory, ref, [first, read], second.saved.resolution_cid, () => {
          recordRestartBoundary('source-approval-entered', ref);
          writeSync(1, 'entered\\n');
        });
      }
      await reconcileSourceApproval(execution, read);
      if (enterAfterApprovals) {
        await waitFor(async () => {
          const state = await execution.status();
          if (['waiting_checkpoint', 'succeeded', 'failed', 'cancelled', 'needs_reconciliation'].includes(state.status)) {
            assert.fail('The original Source entry COMMIT was not observed: ' + JSON.stringify(state));
          }
        }, () => sourceApprovalRecoveryEvidence(ref));
      }
    }
    let lastState;
    await waitFor(async () => {
      lastState = await execution.status();
      if (['failed', 'cancelled', 'needs_reconciliation'].includes(lastState.status)) {
        throw new Error('PackedSourceApprovalFailed: ' + JSON.stringify(lastState));
      }
      return lastState.status === 'waiting_checkpoint';
    }, () => sourceApprovalRecoveryEvidence(ref, lastState));
    const checkpoints = (await client.checkpoints()).items;
    assert.equal(checkpoints.length, 1);
    const [checkpoint] = checkpoints;
    assert.equal(checkpoint.subject.kind, 'run_unit');
    assert.equal(checkpoint.subject.runId, read.subject.runId);
    assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
    if (step === 'source-answer' || step === 'source-chain-revoke') {
      assert.deepEqual(checkpoint, read,
        'restart while waiting retains the exact Source Checkpoint');
      const signer = adoptedEffectOriginal.packedCompositionSigner(installation.directory,
        userInfo().username, ref.authorityScopeCid);
      const signed = await signCheckpointAnswer(checkpoint, 'approved', signer);
      if (step === 'source-chain-revoke') {
        await assertChainedAnswerRevoked(ref, checkpoint, signed, 'read-source-delegated', Boolean(remoteHost));
        assert.equal((await execution.status()).run_id, read.subject.runId);
        console.log('revoked');
      } else {
        const {stopAfterCommittedEffectApproval} = await import(
          ${JSON.stringify(new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href)});
        stopAfterCommittedEffectApproval(installation.directory, ref.runDefinitionCid, () => {
          recordRestartBoundary('source-approval-committed', ref);
          if (immediateAfterApproval) assertCombinedJournal();
          writeSync(1, 'approved\\n');
        });
        await client.resolveCheckpoints([signed]);
        assert.fail('The Source approval must be cut at its COMMIT');
      }
    } else if (process.argv[3] === 'next-source') {
      assert.notEqual(checkpoint.requiredArtifact.cid, read.requiredArtifact.cid);
      await recordSourceReadCheckpoint(checkpoint, ref, 1);
      await terminate('source-waiting', ref);
    } else {
      assert.equal(checkpoint.kind, 'effect_set',
        'Source approval cannot authorize the downstream Effect');
      assert.notEqual(checkpoint.checkpointCid, read.checkpointCid);
      writeFileSync('source-effect-checkpoint.json', JSON.stringify(checkpoint));
      await terminate('capture-waiting', ref);
    }
  } else if (step === 'model-answer' || step === 'model-next') {
    assert.equal(modelApproval, true);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const checkpoint = JSON.parse(readFileSync('model-approval-checkpoint.json', 'utf8'));
    targetOperation = 'checkpoints-initial';
    assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
    const configuration = resolve(installation.directory, 'source');
    const loadOriginal = file => JSON.parse(readFileSync(resolve(configuration, file), 'utf8')).native;
    const {local} = loadOriginal('config.json');
    const {reviewers} = loadOriginal(local.model_authorization_file).model_authorization;
    assert.equal(reviewers.length, 1);
    const {signing_key} = loadOriginal(reviewers[0].signing_key_file);
    const {model_reviewer} = loadOriginal(reviewers[0].reviewer_file);
    assert.equal(signing_key.key_id, model_reviewer.key_id);
    const key = createPrivateKey(readFileSync(resolve(configuration, signing_key.private_key_file), 'utf8'));
    const signer = {keyId: model_reviewer.key_id, reviewerId: model_reviewer.reviewer_id,
      authorityScopeCid: ref.authorityScopeCid, sign: bytes => sign(null, bytes, key)};
    targetOperation = 'sign';
    const signed = await signCheckpointAnswer(checkpoint, 'approved', signer);
    if (terminalProgram || settlementCapacity) {
      targetOperation = 'attach';
      const execution = await client.attach(ref);
      targetOperation = 'resolve';
      const answer = await client.resolveCheckpoints([signed]);
      assert.deepEqual(answer.results.map(item => item.status), ['committed']);
      targetOperation = 'status-await-terminal';
      const observed = settlementCapacity
        ? await waitForCapacityThenReadStatus(execution, 'ACTQL_E_UNPUBLISHED_RUN')
        : await waitFor(async () => {
          const state = await execution.status();
          assert.equal(state.run_id, checkpoint.subject.runId);
          return state.status === (rateLimited ? 'failed' : 'needs_reconciliation') &&
            state.control?.physical_stop === 'confirmed' ? state : undefined;
        });
      assert.equal(observed.run_id, checkpoint.subject.runId);
      assert.equal(observed.result_available, false);
      await observeModelEntryState(execution, ref);
    } else if (step === 'model-next') {
      assert(twoApprovals);
      targetOperation = 'attach';
      const execution = await client.attach(ref);
      targetOperation = 'resolve';
      const answer = await client.resolveCheckpoints([signed]);
      assert.deepEqual(answer.results.map(item => item.status), ['committed']);
      const next = await waitFor(async () => {
        targetOperation = 'status-await-next';
        const state = await execution.status();
        assert.equal(state.run_id, checkpoint.subject.runId);
        assert(!['failed', 'cancelled', 'needs_reconciliation', 'succeeded'].includes(state.status));
        if (state.status !== 'waiting_checkpoint' || state.control?.physical_stop !== 'confirmed') return;
        assert.equal(state.result_available, false);
        targetOperation = 'checkpoints-next';
        const {items} = await client.checkpoints();
        assert.equal(items.length, 1);
        return items[0].checkpointCid !== checkpoint.checkpointCid ? items[0] : undefined;
      });
      assert.equal(next.kind, 'model_invocation');
      assert.equal(next.subject.runId, checkpoint.subject.runId);
      assert.equal(next.subject.runDefinitionCid, ref.runDefinitionCid);
      assert.notEqual(next.requiredArtifact.cid, checkpoint.requiredArtifact.cid);
      targetOperation = 'resolve-duplicate';
      const repeated = await client.resolveCheckpoints([signed]);
      assert.deepEqual(repeated.results.map(item => [item.status, item.resolutionCid]),
        [['duplicate', answer.results[0].resolutionCid]]);
      targetOperation = 'checkpoints-after-duplicate';
      assert.deepEqual((await client.checkpoints()).items, [next]);
      writeFileSync('model-approval-checkpoint.json', JSON.stringify(next));
      await terminate('second-model-waiting', ref);
    } else {
      const path = resolve(installation.directory, 'state', 'client.sqlite3');
      const execute = DatabaseSync.prototype.exec;
      // The positive case cuts after the original claim. The independent
      // refusal case waits for the first durable Entry, before its settlement.
      DatabaseSync.prototype.exec = function(sql) {
        const outcome = execute.call(this, sql);
        if (sql !== 'COMMIT' || this.location('main') !== path) return outcome;
        const retained = readSavedApprovalRun(this, ref);
        const original = JSON.parse(retained.checkpoint);
        const claim = JSON.parse(original.resume_intent);
        if (claim?.state !== 'claimed') return outcome;
        assert.equal(claim.generation, '1');
        assert.equal(JSON.parse(retained.run_definition).run_id, checkpoint.subject.runId);
        assert.deepEqual(JSON.parse(original.verified_wire).resolution, JSON.parse(signed.resolutionWire));
        assert.match(original.resolution_cid, /^sha256:[0-9a-f]{64}$/u);
        if (modelEntryUnknown) {
          const point = this.prepare("SELECT record_key AS attempt, body FROM actql_records WHERE namespace = ? " +
            "AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? ORDER BY record_key");
          const entries = point.all('client_model_call_originals', ref.runDefinitionCid);
          if (entries.length === 0) return outcome;
          assert.equal(entries.length, 1);
          const [{attempt, body}] = entries;
          assert.equal(JSON.parse(Buffer.from(body).toString('utf8')).slot, 0);
          assert.deepEqual(point.all('client_model_call_settlements', ref.runDefinitionCid), []);
          writeFileSync('model-entry-unknown.json', JSON.stringify({ref, runId: checkpoint.subject.runId,
            attempt, digest: createHash('sha256').update(body).digest('hex'), pid: process.pid}));
        } else {
          for (const namespace of ['client_model_call_originals', 'client_model_call_settlements']) {
            assert.equal(this.prepare("SELECT COUNT(*) AS count FROM actql_records " +
              "WHERE namespace = ? AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?")
              .get(namespace, ref.runDefinitionCid).count, twoApprovals ? 2 : 0);
          }
        }
        writeFileSync('model-approval-answer.json', JSON.stringify({signed: [signed],
          resolutionCid: original.resolution_cid}));
        recordRestartBoundary('model-approval-committed', ref);
        if (immediateAfterModel) {
          assertCombinedJournal();
          writeFileSync('immediate-model-signed.json', JSON.stringify({
            pid: process.pid, ref, checkpointCid: checkpoint.checkpointCid,
          }));
        }
        writeSync(1, 'approved\\n');
        process.exit(77);
      };
      targetOperation = 'resolve-before-exit';
      await client.resolveCheckpoints([signed]);
      assert.fail('The Model claim must commit before the SDK receives its reply');
    }
  } else if (step === 'model-resume') {
    assert.equal(independentModelApproval, true);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const submission = JSON.parse(readFileSync('rce-submission.json', 'utf8'));
    targetOperation = 'lookup';
    const lookup = await client.lookupSubmission(submission.submissionRef);
    assert.deepEqual(lookup.submissionRef, submission.submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    targetOperation = 'start-source';
    const execution = await client.run(submission.document, {
      format: submission.format, submissionRef: submission.submissionRef});
    assert.deepEqual(execution.ref, ref);
    if (modelEntryUnknown) {
      // The duplicate answer and live-lease observations must succeed first.
      await prepareModelApprovalReconciliation(execution);
      targetOperation = 'reconcile-unknown';
      await assert.rejects(execution.reconcile(), {code: 'RunStateObservationUnavailable'});
      await observeModelEntryState(execution, ref);
    } else {
      const {modelCheckpoint, answer} = await reconcileModelApproval(execution);
      await waitFor(async () => {
        targetOperation = 'status-after-reconcile';
        const state = await execution.status();
        if (['failed', 'cancelled', 'needs_reconciliation'].includes(state.status)) {
          throw new Error('PackedModelEffectResumeFailed: ' + JSON.stringify({state, resumeFailures}));
        }
        targetOperation = 'checkpoints-after-reconcile';
        return (await client.checkpoints()).items.some(item => item.kind === 'effect_set');
      });
      const [checkpoint] = (await client.checkpoints()).items;
      assert.equal(checkpoint.kind, 'effect_set');
      assert.equal(checkpoint.subject.runId, modelCheckpoint.subject.runId);
      assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
      assert.notEqual(checkpoint.checkpointCid, modelCheckpoint.checkpointCid);
      assert.notEqual(checkpoint.requiredArtifact.cid, modelCheckpoint.requiredArtifact.cid);
      assert.equal(checkpoint.requiredArtifact.type, 'effect_set_preview');
      assert.ok(checkpoint.requirements.includes('effect_scope_approved'));
      const archived = await client.resolveCheckpoints(answer.signed);
      assert.deepEqual(archived.results.map(item => [item.status, item.resolutionCid]),
        [['duplicate', answer.resolutionCid]]);
      assert.deepEqual((await client.checkpoints()).items, [checkpoint],
        'repeating Model approval must not approve the separate Effect');
      writeFileSync('model-effect-checkpoint.json', JSON.stringify(checkpoint));
      await assert.rejects(execution.result('updates').all());
      await terminate('capture-waiting', ref);
    }
  } else if (step === 'application-capacity-preview-reopen') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    await printEffectCapacityPreview(execution, process.argv[3]);
    assert.equal(physicalStarts, 0);
  } else if (step === 'application-capacity-answer' || step === 'application-capacity-reopen') {
    const expected = process.argv[3];
    assert.ok(expected === 'succeeded' || expected === 'failed');
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    let state;
    if (step === 'application-capacity-answer') {
      const [checkpoint] = (await client.checkpoints()).items;
      assert.equal(checkpoint.kind, 'effect_set');
      assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
      const signer = adoptedEffectOriginal.packedCompositionSigner(installation.directory,
        userInfo().username, ref.authorityScopeCid);
      const answer = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
      assert.deepEqual(answer.results.map(item => item.status), ['committed']);
      if (expected === 'failed') {
        state = await waitForCapacityThenReadStatus(execution, 'ACTQL_E_EXECUTION_LIMIT');
      } else {
        const signal = AbortSignal.timeout(observationPolls * observationIntervalMs);
        const terminal = await execution.wait({until: 'terminal', signal});
        assert.equal(terminal.status, 'succeeded');
        state = await execution.status({signal});
        assert.equal(state.run_id, terminal.run_id);
        assert.equal(state.revision, terminal.revision);
        assert.deepEqual(state.control, terminal.control);
      }
      assert.equal(state.run_id, checkpoint.subject.runId);
    } else {
      state = await waitFor(async () => {
        const status = await execution.status();
        return ['failed', 'cancelled', 'needs_reconciliation', 'succeeded'].includes(status.status)
          && status.control?.physical_stop === 'confirmed' ? status : undefined;
      });
    }
    assert.equal(state.status, expected);
    assert.equal(state.control?.physical_stop, 'confirmed');
    if (expected === 'failed') {
      assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
      assert.equal(state.result_available, false);
      assert.equal(physicalStarts, 0);
    } else {
      assert.equal(state.result_available, true);
      assert.deepEqual(await execution.result('answer').all(), [{id: 'a00000000000001'}]);
    }
    if (step === 'application-capacity-reopen') assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({ref, pid: process.pid, id: state.run_id, status: state.status,
      revision: state.revision, error: state.terminal_error?.code,
      physicalStop: state.control.physical_stop, physicalStarts,
      ...await effectCapacityObservation(ref)}));
  } else if (step === 'answer') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const [checkpoint] = (await client.checkpoints()).items;
    assert.equal(checkpoint.kind, 'effect_set');
    if (recordEffectDeadline) {
      const deadline = JSON.parse(readFileSync('effect-deadline.json', 'utf8'));
      assert.deepEqual(ref, deadline.ref);
      assert.equal(checkpoint.checkpointCid, deadline.checkpointCid);
      assert.equal(checkpoint.expiresAt, deadline.expiresAt);
      assert.ok(Date.parse(checkpoint.expiresAt) > Date.now());
    }
    if (modelApproval) assert.deepEqual(checkpoint, JSON.parse(readFileSync(
      'model-effect-checkpoint.json', 'utf8')),
    'restart retains the separate Effect Checkpoint');
    if (sourceReadApproval) {
      assert.deepEqual(checkpoint, JSON.parse(readFileSync(
        'source-effect-checkpoint.json', 'utf8')),
      'restart retains the separate Effect Checkpoint');
    }
    assert(adoptedEffectOriginal, 'Effect answers use the adopted signing original');
    const signer = adoptedEffectOriginal.packedCompositionSigner(installation.directory,
      userInfo().username, ref.authorityScopeCid);
    if (compositionOriginal) {
      const held = JSON.parse(readFileSync('effect-composition-review-commit.json', 'utf8'));
      assert.equal(held.run, ref.runDefinitionCid);
      assert.equal(held.checkpoint, checkpoint.checkpointCid);
      assert.equal(held.preview, checkpoint.requiredArtifact.cid);
      const review = JSON.parse(new TextDecoder().decode((await client.reviewCheckpoint(checkpoint)).bytes));
      assert.equal(review.effect_preview_cid, held.preview);
      assert.equal(review.displayed_scope.effects.length, 2);
      assert.equal(new Set(review.displayed_scope.effects.map(effect => effect.target)).size, 2);
      assert.equal(review.displayed_rows.length, 4);
      const {signCheckpointAnswer} = await import('@actql/node');
      writeFileSync('ordinary-effect-answer.json', JSON.stringify([
        await signCheckpointAnswer(checkpoint, 'approved', signer)
      ]));
      const {stopAfterCommittedEffectApproval} = await import(
        ${JSON.stringify(new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href)});
      stopAfterCommittedEffectApproval(installation.directory, ref.runDefinitionCid);
    } else {
      const {stopAfterCommittedEffectApproval} = await import(
        ${JSON.stringify(new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href)});
      stopAfterCommittedEffectApproval(installation.directory, ref.runDefinitionCid, composed ? () => {
        recordRestartBoundary('approval-committed', ref);
        writeSync(1, 'approved\\n');
      } : undefined);
    }
    let answer;
    if (chainedSource === 'distinct' && remoteHost) {
      const signed = await signCheckpointAnswer(checkpoint, 'approved', signer);
      await assertChainedAnswerRevoked(ref, checkpoint, signed, 'effect-commit');
      answer = await client.resolveCheckpoints([signed]);
    } else {
      answer = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
    }
    assert.deepEqual(answer.results.map(item => item.status), ['committed']);
    if (!targetReadApproval && !composed) {
      writeFileSync('ordinary-effect-answer.json', JSON.stringify(answer.signed));
    }
    if (composed) await terminate('approval-committed', ref);
    console.log('approved');
  } else if (step === 'rce-empty') {
    const submissionRef = client.newSubmission({nonce: 'unsupported-rce'});
    writeFileSync('unsupported-submission.json', JSON.stringify(submissionRef));
    assert.deepEqual(await client.lookupSubmission(submissionRef),
      {kind: 'unresolvable', submissionRef,
        problem: {code: 'submission_history_unresolvable'}});
    console.log('empty');
  } else if (step === 'rce-unsupported') {
    // This Source-only installation also omits the Effect Mapping contracts.
    // The same Request therefore refuses static preparation before it can
    // select the later unsupported-executor boundary. Keep this case's ID.
    const submission = JSON.parse(readFileSync('rce-submission.json', 'utf8'));
    assert.equal(createHash('sha256').update(submission.document).digest('hex'),
      process.argv[3], 'the exact positively executed Program is reused');
    const submissionRef = JSON.parse(readFileSync('unsupported-submission.json', 'utf8'));
    let outcome;
    await assert.rejects(client.run(submission.document, {format: submission.format,
      submissionRef}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'not_accepted');
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.deepEqual(outcome.problem,
        {code: 'ClientProgramRejected', classification: 'operation_failed'});
      assert.equal(outcome.admission, undefined);
      return true;
    });
    const lookup = await client.lookupSubmission(submissionRef);
    assert.deepEqual(lookup, outcome);
    console.log(JSON.stringify({code: 'SubmissionNotAccepted', lookup,
      programSha256: process.argv[3]}));
  } else if (step === 'admission-original') {
    // Independently authored Source-only control for the same installed profile
    // that refuses the positively executed Effect Program above.
    const document = JSON.stringify({version: 'actql/0.1', id: 'admission-source',
      stages: [{id: 'source',
        inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
        steps: [{filter: "Name <> 'record-2'", as: 'filtered'},
          {select: ['Id', 'Name', 'External_Key__c'], as: 'selected'}],
        results: {rows: {from: 'selected', fields: ['Id', 'Name', 'External_Key__c']}}},
      {id: 'compute', inputs: {captured: {result: {stage: 'source', result: 'rows'}}},
        steps: [{select: ['External_Key__c', 'Name'], as: 'selected'}],
        results: {rows: {from: 'selected', fields: ['External_Key__c', 'Name']}}}],
      results: {answer: {from: {stage: 'compute', result: 'rows'}}}});
    const submissionRef = client.newSubmission({nonce: 'admission-original'});
    const execution = await client.run(document, {format: 'json', submissionRef});
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual((await execution.result('answer').all()).map(row =>
      [row.External_Key__c, row.Name]).sort(), [['key-1', 'record-1'], ['key-3', 'record-3']]);
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, execution.ref);
    writeFileSync('admission-original.json', JSON.stringify({document, submissionRef,
      ref: execution.ref, lookup}));
    recordSignedSource();
    console.log('accepted');
  } else if (['admission-replay', 'admission-without-source',
    'admission-conflict', 'admission-unknown', 'admission-foreign-actor'].includes(step)) {
    const original = JSON.parse(readFileSync('admission-original.json', 'utf8'));
    const unsupported = JSON.parse(readFileSync('rce-submission.json', 'utf8'));
    assert.equal(createHash('sha256').update(unsupported.document).digest('hex'),
      process.argv[3], 'reuse the independently successful unsupported candidate');
    if (step === 'admission-foreign-actor') {
      assert.equal(process.env.PACKED_RCE_TRANSPORT, 'https');
      await assert.rejects(client.lookupSubmission(original.submissionRef), {code: 'ClientConnectionDenied', status: 403});
      await assert.rejects(client.attach(original.ref), {code: 'ClientConnectionDenied', status: 403});
      await assert.rejects(client.attach({...original.ref,
        runDefinitionCid: 'sha256:' + '0'.repeat(64)}), {code: 'ClientConnectionDenied', status: 403});
      assert.throws(() => client.newSubmission(), {code: 'SubmissionEpochUnavailable'});
      await assert.rejects(client.run(original.document, {format: 'json',
        submissionRef: original.submissionRef}), error => {
        assert.equal(getSubmissionOutcome(error), undefined);
        assert.equal(error.code, 'SubmissionEpochUnavailable');
        assert.equal(error.cause, undefined);
        assert.equal(getSubmissionAttempt(error), undefined);
        return true;
      });
    } else if (step === 'admission-replay' || step === 'admission-without-source') {
      if (step === 'admission-without-source') {
        const physicalSource = process.getBuiltinModule('node:child_process').spawnSync('sf', ['--version']);
        assert.equal(physicalSource.error?.code, 'ENOENT');
        assert.deepEqual(await client.lookupSubmission(original.submissionRef), original.lookup,
          'removing current execution support cannot erase original custody');
      }
      let replay;
      await assert.doesNotReject(async () => {
        replay = await client.run(original.document, {format: 'json',
          submissionRef: original.submissionRef});
      }, 'existing accepted intent resolves through its original Run before a new support refusal');
      assert.deepEqual(replay.ref, original.ref);
      assert.equal(getSubmissionAttempt(replay).kind, 'already_satisfied');
      assert.deepEqual(await client.lookupSubmission(original.submissionRef), original.lookup);
      if (signedSourceJournal !== undefined) {
        await assert.rejects(client.attach({...original.ref, authorityScopeCid: 'sha256:' + '0'.repeat(64)}),
          {code: 'RunStateAccessDenied', status: 403});
        const attached = await client.attach(original.ref);
        assert.deepEqual(attached.ref, original.ref);
        assert.equal((await attached.status()).status, 'succeeded');
        assert.deepEqual((await attached.result('answer').all()).map(row =>
          [row.External_Key__c, row.Name]).sort(), [['key-1', 'record-1'], ['key-3', 'record-3']]);
      }
    } else {
      const attemptId = step + '-invocation';
      await assert.rejects(client.run(unsupported.document, {
        format: unsupported.format, submissionRef: original.submissionRef, attemptId}), error => {
        assert.equal(error.code, step === 'admission-conflict' ? 'SubmissionConflict' : 'SubmissionUnknown');
        assert.equal(getSubmissionOutcome(error), undefined,
          'unsupported preparation cannot replace original custody with NotAccepted');
        if (step === 'admission-conflict') {
          const attempt = getSubmissionAttempt(error);
          assert.equal(attempt.kind, 'conflict');
          assert.equal(attempt.reason, 'intent');
          assert.deepEqual(attempt.submissionRef, original.submissionRef);
          assert.deepEqual(attempt.attemptRef, {operation: 'submit', attemptId});
        }
        return true;
      });
      const lookup = await client.lookupSubmission(original.submissionRef);
      if (step === 'admission-conflict') assert.deepEqual(lookup, original.lookup);
      else {
        assert.equal(lookup.kind, 'unresolvable');
        assert.deepEqual(lookup.submissionRef, original.submissionRef);
      }
    }
    recordSignedSource();
    console.log(step);
  } else if (step === 'assertion-refusal') {
    const variant = process.argv[3];
    const generation = JSON.parse(readFileSync('effect-publication.json', 'utf8'));
    const mapping = generation.mappings.find(entry => entry.write.resource === 'Test_Record__c');
    const document = graphFamily
      ? JSON.stringify(graphCompositionRefusalProgram(mapping.mapping_ref, variant))
      : compositionText(mapping.mapping_ref, variant);
    const format = graphFamily ? 'json' : 'aql-text';
    const execution = await client.run(document, {format,
      submissionRef: client.newSubmission({nonce: 'assertion-' + variant})});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', 'assertion failure precedes INFER and Effect');
    assert.deepEqual((await client.checkpoints()).items, []);
    console.log(JSON.stringify({variant, state, ref: execution.ref, submittedFormat: format,
      submittedProgramSha256: createHash('sha256').update(document).digest('hex')}));
  } else if (step === 'rce-submit') {
    // Read→Compute→Effect: acquire Test_Record__c, keep every record but
    // record-2, derive the new Name locally, and update the same records.
    const generation = JSON.parse(readFileSync(process.env.PACKED_EFFECT_PUBLICATION ?? 'effect-publication.json',
      'utf8'));
    const mapping = generation.mappings.find(entry =>
      entry.write.resource === 'Test_Record__c');
    const program = siteOnlyModelApproval ? siteApprovalProgram(mapping.mapping_ref, twoApprovals, process.env.PACKED_MODEL_INLINE_SOURCE === '1') : immediateAfterModel ? modelEffectProgram({
      target: 'connector://crm-main/Test_Record__c', mappingRef: mapping.mapping_ref,
    }) : optionalKind ? undefined : composed ? graphFamily
      ? graphCompositionProgram(mapping.mapping_ref,graphFamily)
      : twoSourceEffect ? twoSourceEffectProgram(mapping.mapping_ref, reuseFirstSource)
        : compositionProgram(mapping.mapping_ref)
      : {version: 'actql/0.1', id: 'packed-rce', stages: [
      {id: 'acquire',
        inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
        steps: [{filter: "Name <> 'record-2'", as: 'filtered'},
          {select: ['Id', 'External_Key__c'], as: 'captured'}],
        results: {r: {from: 'captured', fields: ['Id', 'External_Key__c']}}},
      {id: 'compute',
        inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
        steps: [
          {derive: {next_name: "concat(External_Key__c, '-processed')"},
            as: 'derived'},
          {select: ['Id', 'next_name'], as: 'out'}],
        results: {updates: {from: 'out', fields: ['Id', 'next_name']}},
        effects: {save: {update: {target: 'connector://crm-main/Test_Record__c',
          mapping: mapping.mapping_ref, from: {result: 'updates'}, id: 'Id',
          set: {Name: {field: 'next_name'}}}}}},
    ], results: {updates: {from: {stage: 'compute', result: 'updates'}}}};
    if (terminalProgram) {
      const classify = program.stages.find(stage => stage.id === 'classify');
      classify.steps.splice(1, 0, {filter: 'id = 1'});
      // Otherwise the later outcome=ok filter drops the rejected row and publishes empty results.
      if (rateLimited) {
        const barriers = classify.steps.filter(step => step.infer);
        assert.equal(barriers.length, 1);
        barriers[0].infer.on_non_success = 'fail';
      }
      const apply = program.stages.find(stage => stage.id === 'apply');
      assert.ok(apply.effects.save);
      if (terminalProgram.endsWith('-pure')) delete apply.effects;
    }
    let installedSourceProfiles = adoptedSource ? 1 : 0;
    if (composed) {
      const configuration = resolve(installation.directory, 'source');
      const local = JSON.parse(readFileSync(resolve(configuration, 'config.json'), 'utf8')).native.local;
      if (local.source_file !== undefined) {
        const original = JSON.parse(readFileSync(resolve(configuration, local.source_file), 'utf8')).native.source;
        installedSourceProfiles = 1 + (original.additional_sources?.length ?? 0);
      }
    }
    const submission = {...(optionalKind
      ? optionalEffectSubmission(optionalKind, optionalEnabled, mapping.mapping_ref)
      : {document: composedText ? compositionText(mapping.mapping_ref)
      : JSON.stringify(program), format: composedText ? 'aql-text' : 'json',
      }),
      requestId: 'packed-rce-' + process.argv[3],
      submissionRef: client.newSubmission({nonce: 'packed-rce-' + process.argv[3]}),
      installedSourceProfiles};
    writeFileSync('rce-submission.json', JSON.stringify(submission));
    let execution;
    try {
      execution = await client.run(submission.document, {
        format: submission.format, submissionRef: submission.submissionRef});
    } catch (error) {
      if (getSubmissionOutcome(error)?.problem?.code === 'ClientProgramUnsupported') {
        console.log('not-connected');
        process.exit(0);
      }
      throw error;
    }
    const state = await execution.wait();
    if (graphFamily === 'node' && process.argv[3] === 'graph-raw-capacity') {
      assertModelStoreCapacityState(state);
      assert.deepEqual((await client.checkpoints()).items, []);
      writeFileSync('effect-ref.json', JSON.stringify(execution.ref));
      writeFileSync('graph-raw-capacity-run.json', JSON.stringify({
        ref: execution.ref, runId: state.run_id, pid: process.pid,
        status: state.status, physicalStop: state.control.physical_stop,
      }));
      await client.close();
      await terminate('graph-raw-capacity-failed', execution.ref);
    }
    const expectedStatus = optionalKind && !optionalEnabled ? 'succeeded' : 'waiting_checkpoint';
    if (state.status !== expectedStatus) {
      let graphUsage;
      if (graphFamily) {
        try {
          const db = new DatabaseSync(resolve(installation.directory, 'state', 'client.sqlite3'),
            {readOnly: true});
          try {
            const retained = readSavedApprovalRun(db, execution.ref);
            assert.equal(JSON.parse(retained.run_definition).run_id, state.run_id);
            graphUsage = graphFailureUsage(db, execution.ref.runDefinitionCid);
          } finally {db.close();}
        } catch {graphUsage = {unavailable: true};}
      }
      const failure = {boundary: 'initial-composition-wait', ref: execution.ref,
        requestId: submission.requestId, state, expectedStatus, graphUsage,
        diagnostics: readFileSync('composition-custody.jsonl', 'utf8')
          .trim().split('\\n').filter(Boolean).slice(-16).map(line => JSON.parse(line))};
      writeFileSync('composition-failure.json', JSON.stringify(failure));
      console.error('packed composition failure ' + JSON.stringify(failure));
    }
    assert.equal(state.status, expectedStatus);
    if (adoptedSourceEffect) writeFileSync('source-effect-hold.json',
      JSON.stringify({pid: process.pid, runId: state.run_id}));
    writeFileSync('effect-ref.json', JSON.stringify(execution.ref));
    if (modelApproval) {
      const checkpoints = (await client.checkpoints()).items;
      assert.equal(checkpoints.length, 1);
      const [checkpoint] = checkpoints;
      assert.equal(checkpoint.kind, 'model_invocation');
      assert.equal(checkpoint.subject.runDefinitionCid, execution.ref.runDefinitionCid);
      assert.equal(checkpoint.subject.runId, (await execution.status()).run_id);
      writeFileSync('model-approval-checkpoint.json', JSON.stringify(checkpoint));
      await terminate('model-waiting', execution.ref);
    }
    if (sourceReadApproval) {
      const checkpoints = (await client.checkpoints()).items;
      assert.equal(checkpoints.length, 1);
      const [checkpoint] = checkpoints;
      await recordSourceReadCheckpoint(checkpoint, execution.ref, chainedSource ? 0 : 1);
      await terminate('source-waiting', execution.ref);
    }
    if (process.argv[3] === 'success' || optionalKind) {
      const repeated = await client.run(submission.document, {
        format: submission.format, submissionRef: submission.submissionRef});
      assert.deepEqual(repeated.ref, execution.ref,
        'resubmitting the same request must retain the original Run');
    }
    if (graphFamily || recordEffectDeadline || process.env.PACKED_CHECKPOINT_TTL_MS !== undefined) {
      const [checkpoint] = (await client.checkpoints()).items;
      assert.equal(checkpoint.kind, 'effect_set');
      if (recordEffectDeadline) {
        assert.equal(checkpoint.subject.runDefinitionCid, execution.ref.runDefinitionCid);
        assert.equal(checkpoint.subject.runId, state.run_id);
        assert.ok(Date.parse(checkpoint.expiresAt) > Date.now());
        const lookup = await client.lookupSubmission(submission.submissionRef);
        assert.deepEqual(lookup.submissionRef, submission.submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.admission.ref, execution.ref);
      }
      writeFileSync('effect-deadline.json', JSON.stringify({ref: execution.ref,
        checkpointCid: checkpoint.checkpointCid, runId: state.run_id, pid: process.pid, expiresAt: checkpoint.expiresAt}));
    }
    if (optionalKind && !optionalEnabled) {
      assert.deepEqual((await client.checkpoints()).items, []);
      assert.deepEqual(await execution.result('updates').all(), optionalEffectExpectations.rows);
      assert.deepEqual((await execution.result('updates').describe()).columns, optionalEffectExpectations.columns);
      await terminate('completed', execution.ref);
    }
    if (composed) await terminate('capture-waiting', execution.ref);
    console.log('held');
  } else if (step === 'model-observe-unknown' || step === 'model-observe-capacity') {
    assert.ok(step === 'model-observe-capacity' ? settlementCapacity : modelEntryUnknown || terminalProgram);
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    const submission = JSON.parse(readFileSync('rce-submission.json', 'utf8'));
    const lookup = await client.lookupSubmission(submission.submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submission.submissionRef);
    assert.deepEqual(lookup.admission.ref, ref);
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    await observeModelEntryState(execution, ref);
  } else if (step === 'rce-resume' || step === 'finish-immediate-after-approval') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    if (process.argv[3] === 'expired-on-connect') {
      const execution = await client.attach(ref);
      assert.deepEqual(execution.ref, ref);
      const state = await execution.status();
      assert.equal(state.status, 'cancelled', 'connecting retires the unanswered Review before any resume');
      assert.equal(state.result_available, false);
    }
    const submission = JSON.parse(readFileSync('rce-submission.json', 'utf8'));
    // The submission epoch can expire with the original Run deadline.
    if (!expiredEffectRecovery) {
      const lookup = await client.lookupSubmission(submission.submissionRef);
      assert.deepEqual(lookup.submissionRef, submission.submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, ref);
    }
    if (step === 'rce-resume') assert.deepEqual((await client.checkpoints()).items, []);
    if (process.argv[3] === 'resubmit') {
      const repeated = await client.run(submission.document, {
        format: submission.format, submissionRef: submission.submissionRef});
      assert.deepEqual(repeated.ref, ref,
        'resubmission after process termination must recover the same Run');
    }
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    if (step === 'finish-immediate-after-approval' && immediateAfterModel) {
      await reconcileModelApproval(execution);
    } else if (step === 'finish-immediate-after-approval' && sourceReadApproval) {
      const checkpoint = JSON.parse(readFileSync('source-checkpoint.json', 'utf8'));
      await reconcileSourceApproval(execution, checkpoint);
    }
    if (step === 'rce-resume' && process.argv.includes('apply', 3)) await execution.reconcile();
    const state = await waitFor(async () => {
      const current = await execution.status();
      return ['succeeded', 'failed', 'needs_reconciliation', 'cancelled'].includes(current.status) &&
        (!immediateAfterModel || current.control?.physical_stop === 'confirmed') ? current : undefined;
    });
    if (graphFamily === 'node' && process.argv[3] === 'graph-raw-capacity-cold') {
      assertModelStoreCapacityState(state);
    }
    if (modelApproval) assert.equal(state.run_id, JSON.parse(readFileSync(
      'model-approval-checkpoint.json', 'utf8')).subject.runId);
    if (adoptedSourceEffect) {
      const held = JSON.parse(readFileSync('source-effect-hold.json', 'utf8'));
      assert.equal(state.run_id, held.runId);
      assert.notEqual(process.pid, held.pid);
    }
    if (immediateAfterApproval) {
      assert.deepEqual((await client.checkpoints()).items, [],
        'the immediately allowed Effect creates no waiting Checkpoint');
      if (sourceReadApproval) assert.equal(state.run_id, JSON.parse(readFileSync(
        'source-checkpoint.json', 'utf8')).subject.runId);
    }
    let retainedNamedResults;
    const resultName = immediateAfterModel && !siteOnlyModelApproval ? 'answer' : 'updates';
    const resumePastReviewDeadline = recordEffectDeadline && expiredEffectRecovery && process.argv[3] !== 'expired-on-connect';
    const unavailableResults = [];
    if (state.status === 'succeeded' && resumePastReviewDeadline) {
      // The saved approval remains valid for dispatch. Result delivery still
      // uses the original availability deadline at the same observed clock.
      for (const name of ['classified', 'updates']) {
        await assert.rejects(execution.result(name).all(), {code: 'ResultUnavailable', rowsYielded: 0});
        unavailableResults.push(name);
      }
    } else if (state.status === 'succeeded' && immediateAfterModel && !siteOnlyModelApproval) {
      assert.deepEqual(await execution.result(resultName).all(), modelEffectRows);
    } else if (state.status === 'succeeded' && optionalKind) {
      assert.deepEqual(await execution.result('updates').all(), optionalEffectExpectations.rows);
      assert.deepEqual((await execution.result('updates').describe()).columns, optionalEffectExpectations.columns);
    } else if (state.status === 'succeeded' && composed) {
      if (!twoSourceEffect) {
      assert.deepEqual(await execution.result('classified').all(), expectedClassified);
      assert.deepEqual((await execution.result('classified').describe()).columns,
        classifiedColumns);
      assert.deepEqual((await execution.result('updates').describe()).columns,
        updateColumns);
      retainedNamedResults = await Promise.all(['classified', 'updates'].map(async name => ({
        name, artifactCid: (await execution.result(name).describe()).resultArtifactCid,
        rows: (await execution.result(name).all()).length,
      })));
      }
      assert.deepEqual(await execution.result('updates').all(), expectedUpdates);
      if (sourceReadApproval) {
        assert.deepEqual((await execution.result('updates').describe()).columns,
          sourceReadApprovalExpected.columns);
      }
    } else if (state.status === 'succeeded') {
      assert.deepEqual((await execution.result('updates').describe()).columns, [
        {name: 'Id', contract: {type: 'string', nullable: false}},
        {name: 'next_name', contract: {type: 'string', nullable: false}},
      ]);
    }
    console.log(JSON.stringify({status: state.status,
      retainedNamedResults,
      ...(optionalKind && state.status === 'succeeded'
        ? {columns: (await execution.result('updates').describe()).columns} : {}),
      ...(chainedSource || independentModelApproval || immediateAfterApproval || adoptedSourceEffect || graphFamily || ordinaryInfer || recordEffectDeadline ?
        {runId: state.run_id, ref: execution.ref} : {}),
      ...(chainedSource || adoptedSourceEffect || graphFamily || ordinaryInfer || recordEffectDeadline ?
        {pid: process.pid, physicalStop: state.control?.physical_stop} : {}),
      ...(immediateAfterApproval && sourceReadApproval ? {pid: process.pid} : {}),
      ...(modelApproval ? {pid: process.pid, physicalStop: state.control?.physical_stop,
        revision: state.revision} : {}),
      ...(recordEffectDeadline && denyEffect ? {deniedAccountReads, terminalError: state.terminal_error?.code} : {}),
      ...(siteOnlyModelApproval && state.status === 'failed' ? {
        terminalError: state.terminal_error?.code, resultAvailable: state.result_available, revokedAfterModelSlots,
      } : {}),
      ...(resumePastReviewDeadline ? {observedAt: Date.now(), unavailableResults} : {}),
      rows: state.status === 'succeeded' && !resumePastReviewDeadline
        ? await execution.result(resultName).all() : undefined,
      ...(sourceReadApproval && state.status === 'succeeded' ? {
        columns: (await execution.result('updates').describe()).columns} : {})}));
  } else if (step === 'resume' || step === 'recheck') {
    const ref = JSON.parse(readFileSync('effect-ref.json', 'utf8'));
    targetOperation = 'attach';
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    if (adoptedEffectOriginal && step === 'resume') {
      targetOperation = 'reconcile';
      await execution.reconcile();
    }
    targetOperation = 'status';
    const state = await waitFor(async () => {
      const current = await execution.status();
      return current.status === 'succeeded' ? current : undefined;
    });
    targetOperation = 'result';
    assert.equal(state.status, 'succeeded');
    assert.deepEqual(await execution.result('answer').all(),
      [{id: 'a00000000000001'}, {id: 'a00000000000002'}]);
    if (targetReadApproval) {
      assert.deepEqual(await execution.result('answer').all(), targetReadApprovalExpected.rows);
      assert.deepEqual((await execution.result('answer').describe()).columns,
        targetReadApprovalExpected.columns);
    }
    console.log(compositionOriginal || targetReadApproval
      ? JSON.stringify({ref, pid: process.pid, run: state.run_id,
        status: state.status, physicalStop: state.control?.physical_stop}) : 'published');
  } else {
    throw new Error('InvalidPackedEffectStep');
  }
} catch (error) {
  if (step === 'model-resume' || step === 'model-answer' || step === 'model-next') {
    // Only fixed public operation labels. Preserve the original error and
    // avoid another observation after a failed claim or transport reply.
    console.error('Model approval before close', step, 'last operation', targetOperation);
  }
  if (targetReadApproval) {
    const causeTags = [];
    let cause = process.env.PACKED_RCE_TRANSPORT === 'local' ? error?.cause : undefined;
    for (let depth = 0; depth < 6 && Number.isInteger(cause?.$tag); depth++) {
      causeTags.push(cause.$tag);
      cause = cause._0;
    }
    console.error('Target read before close', step, targetOperation, error?.code, error?.cause?.code, causeTags);
  }
  throw error;
} finally {
  await client.close();
  if (remoteServer) {
    remoteServer.closeAllConnections();
    await new Promise(resolve => remoteServer.close(resolve));
    await remoteHost.close();
  }
  assertCombinedJournal?.();
  if (targetReadCombined) await assertNoLegacyModelDatabases(installation.directory);
  if (sourceObservation) {
    appendFileSync('source-calls.jsonl', JSON.stringify(
      sourceObservation.snapshot()) + '\\n');
    sourceObservation.restore();
  }
  if (expiredTargetRecovery) mock.timers.reset();
}
`);
  async function checkImmediateEffects() {
    const originalAccount = JSON.parse(effectAccount);
    const originalProfile = JSON.parse(await readFile(join(root, 'effect.json'), 'utf8'));
    const originalAuthorization = JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8'));
    const targetPath = '/services/data/v62.0/sobjects/Test_Record__c/';
    const preview = [`GET ${targetPath}describe`, ...immediateTargetIds.map(id => `GET ${targetPath}${id}`)];
    const verified = [...preview, ...preview];
    const writes = immediateTargetIds.map(id => `PATCH ${targetPath}${id}`);
    const cases = [
      {name: 'allow', read: 'allow', commit: 'allow', status: 'succeeded', requests: [...verified, ...writes]},
      {name: 'unsigned-allow', read: 'allow', commit: 'allow', status: 'succeeded', requests: [...verified, ...writes],
        unsigned: true},
      {name: 'target-denied', read: 'deny', commit: 'allow', status: 'not_accepted', requests: [],
        error: 'ClientProgramRejected'},
      {name: 'commit-denied', read: 'allow', commit: 'deny', status: 'failed', requests: preview,
        error: 'ACTQL_E_ACCOUNT_DENIED'},
      {name: 'preview-changed', read: 'allow', commit: 'allow', status: 'failed', requests: verified,
        error: 'ACTQL_E_UNPUBLISHED_RUN'},
      {name: 'lost-reply', read: 'allow', commit: 'allow', status: 'needs_reconciliation',
        requests: [...verified, writes[0]]},
    ];
    function immediateAccount(read: string, commit: string) {
      return canonicalJson({...originalAccount, entries: originalAccount.entries.map(
        (entry: {entry_id: string; outcome: string}) => entry.entry_id === 'target-read'
          ? {...entry, outcome: read} : entry.entry_id === 'effect-commit'
          ? {...entry, outcome: commit} : entry)});
    }
    async function checkScenario(transport: string, scenario: typeof cases[number]) {
      childBoundary = {source: 'immediate-effect', protocol: transport};
      const name = 'immediate-' + transport + '-' + scenario.name;
      const directory = join(root, name);
      const profile = join(root, name + '-effect.json');
      const publication = join(root, name + '-publication.json');
      const authorization = join(root, name + '-authorization.json');
      const account = immediateAccount(scenario.read, scenario.commit);
      const writes = originalProfile.writes.filter((write: {resource: string}) =>
        write.resource === 'Test_Record__c');
      assert.equal(writes.length, 1);
      const configuration = {...originalProfile, publicationPath: publication, writes};
      await writeFile(profile, canonicalJson({...configuration,
        accountConfigurationWire: immediateAccount('allow', scenario.commit)}));
      await writeFile(authorization, JSON.stringify(scenario.unsigned
        ? {accountConfiguration: account}
        : {...originalAuthorization, accountConfiguration: account}));
      const environment: ProfileEnvironment = {...effectEnvironment, ACTQL_LOCAL_STATE_DIR: directory,
        ACTQL_LOCAL_EFFECT_PROFILE: profile, PACKED_EFFECT_AUTHORIZATION: authorization,
        PACKED_EFFECT_PUBLICATION: publication, PACKED_RCE_TRANSPORT: transport,
        NODE_EXTRA_CA_CERTS: join(root, 'org.crt')};
      delete environment.ACTQL_LOCAL_SOURCE_PROFILE;
      await runChild('publish-effect.mjs', environment);
      const beforeAdoption = server.seen.length;
      const adopted = await adoptPackedEffect(environment, configuration, publication, account);
      assert.equal(server.seen.length, beforeAdoption, name + ': adoption contacts no provider');
      if (scenario.unsigned) {
        const config = JSON.parse(await readFile(join(directory, 'source', 'config.json'), 'utf8'));
        const installed = JSON.parse(await readFile(join(directory, 'source', config.account_config), 'utf8'));
        assert.deepEqual(config.native.local.effect_review_readers, []);
        assert.equal(installed.entries.some((entry: {entry_id: string}) => entry.entry_id === 'reviewer-run'), false);
      }
      server.target.name = 'prior-name';
      server.target.loseReply = scenario.name === 'lost-reply';
      server.target.previewChange = scenario.name === 'preview-changed'
        ? {targetId: immediateTargetIds[1], readPreview: false} : undefined;
      const before = server.seen.length;
      const submit = scenario.read === 'deny' ? ['immediate-submit', 'target-denied'] : ['immediate-submit'];
      const live = JSON.parse((await runChild('effect-run.mjs', adopted, submit)).trim());
      const requests = server.seen.slice(before).map(request => `${request.method} ${request.path}`);
      console.log('packed immediate Effect ' + name + ' ' + JSON.stringify({
        status: live.status, checkpoints: live.checkpoints, error: live.error,
        nextAction: live.nextAction, resultAvailable: live.resultAvailable, physicalStop: live.physicalStop,
        requests,
      }));
      const after = server.seen.length;
      const reopen = scenario.read === 'deny' ? ['immediate-reopen', 'target-denied']
        : scenario.name === 'lost-reply' ? ['immediate-reopen', 'reconcile'] : ['immediate-reopen'];
      const cold = JSON.parse((await runChild('effect-run.mjs', adopted, reopen)).trim());
      const coldRequests = server.seen.length - after;
      console.log('packed immediate Effect reopened ' + name + ' ' + JSON.stringify({
        status: cold.status, providerRequests: coldRequests,
      }));
      assert.equal(live.status, scenario.status, name);
      assert.deepEqual(requests, scenario.requests, name);
      if (scenario.status === 'succeeded') {
        if (!scenario.unsigned) assert.equal(live.checkpoints, 0, name);
        assert.equal(live.physicalStop, 'confirmed', name);
        assert.deepEqual(live.rows, immediateTargetIds.map(id => ({id})), name);
      } else {
        assert.equal(live.resultAvailable, false, name);
        if (scenario.status === 'failed') {
          assert.equal(live.physicalStop, 'confirmed', name);
          assert.equal(live.error, scenario.error, name);
        } else if (scenario.status === 'not_accepted') {
          assert.equal(live.error, scenario.error, name);
        } else {
          assert.deepEqual(live.nextAction, {kind: 'reconcile', effects: ['save_0']}, name);
        }
      }
      assert.notEqual(cold.pid, live.pid, name + ': cold attach opens another process');
      assert.deepEqual(cold, {...live, pid: cold.pid}, name);
      assert.equal(coldRequests, 0, name + ': cold attach contacts no provider');
    }
    const mismatches: unknown[] = [];
    for (const transport of ['local', 'https']) for (const scenario of cases) {
      try {
        await checkScenario(transport, scenario);
      } catch (cause) {
        mismatches.push(new Error(transport + ' ' + scenario.name, {cause}));
      }
    }
    if (mismatches.length > 0) throw new AggregateError(mismatches, 'Immediate Effect public outcomes differed');
  }
  function observeCliProvider() {
    const start = server.seen.length;
    const providerCalls = () => server.seen.slice(start);
    return {providerCalls, modelRequests: server.modelRequests,
      writes: () => providerCalls().filter(item => item.method === 'PATCH').map(item => ({
        id: item.path.split('/').at(-1), body: JSON.parse(item.body!),
      }))};
  }

  function modelSiteView() {
    const view = published.declared.evidence_schemas.map(wire => JSON.parse(wire))
      .find(view => view.source_ref === 'connector://crm-main/Test_Record__c#records');
    assert(view);
    return view;
  }

  // INFER publishes an external response. Keep the source's classification
  // on its input evidence without attributing it to the response.
  function modelPublicationPolicy(data: string[], responses: string[]) {
    return canonicalJson({version: 'actql-effective-data-policy/0.1',
      classification: 'unknown', unknown_provenance: true,
      source_data_policy_cids: data.sort(), source_response_policy_cids: responses.sort()});
  }

  function siteModelPolicy(includesFile = false) {
    const view = modelSiteView();
    const file = includesFile ? nativeFileModelEffectPolicy().modelRawDataPolicy : undefined;
    const siteResponse = contentCid({version: 'actql-source-response-policy/0.1',
      classification: view.data_classification, minimum_classification: null,
      source_data_policy_cid: view.source_data_policy_cid, source_ref: view.source_ref,
      source_view_contract_cid: view.source_view_contract_cid});
    return modelPublicationPolicy(
      [view.source_data_policy_cid, ...(file?.source_data_policy_cids ?? [])],
      [siteResponse, ...(file?.source_response_policy_cids ?? [])]);
  }

  function retainedModelApprovalSource(directory: string, runDefinitionCid: string) {
    const originals = readModelApprovalSourceReservations(directory, runDefinitionCid);
    assert.equal(originals.length, 1);
    const [original] = originals;
    assert.equal(original.slot, 0);
    assert(typeof original.heldBytes === 'number' && original.heldBytes > 0);
    assert.equal(original.reservedBytes, original.heldBytes);
    assert.equal(original.reservedObjects, 1);
    return original;
  }

  let cliModelAdoption: PackedCliAdoption | undefined;
  async function adoptPackedEffect(environment: ProfileEnvironment, profile: object,
    publicationPath: string, accountWire: string, storeObjects?: number,
    sources?: AdoptedDuckDbSources, sourceDataPolicy?: string, mixed?: MixedInput,
    modelFixture?: {input: 'site' | 'literal' | 'file-http'; resultNames: string[]}) {
    const effectDirectory = environment.ACTQL_LOCAL_STATE_DIR;
    const artifactDirectory = sourceAdoption.artifactDirectory;
    const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
    const graph = environment.PACKED_GRAPH_ROWS !== undefined;
    // The preceding Effect publishes answer even when the next adoption uses the Site Model.
    const fileHttpModel = modelFixture?.input === 'file-http';
    const siteModel = environment.PACKED_MODEL_SITE_ONLY === '1' || modelFixture?.input === 'site' || fileHttpModel;
    const declaredFile = mixed === 'file' || fileHttpModel;
    const modelApprovalTargets = (sources !== undefined || siteModel) &&
      environment.PACKED_MODEL_APPROVAL === '1';
    const configuration = sources
      ? (await writeNativeDuckDbSources(sources, join(root, 'node_modules/@actql/local-node'),
        join(root, 'package.json'), artifactDirectory)).configurationDirectory
      : await writeFiniteValuesOperatorFixture({artifactDirectory, artifact,
        directory: effectDirectory, configuredHttps: true, resultName: 'answer', storeObjects,
        ...(environment.PACKED_EFFECT_APPLICATION_RETAINED_BYTES === undefined ? {} : {
          requestMemory: {retainedBytes: Number(environment.PACKED_EFFECT_APPLICATION_RETAINED_BYTES),
            executionBytes: 536_870_912},
        }),
        ...(modelFixture ? {resultNames: modelFixture.resultNames} :
          graph || siteModel ? {resultNames: ['classified', 'updates']} : {})});
    // A declared File supplies its own View at Check. Only an installed
    // HTTP reader adds the published Site material to the runtime.
    if (modelApprovalTargets && mixed !== 'file') {
      assert(sourceDataPolicy !== undefined);
      const environmentPath = join(configuration, 'environment.json');
      const resident = await readFile(environmentPath, 'utf8');
      // The resident fixture has already bound its own acquisition evidence.
      // Site Catalog members keep the independent published evidence.
      await writeFile(environmentPath,
        combineSourceFixtureEnvironments(resident, resident, sourceAdoption.environment));
    }
    const sourceFreeModel = graph || modelFixture?.input === 'literal' || environment.PACKED_IMMEDIATE_AFTER_APPROVAL === '1' &&
      environment.PACKED_MODEL_APPROVAL === '1';
    const model = sourceFreeModel || sourceDataPolicy !== undefined ? await preparePackedCompositionModel({
      project: configuration, principal, origin: server.origin, certPath: join(root, 'org.crt'),
      runtimeSha256: artifact.localRuntime.sha256, sourceDataPolicy, twice: environment.PACKED_MODEL_APPROVAL_TWICE === '1',
      inlineSource: environment.PACKED_MODEL_INLINE_SOURCE === '1',
    }) : undefined;
    if (graph && environment.PACKED_GRAPH_POLICY === 'absent') {
      const path = join(configuration, 'run-installation.json');
      const run = JSON.parse(await readFile(path, 'utf8'));
      assert(run.native.run.source_free, 'the positive finite profile includes its original Result Policy');
      delete run.native.run.source_free;
      await writeFile(path, canonicalJson(run));
    }
    const operatorHome = effectDirectory + '-operator';
    const operatorConfiguration = join(operatorHome, '.config', 'actql');
    await mkdir(operatorConfiguration, {recursive: true, mode: 0o700});
    await writeFile(join(operatorConfiguration, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
    const hostConfig = join(configuration, 'config.json');
    const config = JSON.parse(await readFile(hostConfig, 'utf8'));
    const accountPath = join(configuration, 'account.json');
    const finite = JSON.parse(await readFile(accountPath, 'utf8'));
    const {entries} = JSON.parse(accountWire);
    const site = sourceAdoption.site;
    const issuer = site.credentialAuthorityId;
    const connection = config.native.local.connection;
    const attestation = 'key/initial-host-attestation';
    const permission = residentSourceFixturePermission;
    const {reviewReaders: authoredReviewReaders} = JSON.parse(await readFile(
      environment.PACKED_EFFECT_AUTHORIZATION ?? join(root, 'authorization.json'), 'utf8'));
    const reviewReaders: string[] = authoredReviewReaders ?? [];
    assert.deepEqual(reviewReaders, authoredReviewReaders === undefined ? [] : [principal]);
    if (declaredFile) {
      entries.push({...permission('read-drive-files', 'files', 'read'), connection: {any_of: ['drive']}});
    }
    if (model) {
      for (const [index, {task}] of model.models.entries()) {
        const connection = {any_of: [task.connector_id]};
        const suffix = index === 0 ? '' : '-' + index;
        entries.push(
          {...permission('a-fixture-model' + suffix, task.contract_cid!, 'infer'), connection,
            outcome: environment.PACKED_MODEL_APPROVAL === '1' ? 'delegate' : 'allow'},
          {...permission('model-raw' + suffix, task.contract_cid!, 'model_raw_capture'), connection},
        );
      }
      entries.push(permission('model-issuer', 'credential/' + model.authorization.issuer, 'issue'));
      config.native.check_environment.evidence_bundle_cid = model.environmentCid;
      config.native.local.model_http_installations = model.models.map(item => item.installation);
      config.native.local.model_authorization_file = model.authorization.file;
      config.native.local.installation_files.push(...model.models.flatMap(item => item.files), ...model.authorization.files);
    }
    const ownerEntries = [
      ...finite.entries,
      ...entries,
      ...(authoredReviewReaders === undefined ? [] : [permission('reviewer-run', 'run', 'resolve')]),
      permission('host-attestation', attestation, 'sign'),
      permission('effect-issuer', 'credential/' + issuer, 'issue'),
    ].map((entry: ReturnType<typeof permission>) => ({...entry, principal: {any_of: [principal]}}));
    if (model) {
      ownerEntries.push({...permission('model-attest', 'key/' + model.authorization.hostKey, 'sign'),
        principal: {any_of: [model.authorization.attester]}});
    }
    const targetReadHttps = environment.PACKED_TARGET_READ_COMBINED === '1' && environment.PACKED_RCE_TRANSPORT === 'https';
    if (targetReadHttps) {
      assert(authoredReviewReaders !== undefined);
      const reader = admissionReviewReader;
      reviewReaders.push(reader);
      ownerEntries.push({...permission('target-review-reader', 'run', 'read'),
        principal: {any_of: [reader]}, connection: {any_of: [connection]}});
    }
    const adoptingAccount = canonicalJson({...finite, entries:
      ownerEntries.toSorted((left, right) => left.entry_id.localeCompare(right.entry_id))});
    const effectFiles = {profile_file: 'effect.json', site_file: 'site.json',
      publication_file: 'effect-publication.json', issuer_file: 'effect-issuer.json'};
    config.native.local.principal = principal;
    config.native.local.effect_http_installation = effectFiles;
    config.native.local.effect_review_readers = reviewReaders;
    // Host custody attestation and Checkpoint resolution use separate grants.
    config.native.local.initial_host_signing = {principal, connection, resource: attestation};
    config.native.local.installation_files = [...config.native.local.installation_files,
      ...Object.values(effectFiles), 'host.json'].sort();
    if (declaredFile) {
      const {files} = nativeFileModelEffect('model-task:composition-risk.v1');
      const connections = JSON.parse(files['connectors.json']);
      connections.connections = {drive: connections.connections.drive};
      const drive = JSON.parse(files['mock/catalog.json']).connections.drive;
      const data = JSON.parse(files['mock/data.json']).drive;
      const [sample] = data.files.rows;
      data.files.rows = [1, 2, 4].map(i => ({...sample, id: String(i), notes: 'record-' + i}));
      const path = join(effectDirectory, 'rows.json');
      await writeFile(path, canonicalJson({drive: data}), {flag: 'wx'});
      const source = {kind: 'declared_file', data_file: path,
        connections: canonicalJson(connections), catalog: canonicalJson({connections: {drive}})};
      if (fileHttpModel) {
        const file = 'source-installation.json';
        await writeFile(join(configuration, file), canonicalJson({
          version: 'actql-config/0.1', native: {source},
        }), {flag: 'wx', mode: 0o600});
        config.native.local.source_file = file;
        config.native.local.installation_files.push(file);
      } else {
        config.native.source = source;
      }
    }
    if (modelApprovalTargets && mixed !== 'file') {
      // The checked UPDATE keeps the original adopted Site and Mapping. The
      // mixed HTTP case also reads the published Site.
      const sourceFile = 'salesforce-source-publication.json';
      const queryAliases = Object.entries({Test_Record__c: 'crm.TestRecord',
        Other_Record__c: 'crm.OtherRecord'}).map(([resource, name]) => {
        const sourceRef = `connector://crm-main/${resource}#records`;
        const snapshot = published.declared.evidence_schemas.map(wire => JSON.parse(wire)).find(
          view => view.source_ref === sourceRef);
        assert(snapshot, 'Select the exact published Source View for the target alias');
        return {name, sourceRef,
          sourceViewContractCid: snapshot.source_view_contract_cid,
          schemaContractCid: snapshot.carrier_schema_contract_cid};
      });
      if (siteModel) {
        assert.equal(sources, undefined);
        if (!fileHttpModel) config.native.local.source_file = 'config.json';
      }
      config.native.source = {kind: 'https_site', site_file: effectFiles.site_file,
        profile_wire: JSON.stringify({...sourceAdoption.profile, queryAliases,
          accountConfigurationWire: adoptingAccount,
          siteProfilePath: join(configuration, effectFiles.site_file),
          publicationPath: join(configuration, sourceFile)})};
      config.native.local.installation_files.push(sourceFile);
      config.native.local.installation_files.sort();
      await writeFile(join(configuration, sourceFile), savedPublication, {flag: 'wx', mode: 0o600});
    }
    const retainedPath = join(configuration, 'read-installation.json');
    const retained = JSON.parse(await readFile(retainedPath, 'utf8'));
    retained.native.result_read.principal = principal;
    if (siteModel) {
      // Use the acquired Result's effective policy from the same accepted Run.
      const {data_policy_cids: _, ...resultRead} = retained.native.result_read;
      retained.native.result_read = {...resultRead, accepted_run_policy: true};
    }
    const writeConfiguration = (file: string, value: object) =>
      writeFile(join(configuration, file), canonicalJson(value), {mode: 0o600});
    await Promise.all([
      writeFile(hostConfig, canonicalJson(config)), writeFile(accountPath, adoptingAccount, {mode: 0o600}),
      writeFile(retainedPath, canonicalJson(retained)),
      writeConfiguration(effectFiles.site_file, site),
      copyFile(publicationPath, join(configuration, effectFiles.publication_file)),
      writeConfiguration(effectFiles.profile_file, {...profile,
        accountConfigurationWire: adoptingAccount, siteProfilePath: join(configuration, effectFiles.site_file),
        publicationPath: join(configuration, effectFiles.publication_file)}),
      writeConfiguration(effectFiles.issuer_file, {version: 'actql-config/0.1', native: {
        credential_issuer: {enabled: true, issuer_authority: issuer, principal, connection,
          max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'},
      }}),
    ]);
    const adoptedEffectEnvironment: ProfileEnvironment = {...environment, HOME: operatorHome, PACKED_ADOPTED_EFFECT: '1',
      ...(sources ? {PACKED_ADOPTED_DUCKDB: '1'} : {}),
      ACTQL_LOCAL_EFFECT_PROFILE: undefined, ACTQL_LOCAL_SOURCE_PROFILE: undefined};
    const requestsBefore = server.seen.length;
    const modelTrace = join(root, 'model-calls.jsonl');
    const modelBefore = graph ? await readFile(modelTrace, 'utf8') : undefined;
    const adoptionReply = await adoptNativeLocalForTest({runtime: artifactDirectory, directory: effectDirectory,
      configurationDirectory: configuration, environment: {...process.env, ...adoptedEffectEnvironment},
      initializeSigning: true});
    if (modelApprovalCliOnly && (modelApprovalTargets || modelFixture !== undefined)) {
      assert.equal(cliModelAdoption, undefined);
      const adopted = JSON.parse(adoptionReply);
      assert.equal(adopted.kind, 'local_host_adopted');
      assert.equal(adopted.mode, 'local');
      assert.equal(adopted.accountId, config.native.local.account_id);
      const directory = await realpath(config.native.local.state_parent);
      assert.equal(directory, await realpath(effectDirectory));
      assert.equal(config.native.local.state_name, localSqliteFormat.storeLocation.stateDirectory);
      cliModelAdoption = {directory, configurationDirectory: await realpath(configuration),
        accountConfigurationCid: adopted.accountConfigurationCid, adoptionCid: adopted.adoptionCid};
    }
    if (graph) {
      assert.equal(server.seen.length, requestsBefore, 'Graph adoption performs no Salesforce I/O');
      assert.equal(await readFile(modelTrace, 'utf8'), modelBefore, 'Graph adoption makes no Model request');
    }
    return adoptedEffectEnvironment;
  }

  async function adoptDuckDbComposition(environment: ProfileEnvironment, {
    filenames = 'composition-databases.json', model = false, delegateSource = false, chain, broad = false, mixed, selected,
    publication = join(root, 'effect-publication.json'), profile = coinstalledProfile,
    configuredHttps = environment.PACKED_RCE_TRANSPORT === 'https',
  }: {
    filenames?: string; model?: boolean; delegateSource?: boolean; chain?: 'distinct' | 'repeat' | 'cancel' | 'revoke';
    broad?: boolean; mixed?: MixedInput; selected?: 'file' | 'resident';
    publication?: string; profile?: object; configuredHttps?: boolean;
  } = {}) {
    assert(duckDbComposition);
    const directory = environment.ACTQL_LOCAL_STATE_DIR;
    const databases = JSON.parse(await readFile(join(root, filenames), 'utf8'));
    const [left, right] = duckDbComposition.sources;
    const sourceRefs = chain === 'repeat' ? [left] : [left, right];
    const acquire = (side: 'left' | 'right', sourceRef: string): AdoptedDuckDbSources['sources'][number] => ({
      database: databases[side], schema: 'main', table: 'records', alias: side + '_records', sourceRef,
      acquisitionPlanning: {policy: 'priority',
        priority: broad ? ['broadQuery', 'nativeQuery'] : ['nativeQuery', 'broadQuery']},
    });
    const account = JSON.parse(await readFile(environment.PACKED_EFFECT_AUTHORIZATION ??
      join(root, 'authorization.json'), 'utf8'));
    const adoptedDatabases = join(root, basename(directory) + '-databases.json');
    await writeFile(adoptedDatabases, JSON.stringify({
      left: join(directory, basename(databases.left)),
      right: join(directory, basename(chain === 'repeat' ? databases.left : databases.right)),
    }));
    return adoptPackedEffect({...environment, PACKED_COMPOSITION_DATABASES: adoptedDatabases},
      profile, publication, account.accountConfiguration, undefined, {
        directory, sources: mixed ? [acquire('right', right)] : chain === 'repeat'
          ? [acquire('left', left)] : [acquire('left', left), acquire('right', right)],
        checkedEnvironment: mixed ? duckDbComposition.rightEnvironment
          : chain === 'repeat' ? duckDbComposition.leftEnvironment : duckDbComposition.checkedEnvironment,
        capacity: duckDbComposition.capacity,
        configuredHttps,
        standardResultStore: true, resultNames: ['answer', 'classified', 'updates'],
        ...(delegateSource || chain ? {delegatedSource: {
          sourceRefs: chain ? sourceRefs : [right], answeringAuthority: principal,
        }, selectDuckDbCompute: true, cancellation: chain === 'cancel'} : {}),
      }, model ? duckDbComposition.sourceDataPolicy(mixed, selected) : undefined, mixed);
  }

  if (immediateEffectOnly) {
    await checkImmediateEffects();
    if (normalRelease !== undefined) {
      await normalRelease.verifyUnchanged();
      auditPackedPackages(root, normalRelease.manifest.cohort.packages);
    }
    passed = true;
    break acceptance;
  }
  type EffectCapacityRequirements = {previewBytes: number; applicationBytes: number};
  type EffectCapacityCase = {kind: 'probe'} |
    {kind: 'exact' | 'short'; retainedBytes: number; requirements: EffectCapacityRequirements};
  async function checkEffectCapacity(scenario: EffectCapacityCase): Promise<EffectCapacityRequirements | undefined> {
    const probe = scenario.kind === 'probe';
    const measure = scenario.kind === 'short' ? [] : ['measure-effect-capacity'];
    const profile = JSON.parse(await readFile(join(root, 'effect.json'), 'utf8'));
    const writes = profile.writes.filter((write: {resource: string}) =>
      write.resource === 'Test_Record__c');
    assert.equal(writes.length, 1);
    const caseName = `effect-capacity-${scenario.kind}`;
    const directory = join(root, caseName);
    const publicationPath = join(root, caseName + '-publication.json');
    const profilePath = join(root, caseName + '-effect.json');
    const selectedProfile = {...profile, writes, publicationPath};
    await writeFile(profilePath, canonicalJson(selectedProfile));
    const environment: ProfileEnvironment = {...effectEnvironment, ACTQL_LOCAL_STATE_DIR: directory,
      PACKED_EFFECT_APPLICATION_RETAINED_BYTES: probe ? undefined : String(scenario.retainedBytes),
      PACKED_EFFECT_PUBLICATION: publicationPath,
      ACTQL_LOCAL_EFFECT_PROFILE: profilePath};
    await runChild('publish-effect.mjs', environment);
    const adopted = await adoptPackedEffect(environment, selectedProfile, publicationPath, effectAccount);
    const before = server.seen.length;
    const patches = () => server.seen.slice(before).filter(item => item.method === 'PATCH').length;
    const previewStatus = scenario.kind === 'short' && scenario.retainedBytes < scenario.requirements.previewBytes
      ? 'failed' : 'waiting_checkpoint';
    const {retainedCapacity: observedPreview, ...submitted} = JSON.parse(await runChild('effect-run.mjs', adopted,
      ['application-capacity-submit', previewStatus, ...measure]));
    assert.equal(patches(), 0);
    const afterPreview = server.seen.length;
    const coldPreview = JSON.parse(await runChild('effect-run.mjs', adopted,
      ['application-capacity-preview-reopen', previewStatus]));
    assert.notEqual(submitted.pid, coldPreview.pid);
    assert.deepEqual(coldPreview, {...submitted, pid: coldPreview.pid, physicalStarts: 0});
    assert.equal(server.seen.length, afterPreview);
    assert.equal(patches(), 0);
    if (previewStatus === 'failed') {
      assert.equal(scenario.kind, 'short');
      assert.equal(scenario.retainedBytes, scenario.requirements.previewBytes - 1);
      console.log('packed Effect capacity ' + JSON.stringify({
        kind: scenario.kind, ...scenario.requirements, retainedBytes: scenario.retainedBytes,
        refusedAt: 'preview', physicalStop: coldPreview.physicalStop, patches: patches(), coldAdditionalStarts: 0,
      }));
      return;
    }
    const expected = scenario.kind === 'short' ? 'failed' : 'succeeded';
    const expectedPatches = scenario.kind === 'short' ? 0 : 1;
    const {retainedCapacity: applicationCapacity, ...live} = JSON.parse(await runChild('effect-run.mjs', adopted,
      ['application-capacity-answer', expected, ...measure]));
    assert.notEqual(live.pid, submitted.pid);
    if (scenario.kind === 'exact') {
      assert.equal(observedPreview, scenario.requirements.previewBytes);
      assert.equal(applicationCapacity, scenario.requirements.applicationBytes);
      assert.equal(Math.max(observedPreview, applicationCapacity), scenario.retainedBytes);
    } else if (scenario.kind === 'short') {
      assert.equal(scenario.retainedBytes, scenario.requirements.applicationBytes - 1);
    }
    assert.deepEqual(live.ref, submitted.ref);
    assert.equal(live.id, submitted.id);
    assert.equal(patches(), expectedPatches);
    const after = server.seen.length;
    const cold = JSON.parse(await runChild('effect-run.mjs', adopted, ['application-capacity-reopen', expected]));
    assert.notEqual(live.pid, cold.pid);
    assert.deepEqual(cold, {...live, pid: cold.pid, physicalStarts: 0});
    assert.equal(server.seen.length, after);
    const db = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
    try {
      const rows = db.prepare("SELECT body FROM actql_records WHERE namespace='client_runs'").all();
      assert.equal(rows.length, 1);
      const row = JSON.parse(Buffer.from(rows[0].body as Uint8Array).toString());
      const checkpoint = JSON.parse(row.checkpoint);
      assert.equal(typeof checkpoint.resolution_cid, 'string');
      assert.equal(JSON.parse(checkpoint.resume_intent).state, 'completed');
      assert.equal(JSON.parse(checkpoint.verified_wire).resolution.resolution_cid, checkpoint.resolution_cid);
      if (scenario.kind === 'short') {
        const dispatchesOrReceipts = db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace IN ('client_effect_ledger_entries', 'client_effect_row_receipt')").get();
        assert.equal(dispatchesOrReceipts?.count, 0);
      }
    } finally {
      db.close();
    }
    if (probe) {
      assert.ok(Number.isSafeInteger(observedPreview) && observedPreview > 1);
      assert.ok(Number.isSafeInteger(applicationCapacity) && applicationCapacity > 1);
    }
    console.log('packed Effect capacity ' + JSON.stringify({
      kind: scenario.kind, ...(probe
        ? {previewBytes: observedPreview, applicationBytes: applicationCapacity}
        : {...scenario.requirements, retainedBytes: scenario.retainedBytes}),
      refusedAt: scenario.kind === 'short' ? 'application' : undefined,
      physicalStop: cold.physicalStop, patches: patches(), coldAdditionalStarts: 0,
    }));
    return probe ? {previewBytes: observedPreview, applicationBytes: applicationCapacity} : undefined;
  }
  if (effectApplicationCapacityOnly) {
    // Preview and application reserve independently on the same original Run.
    const requirements = await checkEffectCapacity({kind: 'probe'});
    assert.ok(requirements);
    const retainedBytes = Math.max(requirements.previewBytes, requirements.applicationBytes);
    await checkEffectCapacity({kind: 'exact', retainedBytes, requirements});
    await checkEffectCapacity({kind: 'short', retainedBytes: retainedBytes - 1, requirements});
    if (normalRelease !== undefined) {
      await normalRelease.verifyUnchanged();
      auditPackedPackages(root, normalRelease.manifest.cohort.packages);
    }
    passed = true;
    break acceptance;
  }
  if (!ordinaryLocalOnly && !modelEntryUnknownOnly && !modelResponseTimeout && !immediateAfterApprovalOnly && !modelApprovalCliOnly) {
  await writeFile(join(root, 'effect-original-identity.mjs'), `
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {connect} from '@actql/node';
import {canonicalJson} from '@actql/sdk/host-port';
const directory = process.env.ACTQL_LOCAL_STATE_DIR;
const source = join(directory, 'source');
const openOriginal = () => connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory}});
await (await openOriginal()).close();
const configPath = join(source, 'config.json');
const configOriginal = await readFile(configPath);
const config = JSON.parse(configOriginal);
const selectedSource = JSON.parse(config.native.source.profile_wire);
const effectPath = join(source, config.native.local.effect_http_installation.profile_file);
const effectOriginal = await readFile(effectPath);
const selectedEffect = JSON.parse(effectOriginal);
for (const profile of [selectedSource, selectedEffect]) {
  const account = JSON.parse(profile.accountConfigurationWire);
  account.account_id += '-foreign';
  profile.accountConfigurationWire = canonicalJson(account);
}
config.native.source.profile_wire = JSON.stringify(selectedSource);
for (const [path, original, foreign] of [
  [configPath, configOriginal, canonicalJson(config)],
  [effectPath, effectOriginal, canonicalJson(selectedEffect)],
]) {
  try {
    await writeFile(path, foreign);
    await assert.rejects(openOriginal(), {code: 'LocalHostOpeningUnavailable'});
  } finally {await writeFile(path, original);}
  await (await openOriginal()).close();
}
console.log('identity-refused');
`);
  const beforeIdentity = server.seen.length;
  assert.equal((await runChild('effect-original-identity.mjs', coinstalledEnvironment,
    ['identity'])).trim(), 'identity-refused');
  assert.equal(server.seen.length, beforeIdentity, 'changing either adopted original makes no Salesforce request');
  console.log('packed Salesforce refused the changed Source and Effect originals without provider I/O');

  const adoptedEffectEnvironment = await adoptPackedEffect({
    ...effectEnvironment, ACTQL_LOCAL_STATE_DIR: join(root, 'adopted-effect'),
  }, coinstalledProfile, join(root, 'effect-publication.json'), effectAccount);
  assert.equal((await runChild('effect-run.mjs', adoptedEffectEnvironment,
    ['submit'])).trim(), 'held');
  assert.equal(server.seen.filter(item => item.method === 'PATCH').length, 0);
  const held = JSON.parse(await readFile(join(root, 'effect-composition-review-commit.json'), 'utf8'));
  const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
  assert.equal(held.run, ref.runDefinitionCid);
  assert.equal((await runChild('effect-run.mjs', adoptedEffectEnvironment,
    ['answer'], committedEffectApprovalExit)).trim(), '');
  assert.equal(server.seen.filter(item => item.method === 'PATCH').length, 0);

  const resumed = JSON.parse(await runChild('effect-run.mjs', adoptedEffectEnvironment, ['resume']));
  const published = JSON.parse(await readFile(join(root, 'effect-composition-publication-commit.json'), 'utf8'));
  assert.deepEqual(resumed.ref, ref);
  assert.equal(resumed.status, 'succeeded');
  assert.equal(resumed.physicalStop, 'confirmed');
  assert.notEqual(resumed.pid, held.pid);
  assert.deepEqual([published.run, published.checkpoint, published.preview, published.owner, published.pid],
    [held.run, held.checkpoint, held.preview, held.owner, resumed.pid]);
  // Each row of each Resource once.
  assert.deepEqual(server.seen.filter(item => item.method === 'PATCH')
    .map(item => item.path.split('/').slice(-2).join('/')).sort(),
  ['Other_Record__c', 'Test_Record__c'].flatMap(resource =>
    ['a00000000000001', 'a00000000000002'].map(id => `${resource}/${id}`)));
  const beforeCold = server.seen.length;
  const cold = JSON.parse(await runChild('effect-run.mjs', adoptedEffectEnvironment, ['recheck']));
  assert.notEqual(cold.pid, resumed.pid);
  assert.deepEqual(cold, {...resumed, pid: cold.pid});
  assert.equal(server.seen.length, beforeCold, 'cold Result read makes no provider request');
  console.log('packed public Client Effect approval, restart, write and ' +
    'Named Result passed');
  }

  // Independent Values→Effect target-read acceptance. Reuse this installation
  // and its packed public driver, but every phase owns a fresh Host process.
  async function checkEffectCommitRefusal() {
    const account = JSON.parse(effectAccount);
    const denied = canonicalJson({...account, entries: account.entries.map(
      (entry: {entry_id: string; outcome: string}) => entry.entry_id === 'effect-commit'
        ? {...entry, outcome: 'deny'} : entry)});
    const originalProfile = JSON.parse(await readFile(join(root, 'effect.json'), 'utf8'));
    const signed = JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8'));
    const authorization = join(root, 'commit-refusal-authorization.json');
    await writeFile(authorization, JSON.stringify({...signed, accountConfiguration: denied}));
    for (const transport of ['local', 'https']) {
      childBoundary = {source: 'effect-commit-refusal', protocol: transport};
      const directory = join(root, 'commit-refusal-' + transport);
      const publication = join(root, 'commit-refusal-' + transport + '-publication.json');
      const profile = join(root, 'commit-refusal-' + transport + '-effect.json');
      const writes = originalProfile.writes.filter((write: {resource: string}) =>
        write.resource === 'Test_Record__c');
      assert.equal(writes.length, 1);
      await writeFile(profile, canonicalJson({...originalProfile, writes,
        accountConfigurationWire: denied, publicationPath: publication}));
      const environment: ProfileEnvironment = {...effectEnvironment, ACTQL_LOCAL_STATE_DIR: directory,
        ACTQL_LOCAL_EFFECT_PROFILE: profile, PACKED_EFFECT_AUTHORIZATION: authorization,
        PACKED_EFFECT_PUBLICATION: publication, PACKED_RCE_TRANSPORT: transport,
        NODE_EXTRA_CA_CERTS: join(root, 'org.crt')};
      delete environment.ACTQL_LOCAL_SOURCE_PROFILE;
      await runChild('publish-effect.mjs', environment);
      const adopted = await adoptPackedEffect(environment, {...originalProfile, writes}, publication, denied);
      server.target.name = 'prior-name';
      const before = server.seen.length;
      const live = JSON.parse((await runChild('effect-run.mjs', adopted, ['commit-refusal-submit'])).trim());
      const after = server.seen.length;
      assert.equal(live.status, 'failed');
      const cold = JSON.parse((await runChild('effect-run.mjs', adopted, ['commit-refusal-reopen'])).trim());
      assert.notEqual(cold.pid, live.pid);
      assert.deepEqual(cold, {...live, pid: cold.pid}, 'cold attach reads the same failed Run');
      assert.equal(server.seen.length - after, 0, 'observing the failed Run makes no provider request');
      const targetPath = '/services/data/v62.0/sobjects/Test_Record__c/';
      assert.deepEqual(server.seen.slice(before, after)
        .map(request => `${request.method} ${request.path}`).sort(),
      ['a00000000000001', 'a00000000000002', 'describe'].map(path => `GET ${targetPath}${path}`),
      'Commit denial preserves the original Target Read and prevents dispatch');
      assert.equal(live.error, 'ACTQL_E_ACCOUNT_DENIED');
      console.log(`packed Effect Commit refusal survives cold attach (${transport}): failed, target GET 3, PATCH 0, cold requests 0`);
    }
  }
  if (effectCommitRefusalOnly || process.argv.length === 2) {
    await checkEffectCommitRefusal();
    if (effectCommitRefusalOnly) {
      if (normalRelease !== undefined) {
        await normalRelease.verifyUnchanged();
        auditPackedPackages(root, normalRelease.manifest.cohort.packages);
      }
      passed = true;
      break acceptance;
    }
  }
  const targetReadCases = targetReadModes.flatMap(mode =>
    ['local', 'https'].map(transport => ({mode, transport})));
  if (targetReadFreshOnly) {
    await writeFile(join(root, 'publish-fresh-connectors.mjs'), `
import assert from 'node:assert/strict';
import {access} from 'node:fs/promises';
import {join} from 'node:path';
import {publishEffect, publishSource} from '@actql/local-node';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens} from './model-resource-cut.fixture.mjs';
const root = process.env.ACTQL_LOCAL_STATE_DIR;
const verifyOpens = observeLegacyModelDatabaseOpens();
try {
  if (process.env.ACTQL_LOCAL_SOURCE_PROFILE !== undefined) {
    assert.match((await publishSource()).declared.catalog_cid, /^sha256:[0-9a-f]{64}$/u);
  }
  const published = await publishEffect();
  assert.equal(published.mappings.length, 2);
  await assertNoLegacyModelDatabases(root);
  await assert.rejects(access(join(root, 'state', 'client.sqlite3')), {code: 'ENOENT'});
  console.log('published-before-open');
} finally {verifyOpens();}
`);
  }
  const adoptTargetRead = (environment: ProfileEnvironment, storeObjects = 12) =>
    adoptPackedEffect({...environment, PACKED_EFFECT_AUTHORIZATION: join(root, 'target-read-authorization.json')},
      coinstalledProfile, join(root, 'effect-publication.json'), targetReadAccount, storeObjects);
  const targetPaths = targetReadApprovalExpected.writes.map(({target}: {target: string}) =>
    '/services/data/v62.0/sobjects/' + target) as string[];
  const descriptions = [...new Set(targetPaths.map(path => path.slice(0, path.lastIndexOf('/')) + '/describe'))];
  function assertTargetReads(calls: RequestTrace[]) {
    assert.deepEqual(calls.map(({method, path}) => method + ' ' + path).sort(),
      [...descriptions, ...targetPaths].map(path => 'GET ' + path).sort(),
      'each delegated member supplies its Describe and both original targets');
  }
  if (targetReadApprovalEnabled) for (const {mode, transport} of targetReadCases) {
    const targetReadCombined = mode !== 'legacy';
    childBoundary = {source: 'target-read', protocol: transport};
    server.target.name = 'prior-name';
    let environment: ProfileEnvironment = {...effectEnvironment, PACKED_RCE_TRANSPORT: transport,
      PACKED_TARGET_READ_APPROVAL: '1', PACKED_TARGET_READ_COMBINED: targetReadCombined ? '1' : '0',
      NODE_EXTRA_CA_CERTS: join(root, 'org.crt'),
      ACTQL_LOCAL_EFFECT_PROFILE: undefined,
      ACTQL_LOCAL_STATE_DIR: join(root, 'target-read-' + mode + '-' + transport)};
    delete environment.ACTQL_LOCAL_SOURCE_PROFILE;
    if (targetReadFreshOnly) {
      if (mode === 'published-source-effect') environment.ACTQL_LOCAL_SOURCE_PROFILE = join(root, 'source.json');
      const publishing = {...environment, ACTQL_LOCAL_EFFECT_PROFILE: join(root, 'effect.json')};
      assert.equal((await runChild('publish-fresh-connectors.mjs', publishing)).trim(), 'published-before-open');
      if (mode === 'published-source-effect') {
        assert.equal((await runChild('effect-run.mjs', environment, ['target-source-read'])).trim(), 'source-read');
      }
    }
    const beforeAdopt = server.seen.length;
    // Three approvals each hold a checkpoint, continuation and review. The
    // capture, preview and private Result remain held while saving the public Result.
    environment = await adoptTargetRead(environment, 13);
    assert.equal(server.seen.length, beforeAdopt, 'adopting without running performs no provider I/O');
    if (mode === 'combined') {
      assert.equal((await runChild('effect-run.mjs', environment, ['target-seed-root'])).trim(), 'combined-root-ready');
      assert.equal(server.seen.length, beforeAdopt, 'opening without starting performs no provider I/O');
      assert.equal((await stat(join(environment.ACTQL_LOCAL_STATE_DIR, 'state', 'client.sqlite3'))).isFile(), true);
    }
    const before = server.seen.length;
    const approvalPhases = [
      ['submit', [], 'held'], ['target-answer', ['0'], 'approved'],
      ['target-resume', ['1'], 'held'], ['target-answer', ['1'], 'approved'],
      ['target-resume', ['2'], 'held'], ['answer', [], 'approved'],
    ] as const;
    const phases = [...approvalPhases, ['resume', [], 'published'], ['recheck', [], 'published']] as const;
    let publishedTarget: {pid: number; run: string; status: string; physicalStop: string; ref: unknown} | undefined;
    let publishedReceipts: ReturnType<typeof readCommittedEffectReceipts> | undefined;
    async function runPhase(env: ProfileEnvironment, start: number, [step, args, expected]: typeof phases[number]) {
      if (step === 'answer' || (step === 'target-answer' && args[0] === '1')) {
        await runChild('effect-run.mjs', env, [step, ...args], committedEffectApprovalExit);
      } else {
        const offset = server.seen.length;
        try {
          const observed = (await runChild('effect-run.mjs', env, [step, ...args])).trim();
          if (step === 'resume' || step === 'recheck') {
            const publication = JSON.parse(observed) as NonNullable<typeof publishedTarget>;
            const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
            assert.deepEqual(publication.ref, ref);
            assert.equal(publication.status, 'succeeded');
            assert.equal(publication.physicalStop, 'confirmed');
            const receipts = readCommittedEffectReceipts(env.ACTQL_LOCAL_STATE_DIR, ref.runDefinitionCid);
            assert.equal(receipts.length, targetPaths.length);
            for (const {body} of receipts) {
              assert.ok(body instanceof Uint8Array);
              assert.equal(JSON.parse(Buffer.from(body).toString('utf8')).typed_outcome.state, 'applied');
            }
            if (step === 'resume') {
              publishedTarget = publication;
              publishedReceipts = receipts;
            } else {
              assert.ok(publishedTarget);
              assert.notEqual(publication.pid, publishedTarget.pid);
              assert.deepEqual(publication, {...publishedTarget, pid: publication.pid});
              assert.deepEqual(receipts, publishedReceipts);
            }
          } else {
            assert.equal(observed, expected);
          }
        } catch (error) {
          if (step === 'resume' || step === 'recheck') {
            const attempts = server.seen.slice(offset);
            console.error('Target read failed child', step, {
              gets: attempts.filter(call => call.method === 'GET').length,
              patches: attempts.filter(call => call.method === 'PATCH').length,
            });
            try {
              const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
              console.error('Target read saved evidence', targetResumeEvidence(
                env.ACTQL_LOCAL_STATE_DIR!, ref));
            } catch { console.error('Target read saved evidence unavailable'); }
          }
          throw error;
        }
      }
      const calls = server.seen.slice(start);
      if (step === 'answer' || (step === 'target-resume' && args[0] === '2')) {
        assertTargetReads(calls);
      } else if (step !== 'resume' && step !== 'recheck') {
        assert.equal(calls.length, 0, 'every target tuple must be approved before any provider I/O');
      }
      return calls;
    }
    const targetReads = [];
    const effectWrites = [];
    const ledgerAtDispatch: number[] = [];
    let publishedLedger: string[] | undefined;
    let afterDispatch = before;
    for (const [index, phase] of phases.entries()) {
      const [step] = phase;
      const calls = await runPhase(environment, before, phase);
      targetReads.push(calls.filter(item => item.method === 'GET' && targetPaths.includes(item.path)).length);
      effectWrites.push(calls.filter(item => item.method === 'PATCH').length);
      if (step === 'resume' || step === 'recheck') {
        // Every ready member's guard is rechecked before the first PATCH.
        const firstPatch = calls.findIndex(call => call.method === 'PATCH');
        assert.ok(firstPatch >= 0);
        assertTargetReads(calls.slice(descriptions.length + targetPaths.length, firstPatch));
        assert.ok(calls.slice(firstPatch).every(call => call.method === 'PATCH'));
        if (step === 'recheck') assert.equal(server.seen.length, afterDispatch, 'cold Result adds no requests');
        else afterDispatch = server.seen.length;
      }
      assert.equal(effectWrites[index], targetReadApprovalExpected.effectWriteCounts[index]);
      if (targetReadCombined && ['answer', 'resume', 'recheck'].includes(step)) {
        const journal = new DatabaseSync(join(environment.ACTQL_LOCAL_STATE_DIR, 'state', 'client.sqlite3'),
          {readOnly: true});
        try {
          const ledger = journal.prepare(
            "SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_effect_ledger_entries' ORDER BY record_key"
          ).all().map(row => String(row.wire));
          ledgerAtDispatch.push(ledger.length);
          if (step === 'answer') {
            // The committed answer is still unclaimed. Preparing a row belongs to dispatch.
            assert.deepEqual(ledger, []);
          } else if (step === 'resume') {
            const entries = ledger.map(wire => JSON.parse(wire));
            const items = new Set(entries.map(entry => entry.logical_item_locator_cid));
            assert.equal(items.size, targetPaths.length);
            for (const item of items) {
              assert.deepEqual(entries.filter(entry => entry.logical_item_locator_cid === item)
                .map(entry => entry.state).sort(), ['applied', 'dispatching', 'prepared']);
            }
            publishedLedger = ledger;
          } else assert.deepEqual(ledger, publishedLedger, 'cold Result retains the entire dispatch ledger');
        } finally {journal.close();}
      }
    }
    assert.deepEqual(server.seen.slice(before).filter(item => item.method === 'PATCH')
      .map(item => ({target: item.path.split('/').slice(-2).join('/'), body: JSON.parse(item.body!)}))
      .sort((a, b) => a.target.localeCompare(b.target)), targetReadApprovalExpected.writes);
    console.log('packed Effect target-read approval acceptance ' + JSON.stringify({
      transport, rootKind: targetReadFreshOnly ? mode : targetReadCombined ? 'retained-combined' : 'fresh',
      phases: phases.map(([step]) => step), targetReads, effectWrites,
      appliedReceipts: publishedReceipts?.length, physicalStop: publishedTarget?.physicalStop,
      ...(targetReadCombined ? {legacyDatabaseOpens: 0, ledgerAtDispatch} : {}),
      expected: 'effect-target-read-approval.expected.json'}));
    if (mode === 'combined' && transport === 'local') {
      // Change only the provider's Name after the original approval COMMIT.
      // A fresh process must refuse its old guard without dispatching a write.
      const start = server.seen.length;
      const changed = await adoptTargetRead({...environment,
        ACTQL_LOCAL_STATE_DIR: environment.ACTQL_LOCAL_STATE_DIR + '-changed'});
      for (const phase of approvalPhases) await runPhase(changed, start, phase);
      server.target.name = 'changed-after-preview';
      const approved = server.seen.length;
      const failed = JSON.parse(await runChild('effect-run.mjs', changed, ['target-changed-resume']));
      const checked = server.seen.slice(approved);
      assert.equal(checked.length, 2);
      const guard = checked[1].path;
      assert.ok(targetPaths.includes(guard));
      assert.deepEqual(checked.map(call => [call.method, call.path]), [
        ['GET', guard.slice(0, guard.lastIndexOf('/')) + '/describe'], ['GET', guard],
      ], 'stop at the first changed Name, before any PATCH');
      const stopped = server.seen.length;
      const cold = JSON.parse(await runChild('effect-run.mjs', changed, ['commit-refusal-reopen']));
      assert.notEqual(cold.pid, failed.pid);
      assert.deepEqual(cold, {...failed, pid: cold.pid});
      assert.equal(server.seen.length, stopped);
      server.target.name = 'prior-name';
      for (const refusal of ['expired', 'tampered'] as const) {
        let isolated: ProfileEnvironment = {...environment, PACKED_CHECKPOINT_TTL_MS: '30000',
          ACTQL_LOCAL_STATE_DIR: environment.ACTQL_LOCAL_STATE_DIR + '-' + refusal};
        const start = server.seen.length;
        isolated = await adoptTargetRead(isolated);
        assert.equal((await runChild('effect-run.mjs', isolated, ['submit'])).trim(), 'held');
        await runChild('effect-run.mjs', {...isolated, PACKED_TARGET_READ_COMMIT_CUT: '1'},
          ['target-answer', '0'], committedEffectApprovalExit);
        const databasePath = join(isolated.ACTQL_LOCAL_STATE_DIR, 'state', 'client.sqlite3');
        function countRunRevisions() {
          const reader = new DatabaseSync(databasePath, {readOnly: true});
          try { return reader.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_runs' ORDER BY record_key").all(); }
          finally { reader.close(); }
        }
        const approved = countRunRevisions();
        assert.ok(approved.length > 0);
        if (refusal === 'tampered') {
          const database = new DatabaseSync(databasePath);
          try {
            const continuation = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'effect_continuation_custody'").all();
            assert.equal(continuation.length, 1);
            const [row] = continuation;
            assert.ok(row.body instanceof Uint8Array);
            row.body[row.body.length - 1] ^= 1;
            const result = database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'effect_continuation_custody' AND record_key = ? AND revision = 0").run(row.body, row.record_key as string);
            assert.equal(result.changes, 1);
          } finally { database.close(); }
        }
        assert.equal((await runChild('effect-run.mjs', isolated, ['target-resume-' + refusal])).trim(),
          refusal === 'expired' ? 'expired-approval-refused' : 'changed-continuation-refused');
        if (refusal === 'expired') assert.deepEqual(countRunRevisions(), approved,
          'an expired approval cannot reserve a resume claim');
        assert.equal(server.seen.length, start, 'a refused cold resume performs no provider I/O');
      }
      console.log('packed cold Target read refuses expiry, a changed continuation, a different signed scope and a foreign signing key');
    }
    if (mode === 'combined') {
      const start = server.seen.length;
      const rejected = await adoptTargetRead({...environment,
        ACTQL_LOCAL_STATE_DIR: environment.ACTQL_LOCAL_STATE_DIR + '-rejected'});
      assert.equal((await runChild('effect-run.mjs', rejected, ['submit'])).trim(), 'held');
      assert.equal((await runChild('effect-run.mjs', rejected, ['target-reject'])).trim(), 'target-rejection-committed');
      assert.equal((await runChild('effect-run.mjs', rejected, ['submit', 'after-target-rejection'])).trim(), 'held');
      assert.equal((await runChild('effect-run.mjs', rejected, ['target-rejected-replay'])).trim(),
        'target-rejection-not-carried');
      assert.equal(server.seen.length, start, 'a rejected target scope does not authorize any provider I/O');
      // The first ReadAccess holds its checkpoint, continuation and review.
      // The successor needs its own holdings before the first approval can
      // be archived. Three objects fit the first Review and refuse the next.
      const storeObjects = 3;
      const capacity = await adoptTargetRead({...environment,
        ACTQL_LOCAL_STATE_DIR: environment.ACTQL_LOCAL_STATE_DIR + '-capacity'}, storeObjects);
      assert.equal((await runChild('effect-run.mjs', capacity, ['target-seed-root'])).trim(), 'combined-root-ready');
      assert.equal((await runChild('effect-run.mjs', capacity, ['submit'])).trim(), 'held');
      const database = new DatabaseSync(join(capacity.ACTQL_LOCAL_STATE_DIR, 'state', 'client.sqlite3'),
        {readOnly: true});
      try {
        const held = database.prepare("SELECT SUM(reserved_objects) AS used FROM actql_capacity " +
          "WHERE namespace = 'publication_payload'").get();
        assert.equal(held?.used, storeObjects);
        const live = JSON.parse(await runChild('effect-run.mjs', capacity, ['target-capacity-answer']));
        assert.equal(server.seen.length, start, 'no target acquisition precedes every ReadAccess approval');
        const cold = JSON.parse(await runChild('effect-run.mjs', capacity, ['target-capacity-reopen']));
        assert.notEqual(cold.pid, live.pid);
        assert.deepEqual(cold, {...live, pid: cold.pid});
        assert.equal(server.seen.length, start);
        const runs = database.prepare(
          "SELECT json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint " +
          "FROM actql_records WHERE namespace = 'client_runs'").all();
        assert.equal(runs.length, 1);
        const checkpoint = JSON.parse(runs[0].checkpoint as string);
        const original = JSON.parse(await readFile(join(root, 'target-capacity-approval.json'), 'utf8'));
        assert.equal(checkpoint.resolution_cid, original.resolutionCid);
        assert.equal(JSON.parse(checkpoint.checkpoint).checkpoint_cid, original.checkpointCid);
        assert.equal(JSON.parse(checkpoint.verified_wire).resolution.resolution_cid, original.resolutionCid);
        assert.equal(JSON.parse(checkpoint.resume_intent).state, 'completed');
        const effects = database.prepare("SELECT COUNT(*) AS n FROM actql_records " +
          "WHERE namespace IN ('client_effect_ledger_entries', 'client_effect_row_receipt', " +
          "'client_run_checkpoint_archives')").get();
        assert.equal(effects?.n, 0);
        console.log('packed ReadAccess approval Store capacity ' + JSON.stringify({transport, live, coldPid: cold.pid}));
      } finally {database.close();}
    }
  }

  // Read→Compute→Effect from the installed tarballs: acquire, compute and
  // hold; approve; resume in a new process; write once; nothing more on a
  // further restart. Then a target changed after the Preview writes nothing.
  // Until the common Host runs an Effect from an acquisition, this ends as
  // not connected, never as passed.
  const queries = () => server.seen.filter(item =>
    item.method === 'GET' && item.path === '/services/data/v62.0/query').length;
  // Each invocation owns both its Host and its execution context. Exiting
  // before the next invocation stops both, also for the public HTTPS path.
  for (const compositionKind of compositionCases) {
  const composed = compositionKind !== 'source';
  const inferEnabled = compositionKind.startsWith('infer');
  const sourceReadApproval = compositionKind === 'read-approval';
  const modelApproval = modelResponseTimeout || compositionKind === 'infer-model-approval';
  const twoSourceEffect = compositionKind === 'two-source' || sourceReadApproval;
  const graphFamily = compositionKind.startsWith('infer-graph-')
    ? compositionKind.slice('infer-graph-'.length) as GraphFamily : undefined;
  const expectations: CompositionExpectation = graphFamily ? graphCompositionExpectations(graphFamily) : compositionExpectations;
  const {updates:expectedUpdates,writes:expectedWrites,modelInputs:expectedModelInputs} = expectations;
  for (const transport of ordinaryLocalOnly || graphRawCapacityOnly || modelApprovalCliOnly ? ['local']
    : admissionHttpsOnly || siteModelWriteRevoked ? ['https'] : ['local', 'https']) {
    childBoundary = {source: compositionKind, protocol: transport};
    server.target.name = 'prior-name';
    let rceEnvironment: ProfileEnvironment = {...effectEnvironment,
      PACKED_RCE_TRANSPORT: transport,
      PACKED_COMPOSED_INFER: composed ? '1' : '0',
      PACKED_TWO_SOURCE_EFFECT: twoSourceEffect ? '1' : '0',
      PACKED_SOURCE_READ_APPROVAL: sourceReadApproval ? '1' : '0',
      PACKED_MODEL_APPROVAL: modelApproval ? '1' : '0',
      PACKED_COMPOSED_TEXT: compositionKind === 'infer-text' ? '1' : '0',
      PACKED_ORDINARY_INFER: compositionKind === 'infer' ? '1' : '0',
      ...(graphFamily === undefined ? {} : {PACKED_GRAPH_ROWS:graphFamily}),
      NODE_EXTRA_CA_CERTS: join(root, 'org.crt'),
      ACTQL_LOCAL_STATE_DIR: join(root, 'rce-' + compositionKind + '-' + transport)};
    if (composed) delete rceEnvironment.ACTQL_LOCAL_SOURCE_PROFILE;
    const graphReview = graphFamily === 'node' && transport === 'local'
      ? {...rceEnvironment, PACKED_MODEL_APPROVAL: '1',
        ACTQL_LOCAL_STATE_DIR: join(root, 'graph-model-review')} : undefined;
    // Positive Model cases retain the original input and each settlement in
    // the same Store. Only the explicit capacity controls use the small fixture.
    const compositionStoreObjects = graphRawCapacityOnly || modelStoreCapacity ? undefined : nativeSourceResultStore.maxObjects;
    async function adoptComposition(environment: ProfileEnvironment, {filenames, configuredHttps, storeObjects}: {
      filenames?: string; configuredHttps?: boolean; storeObjects?: number;
    } = {}) {
      if (graphFamily) {
        const authorization = JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8'));
        return adoptPackedEffect(environment, coinstalledProfile, join(root, 'effect-publication.json'),
          authorization.accountConfiguration, storeObjects);
      }
      return adoptDuckDbComposition(environment, {
        model: inferEnabled, delegateSource: sourceReadApproval, filenames, configuredHttps,
      });
    }
    if (modelRouteMatrixCliOnly) {
      const original = JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8'));
      const sitePublication = join(root, 'effect-publication.json');
      const originalMapping = JSON.parse(await readFile(sitePublication, 'utf8')).mappings.find(
        (entry: {write: {resource: string}}) => entry.write.resource === 'Test_Record__c');
      const cases = fileHttpPureCliOnly ? [
        {input: 'file-http', completion: 'pure', content: fileHttpContentCliOnly},
      ] as const : [
        {input: 'literal', completion: 'review'},
        {input: 'site', completion: 'review'},
        {input: 'literal', completion: 'allow'},
        {input: 'site', completion: 'allow'},
        {input: 'site', completion: 'pure', content: false},
        {input: 'site', completion: 'pure', content: true},
      ] as const;
      const caseName = (testCase: typeof cases[number]) => 'cli-model-' + testCase.input + '-' + testCase.completion +
        ('content' in testCase && testCase.content ? '-jsonl' : '') +
        (fileHttpQueryWholeCliOnly ? '-query-whole' : '');
      const serializeClassified = (classify: ReturnType<typeof compositionProgram>['stages'][number]) => ({
        ...classify, steps: [...classify.steps, {from: 'ordered', serialize: {
          format: 'jsonl', fields: ['id', 'risk'], name: 'classified.jsonl', preserve_order: true,
          bounds: {max_rows: 2, max_bytes: 128},
        }, as: 'serialized'}], results: {rows: {from: 'serialized',
          fields: ['name', 'content', 'media_type', 'size_bytes', 'row_count']}},
      });
      const observeCase = async (testCase: typeof cases[number]) => {
        const name = caseName(testCase);
        childBoundary = {source: name, protocol: transport};
        const fileHttp = testCase.input === 'file-http';
        const site = testCase.input !== 'literal', pure = testCase.completion === 'pure';
        const content = 'content' in testCase && testCase.content;
        let publication = sitePublication, mapping = originalMapping, profile = coinstalledProfile;
        let account = original.accountConfiguration;
        const environment = {...rceEnvironment, ACTQL_LOCAL_STATE_DIR: join(root, name)};
        if (testCase.completion === 'allow') {
          const authored = JSON.parse(account);
          account = canonicalJson({...authored, entries: authored.entries.map((entry: {entry_id: string}) =>
            entry.entry_id === 'effect-commit' ? {...entry, outcome: 'allow'} : entry)});
          publication = join(root, name + '-effect-publication.json');
          const profilePath = join(root, name + '-effect-profile.json');
          profile = {...coinstalledProfile, accountConfigurationWire: account, publicationPath: publication};
          await writeFile(profilePath, canonicalJson(profile));
          await runChild('publish-effect.mjs', {...environment, ACTQL_LOCAL_EFFECT_PROFILE: profilePath,
            PACKED_EFFECT_PUBLICATION: publication});
          mapping = JSON.parse(await readFile(publication, 'utf8')).mappings.find(
            (entry: {write: {resource: string}}) => entry.write.resource === 'Test_Record__c');
        }
        assert(mapping);
        const classifiedResult = {name: 'classified', rows: expectations.classified};
        const updatesResult = {name: 'updates', rows: expectedUpdates};
        const results = content ? [{name: 'classified', content: {
          filename: 'classified.jsonl', bytes: '{"id":1,"risk":"low"}\n{"id":2,"risk":"high"}\n', rowCount: 2,
        }}] : pure ? [classifiedResult] : site ? [classifiedResult, updatesResult] :
          [{name: 'answer', rows: modelEffectRows}];
        let document: object;
        if (fileHttp) {
          const composed = fileHttpPureApprovalProgram(mapping.mapping_ref, name, fileHttpQueryWholeCliOnly);
          const [file, http, classify] = composed.stages;
          document = content ? {...composed, stages: [file, http, serializeClassified(classify)]} : composed;
        } else if (!site) {
          document = modelEffectProgram({target: 'connector://crm-main/Test_Record__c', mappingRef: mapping.mapping_ref});
        } else {
          const composed = siteApprovalProgram(mapping.mapping_ref);
          if (pure) {
            const [source, classify] = composed.stages;
            const terminal = content ? serializeClassified(classify) : classify;
            document = {...composed, id: name, stages: [source, terminal],
              results: {classified: {from: {stage: 'classify', result: 'rows'}}}};
          } else {
            document = composed;
          }
        }
        cliModelAdoption = undefined;
        const adopted = await adoptPackedEffect(environment, profile, publication, account, compositionStoreObjects,
          undefined, site ? siteModelPolicy(fileHttp) : undefined, undefined,
          {input: testCase.input, resultNames: results.map(result => result.name)});
        assert(cliModelAdoption);
        const provider = observeCliProvider();
        const caseWrites = pure ? [] : site ? expectedWrites : modelEffectWrites.map(write => ({
          id: write.path.split('/').at(-1)!, body: write.body,
        }));
        await observePackedCliModelApproval({root, adoption: cliModelAdoption, environment: adopted,
          artifactDirectory: sourceAdoption.artifactDirectory, document, expectedModelInputs,
          expectedClassified: expectations.classified, expectedUpdates,
          expectedWrites: caseWrites,
          scenario: {name, completion: testCase.completion, sourceCount: fileHttp ? 2 : site ? 1 : 0, results,
            ...(fileHttp ? {fileInput: join(environment.ACTQL_LOCAL_STATE_DIR, 'rows.json')} : {})},
          siteInput: testCase.input === 'literal' ? undefined : testCase.input,
          ...provider});
      };
      const failures = [];
      for (const testCase of cases) {
        try {
          await observeCase(testCase);
        } catch (cause) {
          failures.push(new Error(caseName(testCase), {cause}));
        }
      }
      if (failures.length > 0) throw new AggregateError(failures, 'Packed CLI Model approval routes differed');
      if (normalRelease !== undefined) {
        await normalRelease.verifyUnchanged();
        auditPackedPackages(root, normalRelease.manifest.cohort.packages);
      }
      passed = true;
      break acceptance;
    }
    if (siteModelApprovalOnly && !siteImmediateModelApproval) {
      const authorization = JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8'));
      rceEnvironment = await adoptPackedEffect({...rceEnvironment, PACKED_MODEL_SITE_ONLY: '1',
        PACKED_MODEL_INLINE_SOURCE: inlineSource ? '1' : '0', PACKED_MODEL_APPROVAL_TWICE: twice ? '1' : '0'}, coinstalledProfile,
        join(root, 'effect-publication.json'), authorization.accountConfiguration, compositionStoreObjects,
        undefined, siteModelPolicy());
    } else if (composed && !immediateAfterApprovalOnly && !sourceApprovalChain) {
      rceEnvironment = await adoptComposition(rceEnvironment, {storeObjects: compositionStoreObjects});
    }
    if (!composed) {
      const directory = rceEnvironment.ACTQL_LOCAL_STATE_DIR;
      const operatorHome = directory + '-operator';
      const operatorConfiguration = join(operatorHome, '.config', 'actql');
      await mkdir(operatorConfiguration, {recursive: true, mode: 0o700});
      await writeFile(join(operatorConfiguration, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
      const account = JSON.parse(effectAccount);
      // Source and Run rights come from the adopted Source. Retain the
      // authored Effect decision and use the adopted owner signing original.
      const effectProfile = {...coinstalledProfile, accountConfigurationWire: canonicalJson({...account,
        entries: account.entries.filter((entry: {entry_id: string}) => entry.entry_id === 'effect-commit'),
      })};
      const before = server.seen.length;
      await adoptSalesforceReadSiteForTest({...sourceAdoption, directory, results: ['updates'],
        adoptionEnvironment: {...process.env, HOME: operatorHome},
        selectedConfiguration: {'effect-publication.json': await readFile(join(root, 'effect-publication.json'), 'utf8')},
        effect: {profile: effectProfile, publicationFile: 'effect-publication.json',
          issuer: sourceAdoption.site.credentialAuthorityId},
      });
      assert.equal(server.seen.length, before, 'adopting the Source and Effect performs no provider I/O');
      rceEnvironment = {...rceEnvironment, HOME: operatorHome, PACKED_ADOPTED_SOURCE_EFFECT: '1',
        ACTQL_LOCAL_EFFECT_PROFILE: undefined, ACTQL_LOCAL_SOURCE_PROFILE: undefined};
    }
    if (modelApprovalCliOnly) {
      const publication = JSON.parse(await readFile(join(root, 'effect-publication.json'), 'utf8'));
      const mapping = publication.mappings.find((entry: {write: {resource: string}}) =>
        entry.write.resource === 'Test_Record__c');
      const variants: (MixedInput | undefined)[] = modelApprovalCliInitialOnly || siteModelApprovalCliOnly
        ? [undefined] : [undefined, 'file', 'http'];
      const cases: {input?: MixedInput; selected?: 'file' | 'resident'}[] = variants.map(input => ({input}));
      if (variants.includes('file')) cases.push({input: 'file', selected: 'file'}, {input: 'file', selected: 'resident'});
      const observeCase = async ({input, selected}: typeof cases[number]) => {
        const name = selected ? 'cli-single-' + selected : undefined;
        let environment = rceEnvironment;
        if (input) {
          cliModelAdoption = undefined;
          environment = await adoptDuckDbComposition({...rceEnvironment,
            ACTQL_LOCAL_STATE_DIR: rceEnvironment.ACTQL_LOCAL_STATE_DIR + '-' + (name ?? input)}, {model: true, mixed: input, selected});
        }
        assert(cliModelAdoption);
        const provider = observeCliProvider();
        const mixed = input && {input, selected, database: JSON.parse(await readFile(environment.PACKED_COMPOSITION_DATABASES!, 'utf8')).right};
        await observePackedCliModelApproval({root, adoption: cliModelAdoption, environment,
          artifactDirectory: sourceAdoption.artifactDirectory,
          scenario: name ? {name, completion: 'pure', sourceCount: 1,
            results: [{name: 'classified', rows: expectations.classified}]} : undefined,
          document: selected ? singleApprovalProgram(mapping.mapping_ref, selected)
            : siteModelApprovalCliOnly ? siteApprovalProgram(mapping.mapping_ref, twice, inlineSource)
            : input ? mixedApprovalProgram(mapping.mapping_ref, input) : compositionProgram(mapping.mapping_ref),
          initialOnly: modelApprovalCliInitialOnly, twice, mixed,
          expectUnclassifiedSite: unclassifiedSiteModelApproval,
          siteInput: siteModelApprovalCliOnly ? 'site' : undefined,
          expectedModelInputs, expectedClassified: expectations.classified, expectedUpdates, expectedWrites: selected ? [] : expectedWrites,
          ...provider});
      };
      const failures = [];
      for (const testCase of cases) {
        try {
          await observeCase(testCase);
        } catch (cause) {
          failures.push(new Error(testCase.selected ? 'cli-single-' + testCase.selected :
            'cli-085-' + (testCase.input ?? 'original'), {cause}));
        }
      }
      if (failures.length) throw new AggregateError(failures, 'Packed CLI Model input selection differed');
      if (normalRelease !== undefined) {
        await normalRelease.verifyUnchanged();
        auditPackedPackages(root, normalRelease.manifest.cohort.packages);
      }
      passed = true;
      break acceptance;
    }
    const revokedSiteAccount = (environment: ProfileEnvironment): ProfileEnvironment =>
      siteModelWriteRevoked ? {...environment, PACKED_MODEL_SITE_REVOKE_WRITE: '1'} : environment;
    if (!sourceApprovalChain && (modelApproval || sourceReadApproval) && (immediateAfterApprovalOnly ||
        (!modelApprovalOnly && !twoSourceReadApproval))) {
      const prefix = 'immediate-after-' + compositionKind + '-' + transport;
      const profile = join(root, prefix + '-effect.json');
      const publication = join(root, prefix + '-publication.json');
      const authorization = join(root, prefix + '-authorization.json');
      const signed = JSON.parse(await readFile(join(root, 'authorization.json'), 'utf8'));
      const originalProfile = coinstalledProfile;
      const originalAccount = JSON.parse(signed.accountConfiguration);
      const allowed = canonicalJson({...originalAccount, entries: originalAccount.entries.map(
        (entry: {entry_id: string; outcome: string}) => entry.entry_id === 'effect-commit'
          ? {...entry, outcome: 'allow'} : entry)});
      await writeFile(authorization, JSON.stringify({...signed, accountConfiguration: allowed}));
      await writeFile(profile, canonicalJson({...originalProfile,
        accountConfigurationWire: allowed, publicationPath: publication}));
      const directInput = {...rceEnvironment, ACTQL_LOCAL_STATE_DIR: join(root, prefix),
        ACTQL_LOCAL_EFFECT_PROFILE: profile, PACKED_EFFECT_AUTHORIZATION: authorization,
        PACKED_EFFECT_PUBLICATION: publication, PACKED_IMMEDIATE_AFTER_APPROVAL: '1',
        ...(siteImmediateModelApproval ? {PACKED_MODEL_SITE_ONLY: '1'} : {}),
        ...(process.env.TMPDIR === undefined ? {} : {TMPDIR: process.env.TMPDIR})};
      // The unadopted control has its own Root. The adoption below still
      // creates the Project and its configuration through the normal fixture.
      const seed: NodeJS.ProcessEnv = {HOME: childEnvironment.HOME, PATH: childEnvironment.PATH,
        ACTQL_LOCAL_STATE_DIR: join(root, prefix + '-unadopted'), PACKED_RCE_TRANSPORT: 'local',
        ...(directInput.TMPDIR === undefined ? {} : {TMPDIR: directInput.TMPDIR})};
      const beforeSeed = server.seen.length;
      const modelsBeforeSeed = server.modelRequests();
      assert.equal((await runChild('effect-run.mjs', seed, ['immediate-seed-root'])).trim(), 'combined-root-ready');
      assert.equal(server.seen.length, beforeSeed, 'opening without an Effect performs no provider I/O');
      assert.equal(server.modelRequests(), modelsBeforeSeed, 'opening without an Effect makes no Model request');
      await runChild('publish-effect.mjs', directInput);
      // Keep the retained Model and Effect records funded in the success case.
      // The original eight-object fixture is a separate capacity control.
      const direct = modelApproval
        ? await adoptPackedEffect(directInput, originalProfile, publication, allowed, 32, undefined,
          siteImmediateModelApproval ? siteModelPolicy() : undefined, undefined,
          siteImmediateModelApproval ? {input: 'site', resultNames: ['classified', 'updates']} : undefined)
        : await adoptDuckDbComposition(directInput, {delegateSource: true, profile: originalProfile, publication});
      const writes = () => server.seen.filter(item => item.method === 'PATCH').length;
      const initialWrites = writes();
      const sourceTrace = join(root, 'source-calls.jsonl');
      const modelTrace = join(root, 'model-calls.jsonl');
      const computeTrace = join(root, 'composition-custody.jsonl');
      const lines = async (name: string) => (await readFile(name, 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
      const physicalStarts = async () => (await lines(computeTrace))
        .filter(item => item.name === 'physical_start_reserved').length;
      const sourceBefore = (await lines(sourceTrace)).length;
      const modelBefore = (await lines(modelTrace)).length;
      const startsBefore = await physicalStarts();
      const requestsBefore = server.seen.length;
      const modelsBefore = server.modelRequests();
      const siteReads = () => server.seen.slice(requestsBefore).filter(call =>
        call.method === 'GET' && call.path === '/services/data/v62.0/query').length;
      assert.equal((await runChild('effect-run.mjs', direct, ['rce-submit', prefix], 77)).trim(), 'held');
      const requestsAfterCapture = server.seen.length;
      if (siteImmediateModelApproval) {
        assert.equal(siteReads(), 1);
        assert.equal(server.modelRequests(), modelsBefore);
        assert.equal(writes(), initialWrites);
        const checkpoint = JSON.parse(await readFile(join(root, 'model-approval-checkpoint.json'), 'utf8'));
        retainedModelApprovalSource(direct.ACTQL_LOCAL_STATE_DIR, checkpoint.subject.runDefinitionCid);
      }
      assert.equal((await runChild('effect-run.mjs', direct,
        [modelApproval ? 'model-answer' : 'source-answer'], 77)).trim(), 'approved');
      assert.equal(writes(), initialWrites, 'the prerequisite approval performs no Effect write');
      if (modelApproval) {
        assert.equal(server.modelRequests(), modelsBefore);
        assert.equal(server.seen.length, siteImmediateModelApproval ? requestsAfterCapture : requestsBefore);
      }
      const {revokedAfterModelSlots: revokedSlots, ...live} = JSON.parse(
        (await runChild('effect-run.mjs', revokedSiteAccount(direct), ['finish-immediate-after-approval'])).trim());
      assert.equal(live.status, siteModelWriteRevoked ? 'failed' : 'succeeded');
      if (siteImmediateModelApproval) assert.equal(siteReads(), 1);
      if (siteModelWriteRevoked) {
        assert.deepEqual(revokedSlots, [0, 1]);
        assert.equal(live.terminalError, 'ACTQL_E_ACCOUNT_DENIED');
        assert.equal(live.resultAvailable, false);
      } else if (!modelApproval || siteImmediateModelApproval) assert.deepEqual(live.rows, expectedUpdates);
      const expectedWriteCount = siteModelWriteRevoked ? 0
        : modelApproval ? modelEffectWrites.length : expectedWrites.length;
      assert.equal(writes() - initialWrites, expectedWriteCount);
      const receipts = modelApproval
        ? readCommittedEffectReceipts(direct.ACTQL_LOCAL_STATE_DIR, live.ref.runDefinitionCid)
        : undefined;
      if (modelApproval) {
        const waiting = JSON.parse(await readFile(join(root, 'immediate-model-waiting.json'), 'utf8'));
        const signed = JSON.parse(await readFile(join(root, 'immediate-model-signed.json'), 'utf8'));
        const checkpoint = JSON.parse(await readFile(join(root, 'model-approval-checkpoint.json'), 'utf8'));
        assert.equal(waiting.runId, checkpoint.subject.runId);
        assert.deepEqual(waiting.ref, live.ref);
        assert.deepEqual(signed.ref, live.ref);
        assert.equal(signed.checkpointCid, checkpoint.checkpointCid);
        assert.notEqual(signed.pid, waiting.pid);
        assert.notEqual(live.pid, signed.pid);
        assert.equal(live.physicalStop, 'confirmed');
        assert.equal(server.modelRequests() - modelsBefore, 2);
        const actualWrites = server.seen.slice(requestsBefore)
          .filter(item => item.method === 'PATCH')
          .map(item => ({path: item.path, body: JSON.parse(item.body ?? '')}));
        assert.deepEqual(actualWrites, siteModelWriteRevoked ? [] : modelEffectWrites);
        assert.equal(receipts?.length, expectedWriteCount);
      }
      const modelsBeforeCold = server.modelRequests();
      const providerRequests = server.seen.length;
      const starts = await physicalStarts();
      const cold = JSON.parse((await runChild('effect-run.mjs', direct, ['rce-resume'])).trim());
      if (modelApproval) {
        assert.notEqual(cold.pid, live.pid);
        assert.deepEqual(readCommittedEffectReceipts(direct.ACTQL_LOCAL_STATE_DIR, live.ref.runDefinitionCid), receipts);
      }
      if (sourceReadApproval) assert.notEqual(cold.pid, live.pid);
      assert.deepEqual(cold, modelApproval || sourceReadApproval ? {...live, pid: cold.pid} : live,
        'the same Run and Result reopen without executing again');
      assert.equal(server.modelRequests(), modelsBeforeCold, 'reopening makes no Model request');
      assert.equal(server.seen.length - providerRequests, 0, 'reopening contacts no Effect provider');
      assert.ok(starts > startsBefore);
      assert.equal(await physicalStarts(), starts, 'reopening reserves no physical start');
      const sources = (await lines(sourceTrace)).slice(sourceBefore);
      assert.deepEqual(sources.map(item => item.sourceReadSessions),
        modelApproval ? [0, 0, 0, 0] : [0, 0, 2, 0]);
      if (!modelApproval) {
        const {left, right} = JSON.parse(await readFile(direct.PACKED_COMPOSITION_DATABASES!, "utf8"));
        assert.deepEqual(sources.slice(0, 2).map(item => item.sourceProviderOpens), [[], []],
          'the prerequisite approval performs no Source acquisition');
        assert.deepEqual([...sources[2].sourceProviderOpens].sort(), [left, right].sort(),
          'each original Source opens once after approval');
      }
      assert.deepEqual(sources.at(-1).sourceProviderOpens, [], 'reopening acquires no Source');
      assert.deepEqual((await lines(modelTrace)).slice(modelBefore).map(item => item.score),
        modelApproval ? [100, 200] : []);
      if (siteImmediateModelApproval) assert.equal(siteReads(), 1);
      if (siteModelWriteRevoked) {
        console.log('packed Model approval revoked Effect ' + JSON.stringify({
          runId: live.runId, status: live.status, writes: expectedWriteCount,
          revokedAfterModelSlots: revokedSlots, coldPid: cold.pid,
          coldAdditionalRequests: server.seen.length - providerRequests,
        }));
      } else {
        console.log(`packed immediately allowed Effect after ${compositionKind} (${transport}): same Run on reopen, no Source, Compute, Model, or Effect replay`);
      }
      if (immediateAfterApprovalOnly) continue;
    }
    const rce = async (steps: () => Promise<void>, id: string, environment = rceEnvironment) => {
      const readsBefore = queries();
      const requestsBefore = server.seen.length;
      const modelsBefore = server.modelRequests();
      let held: string;
      try {
        held = (await runChild('effect-run.mjs', environment, ['rce-submit', id], composed ? 77 : 0)).trim();
      } catch (cause) {
        const requests = server.seen.slice(requestsBefore);
        console.error('packed composition provider counts ' + JSON.stringify({
          model: server.modelRequests() - modelsBefore,
          targetReads: requests.filter(item => item.method === 'GET' && item.path.includes('/sobjects/')).length,
          updates: requests.filter(item => item.method === 'PATCH').length,
        }));
        throw cause;
      }
      if (held === 'not-connected') {
        throw Object.assign(new Error('ReadComputeEffectNotConnected: the ' +
          'packed Host refuses the Program (ClientProgramUnsupported).'),
        {code: 'ReadComputeEffectNotConnected'});
      }
      assert.equal(held, 'held');
      if (!composed) assert.equal(queries(), readsBefore + 1);
      if (graphFamily && id === 'success') {
        assert.deepEqual(await graphModelInputScores(modelCallsBefore), expectedModelInputs,
          'the original Graph inputs reach the adopted Model before Effect approval');
      }
      await steps();
      if (!composed) assert.equal(queries(), readsBefore + 1,
        'recovery must use captured Source rows without another query');
    };
    async function graphModelInputScores(offset: number) {
      return (await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).slice(offset).map(line => Number(JSON.parse(line).score)).sort((a, b) => a - b);
    }
    const writesBefore = server.seen.filter(item => item.method === 'PATCH')
      .length;
    const patches = () => server.seen.filter(item => item.method === 'PATCH')
      .slice(writesBefore);
    const sourceCallsBefore = composed ? (await readFile(join(root,
      'source-calls.jsonl'), 'utf8')).trim().split('\n').filter(Boolean).length : 0;
    const modelCallsBefore = composed ? (await readFile(join(root,
      'model-calls.jsonl'), 'utf8')).trim().split('\n').filter(Boolean).length : 0;
    if (graphRawCapacityOnly) {
      const directory = rceEnvironment.ACTQL_LOCAL_STATE_DIR;
      const fixture = JSON.parse(await readFile(join(directory, 'source', 'run-installation.json'), 'utf8'));
      assert.equal(fixture.native.run.store_objects, 8);
      function originalCallsAndSettlement() {
        const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const records = journal.prepare(
            'SELECT record_key, body FROM actql_records WHERE namespace = ? ORDER BY record_key');
          const entries = records.all('client_model_call_originals');
          assert.equal(entries.length, 2);
          const holdings = records.all('model_evidence_custody');
          assert.equal(holdings.length, 8);
          const settlements = records.all('client_model_call_settlements');
          assert.equal(settlements.length, 1);
          assert.ok(settlements[0].body instanceof Uint8Array);
          const body = Buffer.from(settlements[0].body);
          const original = JSON.parse(body.toString('utf8'));
          assert.equal(original.slot, 0);
          assert.equal(original.evidence.length, 7);
          return {entries, holdings, settlement: {key: settlements[0].record_key, body}};
        } finally {journal.close();}
      }
      const physicalStarts = async () => (await readFile(join(root, 'composition-custody.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean)
        .filter(line => JSON.parse(line).name === 'physical_start_reserved').length;
      const before = server.seen.length;
      const beforeStarts = await physicalStarts();
      assert.equal((await runChild('effect-run.mjs', rceEnvironment,
        ['rce-submit', 'graph-raw-capacity'], 77)).trim(), 'held');
      assert.equal(server.seen.length, before, 'capacity refusal must precede Salesforce I/O');
      assert.deepEqual(await graphModelInputScores(modelCallsBefore), expectedModelInputs);
      const afterStarts = await physicalStarts();
      assert.equal(afterStarts - beforeStarts, 1, 'the original Run reserves one physical start');
      const original = JSON.parse(await readFile(join(root, 'graph-raw-capacity-run.json'), 'utf8'));
      const originalModel = originalCallsAndSettlement();
      const sourceObservations = async (): Promise<SourceReadObservation[]> =>
        (await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
      const beforeColdSources = await sourceObservations();
      const cold = JSON.parse((await runChild('effect-run.mjs', rceEnvironment,
        ['rce-resume', 'graph-raw-capacity-cold'])).trim());
      assert.notEqual(cold.pid, original.pid);
      assert.deepEqual(cold, {...original, pid: cold.pid});
      assert.deepEqual(originalCallsAndSettlement(), originalModel);
      assert.deepEqual(await graphModelInputScores(modelCallsBefore), expectedModelInputs);
      assert.equal(server.seen.length, before, 'cold refusal performs no Salesforce I/O');
      const addedStarts = await physicalStarts() - afterStarts;
      assert.equal(addedStarts, 0, 'cold refusal adds no physical start');
      const sources = await sourceObservations();
      assert.equal(sources.length, beforeColdSources.length + 1);
      assert.deepEqual(sources.slice(0, -1), beforeColdSources);
      const coldSource = sources.at(-1)!;
      assert.equal(coldSource.sourceReadSessions, 0);
      assert.deepEqual(coldSource.sourceProviderOpens, []);
      console.log('packed Graph Raw capacity refusal ' + JSON.stringify({
        runId: original.runId, physicalStop: original.physicalStop,
        submitPid: original.pid, coldPid: cold.pid, retainedSettlements: 1,
        modelInputs: expectedModelInputs, writes: patches().length, addedStarts,
        addedRequests: server.seen.length - before,
        coldSourceReads: coldSource.sourceReadSessions,
      }));
      continue;
    }
    const effectWriteCounts: number[] = [];
    let normalResult;
    if (modelApproval) {
      if (modelEntryUnknownOnly || modelResponseTimeout || modelStoreCapacity) {
        const settledFailure = settledFailures.includes(compositionKind);
        const environment = {...rceEnvironment, ...(modelStoreCapacity ? {PACKED_MODEL_APPROVAL_CAPACITY: '1'} : modelResponseTimeout
          ? {PACKED_MODEL_RESPONSE_TERMINAL: compositionKind, PACKED_MODEL_RATE_LIMIT: settledFailure ? '1' : '0'} : {PACKED_MODEL_ENTRY_UNKNOWN: '1'})};
        const readLines = async (name: string) => (await readFile(join(root, name), 'utf8'))
          .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
        const calls = async () => (await readLines('model-calls.jsonl')).slice(modelCallsBefore).map(row => row.score);
        const physical = async () => ({requests: server.seen.length, model: server.modelRequests(),
          starts: (await readLines('composition-custody.jsonl')).filter(row => row.name === 'physical_start_reserved').length});
        assert.equal((await runChild('effect-run.mjs', environment, ['rce-submit', 'model-approval'], 77)).trim(), 'held');
        assert.deepEqual(await calls(), []);
        if (modelResponseTimeout || modelStoreCapacity) {
          const checkpoint = JSON.parse(await readFile(join(root, 'model-approval-checkpoint.json'), 'utf8'));
          const before = server.modelRequests();
          const closed = server.stoppedResponses();
          const live = JSON.parse((await runChild('effect-run.mjs', environment, ['model-answer'])).trim());
          assert.equal(live.runId, checkpoint.subject.runId);
          assert.deepEqual(live.ref, JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8')));
          assert.equal(live.status, modelStoreCapacity || settledFailure ? 'failed' : 'needs_reconciliation');
          assert.equal(live.physicalStop, 'confirmed');
          assert.equal(live.resultAvailable, false);
          assert.deepEqual(await calls(), [100]);
          assert.equal(server.modelRequests() - before, 1);
          if (modelResponseTimeout) assert.equal(server.stoppedResponses() - closed, 1);
          const retained = await physical();
          const directory = environment.ACTQL_LOCAL_STATE_DIR;
          if (modelStoreCapacity) {
            const fixture = JSON.parse(await readFile(join(directory, 'source', 'run-installation.json'), 'utf8'));
            assert.equal(fixture.native.run.store_objects, 8);
          }
          const savedEntry = () => {
            assert.deepEqual(readCommittedEffectReceipts(directory, live.ref.runDefinitionCid), []);
            const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
            try {
              const rows = (namespace: string) => journal.prepare(
                "SELECT record_key, body, json_extract(CAST(body AS TEXT), '$.slot') AS slot FROM actql_records WHERE namespace = ? " +
                "AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?"
              ).all(namespace, live.ref.runDefinitionCid);
              const entries = rows('client_model_call_originals');
              assert.deepEqual(entries.map(row => row.slot), [0]);
              const settlements = rows('client_model_call_settlements');
              assert.deepEqual(settlements.map(row => row.record_key), settledFailure ? [entries[0].record_key] : []);
              for (const row of settlements) {
                assert.equal(row.slot, 0);
                const original = JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8'));
                assert.equal(original.attempt_cid, entries[0].record_key);
                assert.equal(original.entry_digest, 'sha256:' +
                  createHash('sha256').update(entries[0].body as Uint8Array).digest('hex'));
              }
              return {entries, settlements};
            } finally {
              journal.close();
            }
          };
          const entry = savedEntry();
          const cold = JSON.parse((await runChild('effect-run.mjs', environment, [modelStoreCapacity ? 'model-observe-capacity' : 'model-observe-unknown'])).trim());
          assert.notEqual(live.pid, cold.pid);
          assert.deepEqual(cold, {...live, pid: cold.pid});
          assert.deepEqual(await physical(), retained);
          assert.deepEqual(await calls(), [100]);
          assert.equal(patches().length, 0);
          assert.deepEqual(savedEntry(), entry);
          const label = modelStoreCapacity ? 'settlement capacity' : settledFailure ? 'settled failure' : 'response timeout';
          console.log('packed approved Model ' + label + ' ' + JSON.stringify({
            sourceRevision, transport, compositionKind, ...cold, livePid: live.pid, sends: 1, addedStarts: 0, patches: 0,
          }));
          continue;
        }
        assert.equal((await runChild('effect-run.mjs', environment, ['model-answer'], 77)).trim(), 'approved');
        const saved = JSON.parse(await readFile(join(root, 'model-entry-unknown.json'), 'utf8'));
        assert.deepEqual(await calls(), []);
        assert.equal(patches().length, 0);
        const resumed = JSON.parse((await runChild('effect-run.mjs', environment, ['model-resume'])).trim());
        assert.deepEqual(resumed.ref, saved.ref);
        assert.equal(resumed.runId, saved.runId);
        assert.notEqual(resumed.pid, saved.pid);
        assert.equal(resumed.status, 'resuming');
        assert.equal(resumed.physicalStop, 'unknown');
        assert.equal(resumed.resultAvailable, false);
        assert.deepEqual(await calls(), [200], 'Only the unsent Model slot may send');
        const before = await physical();
        const cold = JSON.parse((await runChild('effect-run.mjs', environment, ['model-observe-unknown'])).trim());
        assert.notEqual(cold.pid, resumed.pid);
        assert.deepEqual(cold, {...resumed, pid: cold.pid});
        assert.deepEqual(await physical(), before);
        assert.deepEqual(await calls(), [200]);
        const sources = (await readLines('source-calls.jsonl')).slice(sourceCallsBefore);
        assert.deepEqual(sources.map(row => row.sourceReadSessions), [2, 0, 0, 0]);
        for (const source of sources.slice(1)) assert.deepEqual(source.sourceProviderOpens, []);
        assert.equal(patches().length, 0);
        const directory = environment.ACTQL_LOCAL_STATE_DIR;
        const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const records = (namespace: string) => journal.prepare(`
            SELECT record_key AS attempt, body FROM actql_records WHERE namespace = ?
              AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? ORDER BY record_key
          `).all(namespace, saved.ref.runDefinitionCid).map(({attempt, body}) => {
            assert(body instanceof Uint8Array);
            return {attempt, slot: JSON.parse(Buffer.from(body).toString('utf8')).slot,
              digest: createHash('sha256').update(body).digest('hex')};
          }).sort((left, right) => left.slot - right.slot);
          const entries = records('client_model_call_originals');
          const settlements = records('client_model_call_settlements');
          assert.deepEqual(entries.map(row => row.slot), [0, 1]);
          assert.deepEqual(entries[0], {attempt: saved.attempt, slot: 0, digest: saved.digest});
          assert.deepEqual(settlements.map(row => [row.slot, row.attempt]), [[1, entries[1].attempt]]);
          assert.deepEqual(readCommittedEffectReceipts(directory, saved.ref.runDefinitionCid), []);
        } finally {
          journal.close();
        }
        console.log('packed independent Model Entry unknown acceptance ' + JSON.stringify({
          sourceRevision, transport, ...cold, answerPid: saved.pid, resumedPid: resumed.pid,
          retainedUnknownSlot: 0, sentAndSettledSlot: 1, addedModelRequests: 0, addedStarts: 0, patches: 0,
        }));
        continue;
      }
      const phases = [
        {step: 'rce-submit', argument: 'model-approval', output: 'held', exit: 77},
        ...(twice ? [{step: 'model-next', output: 'held', exit: 77}] : []),
        {step: 'model-answer', output: 'approved', exit: 77},
        {step: 'model-resume', output: 'held', exit: 77},
        {step: 'answer', output: 'approved', exit: 77},
        {step: 'rce-resume', argument: 'resubmit', apply: true, exit: 0},
        {step: 'rce-resume', argument: 'resubmit', exit: 0},
      ];
      const fullCalls = twice ? [100, 200, 100, 200] : [100, 200];
      const expectedCalls = [[], ...(twice ? [[100, 200], [100, 200]] : [[]]),
        fullCalls, fullCalls, fullCalls, fullCalls];
      const expectedReads = phases.map((_, index) => index === 0 && !siteModelApprovalSdkOnly ? 2 : 0);
      const expectedWriteCounts = phases.map(phase => !siteModelWriteRevoked && phase.step === 'rce-resume' ? 1 : 0);
      const queriesBefore = server.seen.length;
      const modelCalls = [];
      const selectionOriginals: {runDefinitionCid: string; selectionCount: number;
        selectionCid: string; inferExecutionContractCid?: string; inferExecutionContractCids?: string[]}[] = [];
      let retainedContracts: string | undefined;
      let priorWork: ReturnType<typeof readApprovalWork> | undefined;
      let firstModelSource: ReturnType<typeof retainedModelApprovalSource> | undefined;
      let sourceObservations;
      let applied: {state: Record<string, unknown>;
        receipts: ReturnType<typeof readCommittedEffectReceipts>; requests: number; starts: number} | undefined;
      const physicalStarts = async () => (await readFile(join(root, 'composition-custody.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean)
        .filter(line => JSON.parse(line).name === 'physical_start_reserved').length;
      for (const [index, phase] of phases.entries()) {
        const environment = phase.apply ? revokedSiteAccount(rceEnvironment) : rceEnvironment;
        const argument = siteModelWriteRevoked && phase.apply ? undefined : phase.argument;
        const output = (await runChild('effect-run.mjs', environment,
          [phase.step, ...(argument === undefined ? [] : [argument]),
            ...(phase.apply ? ['apply'] : [])], phase.exit)).trim();
        if (phase.output !== undefined) assert.equal(output, phase.output);
        else {
          const {revokedAfterModelSlots: revokedSlots, ...state} = JSON.parse(output);
          normalResult = state;
          assert.equal(normalResult.status, siteModelWriteRevoked ? 'failed' : 'succeeded');
          assert.equal(normalResult.physicalStop, 'confirmed');
          if (siteModelWriteRevoked) {
            if (phase.apply) assert.deepEqual(revokedSlots, [0, 1]);
            assert.equal(normalResult.terminalError, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
            assert.equal(normalResult.resultAvailable, false);
          } else assert.deepEqual(normalResult.rows, expectedUpdates);
        }
        const calls = (await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).slice(modelCallsBefore)
          .map(line => JSON.parse(line).score);
        assert.deepEqual(calls, expectedCalls[index], phase.step + ': Model approval and saved responses');
        modelCalls.push(calls);
        sourceObservations = (await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).slice(sourceCallsBefore).map(line => JSON.parse(line));
        assert.equal(sourceObservations.length, index + 1);
        assert.equal(sourceObservations[index].sourceReadSessions, expectedReads[index],
          phase.step + ': restoration must use saved Source input');
        if (index > 0) assert.deepEqual(sourceObservations[index].sourceProviderOpens, [],
          phase.step + ': captured Source providers must not be reopened');
        if (siteModelApprovalSdkOnly) {
          const queries = server.seen.slice(queriesBefore).filter(call => call.path.endsWith('/query'));
          assert.equal(queries.length, 1, phase.step + ': only the initial SDK process may acquire the Site input');
        }
        effectWriteCounts.push(patches().length);
        assert.equal(patches().length, expectedWriteCounts[index],
          phase.step + ': only separate Effect approval permits writes');
        const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
        const directory = rceEnvironment.ACTQL_LOCAL_STATE_DIR!;
        const receipts = readCommittedEffectReceipts(directory, ref.runDefinitionCid);
        assert.equal(receipts.length, expectedWriteCounts[index]);
        if (phase.step === 'rce-resume') {
          assert.deepEqual(normalResult.ref, ref);
          if (phase.apply) {
            if (!siteModelWriteRevoked) {
              const receipt = receipts[0]?.body;
              assert(receipt instanceof Uint8Array);
              assert.equal(JSON.parse(Buffer.from(receipt).toString('utf8')).typed_outcome.state, 'applied');
            }
            applied = {state: normalResult, receipts, requests: server.seen.length, starts: await physicalStarts()};
          } else {
            assert(applied);
            assert.notEqual(normalResult.pid, applied.state.pid);
            assert.deepEqual(normalResult, {...applied.state, pid: normalResult.pid});
            assert.deepEqual(receipts, applied.receipts);
            assert.equal(server.seen.length, applied.requests, 'cold read makes no Salesforce request');
            assert.equal(await physicalStarts(), applied.starts, 'cold read reserves no physical start');
          }
        }
        await assertNoLegacyModelDatabases(directory);
        const database: DatabaseSync = new DatabaseSync(join(directory, 'state', 'client.sqlite3'),
          {readOnly: true});
        try {
          const runs = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'").all();
          assert.equal(runs.length, 1, phase.step + ': the original Run remains in request custody');
          const [{record_key: requestKey, body}] = runs;
          assert(body instanceof Uint8Array);
          const retained = JSON.parse(Buffer.from(body).toString('utf8'));
          if (twice) {
            const work = readApprovalWork(database);
            assertModelCallHistory(work, expectedCalls[index].length, priorWork);
            if (phase.step === 'rce-resume' && !phase.apply) {
              assert(priorWork);
              assertOriginalModelScopeIndex(ref.runDefinitionCid, priorWork, work);
            }
            priorWork = work;
          }
          if (siteModelApprovalSdkOnly && (index === 0 || phase.step === 'model-next')) {
            const checkpoint = JSON.parse(await readFile(join(root, 'model-approval-checkpoint.json'), 'utf8'));
            assert.equal(checkpoint.subject.runDefinitionCid, ref.runDefinitionCid);
            const retainedSource = retainedModelApprovalSource(directory, ref.runDefinitionCid);
            if (index === 0) firstModelSource = retainedSource;
            else assert.deepEqual(retainedSource, firstModelSource);
          }
          const definition = JSON.parse(retained.run_definition);
          const request = JSON.parse(retained.request);
          assert.deepEqual([definition.run_definition_cid, definition.scope_id, request.authority_scope_cid],
            [ref.runDefinitionCid, ref.namespaceId, ref.authorityScopeCid]);
          const locator = JSON.parse(retained.effect_material_originals);
          assert.equal(locator.request_scope_cid, requestKey);
          assert.equal(locator.run_definition_cid, ref.runDefinitionCid);
          const parts = database.prepare(`SELECT record_key, body FROM actql_records
            WHERE namespace = 'client_task_run_materials' AND record_key GLOB ? ORDER BY record_key`)
            .all(requestKey + ':*');
          assert(parts.length > 0);
          assert.equal(locator.materials_part_count, String(parts.length));
          const materialBytes = Buffer.concat(parts.map(({record_key: key, body: bytes}, index) => {
            assert.equal(key, requestKey + ':' + index);
            assert(bytes instanceof Uint8Array);
            return bytes;
          }));
          assert.equal(locator.materials_byte_count, String(materialBytes.length));
          assert.equal(locator.materials_cid, 'sha256:' + createHash('sha256').update(materialBytes).digest('hex'));
          const materials = JSON.parse(materialBytes.toString('utf8'));
          assert.equal(typeof materials.effect_target_selections_json, 'string');
          const selections = JSON.parse(materials.effect_target_selections_json);
          assert.equal(selections.length, 1, 'Two aliases do not create two actual UPDATE occurrences');
          assert(selections[0].target_ref === 'connector://crm-main/Test_Record__c',
            'The selected UPDATE retains its original Test_Record target');
          assert(selections[0].effect_id === 'save', 'The selected UPDATE retains its original save occurrence');
          let contractCids: string[];
          if (twice) {
            assert.equal(typeof materials.infer_execution_contracts_json, 'string');
            retainedContracts ??= materials.infer_execution_contracts_json;
            assert.ok(retainedContracts === materials.infer_execution_contracts_json,
              'Both original execution contracts must be unchanged');
            const original = JSON.parse(materials.infer_execution_contracts_json);
            assert.equal(original.length, 2);
            assert.notEqual(original[0].task, original[1].task);
            contractCids = original.map((item: {execution_contract_cid: string}) => item.execution_contract_cid);
          } else {
            assert.equal(typeof materials.infer_execution_contract_json, 'string');
            assert.ok(materials.infer_execution_contract_json.length > 0);
            contractCids = [materials.infer_execution_contract_cid];
          }
          const observation = {runDefinitionCid: ref.runDefinitionCid, selectionCount: selections.length,
            selectionCid: definition.effect_target_selections_cid,
            ...(twice ? {inferExecutionContractCids: contractCids}
              : {inferExecutionContractCid: materials.infer_execution_contract_cid})};
          for (const cid of [observation.selectionCid, ...contractCids]) {
            assert(typeof cid === 'string' && /^sha256:[a-f0-9]{64}$/u.test(cid),
              'Original selection and Model contract identities must be CIDs');
          }
          if (selectionOriginals.length) assert.deepEqual(observation, selectionOriginals[0],
            phase.step + ': reconstruction must retain the original selection and Model contract');
          selectionOriginals.push(observation);
        } finally { database.close(); }
      }
      assert.deepEqual(patches().map(item => ({id: item.path.split('/').at(-1),
        body: JSON.parse(item.body!)})), siteModelWriteRevoked ? [] : expectedWrites);
      const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
      const boundaries = (await readFile(join(root, 'restart-boundaries.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line)).filter(item =>
          item.transport === transport && item.ref.runDefinitionCid === ref.runDefinitionCid &&
          item.ref.authorityScopeCid === ref.authorityScopeCid);
      assert.deepEqual(boundaries.map(item => item.boundary),
        ['model-waiting', ...(twice ? ['second-model-waiting'] : []),
          'model-approval-committed', 'capture-waiting', 'approval-committed']);
      for (const boundary of boundaries) assert.deepEqual(boundary.ref, ref);
      const submission = JSON.parse(await readFile(join(root, 'rce-submission.json'), 'utf8'));
      const observation = {sourceRevision, transport, case: compositionKind,
        ...(siteModelWriteRevoked ? {revokedAfterModelSlots: [0, 1], status: normalResult.status,
          terminalError: normalResult.terminalError, coldPid: normalResult.pid} : {}),
        requestId: submission.requestId, submissionRef: submission.submissionRef, ref, submittedFormat: submission.format,
        submittedProgramSha256: createHash('sha256').update(submission.document).digest('hex'),
        sourceReadSessions: sourceObservations!.map(item => item.sourceReadSessions),
        modelCalls, effectWriteCounts, selectionOriginals,
        modelCheckpointCid: JSON.parse(await readFile(join(root,
          'model-approval-checkpoint.json'), 'utf8')).checkpointCid,
        effectCheckpointCid: JSON.parse(await readFile(join(root,
          'model-effect-checkpoint.json'), 'utf8')).checkpointCid,
        writes: patches().map(item => ({id: item.path.split('/').at(-1),
          body: JSON.parse(item.body!)})), rows: normalResult.rows,
        restartBoundaries: boundaries};
      await appendFile(join(root, 'composition-acceptance.jsonl'), JSON.stringify(observation) + '\n');
      console.log('packed independent Model and Effect approval acceptance ' + JSON.stringify(observation));
      continue;
    }
    if (sourceReadApproval) {
      const stateDirectory = rceEnvironment.ACTQL_LOCAL_STATE_DIR!;
      function sourceCustody(checkpointCid: string, directory = stateDirectory) {
        const {stateDirectory: relativeDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
        const db = new DatabaseSync(join(directory, relativeDirectory, journalDatabaseFile), {readOnly: true});
        try {
          const keyPrefix = checkpointCid + '/source/';
          const bodies = db.prepare(`SELECT record_key AS key, body FROM actql_records
            WHERE namespace = 'model_evidence_custody' AND record_key LIKE ?
            ORDER BY record_key`).all(keyPrefix + '%').map(row => {
              assert.equal(typeof row.key, 'string');
              assert(row.body instanceof Uint8Array);
              return {key: row.key, storedDigest: createHash('sha256').update(row.body).digest('hex')};
            });
          const reservations = db.prepare(`SELECT reservation_key AS key,
              reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity
            WHERE namespace = 'publication_payload' AND reservation_key LIKE ?
            ORDER BY reservation_key`).all('model-checkpoint:' + keyPrefix + '%');
          return {bodies, reservations};
        } finally {db.close();}
      }
      if (sourceApprovalChain) {
        function sourceProgress(directory: string, runId: string): unknown[][] {
          const {stateDirectory: relativeDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
          const db = new DatabaseSync(join(directory, relativeDirectory, journalDatabaseFile), {readOnly: true});
          try {
            const runs = db.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records
              WHERE namespace = 'client_runs'
              AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_id') = ?`)
              .all(runId);
            assert.equal(runs.length, 1);
            assert.equal(typeof runs[0].wire, 'string');
            const {source_progress: wire} = JSON.parse(String(runs[0].wire));
            assert.equal(typeof wire, 'string');
            const progress = JSON.parse(wire);
            assert(Array.isArray(progress) && progress.every(Array.isArray));
            return progress;
          } finally {db.close();}
        }
        function assertSourceParked(directory: string, runId: string, firstId: string, firstCid: string) {
          assert.deepEqual(sourceProgress(directory, runId),
            [[0, 0, null, 'not_started', firstId, firstCid], [1, 0, null, 'not_started']]);
        }
        function assertSourceReceipts(directory: string, runId: string) {
          const progress = sourceProgress(directory, runId);
          assert.deepEqual(progress.map(receipt => receipt.slice(0, 4)),
            [[0, 0, null, 'received'], [1, 0, null, 'received']]);
          for (const receipt of progress) assert.match(String(receipt.at(-1)), /^[1-9][0-9]*$/);
        }
        const traces = async (name: string) => (await readFile(join(root, name), 'utf8'))
          .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
        async function cliSourceChain(chain: 'distinct' | 'repeat' | 'cancel' | 'revoke') {
          const directory = join(root, 'source-chain-cli-' + chain);
          const environment = await adoptDuckDbComposition({...rceEnvironment, ACTQL_LOCAL_STATE_DIR: directory}, {chain});
          const executable = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
          assert(executable, 'The installed fixture needs the Native CLI from the same cohort');
          const configuration = join(directory, 'source');
          const runtime = await nativeLocalAdoptionRuntimeForTest(sourceAdoption.artifactDirectory);
          const pids: number[] = [];
          const writes = observeCliProvider().writes;
          async function cli(args: string[], expectedExit = 0) {
            const child = promisify(execFile)(executable!, ['--mode', 'local',
              '--config-root', configuration, '--config-file', 'config.json', '--input-root', root, ...args],
            {cwd: root, timeout: 30_000, env: {...environment, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}});
            assert(child.child.pid);
            pids.push(child.child.pid);
            const reply = await child.then(value => ({...value, code: 0}), error => {
              if (error.signal || typeof error.code !== 'number') throw error;
              return {stdout: String(error.stdout), stderr: String(error.stderr), code: error.code};
            });
            assert.equal(reply.code, expectedExit, args.join(' ') + ': ' + reply.stderr);
            return reply;
          }
          const name = 'source-chain-cli-' + chain;
          const program = name + '.json', reference = name + '-submission.json';
          const {mappings} = JSON.parse(await readFile(join(root, 'effect-publication.json'), 'utf8'));
          const mapping = mappings.find((entry: {write: {resource: string}}) => entry.write.resource === 'Test_Record__c');
          await writeFile(join(root, program), JSON.stringify(twoSourceEffectProgram(mapping.mapping_ref, chain === 'repeat')));
          await writeFile(join(root, reference), (await cli(['new-submission', '--request-id', name])).stdout);
          const status = async (id: string) => JSON.parse((await cli(['status', id, '--json'])).stdout);
          const approve = async (id: string) => JSON.parse((await cli(['approve', id, '--wait', '--json'])).stdout);
          const issued = JSON.parse((await cli(['run', '--program-file', program, '--format', 'aql-json',
            '--submission-ref-file', reference, '--request-id', name, '--operation-attempt-id', name, '--json'])).stdout);
          const first = issued.checkpoint;
          assert.equal(issued.status, 'waiting_checkpoint');
          assert.equal(first.kind, 'read_access');
          assert.deepEqual(sourceCustody(first.checkpoint_cid, directory), {bodies: [], reservations: []});
          const firstApproved = await approve(first.checkpoint_id);
          const second = firstApproved.checkpoint;
          assert.equal(firstApproved.run_id, issued.run_id);
          assert.equal(firstApproved.status, 'waiting_checkpoint');
          assert.equal(second.kind, 'read_access');
          assert.notEqual(second.checkpoint_cid, first.checkpoint_cid);
          assertSourceParked(directory, issued.run_id, first.checkpoint_id, first.checkpoint_cid);
          assert.deepEqual(sourceCustody(second.checkpoint_cid, directory), {bodies: [], reservations: []});
          assert.deepEqual(writes(), []);
          if (chain === 'cancel') {
            await cli(['cancel', issued.run_id, '--json']);
            const cancelled = await status(issued.run_id);
            assert.equal(cancelled.run_id, issued.run_id);
            assert.equal(cancelled.status, 'cancelled');
            assert.equal(cancelled.control.physical_stop, 'confirmed');
            assert.equal(cancelled.result_available, false);
            assert.deepEqual(sourceProgress(directory, issued.run_id).map(source => source.slice(0, 4)),
              [[0, 0, null, 'not_started'], [1, 0, null, 'not_started']]);
          } else if (chain === 'revoke') {
            const path = join(configuration, 'account.json');
            const original = await readFile(path);
            const account = JSON.parse(original.toString('utf8'));
            const rule = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'read-source-delegated');
            assert.equal(rule.outcome, 'delegate');
            rule.outcome = 'deny';
            const journal = readTwoSourceJournal(directory);
            try {
              await writeFile(path, canonicalJson(account));
              const denied = await cli(['approve', second.checkpoint_id, '--wait', '--json'], 1);
              assert.equal(denied.stdout, '');
              assert.equal(denied.stderr, 'actql-native-client: LocalCommandPreparationUnavailable:retained-installation:adoption\n');
            } finally {
              await writeFile(path, original);
            }
            assert.deepEqual(readTwoSourceJournal(directory), journal);
            assertSourceParked(directory, issued.run_id, first.checkpoint_id, first.checkpoint_cid);
            assert.deepEqual(sourceCustody(second.checkpoint_cid, directory), {bodies: [], reservations: []});
            assert.deepEqual((await status(issued.run_id)).checkpoint, second);
          } else {
            const secondApproved = await approve(second.checkpoint_id);
            assert.equal(secondApproved.run_id, issued.run_id);
            assert.equal(secondApproved.status, 'waiting_checkpoint');
            assert.equal(secondApproved.checkpoint.kind, 'effect_set');
            assertSourceReceipts(directory, issued.run_id);
            assert.deepEqual(writes(), []);
            assert.deepEqual(sourceCustody(second.checkpoint_cid, directory), {bodies: [], reservations: []});
            const applied = await approve(secondApproved.checkpoint.checkpoint_id);
            assert.equal(applied.run_id, issued.run_id);
            assert.equal(applied.status, 'succeeded');
            const databases = JSON.parse(await readFile(environment.PACKED_COMPOSITION_DATABASES!, 'utf8'));
            const withheld: string[] = [];
            try {
              for (const file of new Set<string>([databases.left, databases.right])) {
                await rename(file, file + '.held');
                withheld.push(file);
              }
              const cold = await status(issued.run_id);
              assert.equal(cold.run_id, issued.run_id);
              assert.equal(cold.revision, applied.revision);
              assert.equal(cold.status, 'succeeded');
              const rows = (await cli(['result', issued.run_id, '--result', 'updates', '--format', 'jsonl']))
                .stdout.trimEnd().split('\n').map(line => JSON.parse(line));
              assert.deepEqual(rows, chain === 'repeat' ? [{...expectedUpdates[0], right_amount: 20}] : expectedUpdates);
            } finally {
              for (const file of withheld) await rename(file + '.held', file);
            }
          }
          assert.deepEqual(writes(), chain === 'cancel' || chain === 'revoke' ? [] : expectedWrites);
          assert.equal(new Set(pids).size, pids.length);
          console.log('packed consecutive Source approval ' + JSON.stringify({
            transport: 'cli', chain, runId: issued.run_id, checkpoints: [first.checkpoint_cid, second.checkpoint_cid],
            pids, writes: writes(),
          }));
        }
        for (const chain of ['distinct', 'repeat', 'cancel', 'revoke', 'entered'] as const) {
          const directory = join(root, 'source-chain-' + transport + '-' + chain);
          const environment = await adoptDuckDbComposition({...rceEnvironment,
            ACTQL_LOCAL_STATE_DIR: directory, PACKED_SOURCE_APPROVAL_CHAIN: chain,
          }, {chain: chain === 'entered' ? 'distinct' : chain});
          const databases = JSON.parse(await readFile(environment.PACKED_COMPOSITION_DATABASES!, 'utf8'));
          const writes = observeCliProvider().writes;
          const checkpoint = async () => JSON.parse(await readFile(join(root, 'source-checkpoint.json'), 'utf8'));
          const traceFile = 'source-calls.jsonl';
          const phases: string[] = [];
          const child = async (args: string[], exit: number, opened: string[] = []) => {
            const before = (await traces(traceFile)).length;
            const result = (await runChild('effect-run.mjs', environment, args, exit)).trim();
            const calls = (await traces(traceFile)).slice(before) as SourceReadObservation[];
            assert.equal(calls.length, 1, args.join(' '));
            assert.equal(calls[0].sourceReadSessions, opened.length, args.join(' '));
            assert.deepEqual(calls[0].sourceProviderOpens, opened, args.join(' '));
            assert.deepEqual([...new Set(calls[0].sourceReadCommands.map(item => item.database))],
              [...new Set(opened)], args.join(' '));
            phases.push(args.join(' '));
            return result;
          };
          const before = (await traces('restart-boundaries.jsonl')).length;
          const requestsBeforeChain = server.seen.length;
          const modelsBeforeChain = server.modelRequests();
          assert.equal(await child(['rce-submit', 'source-chain-' + chain], 77), 'held');
          const first = await checkpoint();
          assert.deepEqual(sourceCustody(first.checkpointCid, directory), {bodies: [], reservations: []});
          assert.equal(await child(['source-answer'], 77), 'approved');
          assert.equal(await child(['source-resume', 'next-source'], 77), 'held');
          const second = await checkpoint();
          assert.notEqual(second.checkpointId, first.checkpointId);
          assert.notEqual(second.checkpointCid, first.checkpointCid);
          assert.equal(second.subject.runId, first.subject.runId);
          assert.equal(second.subject.runDefinitionCid, first.subject.runDefinitionCid);
          assertSourceParked(directory, first.subject.runId, first.checkpointId, first.checkpointCid);
          assert.deepEqual(sourceCustody(second.checkpointCid, directory), {bodies: [], reservations: []});
          if (chain === 'entered') {
            assert.equal(server.modelRequests(), modelsBeforeChain);
            assertSourceApprovalNotDispatched(directory);
            assert.equal(await child(['source-answer'], 77), 'approved');
            assertSourceParked(directory, first.subject.runId, first.checkpointId, first.checkpointCid);
            assert.equal(server.modelRequests(), modelsBeforeChain);
            assertSourceApprovalNotDispatched(directory);
            assert.equal(await child(['source-resume', 'enter-after-approvals'], 77), 'entered');
            const live = JSON.parse(await child(['source-entered-reconcile'], 0));
            const cold = JSON.parse(await child(['source-entered-recheck'], 0));
            assert.notEqual(live.pid, cold.pid);
            assert.deepEqual(cold, {...live, pid: cold.pid});
            assert.equal(cold.runId, first.subject.runId);
            assert.equal(server.seen.length, requestsBeforeChain);
            assert.equal(server.modelRequests(), modelsBeforeChain);
            for (const read of [first, second]) {
              assert.deepEqual(sourceCustody(read.checkpointCid, directory), {bodies: [], reservations: []});
            }
            assert.deepEqual(writes(), []);
            console.log('packed entered Source reconciliation ' + JSON.stringify({
              transport, checkpoints: [first.checkpointCid, second.checkpointCid], ...cold, phases,
            }));
            continue;
          }
          if (chain === 'cancel') {
            const live = JSON.parse(await child(['source-chain-cancel'], 0));
            const cold = JSON.parse(await child(['source-chain-cold-cancel'], 0));
            assert.notEqual(cold.pid, live.pid);
            assert.deepEqual(cold, {...live, pid: cold.pid});
            assert.equal(cold.runId, first.subject.runId);
            assert.deepEqual(sourceProgress(directory, first.subject.runId).map(source => source.slice(0, 4)),
              [[0, 0, null, 'not_started'], [1, 0, null, 'not_started']]);
          } else if (chain === 'revoke') {
            assert.equal(await child(['source-chain-revoke'], 0), 'revoked');
            assertSourceParked(directory, first.subject.runId, first.checkpointId, first.checkpointCid);
            assert.deepEqual(sourceCustody(second.checkpointCid, directory), {bodies: [], reservations: []});
          } else {
            assert.equal(await child(['source-answer'], 77), 'approved');
            assert.deepEqual(sourceCustody(second.checkpointCid, directory), {bodies: [], reservations: []});
            assert.equal(await child(['source-resume'], 77,
              [databases.left, chain === 'repeat' ? databases.left : databases.right]), 'held');
            assertSourceReceipts(directory, first.subject.runId);
            assert.deepEqual(sourceCustody(second.checkpointCid, directory), {bodies: [], reservations: []});
            assert.deepEqual(writes(), []);
            assert.equal(await child(['answer'], 77), 'approved');
            assert.deepEqual(writes(), []);
            const live = JSON.parse(await child(['rce-resume', 'resubmit', 'apply'], 0));
            const cold = JSON.parse(await child(['rce-resume', 'resubmit'], 0));
            assert.equal(live.status, 'succeeded');
            assert.notEqual(cold.pid, live.pid);
            assert.deepEqual(cold, {...live, pid: cold.pid});
            assert.equal(live.runId, first.subject.runId);
          }
          assert.deepEqual(writes(), chain === 'cancel' || chain === 'revoke' ? [] : expectedWrites);
          const boundaries = (await traces('restart-boundaries.jsonl')).slice(before);
          assert.equal(new Set(boundaries.map(item => item.pid)).size, boundaries.length);
          for (const boundary of boundaries) {
            assert.equal(boundary.ref.runDefinitionCid, first.subject.runDefinitionCid);
          }
          console.log('packed consecutive Source approval ' + JSON.stringify({
            transport, chain, runId: first.subject.runId, checkpoints: [first.checkpointCid, second.checkpointCid],
            phases, boundaries, writes: writes(),
          }));
          if (transport === 'local') await cliSourceChain(chain);
        }
        continue;
      }
      assert(rceEnvironment.PACKED_COMPOSITION_DATABASES);
      const databases = JSON.parse(await readFile(rceEnvironment.PACKED_COMPOSITION_DATABASES, 'utf8'));
      const sources = [databases.left, databases.right];
      const sourceProviderOpenCounts = [];
      const phases = [
        {step: 'rce-submit', argument: 'read-approval', output: 'held', exit: 77},
        {step: 'source-answer', output: 'approved', exit: 77},
        {step: 'source-resume', output: 'held', exit: 77},
        {step: 'answer', output: 'approved', exit: 77},
        {step: 'rce-resume', argument: 'resubmit', apply: true, exit: 0},
        {step: 'rce-resume', argument: 'resubmit', exit: 0},
      ];
      let observations;
      let sourceCheckpointCid: string | undefined;
      let held: ReturnType<typeof sourceCustody> | undefined;
      const sourceHoldings = [];
      for (const [index, phase] of phases.entries()) {
        const output = (await runChild('effect-run.mjs', rceEnvironment,
          [phase.step, ...(phase.argument === undefined ? [] : [phase.argument]),
            ...(phase.apply ? ['apply'] : [])], phase.exit)).trim();
        if (sourceCheckpointCid === undefined) {
          const checkpoint = JSON.parse(await readFile(join(root, 'source-checkpoint.json'), 'utf8'));
          assert.match(checkpoint.checkpointCid, /^sha256:[0-9a-f]{64}$/u);
          sourceCheckpointCid = checkpoint.checkpointCid as string;
        }
        const custody = sourceCustody(sourceCheckpointCid);
        if (index === 0) {
          const key = sourceCheckpointCid + '/source/0';
          assert.deepEqual(custody.bodies.map(body => body.key), [key]);
          assert.deepEqual(custody.reservations.map(row => row.key), ['model-checkpoint:' + key]);
          assert.equal(custody.reservations[0].objects, 1);
          assert.ok(Number(custody.reservations[0].bytes) > 0);
          held = custody;
        } else if (index === 1) {
          assert.deepEqual(custody, held, 'the original Source body and reservation survive answering');
        } else {
          assert.deepEqual(custody, {bodies: [], reservations: []},
            'the successor releases the same Source body and reservation exactly once');
        }
        sourceHoldings.push(custody);
        if (phase.output !== undefined) assert.equal(output, phase.output);
        else {
          normalResult = JSON.parse(output);
          assert.equal(normalResult.status, 'succeeded');
          // Independently: JOIN matches ids 1 and 2; right_amount >= 200
          // keeps only id 2 and the authored literals form this one update.
          assert.deepEqual(normalResult.rows, expectedUpdates);
          assert.deepEqual(normalResult.columns, sourceReadApprovalExpected.columns);
        }
        observations = (await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).slice(sourceCallsBefore)
          .map(line => JSON.parse(line));
        assert.equal(observations.length, index + 1);
        const opens = observations.flatMap(item => item.sourceProviderOpens);
        assert.ok(opens.every(path => sources.includes(path)),
          'only the two bound Source databases may be opened');
        sourceProviderOpenCounts.push(sources.map(path =>
          opens.filter(opened => opened === path).length));
        assert.deepEqual(sourceProviderOpenCounts[index],
          sourceReadApprovalExpected.sourceProviderOpenCounts[index],
          phase.step + ': approval and recovery must not reopen a captured Source');
        const observation = observations[index];
        assert.equal(observation.sourceReadSessions,
          sourceReadApprovalExpected.sourceReadSessions[index]);
        assert.deepEqual([...new Set(observation.sourceReadCommands.map((item: {database: string}) => item.database))],
          index === 0 ? [databases.left] : index === 2 ? [databases.right] : []);
        effectWriteCounts.push(patches().length);
        assert.equal(patches().length, sourceReadApprovalExpected.effectWriteCounts[index],
          phase.step + ': only separate Effect approval may authorize a physical write');
      }
      assert.deepEqual(patches().map(item => ({id: item.path.split('/').at(-1),
        body: JSON.parse(item.body!)})), expectedWrites);
      const modelInputs = (await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).slice(modelCallsBefore);
      assert.deepEqual(modelInputs, [], 'read/Compute/Effect profile installs no Model');
      const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
      const boundaries = (await readFile(join(root, 'restart-boundaries.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line)).filter(item =>
          item.transport === transport && item.ref.runDefinitionCid === ref.runDefinitionCid &&
          item.ref.authorityScopeCid === ref.authorityScopeCid);
      assert.deepEqual(boundaries.map(item => item.boundary),
        sourceReadApprovalExpected.restartBoundaries);
      for (const boundary of boundaries) assert.deepEqual(boundary.ref, ref);
      const submission = JSON.parse(await readFile(join(root, 'rce-submission.json'), 'utf8'));
      const observation = {sourceRevision, transport, case: compositionKind,
        profile: 'two installed Sources, Local Compute and installed Effect; no Model',
        requestId: submission.requestId, submissionRef: submission.submissionRef, ref, submittedFormat: submission.format,
        submittedProgramSha256: createHash('sha256').update(submission.document).digest('hex'),
        sourceDatabases: {left: databases.left, right: databases.right},
        sourceCheckpointCid: JSON.parse(await readFile(join(root,
          'source-checkpoint.json'), 'utf8')).checkpointCid,
        effectCheckpointCid: JSON.parse(await readFile(join(root,
          'source-effect-checkpoint.json'), 'utf8')).checkpointCid,
        sourceProviderOpenCounts,
        sourceReadSessions: observations!.map(item => item.sourceReadSessions),
        modelInputs, effectWriteCounts,
        writes: patches().map(item => ({id: item.path.split('/').at(-1),
          body: JSON.parse(item.body!)})),
        rows: normalResult.rows, columns: normalResult.columns,
        sourceHoldings, restartBoundaries: boundaries};
      await appendFile(join(root, 'composition-acceptance.jsonl'), JSON.stringify(observation) + '\n');
      console.log('packed Source approval acceptance ' + JSON.stringify(observation));
      continue;
    }
    async function retainedModelSettlements(directory = rceEnvironment.ACTQL_LOCAL_STATE_DIR) {
      const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
      const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
      const journal = new DatabaseSync(join(directory,
        stateDirectory, journalDatabaseFile), {readOnly: true});
      try {
        const run = journal.prepare(`
          SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_id') AS runId
          FROM actql_records WHERE namespace = 'client_runs'
            AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
        `).all(ref.runDefinitionCid);
        assert.equal(run.length, 1);
        assert.equal(typeof run[0].runId, 'string');
        const records = journal.prepare(`
          SELECT record_key AS attempt, body FROM actql_records
          WHERE namespace = 'client_model_call_settlements'
            AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?
          ORDER BY record_key
        `).all(ref.runDefinitionCid).map(({attempt, body}) => {
          assert(body instanceof Uint8Array);
          const settlement = JSON.parse(Buffer.from(body).toString('utf8'));
          assert.equal(settlement.attempt_cid, attempt);
          return {slot: settlement.slot as number, digest: createHash('sha256').update(body).digest('hex')};
        }).sort((left, right) => left.slot - right.slot);
        assert.deepEqual(records.map(record => record.slot), [0, 1]);
        return {runId: run[0].runId, records};
      } finally {
        journal.close();
      }
    }
    const beforeSourceEffectReads = queries();
    await rce(async () => {
      effectWriteCounts.push(patches().length);
      assert.equal(patches().length, 0);
      const originalModel = (compositionKind === 'infer' || graphFamily === 'node') && transport === 'local'
        ? await retainedModelSettlements() : undefined;
      assert.equal((await runChild('effect-run.mjs', rceEnvironment,
        ['answer'], committedEffectApprovalExit)).trim(), composed ? 'approved' : '');
      effectWriteCounts.push(patches().length);
      assert.equal(patches().length, 0);
      const done = JSON.parse((await runChild('effect-run.mjs',
        rceEnvironment, ['rce-resume', 'resubmit', 'apply'])).trim());
      normalResult = done;
      effectWriteCounts.push(patches().length);
      assert.equal(done.status, 'succeeded');
      if (composed) {
        assert.deepEqual(done.rows, expectedUpdates);
        assert.deepEqual(patches().map(item => ({id: item.path.split('/').at(-1),
          body: JSON.parse(item.body!)})), expectedWrites);
      } else {
        assert.deepEqual([...done.rows].sort((a, b) => a.Id < b.Id ? -1 : 1), [
          {Id: 'a00000000000001', next_name: 'key-1-processed'},
          {Id: 'a00000000000003', next_name: 'key-3-processed'}]);
        assert.deepEqual(patches().map(item => [item.path.split('/').at(-1),
          item.body]).sort(), [
          ['a00000000000001', '{"Name":"key-1-processed"}'],
          ['a00000000000003', '{"Name":"key-3-processed"}']]);
        assert.equal(done.physicalStop, 'confirmed');
      }
      const beforeCold = server.seen.length;
      const modelRequestsBeforeCold = server.modelRequests();
      const physicalStarts = async () => (await readFile(join(root, 'composition-custody.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean)
        .filter(line => JSON.parse(line).name === 'physical_start_reserved').length;
      const startsBeforeCold = originalModel ? await physicalStarts() : undefined;
      const cold = JSON.parse((await runChild('effect-run.mjs', rceEnvironment,
        ['rce-resume', 'resubmit'])).trim());
      if (originalModel) {
        assert.equal(cold.runId, originalModel.runId);
        assert.deepEqual(await retainedModelSettlements(), originalModel);
        assert.equal(server.modelRequests(), modelRequestsBeforeCold);
        assert.equal(await physicalStarts(), startsBeforeCold);
        console.log((graphFamily ? 'packed Graph Model settlement ' : 'packed ordinary INFER Model settlement ') + JSON.stringify({
          sourceRevision, transport, case: compositionKind, runId: originalModel.runId,
          physicalStop: cold.physicalStop, slots: originalModel.records.map(record => record.slot),
          retainedOnColdRead: originalModel.records.length, addedModelRequests: 0, addedStarts: 0,
        }));
      }
      assert.equal(cold.status, 'succeeded');
      if (!composed) {
        assert.notEqual(cold.pid, done.pid);
        assert.deepEqual(cold, {...done, pid: cold.pid});
        assert.equal(server.seen.length, beforeCold, 'cold Result adds no provider request');
        console.log('packed adopted Source→Compute→Effect ' + JSON.stringify({
          transport, sourceReads: queries() - beforeSourceEffectReads, writes: patches().length, runId: cold.runId,
          physicalStop: cold.physicalStop, applyPid: done.pid, coldPid: cold.pid, addedRequests: 0,
        }));
      }
      if (graphFamily || compositionKind === 'infer') {
        assert.notEqual(cold.pid, done.pid);
        assert.deepEqual(cold, {...done, pid: cold.pid});
        assert.equal(cold.physicalStop, 'confirmed');
        assert.equal(server.seen.length, beforeCold, 'cold composed Result adds no Salesforce request');
        if (graphFamily) {
          assert.deepEqual(await graphModelInputScores(modelCallsBefore), expectedModelInputs,
            'cold Graph Result adds no Model request');
        } else {
          const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
          assert.deepEqual(cold.ref, ref);
          assert.match(cold.runId, /^sha256:[a-f0-9]{64}$/u);
          console.log('packed ordinary INFER cold acceptance ' + JSON.stringify({
            transport, ref, runId: cold.runId, physicalStop: cold.physicalStop,
            applyPid: done.pid, coldPid: cold.pid, addedRequests: server.seen.length - beforeCold,
          }));
        }
      }
      effectWriteCounts.push(patches().length);
      assert.equal(patches().length, composed ? 1 : 2);
    }, 'success');
    if (composed) {
      const calls = (await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line).score);
      const sourceCalls = (await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
      const sourceReadSessions = sourceCalls.slice(sourceCallsBefore).map(item =>
        item.sourceReadSessions);
      const modelInputs = calls.slice(modelCallsBefore).sort((a, b) => a - b);
      assert.deepEqual(sourceReadSessions, expectations.sourceReadSessions,
      'only submission acquires the two Sources; recovery uses captured inputs');
      assert.deepEqual(modelInputs,
        inferEnabled ? expectedModelInputs : [],
        'saved Model results must not be replayed physically');
      assert.deepEqual(effectWriteCounts, expectations.effectWriteCounts);
      const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
      const boundaries = (await readFile(join(root, 'restart-boundaries.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line))
        .filter((item: {transport: string; ref: {runDefinitionCid: string; authorityScopeCid: string}; boundary: string}) => item.transport === transport &&
          item.ref.runDefinitionCid === ref.runDefinitionCid &&
          item.ref.authorityScopeCid === ref.authorityScopeCid);
      assert.deepEqual(boundaries.map(item => item.boundary),
        expectations.restartBoundaries);
      for (const boundary of boundaries) assert.deepEqual(boundary.ref, ref);
      const submission = JSON.parse(await readFile(join(root,
        'rce-submission.json'), 'utf8'));
      const observation = {sourceRevision, transport, case: compositionKind,
        requestId: submission.requestId, submissionRef: submission.submissionRef, ref, submittedFormat: submission.format,
        submittedProgramSha256: createHash('sha256').update(
          submission.document).digest('hex'),
        sourceReadSessions, modelInputs, effectWriteCounts,
        writes: patches().map(item => ({id: item.path.split('/').at(-1),
          body: JSON.parse(item.body!)})), rows: normalResult.rows,
        restartBoundaries: boundaries} as SelectedOutput & Record<string, unknown>;
      if (graphFamily) {
        Object.assign(observation, observeGraphCompositionAcceptance({
          installedSourceProfiles: submission.installedSourceProfiles,
          retainedNamedResults: normalResult.retainedNamedResults,
          readJournal: () => readTwoSourceJournal(rceEnvironment.ACTQL_LOCAL_STATE_DIR!, {includeResultPolicy: true}),
          runDefinitionCid: ref.runDefinitionCid,
        }));
      }
      await appendFile(join(root, 'composition-acceptance.jsonl'),
        JSON.stringify(observation) + '\n');
      console.log('packed composition acceptance ' + JSON.stringify(observation));
    }
    if (ordinaryLocalOnly) continue;
    if (graphReview) {
      server.target.name = 'prior-name';
      const environment = await adoptComposition(graphReview, {storeObjects: compositionStoreObjects});
      const trace = async (name: string) => (await readFile(join(root, name + '.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
      const starts = async () => (await trace('composition-custody'))
        .filter(row => row.name === 'physical_start_reserved').length;
      const sourceOffset = (await trace('source-calls')).length;
      const modelOffset = (await trace('model-calls')).length;
      const boundaryOffset = (await trace('restart-boundaries')).length;
      const patchOffset = patches().length;
      const run = async (args: string[], exit = 0) =>
        (await runChild('effect-run.mjs', environment, args, exit)).trim();
      assert.equal(await run(['rce-submit', 'model-approval'], 77), 'held');
      assert.equal(await run(['model-answer'], 77), 'approved');
      assert.deepEqual(await graphModelInputScores(modelOffset), []);
      assert.equal(await run(['model-resume'], 77), 'held');
      assert.deepEqual(await graphModelInputScores(modelOffset), expectedModelInputs);
      const originalModel = await retainedModelSettlements(environment.ACTQL_LOCAL_STATE_DIR);
      assert.equal(patches().length, patchOffset);
      assert.equal(await run(['answer'], 77), 'approved');
      const boundaries = (await trace('restart-boundaries')).slice(boundaryOffset);
      assert.deepEqual(boundaries.map(row => row.boundary),
        ['model-waiting', 'model-approval-committed', 'capture-waiting', 'approval-committed']);
      const live = JSON.parse(await run(['rce-resume', 'resubmit', 'apply']));
      for (const boundary of boundaries) assert.deepEqual(boundary.ref, live.ref);
      assert.equal(live.runId, originalModel.runId);
      assert.equal(live.status, 'succeeded');
      assert.equal(live.physicalStop, 'confirmed');
      assert.deepEqual(live.rows, expectedUpdates);
      assert.deepEqual(patches().slice(patchOffset).map(item => ({id: item.path.split('/').at(-1),
        body: JSON.parse(item.body!)})), expectedWrites);
      const before = {requests: server.seen.length, starts: await starts()};
      const cold = JSON.parse(await run(['rce-resume', 'resubmit']));
      assert.deepEqual(cold, {...live, pid: cold.pid});
      assert.deepEqual(await retainedModelSettlements(environment.ACTQL_LOCAL_STATE_DIR), originalModel);
      const pids = [...boundaries.map(row => row.pid), live.pid, cold.pid];
      assert.equal(new Set(pids).size, 6);
      assert.deepEqual({requests: server.seen.length, starts: await starts()}, before);
      assert.deepEqual(await graphModelInputScores(modelOffset), expectedModelInputs);
      assert.deepEqual((await trace('source-calls')).slice(sourceOffset).map(row => row.sourceReadSessions),
        [0, 0, 0, 0, 0, 0]);
      console.log('packed Graph Model approval ' + JSON.stringify({sourceRevision, transport,
        runId: live.runId, pids, physicalStop: cold.physicalStop,
        retainedSettlements: originalModel.records.length, addedStarts: 0, addedRequests: 0}));
    }
    if (graphFamily === 'node') {
      const environment: ProfileEnvironment = {...rceEnvironment, PACKED_GRAPH_POLICY: 'absent',
        ACTQL_LOCAL_STATE_DIR: join(root, 'missing-graph-policy-' + transport)};
      const modelsBefore = await readFile(join(root, 'model-calls.jsonl'), 'utf8');
      const sourcesBefore = await readFile(join(root, 'source-calls.jsonl'), 'utf8');
      const custodyTrace = join(root, 'composition-custody.jsonl');
      const custodyBefore = await readFile(custodyTrace, 'utf8');
      const requestsBefore = server.seen.length;
      // The finite profile binds the Result Policy during adoption. The
      // negative fixture differs only by removing that required original.
      await assert.rejects(adoptComposition(environment),
        (error: unknown) => {
          assert(error instanceof Error && 'status' in error);
          assert.equal(error.status, 1);
          assert('stderr' in error && 'stdout' in error);
          assert.equal(String(error.stderr).trim(), 'actql-native-client: LocalHostAdoptionRefused');
          assert.equal(String(error.stdout).trim(), '');
          return true;
        });
      const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
      const databasePath = join(environment.ACTQL_LOCAL_STATE_DIR, stateDirectory, journalDatabaseFile);
      const databaseExists = await stat(databasePath).then(() => true, error => {
        assert.equal(error.code, 'ENOENT');
        return false;
      });
      if (databaseExists) {
        const journal = new DatabaseSync(databasePath, {readOnly: true});
        try {
          const table = journal.prepare(
            "SELECT name FROM sqlite_schema WHERE type = 'table' AND name = 'actql_records'").get();
          if (table) {
            const count = journal.prepare('SELECT count(*) AS count FROM actql_records WHERE namespace = ?');
            for (const namespace of ['client_runs', 'client_local_signing_candidate_originals',
              'client_local_signing_result_originals', 'client_local_host_attestation_prepared_originals',
              'client_model_call_originals', 'client_model_call_settlements', 'client_effect_row_receipt']) {
              assert.equal(count.get(namespace)!.count, 0, namespace);
            }
          }
        } finally {
          journal.close();
        }
      }
      assert.equal(await readFile(custodyTrace, 'utf8'), custodyBefore);
      assert.equal(await readFile(join(root, 'model-calls.jsonl'), 'utf8'), modelsBefore);
      assert.equal(await readFile(join(root, 'source-calls.jsonl'), 'utf8'), sourcesBefore);
      assert.equal(server.seen.length, requestsBefore);
      console.log('packed Graph policy refusal ' + JSON.stringify({sourceRevision,
        transport, phase: 'adopt', code: 'LocalHostAdoptionRefused',
        runs: 0, signatures: 0, addedStarts: 0, requests: 0, sourceReadSessions: 0}));
    }
    if (compositionKind === 'infer-text' || graphFamily === 'node') {
      // Positive execution above must pass first: a missing Result Policy is
      // not evidence that a row assertion refused the independent bad input.
      const variants = graphFamily ? ['duplicate-key', 'null-property'] : ['duplicate', 'null'];
      for (const variant of variants) {
        const modelBefore = await readFile(join(root, 'model-calls.jsonl'), 'utf8');
        const sourceBefore = graphFamily ? await readFile(join(root, 'source-calls.jsonl'), 'utf8') : undefined;
        const writeBefore = server.seen.filter(item => item.method === 'PATCH').length;
        const environment: ProfileEnvironment = {
          ...rceEnvironment,
          ACTQL_LOCAL_STATE_DIR: join(root, 'assertion-' + variant + '-' + transport),
        };
        const adopted = await adoptComposition(environment, {filenames: 'composition-' + variant + '-databases.json'});
        const refusal = JSON.parse((await runChild('effect-run.mjs', adopted,
          ['assertion-refusal', variant])).trim());
        assert.equal(refusal.state.status, 'failed');
        assert.equal(await readFile(join(root, 'model-calls.jsonl'), 'utf8'), modelBefore,
          'bad assertion rows must be rejected before any Model call');
        assert.equal(server.seen.filter(item => item.method === 'PATCH').length, writeBefore);
        if (graphFamily) {
          const observations = (await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
            .slice(sourceBefore!.length).trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
          assert.deepEqual(observations, [{sourceIo: 0, sourceReads: 0,
            sourceReadSessions: 0, sourceReadCommands: [], sourceProviderOpens: []}],
          'the refusal process records a snapshot but performs no Source I/O');
        }
        const observation = {sourceRevision, transport, ...refusal,
          modelCalls: 0, writes: 0, checkpoints: 0,
          ...(graphFamily ? {sourceReadSessions: 0, case: compositionKind} : {})};
        await appendFile(join(root, 'composition-assertion-refusals.jsonl'),
          JSON.stringify(observation) + '\n');
        console.log('packed composition assertion refusal ' + JSON.stringify(observation));
      }
    }
    if (!composed) {
      // The preceding public execution and independent rows establish semantic
      // validity. Reuse its exact bytes in a fresh source-only installation;
      // this different installation's refusal alone is not a validity check.
      // Removing the Effect profile removes its declarations as well as its
      // executor; the earlier static refusal is not implementation selection.
      const submission = JSON.parse(await readFile(join(root,
        'rce-submission.json'), 'utf8'));
      const programSha256 = createHash('sha256').update(
        submission.document).digest('hex');
      const directory = join(root, 'unsupported-rce-' + transport);
      const providerBefore = server.seen.slice();
      await adoptSalesforceReadSiteForTest({...sourceAdoption, directory, results: ['answer', 'updates'],
        sourceInOperatorConfig: false, configuredHttps: transport === 'https',
        prepareOperator: transport === 'https' ? async source => {
          const configPath = join(source, 'config.json');
          const accountPath = join(source, 'account.json');
          const config = JSON.parse(await readFile(configPath, 'utf8'));
          const local = config.native.local;
          const account = JSON.parse(await readFile(accountPath, 'utf8'));
          local.effect_review_readers = [local.principal, admissionReviewReader];
          account.entries.push({...residentSourceFixturePermission('admission-review-reader', 'run', 'read'),
            principal: {any_of: [admissionReviewReader]}, connection: {any_of: [local.connection]}});
          account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
            left.entry_id.localeCompare(right.entry_id));
          await Promise.all([writeFile(configPath, canonicalJson(config)),
            writeFile(accountPath, canonicalJson(account))]);
        } : undefined});
      const unsupportedEnvironment: ProfileEnvironment = {...rceEnvironment,
        ACTQL_LOCAL_STATE_DIR: directory, PACKED_ADOPTED_SOURCE_ONLY: '1', PACKED_ADOPTED_SOURCE_EFFECT: '0'};
      assert.deepEqual(server.seen, providerBefore, 'Source-only adoption performs no provider I/O');
      assert.equal((await runChild('effect-run.mjs', unsupportedEnvironment,
        ['rce-empty'])).trim(), 'empty');
      const journalBefore = readTwoSourceJournal(
        unsupportedEnvironment.ACTQL_LOCAL_STATE_DIR);
      assert.deepEqual(journalBefore, [], 'fresh installation has no accepted Run');
      assert.deepEqual(server.seen, providerBefore, 'opening restores without provider I/O');
      const refusal = JSON.parse((await runChild('effect-run.mjs',
        unsupportedEnvironment, ['rce-unsupported', programSha256])).trim());
      assert.equal(refusal.code, 'SubmissionNotAccepted');
      assert.equal(refusal.lookup.kind, 'not_accepted');
      assert.deepEqual(refusal.lookup.problem,
        {code: 'ClientProgramRejected', classification: 'operation_failed'});
      assert.equal(refusal.lookup.admission, undefined);
      assert.equal(refusal.programSha256, programSha256);
      const journalAfter = readTwoSourceJournal(
        unsupportedEnvironment.ACTQL_LOCAL_STATE_DIR);
      assert.deepEqual(journalAfter, journalBefore,
        'unsupported input creates no Run, dispatch or physical-start reservation');
      assert.deepEqual(server.seen, providerBefore,
        'unsupported input performs no provider HTTP request, including source reads or Effect writes');
      console.log('packed missing Effect contract admission ' + JSON.stringify({
        transport, sourceRevision, programSha256,
        profile: 'installed Salesforce Source; no Effect declaration or execution profile',
        positive: 'same bytes completed Read→Compute→Effect with independent rows',
        ...refusal, providerRequests: 0, journalBefore, journalAfter}));
      const signedSource: ProfileEnvironment = {...unsupportedEnvironment,
        NODE_OPTIONS: [unsupportedEnvironment.NODE_OPTIONS, '--import=./signed-source-journal.mjs'].filter(Boolean).join(' '),
        PACKED_SIGNED_SOURCE_JOURNAL: '1'};
      const signedSourceObservation = async (step: string) => {
        const observed = JSON.parse(await readFile(join(root, 'signed-source-observation.json'), 'utf8'));
        assert.deepEqual(observed.work, {runs: 1, dispatchReservations: 1, physicalReservations: 1});
        assert.deepEqual(observed.databases, {combined: 1, legacy: []});
        if (step === 'admission-foreign-actor') assert.equal(observed.writes, 0);
        console.log('packed signed Source ' + JSON.stringify({transport, step, ...observed}));
      };
      const acquisitionBefore = server.seen.length;
      assert.equal((await runChild('effect-run.mjs', signedSource,
        ['admission-original'])).trim(), 'accepted');
      assert.deepEqual(server.seen.slice(acquisitionBefore).map(item => item.path), [
        '/services/data/v62.0/sobjects/Test_Record__c/describe',
        '/services/data/v62.0/query',
      ]);
      await signedSourceObservation('acquisition');
      const state = unsupportedEnvironment.ACTQL_LOCAL_STATE_DIR;
      const signedSourceDatabase = join(state, 'state/client.sqlite3');
      for (const file of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
        'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3',
        'checkpoints/private-store/delivery-attempts.sqlite3']) {
        await assert.rejects(access(join(state, file)), {code: 'ENOENT'});
      }
      const readCustody = () => {
        const database = new DatabaseSync(signedSourceDatabase, {readOnly: true});
        try {
          const read = database.prepare(`SELECT record_key, revision, CAST(body AS TEXT) AS wire
            FROM actql_records WHERE namespace = ? ORDER BY record_key`);
          return {requests: read.all('client_runs'), intents: read.all('client_submitted_intents'),
            issued: read.all('client_submitted_intent_custody')};
        } finally { database.close(); }
      };
      const originalCustody = readCustody();
      const providerAtAcceptance = server.seen.slice();
      const observeOriginal = async (step: string, environment = signedSource) => {
        assert.equal((await runChild('effect-run.mjs', environment,
          [step, programSha256])).trim(), step);
        assert.deepEqual(server.seen, providerAtAcceptance,
          step + ' cannot reacquire Source rows, refresh targets or dispatch an Effect');
        await signedSourceObservation(step);
        await appendFile(join(root, 'admission-precedence-' + transport + '.jsonl'),
          JSON.stringify({step, transport, sourceRevision, programSha256,
            providerRequests: server.seen.length - providerAtAcceptance.length,
            custody: readCustody()}) + '\n', {mode: 0o600});
      };
      for (const step of ['admission-replay', 'admission-conflict']) {
        await observeOriginal(step);
        assert.deepEqual(readCustody(), originalCustody,
          step + ' cannot replace original intent or create Run/dispatch custody');
      }
      // Corrupt exactly one test-owned retained intent after the Host process
      // has exited. Preserve the original before mutation and restore it even
      // if the public assertion fails. Do not replace the journal Owner.
      const originalIntent = originalCustody.intents.find(row =>
        JSON.parse(JSON.parse(String(row.wire)).reference).nonce === 'admission-original');
      assert.ok(originalIntent);
      const evidence = join(root, 'admission-custody-' + transport + '.json');
      await writeFile(evidence, JSON.stringify(originalCustody), {mode: 0o600});
      const replaceIntent = (wire: string) => {
        const database = new DatabaseSync(signedSourceDatabase);
        try {
          assert.equal(Number(database.prepare(`UPDATE actql_records SET body = ?
            WHERE namespace = 'client_submitted_intents' AND record_key = ?`)
            .run(Buffer.from(wire, 'utf8'), originalIntent.record_key).changes), 1);
        } finally { database.close(); }
      };
      const originalWire = String(originalIntent.wire);
      const originalRecord = JSON.parse(originalWire);
      const admission = JSON.parse(originalRecord.run_admission);
      const request = JSON.parse(admission.request);
      const originalCid = request.intent_fingerprint_cid;
      const wrongCid = 'sha256:' + '0'.repeat(64);
      assert.match(originalCid, /^sha256:[0-9a-f]{64}$/);
      assert.notEqual(originalCid, wrongCid);
      request.intent_fingerprint_cid = wrongCid;
      const damagedWire = JSON.stringify({...originalRecord, run_admission: JSON.stringify({
        ...admission, request: JSON.stringify(request),
      })});
      assert.notEqual(damagedWire, originalWire);
      replaceIntent(damagedWire);
      try {
        const damagedCustody = readCustody();
        await observeOriginal('admission-unknown');
        assert.deepEqual(readCustody(), damagedCustody,
          'unknown custody cannot be repaired or recorded as a fresh unsupported rejection');
      } finally { replaceIntent(originalWire); }
      assert.deepEqual(readCustody(), originalCustody);
      await observeOriginal('admission-replay');
      assert.deepEqual(readCustody(), originalCustody);
      if (transport === 'https') {
        await observeOriginal('admission-foreign-actor');
        assert.deepEqual(readCustody(), originalCustody,
          'current principal refusal cannot consume or replace original custody');
      }
      // Reopen the same adopted Journal without the physical Source provider.
      // Retain the adopted selection so the original Run remains readable.
      const withoutSource = {...signedSource, PATH: dirname(process.execPath)};
      await observeOriginal('admission-without-source', withoutSource);
      assert.deepEqual(readCustody(), originalCustody,
        'new execution support cannot replace the existing accepted intent');
      console.log('packed existing admission precedence ' + JSON.stringify({
        transport, sourceRevision, programSha256,
        profile: 'installed Salesforce Source; no Effect execution profile',
        cases: ['same-intent replay', 'changed unsupported intent', 'corrupt original intent',
          'restored original replay', ...(transport === 'https' ? ['current recognized principal refusal'] : []),
          'same intent without current Source execution profile'],
        providerRequests: 0, originalRuns: originalCustody.requests.length,
        preservedIntent: originalIntent.record_key}));
    }
    const writesBeforeStale = structuredClone(patches());
    await rce(async () => {
      server.target.name = 'changed-after-preview';
      assert.equal((await runChild('effect-run.mjs', rceEnvironment,
        ['answer'], committedEffectApprovalExit)).trim(), composed ? 'approved' : '');
      const done = JSON.parse((await runChild('effect-run.mjs',
        rceEnvironment, ['rce-resume', 'apply'])).trim());
      assert.equal(done.status, 'failed');
    }, 'stale');
    assert.deepEqual(patches(), writesBeforeStale,
      'a stale target must leave the complete PATCH history unchanged');
    if (inferEnabled && graphFamily !== 'edge') {
      server.target.name = 'prior-name';
      const writesBeforeLost = patches().length;
      const modelsBeforeLost = (await readFile(join(root, 'model-calls.jsonl'),
        'utf8')).trim().split('\n').filter(Boolean).length;
      const sourcesBeforeLost = (await readFile(join(root, 'source-calls.jsonl'),
        'utf8')).trim().split('\n').filter(Boolean).length;
      await rce(async () => {
        assert.equal(patches().length, writesBeforeLost);
        assert.equal((await runChild('effect-run.mjs', rceEnvironment,
          ['answer'], 77)).trim(), 'approved');
        assert.equal(patches().length, writesBeforeLost);
        server.target.loseReply = true;
        for (let restart = 0; restart < 2; restart++) {
          const done = JSON.parse((await runChild('effect-run.mjs', rceEnvironment,
            restart === 0 ? ['rce-resume', 'apply'] : ['rce-resume'])).trim());
          assert.equal(done.status, 'needs_reconciliation',
            'a lost Effect response cannot become success or an unconditional resend');
          assert.deepEqual(patches().slice(writesBeforeLost).map(item => ({
            id: item.path.split('/').at(-1), body: JSON.parse(item.body!)})), expectedWrites);
        }
      }, 'lost-reply');
      assert.deepEqual((await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).slice(modelsBeforeLost)
        .map(line => JSON.parse(line).score).sort((a, b) => a - b), expectedModelInputs);
      assert.deepEqual((await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
        .trim().split('\n').filter(Boolean).slice(sourcesBeforeLost)
        .map(line => JSON.parse(line).sourceReadSessions), expectations.sourceReadSessions);
      console.log('packed ' + transport + ' composed lost Effect response → reconciliation without resend passed');
      for (const boundary of ['expired-checkpoint', 'current-denial', 'valid-approval-after-answer-deadline']) {
        server.target.name = 'prior-name';
        const currentAccountProbe = boundary === 'current-denial';
        const scenario: ProfileEnvironment = {...rceEnvironment,
          ACTQL_LOCAL_STATE_DIR: join(root, 'rce-' + compositionKind + '-' + transport + '-' + boundary),
          PACKED_RECORD_EFFECT_DEADLINE: '1'};
        // Keep the original submit and signer. The adopted HTTPS profile
        // allows the later process to observe the operator's current Account.
        const environment = await adoptComposition(scenario, {
          configuredHttps: currentAccountProbe ? true : undefined, storeObjects: compositionStoreObjects,
        });
        const writesBefore = patches().length;
        const modelsBefore = (await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).length;
        const sourcesBefore = (await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).length;
        await rce(async () => {
          assert.equal(patches().length, writesBefore);
          if (boundary !== 'expired-checkpoint') {
            assert.equal((await runChild('effect-run.mjs', environment,
              ['answer'], 77)).trim(), 'approved');
          }
          assert.equal(patches().length, writesBefore,
            'committing approval cannot itself send the Effect');
          const approved = boundary === 'valid-approval-after-answer-deadline';
          const deadline = JSON.parse(await readFile(join(root, 'effect-deadline.json'), 'utf8'));
          const recovery: ProfileEnvironment = currentAccountProbe
            ? {...environment, PACKED_DENY_EFFECT: '1', PACKED_RCE_TRANSPORT: 'https'}
            : {...environment, PACKED_EFFECT_PAST_DEADLINE: '1'};
          let previousPid = deadline.pid;
          for (let restart = 0; restart < 2; restart++) {
            const args = boundary === 'expired-checkpoint'
              ? ['rce-resume', 'expired-on-connect']
              : restart === 0 ? ['rce-resume', 'apply'] : ['rce-resume'];
            const requestsBeforeResume = server.seen.length;
            const done = JSON.parse((await runChild('effect-run.mjs', recovery,
              args)).trim());
            if (currentAccountProbe) {
              console.log('packed composed current Account observation ' + JSON.stringify({
                transport: recovery.PACKED_RCE_TRANSPORT, runId: done.runId, pid: done.pid,
                status: done.status, terminalError: done.terminalError, deniedAccountReads: done.deniedAccountReads,
                addedRequests: server.seen.length - requestsBeforeResume, writes: patches().length - writesBefore,
              }));
            }
            assert.deepEqual(done.ref, deadline.ref);
            assert.equal(done.runId, deadline.runId);
            assert.notEqual(done.pid, previousPid);
            previousPid = done.pid;
            if (!approved || restart > 0) assert.equal(server.seen.length, requestsBeforeResume);
            // The common waiting-exit contract cancels an unanswered expired
            // Checkpoint; resumed current-authority refusal fails before send.
            const expectedStatus = approved ? 'succeeded'
              : boundary === 'expired-checkpoint' ? 'cancelled' : 'failed';
            assert.equal(done.status, expectedStatus,
              'the same Run must respect the Checkpoint closure and current account');
            if (currentAccountProbe) {
              assert.ok(done.deniedAccountReads > 0, 'the adopted Host observes the denied current Account');
              assert.equal(done.terminalError, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
              assert.equal(done.physicalStop, 'confirmed');
            }
            const writes = patches().slice(writesBefore).map(item => ({
              id: item.path.split('/').at(-1), body: JSON.parse(item.body!)}));
            assert.deepEqual(writes, approved ? expectedWrites : [],
              'a closed unanswered Checkpoint or current denial cannot authorize a send');
            if (approved) {
              assert.equal(done.physicalStop, 'confirmed');
              assert.ok(done.observedAt > Date.parse(deadline.expiresAt));
              assert.deepEqual(done.unavailableResults, ['classified', 'updates']);
              console.log('packed composed signed expiry observation ' + JSON.stringify({
                phase: restart === 0 ? 'apply' : 'cold', runId: done.runId, pid: done.pid,
                expiresAt: deadline.expiresAt, observedAt: done.observedAt, physicalStop: done.physicalStop,
                writes, addedRequests: server.seen.length - requestsBeforeResume, unavailableResults: done.unavailableResults,
              }));
            }
          }
        }, boundary, environment);
        assert.deepEqual((await readFile(join(root, 'model-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).slice(modelsBefore)
          .map(line => JSON.parse(line).score).sort((a, b) => a - b), expectedModelInputs);
        assert.deepEqual((await readFile(join(root, 'source-calls.jsonl'), 'utf8'))
          .trim().split('\n').filter(Boolean).slice(sourcesBefore)
          .map(line => JSON.parse(line).sourceReadSessions),
        boundary === 'expired-checkpoint' ? expectations.sourceReadSessions!.slice(0,3)
          : expectations.sourceReadSessions);
        const transportLabel = currentAccountProbe && transport === 'local' ? 'local→https' : transport;
        console.log('packed ' + transportLabel + ' composed ' + boundary + ' → same Run with current authorization and no replay passed');
      }
    }
    console.log('packed ' + transport +
      ' ' + compositionKind + ' Read→Compute→Effect recovery passed');
  }
  }
  // Same acquisition and JOIN semantics, with only a terminal Effect added.
  // Reuse the dedicated Host, signed approval and durable restart driver.
  for (const kind of optionalCases) for (const transport of ['local', 'https']) {
    childBoundary = {source: 'optional-effect', protocol: transport};
    const pair: {rows: unknown; columns: unknown; selections: Selection[]}[] = [];
    for (const enabled of [false, true]) {
      server.target.name = 'prior-name';
      const fixtureEnvironment: ProfileEnvironment = {...effectEnvironment,
        PACKED_RCE_TRANSPORT: transport, PACKED_COMPOSED_INFER: '1',
        PACKED_OPTIONAL_EFFECT_KIND: kind, PACKED_OPTIONAL_EFFECT_ENABLED: enabled ? '1' : '0',
        NODE_EXTRA_CA_CERTS: join(root, 'org.crt'),
        ACTQL_LOCAL_STATE_DIR: join(root, 'optional-effect-' + kind + '-' + transport + '-' + enabled)};
      const environment = await adoptDuckDbComposition(fixtureEnvironment, {
        filenames: 'optional-effect-databases.json', broad: kind === 'broad-text',
      });
      const lines = async (name: string) => (await readFile(join(root, name), 'utf8'))
        .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
      const sourceBefore = (await lines('source-calls.jsonl')).length;
      const modelBefore = await readFile(join(root, 'model-calls.jsonl'), 'utf8');
      const writesBefore = server.seen.filter(item => item.method === 'PATCH').length;
      const patches = () => server.seen.filter(item => item.method === 'PATCH').slice(writesBefore);
      assert.equal((await runChild('effect-run.mjs', environment,
        ['rce-submit', 'optional-' + kind + '-' + enabled], 77)).trim(), 'held');
      const writeCounts = [patches().length];
      assert.equal(patches().length, 0, 'no write before approval, including the pure member');
      if (enabled) {
        assert.equal((await runChild('effect-run.mjs', environment, ['answer'], 77)).trim(), 'approved');
        writeCounts.push(patches().length);
        assert.equal(patches().length, 0, 'persisting approval does not dispatch the Effect');
      }
      let result;
      for (let restart = 0; restart < 2; restart++) {
        result = JSON.parse((await runChild('effect-run.mjs', environment,
          ['rce-resume', 'resubmit', ...(enabled && restart === 0 ? ['apply'] : [])])).trim());
        assert.equal(result.status, 'succeeded');
        assert.deepEqual(result.rows, optionalEffectExpectations.rows);
        assert.deepEqual(result.columns, optionalEffectExpectations.columns);
        writeCounts.push(patches().length);
      }
      const expected = optionalEffectExpectations[enabled ? 'withEffect' : 'withoutEffect'];
      const sourceCalls: SourceReadObservation[] = (await lines('source-calls.jsonl')).slice(sourceBefore);
      assert.deepEqual(sourceCalls.map(item => item.sourceReadSessions), expected.sourceReadSessions);
      const databases = JSON.parse(await readFile(environment.PACKED_COMPOSITION_DATABASES!, 'utf8'));
      const expectedDatabases = [databases.left, databases.right].sort();
      const commands = sourceCalls[0].sourceReadCommands;
      assert.deepEqual([...new Set(commands.map(item => item.database))].sort(),
        expectedDatabases, 'both exact used Sources are read, once each');
      const source = JSON.parse(await readFile(join(environment.ACTQL_LOCAL_STATE_DIR,
        'source', 'source-installation.json'), 'utf8')).native.source;
      const selectedCandidate = kind === 'broad-text' ? 'broadQuery' : 'nativeQuery';
      const priority = kind === 'broad-text' ? ['broadQuery', 'nativeQuery'] : ['nativeQuery', 'broadQuery'];
      assert(duckDbComposition);
      const selections: Selection[] = [source, ...source.additional_sources].map(binding => {
        const database = join(environment.ACTQL_LOCAL_STATE_DIR, binding.database_file);
        const reads = commands.filter(command => command.database === database);
        assert.equal(new Set(reads.map(read => read.session)).size, 1);
        assert.deepEqual(binding.acquisition_planning, {policy: 'priority', priority});
        for (const read of reads) {
          assert.equal(typeof read.sql, 'string');
          // Native pushes the checked predicate into DuckDB. Broad scans the
          // same database and applies that predicate in the common Host.
          assert.equal(/\bWHERE\b/iu.test(read.sql!), selectedCandidate === 'nativeQuery',
            'the actual physical read uses the selected provider');
        }
        return {database: binding.database_file, sourceRef: binding.source_ref, selectedCandidate};
      });
      assert.equal(selections.length, 2, 'observe actual selection for both acquisitions');
      assert.deepEqual(selections.map(selection => selection.sourceRef).sort(), [...duckDbComposition.sources].sort());
      for (const recovered of sourceCalls.slice(1)) {
        assert.deepEqual(recovered.sourceProviderOpens, []);
        assert.equal(recovered.sourceIo, 0, 'recovery must not execute any provider SQL');
      }
      assert.equal(await readFile(join(root, 'model-calls.jsonl'), 'utf8'), modelBefore,
        'no Model is present in either submitted Program');
      assert.deepEqual(writeCounts, expected.writeCounts);
      const writes = patches().map(item => ({id: item.path.split('/').at(-1), body: JSON.parse(item.body!)}));
      assert.deepEqual(writes, enabled ? optionalEffectExpectations.writes : []);
      const ref = JSON.parse(await readFile(join(root, 'effect-ref.json'), 'utf8'));
      const boundaries = (await lines('restart-boundaries.jsonl')).filter((item: {transport: string; ref: {runDefinitionCid: string; authorityScopeCid: string}; boundary: string}) => item.transport === transport &&
        item.ref.runDefinitionCid === ref.runDefinitionCid && item.ref.authorityScopeCid === ref.authorityScopeCid);
      assert.deepEqual(boundaries.map(item => item.boundary), expected.restartBoundaries);
      for (const boundary of boundaries) assert.deepEqual(boundary.ref, ref);
      const evidence = readCommittedRunSourceEvidence(environment.ACTQL_LOCAL_STATE_DIR,
        ref.runDefinitionCid, expectedDatabases);
      assert.deepEqual(evidence.map(item => item.source_ref).sort(), selections.map(item => item.sourceRef).sort());
      const sourceEvidenceCids = evidence.map(item => item.source_evidence_cid);
      assert.equal(new Set(sourceEvidenceCids).size, 2);
      const submission = JSON.parse(await readFile(join(root, 'rce-submission.json'), 'utf8'));
      const observation = {sourceRevision, kind, transport, effectEnabled: enabled,
        requestId: submission.requestId, submissionRef: submission.submissionRef, ref, submittedFormat: submission.format,
        submittedProgramSha256: createHash('sha256').update(submission.document).digest('hex'),
        sourceReadSessions: sourceCalls.map(item => item.sourceReadSessions),
        modelCalls: 0, writeCounts, writes, selections, sourceEvidenceCids,
        rows: result.rows, columns: result.columns, restartBoundaries: boundaries};
      await appendFile(join(root, 'optional-effect-acceptance.jsonl'), JSON.stringify(observation) + '\n');
      console.log('packed optional Effect acceptance ' + JSON.stringify(observation));
      pair.push(observation);
    }
    assert.deepEqual(pair[0].rows, pair[1].rows);
    assert.deepEqual(pair[0].columns, pair[1].columns);
    assert.deepEqual(pair[0].selections, pair[1].selections,
      'each original Source uses the same provider with or without the Effect');
  }
  if (composed && !modelEntryUnknownOnly && !modelResponseTimeout && !modelStoreCapacity && !immediateAfterApprovalOnly && !graphRawCapacityOnly) {
    const boundaries = (await readFile(join(root, 'restart-boundaries.jsonl'), 'utf8'))
      .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
    for (const transport of ordinaryLocalOnly ? ['local'] : ['local', 'https']) {
      assert.ok(boundaries.some(item => item.transport === transport &&
        item.boundary === 'capture-waiting'));
      assert.ok(boundaries.some(item => item.transport === transport &&
        item.boundary === 'approval-committed'));
    }
    console.log('packed composed Host + execution process termination at durable capture and approval passed');
  }
  if (!graphRawCapacityOnly) console.log('packed public Client Read→Compute→Effect passed');
  if (!admissionOnly && compositionCases.includes('source')) {
    const name = 'packed-source-authorization.mjs';
    await copyFile(join(repository, 'scripts', 'fixtures', name), join(root, name));
    for (const transport of ['local', 'https']) {
      const directory = join(root, 'source-authorization-' + transport);
      const original = await adoptSalesforceReadSiteForTest({...sourceAdoption, directory, cancellation: true});
      const account = JSON.parse(original.toString('utf8')) as {
        entries: readonly {entry_id: string; operation: {any_of: readonly string[]}}[];
      };
      const publicationGrant = account.entries.find(entry => entry.entry_id === 'publish');
      assert.ok(publicationGrant);
      assert.deepEqual(publicationGrant.operation.any_of, ['publish', 'submit']);
      const submitOnly = canonicalJson({...account, entries: account.entries.map(entry =>
        entry === publicationGrant ? {...entry, operation: {...entry.operation, any_of: ['submit']}} : entry)});
      if (transport === 'local') {
        const noSubmit = canonicalJson({...account, entries: account.entries.filter(entry =>
          entry !== publicationGrant && entry.entry_id !== 'source-write')});
        for (const [suffix, wire] of [['-no-submit', noSubmit], ['-submit-only', submitOnly]]) {
          await adoptSalesforceReadSiteForTest({...sourceAdoption, directory: directory + suffix,
            cancellation: true,
            prepareOperator: source => writeFile(join(source, 'account.json'), wire)});
        }
      } else {
        await writeFile(directory + '-submit-only.json', submitOnly, {flag: 'wx', mode: 0o600});
      }
      const before = server.seen.length;
      const evidence = JSON.parse((await runChild('packed-source-authorization.mjs',
        {HOME: childEnvironment.HOME, PATH: childEnvironment.PATH, NODE_EXTRA_CA_CERTS: join(root, 'org.crt')},
        [transport])).trim());
      assert.deepEqual(server.seen.slice(before).map(item => item.path), [
        '/services/data/v62.0/sobjects/Test_Record__c/describe',
        '/services/data/v62.0/query'], 'only an allowed submission reads Salesforce');
      console.log('packed configured Source retains submission and cancellation behavior ' +
        JSON.stringify({transport, providerRequests: 2, ...evidence}));
    }
  }
  if (!admissionOnly && compositionCases.includes('source')) await checkImmediateEffects();
  if (normalRelease !== undefined) {
    await normalRelease.verifyUnchanged();
    auditPackedPackages(root, normalRelease.manifest.cohort.packages);
  }
  passed = true;
} finally {
  await server.close();
  if (passed && !process.argv.includes('--keep-artifacts')) await rm(root, {recursive: true, force: true});
  else if (passed) console.log('Preserved packed composition evidence at ' + root);
  else console.error('Preserved failed packed composition at ' + root);
}
