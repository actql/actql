import {maxHeaderSize} from 'node:http';
import {types as nodeTypes} from 'node:util';
import {credentialHttpBearerPrefix} from '@actql/client-wire';
import {runtimeIsOk} from './compiler-binding.generated.mjs';
import type {HttpRequestValidation} from './http-exchange.mjs';

// Node's physical header bound and the response reader's quantum are sizing
// inputs for the existing transport, independent of credential authorization.
export const httpsCredentialResponseHeaderByteLimit = maxHeaderSize;
export const httpsCredentialResponseReadQuantum = 16_384;
export const httpsCredentialAuthorizationPrefix = credentialHttpBearerPrefix();

const validations = new WeakMap<object, HttpRequestValidation>();

// Capture the Common methods used to construct a request before borrowing a
// credential. Installed invocations acquire the full policy from their control.
export function ownRuntimeRequestValidation(runtime: unknown): HttpRequestValidation | undefined {
  if (runtime === null || typeof runtime !== 'object' || nodeTypes.isProxy(runtime)) return undefined;
  const existing = validations.get(runtime);
  if (existing !== undefined) return existing;
  function method<Type>(name: string): Type | undefined {
    const field = Object.getOwnPropertyDescriptor(runtime, name);
    return field && Object.hasOwn(field, 'value') && typeof field.value === 'function'
      ? Function.prototype.bind.call(field.value, runtime)
      : undefined;
  }
  const body = method<NonNullable<HttpRequestValidation['body']>>('clientCredentialHttpDraftBody');
  const headers = method<NonNullable<HttpRequestValidation['headers']>>('clientCredentialHttpRequestHeaders');
  const mediaType = method<(value: string) => boolean>('clientCredentialHttpMediaType');
  const observeHeaders = method<(names: readonly string[], raw: readonly string[]) => unknown>(
    'clientCredentialHttpObserveResponseHeaders');
  if (body === undefined && headers === undefined && mediaType === undefined && observeHeaders === undefined) {
    return undefined;
  }
  const validation = Object.freeze({...body && {body}, ...headers && {headers},
    ...mediaType && {mediaType},
    ...observeHeaders && {responseHeaderNames: (names: readonly string[]) =>
      runtimeIsOk(observeHeaders(names, []))}});
  validations.set(runtime, validation);
  return validation;
}
