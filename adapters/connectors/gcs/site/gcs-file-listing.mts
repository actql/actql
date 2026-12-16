import {setImmediate as yieldTurn} from 'node:timers/promises';
import {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';
import {invocationBindingsMatch, invokeScopedCredentialOperation,
  ownInvocationAuthorization, ownInvocationLimits} from '../../../host-common/owned-invocation-context.mjs';

type ListingLimits = Readonly<{maxPageBytes: number; maxPageItems: number;
  maxRequestBytes: number; maxTimeMs: number}>;
type Target = Readonly<{bucket: string; prefix: string}>;
type ResourceSelection = Readonly<{bucket: string; objectName: string}>;
type ListingRuntime = Readonly<{gcsObjectTimestamp(updated: string): string | undefined}>;
type Invocation = ReturnType<typeof ownInvocationAuthorization>;
type ListingPorts = Readonly<{
  abort(): void;
  begin(token?: string): Promise<unknown>;
  authorize(index: number): Promise<Invocation>;
  bindings_match(scope: unknown, original: unknown): boolean;
  send(auth: Invocation, path: string, query: readonly (readonly [string, string])[]): Promise<unknown>;
  charge(body: Buffer): Promise<unknown>;
  resource(bucket: string, objectName: string): unknown;
  yield_turn(): Promise<unknown>;
  consume(body: Buffer, charge: unknown): Promise<unknown>;
}>;

export type GcsFileListingInput = Readonly<{
  moon?: ListingRuntime; target: Target; limits: ListingLimits; credential: unknown;
  listing: Readonly<{beginRequest(token?: string): unknown; consumePage(body: Buffer,
    original: Readonly<{charge: unknown}>): unknown}>;
  authorizationFor(index: number): unknown; chargePage(body: Buffer): unknown;
  beginPhysicalAttempt?(): void;
  resourceFor(target: ResourceSelection): unknown; signal?: AbortSignal;
  callResource?: (...args: never[]) => unknown;
}>;

export type GcsFileListingDriver = Readonly<{
  gcsRunFileListing(input: GcsFileListingInput,
    bindPorts: (input: GcsFileListingInput) => ListingPorts): Promise<void>;
}>;

export const GCS_FILE_LIST_OPERATION = 'gcs:file:list';

export function bindGcsFileListingPorts({limits, listing, credential, authorizationFor,
  chargePage, beginPhysicalAttempt, resourceFor, signal: originalSignal,
  callResource = callHttpsCredentialResource}: GcsFileListingInput): ListingPorts {
  const ownedLimits = ownInvocationLimits(limits) as ListingLimits;
  const ownedCredential = Object.freeze({...credential as object});
  const callbacks = Object.freeze({beginRequest: listing.beginRequest, consumePage: listing.consumePage,
    authorizationFor, chargePage, resourceFor, callResource});
  const signal = AbortSignal.any([AbortSignal.timeout(ownedLimits.maxTimeMs),
    ...(originalSignal === undefined ? [] : [originalSignal])]);
  return {
    abort: () => signal.throwIfAborted(),
    begin: async token => callbacks.beginRequest(token),
    authorize: async index => ownInvocationAuthorization(await callbacks.authorizationFor(index)),
    bindings_match: invocationBindingsMatch,
    send: async (authorization, path, query) => invokeScopedCredentialOperation({
      authorization, credential: ownedCredential, callResource: callbacks.callResource,
      beginPhysicalAttempt, operation: GCS_FILE_LIST_OPERATION, method: 'GET', path, query,
      headers: [['accept-encoding', 'identity']], responseHeaders: ['content-encoding'],
      maxRequestBytes: ownedLimits.maxRequestBytes, maxResponseBytes: ownedLimits.maxPageBytes, signal,
    }),
    charge: async body => callbacks.chargePage(body),
    resource: (bucket, objectName) => callbacks.resourceFor(Object.freeze({bucket, objectName})),
    yield_turn: () => yieldTurn(undefined, {signal}),
    consume: async (body, charge) => callbacks.consumePage(body, {charge}),
  };
}
