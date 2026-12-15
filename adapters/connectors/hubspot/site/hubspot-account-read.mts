// One real identity request in an already authorized acquisition. The Host
// supplies its original portal observation and the same Credential binding;
// this adapter neither grants identity access nor creates the binding.
import {ownInvocationContext, invokeScopedCredentialOperation} from
  '../../../host-common/owned-invocation-context.mjs';
import {callHttpsCredentialResource} from
  '../../../site-node/https-credential-resource.mjs';

export type HubSpotResponse = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
export type HubSpotResourceCall = typeof callHttpsCredentialResource;
export type HubSpotResourceInput = Parameters<HubSpotResourceCall>[0];
export type HubSpotObservationCause = Readonly<{message?: unknown; name?: unknown; code?: unknown;
  observation?: HubSpotResponse}> | null | undefined;
export type HubSpotInvocation<Limits, Callbacks> = Omit<ReturnType<typeof ownInvocationContext>,
  'limits' | 'callbacks'> & Readonly<{limits: Limits; callbacks: Callbacks}>;
type AccountBounds = Readonly<{maxResponseBytes: number; maxNodes: number; maxDepth: number}>;
type Account = Readonly<{portalId: string; responseSha256: string}>;
export type HubSpotAccountProjector = Readonly<{
  hubspotProjectBoundAccountIdentity(bytes: Uint8Array, originalPortalId: string, maxBytes: number,
    maxNodes: number, maxDepth: number): Account;
}>;
type ObservationRequest = Readonly<{method: 'GET'; path: string; query: readonly (readonly [string, string])[];
  headers: readonly (readonly [string, string])[]; responseHeaders: readonly string[]}>;
export type HubSpotAccountRuntime = HubSpotAccountProjector & Readonly<{
  hubspotValidateAccountObservation(portalId: string, binding: unknown,
    bytes: number, nodes: number, depth: number, project: unknown, current: unknown, charge: unknown,
    consume: unknown, send: unknown): void;
  hubspotRunAccountObservation(operation: unknown, ports: Readonly<{
    stop(): void;
    current(): Promise<unknown>;
    send(request: ObservationRequest): Promise<HubSpotResponse>;
    charge(body: HubSpotResponse['body']): Promise<unknown>;
    project(body: Uint8Array): Account;
    consume(charge: unknown): Promise<unknown>;
    failure(message: string, name: string, code: unknown, cause: unknown, response: HubSpotResponse): Error;
  }>): Promise<Readonly<{identity: Account; response: HubSpotResponse}>>;
}>;
type Callbacks = Readonly<{current(): unknown; chargeResponse(body: HubSpotResponse['body']): unknown;
  consumeObservation(charge: unknown): unknown; callResource: HubSpotResourceCall}>;
type ObserveOptions = Omit<Callbacks, 'callResource'> & Readonly<{moon: HubSpotAccountRuntime;
  originalPortalId: string; limits: AccountBounds; authorization: unknown; credential: {binding?: unknown};
  signal?: AbortSignal; callResource?: HubSpotResourceCall}>;

export const HUBSPOT_ACCOUNT_DETAILS_OPERATION = 'hubspot:account:details';

export class HubSpotAccountObservationFailure extends Error {
  declare readonly code: unknown;
  declare readonly observation: HubSpotResponse;

  constructor(message: string, name: string, code: unknown, cause: unknown, observation: HubSpotResponse) {
    super(message, {cause});
    this.name = name;
    this.code = code;
    Object.defineProperty(this, 'observation', {value: observation});
  }
}

export async function observeHubSpotAccount({moon, originalPortalId,
  authorization, credential, limits, current, chargeResponse, consumeObservation,
  signal, callResource = callHttpsCredentialResource}: ObserveOptions) {
  if (typeof moon?.hubspotRunAccountObservation !== 'function' ||
      typeof moon?.hubspotValidateAccountObservation !== 'function') {
    throw Object.assign(new Error('InvalidHubSpotAccountObservation'), {code: 'InvalidHubSpotAccountObservation'});
  }
  moon.hubspotValidateAccountObservation(originalPortalId, credential?.binding,
    limits?.maxResponseBytes, limits?.maxNodes, limits?.maxDepth,
    moon.hubspotProjectBoundAccountIdentity, current, chargeResponse, consumeObservation, callResource);
  const project = moon.hubspotProjectBoundAccountIdentity;
  const context = ownInvocationContext({authorization, credential, limits,
    callbacks: {current, chargeResponse, consumeObservation, callResource}}) as HubSpotInvocation<AccountBounds, Callbacks>;
  const bounds = context.limits;
  return moon.hubspotRunAccountObservation((context.scope as {operation?: unknown}).operation, {
    stop: () => signal?.throwIfAborted(),
    current: async () => context.callbacks.current(),
    send: async request => invokeScopedCredentialOperation({
      ...request, authorization: context.authorization, credential: context.credential,
      callResource: (options: HubSpotResourceInput) =>
        context.callbacks.callResource({...options, currentBeforeSend: context.callbacks.current}),
      operation: HUBSPOT_ACCOUNT_DETAILS_OPERATION, maxResponseBytes: bounds.maxResponseBytes, signal,
    }) as HubSpotResponse,
    charge: async bytes => context.callbacks.chargeResponse(bytes),
    project: bytes => project(bytes, originalPortalId, bounds.maxResponseBytes, bounds.maxNodes, bounds.maxDepth),
    consume: async charge => context.callbacks.consumeObservation(charge),
    failure: (message, name, code, cause, response) =>
      new HubSpotAccountObservationFailure(message, name, code, cause, response),
  });
}
