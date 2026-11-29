import {connectEmbeddedLocal, publishInstalledEffect,
  publishInstalledSource} from './adapters/host-node/embedded-local.mjs';
import {ClientError} from '@actql/sdk';
import {createRequire} from 'node:module';
export {createInstalledConnectorTable} from './adapters/host-node/installed-connectors.mjs';

type ConnectOptions = Parameters<typeof import('./index.d.ts').connect>[0];
type PublishSourceOptions = Parameters<typeof import('./index.d.ts').publishSource>[0];
type PublishEffectOptions = Parameters<typeof import('./index.d.ts').publishEffect>[0];
// Use the authored type even when a previous pack left its staged copy on disk.
type HttpChatFactory = typeof import('../provider-http/_internal/normal-http-chat.mjs').createHttpChatProvider;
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
export function publishSource(options?: PublishSourceOptions) {
  return publishInstalledSource(options);
}

// Publish the installed Effect's declaration, execution Mappings and Check
// Environment as one generation before the embedded Host uses it.
export function publishEffect(options?: PublishEffectOptions) {
  return publishInstalledEffect(options);
}

export function connect(options: ConnectOptions) {
  const mode = options?.mode, owner = options?.owner;
  if (mode !== 'local' || owner !== undefined && owner !== 'local') {
    throw new ClientError('LocalHybridUnavailable');
  }
  if (owner === 'local') return connectEmbeddedLocal(options);
  // Explicit embedded Local already selects this physical provider. Omission
  // is not another Account/Run authority: the original Host still admits the
  // same closed connection and its current policy. Never default null/foreign
  // ownership or Hybrid, and do not reread mode/owner through caller getters.
  // Preserve other original descriptors/prototype rather than invoking their
  // getters here or dropping hidden/symbol installation inputs during a copy.
  return connectEmbeddedLocal(Object.create(Object.getPrototypeOf(options), {
    ...Object.getOwnPropertyDescriptors(options),
    mode: {value: mode, enumerable: true},
    owner: {value: 'local', enumerable: true},
  }));
}
