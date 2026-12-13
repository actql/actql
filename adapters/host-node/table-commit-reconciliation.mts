// Observe the original Catalog operation without claiming or sending a write.
import type {projectOriginalTableCommitResponse} from './table-commit-outcome.mjs';

type Limits = Parameters<typeof projectOriginalTableCommitResponse>[0]['limits'];
type Bridge = Readonly<{
  reconcileOperation(operation: unknown, signal?: AbortSignal): Promise<unknown>;
}>;
type Operation = Readonly<{request_cid: string; catalog_identity_cid: string}>;
type LookupReply = Readonly<{ok?: unknown; result?: unknown}>;

const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };

export async function observeOriginalTableOperation(
  operation: Operation, bridge: Bridge, limits: Limits, signal?: AbortSignal,
) {
  const result = await bridge.reconcileOperation(operation, signal);
  signal?.throwIfAborted();
  const responseBytes = Buffer.from(JSON.stringify(result));
  if (responseBytes.byteLength > limits.maxWireBytes) fail('TableCommitResponseLimit');
  const observed = JSON.parse(responseBytes.toString('utf8')) as LookupReply | null;
  if (typeof observed?.ok !== 'boolean' || observed.result === null ||
      observed.result === undefined) return undefined;
  return {statusCode: observed.ok ? 200 : 409, responseBytes};
}
