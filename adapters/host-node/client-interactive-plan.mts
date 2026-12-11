// Static planning reuses the installed preparation and compiler owners. This
// service has no request journal, Source acquisition or execution dependency.
import {validWirePlanViewShape, validWireEffectfulStaticPlanViewShape} from '../../packages/client-wire/index.mjs';
import type {WirePlanView, WireEffectfulStaticPlanView, WireStaticExplanationView} from '../../packages/client-wire/interactive-control.generated.js';

type StaticPlanRequest = Readonly<{
  maxWireBytes: number;
  maxNodes: number;
  maxDepth: number;
  signal?: AbortSignal;
}>;
type StaticPlanView = WirePlanView | WireEffectfulStaticPlanView;
type AcquiredPlanEgress = (assertCurrent: () => void) => void;
type PlanDelivery<Value> = (view: StaticPlanView, assertCurrent: () => void) => Value;
type StaticPlanInstallation<Request> = Readonly<{
  authorize: (request: Request) => boolean | PromiseLike<boolean>;
  authorizeDebugEntry?: (request: Request) => boolean;
  readOriginal: (request: Request, retainAcquiredEgress: AcquiredPlanEgress) => unknown;
}>;

export function installClientStaticPlan<Request extends StaticPlanRequest>(
  {authorize, authorizeDebugEntry, readOriginal}: StaticPlanInstallation<Request>,
) {
  if (typeof authorize !== 'function' || typeof readOriginal !== 'function') {
    throw new TypeError('InvalidClientStaticPlanInstallation');
  }
  const denied = () => Object.assign(new Error('ClientConnectionDenied'),
    {code: 'ClientConnectionDenied'});
  return async <Value = StaticPlanView,>(request: Request, deliver?: PlanDelivery<Value>) => {
    if (await authorize(request) !== true) throw denied();
    request.signal?.throwIfAborted();
    let acquiredCurrent: (() => void) | undefined;
    const wire = await readOriginal(request, function retainOriginalPlanEgress(assertCurrent) {
      if (acquiredCurrent !== undefined) throw new TypeError('InvalidClientHostPlanView');
      acquiredCurrent = assertCurrent;
    });
    if (typeof wire !== 'string' || Buffer.byteLength(wire, 'utf8') > request.maxWireBytes) {
      throw new TypeError('InvalidClientHostPlanView');
    }
    const view: unknown = JSON.parse(wire);
    const pure = validWirePlanViewShape(view);
    if (!pure && !validWireEffectfulStaticPlanViewShape(view)) {
      throw new TypeError('InvalidClientHostPlanView');
    }
    // No prepared handle or Plan authority crosses the read boundary. Current
    // access is checked again after asynchronous preparation.
    request.signal?.throwIfAborted();
    if (await authorize(request) !== true ||
        pure && view.capabilities.debug_entry === true && authorizeDebugEntry?.(request) !== true) throw denied();
    let delivering = true;
    const assertCurrent = () => {
      if (!delivering) throw denied();
      request.signal?.throwIfAborted();
      acquiredCurrent?.();
    };
    try {
      if (deliver !== undefined) return deliver(view as StaticPlanView, assertCurrent);
      assertCurrent();
      return view as StaticPlanView;
    } finally {
      acquiredCurrent = undefined;
      delivering = false;
    }
  };
}

type StaticExplanationWires = Readonly<{plan: unknown; facts: unknown; context: unknown}>;
type StaticExplanationVisit<Value> = (wires: StaticExplanationWires, current: () => unknown) => Promise<Value>;
type StaticExplanationRead<Value> = Readonly<{value: Value} | {failure: unknown}>;
export type ReadStaticExplanation = <Value>(bytes: number, nodes: number, depth: number,
  authorize: () => unknown, live: () => void, authorizeEgress: () => unknown,
  authorizeDebugEntry: () => boolean, withOriginal: (visit: StaticExplanationVisit<Value>) => unknown,
  deliver: (wire: string) => Value | PromiseLike<Value>) => Promise<StaticExplanationRead<Value>>;
type StaticExplanationInstallation<Request> = Readonly<{
  read: ReadStaticExplanation;
  authorize(request: Request): unknown;
  authorizeEgress(request: Request): unknown;
  authorizeDebugEntry?: (request: Request) => boolean;
  withOriginal<Value>(request: Request, visit: StaticExplanationVisit<Value>): Value | PromiseLike<Value>;
}>;

export function installClientStaticEffectExplanation<Request extends StaticPlanRequest>(
  {read, authorize, authorizeEgress, authorizeDebugEntry, withOriginal}: StaticExplanationInstallation<Request>,
) {
  if (![read, authorize, authorizeEgress, withOriginal].every(port => typeof port === 'function')) {
    throw new TypeError('InvalidClientStaticExplanationInstallation');
  }
  return async function readStaticEffectExplanation<Value>(request: Request,
    consume: (view: WireStaticExplanationView) => Value | PromiseLike<Value>) {
    if (typeof consume !== 'function') throw new TypeError('InvalidClientStaticExplanationConsumer');
    const {maxWireBytes, maxNodes, maxDepth, signal} = request;
    const result = await read<Value>(maxWireBytes, maxNodes, maxDepth, () => authorize(request),
      () => signal?.throwIfAborted(), () => authorizeEgress(request),
      () => authorizeDebugEntry?.(request) === true, visit => withOriginal(request, visit),
      wire => consume(JSON.parse(wire) as WireStaticExplanationView));
    if ('failure' in result) throw result.failure;
    return result.value;
  };
}
