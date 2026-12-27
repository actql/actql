import {installedHttpHostFields, installedHttpAuthorizationFields, defaultHttpRequestBytes,
  acceptsInstalledHttpHostOpening, acceptsInstalledHttpAuthorizationOpening} from '@actql/client-wire';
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

function acceptedKeys(value: object, accepts: (names: readonly string[]) => boolean) {
  const keys = Reflect.ownKeys(value);
  return keys.every(key => typeof key === 'string') && accepts(keys);
}

export async function openInstalledRemoteHttpHost(options: InstalledRemoteHostOptions) {
  if (typeof options !== 'object' || options === null ||
      !acceptedKeys(options, installedHttpHostFields)) {
    throw new TypeError('InvalidInstalledRemoteHost');
  }
  const {directory, workspaceId = '', authenticate, authorization, resolveSourceSecret, resolveEffectSecret, observation,
    loopbackHttp = false, maxRequestBytes = defaultHttpRequestBytes()} = options;
  if (!acceptsInstalledHttpHostOpening({
    directory: typeof directory === 'string' ? directory : '',
    maximum: typeof maxRequestBytes === 'number' ? maxRequestBytes : Number.NaN,
    workspaceType: typeof workspaceId,
    authenticateType: typeof authenticate,
    loopbackType: typeof loopbackHttp,
  }) || typeof authorization !== 'object' || authorization === null ||
      !acceptedKeys(authorization, installedHttpAuthorizationFields)) {
    throw new TypeError('InvalidInstalledRemoteHost');
  }
  const {principal, connection, realization, currentAccount, decide, observe} = authorization;
  if (!acceptsInstalledHttpAuthorizationOpening({
    principalType: typeof principal,
    connectionType: typeof connection,
    realizationType: typeof realization,
    currentAccountType: typeof currentAccount,
    decideType: typeof decide,
  })) {
    throw new TypeError('InvalidInstalledRemoteHost');
  }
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
    currentAccount, realization, observeAuthorization: observe, observation,
    ...(decide === undefined ? {} : {decide}),
    prepareModelHttp: prepareInstalledNodeModelHttp,
    sitePorts:{resolveSecret:resolveSourceSecret, resolveEffectSecret},
    loadEngine: loadInstalledNodeEngine,
  });
}
