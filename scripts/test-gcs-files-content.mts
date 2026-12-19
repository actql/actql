// Explicitly authorized read-only real-service acceptance. No object setup,
// writes, deletes, IAM mutation, alternate acquisition or reference issuer.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import {isAbsolute, join} from 'node:path';
import {userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import * as moon from '../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {connectEmbeddedLocal} from '../adapters/host-node/embedded-local.mjs';
import {loadInstalledSource} from '../adapters/host-node/installed-source.mjs';
import {selectInstalledHostEnvironment} from '../adapters/host-node/installed-host-policy.mjs';
import {createInstalledLoaderParent} from '../adapters/host-node/fixtures/installed-loader-parent.fixture.mjs';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest} from './fixtures/native-https-site-adoption.mjs';
import {connect as connectRemote, type CheckOutcome, type Client, type DynamicRow, type Execution, type RunReference} from '../packages/sdk/index.mjs';
import type {HostLookupExecutionPolicy} from '../packages/local-node/host-policy.d.ts';
import {canonicalJson} from '../packages/sdk/host-port.mjs';
import {restoreGcsSourceDeclaration} from '../adapters/connectors/gcs/host/gcs-source-declaration.mjs';
import {fixtureCertificates} from '../adapters/site-node/https-exchange-fixture.mjs';
import {createCommandEvidence} from './packed-query-evidence.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {checkGcsAcceptanceEnvironment, gcsAcceptancePrograms, gcsContentFixturePageBytes as pageBytes} from './gcs-files-content-environment.mjs';
import {createGcsAcceptanceCredential} from './gcs-files-content-credential.mjs';

type Environment = ReturnType<typeof checkGcsAcceptanceEnvironment>;
type CredentialObservation = ReturnType<ReturnType<typeof createGcsAcceptanceCredential>['observation']>;
type RestartObservation = {complete: boolean; pid: number; credentialCalls: number};
type Case = {
  entrance: string; name: string; runRef: RunReference; state: Awaited<ReturnType<Execution['wait']>>;
  complete: boolean; rows?: DynamicRow[]; description?: Awaited<ReturnType<ReturnType<Execution['result']>['describe']>>;
  credential?: CredentialObservation;
};
type PreparationDetail = Partial<Record<'boundary' | 'task' | 'code' | 'issueTag' | 'requirementTag' | 'nestedIssueTag', unknown>>;
type Report = {
  version: string; source: ReturnType<typeof checkoutState>; runtimeSha256: string; environment: Environment;
  startedAt: string; complete: boolean; cases: Case[]; limitations: string[];
  harnessInputs?: {path: string; bytes: number; sha256: string}[];
  preparationDiagnostics?: (PreparationDetail & {event: string})[];
  restarts?: RestartObservation[]; credential?: CredentialObservation; endedAt?: string;
  failure?: {code: unknown; issue: unknown; outcome: unknown; message: string};
};
type ContentEvidence = {
  $actql_ref: string; media_type: string; metadata: {content_cid: string; size_bytes: number;
    truncated: boolean; issuer_evidence: {issuer_kind: string}};
};

const runtimeUrl = new URL('../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const runtime = moon as typeof moon & Parameters<typeof createInstalledLoaderParent>[0]['moon'] &
  Parameters<typeof loadInstalledSource>[1]['moon'];

const repository = fileURLToPath(new URL('../', import.meta.url));
const configurationPath = process.argv[2];
assert.ok(isAbsolute(configurationPath ?? ''), 'Explicit absolute authorized environment manifest required');
const configuration = checkGcsAcceptanceEnvironment(JSON.parse(await readFile(configurationPath, 'utf8')));
assert.ok(configuration.expectedObjects.length <= 3 &&
  configuration.expectedObjects.every(object => object.sizeBytes <= pageBytes),
'This finite acceptance profile supports at most three objects of at most 8192 bytes');
const source = checkoutState(repository);
const runtimeSha256 = createHash('sha256').update(await readFile(runtimeUrl)).digest('hex');
const evidence = createCommandEvidence({scratch: join(repository, '..', '.codex-scratch'),
  prefix: 'gcs-real-content-', revision: source.revision, cwd: repository});
const scratch = {path: evidence.directory};
const record: Report = {version: 'actql-real-gcs-content-acceptance/0.1', source,
  runtimeSha256, environment: configuration, startedAt: new Date().toISOString(),
  complete: false, cases: [], limitations: [
    'source-built public diagnostic, not clean packed distribution acceptance',
    'no GCS writes, deletion, version-change injection or typed INFER/COMMAND in this campaign',
    'completed Result process restart does not establish unfinished capture or Model recovery',
    'response budget is a pre-send upper reservation, not measured response bytes',
  ]};
record.harnessInputs = [];
for (const path of ['scripts/test-gcs-files-content.mjs',
  'scripts/gcs-files-content-credential.mjs', 'scripts/gcs-files-content-environment.mjs',
  'scripts/gcs-files-content-restart.mjs']) {
  const bytes = await readFile(join(repository, path));
  record.harnessInputs.push({path, bytes: bytes.length,
    sha256: createHash('sha256').update(bytes).digest('hex')});
}
const save = () => writeFile(join(scratch.path, 'acceptance.json'), JSON.stringify(record, null, 2) + '\n', {mode: 0o600});
await save();
const credential = createGcsAcceptanceCredential(configuration, {maxResponseBytesPerCall: pageBytes});
const signal = AbortSignal.timeout(configuration.limits.maxDurationMs);
const principalId = userInfo().username;
const keys = generateKeyPairSync('ed25519');
const privateKeyPath = join(scratch.path, 'site-key.pem');
await writeFile(privateKeyPath, keys.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
const canonical = (value: unknown) => canonicalJson(value, {dataKeys: true});
const account = (accountId: string, connection: unknown, operations: string[]) => canonical({version: 'actql-execution-account-config/0.1',
  account_id: accountId, entries: [{entry_id: 'authorized-fixture', outcome: 'allow', exclusions: [],
    principal: {all: true}, connection, resource: {any_of: ['contents', 'files']},
    operation: {any_of: operations}}]});
const baseEnvironmentWire = await readFile(join(repository, 'spec/local-check-environment.json'), 'utf8');
const hostLookupExecutionPolicy: HostLookupExecutionPolicy = {version: 'actql-lookup-execution-policy/0.1',
  max_network_attempts_per_request: 3, max_request_bytes_per_attempt: 4096,
  max_total_request_bytes: 73728, max_total_response_bytes: 49152,
  max_total_decoded_response_bytes: 49152, max_total_duration_ms: 30000};
try {
  for (const entrance of ['Local', 'HTTPS']) {
    signal.throwIfAborted();
    const root = join(scratch.path, entrance);
    await mkdir(root, {mode: 0o700});
    const siteProfilePath = join(root, 'installed-site.json');
    const site = {version: 'actql-installed-gcs-site/0.1',
      credentialAuthorityId: 'gcs-acceptance', credentialKeyId: 'gcs-acceptance',
      credentialPrivateKeyPath: privateKeyPath, environment: 'authorized-gcs-acceptance',
      journalRoot: join(root, 'credential-journal'), namespaceId: 'gcs-acceptance',
      siteGeneration: 1, siteKey: entrance, tokenEnvironment: 'ACTQL_GCS_UNUSED_TOKEN'};
    await writeFile(siteProfilePath, JSON.stringify(site), {mode: 0o600});
    const profile = {version: 'actql-installed-gcs-source/0.1', connectorId: 'gcs-acceptance',
      project: configuration.project, bucket: configuration.bucket, prefix: configuration.prefix,
      mediaType: configuration.expectedObjects[0].mediaType, siteProfilePath,
      accountConfigurationWire: account('gcs-read',
        {any_of: [`gcs:${configuration.project}/${configuration.bucket}`]}, ['read']),
      limits: {maxListingItems: 3, maxExaminedItems: 9, maxPages: 4, maxAttempts: 4,
        maxListingBytes: 32768, maxDurationMs: 30000, maxPathBytes: 1024,
        maxPageBytes: pageBytes, maxPageItems: 1, maxRequestBytes: 4096,
        maxContentBytes: Math.min(pageBytes, configuration.limits.maxObjectBytes)}};
    const {declared} = restoreGcsSourceDeclaration(moon, profile, undefined, {includeObjects: entrance === 'HTTPS'});
    const queryAliases = declared.views.map(view => ({name: `docs.${view.resource}`,
      sourceRef: view.source_ref, sourceViewContractCid: (view as typeof view & {readonly view_cid: string}).view_cid,
      schemaContractCid: view.carrier_schema_cid}));
    const sourceProfilePath = join(root, 'source.json');
    await writeFile(sourceProfilePath, JSON.stringify({...profile, queryAliases}), {mode: 0o600});
    const installation = {directory: join(root, 'host'), sourceProfilePath,
      resolveSourceSecret: credential.resolveSecret, hostLookupExecutionPolicy,
      authorization: {observe(event: string, detail?: PreparationDetail) {
        if (!event.endsWith('_preparation_rejected') && event !== 'dispatch_failed') return;
        record.preparationDiagnostics ??= [];
        if (record.preparationDiagnostics.length < 16) record.preparationDiagnostics.push({event,
          boundary: detail?.boundary, task: detail?.task, code: detail?.code,
          issueTag: detail?.issueTag, requirementTag: detail?.requirementTag,
          nestedIssueTag: detail?.nestedIssueTag});
      }, accountConfiguration: canonical({version: 'actql-execution-account-config/0.1',
        account_id: 'gcs-public-host', entries: [{entry_id: 'run', outcome: 'allow', exclusions: [],
          principal: {all: true}, connection: {all: true}, resource: {all: true},
          operation: {any_of: ['read', 'write']}}]}),
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId,
        publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
      hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})}}};
    let client: Pick<Client, 'check' | 'start' | 'attach' | 'close'> | undefined;
    let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
    let server: Server | undefined;
    let previousCertificates: string[] | undefined;
    try {
      if (entrance === 'Local') {
        client = await connectEmbeddedLocal({mode: 'local', owner: 'local', durability: 'durable', installation});
      } else {
        const {key, cert, ca} = await fixtureCertificates(root);
        previousCertificates = getCACertificates('default');
        setDefaultCACertificates([...previousCertificates, ca.toString('utf8')]);
        const realization = 'row-source-acquired';
        const base = selectInstalledHostEnvironment(moon, baseEnvironmentWire.trimEnd(), undefined,
          hostLookupExecutionPolicy);
        const parent = createInstalledLoaderParent({root, principalId, moon: runtime});
        parent.open();
        let environment: string;
        try {
          const declared = await parent.load(loadInstalledSource, sourceProfilePath, {
            root, principalId, moon: runtime, runtimeUrl, baseEnvironmentWire: base,
          });
          assert(declared);
          environment = declared.environmentWire;
        } finally {
          await parent.close();
        }
        const adoptedAccount = await adoptHttpsSiteForTest({directory: installation.directory,
          profile: {...profile, queryAliases}, site, environment, realization,
          sourceConnection: `gcs:${profile.project}/${profile.bucket}`, resources: ['contents', 'files'],
          results: ['files']});
        host = await openInstalledRemoteHttpHost({directory: installation.directory,
          resolveSourceSecret: credential.resolveSecret,
          authenticate: header => header === 'Bearer gcs-fixture-only' ? 'operator' : undefined,
          authorization: {principal: 'operator', connection: 'cli', realization,
            currentAccount: principal => principal === 'operator' ? adoptedAccount : undefined}});
        server = createServer({key, cert}, host.handler);
        const listener = server;
        await new Promise<void>((resolve, reject) => {
          listener.once('error', reject); listener.listen(0, '127.0.0.1', resolve);
        });
        client = await connectRemote({mode: 'remote', durability: 'durable',
          endpoint: `https://127.0.0.1:${(listener.address() as AddressInfo).port}/`, token: 'gcs-fixture-only'});
      }
      for (const [name, program] of Object.entries(gcsAcceptancePrograms(configuration))) {
        const before = credential.observation();
        const checked: CheckOutcome = await client.check(program, {kind: 'program', scope: 'bound_input'});
        assert.equal((checked as Extract<CheckOutcome, {outcome: 'completed'}>).report?.verdict, 'verified', 'Public Program Check must succeed before provider I/O');
        assert.deepEqual(credential.observation(), before, 'Check must not resolve credentials');
        await writeFile(join(root, `${name}-program.json`), JSON.stringify(program, null, 2), {mode: 0o600});
        const run = await client.start(program);
        const state = await run.wait({signal});
        const observed: Case = {entrance, name, runRef: run.ref, state, complete: false};
        record.cases.push(observed);
        await save();
        assert.equal(state.status, 'succeeded', 'Real keyed capture must complete');
        const description = await run.result('files').describe();
        const rows = await run.result('files').all();
        assert.deepEqual(description.columns.map(column => column.name), ['name', 'content']);
        assert.equal(description.columns[1].contract.type, 'content_ref');
        const expected = name === 'empty' ? [] : configuration.expectedObjects;
        assert.deepEqual(rows.map(row => row.name), expected.map(object => object.name), 'Independent name order');
        for (const [index, row] of rows.entries()) {
          const content = row.content as ContentEvidence;
          assert.equal(content.$actql_ref, 'content');
          assert.equal(content.media_type, expected[index].mediaType);
          assert.equal(content.metadata.content_cid, expected[index].contentCid);
          assert.equal(content.metadata.size_bytes, expected[index].sizeBytes);
          assert.equal(content.metadata.truncated, false);
          assert.equal(content.metadata.issuer_evidence.issuer_kind, 'connector_capture');
        }
        const attached = await client.attach(run.ref);
        assert.deepEqual(await attached.result('files').all(), rows);
        const after = credential.observation();
        if (name === 'empty') assert.deepEqual(after, before, 'Empty selection sends nothing');
        Object.assign(observed, {complete: true, rows, description, credential: after});
        await save();
        console.log(`REAL_GCS_CASE ${entrance}/${name}: passed`);
      }
    } finally {
      await client?.close();
      if (server?.listening) {
        server.closeAllConnections();
        const listener = server;
        await new Promise(resolve => listener.close(resolve));
      }
      await host?.close();
      if (previousCertificates !== undefined) setDefaultCACertificates(previousCertificates);
    }
    // All parent Clients, Hosts and SQLite journals are closed before the
    // fresh process attaches the same public Run. Never start a new Program.
    const restartConfiguration = join(root, 'restart.json');
    await writeFile(restartConfiguration, JSON.stringify({
      version: 'actql-gcs-content-restart-fixture/0.1', entrance,
      evidenceDirectory: root,
      ...(entrance === 'HTTPS' ? {installation: {directory: installation.directory}} : {
        privateKeyPath, installation: {directory: installation.directory, sourceProfilePath, hostLookupExecutionPolicy},
        authorization: {accountConfiguration: installation.authorization.accountConfiguration},
      }),
      cases: record.cases.filter(value => value.entrance === entrance),
    }), {flag: 'wx', mode: 0o600});
    const beforeRestart = credential.observation();
    const {result, outcome, writeFailure} = evidence.capture(process.execPath,
      ['scripts/gcs-files-content-restart.mjs', restartConfiguration],
      {cwd: repository, timeout: 60000});
    if (writeFailure) throw writeFailure;
    assert.equal(result.status, 0, `Separate-process GCS Result recovery failed: ${outcome.id}`);
    const line = result.stdout.trim().split('\n').at(-1);
    const restarted: RestartObservation = JSON.parse(line!);
    assert.equal(restarted.complete, true);
    assert.notEqual(restarted.pid, process.pid);
    assert.equal(restarted.credentialCalls, 0);
    assert.deepEqual(credential.observation(), beforeRestart);
    record.restarts ??= [];
    record.restarts.push(restarted);
    await save();
  }
  record.complete = true;
} catch (failure) {
  const error = failure as Error & {code?: string; issue?: unknown; outcome?: unknown};
  record.failure = {code: error.code ?? error.name, issue: error.issue,
    outcome: error.outcome,
    message: error.code === 'ERR_ASSERTION'
    ? error.message.split('\n')[0] : 'Real GCS campaign failed; custody and original Run retained'};
  process.exitCode = 1;
} finally {
  record.credential = credential.observation();
  credential.close();
  record.endedAt = new Date().toISOString();
  await save();
  evidence.finish(record.complete ? 'passed' : 'failed');
  console.log(`Real GCS ${record.complete ? 'passed' : 'incomplete'}; evidence and custody: ${scratch.path}`);
}
