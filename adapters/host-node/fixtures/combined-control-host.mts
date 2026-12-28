import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {Client} from '../../../packages/sdk/index.mjs';
import {createOwnedScratch} from '../../../scripts/owned-scratch.mjs';
import {fixtureCertificates} from '../../site-node/https-exchange-fixture.mjs';
import {adoptValuesHost} from './adopted-values-host.mjs';
import {prepareSourceNodeClient} from './source-node-client.mjs';

export const {connect: connectLocal} = await prepareSourceNodeClient();
const {connect} = await import('../../../packages/sdk/index.mjs');
const {openInstalledRemoteHttpHost} = await import('../../../packages/local-node/http-host.mjs');
const sitePrincipal = 'operator';
const siteConnection = 'cli';

export function controlScratch(t: TestContext) {
  return createOwnedScratch({parent: tmpdir(), prefix: 'combined-public-control-', label: t.name});
}

export async function openCombinedControl(t: TestContext, mode: 'local' | 'remote', original?: {
  scratch: Awaited<ReturnType<typeof controlScratch>>; accountFile: string; realization: string;
  observe?: Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe'];
  decide?: Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['decide'];
  currentAccount?: Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['currentAccount'];
  hostCapacityPolicy?: Parameters<typeof openInstalledRemoteHttpHost>[0]['hostCapacityPolicy'];
}) {
  const scratch = original?.scratch ?? await controlScratch(t);
  const directory = join(scratch.path, 'host');
  const accountFile = original?.accountFile ?? await adoptValuesHost(directory,
    {resultNames: ['answer'], cancellation: true});
  if (mode === 'local') {
    const observe = original?.observe;
    const decide = original?.decide;
    const client = await connectLocal({mode, owner: mode, installation: {
      directory, ...(decide !== undefined ? {authorization: {observe, decide}} :
        observe === undefined ? {} : {authorization: {observe}}),
    }});
    t.after(() => client.close());
    return {client, directory, passed: () => scratch.passed()};
  }
  const certificates = await fixtureCertificates(scratch.path);
  const trust = getCACertificates('default');
  setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Client | undefined;
  t.after(async () => {
    try {
      await client?.close();
    } finally {
      if (server) {
        server.closeAllConnections();
        await new Promise<void>(resolve => server!.close(() => resolve()));
      }
      try {await host?.close();} finally {setDefaultCACertificates(trust);}
    }
  });
  const account = await readFile(accountFile);
  host = await openInstalledRemoteHttpHost({directory,
    ...(original?.hostCapacityPolicy === undefined ? {} : {hostCapacityPolicy: original.hostCapacityPolicy}),
    authorization: {principal: sitePrincipal, connection: siteConnection,
      realization: original?.realization ?? 'source-free-values',
      currentAccount: original?.currentAccount ?? (principal => principal === sitePrincipal ? account : undefined),
      observe: original?.observe, decide: original?.decide},
    authenticate: header => {
      if (header === 'Bearer combined-control') return sitePrincipal;
      if (header === 'Bearer another-control-principal') return 'another-control-principal';
      return undefined;
    }});
  server = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
  await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  assert.ok(address !== null && typeof address === 'object');
  const endpoint = `https://127.0.0.1:${address.port}/`;
  client = await connect({mode, endpoint, token: 'combined-control'});
  return {client, directory, endpoint, passed: () => scratch.passed()};
}
