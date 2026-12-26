import {connectSharedLocal, openSharedLocalHost, openSharedProjectPublication} from './shared-local-host.mjs';
import {ClientError} from '@actql/sdk';

type ConnectOptions = Parameters<typeof import('./index.d.ts').connect>[0];
type SourcePublicationOptions = import('./index.d.ts').SourcePublicationOptions;
type EffectPublicationOptions = import('./index.d.ts').EffectPublicationOptions;
type ProfilePublicationIo = typeof import('../../adapters/host-node/connector-profile-publication-io.mjs');

async function loadProfilePublication(): Promise<ProfilePublicationIo> {
  return import(new URL('./adapters/host-node/connector-profile-publication-io.mjs', import.meta.url).href);
}

export async function publishSource(options: SourcePublicationOptions = {}) {
  if ('projectDirectory' in options) {
    const {directory, projectDirectory, decodePage, signal} = options;
    const current = () => signal?.throwIfAborted();
    current();
    const adoption = await openSharedProjectPublication({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, restConnectors: {projectDirectory, decodePage}}}, current);
    await adoption.close();
    current();
    return;
  }
  const {publishConnectorProfile} = await loadProfilePublication();
  const {sourceProfilePath = process.env.ACTQL_LOCAL_SOURCE_PROFILE, resolveSourceSecret, ...scope} = options;
  return publishConnectorProfile(false, sourceProfilePath, {...scope, resolveSecret: resolveSourceSecret});
}

export async function publishEffect(options: EffectPublicationOptions = {}) {
  const {publishConnectorProfile} = await loadProfilePublication();
  const {effectProfilePath = process.env.ACTQL_LOCAL_EFFECT_PROFILE, resolveEffectSecret, ...scope} = options;
  return publishConnectorProfile(true, effectProfilePath, {...scope, resolveSecret: resolveEffectSecret});
}

function selectLocalMode(options: ConnectOptions): ConnectOptions {
  const mode = options?.mode, owner = options?.owner;
  if (mode !== 'local' || owner !== undefined && owner !== 'local') {
    throw new ClientError('LocalHybridUnavailable');
  }
  if (owner === 'local' && Object.getOwnPropertyDescriptor(options, 'mode')?.value === mode &&
      Object.getOwnPropertyDescriptor(options, 'owner')?.value === owner) return options;
  return Object.create(Object.getPrototypeOf(options), {
    ...Object.getOwnPropertyDescriptors(options),
    mode: {value: mode, enumerable: true},
    owner: {value: 'local', enumerable: true},
  });
}

export function connect(options: ConnectOptions) {
  return connectSharedLocal(selectLocalMode(options));
}

export function openLocalHost(options: ConnectOptions) {
  return openSharedLocalHost(selectLocalMode(options));
}
