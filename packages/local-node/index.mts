import {connectSharedLocal, openSharedLocalHost} from './shared-local-host.mjs';
import {ClientError} from '@actql/sdk';
import {createRequire} from 'node:module';

type ConnectOptions = Parameters<typeof import('./index.d.ts').connect>[0];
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
