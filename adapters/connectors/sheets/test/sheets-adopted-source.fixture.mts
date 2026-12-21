import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {connect as openLocal} from '@actql/node';
import {connect as openRemote} from '@actql/sdk';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {OpenPublishedSheetsSource} from './sheets-public-acceptance.fixture.mjs';

export function createPublishedSheetsSourceOpener(adopter: string | undefined): OpenPublishedSheetsSource {
  return async ({root, profilePath, profile, site, sourceConnection, principal, resolveSourceSecret, observe, local, tls}) => {
    assert(adopter && isAbsolute(adopter), 'Sheets Source requires the checkout adoption helper');
    const packageDirectory = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
    const directory = join(root, 'adopted');
    const realization = 'row-source-acquired';
    const input = join(root, 'source-adoption.json');
    await writeFile(input, JSON.stringify({
      directory, profilePath, packageDirectory, profile, site, sourceConnection, realization,
      principal, principalId: principal, siteFile: 'site.json', resources: ['rows'], results: ['answer'],
      artifactDirectory: join(packageDirectory, '_build/local-runtime'),
    }), {flag: 'wx', mode: 0o600});
    const {stdout: account} = await promisify(execFile)(process.execPath, [adopter, input],
      {encoding: 'buffer', timeout: 20_000, maxBuffer: 1_048_576});
    if (local) {
      const client = await openLocal({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory, resolveSourceSecret, authorization: {observe}}});
      return {client, close: () => client.close()};
    }
    const host = await openInstalledRemoteHttpHost({
      directory, resolveSourceSecret,
      authenticate: header => header === 'Bearer owner-token' ? principal : undefined,
      authorization: {principal, connection: 'cli', realization,
        currentAccount: selected => selected === principal ? account : undefined, observe},
    });
    const server = createServer(tls, host.handler);
    const closeHost = async () => {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
      await host.close();
    };
    try {
      await new Promise<void>((resolve, reject) => {
        server.once('error', reject);
        server.listen(0, '127.0.0.1', resolve);
      });
      const client = await openRemote({mode: 'remote', durability: 'durable', token: 'owner-token',
        endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`});
      return {client, close: async () => {
        try { await client.close(); }
        finally { await closeHost(); }
      }};
    } catch (error) {
      await closeHost();
      throw error;
    }
  };
}
