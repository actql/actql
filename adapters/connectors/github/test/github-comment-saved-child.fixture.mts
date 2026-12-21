import assert from 'node:assert/strict';
import {once} from 'node:events';
import {readFile} from 'node:fs/promises';
import {openInstalledRemoteHttpHost as openAdoptedHttpHost} from '@actql/local-node/http-host';
import {connect as connectLocal} from '@actql/node';
import {createServer} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {AddressInfo} from 'node:net';
import {connect, type RunReference} from '../../../../packages/sdk/index.mjs';

const observer = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {observeCombinedRunJournal, registerSqliteOpenRecorder} = await import(observer.href);
const sqliteRecorder = registerSqliteOpenRecorder();
const {openInstalledRemoteHttpHost} = await import('../../../host-node/embedded-local.mjs');

type Client = Awaited<ReturnType<typeof connect>>;
type Execution = Awaited<ReturnType<Client['attach']>>;
type RunState = Awaited<ReturnType<Execution['status']>>;
type Rows = Awaited<ReturnType<ReturnType<Execution['result']>['all']>>;
type Observations = Awaited<ReturnType<Execution['observeOwners']>>;
export type ColdSavedInput = Readonly<{
  directory: string;
  key: string; cert: string; ref: RunReference; readResult: boolean;
  observeOwners?: boolean;
}> & (Readonly<{adopted: {principal: string; connection: string; realization: string; accountPath: string;
  transport?: 'local' | 'https'}}>
  | Readonly<{effectProfilePath: string; owner: string;
    authorization: Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization'];
    hostCapacityPolicy?: Parameters<typeof openInstalledRemoteHttpHost>[0]['hostCapacityPolicy'];
  }>);
export type ColdSavedReceipt = Readonly<{
  pid: number; runId: RunState['run_id']; status: RunState['status']; rows: Rows | undefined;
  resultAvailable: RunState['result_available'];
  nextAction: RunState['next_action'];
  observations?: Readonly<{first: Observations; next: Observations; changed: Observations}>;
  firstClose: true;
  journal?: Readonly<{combined: number; legacy: number}>;
}>;

const [input] = await once(process, 'message') as [ColdSavedInput];
const {directory, key, cert, ref, readResult} = input;
const observeJournal = input.observeOwners ? observeCombinedRunJournal(directory) : undefined;
setDefaultCACertificates([...getCACertificates('default'), cert]);
const resolveSecret = async () => 'test-only-token';
const owner = 'adopted' in input ? input.adopted.principal : input.owner;
const authenticate = (header: string | undefined) => header === 'Bearer owner-token' ? owner : undefined;
async function openHost() {
  if ('adopted' in input) {
    const {principal, connection, realization, accountPath} = input.adopted;
    const account = await readFile(accountPath);
    return openAdoptedHttpHost({directory, resolveSourceSecret: resolveSecret,
      authenticate,
      authorization: {principal, connection, realization,
        currentAccount: subject => subject === principal ? account : undefined}});
  }
  return openInstalledRemoteHttpHost({directory, effectProfilePath: input.effectProfilePath,
    authenticate,
    resolveEffectSecret: resolveSecret, authorization: input.authorization, hostCapacityPolicy: input.hostCapacityPolicy});
}
const local = 'adopted' in input && input.adopted.transport === 'local';
const host = local ? undefined : await openHost();
const server = host === undefined ? undefined : createServer({key, cert}, host.handler);
let client: Client | undefined;
let outcome: Omit<ColdSavedReceipt, 'firstClose' | 'journal'> | undefined;
let primary: unknown;
try {
  if (server === undefined) {
    client = await connectLocal({mode: 'local', durability: 'durable',
      installation: {directory, resolveEffectSecret: resolveSecret}});
  } else {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'owner-token', durability: 'durable'});
  }
  const original = await client.attach(ref);
  assert.deepEqual(original.ref, ref);
  const state = await original.status();
  const rows = readResult ? await original.result('answer').all() : undefined;
  let observations: ColdSavedReceipt['observations'];
  if (input.observeOwners) {
    const first = await original.observeOwners({maxEntries: 1});
    const cursors = first.owners.flatMap(view =>
      view.owner === 'effect' && view.kind === 'observed' && view.history.kind === 'page' && view.history.cursor
        ? [view.history.cursor] : []);
    assert.equal(cursors.length, 1, 'one Effect history cursor');
    const cursor = cursors[0]!;
    const next = await original.observeOwners({cursors, maxEntries: 2});
    const changed = await original.observeOwners({cursors: [{...cursor, value: cursor.value + 'x'}]});
    observations = {first, next, changed};
  }
  outcome = {pid: process.pid, runId: state.run_id, status: state.status,
    resultAvailable: state.result_available, nextAction: state.next_action, rows, observations};
} catch (error) {
  primary = error;
} finally {
  for (const close of [
    () => client?.close(),
    () => {
      server?.closeAllConnections();
      if (server?.listening) {
        return new Promise<void>((resolve, reject) => server.close(error =>
          error ? reject(error) : resolve()));
      }
    },
    () => host?.close(),
  ]) {
    try { await close(); } catch (error) { primary ??= error; }
  }
}
if (primary) throw primary;
const journal = observeJournal?.();
sqliteRecorder.deregister();
await new Promise<void>((resolve, reject) => process.send!({...outcome, firstClose: true, journal},
  error => error ? reject(error) : resolve()));
process.disconnect!();
