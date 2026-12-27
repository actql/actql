import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {setImmediate as yieldImmediate, setTimeout as sleep} from 'node:timers/promises';
import {types as nodeTypes} from 'node:util';
import {ClientError} from '@actql/sdk';
import {openInstalledSdkHost} from './adapters/host-common/installed-sdk-port.mjs';
import {requireInstalledHostOperation} from './adapters/host-common/runtime-result.mjs';
import type {InstalledProjectDirectoryAbi} from '../../adapters/host-node/installed-project-directory.mjs';
import type {RootFileWriterRuntime} from '../../adapters/connectors/local/site/root-filesystem-write.mjs';
import type {HostDecider, RestConnectorOptions} from './index.js';
import type {InstalledRuntimeOpening} from '../../adapters/host-node/installed-host-cleanup.mjs';

type RegisteredSdk = typeof import('../../adapters/host-node/verified-model-sdk.mjs');
type RegisteredSdkInstallation = Awaited<ReturnType<RegisteredSdk['loadSharedRegisteredSdkInstallation']>>;
type RegisteredSdkAttempt = ReturnType<RegisteredSdkInstallation['prepare']>;
type RegisteredSdkProjection = Readonly<{_0: string; _1: string; _2: string}>;
type RegisteredSdkPhysicalLimits = Readonly<{
  request_bytes: number; response_bytes: number; chunk_bytes: number; chunks: number; header_bytes: number;
  request_header_count: number; response_headers: readonly string[];
}>;

type InstalledEngineLoader = import('../../adapters/host-node/configured-https-host.mjs').InstalledEngineLoader;
type ModelHttp = typeof import('../../adapters/host-node/original-model-http-transport.mjs');

type InstalledSite = typeof import('../../adapters/host-node/installed-site-initialization.mjs');
type OpenBundleJournal = import('../../adapters/host-node/outbound-site-gateway.mjs').OpenBundleJournal;
type Options = Parameters<typeof import('./index.d.ts').connect>[0];
type MoonResult<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: Issue}>;
type RestPageDecoder = (rowsJson: string) => string | undefined;
type InstalledRestPageDecoder = (rowsJson: string, received: (rowsJson: string) => void) => void;
type OptionAdmission = {
  clientAdmitInstalledLocalOptions(options: unknown, isProxy: (value: unknown) => boolean):
    MoonResult<unknown, Readonly<{_0: string; _1: string}>>;
};

export function admitInstalledNodeOptions(host: OptionAdmission, options: unknown) {
  return host.clientAdmitInstalledLocalOptions(options, nodeTypes.isProxy);
}

type RegisteredSdkPort = Parameters<RegisteredSdk['loadSharedRegisteredSdkInstallation']>[2] & {
  clientInstalledLocalRegisteredSdkSelected(options: unknown): boolean;
  clientInstalledLocalRegisteredSdkRouteMatches(admission: unknown, selector: string, modelId: string,
    apiMode: string, endpoint: string): boolean;
  clientInstallLocalRegisteredSdk(host: unknown, providerOriginal: (id: string) => string | undefined, prepare: (provider: string, selector: string,
    credential: string, admission: unknown, projection: RegisteredSdkProjection, generation: unknown,
    limits: RegisteredSdkPhysicalLimits) => RegisteredSdkAttempt | undefined): boolean;
};

type HostPort = import('../../adapters/host-common/installed-sdk-port.mjs').InstalledSdkOperations &
  RegisteredSdkPort & OptionAdmission & import('../../adapters/host-node/installed-site-initialization.mjs').InstalledSiteAbi &
  InstalledProjectDirectoryAbi & {
  clientOpenInstalledLocalSdk(root: string, artifact: string, state: string, operatorHome: string,
    profile: unknown, filesystem: unknown, crypto: unknown, openJournal: unknown, now: () => number, projectDirectory: string): InstalledRuntimeOpening<unknown>;
  clientConfigureInstalledProjectRest(host: unknown, projectDirectory: string,
    select: (connection: string, receive: (decoder: InstalledRestPageDecoder) => void) => void):
    Promise<MoonResult<boolean, string>>;
};
type ProjectDirectory = typeof import('../../adapters/host-node/installed-project-directory.mjs');
type LocalIo = RootFileWriterRuntime & {
  nodeLocalFilesystem(openLinuxAdvisoryDescriptor:
    (path: string, directory: boolean, shared: boolean) => number,
    writePort: ReturnType<ProjectDirectory['installedProjectFileWritePort']>): unknown;
  nodeLocalCrypto(): unknown;
  openNodeLocalJournal: OpenBundleJournal;
  openNodeConfiguredHttpsJournal: unknown;
};
type ResultFrames = typeof import('../../adapters/host-node/in-process-result.mjs');

type HostComponent = typeof import('../../adapters/host-node/installed-host-component.mjs');

export async function loadInstalledNodeHostAbi<Host>() {
  const boundary = new URL('./adapters/host-node/installed-host-component.mjs', import.meta.url);
  const {instantiateInstalledNodeHost}: HostComponent = await import(boundary.href);
  return instantiateInstalledNodeHost<Host>();
}

export function loadInstalledNodeEngine(signal?: AbortSignal): InstalledEngineLoader {
  return async registration => {
    const url = new URL('./adapters/connectors-builtin/physical-engines.generated.mjs', import.meta.url);
    const {loadPhysicalEngine}: typeof import('../../adapters/connectors-builtin/physical-engines.generated.mjs') =
      await import(url.href);
    return loadPhysicalEngine(registration, signal);
  };
}

export async function loadInstalledNodeRuntimeOriginals() {
  const disk = new URL('./_build/js/release/build/platform_node/local_filesystem/local_filesystem.js',
    import.meta.url);
  const {openLocalAdvisoryLock, readNodeLocalRuntime} = await import(
    new URL('./adapters/host-node/local-files-native.mjs', import.meta.url).href) as
    typeof import('../../adapters/host-node/local-files-native.mjs');
  const directory = new URL('./adapters/host-node/installed-project-directory.mjs', import.meta.url);
  const [io, original, project]: [LocalIo, Awaited<ReturnType<typeof readNodeLocalRuntime>>, ProjectDirectory] =
    await Promise.all([
      import(disk.href), readNodeLocalRuntime(), import(directory.href),
  ]);
  const filesystem = io.nodeLocalFilesystem(openLocalAdvisoryLock, project.installedProjectFileWritePort(io));
  return {...original, io, filesystem};
}

export const prepareInstalledNodeModelHttp: ModelHttp['prepareInstalledModelHttp'] = async (...args) => {
  const url = new URL('./adapters/host-node/original-model-http-transport.mjs', import.meta.url);
  const transport: ModelHttp = await import(url.href);
  return transport.prepareInstalledModelHttp(...args);
};

function selectedRestConnectors(options: RestConnectorOptions | undefined) {
  if (options === undefined) return undefined;
  const decoders = new Map<string, RestPageDecoder>();
  const read = options.decodePage ?? {};
  for (const [connection, field] of Object.entries(Object.getOwnPropertyDescriptors(read))) {
    const decode = field.value as ((rowsJson: string) => unknown) | undefined;
    if (decode === undefined) continue;
    if (nodeTypes.isAsyncFunction(decode) || nodeTypes.isProxy(decode)) {
      throw new ClientError('InvalidInstalledHostOptions', {cause: 'restConnectors.decodePage'});
    }
    decoders.set(connection, rowsJson => {
      try {
        const rows = decode(rowsJson);
        if (typeof rows === 'string') return rows;
        if (nodeTypes.isPromise(rows)) void Promise.prototype.then.call(rows, undefined, () => undefined);
      } catch {
        return undefined;
      }
      return undefined;
    });
  }
  return {
    directory: options.projectDirectory === undefined ? '' : resolve(options.projectDirectory),
    select(connection: string, receive: (decoder: InstalledRestPageDecoder) => void) {
      const decode = decoders.get(connection);
      if (decode !== undefined) receive((rows, projected) => {
        const result = decode(rows);
        if (result !== undefined) projected(result);
      });
    },
  };
}

export async function installRegisteredNodeSdk(host: RegisteredSdkPort, original: unknown,
  selected: unknown, configuration: object | undefined) {
  const registeredSdk = new URL('./adapters/host-node/verified-model-sdk.mjs', import.meta.url);
  if (host.clientInstalledLocalRegisteredSdkSelected(selected)) {
    const loader: RegisteredSdk = await import(registeredSdk.href);
    const registrations = Object.getOwnPropertyDescriptor(configuration!, 'modelSdkRegistrations')!.value;
    const llm = Object.getOwnPropertyDescriptor(configuration!, 'llm')!.value as object;
    const transport = Object.getOwnPropertyDescriptor(llm, 'transport')!.value;
    const installation = await loader.loadSharedRegisteredSdkInstallation(registrations, transport, host);
    const route = Object.freeze({
      clientProgramAdmittedStructuredSdkRouteMatches: host.clientInstalledLocalRegisteredSdkRouteMatches,
    });
    if (!host.clientInstallLocalRegisteredSdk(original, installation.providerOriginal,
      (provider, selector, credential, admission, projection, generation, limits) => {
        try {
          return installation.prepare(provider, selector, credential, {
            moon: route, admission, instructions: projection._0, inputWire: projection._1,
            schemaWire: projection._2, generation,
            request: {maxBytes: limits.request_bytes, maxHeaderBytes: limits.header_bytes,
              maxHeaders: limits.request_header_count},
            response: {maxBytes: limits.response_bytes, maxChunkBytes: limits.chunk_bytes, maxChunks: limits.chunks,
              maxHeaderBytes: limits.header_bytes, observedHeaders: limits.response_headers},
          });
        } catch {return undefined;}
      })) throw new ClientError('LocalHostOpeningUnavailable');
  }
}

async function openInstalledLocalHost(options: Options, ownedByClient: boolean, beforeInstall?: () => void) {
  const frames = new URL('./adapters/host-node/in-process-result.mjs', import.meta.url);
  const {host, componentCid, saveCache} = await loadInstalledNodeHostAbi<HostPort>();
  const openFailure = (code: string, cause: unknown) => new ClientError(code, {cause});
  const selected = requireInstalledHostOperation(admitInstalledNodeOptions(host, options), openFailure);
  const hasProject = Object.getOwnPropertyDescriptor(options, 'project')?.value !== undefined;
  const restConnectors = selectedRestConnectors(options.installation?.restConnectors ?? (hasProject ? {} : undefined));
  const authorization = options.installation === undefined ? undefined :
    Object.getOwnPropertyDescriptor(options.installation, 'authorization')?.value;
  const observation = options.installation === undefined ? undefined :
    Object.getOwnPropertyDescriptor(options.installation, 'observation')?.value;
  const observe = authorization === undefined ? undefined :
    Object.getOwnPropertyDescriptor(authorization, 'observe')?.value;
  const decide: HostDecider | undefined = authorization === undefined ? undefined :
    Object.getOwnPropertyDescriptor(authorization, 'decide')?.value;
  const projectDirectory = (restConnectors?.directory || (hasProject || options.profile === 'mock' ? process.cwd() : ''));
  const stateDirectory = options.installation?.directory ?? process.env.ACTQL_LOCAL_STATE_DIR;
  const directory = (options.profile === 'mock' || hasProject) && stateDirectory === undefined
    ? '' : resolve(stateDirectory ?? resolve(homedir(), '.actql-node'));
  const [{runtime, io, artifact, filesystem}, {authorizedLocalResultFrames}] = await Promise.all([
    loadInstalledNodeRuntimeOriginals(), import(frames.href) as Promise<ResultFrames>,
  ]);
  const opened = host.clientOpenInstalledLocalSdk(runtime,
    artifact, directory, homedir(), selected, filesystem, io.nodeLocalCrypto(), io.openNodeLocalJournal,
    Date.now, projectDirectory);
  return openInstalledSdkHost(host, opened, ownedByClient, async original => {
    beforeInstall?.();
    const {installProjectDirectory}: typeof import('../../adapters/host-node/installed-project-directory.mjs') =
      await import(new URL('./adapters/host-node/installed-project-directory.mjs', import.meta.url).href);
    installProjectDirectory(host, original);
    if (restConnectors !== undefined) {
      const configured = await host.clientConfigureInstalledProjectRest(
        original, hasProject ? projectDirectory : restConnectors.directory, restConnectors.select);
      requireInstalledHostOperation(configured, openFailure);
    }
    const siteModule = new URL('./adapters/host-node/installed-site-initialization.mjs', import.meta.url);
    const installedSite: InstalledSite = await import(siteModule.href);
    const {initializeInstalledSite, bindHostDecision} = installedSite;
    const resolveSecret = options.installation === undefined ? undefined :
      Object.getOwnPropertyDescriptor(options.installation, 'resolveSourceSecret')?.value;
    const resolveEffectSecret = options.installation === undefined ? undefined :
      Object.getOwnPropertyDescriptor(options.installation, 'resolveEffectSecret')?.value;
    const {request: requestSite, discover: discoverSite, observeOperation} = await initializeInstalledSite(host, original,
      observe, prepareInstalledNodeModelHttp,
      {resolveSecret, resolveEffectSecret}, observation,
      {componentCid, openBundleJournal: io.openNodeLocalJournal});
    await installRegisteredNodeSdk(host, original, selected, options.installation);
    const {mode, runtime, durability, consentRefs} = options;
    return {
      connectionOptions: {mode, owner: 'local', runtime, durability, consentRefs},
      ports: {
        afterHostClose: saveCache,
        requestSite, discoverSite, observeOperation, authorizedLocalResultFrames,
        engine: loadInstalledNodeEngine,
        decision: decide === undefined ? undefined : signal => bindHostDecision(decide, signal),
        now: Date.now,
        yieldTurn: signal => signal === undefined ? yieldImmediate(true) :
          yieldImmediate(true, {signal}).catch(() => false),
        delay: (milliseconds, signal) => sleep(milliseconds, true, {signal}).catch(() => false),
      },
    };
  });
}

export async function openSharedLocalHost(options: Options) {
  const {connect, close} = await openInstalledLocalHost(options, false);
  return Object.freeze({connect, close});
}

export function openSharedProjectPublication(options: Options, beforeInstall: () => void) {
  return openInstalledLocalHost(options, false, beforeInstall);
}

export async function connectSharedLocal(options: Options) {
  const host = await openInstalledLocalHost(options, true);
  return host.connect();
}
