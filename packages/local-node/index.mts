import {connectSharedLocal, openSharedLocalHost} from './shared-local-host.mjs';
import {ClientError} from '@actql/sdk';
import {createRequire} from 'node:module';
export {createInstalledConnectorTable} from './adapters/host-node/installed-connectors.mjs';

type ConnectOptions = Parameters<typeof import('./index.d.ts').connect>[0];
type PublishSourceOptions = Parameters<typeof import('./index.d.ts').publishSource>[0];
type PublishEffectOptions = Parameters<typeof import('./index.d.ts').publishEffect>[0];
type HttpChatFactory = typeof import('./adapters/host-node/model-http/normal-http-chat.mjs').createHttpChatProvider;
const requireOriginal = createRequire(import.meta.url);

// The protected Host calls this only after the original package image has
// been acquired. Importing the public facade does not preload the adapter.
export const createHttpChatProvider: HttpChatFactory = options => {
  let configure: ReturnType<HttpChatFactory> | undefined;
  return (moon, context) => {
    if (configure === undefined) {
      const original = requireOriginal('./adapters/host-node/model-http/normal-http-chat.mjs') as
        Readonly<{createHttpChatProvider: HttpChatFactory}>;
      configure = original.createHttpChatProvider(options);
    }
    return configure(moon, context);
  };
};

// Publish the installed source's declaration (for example a Salesforce
// source's targeted Catalog) before the embedded Host uses it.
export async function publishSource(options?: PublishSourceOptions) {
  const {publishInstalledSource} = await import('./adapters/host-node/installed-source.mjs');
  return publishInstalledSource(options);
}

// Publish the installed Effect's declaration, execution Mappings and Check
// Environment as one generation before the embedded Host uses it.
export async function publishEffect(options?: PublishEffectOptions) {
  const {publishInstalledEffect} = await import('./adapters/host-node/embedded-local.mjs');
  return publishInstalledEffect(options);
}

function validateLocalMode(options: ConnectOptions) {
  const mode = options?.mode, owner = options?.owner;
  if (mode !== 'local' || owner !== undefined && owner !== 'local') {
    throw new ClientError('LocalHybridUnavailable');
  }
}

export function connect(options: ConnectOptions) {
  validateLocalMode(options);
  return connectSharedLocal(options);
}

export function openLocalHost(options: ConnectOptions) {
  validateLocalMode(options);
  return openSharedLocalHost(options);
}
