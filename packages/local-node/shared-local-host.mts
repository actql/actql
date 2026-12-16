import {readFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {ClientError} from '@actql/sdk';
import {connectInProcess} from '@actql/sdk/host-port';

type Options = Parameters<typeof import('./index.d.ts').connect>[0];
type MoonResult<T> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: unknown}>;
type HostPort = {
  clientOpenInstalledLocalSdk(root: string, artifact: string, state: string,
    filesystem: unknown, crypto: unknown, openJournal: unknown): MoonResult<unknown>;
  clientCloseInstalledLocalRuntime(host: unknown): MoonResult<unknown>;
  clientInstalledLocalConnect(host: unknown, workspace: string, now: number): MoonResult<string>;
};
type LocalIo = {
  nodeLocalFilesystem(): unknown;
  nodeLocalCrypto(): unknown;
  openNodeLocalJournal: unknown;
};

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
  const [host, io, artifact]: [HostPort, LocalIo, string] = await Promise.all([
    import(core.href), import(disk.href), readFile(new URL('artifact.json', runtime), 'utf8'),
  ]);
  const directory = resolve(options.installation?.directory ?? process.env.ACTQL_LOCAL_STATE_DIR ??
    resolve(homedir(), '.actql-node'));
  const original = requireHostReply(host.clientOpenInstalledLocalSdk(fileURLToPath(runtime).replace(/\/$/u, ''),
    artifact, directory, io.nodeLocalFilesystem(), io.nodeLocalCrypto(), io.openNodeLocalJournal),
    'LocalHostOpeningUnavailable');
  try {
    const {mode, runtime, durability, consentRefs} = options;
    return await connectInProcess({mode, owner: 'local', runtime, durability, consentRefs}, {
      async perform(operation, request) {
        if (operation === 'connect') {
          const reply = host.clientInstalledLocalConnect(original, request.connection.workspaceId ?? '', Date.now());
          return JSON.parse(requireHostReply(reply, 'ClientConnectionDenied'));
        }
        throw new ClientError('ClientExecutionProfileUnsupported');
      },
      async close() {
        requireHostReply(host.clientCloseInstalledLocalRuntime(original), 'ClientDispatchCleanupPending');
      },
    });
  } catch (cause) {
    requireHostReply(host.clientCloseInstalledLocalRuntime(original), 'ClientDispatchCleanupPending');
    throw cause;
  }
}
