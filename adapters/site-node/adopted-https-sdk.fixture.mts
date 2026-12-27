import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {TestContext} from 'node:test';
import {pathToFileURL} from 'node:url';
import {fixtureCertificates} from './https-exchange-fixture.mjs';

export async function openAdoptedHttpsSdk(t: TestContext, resolveInstalled: NodeJS.RequireResolve,
  bearer: string, fixture: {
    scratch: string;
    directory: string;
    realization: 'row-source-acquired' | 'source-free-values';
    account: Uint8Array;
    resolveSourceSecret?: () => Promise<string>;
    resolveEffectSecret?: () => Promise<string>;
  }) {
  const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
  const tls = await fixtureCertificates(fixture.scratch);
  const previous = getCACertificates('default');
  const host = await openInstalledRemoteHttpHost({directory: fixture.directory,
    authenticate: header => header === 'Bearer ' + bearer ? 'operator' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization: fixture.realization,
      currentAccount: principal => principal === 'operator' ? fixture.account : undefined},
    resolveSourceSecret: fixture.resolveSourceSecret, resolveEffectSecret: fixture.resolveEffectSecret});
  const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
  let stopped = false;
  const stop = async () => {
    if (stopped) return;
    try {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
      await host.close();
      stopped = true;
    } finally {
      setDefaultCACertificates(previous);
    }
  };
  t.after(stop);
  setDefaultCACertificates([...previous, tls.ca.toString('utf8')]);
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const endpoint = 'https://127.0.0.1:' + (server.address() as AddressInfo).port + '/';
  const client = await connect({mode: 'remote', endpoint, token: bearer, durability: 'durable'});
  return {client, stop, endpoint, bearer, tls};
}
