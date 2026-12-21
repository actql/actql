import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {loadInstalledNodeHostAbi, loadInstalledNodeRuntimeOriginals, prepareInstalledNodeModelHttp} from './shared-local-host.mjs';

import type {ConfiguredHttpsAbi} from '../../adapters/host-node/configured-https-host.mjs';
import type {bindConfiguredHttpsHost} from '../../adapters/host-node/configured-https-host.mjs';
import type {InstalledFileSiteAbi, initializeInstalledFileSite} from '../../adapters/host-node/installed-site-initialization.mjs';
import type {loadDuckDBNativeRuntime} from '../../adapters/connectors/duckdb/node/native-runtime.mjs';
import type {InstalledRemoteHostOptions} from './http-host.d.ts';

type FixedHost = Parameters<typeof bindConfiguredHttpsHost>[0];
type HostAbi = ConfiguredHttpsAbi & InstalledFileSiteAbi & {
  clientAdmitInstalledLocalOptions(options: unknown):
    Readonly<{$tag: 1; _0: unknown}> | Readonly<{$tag: 0; _0: Readonly<{_0: string; _1: string}>}>;
};
type DuckDBHost = Awaited<ReturnType<typeof loadDuckDBNativeRuntime>>['host'];
const hostFields = new Set<PropertyKey>([
  'directory', 'workspaceId', 'authenticate', 'authorization', 'resolveSourceSecret',
  'loopbackHttp', 'maxRequestBytes', 'requestMemory',
] satisfies (keyof InstalledRemoteHostOptions)[]);
const authorityFields = new Set<PropertyKey>([
  'principal', 'connection', 'realization', 'currentAccount', 'observe', 'decide',
] satisfies (keyof InstalledRemoteHostOptions['authorization'])[]);

export async function openInstalledRemoteHttpHost(options: InstalledRemoteHostOptions) {
  if (typeof options !== 'object' || options === null ||
      Reflect.ownKeys(options).some(key => !hostFields.has(key))) {
    throw new TypeError('InvalidInstalledRemoteHost');
  }
  const {directory, workspaceId = '', authenticate, authorization, resolveSourceSecret,
    loopbackHttp = false, maxRequestBytes = 65536, requestMemory} = options;
  if (typeof directory !== 'string' || directory.length === 0 ||
      typeof workspaceId !== 'string' || typeof authenticate !== 'function' ||
      typeof loopbackHttp !== 'boolean' || !Number.isSafeInteger(maxRequestBytes) ||
      maxRequestBytes <= 0 || maxRequestBytes >= 2147483519 ||
      typeof authorization !== 'object' || authorization === null ||
      Reflect.ownKeys(authorization).some(key => !authorityFields.has(key)) ||
      typeof authorization.principal !== 'string' || typeof authorization.connection !== 'string' ||
      typeof authorization.realization !== 'string' || typeof authorization.currentAccount !== 'function' ||
      (authorization.decide !== undefined && typeof authorization.decide !== 'function')) {
    throw new TypeError('InvalidInstalledRemoteHost');
  }
  const {principal, connection, realization, currentAccount} = authorization;
  const account = currentAccount(principal);
  if (!(account instanceof Uint8Array)) throw new TypeError('InvalidRemoteHostAuthorization');

  const state = resolve(directory), operatorHome = homedir();
  const {host, componentCid} = await loadInstalledNodeHostAbi<HostAbi>();
  const selected = host.clientAdmitInstalledLocalOptions({mode: 'local', owner: 'local',
    ...(requestMemory === undefined ? {} : {installation: {requestMemory}})});
  if (selected.$tag === 0) throw Object.assign(new Error(selected._0._0), {code:selected._0._0});
  const binderUrl = new URL('./adapters/host-node/configured-https-host.mjs', import.meta.url);
  const runtimeUrl = new URL('./_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
  const [{bindConfiguredHttpsHost: bind}, runtime, {runtime: root, artifact, io}]: [
    {bindConfiguredHttpsHost: typeof bindConfiguredHttpsHost}, FixedHost['runtime'],
    Awaited<ReturnType<typeof loadInstalledNodeRuntimeOriginals>>,
  ] = await Promise.all([
    import(binderUrl.href), import(runtimeUrl.href), loadInstalledNodeRuntimeOriginals(),
  ]);

  const duckdbUrl = new URL('./adapters/connectors/duckdb/node/native-runtime.mjs', import.meta.url);
  async function duckdb(): Promise<DuckDBHost> {
    const loaded: {loadDuckDBNativeRuntime: typeof loadDuckDBNativeRuntime} = await import(duckdbUrl.href);
    return (await loaded.loadDuckDBNativeRuntime()).host;
  }
  return bind({abi: host, runtime,
    startup:{root, artifact, state, operatorHome, options:selected._0,
      filesystem:io.nodeLocalFilesystem(), crypto:io.nodeLocalCrypto(),
      openConfiguredHttpsJournal:io.openNodeConfiguredHttpsJournal,
      adopted:{principal,connection,account}, componentCid,
      async initializeFileSite(original) {
        const entry = new URL('./adapters/host-node/installed-site-initialization.mjs', import.meta.url);
        const site: {initializeInstalledFileSite: typeof initializeInstalledFileSite} = await import(entry.href);
        await site.initializeInstalledFileSite(host, original, io.openNodeLocalJournal);
      }},
    ingress:{authenticate, loopbackHttp, maxRequestBytes,
      workspaceForPrincipal: () => workspaceId},
    currentAccount, realization, observeAuthorization: authorization.observe,
    ...(authorization.decide === undefined ? {} : {decide: authorization.decide}),
    prepareModelHttp: prepareInstalledNodeModelHttp,
    sitePorts:{runtimeUrl, ...(resolveSourceSecret === undefined ? {} : {resolveSecret:resolveSourceSecret})},
    duckdb: signal => ({
      read: limits => async (...args) =>
        (await duckdb()).bindCooperativeDuckDBRead(JSON.parse(limits), signal)(...args),
      compute: limits => async (...args) =>
        (await duckdb()).bindCooperativeDuckDBCompute(JSON.parse(limits), signal)(...args),
    }),
  });
}
