// The same independent public-path fixture is used from repository source and
// an external packed installation. Product imports are supplied by that entry.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {readdir, readFile, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {createServer} from 'node:https';
import {createServer as createHttpServer} from 'node:http';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {IncomingMessage, ServerResponse, Server} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {Client, ClientError, SubmissionLookup} from '@actql/sdk';
import type * as Sdk from '@actql/sdk';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';

type Workspace = 'A' | 'B';
type WorkspacePorts = {
  directory: string; sdk: Pick<typeof Sdk, 'connect' | 'getSubmissionInput'>;
  node: {connect(connectionString: string): Promise<Client>}; openHost: typeof openInstalledRemoteHttpHost;
  loopbackHttp?: boolean; address?: string; installation?: 'checkpoint' | 'values';
};
type Host = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
type CloseObservation = {storeCleanupPending: boolean; authorizationCleanupPending: boolean; pendingRetention: readonly unknown[]};

const program = {version: 'actql/0.1', id: 'workspace-connection-values',
  stages: [{id: 'source', inputs: {}, steps: [{values: {
    schema: {id: {type: 'number', nullable: false}}, rows: [{id: 1}, {id: 2}]},
  as: 'selected'}], results: {rows: {from: 'selected', fields: ['id']}}}],
  results: {answer: {from: {stage: 'source', result: 'rows'}}}};

function observeJournalReads(read: () => void) {
  const probe = new DatabaseSync(':memory:');
  const statement = Object.getPrototypeOf(probe.prepare('SELECT 1'));
  probe.close();
  const methods = ['get', 'all', 'iterate'] as const;
  const originals = methods.map(name => statement[name]);
  for (const [index, name] of methods.entries()) {
    statement[name] = function(this: {sourceSQL: string}, ...args: unknown[]) {
      if (/\bactql_records\b/i.test(this.sourceSQL)) read();
      return originals[index].apply(this, args);
    };
  }
  return () => {
    for (const [index, name] of methods.entries()) statement[name] = originals[index];
  };
}

export async function exerciseWorkspaceConnection({directory, sdk, node, openHost,
  loopbackHttp = false, address = '127.0.0.1', installation = 'checkpoint'}: WorkspacePorts) {
  let key: Buffer | undefined, cert: Buffer | undefined;
  if (!loopbackHttp) {
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: directory, stdio: 'ignore'});
    [key, cert] = await Promise.all(['host.key', 'host.crt'].map(name => readFile(join(directory, name))));
  }
  const originalCAs = loopbackHttp ? undefined : getCACertificates('default');
  if (originalCAs !== undefined) setDefaultCACertificates([...originalCAs, cert!.toString('utf8')]);
  const originalFetch = globalThis.fetch;
  if (loopbackHttp) globalThis.fetch = () => {throw new Error('LoopbackUsedGlobalFetch');};
  const principal = userInfo().username;
  const counts = {A: 0, B: 0};
  const credentials = new Map<string, Workspace>([
    ['fixture-A:+/@?#%', 'A'], ['fixture-A-refreshed', 'A'], ['fixture-B', 'B'],
  ]);
  const clients: Client[] = [], hosts: Host[] = [];
  let server: Server | undefined;
  const signing = installation === 'checkpoint' ? generateKeyPairSync('ed25519') : undefined;
  const accountWire = (runRead = true) => JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'workspace-fixture', entries: [
        {entry_id: 'host-read', outcome: 'allow', principal: {any_of: [principal]},
          connection: {any_of: ['actql-remote-host']}, resource: {any_of: runRead ? ['result/answer', 'run'] : ['result/answer']},
          operation: {any_of: ['read']}, exclusions: []},
        {entry_id: 'values-write', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['write']}, exclusions: []}]});
  const accountFile = (label: Workspace) => join(directory, `account-${label}.json`);
  const authorization = (label: Workspace) => ({
    ...(installation === 'values' ? {accountConfig: accountFile(label)} : {accountConfiguration: accountWire()}),
    ...(signing === undefined ? {} : {
      reviewers: [{keyId: 'fixture-reviewer', reviewerId: 'fixture-reviewer', principalId: principal,
        publicKey: signing.publicKey.export({type: 'spki', format: 'pem'})}],
      hostKey: {keyId: 'fixture-host', privateKey: signing.privateKey.export({type: 'pkcs8', format: 'pem'})},
    }),
    observe(event: string) {if (event === 'computed') counts[label]++;},
  });
  const openWorkspace = (label: Workspace) => openHost({directory: join(directory, `host-${label}`),
    workspaceId: `workspace-${label}`, authorization: authorization(label), loopbackHttp,
    authenticate: header => credentials.get(header?.slice('Bearer '.length)!) === label ? principal : undefined});
  async function closeWorkspace(host: Host) {
    const closed = await host.close() as CloseObservation;
    assert.equal(closed.storeCleanupPending, false);
    assert.equal(closed.authorizationCleanupPending, false);
    assert.deepEqual(closed.pendingRetention, []);
  }
  let reads = 0;
  const restoreSql = installation === 'values' ? observeJournalReads(() => {reads++;}) : undefined;
  try {
    for (const label of ['A', 'B'] as const) {
      if (installation === 'values') await writeFile(accountFile(label), accountWire(), {mode: 0o600});
      hosts.push(await openWorkspace(label));
    }
    const handler = (request: IncomingMessage, response: ServerResponse) => {
      // Select the existing installed owner from the verified fixture
      // credential's immutable scope, never from the submitted assertion.
      const label = credentials.get(request.headers.authorization?.slice('Bearer '.length)!);
      return hosts[label === 'B' ? 1 : 0].handler(request, response);
    };
    server = loopbackHttp ? createHttpServer(handler) : createServer({key, cert}, handler);
    await new Promise<void>((resolve, reject) => {
      server!.once('error', reject);
      server!.listen({port: 0, host: address}, () => {server!.off('error', reject); resolve();});
    });
    const literal = address === '::1' ? '[::1]' : address;
    const authority = loopbackHttp && address === '::1' ? '[::1]' : 'localhost';
    const query = loopbackHttp ? '?transport=http' : '';
    const endpoint = `${loopbackHttp ? 'http' : 'https'}://${loopbackHttp ? literal : 'localhost'}:${(server!.address() as AddressInfo).port}/`;
    const uri = (label: Workspace) => `actql://${authority}:${(server!.address() as AddressInfo).port}/workspace-${label}${query}`;
    const secretDsn = `actql://token:${encodeURIComponent('fixture-A:+/@?#%')}@${authority}:${(server!.address() as AddressInfo).port}/workspace-A${query}`;
    const a = await node.connect(secretDsn); clients.push(a);
    let refreshed = 'fixture-A-refreshed';
    const rotating = await sdk.connect(uri('A'), {token: async () => refreshed}); clients.push(rotating);
    const b = await sdk.connect(uri('B'), {token: 'fixture-B'}); clients.push(b);
    assert.equal(a.profile.workspaceId, 'workspace-A');
    assert.equal(b.profile.workspaceId, 'workspace-B');
    // Legacy Local profile scopeRef can name the principal; do not invent
    // a Workspace-to-scope conversion. Actual Run refs retain owner scopes.
    const submissionA = a.newSubmission({nonce: 'same-business-id'});
    const submissionB = b.newSubmission({nonce: 'same-business-id'});
    const rejectedSubmission = rotating.newSubmission({nonce: 'must-not-start'});
    const [runA, runB] = await Promise.all([
      a.start(program, {submissionRef: submissionA}),
      b.start(program, {submissionRef: submissionB}),
    ]);
    assert.equal((await runA.wait()).status, 'succeeded');
    assert.equal((await runB.wait()).status, 'succeeded');
    assert.notEqual(runA.ref.authorityScopeCid, runB.ref.authorityScopeCid);
    assert.equal(runA.ref.namespaceId, 'local'); // Not the service Workspace ID.
    assert.deepEqual(await runA.result('answer').all(), [{id: 1}, {id: 2}]);
    assert.deepEqual(await runB.result('answer').all(), [{id: 1}, {id: 2}]);
    assert.deepEqual(counts, {A: 1, B: 1});
    const original = sdk.getSubmissionInput(runA)!;
    assert.equal(original.lookupContext.endpoint, endpoint);
    assert.equal(original.connection.workspaceId, 'workspace-A');
    assert.deepEqual(original.submissionRef, submissionA);
    assert.equal(JSON.stringify(original).includes('fixture-A'), false);
    assert.deepEqual((await rotating.lookupSubmission(submissionA) as Extract<SubmissionLookup, {kind: 'ready'}>).admission.ref, runA.ref);
    assert.deepEqual((await rotating.attach(runA.ref)).ref, runA.ref);
    // A refreshed credential for the same authenticated principal but another
    // Workspace cannot retarget a new submit, request lookup or saved Run.
    refreshed = 'fixture-B';
    await assert.rejects(rotating.start(program, {submissionRef: rejectedSubmission}), (error: ClientError) => {
      assert.equal(error.code, 'SubmissionUnknown');
      assert.equal((error.cause as ClientError | undefined)?.code, 'ClientConnectionDenied');
      assert.deepEqual(sdk.getSubmissionInput(error)!.submissionRef, rejectedSubmission);
      return true;
    });
    for (const operation of [
      () => rotating.lookupSubmission(submissionA),
      () => rotating.attach(runB.ref),
    ]) await assert.rejects(operation(), {code: 'ClientConnectionDenied'});
    assert.deepEqual(counts, {A: 1, B: 1});
    refreshed = 'fixture-A-refreshed';
    const restored = await rotating.attach(runA.ref);
    assert.deepEqual(await restored.result('answer').all(), [{id: 1}, {id: 2}]);
    const replay = await rotating.start(program, {submissionRef: submissionA});
    assert.deepEqual(replay.ref, runA.ref);
    assert.deepEqual(counts, {A: 1, B: 1});
    await assert.rejects(sdk.connect(uri('B'), {token: 'fixture-A-refreshed'}),
      {code: 'ClientConnectionDenied'});
    // The original endpoint API remains usable without an unsolicited echo.
    if (loopbackHttp) {
      await assert.rejects(sdk.connect({mode: 'remote', endpoint, token: 'fixture-A-refreshed'}),
        {code: 'InvalidConnectionEndpoint'});
    } else {
      const legacy = await sdk.connect({mode: 'remote', endpoint, token: 'fixture-A-refreshed'});
      clients.push(legacy);
      assert.equal(Object.hasOwn(legacy.profile, 'workspaceId'), false);
      assert.deepEqual((await legacy.attach(runA.ref)).ref, runA.ref);
    }
    if (installation === 'values') {
      const originalExplanation = await runA.explain();
      assert.equal(originalExplanation.explanation.state, 'projected');
      await closeWorkspace(hosts[0]);
      hosts[0] = await openWorkspace('A');
      const afterRestart = await sdk.connect(uri('A'), {token: 'fixture-A-refreshed'});
      clients.push(afterRestart);
      const saved = await afterRestart.attach(runA.ref);
      assert.deepEqual(await saved.result('answer').all(), [{id: 1}, {id: 2}]);
      assert.deepEqual(await saved.explain(), originalExplanation);
      assert.deepEqual((await saved.explainContext()).explanation, {state: 'not_projected', reason: 'not_retained'});

      await writeFile(accountFile('A'), accountWire(false));
      reads = 0;
      await assert.rejects(afterRestart.lookupRequest('same-business-id'), {code: 'ClientConnectionDenied'});
      await assert.rejects(afterRestart.lookupSubmission(submissionA), {code: 'ClientConnectionDenied'});
      assert.equal(reads, 0);
      await writeFile(accountFile('A'), accountWire());
      assert.equal((await afterRestart.lookupSubmission(submissionA)).kind, 'ready');
      assert(reads > 0);
      assert.deepEqual(counts, {A: 1, B: 1});
      for (const label of ['A', 'B'] as const) {
        const files = await readdir(join(directory, `host-${label}`), {recursive: true});
        assert.deepEqual(files.filter(name => name.endsWith('.sqlite3')).sort(),
          [join('publication', ['.actql-publication-owner', 'sqlite3'].join('.')), join('state', 'client.sqlite3')]);
      }
    }
    return {counts: {...counts}, rows: [{id: 1}, {id: 2}],
      distinctScopes: true, originalRunReused: true, unexpectedDispatches: 0,
      transport: loopbackHttp ? 'loopback-http' : 'https', address};
  } finally {
    restoreSql?.();
    for (const client of clients) await client.close();
    if (server !== undefined) {
      server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve));
    }
    for (const host of hosts) await closeWorkspace(host);
    globalThis.fetch = originalFetch;
    if (originalCAs !== undefined) setDefaultCACertificates(originalCAs);
  }
}
