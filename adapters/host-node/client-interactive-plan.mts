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
export type ReadStaticPlan = <Value>(maxWireBytes: number, authorize: () => unknown,
  live: () => void, readOriginal: (retainEgress: AcquiredPlanEgress) => unknown,
  wireBytes: (wire: string) => number, decode: (wire: string) => unknown,
  pure: (view: unknown) => boolean, effectful: (view: unknown) => boolean,
  authorizeDebug: () => boolean, deliver: PlanDelivery<Value>) =>
  Promise<Readonly<{value: Value} | {failure: unknown}>>;
type StaticPlanInstallation<Request> = Readonly<{
  read: ReadStaticPlan;
  authorize: (request: Request) => boolean | PromiseLike<boolean>;
  authorizeDebugEntry?: (request: Request) => boolean;
  readOriginal: (request: Request, retainAcquiredEgress: AcquiredPlanEgress) => unknown;
}>;

export function installClientStaticPlan<Request extends StaticPlanRequest>(
  {read, authorize, authorizeDebugEntry, readOriginal}: StaticPlanInstallation<Request>,
) {
  if (typeof read !== 'function' || typeof authorize !== 'function' || typeof readOriginal !== 'function') {
    throw new TypeError('InvalidClientStaticPlanInstallation');
  }
  return async <Value = StaticPlanView,>(request: Request, deliver: PlanDelivery<Value> =
    (view, current) => {current(); return view as Value;}) => {
    const result = await read<Value>(request.maxWireBytes, () => authorize(request),
      () => request.signal?.throwIfAborted(), retain => readOriginal(request, retain),
      wire => Buffer.byteLength(wire, 'utf8'), JSON.parse, validWirePlanViewShape,
      validWireEffectfulStaticPlanViewShape, () => authorizeDebugEntry?.(request) === true, deliver);
    if ('failure' in result) throw result.failure;
    return result.value;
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
