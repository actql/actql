import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {requireInstalledHostOperation} from './adapters/host-common/runtime-result.mjs';
import type {admitInstalledNodeOptions, installRegisteredNodeSdk} from './shared-local-host.mjs';

import type {ConfiguredHttpsAbi} from '../../adapters/host-node/configured-https-host.mjs';
import type {bindConfiguredHttpsHost} from '../../adapters/host-node/configured-https-host.mjs';
import type {InstalledRemoteHostOptions} from './http-host.d.ts';

type FixedHost = Parameters<typeof bindConfiguredHttpsHost>[0];
type HostAbi = ConfiguredHttpsAbi & FixedHost['runtime'] & Parameters<typeof admitInstalledNodeOptions>[0] &
  Parameters<typeof installRegisteredNodeSdk>[0];
const hostFields = new Set<PropertyKey>([
  'directory', 'workspaceId', 'authenticate', 'authorization', 'resolveSourceSecret', 'resolveEffectSecret',
  'loopbackHttp', 'maxRequestBytes', 'observation', 'verifyRequestValuePolicy', 'inferEvidence',
  'hostCapacityPolicy', 'llm', 'modelSdkRegistrations',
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
    loopbackHttp = false, maxRequestBytes = 65536} = options;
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
  const installation = {
    ...(resolveSourceSecret === undefined ? {} : {resolveSourceSecret}),
    ...(resolveEffectSecret === undefined ? {} : {resolveEffectSecret}),
  };
  for (const key of ['verifyRequestValuePolicy', 'inferEvidence', 'hostCapacityPolicy', 'llm', 'modelSdkRegistrations']) {
    const descriptor = Object.getOwnPropertyDescriptor(options, key);
    if (descriptor) Object.defineProperty(installation, key, descriptor);
  }
  // Capture the same approved images before importing the shared Local Host.
  const registrations = Object.getOwnPropertyDescriptor(installation, 'modelSdkRegistrations')?.value;
  if (registrations !== undefined) {
    const {default: startup} = await import(new URL('./initial-control-public-dispatch.cjs', import.meta.url).href);
    startup.prepareOrdinaryModelSdkInstallation(registrations);
  }
  const {admitInstalledNodeOptions, installRegisteredNodeSdk, loadInstalledNodeEngine, loadInstalledNodeHostAbi,
    loadInstalledNodeRuntimeOriginals, prepareInstalledNodeModelHttp} = await import('./shared-local-host.mjs');
  const {host, componentCid} = await loadInstalledNodeHostAbi<HostAbi>();
  const admitted = admitInstalledNodeOptions(host, {mode: 'local', owner: 'local', installation});
  const selected = requireInstalledHostOperation(admitted, (code, cause) =>
    Object.assign(new Error(code, {cause}), {code}));
  const binderUrl = new URL('./adapters/host-node/configured-https-host.mjs', import.meta.url);
  const [{bindConfiguredHttpsHost: bind}, {runtime: root, artifact, io, filesystem}]: [
    {bindConfiguredHttpsHost: typeof bindConfiguredHttpsHost},
    Awaited<ReturnType<typeof loadInstalledNodeRuntimeOriginals>>,
  ] = await Promise.all([import(binderUrl.href), loadInstalledNodeRuntimeOriginals()]);

  return bind({abi: host, runtime: host,
    startup:{root, artifact, state, operatorHome, options:selected,
      filesystem, crypto:io.nodeLocalCrypto(),
      openConfiguredHttpsJournal:io.openNodeConfiguredHttpsJournal,
      adopted:{principal,connection,account},
      installRegisteredSdk: original => installRegisteredNodeSdk(host, original, selected, installation),
      fileSite: {componentCid, openBundleJournal: io.openNodeLocalJournal}},
    ingress:{authenticate, loopbackHttp, maxRequestBytes,
      workspaceForPrincipal: () => workspaceId},
    currentAccount, realization, observeAuthorization: authorization.observe, observation,
    ...(authorization.decide === undefined ? {} : {decide: authorization.decide}),
    prepareModelHttp: prepareInstalledNodeModelHttp,
    sitePorts:{resolveSecret:resolveSourceSecret, resolveEffectSecret},
    loadEngine: loadInstalledNodeEngine,
  });
}
