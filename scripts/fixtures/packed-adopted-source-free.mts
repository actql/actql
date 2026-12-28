import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {guardReleaseSourcefreeIo} from './release-sourcefree-io.mjs';
import type {NodeConnectionOptions} from '@actql/node';
import type {IncomingMessage, ServerResponse} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {ServerOptions} from 'node:https';

type RemoteAuthorization = Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization'];
type InferEvidence = Parameters<typeof openInstalledRemoteHttpHost>[0]['inferEvidence'];
type Observe = NonNullable<RemoteAuthorization['observe']>;

export async function withPackedAdoptedSourceFree<T>(mode: 'local' | 'remote', directory: string,
  observe: Observe, use: (options: NodeConnectionOptions) => Promise<T>) {
  return withPackedAdoptedQueryHost(mode, directory, 'source-free-values', observe, use);
}

export async function withPackedAdoptedQueryHost<T>(mode: 'local' | 'remote', directory: string,
  realization: string, observe: Observe, use: (options: NodeConnectionOptions) => Promise<T>,
  guardProviderIo = false) {
  const config = {directory, realization, observe};
  const ingress = mode === 'local' ? {mode} : {mode, tls: {
    key: await readFile('remote.key'), cert: await readFile('remote.crt'),
  }};
  const guard = guardProviderIo ? guardReleaseSourcefreeIo() : undefined;
  try {
    const value = await withPackedAdoptedHost({...ingress, ...config,
      resolveSourceSecret: guard?.resolveSourceSecret}, options => {
      if (options.mode === 'remote') guard?.allowTransportOrigin(new URL(options.endpoint).origin);
      return use(options);
    });
    guard?.assertQuiet();
    return value;
  } finally {guard?.close();}
}

export async function withPackedAdoptedHost<T>({mode, directory, realization, observe, tls, resolveSourceSecret, decide, inferEvidence, beforeRequest, onHostCloseError}: {
  directory: string; realization: string; observe?: Observe; resolveSourceSecret?: () => never;
  decide?: RemoteAuthorization['decide'];
  inferEvidence?: InferEvidence;
  onHostCloseError?: (error: unknown) => void;
} & ({mode: 'local'; tls?: undefined; beforeRequest?: undefined} | {mode: 'remote'; tls: ServerOptions;
  beforeRequest?: (request: IncomingMessage, response: ServerResponse) => void | Promise<void>}),
use: (options: NodeConnectionOptions, closeHost?: () => Promise<void>) => Promise<T>) {
  if (mode === 'local') {
    const authorization = observe === undefined
      ? (decide === undefined ? undefined : {decide})
      : {observe, ...(decide === undefined ? {} : {decide})};
    return use({mode, owner: 'local', durability: 'durable',
      installation: {directory, ...(inferEvidence ? {inferEvidence} : {}), ...(authorization === undefined ? {} : {authorization}),
        ...(resolveSourceSecret === undefined ? {} : {resolveSourceSecret})}});
  }
  const account = await readFile(join(directory, 'source/account.json'));
  // Resolve the consumer's installed Host only when opening HTTPS.
  const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
  const host = await openInstalledRemoteHttpHost({directory, ...(inferEvidence ? {inferEvidence} : {}),
    ...(resolveSourceSecret === undefined ? {} : {resolveSourceSecret}), authorization: {
    principal: 'operator', connection: 'cli', realization,
    currentAccount: subject => subject === 'operator' ? account : undefined, observe,
    ...(decide === undefined ? {} : {decide}),
  }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
  const server = createServer(tls, beforeRequest === undefined ? host.handler : async (request, response) => {
    try {
      await beforeRequest(request, response);
      await host.handler(request, response);
    } catch (error) {
      response.destroy(error instanceof Error ? error : undefined);
    }
  });
  try {
    await new Promise<void>((done, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', done);
    });
    return await use({mode, durability: 'durable', token: 'fixture-token',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`}, async () => {await host.close();});
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) await new Promise<void>((done, reject) =>
        server.close(error => error ? reject(error) : done()));
    } finally {
      try {
        await host.close();
      } catch (error) {
        try { onHostCloseError?.(error); }
        catch { /* Keep the original close failure if reporting fails. */ }
        throw error;
      }
    }
  }
}

export function observeCommittedUnstartedRun(directory: string, reserved: boolean, observe: () => void) {
  const {prepare, exec} = DatabaseSync.prototype;
  const originalWrite = new WeakSet<DatabaseSync>();
  const journalPath = resolve(directory, 'state/client.sqlite3');
  DatabaseSync.prototype.prepare = function(sql) {
    const statement = prepare.call(this, sql);
    if (this.location() === journalPath && /^\s*(UPDATE|INSERT)\b/iu.test(sql)) {
      const run = statement.run;
      const database = this;
      statement.run = function(...values) {
        const result: ReturnType<typeof run> = Reflect.apply(run, this, values);
        if (values[0] === 'client_runs' && Number(result.changes) > 0) {
          const wire = values.findLast(value => value instanceof Uint8Array);
          if (wire !== undefined) {
            const record = JSON.parse(Buffer.from(wire).toString('utf8'));
            if (record.dispatch_reserved === reserved && !record.physical_start_claimed) originalWrite.add(database);
          }
        }
        return result;
      };
    }
    return statement;
  };
  DatabaseSync.prototype.exec = function(sql) {
    const result = exec.call(this, sql);
    if (sql === 'ROLLBACK') originalWrite.delete(this);
    if (sql === 'COMMIT' && originalWrite.delete(this)) observe();
    return result;
  };
  return () => {
    DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.exec = exec;
  };
}
