// Private shared installation fixture; original Host/Site/Run Owners remain real.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from '../../../host-node/embedded-local.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {connect} from '../../../../packages/sdk/index.mjs';
import {installedSnowflakeFixture} from './installed-snowflake.fixture.mjs';

type TestScope = Parameters<typeof installedSnowflakeFixture>[0];
type LocalClient = Awaited<ReturnType<typeof connectEmbeddedLocal>>;
type PublicClient = Awaited<ReturnType<typeof connect>> | LocalClient;
type Host = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
type Failure = {name?: string; code?: string; message?: string; stack?: string; cause?: Failure;
  cleanupHandle?: {status(): {pending: boolean}; retry(): Promise<unknown>}};

export async function publicSnowflakeInstallation(t: TestScope) {
  const f = await installedSnowflakeFixture(t);
  const view = f.row.originals.declared.views[0];
  await writeFile(f.path, JSON.stringify({...f.profile, queryAliases: [{
    name: 'snowflake.usage_30d', sourceRef: view.source_ref,
    sourceViewContractCid: view.view_cid, schemaContractCid: view.carrier_schema_cid}]}));
  const keys = generateKeyPairSync('ed25519');
  const principal = userInfo().username;
  const observations: [name: string, detail: unknown][] = [];
  const authorization = {accountConfiguration: canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'snowflake-public-fixture',
    entries: [{entry_id: 'run-and-read', outcome: 'allow', exclusions: [],
      principal: {all: true}, connection: {all: true}, resource: {all: true},
      operation: {any_of: ['read', 'write']}}]}),
  hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
    publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
  observe(name: string, detail: unknown) { observations.push([name, detail]); }};
  const installation = {directory: join(f.root, 'public-host'), sourceProfilePath: f.path,
    resolveSourceSecret: f.options.credential.resolveSecret, authorization,
    retainedRelationOutput: true};
  return {...f, installation, observations};
}

export async function publicSnowflakeFixture(t: TestScope, entrance: 'Local' | 'HTTPS',
  installationFixture: typeof publicSnowflakeInstallation = publicSnowflakeInstallation) {
  const f = await installationFixture(t);
  const {installation, observations} = f;
  const principal = userInfo().username;
  let client: PublicClient | undefined, host: Host | undefined, server: Server | undefined,
    priorCa: string[] | undefined, endpoint: string | undefined;
  t.after(async () => {
    await client?.close();
    if (server?.listening) {
      server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve));
    }
    await host?.close();
    if (priorCa !== undefined) setDefaultCACertificates(priorCa);
  });
  try {
  if (entrance === 'Local') client = await connectEmbeddedLocal({
    mode: 'local', owner: 'local', durability: 'durable', installation});
  else {
    const [key, cert] = await Promise.all(['server.key', 'server.crt'].map(name => readFile(join(f.root, name))));
    priorCa = getCACertificates('default'); setDefaultCACertificates([...priorCa, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({...installation,
      authenticate: header => header === 'Bearer snowflake-public-test' ? principal : undefined});
    server = createServer({key, cert}, host.handler);
    await new Promise<void>((resolve, reject) => {server!.once('error', reject); server!.listen(0, '127.0.0.1', resolve);});
    endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    client = await connect({mode: 'remote', endpoint,
      token: 'snowflake-public-test', durability: 'durable'});
  }
  } catch (error) {
    const causes = [];
    for (let value = error as Failure | undefined; value && causes.length < 8; value = value.cause) {
      causes.push({name: value.name, code: value.code, message: value.message, stack: value.stack});
    }
    t.diagnostic(JSON.stringify({initializationFailure: causes,
      cleanup: (error as Failure).cleanupHandle?.status?.()}));
    if ((error as Failure).cleanupHandle?.status?.().pending) t.after(async () => {
      await (error as Failure).cleanupHandle!.retry();
      assert.equal((error as Failure).cleanupHandle!.status().pending, false);
    });
    throw error;
  }
  return {...f, client: client!, installation, observations,
    remote: endpoint === undefined ? undefined : Object.freeze({endpoint,
      token: 'snowflake-public-test', caPath: join(f.root, 'server.crt')})};
}
