import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign} from 'node:crypto';
import {cp, mkdir, mkdtemp, readFile, readdir, rename, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {failFirstCombinedJournalClose} from '../../../site-node/combined-journal-close.fixture.mjs';
import test, {after} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {blankGridRows, columns, errorGridRows, expectedRows, sheetsRoutes}
  from './sheets-api.fixture.mjs';
import {rangeProgram} from './sheets-range-program.fixture.mjs';
import {clearProgram} from './sheets-clear-program.fixture.mjs';
import type {KeyObject} from 'node:crypto';
import type {TestContext} from 'node:test';
import type {Client, Execution, RunReference, RunState} from '@actql/sdk';
import type {LocalRunObserver, publishEffect, publishSource} from '@actql/local-node';
import type {connect as connectLocal} from '@actql/node';
import type {openInstalledRemoteHttpHost as openRemoteHost} from '@actql/local-node/http-host';
import type {canonicalJson as configurationJson} from '@actql/sdk/host-port';
import type {fixtureCertificates as certificates, openHttpsExchangeFixture as httpsFixture}
  from '../../../site-node/https-exchange-fixture.mjs';
import type {FixtureSourceDeclaration} from '../../../../scripts/fixtures/declared-source-environment.mjs';

type Close = () => unknown;
type RangeCommand = false | true | 'clear';
type Custody = Readonly<{
  root: string; closers?: Close[]; rangeCommand?: RangeCommand; acceptanceComplete?: boolean;
  diagnostic?: (message: string) => void; preserveScratch?: boolean;
}>;
type ConnectedLocal = Readonly<{
  directory: string;
  client: Client;
  signer: Omit<NonNullable<NonNullable<Parameters<Client['resolveCheckpoints']>[1]>['signer']>, 'authorityScopeCid'>;
  as?: never; close?: never;
}>;
type ConnectedRemote = Readonly<{client?: never; as(token: string): Promise<Client>; close(): Promise<void>}>;
type Connection = ConnectedLocal | ConnectedRemote;
type PreparedAppend<Connected extends Connection> = Readonly<{first: Connected; execution: Execution; state: RunState}>;
type RawRow = Readonly<{text: string; number: number | null; flag: boolean}>;
type Mapping = Readonly<{target: string; mappingRef: string}>;
type PublishedSource = Readonly<{catalogCid: string; declared: Omit<FixtureSourceDeclaration, 'view_bodies'> &
  Readonly<{catalog_cid: string; source_views: readonly string[]}>}>;
type Published = Readonly<{catalogCid: string; mappings?: readonly Mapping[];
  commands?: readonly Readonly<{resource: string; commandRef: string}>[]}>;
type ApiOptions = NonNullable<Parameters<typeof httpsFixture>[1]>;
type Fault = NonNullable<ApiOptions['faults']>[number];
type ApprovalPolicy = 'delegate' | 'allow' | 'deny';
type InstallationOptions = Readonly<{
  faults?: readonly Fault[]; commit?: ApprovalPolicy; rangeCommand?: RangeCommand; maxValueNodes?: number;
  rangeRead?: boolean;
}>;
type ReplayRefusal = 'different-principal' | 'different-account' | 'different-root' | 'changed-profile';
type RouteState = Parameters<typeof sheetsRoutes>[0];
type FixtureState = RouteState & Required<Pick<RouteState, 'appended'>> & {
  acceptanceComplete?: boolean; physicalAppendObserved?: boolean;
};
type Diagnostic = Readonly<{
  code?: unknown; message?: unknown; issue?: unknown; cause?: Diagnostic;
  cleanupHandle?: unknown; cleanupPending?: unknown; outcome?: Readonly<{problem?: unknown}>;
}>;
export type AdoptPublishedSheetsSite = (input: Readonly<{
  root: string;
  profile: Readonly<{siteProfilePath: string; publicationPath: string}>;
  site: Readonly<{credentialAuthorityId: string}>;
  declared: PublishedSource['declared'];
  sourceConnection: string;
  principal: string;
  resources: readonly string[];
  cancellation: boolean;
  effect?: Readonly<{
    profilePath: string;
    reviewer: Readonly<{principal: string; id: string; keyId: string; publicKey: string}>;
  }>;
}>) => Promise<Readonly<{directory: string; account: Uint8Array}>>;

type Acceptance = Readonly<{
  connect(options: Readonly<{mode: 'remote'; endpoint: string; token: string; durability: 'durable'}>): Promise<Client>;
  connectLocal: typeof connectLocal;
  openInstalledRemoteHttpHost: typeof openRemoteHost;
  publishInstalledSource: typeof publishSource;
  publishInstalledEffect: typeof publishEffect;
  canonicalJson: typeof configurationJson;
  fixtureCertificates: typeof certificates;
  openHttpsExchangeFixture: typeof httpsFixture;
  replayEntry: URL; scratch: string;
  adoptPublishedSite: AdoptPublishedSheetsSite;
  approveLocal?(directory: string, checkpoint: string, token: string): Promise<Pick<RunState, 'run_id' | 'status'>>;
}>;

// Close live handles even when the caller retains the original fixture custody.
export async function closeSheetsAcceptanceCustody({root, closers = [],
  rangeCommand = false, acceptanceComplete, diagnostic = () => {},
  preserveScratch = process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1'}: Custody) {
  try { for (const close of closers.reverse()) await close(); }
  finally {
    if (preserveScratch) diagnostic(`Retained Sheets acceptance custody: ${root}`);
    else if (rangeCommand && !acceptanceComplete) diagnostic(`Retained range acceptance custody: ${root}`);
    else await rm(root, {recursive: true, force: true});
  }
}

export async function registerSheetsAcceptance({connect, connectLocal,
  openInstalledRemoteHttpHost, publishInstalledSource, publishInstalledEffect,
  canonicalJson, fixtureCertificates, openHttpsExchangeFixture,
  replayEntry, scratch, adoptPublishedSite, approveLocal}: Acceptance) {
// Independent profile versions, not values extracted from implementation source.
const SHEETS_SITE_VERSION = 'actql-installed-sheets-site/0.1';
const SHEETS_SOURCE_VERSION = 'actql-installed-sheets-source/0.1';
const SHEETS_EFFECT_VERSION = 'actql-installed-sheets-effect/0.1';
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
const tls = await fixtureCertificates(tlsRoot);
setDefaultCACertificates([...getCACertificates('default'), tls.ca.toString('utf8')]);
const priorHome = process.env.HOME;
const operatorHome = join(tlsRoot, 'operator');
const operatorConfig = join(operatorHome, '.config', 'actql');
await mkdir(operatorConfig, {recursive: true, mode: 0o700});
await writeFile(join(operatorConfig, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
process.env.HOME = operatorHome;
after(async () => {
  if (priorHome === undefined) delete process.env.HOME;
  else process.env.HOME = priorHome;
  await closeSheetsAcceptanceCustody({root: tlsRoot});
});
const owner = userInfo().username;
const resumeLeaseMs = 10000;
const pollIntervalMs = 25;
const outcomePolls = 400;
const gridPageRows = 100;
// A busy first resume schedules the existing retry after leaseMs + 100.
// Give that retry the same outcome-observation window as an immediate resume.
const resumedOutcomePolls = outcomePolls + Math.ceil((resumeLeaseMs + 100) / pollIntervalMs);
const secret = async () => 'fixture-only-secret';
const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8' : 'spki', format: 'pem'});
const reviewerKeys = generateKeyPairSync('ed25519');
const reviewerPrincipal = 'reviewer-principal';
const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: (bytes: Uint8Array) => sign(null, bytes, reviewerKeys.privateKey)};
const entry = (entry_id: string, outcome: string, connection: string, resource: string, operation: string) => ({
  entry_id, outcome, exclusions: [], principal: {all: true},
  connection: {any_of: [connection]}, resource: {any_of: [resource]},
  operation: {any_of: [operation]},
});
const configuration = (connection: string, commit: ApprovalPolicy = 'delegate', rangeCommand: RangeCommand = false,
  rangeRead = true) => canonicalJson({version: 'actql-execution-account-config/0.1',
  account_id: 'sheets-fixture', entries: [
    entry('append', commit, connection, 'append_rows', 'effect'),
    entry('append-read', 'allow', connection, 'append_rows', 'read'),
    entry('read', 'allow', connection, 'rows', 'read'),
    // Publication always needs the publisher's metadata read. The separate
    // adopted observer has no matching read when this grant is restricted.
    ...(rangeCommand ? [{...entry('range-read', 'allow', connection, 'range_target', 'read'),
      ...(rangeRead ? {} : {principal: {any_of: [owner]}})},
      entry('range-effect', commit, connection, 'range_target', 'effect')] : []),
    // Status and Named Result inspection have their own Account tuples;
    // the business Source read and Run acceptance write grant neither.
    {entry_id: 'host-read', outcome: 'allow', exclusions: [],
      principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['result/answer', 'run']}, operation: {any_of: ['read']}},
    {entry_id: 'run', outcome: 'allow', exclusions: [], principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {any_of: ['write']}},
  ].sort((a, b) => a.entry_id < b.entry_id ? -1 : a.entry_id > b.entry_id ? 1 : 0)});
const readProgram = JSON.stringify({version: 'actql/0.1', id: 'sheets-read', stages: [{
  id: 'read', inputs: {sheet: {connector: 'sheet-book', resource: 'rows'}},
  steps: [{filter: 'true', as: 'scanned'},
    {select: ['text', 'number', 'flag'], as: 'out'}],
  results: {rows: {from: 'out', fields: ['text', 'number', 'flag']}},
}, {id: 'compute', inputs: {captured: {result: {stage: 'read', result: 'rows'}}},
  steps: [{select: ['text', 'number', 'flag'], as: 'out'}],
  results: {rows: {from: 'out', fields: ['text', 'number', 'flag']}},
}], results: {answer: {from: {stage: 'compute', result: 'rows'}}}});
const appendProgram = (mapping: Mapping, rows: readonly RawRow[]) => JSON.stringify({version: 'actql/0.1', id: 'sheets-append', stages: [{
  id: 'write', inputs: {}, steps: [{values: {schema: {
    text: {type: 'string', nullable: false}, number: {type: 'number', nullable: true},
    flag: {type: 'boolean', nullable: true}}, rows}, as: 'out'}],
  results: {rows: {from: 'out', fields: ['text', 'number', 'flag']}},
  effects: {append: {create: {target: mapping.target, mapping: mapping.mappingRef,
    from: {result: 'rows'}}}},
}], results: {answer: {from: {stage: 'write', result: 'rows'}}}});
async function until<Value>(read: () => Promise<Value | undefined>, polls = outcomePolls): Promise<Value> {
  for (let index = 0; index < polls; index++) {
    const result = await read();
    if (result) return result;
    await new Promise(resolve => setTimeout(resolve, pollIntervalMs));
  }
  assert.fail('Sheets public execution did not reach its expected boundary');
}
const terminal = new Set(['succeeded', 'failed', 'cancelled']);
const settled = (execution: Execution) => until(async () => {
  const current = await execution.status();
  return terminal.has(current.status) || current.status === 'waiting_checkpoint' ? current : undefined;
});

async function installation(t: TestContext, {faults = [], commit = 'delegate',
  rangeCommand = false, maxValueNodes = 1, rangeRead = true}: InstallationOptions = {}) {
  const state: FixtureState = {appended: [], ...(rangeCommand ? {rangeCommand, updated: [], cleared: []} : {})};
  const observations: [name: Parameters<LocalRunObserver>[0], detail: Parameters<LocalRunObserver>[1]][] = [];
  const observe: LocalRunObserver = (name, detail) => { observations.push([name, detail]); };
  const api = await openHttpsExchangeFixture(t, {routes: sheetsRoutes(state), faults});
  const root = await mkdtemp(join(scratch, 'host-'));
  const closers: Close[] = [];
  t.after(() => closeSheetsAcceptanceCustody({root, closers, rangeCommand,
    acceptanceComplete: state.acceptanceComplete, diagnostic: message => t.diagnostic(message)}));
  const credential = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), pem(credential.privateKey), {mode: 0o600});
  const siteProfilePath = join(root, 'site.json');
  const site = {version: SHEETS_SITE_VERSION,
    apiOrigin: api.origin, spreadsheetId: 'book', appendSheetId: 7,
    gridRange: rangeCommand ? {sheetId: 7, startRow: 2, endRow: 4, startColumn: 0, endColumn: 3}
      : {sheetId: 0, startRow: 0, endRow: 4, startColumn: 0, endColumn: 3}, columns,
    namespaceId: 'fixture-namespace', environment: 'test', siteKey: 'sheet-site', siteGeneration: 1,
    credentialAuthorityId: 'authority', credentialKeyId: 'credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'), journalRoot: join(root, 'credential-journal'),
    tokenEnvironment: 'ACTQL_TEST_SHEETS_TOKEN', caPath: api.caPath};
  await writeFile(siteProfilePath, JSON.stringify(site));
  const connection = `sheets:${new URL(api.origin).host}/book`;
  const account = configuration(connection, commit, rangeCommand, rangeRead);
  const base = {siteProfilePath, publicationPath: join(root, 'publication.json'),
    connectorId: 'sheet-book', accountConfigurationWire: account};
  const sourceProfilePath = join(root, 'source.json'), effectProfilePath = join(root, 'effect.json');
  const sourceProfile = {...base, version: SHEETS_SOURCE_VERSION, ...(rangeCommand ? {rangeCommand} : {}),
    limits: {maxResponseBytes: 2_000_000, maxTotalResponseBytes: 2_000_000,
      maxNodes: 200_000, maxDepth: 32, maxRows: gridPageRows, maxPages: 1, maxRequests: 1, perPage: gridPageRows,
      maxRequestBytes: 300_000, maxCursorBytes: 1, maxIdentityBytes: rangeCommand ? 71 : 1,
      maxTargetBytes: 2048, maxValueNodes, maxValueTextBytes: 2_000_000,
      maxRowsWireBytes: 12_000_000 + gridPageRows * (6 * columns.reduce((n, column) => n + column.name.length, 0) +
        4 * columns.length + 3) + 2, maxRowsWireNodes: 1 + gridPageRows * (columns.length + 1), maxRowsWireDepth: 4,
      maxDeclarationBytes: 65536, maxDeclarationNodes: 8192, maxSecretBytes: 65536, maxCaBytes: 16384}};
  await writeFile(sourceProfilePath, JSON.stringify(sourceProfile));
  const effectPublication = join(root, 'effect-publication.json');
  await writeFile(effectProfilePath, JSON.stringify({...base, publicationPath: effectPublication, version: SHEETS_EFFECT_VERSION,
    ...(rangeCommand ? {rangeCommand}
      : {sources: columns.map(column => ({target: column.name, field: column.name, null_behavior: 'reject'}))})}));
  const directory = join(root, 'state');
  let declared: PublishedSource['declared'] | undefined;
  let publishedEffect: Parameters<AdoptPublishedSheetsSite>[0]['effect'];
  const publish = async (effect: boolean): Promise<Published> => {
    try {
      const source = await publishInstalledSource({sourceProfilePath, directory, resolveSourceSecret: secret}) as PublishedSource;
      assert.equal(source.declared.catalog_cid, source.catalogCid);
      declared = source.declared;
      if (!effect) return source;
      const published = await publishInstalledEffect({effectProfilePath, directory, resolveEffectSecret: secret}) as Published;
      assert.equal(published.catalogCid, source.catalogCid);
      if (rangeCommand) {
        const {commands} = JSON.parse(declared.catalog) as {commands: {command_id: string}[]};
        assert.deepEqual(commands.map(command => command.command_id),
          published.commands?.map(command => command.commandRef));
      }
      assert.deepEqual(await readFile(effectPublication), await readFile(sourceProfile.publicationPath),
        'the adopted Source and Effect select the same original publication');
      publishedEffect = {profilePath: effectProfilePath, reviewer: {principal: reviewerPrincipal,
        id: signer.reviewerId, keyId: signer.keyId, publicKey: String(pem(reviewerKeys.publicKey))}};
      return published;
    } catch (error) {
      const codes = [];
      for (let current = error as Diagnostic | undefined, depth = 0; current && depth < 5; current = current.cause, depth++) {
        codes.push({code: current.code, issue: current.issue});
      }
      t.diagnostic(JSON.stringify(codes));
      throw error;
    }
  };
  let adoptedSite: ReturnType<AdoptPublishedSheetsSite> | undefined;
  let currentAccount: Uint8Array | undefined;
  const adopted = (cancellation: boolean) => {
    assert(declared, 'adopt the declaration returned by the original Source publication');
    return adoptedSite ??= adoptPublishedSite({
      root, profile: sourceProfile, site, sourceConnection: connection, declared,
      principal: rangeRead ? owner : 'protected-reader',
      resources: rangeCommand && rangeRead ? ['rows', 'range_target'] : ['rows'], cancellation,
      ...(publishedEffect === undefined ? {} : {effect: publishedEffect}),
    });
  };

  async function openLocal(cancellation: boolean) {
    const {directory} = await adopted(cancellation);
    const client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, resolveSourceSecret: secret, resolveEffectSecret: secret, authorization: {observe}}});
    closers.push(() => client.close());
    return {client, directory};
  }

  async function openRemote(cancellation: boolean): Promise<ConnectedRemote> {
    const {directory, account} = await adopted(cancellation);
    const host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret: secret, resolveEffectSecret: secret,
      authorization: {principal: owner, connection: 'cli', realization: 'row-source-acquired', observe,
        currentAccount: principal => principal === owner || principal === reviewerPrincipal
          ? currentAccount ?? account : undefined},
      authenticate: header => new Map([['Bearer owner-token', owner], ['Bearer reviewer-token', reviewerPrincipal]])
        .get(header ?? '')});
    const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
    let closed = false;
    const close = async () => {
      if (closed) return;
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
      await host.close();
      closed = true;
    };
    closers.push(close);
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const as = async (token: string) => {
      let client;
      try {
        const address = server.address();
        assert(address && typeof address === 'object');
        client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`,
          token, durability: 'durable'});
      } catch (error) {
        t.diagnostic(JSON.stringify({code: (error as Diagnostic).code, cause: (error as Diagnostic).cause?.code,
          underlying: (error as Diagnostic).cause?.cause?.code}));
        throw error;
      }
      closers.push(() => client.close());
      return client;
    };
    return {as, close};
  }
  // Submit the original Sheets Programs through the adopted Host. Provider
  // declarations do not install a dispatch owner for Sheets Effects.
  function openEffect(local: true): Promise<ConnectedLocal>;
  function openEffect(local?: false): Promise<ConnectedRemote>;
  function openEffect(local: boolean): Promise<Connection>;
  async function openEffect(local = false): Promise<Connection> {
    if (!local) return openRemote(true);
    const {client, directory} = await openLocal(true);
    return {client, directory, signer: await sheetsLocalSigner(directory)};
  }

  async function openRead(local: boolean) {
    if (local) {
      const {client} = await openLocal(false);
      return {client, close: () => client.close()};
    }
    const remote = await openRemote(false);
    const client = await remote.as('owner-token');
    return {client, close: async () => {
      await client.close();
      await remote.close();
    }};
  }
  return {api, state, publish, openEffect, openRead, root, observations,
    async replayInNewProcess(ref: RunReference, expectedStatus: RunState['status'], expectedRows?: readonly unknown[],
        observeReadOnly?: true, refusal?: ReplayRefusal) {
      const configPath = join(root, 'replay-fixture.json');
      const {directory} = await adopted(true);
      const selectedDirectory = refusal === 'different-root' ? join(root, 'different-installation') : directory;
      if (refusal === 'different-root') await cp(directory, selectedDirectory, {recursive: true, errorOnExist: true});
      const source = join(directory, 'source', 'source-installation.json');
      const changed = refusal === 'changed-profile' ? source :
        refusal === 'different-account' ? join(directory, 'source', 'account.json') : undefined;
      const original = changed === undefined ? undefined : await readFile(changed);
      async function replay(observeReadOnly?: true) {
        await writeFile(configPath, JSON.stringify({ref, expectedStatus,
          observeReadOnly,
          ...(refusal === undefined ? {} : {expectedRefusal: 'LocalHostOpeningUnavailable'}),
          ...(refusal === 'different-principal' ? {alternatePrincipal: `${owner}-different`} : {}),
          ...(expectedRows === undefined ? {} : {expectedRows}),
          directory: selectedDirectory}), {mode: 0o600});
        const database = join(selectedDirectory, 'state', 'client.sqlite3');
        const before = refusal === undefined ? undefined : await readFile(database);
        const {stdout} = await promisify(execFile)(process.execPath,
          [fileURLToPath(replayEntry), configPath], {timeout: 60_000,
            maxBuffer: 1_048_576, env: {...process.env, NODE_PATH: ''}});
        assert.match(stdout, refusal === undefined ? /SHEETS_REPLAY_VERIFIED/u : /SHEETS_REPLAY_REFUSED/u);
        if (before !== undefined) assert.deepEqual(await readFile(database), before);
      }
      try {
        if (changed !== undefined && original !== undefined) {
          await writeFile(changed, refusal === 'different-account'
            ? canonicalJson({...JSON.parse(original.toString('utf8')), account_id: 'different-sheets-account'})
            : Buffer.concat([original, Buffer.from(' ')]));
        }
        await replay();
        if (observeReadOnly) {
          // The adopted owner normally has Submit. Also exercise the saved
          // Run reader without its physical Source or a fresh epoch.
          const withheld = join(root, 'withheld-source.json');
          await rename(source, withheld);
          try { await replay(true); }
          finally { await rename(withheld, source); }
        }
      } finally {
        if (changed !== undefined && original !== undefined) await writeFile(changed, original);
      }
    },
    async revoke() {
      const {account} = await adopted(true);
      const original = JSON.parse(Buffer.from(account).toString('utf8'));
      currentAccount = Buffer.from(canonicalJson({...original, entries: original.entries.map(
        (entry: Readonly<{entry_id: string}>) => entry.entry_id === 'append' || entry.entry_id === 'range-effect'
          ? {...entry, outcome: 'deny'} : entry)}));
    }};
}

async function sheetsLocalSigner(directory: string) {
  const key = createPrivateKey(await readFile(join(directory, 'state', 'local-signing-key.pem')));
  const body = createPublicKey(key).export({type: 'spki', format: 'der'}).subarray(-32).toString('base64');
  const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({
    algorithm: 'ed25519', public_key: body, version: 'actql-local-signing-public-key/0.1',
  })).digest('hex');
  return {keyId, reviewerId: owner, sign: (bytes: Uint8Array) => sign(null, bytes, key)};
}

async function approve(host: Connection, execution: Execution, held: RunState,
  command?: Readonly<{id: string; input: Readonly<{rows?: readonly RawRow[]}>}>) {
  assert.ok(held.checkpoint);
  const reviewer = host.client ?? await host.as('reviewer-token');
  // The peer has metadata access to the requested checkpoint only.
  if (!host.client) await assert.rejects(reviewer.checkpoints(), {code: 'ClientConnectionDenied'});
  const checkpoints = (await reviewer.checkpoints(host.client ? {} :
    {checkpointId: held.checkpoint.checkpoint_id})).items;
  assert.equal(checkpoints.length, 1, 'one approval for the original Set');
  assert.equal(checkpoints[0].checkpointCid, held.checkpoint.checkpoint_cid);
  assert.equal(checkpoints[0].phase, 'commit');
  assert.equal(checkpoints[0].kind, 'effect_set');
  if (command !== undefined && host.client) {
    // Only the installed peer may read the sealed projection. The Local
    // owner can resolve the Set without acquiring a separate read grant.
    await assert.rejects(reviewer.reviewCheckpoint(checkpoints[0]), {code: 'CheckpointReviewDenied'});
  } else if (command !== undefined) {
    const review = await reviewer.reviewCheckpoint(checkpoints[0]);
    assert.equal(review.artifactCid, checkpoints[0].reviewProjectionCid);
    const {displayed_rows: displayed} = JSON.parse(Buffer.from(review.bytes).toString('utf8'));
    assert.equal(displayed.length, 1);
    assert.equal(displayed[0].effect_id, command.id);
    assert.equal(displayed[0].preview_strength, 'targeted');
    assert.deepEqual(displayed[0].target_guard, {state: 'not_applicable'});
    assert.deepEqual(displayed[0].before, {state: 'not_applicable'});
    assert.deepEqual(displayed[0].after, {state: 'not_applicable'});
    assert.deepEqual(displayed[0].intended_changes, {state: 'present', value: command.input});
  }
  const answer = await reviewer.resolveCheckpoints([{checkpoint: checkpoints[0], decision: 'approved'}],
    {signer: {...(host.client ? host.signer : signer), authorityScopeCid: execution.ref.authorityScopeCid}});
  assert.deepEqual(answer.results.map(item => item.status), ['committed']);
}
type Setup = Awaited<ReturnType<typeof installation>>;
function preparedAppend(setup: Setup, rows: readonly RawRow[],
  options: Readonly<{local: true; nonce?: string}>): Promise<PreparedAppend<ConnectedLocal>>;
function preparedAppend(setup: Setup, rows: readonly RawRow[],
  options?: Readonly<{local?: false; nonce?: string}>): Promise<PreparedAppend<ConnectedRemote>>;
async function preparedAppend(setup: Setup, rows: readonly RawRow[],
  {local = false, nonce = 'append-once'}: Readonly<{local?: boolean; nonce?: string}> = {}): Promise<PreparedAppend<Connection>> {
  const [mapping] = (await setup.publish(true)).mappings!;
  const first = await setup.openEffect(local);
  const client = first.client ?? await first.as('owner-token');
  const execution = await client.startSource(appendProgram(mapping, rows), {
    format: 'json', submissionRef: client.newSubmission({nonce})});
  const state = await settled(execution);
  return {first, execution, state};
}
async function approvedAppend(setup: Setup, rows: readonly RawRow[], atMetadata?: () => Promise<void>) {
  const initial = await preparedAppend(setup, rows);
  assert.equal(initial.state.status, 'waiting_checkpoint', JSON.stringify(initial.state));
  assert.equal(setup.state.appended.length, 0);
  await initial.first.close();
  const reviewer = await setup.openEffect();
  // The approving Host owns delivery as soon as the answer commits. Its
  // close waits for that work, so hold the target response across the change.
  const metadata = Promise.withResolvers<void>();
  const beforeApproval = setup.api.seen().length;
  let entered = false;
  setup.state.beforeMetadataReply = () => {
    entered = true;
    return metadata.promise;
  };
  try {
    await approve(reviewer, initial.execution, initial.state);
    assert.equal(setup.state.appended.length, 0);
    if (atMetadata) {
      // The initial publication GET is already complete. Wait for the
      // approving Host's own GET so revocation tests the later write grant.
      await until(async () => entered || undefined);
      await atMetadata();
    }
  } finally {
    metadata.resolve();
    delete setup.state.beforeMetadataReply;
  }
  return {execution: initial.execution, reviewer, runId: initial.state.run_id, beforeApproval};
}
const row = {text: '=literal e\u0301\r\n', number: 0, flag: false};

function assertSingleClear(setup: Setup) {
  assert.equal(setup.state.cleared!.length, 1);
  assert.deepEqual(setup.state.cleared![0].requests![0], {updateCells: {
    range: {sheetId: 7, startRowIndex: 2, endRowIndex: 4, startColumnIndex: 0, endColumnIndex: 3},
    rows: [], fields: 'userEnteredValue'}});
  assert.equal(setup.state.updated!.length, 0);
  assert.equal(setup.state.appended.length, 0);
}

// The checkout supplies the Native CLI used for adoption. Packed consumers
// exercise the Local and HTTPS SDK owners independently below.
if (approveLocal) test('Sheets Local SDK submits clear for Native CLI approval and cold SDK verification', async t => {
  const setup = await installation(t, {rangeCommand: 'clear'});
  const [command] = (await setup.publish(true)).commands!;
  const first = await setup.openEffect(true);
  const run = await first.client.startSource(clearProgram(command.commandRef), {
    format: 'json', submissionRef: first.client.newSubmission({nonce: 'clear-cli'})});
  const pending = await settled(run);
  assert.equal(pending.status, 'waiting_checkpoint', JSON.stringify(pending));
  const ref = run.ref;
  await first.client.close();
  assert.equal(setup.state.cleared!.length, 0);
  const completed = await approveLocal(first.directory, pending.checkpoint!.checkpoint_id, await secret());
  assert.equal(completed.run_id, pending.run_id);
  assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
  assertSingleClear(setup);
  const calls = setup.api.seen().length;
  await setup.replayInNewProcess(ref, 'succeeded', [{receipt: 'clear-request'}]);
  assert.equal(setup.api.seen().length, calls, 'cold attach neither reacquires nor resends');
  setup.state.acceptanceComplete = true;
});

test('Sheets clear Command retains original requests through Local and HTTPS approval and cold restore', async t => {
  for (const local of [true, false]) {
    const setup = await installation(t, {rangeCommand: 'clear'});
    const [command] = (await setup.publish(true)).commands!;
    assert.equal(command.commandRef, 'command:sheet-book.sheets.clear_range.v1');
    const first = await setup.openEffect(local);
    const client = first.client ?? await first.as('owner-token');
    const execution = await client.startSource(clearProgram(command.commandRef), {
      format: 'json', submissionRef: client.newSubmission({nonce: 'clear-once'})});
    const waiting = await settled(execution);
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    assert.equal(setup.state.cleared!.length, 0, 'metadata acquisition is not a clear grant');
    const capturedCalls = setup.api.seen().length;
    if (first.client) await first.client.close(); else await first.close();
    const resumed = await setup.openEffect(local);
    const resumedClient = resumed.client ?? await resumed.as('owner-token');
    const restored = await resumedClient.attach(execution.ref);
    assert.equal(setup.api.seen().length, capturedCalls, 'restore does not reacquire the target');
    await approve(resumed, restored, waiting, {id: 'clear', input: {}});
    assert.equal((await restored.reconcile()).run_id, waiting.run_id);
    const done = await until(async () => {
      const current = await restored.status();
      return terminal.has(current.status) || current.status === 'needs_reconciliation' ? current : undefined;
    });
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.deepEqual(await restored.result('answer').all(), [{receipt: 'clear-request'}]);
    assertSingleClear(setup);
    const before = setup.api.seen().length;
    if (resumed.client) await resumed.client.close(); else await resumed.close();
    await setup.replayInNewProcess(execution.ref, 'succeeded', [{receipt: 'clear-request'}]);
    assert.equal(setup.api.seen().length, before, 'cold attach neither reacquires nor resends');
    setup.state.acceptanceComplete = true;
  }
});

test('Sheets clear keeps a lost response Unknown after cold restart without resend', async t => {
  const setup = await installation(t, {rangeCommand: 'clear', faults: [{kind: 'apply-then-lose-reply', method: 'POST', pathname: '/v4/spreadsheets/book:batchUpdate'}]});
  const [command] = (await setup.publish(true)).commands!;
  const first = await setup.openEffect(true), client = first.client;
  const execution = await client.startSource(clearProgram(command.commandRef), {
    format: 'json', submissionRef: client.newSubmission({nonce: 'clear-unknown'})});
  const waiting = await settled(execution);
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(setup.state.cleared!.length, 0);
  await approve(first, execution, waiting);
  await execution.reconcile();
  let lastStatus: RunState['status'] | undefined;
  const unknown = await until(async () => {
    const current = await execution.status();
    lastStatus = current.status;
    return current.status === 'needs_reconciliation' || terminal.has(current.status) ? current : undefined;
  }, resumedOutcomePolls).catch(error => {
    t.diagnostic(JSON.stringify({phase: 'clear-post-approval', status: lastStatus,
      clearedBatches: setup.state.cleared!.length,
      observations: setup.observations.map(([name]) => name)}));
    throw error;
  });
  assert.equal(unknown.status, 'needs_reconciliation', JSON.stringify({status: unknown.status,
    observations: setup.observations.map(([name]) => name)}));
  assert.equal(unknown.result_available, false);
  assert.equal(setup.state.cleared!.length, 1);
  const before = setup.api.seen().length;
  await client.close();
  await setup.replayInNewProcess(execution.ref, 'needs_reconciliation');
  assert.equal(setup.api.seen().length, before);
  await writeFile(join(setup.root, 'clear-unknown.json'), JSON.stringify({ref: execution.ref,
    status: unknown.status, resultAvailable: false, appliedBatches: 1,
    additionalRequestsAfterRestart: 0}), {mode: 0o600});
  // The actual Unknown, journal, credentials and cleanup responsibility remain.
});

test('Sheets range Command refuses foreign Command, Result, target and input selections before provider I/O', async t => {
  const setup = await installation(t, {rangeCommand: true});
  const [command] = (await setup.publish(true)).commands!;
  const {client} = await setup.openEffect(true);
  const original = rangeProgram(command.commandRef, [row, {...row, text: 'second'}]);
  const before = setup.api.seen().length;
  const check = (document: string) => client.check(JSON.parse(document), {kind: 'program', scope: 'bound_input'});
  const valid = await check(original);
  assert.equal(valid.outcome, 'completed');
  assert.equal(valid.report.verdict, 'verified', JSON.stringify(valid.report));
  assert.equal(setup.api.seen().length, before);
  for (const [label, selected, foreign] of [
    ['command', command.commandRef, 'command:sheet-book.sheets.clear_range.v1'],
    ['result', '"from":{"result":"r"}', '"from":{"result":"answer"}'],
    ['target', '"target":{"field":"target"}', '"target":{"field":"rows"}'],
    ['input', '"rows":{"field":"rows"}', '"rows":{"field":"target"}'],
  ] as const) {
    const document = original.replace(selected, foreign);
    assert.notEqual(document, original);
    const checked = await check(document);
    assert.equal(checked.outcome, 'completed', label);
    if (label === 'command') assert.notEqual(checked.report.verdict, 'verified');
    else assert.equal(checked.report.verdict, 'invalid', JSON.stringify(checked.report));
    assert.equal(setup.api.seen().length, before, label);
    const submissionRef = client.newSubmission({nonce: 'foreign-' + label});
    await assert.rejects(client.startSource(document, {format: 'json', submissionRef}),
      {code: 'SubmissionNotAccepted'});
    const refused = await client.lookupSubmission(submissionRef);
    assert.equal(refused.kind, 'not_accepted', label);
    assert.equal(setup.api.seen().length, before, label);
    assert.deepEqual(setup.state.updated, [], label);
  }
  assert.deepEqual((await client.checkpoints()).items, []);
  await client.close();
  setup.state.acceptanceComplete = true;

  // Keep the published Command and its typed inputs while removing the
  // observer's access to that resource in a separate adopted Account.
  const hidden = await installation(t, {rangeCommand: true, rangeRead: false});
  const [privateCommand] = (await hidden.publish(true)).commands!;
  assert.equal(privateCommand.commandRef, command.commandRef);
  const reader = (await hidden.openEffect(true)).client;
  const initial = hidden.api.seen().length;
  for (const document of [original, original.replace('"rows":{"field":"rows"}', '"rows":{"field":"target"}')]) {
    const outcome = await reader.check(JSON.parse(document), {kind: 'program', scope: 'bound_input'});
    assert.equal(outcome.outcome, 'completed');
    assert.notEqual(outcome.report.verdict, 'verified');
    const wire = JSON.stringify(outcome.report);
    assert.match(wire, /unresolved_protected/u);
    assert(!wire.includes(privateCommand.commandRef));
    assert.doesNotMatch(wire, /command_id|contract_cid|expected_type|resource_kind|input_contract|query_invalid/u);
    if (document !== original) {
      const submissionRef = reader.newSubmission({nonce: 'protected-input'});
      await assert.rejects(reader.startSource(document, {format: 'json', submissionRef}), {code: 'SubmissionNotAccepted'});
      const refused = await reader.lookupSubmission(submissionRef);
      assert.equal(refused.kind, 'not_accepted');
      assert(!JSON.stringify(refused).includes(privateCommand.commandRef));
      assert.doesNotMatch(JSON.stringify(refused), /contract_cid|expected_type|input_contract/u);
    }
    assert.equal(hidden.api.seen().length, initial);
  }
  assert.deepEqual((await reader.checkpoints()).items, []);
  await reader.close();
  assert.deepEqual(hidden.state.updated, []);
  hidden.state.acceptanceComplete = true;
});

test('Sheets range Command and clear distinguish a refused metadata GET from a foreign spreadsheet', async t => {
  for (const [commandKind, local] of [[true, true], ['clear', false]] as const) {
    const setup = await installation(t, {rangeCommand: commandKind});
    const [command] = (await setup.publish(true)).commands!;
    const open = await setup.openEffect(local);
    const client = open.client ?? await open.as('owner-token');
    const program = commandKind === 'clear' ? clearProgram(command.commandRef)
      : rangeProgram(command.commandRef, [row, {...row, text: 'second'}]);
    for (const [fault, code] of [
      ['http-rejected', 'ACTQL_E_SOURCE_HTTP_REJECTED'],
      ['foreign-spreadsheet', 'ACTQL_E_SOURCE_INVALID_RESPONSE'],
    ] as const) {
      setup.state.metadataFault = fault;
      const prior = setup.api.seen().length;
      const submissionRef = client.newSubmission({nonce: fault});
      const run = await client.startSource(program, {format: 'json', submissionRef});
      const refused = await settled(run);
      assert.equal(refused.status, 'failed', JSON.stringify(refused));
      assert.equal(refused.terminal_error?.code, code, JSON.stringify(refused));
      assert.equal(refused.result_available, false);
      assert.deepEqual((await client.checkpoints()).items, []);
      assert.deepEqual(setup.api.seen().slice(prior).map(({method, pathname}) => [method, pathname]),
        [['GET', '/v4/spreadsheets/book']]);
      assert.deepEqual(setup.state.updated, []);
      assert.deepEqual(setup.state.cleared, []);
      const found = await client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
    }
    await client.close();
    if (!open.client) await open.close();
    setup.state.acceptanceComplete = true;
  }
});

test('Sheets range Command uses the real Local and HTTPS approval owners and original saved request', async t => {
  const rows = [row, {...row, text: 'second', number: -2.5, flag: true}];
  for (const local of [true, false]) {
    const setup = await installation(t, {rangeCommand: true});
    const [command] = (await setup.publish(true)).commands!;
    assert.equal(command.resource, 'range_target');
    const first = await setup.openEffect(local);
    const client = first.client ?? await first.as('owner-token');
    const execution = await client.startSource(rangeProgram(command.commandRef, rows),
      {format: 'json', submissionRef: client.newSubmission({nonce: 'range-once'})});
    const waiting = await settled(execution);
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    assert.equal(setup.state.updated!.length, 0, 'metadata admission is not a write grant');
    await approve(first, execution, waiting, {id: 'replace', input: {rows}});
    assert.equal((await execution.reconcile()).run_id, waiting.run_id);
    const done = await until(async () => {
      const current = await execution.status();
      return terminal.has(current.status) || current.status === 'needs_reconciliation' ? current : undefined;
    });
    assert.equal(done.status, 'succeeded', JSON.stringify({status: done.status,
      nextAction: done.next_action?.kind, updates: setup.state.updated!.length,
      observations: setup.observations.map(([name]) => name)}));
    assert.deepEqual(await execution.result('answer').all(), [{rows}]);
    assert.deepEqual(setup.state.updated, [[
      [{stringValue: '=literal e\u0301\r\n'}, {numberValue: 0}, {boolValue: false}],
      [{stringValue: 'second'}, {numberValue: -2.5}, {boolValue: true}],
    ]]);
    const before = setup.api.seen().length;
    if (first.client) await first.client.close(); else await first.close();
    await setup.replayInNewProcess(execution.ref, 'succeeded', [{rows}]);
    assert.equal(setup.api.seen().length, before, 'restart does not reacquire or resend');
    setup.state.acceptanceComplete = true;
  }
});

test('Sheets range Command retains an unknown acknowledgement across process restart without resend', async t => {
  const setup = await installation(t, {rangeCommand: true, faults: [{kind: 'apply-then-lose-reply', method: 'POST', pathname: '/v4/spreadsheets/book:batchUpdate'}]});
  const [command] = (await setup.publish(true)).commands!;
  const first = await setup.openEffect(true);
  const client = first.client;
  const rows = [row, {...row, text: 'second', number: -2.5, flag: true}];
  const execution = await client.startSource(rangeProgram(command.commandRef, rows),
    {format: 'json', submissionRef: client.newSubmission({nonce: 'range-unknown'})});
  const waiting = await settled(execution);
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(setup.state.updated!.length, 0);
  await approve(first, execution, waiting);
  await execution.reconcile();
  let lastStatus: RunState['status'] | undefined;
  const unknown = await until(async () => {
    const value = await execution.status();
    lastStatus = value.status;
    return value.status === 'needs_reconciliation' || terminal.has(value.status) ? value : undefined;
  }, resumedOutcomePolls).catch(error => {
    t.diagnostic(JSON.stringify({phase: 'range-post-approval', status: lastStatus,
      updatedBatches: setup.state.updated!.length,
      observations: setup.observations.map(([name]) => name)}));
    throw error;
  });
  assert.equal(unknown.status, 'needs_reconciliation', JSON.stringify({status: unknown.status,
    observations: setup.observations.map(([name]) => name)}));
  assert.equal(unknown.result_available, false);
  assert.equal(setup.state.updated!.length, 1);
  const before = setup.api.seen().length;
  await client.close();
  await setup.replayInNewProcess(execution.ref, 'needs_reconciliation');
  assert.equal(setup.api.seen().length, before, 'the saved request is neither reacquired nor resent');
  await writeFile(join(setup.root, 'range-unknown.json'), JSON.stringify({ref: execution.ref,
    status: unknown.status, resultAvailable: false, appliedBatches: 1,
    additionalRequestsAfterRestart: 0}), {mode: 0o600});
  // Deliberately retain this original Unknown/DB/key custody after test closure.
});

const metadataTarget = '/v4/spreadsheets/book?fields=spreadsheetId%2Csheets(properties(sheetId%2CsheetType%2CgridProperties(rowCount%2CcolumnCount)))';

test('Sheets Profile publication binds each grant to the original connection and metadata query', async t => {
  const setup = await installation(t);
  const source = join(setup.root, 'source.json');
  const original = await readFile(source);
  const other = {...JSON.parse(original.toString('utf8')),
    accountConfigurationWire: configuration(`sheets:${new URL(setup.api.origin).host}/another-book`)};
  await writeFile(source, JSON.stringify(other));
  await assert.rejects(setup.publish(false), {code: 'ExecutionAuthorizationDenied'});
  assert.equal(setup.api.seen().length, 0);
  await writeFile(source, original);
  const published = await setup.publish(true);
  assert.equal(published.mappings?.length, 1);
  assert.deepEqual(setup.api.seen().map(({method, path, authorized}) => [method, path, authorized]),
    [['GET', metadataTarget, true], ['GET', metadataTarget, true]]);
  const journal = new DatabaseSync(join(setup.root, 'credential-journal', 'connector-publication.sqlite3'),
    {readOnly: true});
  try {
    const uses = journal.prepare(`
      SELECT json_extract(CAST(g.body AS TEXT), '$[3]') AS grant_wire, CAST(u.body AS TEXT) AS use_wire
      FROM actql_records g JOIN actql_records u
        ON u.namespace = 'native-credential-use:' || json_extract(CAST(g.body AS TEXT), '$[2]')
      WHERE g.namespace = 'credential-source-read-grants-v1'`).all();
    assert.equal(uses.length, 2);
    for (const {grant_wire, use_wire} of uses) {
      const grant = JSON.parse(String(grant_wire));
      assert.equal(grant.resource_origin, setup.api.origin);
      assert.equal(grant.operation, 'sheets:grid:read');
      assert.equal(grant.max_uses, 1);
      assert.equal(String(use_wire).split('\n').at(-1), metadataTarget);
    }
  } finally { journal.close(); }
});

test('Sheets Source and Effect publish the same range and clear Command originals', async t => {
  for (const rangeCommand of [true, 'clear'] as const) {
    const setup = await installation(t, {rangeCommand});
    const {commands} = await setup.publish(true);
    assert.equal(commands?.length, 1);
    assert.equal(commands?.[0].resource, 'range_target');
    assert.equal(commands?.[0].commandRef, rangeCommand === 'clear'
      ? 'command:sheet-book.sheets.clear_range.v1' : 'command:sheet-book.sheets.update_range.v0');
    assert.deepEqual(setup.api.seen().map(({method, authorized}) => [method, authorized]),
      [['GET', true], ['GET', true]]);
    setup.state.acceptanceComplete = true;
  }
});

test('Sheets rejects out-of-domain grid indexes before provider I/O', async t => {
  for (const field of ['appendSheetId', 'gridRange']) {
    const setup = await installation(t);
    const path = join(setup.root, 'site.json');
    const profile = JSON.parse(await readFile(path, 'utf8'));
    const invalid = field === 'appendSheetId' ? 2_147_483_648
      : {...profile.gridRange, startRow: 2_147_483_648, endRow: 2_147_483_652};
    await writeFile(path, JSON.stringify({...profile, [field]: invalid}));
    await assert.rejects(setup.publish(false), {code: 'InvalidInstalledPublicationSite'});
    assert.equal(setup.api.seen().length, 0);
  }
});

test('Sheets failed publication removes only its own unpublished temporary file', async t => {
  const setup = await installation(t);
  // The target directory forces the atomic rename to fail after writing bytes.
  await mkdir(join(setup.root, 'publication.json'));
  await assert.rejects(setup.publish(false), error => {
    // Confirmed close preserves the original filesystem error without a pending owner.
    assert.ok(['EISDIR', 'EEXIST', 'ENOTEMPTY'].includes((error as Diagnostic).code as string));
    assert.equal((error as Diagnostic).cleanupHandle, undefined);
    assert.notEqual((error as Diagnostic).cleanupPending, true);
    return true;
  });
  assert.deepEqual((await readdir(setup.root)).filter(name => name.startsWith('publication.json')),
    ['publication.json']);
});

test('Sheets partial success retains the successful prefix and stops after an unknown row', async t => {
  const setup = await installation(t);
  // Fault the second physical send, independently of the common Effect's
  // canonical row-key ordering. Equal rows still have distinct logical slots.
  setup.state.onAppend = () => {
    if (setup.state.appended.length === 2) throw new Error('FixtureSecondReplyLost');
  };
  const {execution, reviewer} = await approvedAppend(setup, [row, row, row]);
  await reviewer.close();
  const resumed = await setup.openEffect();
  const attached = await (await resumed.as('owner-token')).attach(execution.ref);
  const unknown = await until(async () => {
    const current = await attached.status();
    return current.next_action?.kind === 'reconcile' ? current : undefined;
  });
  assert.equal(unknown.result_available, false);
  assert.equal(setup.state.appended.length, 2);
  const sends = () => setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length;
  assert.equal(sends(), 2);
  assert.equal((await attached.reconcile()).status, 'needs_reconciliation');
  assert.equal(sends(), 2);
  await resumed.close();
  await setup.replayInNewProcess(execution.ref, 'needs_reconciliation', undefined, true);
  assert.equal(sends(), 2, 'neither saved success nor unknown is resent; last row remains unsent');
});

test('Sheets Local append approves a complete Set and retains equal rows as separate sends', async t => {
  const setup = await installation(t);
  const {first, execution, state} = await preparedAppend(setup, [row, row], {local: true});
  assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
  assert.equal(setup.state.appended.length, 0);
  const beforeApproval = setup.api.seen().length;
  await approve(first, execution, state);
  // This executing Host resumes its committed answer through the existing Owner.
  // reconcile observes the original Run; it does not start a disabled continuation.
  assert.equal((await execution.reconcile()).run_id, state.run_id);
  const done = await settled(execution);
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  assert.deepEqual(await execution.result('answer').all(), [row, row]);
  assert.equal(setup.state.appended.length, 2);
  const reads = setup.api.seen().slice(beforeApproval).filter(({method}) => method === 'GET');
  assert.ok(reads.length > 0);
  for (const read of reads) {
    assert.equal(read.path, metadataTarget);
    assert.equal(read.authorized, true);
  }
  const completedRequests = setup.api.seen().length;
  await first.client.close();
  const saved = new DatabaseSync(join(first.directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const grants = saved.prepare(`
      SELECT json_extract(CAST(body AS TEXT), '$.grant') AS wire FROM actql_records
      WHERE namespace = 'client_local_grant_originals'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.grant'), '$.request_method') = 'GET'`).all();
    assert.equal(grants.length, reads.length);
    for (const {wire} of grants) {
      const grant = JSON.parse(String(wire));
      assert.equal(grant.operation, 'sheets:grid:read');
      assert.equal(grant.resource_origin, setup.api.origin);
      assert.equal(grant.request_path, '/v4/spreadsheets/book');
      assert.equal(grant.operation_occurrence_cid, grant.request_cid);
      const namespace = 'native-credential-use:sha256:' + createHash('sha256').update(String(wire)).digest('hex');
      const uses = saved.prepare('SELECT CAST(body AS TEXT) AS original FROM actql_records WHERE namespace = ?')
        .all(namespace);
      assert.equal(uses.length, 1);
      assert.equal(String(uses[0].original).split('\n').at(-1), metadataTarget);
    }
  } finally { saved.close(); }
  await setup.replayInNewProcess(execution.ref, 'succeeded', [row, row]);
  const reopened = await setup.openEffect(true);
  const replay = await reopened.client.attach(execution.ref);
  assert.equal((await replay.status()).status, 'succeeded');
  assert.deepEqual(await replay.result('answer').all(), [row, row]);
  assert.equal(setup.state.appended.length, 2);
  assert.equal(setup.api.seen().length, completedRequests);
});

for (const [name, faults, cancel, applied] of [
  ['lost acknowledgement', [{kind: 'apply-then-lose-reply'}], false, 1],
  ['cancel while the physical append reply is pending', [{kind: 'apply-then-lose-reply'}], true, 1],
  ['provider 503', [{kind: 'reply', reply: {status: 503, body: {error: 'fixture'}}}], false, 0],
] as const) {
  test(`Sheets ${name} preserves unknown custody and never resends`, async t => {
    const setup = await installation(t, {faults: faults.map(fault => ({...fault,
      method: 'POST', pathname: '/v4/spreadsheets/book:batchUpdate'}))});
    const pendingReply = Promise.withResolvers<void>();
    if (cancel) {
      // The responder has applied the row but cannot complete the exchange
      // until cancellation has been submitted through the public SDK.
      setup.state.onAppend = () => {
        setup.state.physicalAppendObserved = true;
        return pendingReply.promise;
      };
    }
    const {execution, reviewer} = await approvedAppend(setup, [row, row]);
    if (cancel) {
      try {
        const owner = await (await reviewer.as('owner-token')).attach(execution.ref);
        await until(async () => setup.state.physicalAppendObserved);
        await owner.cancel();
      } finally { pendingReply.resolve(); }
    }
    await reviewer.close();
    const resumed = await setup.openEffect();
    const attached = await (await resumed.as('owner-token')).attach(execution.ref);
    const unknown = await until(async () => {
      const current = await attached.status();
      return current.next_action?.kind === 'reconcile' ? current : undefined;
    });
    assert.equal(unknown.status, 'needs_reconciliation');
    assert.deepEqual(unknown.next_action, {kind: 'reconcile', effects: ['append']});
    assert.equal(unknown.result_available, false);
    assert.equal(setup.state.appended.length, applied);
    const sends = () => setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length;
    assert.equal(sends(), 1, 'unknown first row prevents the unsent second row');
    assert.equal((await attached.reconcile()).status, 'needs_reconciliation');
    assert.equal(sends(), 1);
    await resumed.close();
    const reopened = await setup.openEffect();
    const replay = await (await reopened.as('owner-token')).attach(execution.ref);
    assert.equal((await replay.status()).status, 'needs_reconciliation');
    assert.equal((await replay.reconcile()).status, 'needs_reconciliation');
    assert.equal(sends(), 1);
    assert.equal(setup.state.appended.length, applied);
    if (cancel) assert.equal((await replay.status()).control!.cancellation_requested, true);
    await reopened.close();
    await setup.replayInNewProcess(execution.ref, 'needs_reconciliation', undefined, true);
    assert.equal(sends(), 1, 'a new process does not resend an unknown row');
  });
}

for (const name of ['changed numeric tab', 'revoked account']) {
  test(`Sheets ${name} refuses an approved append before sending`, async t => {
    const setup = await installation(t);
    const {execution, reviewer, runId, beforeApproval} = await approvedAppend(setup, [row], async () => {
      if (name === 'changed numeric tab') setup.state.appendSheetId = 8;
      else await setup.revoke();
    });
    await reviewer.close();
    const resumed = await setup.openEffect();
    const attached = await (await resumed.as('owner-token')).attach(execution.ref);
    const failed = await settled(attached);
    assert.equal(failed.run_id, runId);
    assert.deepEqual(setup.api.seen().slice(beforeApproval).map(({method, pathname}) => [method, pathname]),
      [['GET', '/v4/spreadsheets/book']]);
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.result_available, false);
    assert.equal(setup.state.appended.length, 0);
    assert.equal(setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length, 0);
  });
}

test('Sheets unrepresentable cells and missing approval refuse before physical append', async t => {
  for (const [commit, value] of [['delegate', {...row, text: ''}],
    ['delegate', {...row, number: null}], ['allow', row]] as const) {
    const setup = await installation(t, {commit});
    const {state} = await preparedAppend(setup, [value]);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(setup.state.appended.length, 0);
    assert.equal(setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length, 0);
  }
});

test('Sheets cleanup retry keeps the same Journal owner and never repeats append', async t => {
  const setup = await installation(t);
  const {execution, reviewer} = await approvedAppend(setup, [row]);
  await reviewer.close();
  const fault = failFirstCombinedJournalClose(join(setup.root, 'adopted'), t.mock);
  const resumed = await setup.openEffect();
  const attached = await (await resumed.as('owner-token')).attach(execution.ref);
  assert.equal((await settled(attached)).status, 'succeeded');
  await until(async () => (await attached.status()).control?.physical_stop === 'confirmed');
  assert.equal(setup.state.appended.length, 1);
  fault.arm();
  await assert.rejects(resumed.close(), {code: 'ClientCleanupPending'});
  fault.assertPending();
  await resumed.close();
  fault.assertClosed();
  await resumed.close();
  const count = setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length;
  const reopened = await setup.openEffect();
  const replay = await (await reopened.as('owner-token')).attach(execution.ref);
  assert.equal((await replay.status()).status, 'succeeded');
  assert.deepEqual(await replay.result('answer').all(), [row]);
  assert.equal(setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length, count);
  assert.equal(count, 1);
});

test('Sheets read uses the installed public Local and HTTPS owners and retained Results', async t => {
  for (const [local, gridRows, expected] of [
    [true, undefined, expectedRows], [false, undefined, expectedRows],
    [true, blankGridRows, []], [false, blankGridRows, []],
  ] as const) {
    // Each selected scalar cell uses one node in the page's checked values.
    const setup = await installation(t, {maxValueNodes: gridPageRows * columns.length});
    setup.state.gridRows = gridRows;
    await setup.publish(false);
    assert.equal(setup.api.seen().length, 1, 'publication checks numeric sheet identity once');
    const {client, close} = await setup.openRead(local);
    assert.equal(setup.api.seen().length, 1, 'Host loading does not acquire Source data');
    const submissionRef = client.newSubmission({nonce: 'read-once'});
    let execution;
    try { execution = await client.startSource(readProgram, {format: 'json', submissionRef}); }
    catch (error) { t.diagnostic(JSON.stringify((error as Diagnostic).outcome?.problem)); throw error; }
    let done;
    try { done = await settled(execution); }
    catch (error) {
      t.diagnostic(JSON.stringify(await execution.status()));
      t.diagnostic(JSON.stringify(setup.api.seen().map(item => [item.method, item.pathname])));
      t.diagnostic(JSON.stringify(setup.observations));
      throw error;
    }
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.deepEqual(await execution.result('answer').all(), expected);
    assert.deepEqual(await execution.result('answer').all(), expected);
    const again = await client.startSource(readProgram, {format: 'json', submissionRef});
    assert.deepEqual(again.ref, execution.ref);
    assert.deepEqual(await again.result('answer').all(), expected);
    assert.equal(setup.api.seen().filter(item => item.pathname.endsWith(':getByDataFilter')).length, 1);
    await close();
    const requests = setup.api.seen().length;
    await setup.replayInNewProcess(execution.ref, 'succeeded', expected);
    assert.equal(setup.api.seen().length, requests);
  }
});

test('Sheets grid refuses a page that exceeds its explicit one-cell value allowance', async t => {
  const setup = await installation(t, {maxValueNodes: 1});
  await setup.publish(false);
  const {client} = await setup.openRead(true);
  const execution = await client.startSource(readProgram, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'grid-value-node-limit'})});
  const state = await settled(execution);
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_EXECUTION_LIMIT',
    message: 'Source read exceeded its response capacity'});
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.equal(setup.api.seen().filter(item => item.pathname.endsWith(':getByDataFilter')).length, 1);
  assert.equal(setup.state.appended.length, 0);
});

test('Sheets evaluated formula errors fail the public read without publishing NULL rows', async t => {
  const setup = await installation(t);
  setup.state.gridRows = errorGridRows;
  await setup.publish(false);
  const {client} = await setup.openRead(false);
  const execution = await client.startSource(readProgram, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'formula-error'})});
  const state = await settled(execution);
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  assert.equal(setup.api.seen().filter(item => item.pathname.endsWith(':getByDataFilter')).length, 1);
  assert.equal(setup.state.appended.length, 0);
});

test('Sheets append keeps one common approval across restart and saves acknowledgements without row IDs', async t => {
  const setup = await installation(t);
  const writes = () => setup.api.seen().filter(item => item.pathname.endsWith(':batchUpdate')).length;
  const [mapping] = (await setup.publish(true)).mappings!;
  const first = await setup.openEffect();
  const client = await first.as('owner-token');
  const rows = [{text: '=literal e\u0301\r\n', number: 0, flag: false}];
  const execution = await client.startSource(appendProgram(mapping, rows), {
    format: 'json', submissionRef: client.newSubmission({nonce: 'append-once'})});
  const held = await settled(execution);
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.equal(setup.state.appended.length, 0);
  assert.equal(writes(), 0);
  await first.close();
  const second = await setup.openEffect();
  await approve(second, execution, held);
  assert.equal(setup.state.appended.length, 0);
  await second.close();
  const third = await setup.openEffect();
  const attached = await (await third.as('owner-token')).attach(execution.ref);
  const done = await settled(attached);
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  assert.deepEqual(await attached.result('answer').all(), rows);
  assert.deepEqual(setup.state.appended, [[{stringValue: '=literal e\u0301\r\n'}, {numberValue: 0}, {boolValue: false}]]);
  await third.close();
  const fourth = await setup.openEffect();
  const replay = await (await fourth.as('owner-token')).attach(execution.ref);
  assert.equal((await replay.status()).status, 'succeeded');
  assert.deepEqual(await replay.result('answer').all(), rows);
  assert.equal(setup.state.appended.length, 1);
  await fourth.close();
  await setup.replayInNewProcess(execution.ref, 'succeeded', undefined, true);
  assert.equal(setup.state.appended.length, 1);
  assert.equal(writes(), 1);
  for (const [refusal, label] of [
    ['different-principal', 'different OS principal'], ['different-account', 'different current Account'],
    ['different-root', 'copied installation root'], ['changed-profile', 'different saved profile bytes'],
  ] as const) await t.test(`cold Local Result read refuses ${label} without changing the Journal`, async () => {
    await setup.replayInNewProcess(execution.ref, 'succeeded', undefined, undefined, refusal);
    assert.equal(setup.state.appended.length, 1);
    assert.equal(writes(), 1);
  });
});
}
