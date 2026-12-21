// Pinned MoonBit compiler's JS representation of raised results. This adapter
// handles runtime results, not provider data.
import {runtimeIsOk, runtimeIsError, runtimeField} from './compiler-binding.generated.mjs';

// A static view for selected synchronous bindings. Generic checked() still
// exposes opaque data until its actual caller identifies the result family.
export type SynchronousRuntimeData = void | null | boolean | number | bigint | string |
  (object & Readonly<{then?: never}>);
export type SynchronousResultCheck = (result: unknown) => SynchronousRuntimeData;

export function checked(result: unknown): unknown {
  if (runtimeIsOk(result)) return runtimeField(result, 0);
  if (runtimeIsError(result)) {
    throw moonBitHostFailure(runtimeField(result, 0));
  }
  throw Object.assign(new Error('InvalidHostRuntimeResult'), {code: 'InvalidHostRuntimeResult'});
}

export function moonBitHostFailure(cause: unknown): Error {
  return Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'});
}

type HostOperationIssue = string | Readonly<{_0: string; _1: unknown}>;

export function requireInstalledHostOperation<T>(
  reply: Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: HostOperationIssue}>,
  failure: (code: string, cause?: unknown) => Error,
): T {
  if (reply.$tag === 1) return reply._0;
  const issue = reply._0;
  throw typeof issue === 'string' ? failure(issue) : failure(issue._0, issue._1);
}

export class StrategyHostError extends Error {
  declare code: string;
  declare primaryFailure?: unknown;
  declare primaryDiagnostic?: unknown;
  declare cleanupErrors: readonly unknown[];
  declare cleanupPending?: boolean;
  declare cleanupHandle?: unknown;

  constructor(code: string) { super(code); this.code = code; }
}
