import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {requireInstalledHostOperation} from './adapters/host-common/runtime-result.mjs';
import {loadInstalledNodeHostAbi, loadInstalledNodeRuntimeOriginals, prepareInstalledNodeModelHttp} from './shared-local-host.mjs';

import type {ConfiguredHttpsAbi} from '../../adapters/host-node/configured-https-host.mjs';
import type {bindConfiguredHttpsHost} from '../../adapters/host-node/configured-https-host.mjs';
import type {loadDuckDBCooperativeRuntime} from '../../adapters/connectors/duckdb/node/native-runtime.mjs';
import type {InstalledRemoteHostOptions} from './http-host.d.ts';

type FixedHost = Parameters<typeof bindConfiguredHttpsHost>[0];
type HostAbi = ConfiguredHttpsAbi & {
  clientAdmitInstalledLocalOptions(options: unknown):
    Readonly<{$tag: 1; _0: unknown}> | Readonly<{$tag: 0; _0: Readonly<{_0: string; _1: string}>}>;
};
type DuckDBPorts = Awaited<ReturnType<typeof loadDuckDBCooperativeRuntime>>;
const hostFields = new Set<PropertyKey>([
  'directory', 'workspaceId', 'authenticate', 'authorization', 'resolveSourceSecret', 'resolveEffectSecret',
  'loopbackHttp', 'maxRequestBytes', 'requestMemory', 'observation',
] satisfies (keyof InstalledRemoteHostOptions)[]);
const authorityFields = new Set<PropertyKey>([
  'principal', 'connection', 'realization', 'currentAccount', 'observe', 'decide',
] satisfies (keyof InstalledRemoteHostOptions['authorization'])[]);

export async function openInstalledRemoteHttpHost(options: InstalledRemoteHostOptions) {
  if (typeof options !== 'object' || options === null ||
      Reflect.ownKeys(options).some(key => !hostFields.has(key))) {
    throw new TypeError('InvalidInstalledRemoteHost');
  }
  const {directory, workspaceId = '', authenticate, authorization, resolveSourceSecret, resolveEffectSecret, observation,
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
  const admitted = host.clientAdmitInstalledLocalOptions({mode: 'local', owner: 'local', installation: {
    ...(requestMemory === undefined ? {} : {requestMemory}),
    ...(resolveSourceSecret === undefined ? {} : {resolveSourceSecret}),
    ...(resolveEffectSecret === undefined ? {} : {resolveEffectSecret}),
  }});
  const selected = requireInstalledHostOperation(admitted, (code, cause) =>
    Object.assign(new Error(code, {cause}), {code}));
  const binderUrl = new URL('./adapters/host-node/configured-https-host.mjs', import.meta.url);
  const runtimeUrl = new URL('./_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
  const [{bindConfiguredHttpsHost: bind}, runtime, {runtime: root, artifact, io}]: [
    {bindConfiguredHttpsHost: typeof bindConfiguredHttpsHost}, FixedHost['runtime'],
    Awaited<ReturnType<typeof loadInstalledNodeRuntimeOriginals>>,
  ] = await Promise.all([
    import(binderUrl.href), import(runtimeUrl.href), loadInstalledNodeRuntimeOriginals(),
  ]);

  const duckdbUrl = new URL('./adapters/connectors/duckdb/node/native-runtime.mjs', import.meta.url);
  async function duckdb(): Promise<DuckDBPorts> {
    const loaded: {loadDuckDBCooperativeRuntime: typeof loadDuckDBCooperativeRuntime} = await import(duckdbUrl.href);
    return loaded.loadDuckDBCooperativeRuntime();
  }
  return bind({abi: host, runtime,
    startup:{root, artifact, state, operatorHome, options:selected,
      filesystem:io.nodeLocalFilesystem(), crypto:io.nodeLocalCrypto(),
      openConfiguredHttpsJournal:io.openNodeConfiguredHttpsJournal,
      adopted:{principal,connection,account},
      fileSite: {componentCid, openBundleJournal: io.openNodeLocalJournal}},
    ingress:{authenticate, loopbackHttp, maxRequestBytes,
      workspaceForPrincipal: () => workspaceId},
    currentAccount, realization, observeAuthorization: authorization.observe, observation,
    ...(authorization.decide === undefined ? {} : {decide: authorization.decide}),
    prepareModelHttp: prepareInstalledNodeModelHttp,
    sitePorts:{runtimeUrl, resolveSecret:resolveSourceSecret, resolveEffectSecret},
    duckdb: signal => ({
      read: limits => async (...args) =>
        (await duckdb()).bindCooperativeDuckDBRead(JSON.parse(limits), signal)(...args),
      compute: limits => async (...args) =>
        (await duckdb()).bindCooperativeDuckDBCompute(JSON.parse(limits), signal)(...args),
    }),
  });
}
