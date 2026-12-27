import {ClientError} from '@actql/sdk';
import type {EmbeddedLocalOptions} from '@actql/sdk/host-port';
import {instantiate} from '../../_build/workers/modules/bridge.mjs';
import {openInstalledSdkHost, type InstalledSdkOperations, type InstalledSdkPorts} from '../host-common/installed-sdk-port.mjs';
import {openInstalledResourceDiscovery} from '../host-common/installed-resource-discovery.mjs';
import {requireInstalledHostOperation} from '../host-common/runtime-result.mjs';
import {prepareLocalRunObserver} from '../host-common/diagnostic-observer.mjs';
import {authorizedLocalResultFrames} from '../host-node/in-process-result.mjs';
import type {InstalledRuntimeOpening} from '../host-node/installed-host-cleanup.mjs';
import type {InstalledSiteInitialization} from '../host-node/installed-site-initialization.mjs';
import {bindWorkerdEffectHttp, type WorkerdEffectSecret} from './host-effect-http.mjs';
import {workerdHttp} from './host-http.mjs';

type Http = ReturnType<typeof workerdHttp>;
type Initialize = InstalledSiteInitialization<Http['prepareSource'], Http['prepareModel']>['clientInitializeInstalledLocalPorts'];
type Physical = Parameters<Initialize>;
type RuntimeOriginals = Readonly<{wire: string; sourceSha: string; sha256: string}>;
type ProjectFile = Readonly<{path: string; bytes: Uint8Array}>;
type RestPageDecoder = (rows: string, accept: (rows: string) => void) => void;
type WorkerdOpenOptions = EmbeddedLocalOptions & Readonly<{project?: Readonly<Record<string, unknown>>}>;
type WorkerdStorage = Readonly<{
  stateParent: string; operatorHome: string; projectDirectory: string;
  effectiveUser: number; readEffectiveAccount: (destination: Uint8Array) => number;
  // Deployment originals are placed once in the installation's filesystem.
  projectFiles?: readonly ProjectFile[];
}>;

export type WorkerdInstalledRuntime = InstalledSdkOperations &
  Parameters<typeof workerdHttp>[0] & {
  clientWorkerdFilesystem(user: number, readAccount: WorkerdStorage['readEffectiveAccount'], home: string,
    projectFiles: readonly ProjectFile[], projectDirectory: string, stateParent: string, adoptOperator: boolean):
    Readonly<{$tag: 1; _0: object}> | Readonly<{$tag: 0; _0: unknown}>;
  clientWorkerdJournal(): object | undefined;
  clientAdmitInstalledLocalOptions(options: unknown, isProxy: (value: unknown) => boolean):
    Readonly<{$tag: 1; _0: unknown}> | Readonly<{$tag: 0; _0: {_0: string; _1: string}}>;
  clientOpenInstalledWorkerdSdk(wire: string, source: string, digest: string, state: string,
    operatorHome: string, options: unknown, filesystem: object, crypto: typeof import('node:crypto'),
    journal: object, now: () => number, projectDirectory: string,
    protectedAccount: Uint8Array | undefined, adoptOperator: boolean): InstalledRuntimeOpening<unknown>;
  clientConfigureInstalledProjectRest(original: unknown, directory: string,
    selectDecoder: (connection: string, accept: (decode: RestPageDecoder) => void) => void):
    Promise<Readonly<{$tag: 1; _0: boolean}> | Readonly<{$tag: 0; _0: string}>>;
  clientInitializeInstalledLocalPorts: Initialize;
};

export type WorkerdHostInstallation = Readonly<{
  originals: RuntimeOriginals;
  // Selecting a protected installation makes its Account mandatory even
  // when the original is unavailable. Only the installer selects this role.
  protectedValues?: Readonly<{account: Uint8Array | undefined}>;
  // The trusted installation explicitly selects the operator originals in stateParent/source.
  adoptOperator?: true;
  storage: WorkerdStorage;
  hashSeed: number;
  isProxy: (value: unknown) => boolean;
  now: () => number;
  resolveSourceSecret: Physical[7];
  resolveEffectSecret?: WorkerdEffectSecret;
  decodeSourceBody: Physical[9];
  initializeFileSite?: (host: WorkerdInstalledRuntime, original: unknown) => Promise<boolean>;
  requestSite?: InstalledSdkPorts['requestSite'];
  decision?: InstalledSdkPorts['decision'];
  observe?: Parameters<typeof prepareLocalRunObserver>[0];
}>;

function delay(milliseconds: number, signal?: AbortSignal): Promise<boolean> {
  if (signal?.aborted) return Promise.resolve(false);
  return new Promise(resolve => {
    const abort = () => {clearTimeout(timer); resolve(false);};
    const timer = setTimeout(() => {
      signal?.removeEventListener('abort', abort);
      resolve(true);
    }, milliseconds);
    signal?.addEventListener('abort', abort, {once: true});
  });
}

// Trusted deployment material and physical capabilities are supplied by the
// Worker installation. The SDK client cannot supply its own runtime or store.
export function installWorkersHost(installation: WorkerdHostInstallation) {
  const {hashSeed, originals, storage, now, isProxy, protectedValues, adoptOperator} = installation;
  const cryptoModule = typeof process === 'object' ? process.getBuiltinModule?.('node:crypto') : undefined;
  if (cryptoModule === undefined) throw new ClientError('LocalHostOpeningUnavailable');
  const host = instantiate({hashSeed});
  const filesystem = host.clientWorkerdFilesystem(storage.effectiveUser, storage.readEffectiveAccount,
    storage.operatorHome, storage.projectFiles ?? [], storage.projectDirectory, storage.stateParent, adoptOperator === true);
  if (filesystem.$tag === 0) throw new ClientError('LocalHostOpeningUnavailable', {cause: filesystem._0});
  const journal = host.clientWorkerdJournal();
  if (!journal) throw new ClientError('LocalHostOpeningUnavailable');
  return async function open(options: WorkerdOpenOptions) {
    const selected = requireInstalledHostOperation(host.clientAdmitInstalledLocalOptions(options, isProxy),
      (code, cause) => new ClientError(code, {cause}));
    const {project, ...connectionOptions} = options;
    const http = workerdHttp(host);
    const opened = host.clientOpenInstalledWorkerdSdk(originals.wire, originals.sourceSha, originals.sha256,
      storage.stateParent, storage.operatorHome, selected, filesystem._0, cryptoModule,
      journal, now, storage.projectDirectory,
      protectedValues === undefined ? undefined : new Uint8Array(protectedValues.account ?? []),
      adoptOperator === true);
    return openInstalledSdkHost(host, opened, false, async original => {
      if (project !== undefined) {
        const configured = await host.clientConfigureInstalledProjectRest(original, storage.projectDirectory, () => {});
        requireInstalledHostOperation(configured, (code, cause) => new ClientError(code, {cause}));
      }
      const discovery = openInstalledResourceDiscovery();
      const initialized = await host.clientInitializeInstalledLocalPorts(original, '',
        async () => {await discovery.close(); return true;},
        async () => prepareLocalRunObserver(installation.observe), http.prepareModel,
        async () => installation.initializeFileSite?.(host, original) ?? true,
        http.prepareSource, installation.resolveSourceSecret, undefined, installation.decodeSourceBody);
      if (initialized.$tag === 0) throw new ClientError(initialized._0.code, {cause: initialized._0.cause});
      const resolveEffectSecret = installation.resolveEffectSecret;
      const requestSite = initialized._0 ? installation.requestSite ??
        (resolveEffectSecret === undefined ? undefined :
          (signal?: AbortSignal) => bindWorkerdEffectHttp(host, resolveEffectSecret, signal)) : undefined;
      if (initialized._0 && !requestSite) throw new ClientError('ClientExecutionProfileUnsupported');
      return {
        connectionOptions,
        ports: {
          authorizedLocalResultFrames, discoverSite: discovery.discover,
          requestSite: requestSite ?? (() => undefined),
          decision: installation.decision, observeOperation: undefined,
          engine: () => async () => {throw new ClientError('ClientExecutionProfileUnsupported');},
          now, yieldTurn: signal => delay(0, signal), delay,
        },
      };
    });
  };
}
