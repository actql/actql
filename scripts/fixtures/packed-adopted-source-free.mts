import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {NodeConnectionOptions} from '@actql/node';
import type {AddressInfo} from 'node:net';

type Observe = NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe']>;

export async function withPackedAdoptedSourceFree<T>(mode: 'local' | 'remote', directory: string,
  observe: Observe, use: (options: NodeConnectionOptions) => Promise<T>) {
  if (mode === 'local') {
    return use({mode, owner: 'local', durability: 'durable', installation: {directory, authorization: {observe}}});
  }
  const [account, key, cert] = await Promise.all([
    readFile(join(directory, 'source/account.json')), readFile('remote.key'), readFile('remote.crt'),
  ]);
  const host = await openInstalledRemoteHttpHost({directory, authorization: {
    principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: subject => subject === 'operator' ? account : undefined, observe,
  }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
  const server = createServer({key, cert}, host.handler);
  try {
    await new Promise<void>((done, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', done);
    });
    return await use({mode, durability: 'durable', token: 'fixture-token',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`});
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) await new Promise<void>((done, reject) =>
        server.close(error => error ? reject(error) : done()));
    } finally { await host.close(); }
  }
}
