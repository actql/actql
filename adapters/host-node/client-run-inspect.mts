// Reuse authorized current-only Owner observations and retained original Run
// evidence. No preparation, acquisition, dispatch or control mutation is used.
import {inspectHasPark, readBoundedInspectWire, snapshotClientRequest, validInspectHostInput,
  validRunInspectView, validRunRef} from '../../packages/client-wire/index.mjs';
import {checked} from '../host-common/runtime-result.mjs';

import type {WireClientBodyByOperation, WireOwnerCursor, WireOwnerRef, WireRunRef, WireRunView} from
  '../../packages/client-wire/index.js';

type InspectRequest = WireClientBodyByOperation['inspect-run'] & Readonly<{
  principalId: string;
  signal?: AbortSignal;
}>;
type InspectOperation = Readonly<{principalId: string; indexKey: WireRunRef; purpose: 'inspect'}>;
type DebugPause = Readonly<{
  runRef: WireRunRef; revision: number; logicalMapCid?: string | null; pausedAt: number; expiresAt: number;
  ttlPolicy?: string; startRevision?: number; controlRevision?: number; committedGeneration?: number;
  completedStepId?: string; nextStepId?: string; resumeAvailable?: boolean;
}>;
type InspectReadWorkspace = Readonly<{
  begin(request: InspectRequest): unknown;
  metadata(request: InspectRequest, bytes: number): unknown;
  close(request: InspectRequest, error?: unknown): unknown;
}>;
type Observations<RunState> = Readonly<{
  owners: readonly Readonly<{
    kind: string;
    owner: string;
    snapshot?: Readonly<{value: RunState}>;
  }>[];
  revisionVector: readonly Readonly<{owner: WireOwnerRef; snapshotCid?: string}>[];
}>;
type InspectOriginal<Definition> = Readonly<{
  runDefinition: Definition;
  runAdmissionEvidence?: Readonly<{prepared?: string; authorization?: string}>;
  inspectPark?(): string | undefined;
}>;
export type NodeInspectRun = <Original, State>(scopeCid: string, runDefinitionCid: string,
  authorize: () => boolean | PromiseLike<boolean>, current: () => void,
  lookup: () => Original | undefined, observe: () => Observations<State> | PromiseLike<Observations<State>>) =>
  Promise<{original: Original; prepared: string; authorization: string; state: State; snapshotCid: string} |
    {failure: unknown}>;
export type InspectProjection = Readonly<{
  limitsValid(bytes: number, nodes: number, depth: number): boolean;
  parkBytes(namespaceUnits: number, runIdUnits: number): number;
  parkWire(wire: string, pausedAt: string, expiresAt: string): unknown;
}>;
type InspectInstallation<Definition, Prepared, Authorization, RunState,
  Original extends InspectOriginal<Definition>> = Readonly<{
  projection: InspectProjection;
  selectOriginal: NodeInspectRun;
  authorize(request: InspectRequest, operation: InspectOperation): boolean | PromiseLike<boolean>;
  authorizeCurrent(request: InspectRequest, operation: InspectOperation): boolean | PromiseLike<boolean> | undefined;
  authorizeResume?(request: InspectRequest): boolean | undefined;
  observeDebugPause?(request: InspectRequest, current: () => boolean, canResume: (() => boolean) | undefined,
    original: Original, reserveOriginal?: (bytes: number) => unknown): DebugPause | undefined;
  readWorkspace?: InspectReadWorkspace;
  observeOwners(request: InspectRequest & Readonly<{cursors: readonly WireOwnerCursor[]; maxEntries: number}>):
    Observations<RunState> | PromiseLike<Observations<RunState>>;
  lookupOriginal(ref: WireRunRef): Original | undefined;
  control: Readonly<{
    admitRunEvidence(kind: 'prepared_invocation', wire: string, limits: InspectRequest): Prepared;
    admitRunEvidence(kind: 'run_authorization', wire: string, limits: InspectRequest): Authorization;
    readCurrentClientRunView(definition: Definition, prepared: Prepared, authorization: Authorization,
      ref: WireRunRef, state: RunState, snapshotCid: string, limits: InspectRequest, debugParkWire?: string): string;
  }>;
}>;

const sameDebugPause = (original: DebugPause, current: DebugPause | undefined): current is DebugPause =>
  current !== undefined && (Object.keys(original) as (keyof DebugPause)[]).every(key => original[key] === current[key]);

export function installClientRunInspect<Definition, Prepared, Authorization, RunState,
  Original extends InspectOriginal<Definition> = InspectOriginal<Definition>>(
  {projection, selectOriginal, authorize, authorizeCurrent, observeOwners, lookupOriginal, control,
    observeDebugPause, authorizeResume, readWorkspace}:
    InspectInstallation<Definition, Prepared, Authorization, RunState, Original>) {
  if ([selectOriginal, authorize, authorizeCurrent, observeOwners, lookupOriginal].some(port => typeof port !== 'function') ||
      typeof control?.readCurrentClientRunView !== 'function' ||
      typeof control?.admitRunEvidence !== 'function' ||
      typeof projection?.limitsValid !== 'function' || typeof projection.parkBytes !== 'function' ||
      typeof projection.parkWire !== 'function' ||
      observeDebugPause !== undefined && [observeDebugPause, readWorkspace?.begin, readWorkspace?.metadata,
        readWorkspace?.close].some(method => typeof method !== 'function')) {
    throw new TypeError('InvalidClientRunInspectInstallation');
  }
  const denied = () => Object.assign(new Error('RunObservationAccessDenied'),
    {code: 'RunObservationAccessDenied'});
  const unavailable = () => Object.assign(new Error('ClientOperationUnavailable'),
    {code: 'ClientOperationUnavailable'});
  return async <Result,>(request: InspectRequest, consume: (view: WireRunView) => Result) => {
    if (typeof consume !== 'function') throw new TypeError('InvalidClientRunInspectConsumer');
    const {signal, ...data} = request;
    const selected = Object.freeze({...snapshotClientRequest(data) as typeof data, ...(signal === undefined ? {} : {signal})});
    if (!validInspectHostInput(validRunRef(selected.ref), () =>
      projection.limitsValid(selected.maxWireBytes, selected.maxNodes, selected.maxDepth))) {
      throw new TypeError('InvalidClientRunInspectRequest');
    }
    signal?.throwIfAborted();
    const operation = Object.freeze({principalId: selected.principalId, indexKey: selected.ref, purpose: 'inspect' as const});
    const requireCurrent = () => {
      signal?.throwIfAborted();
      const allowed = authorizeCurrent(selected, operation);
      if (allowed !== true) {
        if (typeof allowed === 'object' && typeof allowed?.then === 'function') void Promise.resolve(allowed).catch(() => {});
        throw denied();
      }
      signal?.throwIfAborted();
    };
    const found = await selectOriginal(selected.ref.authorityScopeCid, selected.ref.runDefinitionCid,
      () => authorize(selected, operation), requireCurrent, () => lookupOriginal(selected.ref),
      () => observeOwners({...selected, cursors: [], maxEntries: 1}));
    if ('failure' in found) throw found.failure;
    requireCurrent();
    const {original, state, snapshotCid} = found;
    const prepared = control.admitRunEvidence('prepared_invocation', found.prepared, selected);
    const authorization = control.admitRunEvidence('run_authorization', found.authorization, selected);
    const project = (debugParkWire: string) => {
      const wire = control.readCurrentClientRunView(original.runDefinition, prepared, authorization,
        selected.ref, state, snapshotCid, selected, debugParkWire);
      const view = readBoundedInspectWire(wire, selected.maxWireBytes, Buffer.byteLength, JSON.parse);
      if (!validRunInspectView(view, selected.ref)) {
        throw new TypeError('InvalidClientHostRunView');
      }
      return view;
    };
    const current = () => {requireCurrent(); return true;};
    const pause = observeDebugPause?.(selected, current, undefined, original);
    if (!inspectHasPark(pause)) {
      const retainedPark = original.inspectPark?.();
      const view = project(retainedPark ?? '');
      if (retainedPark !== undefined && original.inspectPark?.() !== retainedPark) throw unavailable();
      requireCurrent();
      return await consume(view);
    }
    let primary;
    readWorkspace!.begin(request);
    try {
      const {run_id: runId} = state as {run_id?: unknown};
      const parkBytes = projection.parkBytes(selected.ref.namespaceId.length, typeof runId === 'string' ? runId.length : 0);
      readWorkspace!.metadata(request, parkBytes);
      requireCurrent();
      const canResume = authorizeResume === undefined ? undefined : () => authorizeResume(selected) === true;
      const reserveOriginal = canResume === undefined ? undefined
        : (bytes: number) => readWorkspace!.metadata(request, parkBytes + bytes);
      const capability = canResume === undefined ? pause :
        observeDebugPause!(selected, current, canResume, original, reserveOriginal);
      if (capability === undefined || !sameDebugPause(pause, capability)) throw unavailable();
      const debugParkWire = checked(projection.parkWire(JSON.stringify(capability),
        new Date(capability.pausedAt).toISOString(), new Date(capability.expiresAt).toISOString())) as string;
      const view = project(debugParkWire);
      const live = observeDebugPause!(selected, current, canResume, original, reserveOriginal);
      if (!sameDebugPause(capability, live)) throw unavailable();
      requireCurrent();
      return await consume(view);
    } catch (error) {primary = error; throw error;}
    finally {readWorkspace!.close(request, primary);}
  };
}
