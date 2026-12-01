// Controlled peer/configuration fixture. The caller supplies only the normal
// public package namespaces; no Core, RowRun, Ledger or credential grant is
// manufactured here. The actual installed Host owns those responsibilities.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync, verify} from 'node:crypto';
import {mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import type {IncomingMessage, ServerResponse, OutgoingHttpHeaders} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {Duplex} from 'node:stream';
import type {TestContext} from 'node:test';
import type * as NodePackage from '@actql/node';
import type * as HttpHostPackage from '@actql/local-node/http-host';
import {join} from 'node:path';
import {tmpdir, userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {metadataBody, readLimits, resultBody} from './snowflake-response.fixture.mjs';
import configuration from './snowflake-public-alias.fixture.json' with {type: 'json'};

type RequestEntry = {method: string | undefined; path: string | undefined;
  headers: IncomingMessage['headers']; body: string};
type ProviderReply = {destroy?: boolean; body?: string | Buffer; status?: number; headers?: OutgoingHttpHeaders};
type State = {requests: RequestEntry[]; sockets: Set<Duplex>; secret: string;
  resolutions: number; responseBytes: number; onRequest?:
    (entry: RequestEntry, request: IncomingMessage, reply: ServerResponse) => ProviderReply | void | Promise<ProviderReply | void>};
type Client = Awaited<ReturnType<typeof NodePackage.connect>>;
type Host = Awaited<ReturnType<typeof HttpHostPackage.openInstalledRemoteHttpHost>>;
type Failure = {code?: string; message?: string; cleanupHandle?: {
  status(): {pending: boolean}; retry(): Promise<unknown>;
}};

export async function publicSnowflakePackageFixture(t: Pick<TestContext, 'after' | 'diagnostic'>,
  entrance: 'Local' | 'HTTPS', node: typeof NodePackage, httpHost: typeof HttpHostPackage, {keyPair = false} = {}) {
  assert(['Local', 'HTTPS'].includes(entrance));
  assert.equal(typeof node.open, 'function');
  assert.equal(typeof node.connect, 'function');
  assert.equal(typeof httpHost.openInstalledRemoteHttpHost, 'function');
  const root = await mkdtemp(join(tmpdir(), 'actql-snowflake-public-installed-'));
  t.diagnostic(`Retained Snowflake public installation: ${root}`);
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes',
    '-keyout', 'server.key', '-out', 'server.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
  const [key, cert] = await Promise.all(['server.key', 'server.crt'].map(name => readFile(join(root, name))));
  const state: State = {requests: [], sockets: new Set(), secret: 'snowflake-fixture-secret',
    resolutions: 0, responseBytes: 0, onRequest: undefined};
  const provider = createServer({key, cert}, async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    const entry = {method: request.method, path: request.url,
      headers: {...request.headers}, body: Buffer.concat(chunks).toString('utf8')};
    state.requests.push(entry);
    try {
      const answer = state.onRequest ? await state.onRequest(entry, request, response)
        : {body: resultBody()};
      if (answer === undefined) return;
      if (answer.destroy) { response.destroy(); return; }
      const body = Buffer.from(answer.body!);
      state.responseBytes += body.byteLength;
      response.writeHead(answer.status ?? 200, {'content-type': 'application/json', ...(answer.headers ?? {})});
      response.end(body);
    } catch (error) { response.destroy(error as Error); }
  });
  provider.on('connection', socket => {
    state.sockets.add(socket); socket.once('close', () => state.sockets.delete(socket));
  });
  let client: Client | undefined, host: Host | undefined, server: Server | undefined, priorCa: string[] | undefined;
  t.after(async () => {
    try {
      await client?.close();
      if (server?.listening) {
        server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve));
      }
      await host?.close();
    } finally {
      if (priorCa !== undefined) setDefaultCACertificates(priorCa);
      // These peer socket events are not remote-statement termination or a
      // Run/capacity ACK. The positive oracle requires the original final SQL
      // response and the Host's separate cleanup observation.
      const stopped = Promise.all([...state.sockets].map(socket =>
        new Promise<boolean>(resolve => socket.once('close', resolve))));
      if (provider.listening) await new Promise<Error | undefined>(resolve => provider.close(resolve));
      await stopped;
      assert.equal(state.sockets.size, 0);
    }
  });
  await new Promise<void>((resolve, reject) => {
    provider.once('error', reject); provider.listen(0, '127.0.0.1', resolve);
  });
  const apiOrigin = `https://127.0.0.1:${(provider.address() as AddressInfo).port}`;
  const siteKeys = generateKeyPairSync('ed25519');
  const credentialPrivateKeyPath = join(root, 'installed-credential.key');
  await writeFile(credentialPrivateKeyPath, siteKeys.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  const pair = keyPair ? generateKeyPairSync('rsa', {modulusLength: 2048}) : undefined;
  let originalToken: string | undefined;
  const site = {version: 'actql-installed-snowflake-site/0.1', apiOrigin,
    warehouse: 'ANALYTICS', role: 'READER', authenticationType: keyPair ? 'KEYPAIR_JWT' : 'OAUTH',
    credentialAuthorityId: 'installed-fixture', credentialKeyId: 'key', credentialPrivateKeyPath,
    environment: 'test', journalRoot: join(root, 'installed-journal'), namespaceId: 'installed-fixture',
    siteGeneration: 1, siteKey: 'installed-site',
    ...(keyPair ? {keyPair: {accountIdentifier: 'testorg-testaccount', user: 'operator',
      privateKeyEnvironment: 'ACTQL_SNOWFLAKE_TEST_KEY'}} : {tokenEnvironment: 'ACTQL_SNOWFLAKE_TEST_TOKEN'}),
    caPath: join(root, 'server.crt')};
  const siteProfilePath = join(root, 'installed-site.json');
  await writeFile(siteProfilePath, JSON.stringify(site));
  const metadataPath = join(root, 'installed-metadata.json');
  await writeFile(metadataPath, JSON.stringify({version: 'actql-snowflake-read-metadata/0.1',
    connectorId: 'snowflake', resource: 'usage_30d', database: 'PRODUCT', schema: 'USAGE',
    table: 'USAGE_30D', apiOrigin, bodies: [metadataBody().toString('base64')]}));
  const sourceProfilePath = join(root, 'installed-source.json');
  await writeFile(sourceProfilePath, JSON.stringify({version: 'actql-installed-snowflake-source/0.1',
    connectorId: 'snowflake', resource: 'usage_30d', database: 'PRODUCT', schema: 'USAGE', table: 'USAGE_30D',
    metadataPath, siteProfilePath, accountConfigurationWire: configuration.sourceAccountWire,
    limits: {...readLimits, maxRows: 3, maxTotalRows: 3, maxDescriptionBytes: 4096,
      maxDeclarationBytes: 200000, maxDeclarationNodes: 20000,
      ...(keyPair ? {maxSecretBytes: 4096} : {})},
    queryAliases: [configuration.alias]}));
  const keys = generateKeyPairSync('ed25519'), principal = userInfo().username, observations: [name: string, detail: unknown][] = [];
  const installation = {sourceProfilePath, retainedRelationOutput: true,
    resolveSourceSecret: async (context: {materialEnvironment?: string}) => {
      state.resolutions++;
      if (!keyPair) return state.secret;
      assert.equal(context.materialEnvironment, 'ACTQL_SNOWFLAKE_TEST_KEY');
      return pair!.privateKey.export({type: 'pkcs8', format: 'pem'});
    },
    authorization: {accountConfiguration: configuration.hostAccountWire,
      hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
        publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
      observe(name: string, detail: unknown) { observations.push([name, detail]); }}};
  try {
    if (entrance === 'Local') {
      client = await node.open({stateDir: join(root, 'public-host'), durability: 'durable', installation});
    } else {
      priorCa = getCACertificates('default'); setDefaultCACertificates([...priorCa, cert.toString('utf8')]);
      host = await httpHost.openInstalledRemoteHttpHost({...installation,
        directory: join(root, 'public-host'),
        authenticate: header => header === 'Bearer snowflake-public-test' ? principal : undefined});
      server = createServer({key, cert}, host.handler);
      await new Promise<void>((resolve, reject) => {
        server!.once('error', reject); server!.listen(0, '127.0.0.1', resolve);
      });
      client = await node.connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
        token: 'snowflake-public-test', durability: 'durable'});
    }
  } catch (failure) {
    const error = failure as Failure;
    t.diagnostic(JSON.stringify({initializationFailure: {code: error.code, message: error.message},
      cleanup: error.cleanupHandle?.status?.()}));
    if (error.cleanupHandle?.status?.().pending) t.after(async () => {
      await error.cleanupHandle!.retry();
      assert.equal(error.cleanupHandle!.status().pending, false);
    });
    throw error;
  }
  return {root, client: client!, state, observations, installation,
    ...(keyPair ? {assertOriginalCredential(entry: RequestEntry) {
      assert.equal(entry.headers['x-snowflake-authorization-token-type'], 'KEYPAIR_JWT');
      assert.match(entry.headers.authorization!, /^Bearer /u);
      const token = entry.headers.authorization!.slice(7);
      const parts = token.split('.');
      assert.equal(parts.length, 3);
      assert(verify('RSA-SHA256', Buffer.from(parts.slice(0, 2).join('.')),
        pair!.publicKey, Buffer.from(parts[2], 'base64url')));
      const claims = JSON.parse(Buffer.from(parts[1], 'base64url') as unknown as string);
      const fingerprint = createHash('sha256').update(pair!.publicKey.export(
        {type: 'spki', format: 'der'})).digest('base64');
      assert.equal(claims.sub, 'TESTORG-TESTACCOUNT.OPERATOR');
      assert.equal(claims.iss, `${claims.sub}.SHA256:${fingerprint}`);
      assert.equal(claims.exp - claims.iat, 3540);
      if (originalToken === undefined) originalToken = token;
      assert.equal(token, originalToken);
    }} : {})};
}
