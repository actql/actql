import {readFile} from 'node:fs/promises';
import {randomBytes} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {ClientError} from '@actql/sdk';
import {connectInProcess} from '@actql/sdk/host-port';

type DuckDB = typeof import('../../adapters/connectors/duckdb/node/native-runtime.mjs');
type DuckDBHost = Awaited<ReturnType<DuckDB['loadDuckDBNativeRuntime']>>['host'];

type Options = Parameters<typeof import('./index.d.ts').connect>[0];
type MoonResult<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: Issue}>;
type HostPort = {
  clientAdmitInstalledLocalOptions(options: unknown): MoonResult<unknown, Readonly<{_0: string; _1: string}>>;
  clientOpenInstalledLocalSdk(root: string, artifact: string, state: string, operatorHome: string,
    profile: unknown, filesystem: unknown, crypto: unknown, openJournal: unknown): MoonResult<unknown>;
  clientCloseInstalledLocalRuntime(host: unknown): MoonResult<unknown>;
  clientInstalledLocalConnect(host: unknown, workspace: string, now: number): MoonResult<string>;
  clientInstalledLocalSubmit(host: unknown, request: string, now: number,
    read: (limits: string) => ReturnType<DuckDBHost['bindCooperativeDuckDBRead']>,
    compute: (limits: string) => ReturnType<DuckDBHost['bindCooperativeDuckDBCompute']>): Promise<MoonResult<string>>;
  clientInstalledLocalLookupSubmission(host: unknown, request: string, now: number): MoonResult<string, string>;
  clientInstalledLocalAttach(host: unknown, request: string): MoonResult<string>;
  clientInstalledLocalRead(host: unknown, request: string,
    write: (bytes: Uint8Array) => Promise<boolean>, finish: () => Promise<boolean>,
    now: () => number, cancelled: () => boolean): Promise<MoonResult<void>>;
  clientCloseInstalledLocalSdk(host: unknown): Promise<MoonResult<void>>;
};
type LocalIo = {
  nodeLocalFilesystem(): unknown;
  nodeLocalCrypto(): unknown;
  openNodeLocalJournal: unknown;
};
type ResultFrames = typeof import('../../adapters/host-node/in-process-result.mjs');

function requireHostReply<T>(reply: MoonResult<T>, code: string): T {
  if (reply.$tag === 1) return reply._0;
  throw new ClientError(code, {cause: reply._0});
}

export async function connectSharedLocal(options: Options) {
  const runtime = new URL('./_build/native/local-runtime/', import.meta.url);
  const core = new URL('./_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
    import.meta.url);
  const disk = new URL('./_build/js/release/build/platform_node/local_filesystem/local_filesystem.js',
    import.meta.url);
  const frames = new URL('./adapters/host-node/in-process-result.mjs', import.meta.url);
  const duckdb = new URL('./adapters/connectors/duckdb/node/native-runtime.mjs', import.meta.url);
  const {instantiate}: {instantiate: (inputs: {hashSeed: number}) => HostPort} = await import(core.href);
  const host = instantiate({hashSeed: randomBytes(4).readInt32LE()});
  const selected = host.clientAdmitInstalledLocalOptions(options);
  if (selected.$tag === 0) {
    const {_0: code, _1: field} = selected._0;
    throw new ClientError(code, {cause: field});
  }
  const directory = resolve(options.installation?.directory ?? process.env.ACTQL_LOCAL_STATE_DIR ??
    resolve(homedir(), '.actql-node'));
  const [io, artifact, {authorizedLocalResultFrames}]: [LocalIo, string, ResultFrames] = await Promise.all([
    import(disk.href), readFile(new URL('artifact.json', runtime), 'utf8'), import(frames.href),
  ]);
  const original = requireHostReply(host.clientOpenInstalledLocalSdk(fileURLToPath(runtime).replace(/\/$/u, ''),
    artifact, directory, homedir(), selected._0, io.nodeLocalFilesystem(), io.nodeLocalCrypto(), io.openNodeLocalJournal),
    'LocalHostOpeningUnavailable');
  try {
    const {mode, runtime, durability, consentRefs} = options;
    let maxRowBytes: number;
    return await connectInProcess({mode, owner: 'local', runtime, durability, consentRefs}, {
      async perform(operation, request, signal) {
        if (operation === 'connect') {
          const reply = host.clientInstalledLocalConnect(original, request.connection.workspaceId ?? '', Date.now());
          const profile = JSON.parse(requireHostReply(reply, 'ClientConnectionDenied'));
          maxRowBytes = profile.limits.maxRowWireBytes;
          return profile;
        }
        if (operation === 'submit-intent') {
          const load = async () => {
            const runtime: DuckDB = await import(duckdb.href);
            return (await runtime.loadDuckDBNativeRuntime()).host;
          };
          const reply = await host.clientInstalledLocalSubmit(original, JSON.stringify(request), Date.now(),
            limits => async (...args) =>
              (await load()).bindCooperativeDuckDBRead(JSON.parse(limits), signal)(...args),
            limits => async (...args) =>
              (await load()).bindCooperativeDuckDBCompute(JSON.parse(limits), signal)(...args));
          return JSON.parse(requireHostReply(reply, 'ClientHostFailure'));
        }
        if (operation === 'lookup-submission') {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalLookupSubmission(original, JSON.stringify(request), Date.now());
          if (reply.$tag === 0) throw new ClientError(reply._0);
          return JSON.parse(reply._0);
        }
        if (operation === 'attach') {
          const reply = host.clientInstalledLocalAttach(original, JSON.stringify(request));
          return JSON.parse(requireHostReply(reply, 'RunAccessDenied'));
        }
        if (operation === 'read') {
          return authorizedLocalResultFrames(async (input, sink, deliverySignal) => {
            const reply = await host.clientInstalledLocalRead(original, JSON.stringify(input),
              async bytes => {
                try { await sink.write(bytes); return true; } catch { return false; }
              },
              async () => {
                try { await sink.finish(); return true; } catch { return false; }
              },
              Date.now, () => deliverySignal?.aborted ?? false);
            requireHostReply(reply, 'ResultReadFailed');
          }, request, signal, {maxRowBytes});
        }
        throw new ClientError('ClientExecutionProfileUnsupported');
      },
      async close() {
        requireHostReply(await host.clientCloseInstalledLocalSdk(original), 'ClientDispatchCleanupPending');
      },
    });
  } catch (cause) {
    requireHostReply(host.clientCloseInstalledLocalRuntime(original), 'ClientDispatchCleanupPending');
    throw cause;
  }
}
