import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {AddressInfo} from 'node:net';
import {connect, type RunReference} from '../../../../packages/sdk/index.mjs';
import {openInstalledRemoteHttpHost} from '../../../host-node/embedded-local.mjs';

type Client = Awaited<ReturnType<typeof connect>>;
type Execution = Awaited<ReturnType<Client['attach']>>;
type RunState = Awaited<ReturnType<Execution['status']>>;
type Rows = Awaited<ReturnType<ReturnType<Execution['result']>['all']>>;
export type ColdSavedInput = Readonly<{
  directory: string; effectProfilePath: string;
  authorization: Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization'];
  key: string; cert: string; owner: string; ref: RunReference; readResult: boolean;
}>;
export type ColdSavedReceipt = Readonly<{
  pid: number; runId: RunState['run_id']; status: RunState['status']; rows: Rows | undefined;
  nextAction: RunState['next_action'];
  firstClose: true;
}>;

const [input] = await once(process, 'message') as [ColdSavedInput];
const {directory, effectProfilePath, authorization, key, cert, owner, ref, readResult} = input;
setDefaultCACertificates([...getCACertificates('default'), cert]);
const host = await openInstalledRemoteHttpHost({directory, effectProfilePath,
  authenticate: header => header === 'Bearer owner-token' ? owner : undefined,
  resolveEffectSecret: async () => 'test-only-token', authorization});
const server = createServer({key, cert}, host.handler);
let client: Client | undefined;
let outcome: Omit<ColdSavedReceipt, 'firstClose'> | undefined;
let primary: unknown;
try {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
    token: 'owner-token', durability: 'durable'});
  const original = await client.attach(ref);
  assert.deepEqual(original.ref, ref);
  const state = await original.status();
  const rows = readResult ? await original.result('answer').all() : undefined;
  outcome = {pid: process.pid, runId: state.run_id, status: state.status, nextAction: state.next_action, rows};
} catch (error) {
  primary = error;
} finally {
  for (const close of [
    () => client?.close(),
    () => {
      server.closeAllConnections();
      if (server.listening) {
        return new Promise<void>((resolve, reject) => server.close(error =>
          error ? reject(error) : resolve()));
      }
    },
    () => host.close(),
  ]) {
    try { await close(); } catch (error) { primary ??= error; }
  }
}
if (primary) throw primary;
await new Promise<void>((resolve, reject) => process.send!({...outcome, firstClose: true},
  error => error ? reject(error) : resolve()));
process.disconnect!();
