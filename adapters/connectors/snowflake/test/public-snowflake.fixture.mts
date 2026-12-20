// Private shared installation fixture; original Host/Site/Run Owners remain real.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../../../packages/sdk/index.mjs';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {installedSnowflakeFixture} from './installed-snowflake.fixture.mjs';

type TestScope = Parameters<typeof installedSnowflakeFixture>[0];
type PublicClient = Awaited<ReturnType<typeof connect>>;
type Host = Awaited<ReturnType<typeof import('@actql/local-node/http-host')['openInstalledRemoteHttpHost']>>;
type KeyPair = {accountIdentifier: string; user: string; privateKeyEnvironment: string};
type FixtureOptions = {keyPair: KeyPair;
  resolveSourceSecret: NonNullable<InstalledRemoteHostOptions['resolveSourceSecret']>};
type Failure = {name?: string; code?: string; message?: string; stack?: string; cause?: Failure;
  cleanupHandle?: {status(): {pending: boolean}; retry(): Promise<unknown>}};

async function publicSnowflakeInstallation(t: TestScope, options?: FixtureOptions) {
  const f = await installedSnowflakeFixture(t);
  const view = f.row.originals.declared.views[0];
  const {tokenEnvironment, ...siteBase} = f.site;
  const site = options === undefined ? f.site : {...siteBase,
    authenticationType: 'KEYPAIR_JWT', keyPair: options.keyPair};
  const limits = options === undefined ? f.profile.limits : {...f.profile.limits, maxSecretBytes: 4096};
  const profile = {...f.profile, limits, queryAliases: [{
    name: 'snowflake.usage_30d', sourceRef: view.source_ref,
    sourceViewContractCid: view.view_cid, schemaContractCid: view.carrier_schema_cid}]};
  await Promise.all([writeFile(f.path, JSON.stringify(profile)),
    writeFile(f.siteProfilePath, JSON.stringify(site))]);
  const resolveSourceSecret = options?.resolveSourceSecret ?? f.options.credential.resolveSecret;
  const selected = await f.load({resolveSecret: resolveSourceSecret});
  const environment = selected.environmentWire;
  await selected.close();
  const directory = join(f.root, 'public-host');
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({directory, profile, site, environment, realization,
    sourceConnection: 'snowflake:snowflake', resources: ['usage_30d'], results: ['usage']});
  const observations: [name: string, detail: unknown][] = [];
  const observe = (name: string, detail: unknown) => {observations.push([name, detail]);};
  return {...f, directory, realization, account, resolveSourceSecret, observe, observations};
}

export async function publicSnowflakeFixture(t: TestScope, entrance: 'Local' | 'HTTPS',
  options?: FixtureOptions) {
  const f = await publicSnowflakeInstallation(t, options);
  const {directory, resolveSourceSecret, realization, account, observe} = f;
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
  if (entrance === 'Local') {
    const {connect: connectLocal} = await import('@actql/node');
    client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, resolveSourceSecret, authorization: {observe}}});
  }
  else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const [key, cert] = await Promise.all(['server.key', 'server.crt'].map(name => readFile(join(f.root, name))));
    priorCa = getCACertificates('default'); setDefaultCACertificates([...priorCa, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret,
      authenticate: header => header === 'Bearer snowflake-public-test' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization,
        currentAccount: principal => principal === 'operator' ? account : undefined, observe}});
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
  return {...f, client: client!,
    remote: endpoint === undefined ? undefined : Object.freeze({endpoint,
      token: 'snowflake-public-test', caPath: join(f.root, 'server.crt')})};
}
