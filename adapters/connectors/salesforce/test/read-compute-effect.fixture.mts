// Acceptance assembly for Read→Compute→Effect through the public Client: a
// stateful local HTTPS org, the installed Salesforce source and Effect of one
// Site on one Host, and a Program that acquires records, filters and derives
// a value locally, and updates the same records. Every expected value below
// is written by hand from the org's stored records; none is derived from
// ActQL output.
import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {appendFileSync, existsSync} from 'node:fs';
import {createHash, generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import {mkdir, mkdtemp, readdir, readFile, rm, unlink, writeFile} from
  'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';
import type {AddressInfo} from 'node:net';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import * as commonMoon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from
  '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {connect, RequestHeld} from '../../../../packages/sdk/index.mjs';
import {connect as connectLocal} from '../../../../packages/node/index.mjs';
import {openInstalledRemoteHttpHost} from '../../../host-node/embedded-local.mjs';
import {publishInstalledEffect} from '../../../host-node/installed-effect.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from
  '../../../store-local/local-sqlite-format.generated.mjs';
import {INSTALLED_SALESFORCE_SITE_VERSION} from
  '../host/installed-salesforce-site.mjs';
import {INSTALLED_SALESFORCE_SOURCE_VERSION,
  publishInstalledSalesforceSource} from
  '../host/installed-salesforce-source.mjs';
import {openSalesforceEffectSiteFixture} from
  './salesforce-effect-site.fixture.mjs';

type SiteFixtureOptions = Parameters<typeof openSalesforceEffectSiteFixture>[1];
type SourcePublish = Parameters<typeof publishInstalledSalesforceSource>[1];
type HostOptions = Parameters<typeof openInstalledRemoteHttpHost>[0];
type Authorization = NonNullable<HostOptions['authorization']>;
type Diagnostic = {name: string; detail: unknown};
type ErrorCode = {code?: string; cause?: unknown};
type Client = Awaited<ReturnType<typeof connect>>;
type ProgramInput = Parameters<Client['startSource']>[0];
type Submission = ReturnType<Client['newSubmission']>;
type ProgramOptions = {onItemFailure?: string; orderUpdates?: boolean};
type RecordInput = NonNullable<SiteFixtureOptions['storedRecords']>[number];
type SetupOptions = {org?: Partial<SiteFixtureOptions>; records?: readonly RecordInput[];
  sourceRead?: string; effect?: string; writes?: readonly unknown[]};
type OpenOptions = {accountConfiguration?: string; authorization?: Partial<Authorization>; diagnostics?: Diagnostic[]};
type EmbeddedOptions = {sweepPage?: number; accountConfiguration?: string; resultName?: string;
  failCombinedClose?: boolean; transport?: 'local' | 'https'};
type ChildProcessFacts = {step: string; pid?: number; exitCode: number | null; signalCode: NodeJS.Signals | null};
type Progress = Partial<ChildProcessFacts> & {step: string; stage: string; code?: unknown};
type HostInstallation = Readonly<{directory: string; sourceProfilePath: string; effectProfilePath: string;
  authorization: Authorization & Readonly<{hostKey: {keyId: string; privateKey: string | Buffer}}>}>;
type HostTls = Readonly<{key: string; certificate: string}>;
export type EmbeddedInput = HostInstallation & Readonly<{program: ProgramInput; requestId: string;
  resultName?: string; transport?: EmbeddedOptions['transport'];
  hostTls: HostTls; reviewerPrivateKey: string | Buffer}>;
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce &
  SiteFixtureOptions['salesforceMoon'] & SourcePublish['providerMoon'];

const repository = fileURLToPath(new URL('../../../../', import.meta.url));
const scratch = join(repository, '_build', 'salesforce-read-compute-effect');
await mkdir(scratch, {recursive: true});
// Retain the PEM bytes. OpenSSL's files are only needed during generation,
// and each HTTPS child gets its copy from its test's installation.
async function createHostTls(): Promise<HostTls> {
  const directory = await mkdtemp(join(scratch, 'tls-'));
  try {
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
      '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
      '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
    {cwd: directory, stdio: 'ignore'});
    return {key: await readFile(join(directory, 'host.key'), 'utf8'),
      certificate: await readFile(join(directory, 'host.crt'), 'utf8')};
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
}
const hostTls = await createHostTls();
setDefaultCACertificates([...getCACertificates('default'), hostTls.certificate]);

const owner = userInfo().username;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
export const runtimeBundleCid = `sha256:${createHash('sha256').update(
  await readFile(new URL(
    '../../../../_build/js/release/build/connectors_builtin_node/' +
    'connectors_builtin_node.js', import.meta.url))).digest('hex')}`;
export const secret = async () => 'test-only-secret';
const reviewerKeys = generateKeyPairSync('ed25519');
const hostKeys = generateKeyPairSync('ed25519');
const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
export const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: (bytes: Uint8Array) => sign(null, bytes, reviewerKeys.privateKey)};
const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal']]);

// --- Independent expectations -------------------------------------------

// The org's stored records. The Program keeps every record whose Name is not
// 'record-2' and derives `next_name` = External_Key__c + '-processed'.
export const storedRecords = Object.freeze([
  {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1'},
  {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2'},
  {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3'},
]);
// Four records for halt and continue: three are targets.
export const fourRecords = Object.freeze([...storedRecords,
  {Id: 'a00000000000004', Name: 'record-4', External_Key__c: 'key-4'}]);
// The Named Result `updates`, in Id order.
export const expectedUpdates = Object.freeze([
  {Id: 'a00000000000001', next_name: 'key-1-processed'},
  {Id: 'a00000000000003', next_name: 'key-3-processed'},
]);
// The provider bodies, by target Id.
export const expectedBodies = Object.freeze({
  a00000000000001: '{"Name":"key-1-processed"}',
  a00000000000003: '{"Name":"key-3-processed"}',
  a00000000000004: '{"Name":"key-4-processed"}',
});
// The org after the success path: the two targets renamed, the filtered-out
// record untouched.
export const expectedOrgAfterSuccess = Object.freeze([
  {Id: 'a00000000000001', Name: 'key-1-processed', External_Key__c: 'key-1'},
  {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2'},
  {Id: 'a00000000000003', Name: 'key-3-processed', External_Key__c: 'key-3'},
]);

// --- The Program ----------------------------------------------------------

// Acquire the records view (scan, filter, select), derive the new name
// locally, and update the same records by Id. `onItemFailure` 'continue'
// makes the rows independent; the default halts at the first failed row.
export function readComputeEffectProgram(mappingRef: string,
    {onItemFailure, orderUpdates}: ProgramOptions = {}) {
  const update = {target: 'connector://crm-main/Test_Record__c',
    mapping: mappingRef, from: {result: 'updates'}, id: 'Id',
    set: {Name: {field: 'next_name'}},
    ...(onItemFailure === undefined ? {}
      : {on_item_failure: onItemFailure})};
  return JSON.stringify({version: 'actql/0.1', id: 'salesforce-rce',
    stages: [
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
        results: {
          updates: {from: 'out', fields: ['Id', 'next_name']},
          ...(orderUpdates === true ? {ordered_updates: {from: 'out', fields: ['Id', 'next_name'],
            order_by: [{Id: 'desc'}]}} : {}),
        },
        effects: {save: {update}}},
    ],
    results: {updates: {from: {stage: 'compute',
      result: orderUpdates === true ? 'ordered_updates' : 'updates'}}}});
}

// A submission refused because the common path does not yet run an Effect
// from an acquisition: recorded as not connected, never as a defect of the
// Salesforce side and never as passing.
export async function submitReadComputeEffect(client: Client, program: ProgramInput, submissionRef: Submission) {
  assert.equal(typeof submissionRef, 'object', 'Original submission custody is required');
  assert.ok(submissionRef?.epoch);
  try {
    return await client.startSource(program, {format: 'json', submissionRef});
  } catch (error) {
    if ((error as ErrorCode | undefined)?.code === 'ClientProgramUnsupported') {
      throw Object.assign(new Error('ReadComputeEffectNotConnected: the ' +
        'common Host refuses an Effect Program that acquires from a source ' +
        '(ClientProgramUnsupported); this waits on the common path.',
      {cause: error}), {code: 'ReadComputeEffectNotConnected'});
    }
    throw error;
  }
}

// --- The installation -----------------------------------------------------

const accountEntry = (entry_id: string, outcome: string, orgId: string, operation: string) => ({entry_id,
  outcome, exclusions: [], principal: {all: true},
  connection: {any_of: [`salesforce:${orgId}`]},
  resource: {any_of: ['Test_Record__c']}, operation: {any_of: [operation]}});

// The Host's account configuration: the Effect commit is delegated to the
// reviewer, Host runs and target reads are allowed. `effect` overrides the
// commit entry's outcome.
export const hostAccountConfiguration = (orgId: string, {effect = 'delegate'} = {}) =>
  canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'salesforce-rce-host', entries: [
      accountEntry('effect-commit', effect, orgId, 'effect'),
      {entry_id: 'host-results', outcome: 'allow', exclusions: [],
        principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['result/answer', 'result/updates']},
        operation: {any_of: ['read']}},
      {entry_id: 'host-run', outcome: 'allow', exclusions: [],
        principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['write']}},
      // Run observation is its own existing Host permission. This tuple
      // grants no Salesforce Resource read or mutation authority.
      {entry_id: 'host-run-read', outcome: 'allow', exclusions: [],
        principal: {all: true}, connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['run']}, operation: {any_of: ['read']}},
      accountEntry('target-read', 'allow', orgId, 'read'),
    ]});

export const checkpointAuthorization = (accountConfiguration: string, extra?: Partial<Authorization>) => ({
  accountConfiguration,
  reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
    principalId: 'reviewer-principal', publicKey: pem(reviewerKeys.publicKey)}],
  reviewReaders: ['reviewer-principal'],
  hostKey: {keyId: 'host-key', privateKey: pem(hostKeys.privateKey)},
  leaseMs: 10_000, resumeAfterAnswer: false, ...extra});

// One Site with its source and Effect installed on one Host over the
// stateful org. `org` options go to the shared org fixture.
// `sourceRead` is the source profile's read decision: 'allow', 'deny', or
// 'delegate' (a deferred read, which this path refuses).
// `writes` are the installed Effect writes (default: an update of Name).
export async function readComputeEffectInstallation(t: TestContext, {org: orgOptions = {},
  records = storedRecords, sourceRead = 'allow', effect = 'delegate',
  writes = [{resource: 'Test_Record__c', kind: 'update',
    fields: ['Name']}]}: SetupOptions = {}) {
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon, runInvocationCid: cid('1'), dispatchRequestCid: cid('2'),
    statefulRecords: true, storedRecords: records.map(record => ({...record})),
    storedOrder: records.map((_, index) => index + 1), ...orgOptions});
  const root = await mkdtemp(join(scratch, 'host-'));
  const closers: Array<() => unknown> = [];
  t.after(async () => {
    for (const close of closers.reverse()) await close();
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      console.error(`Read/Compute/Effect original custody retained: ${root}`);
    } else {
      await rm(root, {recursive: true, force: true});
    }
  });
  // The caller issues the reference through its connected public Client.
  // Save it before sending; recovery must read this original, not mint one.
  const persistSubmission = async (submissionRef: Submission) => {
    assert.ok(submissionRef?.epoch);
    assert.match(submissionRef.nonce, /^[a-zA-Z0-9-]+$/u);
    await writeFile(join(root, `${submissionRef.nonce}.submission-ref.json`),
      JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600});
    return submissionRef;
  };
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}));
  await writeFile(join(root, 'org-ca.crt'), org.credential.ca as string | Buffer);
  const sitePath = join(root, 'salesforce-site.json');
  await writeFile(sitePath, JSON.stringify({
    version: INSTALLED_SALESFORCE_SITE_VERSION, apiVersion: 'v62.0',
    cliAlias: 'actql-test', cliUsername: 'user@example.test',
    connectionRevision: 'connection-revision-a',
    credentialAuthorityId: 'host-credential-authority',
    credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    environment: 'test', instanceOrigin: org.origin,
    journalRoot: join(root, 'credential-journal'), orgId: org.orgId,
    siteGeneration: 1, siteKey: 'salesforce-site',
    namespaceId: 'namespace-a', caPath: join(root, 'org-ca.crt')}));
  const sourceProfile = {version: INSTALLED_SALESFORCE_SOURCE_VERSION,
    siteProfilePath: sitePath,
    publicationPath: join(root, 'source-publication.json'),
    connectorId: 'crm-main', resources: ['Test_Record__c'],
    accountConfigurationWire: canonicalJson({
      version: 'actql-execution-account-config/0.1',
      account_id: 'salesforce-rce-source',
      entries: [accountEntry('records-read', 'allow', org.orgId,
        'read')]})};
  const sourceProfilePath = join(root, 'source-profile.json');
  await writeFile(sourceProfilePath, JSON.stringify(sourceProfile));
  const hostRoot = join(root, 'state');
  await publishInstalledSalesforceSource(sourceProfile, {root: hostRoot,
    principalId: owner, moon: commonMoon, providerMoon: salesforceMoon,
    runtimeBundleCid,
    resolveSecret: secret});
  // The read decision the Host then runs under; the publication itself
  // described the Resource under an allowed read.
  if (sourceRead !== 'allow') {
    await writeFile(sourceProfilePath, JSON.stringify({...sourceProfile,
      accountConfigurationWire: canonicalJson({
        version: 'actql-execution-account-config/0.1',
        account_id: 'salesforce-rce-source',
        entries: [accountEntry('records-read', sourceRead, org.orgId,
          'read')]})}));
  }
  const effectProfilePath = join(root, 'effect-profile.json');
  const writeEffectProfile = (accountConfigurationWire: string) => writeFile(
    effectProfilePath, JSON.stringify({
      version: 'actql-installed-salesforce-effect/0.1',
      siteProfilePath: sitePath,
      publicationPath: join(root, 'effect-publication.json'),
      connectorId: 'crm-main', accountConfigurationWire,
      writes}));
  await writeEffectProfile(hostAccountConfiguration(org.orgId, {effect}));
  const published = await publishInstalledEffect({effectProfilePath,
    directory: hostRoot, resolveEffectSecret: secret}) as {mappings: readonly {mappingRef: string}[]};
  const mappingRef = published.mappings[0].mappingRef;
  const installation = {directory: hostRoot, sourceProfilePath, resolveSourceSecret: secret,
    effectProfilePath, resolveEffectSecret: secret};

  const openLocal = async () => {
    const client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
      installation: {...installation,
        authorization: checkpointAuthorization(hostAccountConfiguration(org.orgId, {effect}))}});
    closers.push(() => client.close());
    return client;
  };

  // Open the Remote HTTP Host over this installation.
  const openHost = async ({accountConfiguration =
    hostAccountConfiguration(org.orgId, {effect}), authorization: extra,
  diagnostics = []}: OpenOptions = {}) => {
    const host = await openInstalledRemoteHttpHost({...installation,
      authenticate: header => tokens.get(header?.replace(/^Bearer /u, '')!),
      authorization: checkpointAuthorization(accountConfiguration, {
        observe: (name: string, detail: ErrorCode | undefined) => {
          diagnostics.push({name, detail});
          if (process.env.ACTQL_EFFECT_RECONCILIATION_TRACE === '1') {
            console.error('ACTQL_EFFECT_HOST_DIAGNOSTIC ' + JSON.stringify({
              name, code: detail?.code, cause: detail?.cause},
            (_key, value) => typeof value === 'bigint' ? value.toString() : value));
          }
        },
        ...extra})});
    const server = createServer({key: hostTls.key, cert: hostTls.certificate}, host.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    let closed = false;
    const close = async () => {
      if (closed) return;
      closed = true;
      server.closeAllConnections?.();
      await new Promise(resolve => server.close(resolve));
      await host.close();
    };
    closers.push(close);
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    const as = async (token: string) => {
      const connected = await connect({mode: 'remote', endpoint, token,
        durability: 'durable'});
      closers.push(() => connected.close());
      return connected;
    };
    return {as, close, diagnostics};
  };

  // Run the Embedded steps of one request, each in a new process over this
  // installation: the local owner submits, reviews and resumes.
  // `resultName` is the Named Result a resumed step reads; `failCombinedClose`
  // makes the combined Journal's first close fail in the resume process.
  const embedded = async (requestId: string, program: ProgramInput, {accountConfiguration =
    hostAccountConfiguration(org.orgId), resultName, failCombinedClose, sweepPage, transport = 'local'}: EmbeddedOptions = {}) => {
    assert.ok(['local', 'https'].includes(transport));
    const path = join(root, `embedded-${requestId}.json`);
    await writeFile(path, JSON.stringify({directory: hostRoot,
      sourceProfilePath, effectProfilePath, program, requestId, resultName, transport,
      hostTls,
      reviewerPrivateKey: pem(reviewerKeys.privateKey),
      authorization: {...checkpointAuthorization(accountConfiguration), sweepPage,
        reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
          principalId: owner, publicKey: pem(reviewerKeys.publicKey)}],
        reviewReaders: [owner]}} satisfies EmbeddedInput), {mode: 0o600});
    const processes: ChildProcessFacts[] = [];
    // Fixture progress is not an Owner receipt. Keep completed-process facts
    // even when a later test step loses its reply or its guard stops the parent.
    const progress = (entry: Progress) => appendFileSync(`${path}.processes.jsonl`,
      JSON.stringify({transport, ...entry}) + '\n', {mode: 0o600});
    const childEntry = fileURLToPath(new URL('./read-compute-effect.embedded-child.mjs', import.meta.url));
    const invoke = (step: string) => new Promise<Record<string, unknown>>((resolve, reject) => {
      progress({step, stage: 'requested'});
      const captureProbe = step === 'before-capture-commit' || step === 'after-capture-commit' ||
        step === 'recover-interrupted-capture';
      const flags = captureProbe ? ['--experimental-test-module-mocks'] : [];
      const child = execFile(process.execPath, [...flags, childEntry, step, path],
        {timeout: ['observe-effect','observe-owners','replay-owners','cursor-cases','partial-owners'].includes(step) ? 30_000 : 120_000, env: {...process.env,
        ...(failCombinedClose === true && step === 'resume'
          ? {ACTQL_EMBEDDED_FAIL_COMBINED_CLOSE: '1'} : {})}},
      (error, stdout, stderr) => {
        if (error) {
          try { progress({step, stage: 'failed', pid: child.pid, exitCode: child.exitCode, signalCode: child.signalCode, code: error.code}); }
          catch (cause) { reject(Object.assign(cause as object, {stdout, stderr})); return; }
          reject(Object.assign(error, {stdout, stderr}));
          return;
        }
        try {
          const report = JSON.parse(stdout.trim().split('\n').at(-1)!);
          assert.equal(child.exitCode, 0);
          assert.equal(child.signalCode, null);
          if (['observe-effect','observe-owners','replay-owners','cursor-cases','partial-owners'].includes(step)) assert.equal(report.pid, child.pid);
          const completed = Object.freeze({step, pid: child.pid, exitCode: child.exitCode, signalCode: child.signalCode});
          progress({stage: 'completed', ...completed});
          processes.push(completed);
          resolve(report);
        } catch (cause) { reject(Object.assign(cause as object, {stdout, stderr})); }
      });
      // Capture the child's actual bytes as they arrive; execFile's final
      // callback can be lost when the parent guard stops during Host close.
      for (const [stream, name] of [[child.stdout, 'stdout'], [child.stderr, 'stderr']] as const) {
        stream!.on('data', (bytes: Buffer) => appendFileSync(`${path}.${step}.${name}.log`, bytes, {mode: 0o600}));
      }
    });
    invoke.processes = processes;
    invoke.ownerObservations = async () => (await readFile(
      `${path}.owner-observations.jsonl`, 'utf8')).trim().split('\n').map(line => JSON.parse(line));
    invoke.captureComputations = async () => (await readFile(`${path}.capture-compute.jsonl`, 'utf8'))
      .trim().split('\n').map(line => JSON.parse(line));
    return invoke;
  };

  const count = (predicate: (item: (typeof org.seen)[number]) => boolean) => org.seen.filter(predicate).length;
  const prefix = '/services/data/v62.0/';
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journalPath = join(hostRoot, stateDirectory, journalDatabaseFile);
  const effectCustodyCounts = () => {
    const journal = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const count = journal.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
      return {
        capture: count.get('effect_capture_custody')?.total,
        source: count.get('effect_source_custody')?.total,
        continuation: count.get('effect_continuation_custody')?.total,
      };
    } finally {
      journal.close();
    }
  };
  // Select the durable objects of a held Effect by role. Both storage paths
  // use the original Effect input to distinguish upstream dependencies.
  // - 'effect-input': the Effect input body, named by an `effect-source`
  //   holding;
  // - 'upstream-dependency': a body only the `effect-capture` holding names,
  //   such as an acquired Program's upstream Stage Result.
  const heldObjects = async () => {
    if (existsSync(journalPath)) {
      const journal = new DatabaseSync(journalPath, {readOnly: true});
      try {
        const select = journal.prepare('SELECT record_key AS key, CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = ? ORDER BY record_key');
        const inputs = select.all('effect_source_custody').map(row =>
          JSON.parse(String(row.body)) as {payload_request: string; physical_digest: string});
        const requests = new Set(inputs.map(input => input.payload_request));
        const inputDigests = new Set(inputs.map(input => input.physical_digest));
        const results = join(hostRoot, localSqlitePublicationFormat.storeLocation.resultsDirectory);
        const effects: string[] = [], dependencies: string[] = [];
        for (const row of select.all('publication_payload')) {
          const record = JSON.parse(String(row.body)) as {
            state: string; request_json: string; physical_digest: string;
          };
          if (record.state !== 'sealed') continue;
          assert.match(String(row.key), /^sha256:[a-f0-9]{64}$/u);
          const path = join(results, 'payload-' + String(row.key).slice(7));
          if (requests.has(record.request_json)) effects.push(path);
          else if (!inputDigests.has(record.physical_digest)) dependencies.push(path);
        }
        return {'effect-input': effects, 'upstream-dependency': dependencies};
      } finally {
        journal.close();
      }
    }
    const holdings: {namespace: string; objects: string[]}[] = [];
    const walk = async (directory: string) => {
      for (const entry of await readdir(directory, {withFileTypes: true})) {
        const path = join(directory, entry.name);
        if (entry.isDirectory()) await walk(path);
        else if (entry.name.endsWith('.json') &&
            directory.includes('physical-holdings')) {
          const holding: {namespace: string; objects: {cid: string}[]} = JSON.parse(await readFile(path, 'utf8'));
          const store = directory.slice(0,
            directory.indexOf('physical-holdings'));
          holdings.push({namespace: holding.namespace,
            objects: holding.objects.map(object =>
              join(store, 'objects', object.cid.slice(7)))});
        }
      }
    };
    await walk(hostRoot);
    const named = (namespace: string) => new Set(holdings.filter(holding =>
      holding.namespace === namespace).flatMap(holding => holding.objects));
    const input = named('effect-source');
    return {
      'effect-input': [...input],
      'upstream-dependency': [...named('effect-capture')].filter(path =>
        !input.has(path)),
    };
  };
  // Remove or alter exactly one durable object of `role` while the Host is
  // stopped. Exactly one object per role is expected here; anything else
  // means the inventory changed and the test must choose again.
  const damageHeld = async (role: keyof Awaited<ReturnType<typeof heldObjects>>, kind: string,
    preserved: readonly string[] = []) => {
    const objects = (await heldObjects())[role].filter(path => !preserved.includes(path));
    assert.equal(objects.length, 1, `expected one ${role} object`);
    const [path] = objects;
    if (kind === 'missing') {
      await unlink(path);
    } else {
      const bytes = await readFile(path);
      bytes[bytes.length - 1] ^= 0x01;
      await writeFile(path, bytes);
    }
    return path;
  };
  return {org, root, mappingRef, openHost, openLocal, writeEffectProfile, embedded, persistSubmission, signer,
    heldObjects, effectCustodyCounts, damageHeld,
    program: (options?: ProgramOptions) => readComputeEffectProgram(mappingRef, options),
    // Source acquisitions (queries), target check reads, and writes are
    // counted apart.
    queries: () => count(item => item.method === 'GET' &&
      item.path!.startsWith(`${prefix}query`)),
    targetReads: () => count(item => item.method === 'GET' &&
      /\/sobjects\/Test_Record__c\/[^/]+$/u.test(item.path!) &&
      !item.path!.endsWith('/describe')),
    writes: () => org.seen.filter(item => item.method === 'PATCH' ||
      item.method === 'POST')};
}

// Approve the one held Effect Set as the reviewer.
export async function approveHeldSet(host: Awaited<ReturnType<Awaited<ReturnType<typeof readComputeEffectInstallation>>['openHost']>>,
  execution: {ref: {authorityScopeCid: string}}) {
  const reviewer = await host.as('reviewer-token');
  const [checkpoint] = (await reviewer.checkpoints()).items;
  assert.equal(checkpoint?.kind, 'effect_set');
  const answer = await reviewer.resolveCheckpoints([
    {checkpoint, decision: 'approved'}], {signer: {...signer,
    authorityScopeCid: execution.ref.authorityScopeCid}});
  assert.deepEqual(answer.results.map(item => item.status), ['committed']);
  return checkpoint;
}

export async function waitFor<T>(check: () => T | PromiseLike<T>, {attempts = 400} = {}) {
  for (let attempt = 0; attempt < attempts; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 25));
  }
  throw new Error('WaitForTimeout');
}

export {RequestHeld};
