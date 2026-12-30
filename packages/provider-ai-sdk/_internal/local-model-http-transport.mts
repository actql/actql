import {createRequire} from 'node:module';
import {isDeepStrictEqual} from 'node:util';
import type * as Transport from '@actql/local-node/_internal/model-http-transport';

const originalRequire = createRequire(import.meta.url);

// Only configuration or an entered preparation can borrow the selected Local
// peer. Linking the optional SDK package alone cannot evaluate the transport.
export function originalLocalModelHttpTransport(): typeof Transport {
  return originalRequire('@actql/local-node/_internal/model-http-transport') as typeof Transport;
}

export function verifyOriginalSdkRequest(provider: string, body: string, options: unknown,
  route: unknown, providerOptions: unknown): boolean {
  return originalLocalModelHttpTransport().registeredSdkRequestMatches(provider, options, route,
    providerOptions, expected => isDeepStrictEqual(JSON.parse(body), expected), isDeepStrictEqual);
}

export function verifyOriginalSdkFactoryRoute(provider: string, modelId: string, route: unknown): boolean {
  return originalLocalModelHttpTransport().registeredSdkFactoryRouteMatches(provider, modelId, route);
}
