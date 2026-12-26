import {ClientError} from '@actql/sdk';
import type {ResourceDiscoveryRequest} from '../host-node/client-http.mjs';

type DiscoveryRequest<Operation extends ResourceDiscoveryRequest['operation']> =
  Omit<Extract<ResourceDiscoveryRequest, {operation: Operation}>['request'], 'principalId'>;
type DiscoveryReply = Readonly<{ok: true; value: unknown}> |
  Readonly<{ok: false; code: string; violation?: string}>;
type ResourceDiscoveryAuthority = Readonly<{
  peek(request: DiscoveryRequest<'resource-peek'>): Promise<DiscoveryReply>;
  list(request: DiscoveryRequest<'resources'>): DiscoveryReply;
  inspect(request: DiscoveryRequest<'resource-inspect'>): DiscoveryReply;
}>;
export type ResourceDiscoveryAdmission = Readonly<{$tag: 1; _0: ResourceDiscoveryAuthority}> |
  Readonly<{$tag: 0; _0: string}>;

async function discoverInstalledSite(operation: ResourceDiscoveryRequest['operation'], request: object,
  admission: ResourceDiscoveryAdmission, lifetime: AbortSignal, pending: Set<Promise<unknown>>) {
  if (admission.$tag === 0) throw new ClientError(admission._0);
  const {list, inspect, peek} = admission._0;
  const original = request as {signal?: AbortSignal};
  const signal = original.signal === undefined ? lifetime : AbortSignal.any([lifetime, original.signal]);
  try {
    signal.throwIfAborted();
    const input = {...request, signal};
    let selected: DiscoveryReply | Promise<DiscoveryReply>;
    switch (operation) {
      case 'resources': selected = list(input as DiscoveryRequest<'resources'>); break;
      case 'resource-inspect': selected = inspect(input as DiscoveryRequest<'resource-inspect'>); break;
      case 'resource-peek': selected = peek(input as DiscoveryRequest<'resource-peek'>); break;
    }
    const result = Promise.resolve(selected).then(reply => {
      if (reply.ok) return reply.value;
      const {code, violation} = reply;
      throw Object.assign(new Error(code), {code,
        ...(violation === undefined ? {} : {violation: Object.freeze(JSON.parse(violation))})});
    });
    pending.add(result);
    try {
      const reply = await result;
      signal.throwIfAborted();
      return reply;
    } finally {pending.delete(result);}
  } catch (cause) {
    if (cause instanceof ClientError) throw cause;
    if (cause instanceof Error && 'code' in cause && typeof cause.code === 'string') {
      throw new ClientError(cause.code, {cause});
    }
    throw cause;
  }
}

export function openInstalledResourceDiscovery() {
  const lifetime = new AbortController();
  const reads = new Set<Promise<unknown>>();
  return {
    discover: (operation: ResourceDiscoveryRequest['operation'], request: object, admission: ResourceDiscoveryAdmission) =>
      discoverInstalledSite(operation, request, admission, lifetime.signal, reads),
    async close() {
      lifetime.abort();
      await Promise.allSettled(reads);
    },
  };
}
