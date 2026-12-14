import {openRequestPreparation, cleanupRequestInput} from '../local-node/request-preparation-adapter.mjs';
import {physicalContentReadWindowBytes} from '../store-local/publication-store-io.mjs';
import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import {ResultDeliveryError} from '../host-common/result-delivery.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {types as nodeTypes} from 'node:util';

import type {RequestPreparationState} from '../local-node/request-preparation-adapter.mjs';
import type {installResultAccessService} from '../host-common/result-access.mjs';
import type {installClientRunExplanation} from './client-run-explanation.mjs';
import type {ControlReadRequest, installClientRunSample} from './client-run-plan.mjs';
import type {installClientRunInspect} from './client-run-inspect.mjs';
import type {Handler} from './in-process-client.mjs';
import type {bindJournalSavedRunRead} from './client-saved-run-original.mjs';

type ResultWorkspace = NonNullable<Parameters<typeof installResultAccessService>[0]['readWorkspace']>;
type ResultRequest = Parameters<ResultWorkspace['begin']>[0];
type JournalRequest = Parameters<Handler<'submit-intent' | 'submit-named-intent' | 'restart-intent' |
  'lookup-submission' | 'lookup-request' | 'checkpoints' | 'checkpoint-review' | 'resolve'>>[0];
type ResultMetadataRequest = ResultRequest | Parameters<Handler<
  'delivery-attempt' | 'attach' | 'status' | 'wait' | 'owner-observations' | 'cancel' | 'lookup-cancellation' | 'cancel-request'>>[0] | JournalRequest | ExplanationRequest;
type ExplanationRequest = Parameters<Parameters<typeof installClientRunExplanation>[0]['authorize']>[0];
type ExplainOriginalMatch = Parameters<typeof installClientRunExplanation>[0]['readWorkspace']['sameExplanationOriginal'];
type InspectionRequest = Parameters<Parameters<typeof installClientRunInspect>[0]['authorize']>[0];
type SampleRequest = Parameters<Parameters<typeof installClientRunSample>[0]['authorize']>[0];
type Request = ResultMetadataRequest | ExplanationRequest | InspectionRequest | ControlReadRequest | SampleRequest;
type ExplanationKind = 'run-explanation' | 'run-explanation-context';
type ExplanationExtent = Readonly<{storedBytes: number; contextBytes?: number; invocationTemplateBytes?: number}>;
type RowAdmission = Awaited<ReturnType<ResultWorkspace['row']>>;
type Limits = Parameters<ResultWorkspace['prepare']>[2];
type FrameLimits = Parameters<ResultWorkspace['prepare']>[3];
type Metadata = Pick<Parameters<ResultWorkspace['prepare']>[1],
  'payloadBytes' | 'rowCount' | 'resultSchemaWire' | 'resultFields'>;
type RequestMemory = RequestPreparationState['context']['requestMemory'];

// Parent and raw Common Results stay opaque at this boundary.
type ReadBinding<Args extends unknown[] = []> =
  (parent: unknown, request: Request, ...args: Args) => unknown;
type ReserveCaptureScratch = (peak: number) => boolean;
type ReserveJournalScratch = (reserve: () => boolean) => boolean;
type JournalReadFunding = Parameters<ReturnType<typeof bindJournalSavedRunRead>>[3];
type Runtime = Readonly<{
  clientBindNodeJournalReadFunding(
    decode: (submission: boolean, phase: string, bytes: number, textUnits: bigint, nodes: number, depth: number) => boolean,
    construction: (peak: number) => void, nested: JournalReadFunding['nested'],
    body: (bytes: number) => void,
  ): JournalReadFunding;
  clientProgramReserveRequestResultRead:
    ReadBinding<[maxRow: number, frame: number, schemaUnits: number, maxNodes: number, desiredWindow: number]>;
  clientProgramGrowRequestResultReadFrame: ReadBinding<[units: number]>;
  clientProgramBeginRequestResultReadWire: ReadBinding<[payloadBytes: bigint, rowCount: bigint]>;
  clientProgramBeginCanonicalRequestResultReadWire?: ReadBinding<[payloadBytes: bigint, rowCount: bigint]>;
  clientProgramFundRequestResultReadWireRows: ReadBinding<[rows: readonly string[]]>;
  clientProgramReserveRequestResultMetadata: ReadBinding<[bytes: number]>;
  clientProgramReserveRequestResultConstruction?: ReadBinding<[peak: number]>;
  clientProgramWithRequestResultCaptureScratch?: ReadBinding<[
    use: (reserve: ReserveCaptureScratch) => boolean]>;
  clientProgramWithRequestEffectDispatchOriginal?: ReadBinding<[
    write: (fund: ReserveJournalScratch) => boolean]>;
  clientProgramReserveRequestJournalRowConstruction?: ReadBinding<[bytes: number, nodes: number, depth: number]>;
  clientProgramReserveRequestResultJournalDecode?: ReadBinding<[
    submission: boolean, phase: string, bytes: number, textUnits: bigint, nodes: number, depth: number
  ]>;
  clientProgramRetainRequestResultMetadataData: ReadBinding<[slot: number, nodes: number, textUnits: number]>;
  clientProgramReleaseRequestResultMetadata: ReadBinding<[slot: number]>;
  clientProgramFinishRequestResultMetadata: ReadBinding;
  clientProgramHoldRequestResultMetadata?: ReadBinding;
  clientProgramReconcileRequestResultReadSerializer: ReadBinding<[serializer: unknown]>;
  clientProgramBeginRequestExplanationRead: ReadBinding;
  clientProgramReserveRequestExplanationRead:
    ReadBinding<[storedBytes: number, maxWireBytes: number, maxNodes: number, maxDepth: number]>;
  clientProgramReadRequestExplanation: ReadBinding<[
    definition: string, compiledPlan: string | undefined, planView: string | undefined, facts: string | undefined,
    program: string, parameters: string, namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
    storedBytes: number, maxWireBytes: number, maxNodes: number, maxDepth: number,
    executionDecisions: object | undefined
  ]>;
  clientProgramBeginRequestExplanationContextRead: ReadBinding;
  clientProgramReserveRequestExplanationContextRead:
    ReadBinding<[storedBytes: number, contextBytes: number, invocationTemplateBytes: number,
      maxWireBytes: number, maxNodes: number, maxDepth: number]>;
  clientProgramReadRequestExplanationContext: ReadBinding<[
    definition: string, compiledPlan: string | undefined, planView: string | undefined, facts: string | undefined,
    context: string | undefined, template: string | undefined, program: string, parameters: string,
    namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
    storedBytes: number, maxWireBytes: number, maxNodes: number, maxDepth: number
  ]>;
  clientProgramRequestExplanationReadIssueCode(issue: unknown): string;
  clientProgramSameSavedRunExplanationOriginal: ExplainOriginalMatch;
}>;
type Configuration = Readonly<{
  runtime: Runtime & RequestPreparationState['context']['runtime'];
  requestMemory?: RequestMemory;
  assertCurrent(): undefined;
}>;
type ExplanationOperation = Readonly<{
  principalId: string;
  purpose: ExplanationKind;
  indexKey: ExplanationRequest['ref'];
}>;
type Entry = {
  request: Request;
  state: RequestPreparationState;
  control?: object;
  retained: unknown;
  active: boolean;
  rowUnits: number;
  window?: number;
  prepared: boolean;
  metadataActive: boolean;
  physical: {
    receiver: unknown;
    status(): Readonly<{pending?: unknown}>;
    retry(): unknown;
  }[];
  unknownPhysical: boolean;
  explanation?: {
    operation: ExplanationOperation;
    selected: ExplanationRequest;
    prepared: boolean;
    storedBytes?: number;
    rendered?: boolean;
  };
};

const nonnegativeInt32 = (value: number | undefined) => Number.isSafeInteger(value) && value! >= 0 && value! <= 2147483647;

function checkedExplanation(
  result: unknown, runtime: Runtime, explanationIssueCode: Runtime['clientProgramRequestExplanationReadIssueCode'],
) {
    if (runtimeIsError(result)) {
      const issue = runtimeField(result, 0);
      const code = Reflect.apply(explanationIssueCode, runtime, [issue]);
      if (typeof code !== 'string' || code.length < 1 || code.length > 128) {
        throw Object.assign(new Error('InvalidHostRuntimeResult'), {code: 'InvalidHostRuntimeResult'});
      }
      throw Object.assign(new Error(code, {cause: issue}), {code});
    }
    return checked(result);
}

// The installed Result owner supplies the original runtime/policy. A READ is
// one existing Request admission, independent of its retired producing Run.
// These instance-local limits are not a separately reserved Host RAM pool.
export function createLocalResultReadWorkspace({runtime, requestMemory, assertCurrent}: Configuration) {
  const reserve = runtime.clientProgramReserveRequestResultRead;
  const grow = runtime.clientProgramGrowRequestResultReadFrame;
  const beginWire = runtime.clientProgramBeginRequestResultReadWire;
  const beginCanonicalWire = runtime.clientProgramBeginCanonicalRequestResultReadWire;
  const fundRows = runtime.clientProgramFundRequestResultReadWireRows;
  const metadata = runtime.clientProgramReserveRequestResultMetadata;
  const construction = runtime.clientProgramReserveRequestResultConstruction;
  const captureScratch = runtime.clientProgramWithRequestResultCaptureScratch;
  const journalConstruction = runtime.clientProgramReserveRequestJournalRowConstruction;
  const journalDecode = runtime.clientProgramReserveRequestResultJournalDecode;
  const retainData = runtime.clientProgramRetainRequestResultMetadataData;
  const releaseMetadata = runtime.clientProgramReleaseRequestResultMetadata;
  const finishMetadata = runtime.clientProgramFinishRequestResultMetadata;
  const holdMetadata = runtime.clientProgramHoldRequestResultMetadata;
  const reconcileSerializer = runtime.clientProgramReconcileRequestResultReadSerializer;
  const beginExplanation = runtime.clientProgramBeginRequestExplanationRead;
  const reserveExplanation = runtime.clientProgramReserveRequestExplanationRead;
  const renderExplanation = runtime.clientProgramReadRequestExplanation;
  const beginExplanationContext = runtime.clientProgramBeginRequestExplanationContextRead;
  const reserveExplanationContext = runtime.clientProgramReserveRequestExplanationContextRead;
  const renderExplanationContext = runtime.clientProgramReadRequestExplanationContext;
  const explanationIssueCode = runtime.clientProgramRequestExplanationReadIssueCode;
  if (typeof assertCurrent !== 'function') {
    throw Object.assign(new Error('ResultReadCapacityUnavailable'), {code: 'ResultReadCapacityUnavailable'});
  }
  const context = Object.freeze({runtime, requestMemory});

  const reads = new Map<Request, Entry>();
  let closing = false;
  const unavailable: () => never = () => {throw Object.assign(new Error('ForeignResultReadWorkspace'),
    {code: 'ForeignResultReadWorkspace'});};
  const original = (request: Request) => reads.get(request) ?? unavailable();
  function reserveMetadata(entry: Entry, bytes: number): undefined {
    if (!Number.isSafeInteger(bytes) || bytes < 0 || bytes > 2147483647) unavailable();
    assertCurrent();
    checked(Reflect.apply(metadata, runtime, [entry.state.parent, entry.request, bytes]));
    entry.metadataActive = true;
  }
  const pending = (entry: Entry) => {
    if (entry.active) return true;
    if (entry.unknownPhysical) return true;
    return entry.physical.some(child => {
      try {return Reflect.apply(child.status, child.receiver, []).pending !== false;}
      catch {return true;}
    });
  };
  function retire(entry: Entry) {
    if (pending(entry)) return false;
    // These semantic aliases must disappear before the existing Request can
    // settle. Physical cleanup responsibility remains on this SAME entry.
    if (entry.explanation !== undefined) entry.explanation = undefined;
    cleanupRequestInput(entry.state);
    reads.delete(entry.request);
    return true;
  }
  async function retry(entry: Entry) {
    if (entry.active) return Object.freeze({pending: true});
    for (const child of entry.physical) {
      let stopped = false;
      try {stopped = Reflect.apply(child.status, child.receiver, []).pending === false;} catch {}
      if (!stopped) await Reflect.apply(child.retry, child.receiver, []);
    }
    return Object.freeze({pending: !retire(entry)});
  }
  function cleanupFailure(entry: Entry, cause: unknown) {
    const error = Object.assign(new Error('ResultReadCleanupPending', {cause}), {
      code: 'ResultReadCleanupPending', cleanupPending: true, primaryFailure: cause,
      cleanupHandle: Object.freeze({status: () => Object.freeze({pending: reads.has(entry.request)}),
        retry: () => retry(entry)}),
    });
    return error;
  }
  function beginEntry(request: Request, control: object | undefined, explanation: false): undefined;
  function beginEntry(request: ExplanationRequest, control: undefined, explanation: ExplanationKind): ExplanationOperation;
  function beginEntry(request: Request, control: object | undefined, explanation: false | ExplanationKind) {
    if (closing || reads.has(request)) unavailable();
    assertCurrent();
    const retained = control === undefined ? undefined : Object.getOwnPropertyDescriptor(control, 'retainResultReadMetadata')?.value;
    const entry: Entry = {request, state: {context}, control, retained, active: true, rowUnits: 0,
      prepared: false, metadataActive: false, physical: [], unknownPhysical: false};
    reads.set(request, entry);
    try {
      openRequestPreparation(entry.state, request, assertCurrent, () => pending(entry));
      if (explanation) {
        const begin = explanation === 'run-explanation-context' ? beginExplanationContext : beginExplanation;
        checkedExplanation(Reflect.apply(begin, runtime, [entry.state.parent, request]), runtime, explanationIssueCode);
        // Only after the structural entry reservation: one public read owns
        // this memo across its before/after Account checks, never another read.
        const operation = Object.freeze({principalId: request.principalId,
          purpose: explanation, indexKey: Object.freeze({...(request as ExplanationRequest).ref})});
        // The ingress already owns the immutable connection. Capture only
        // this bounded read's scalars/ref here, after its fixed entry admits
        // the snapshot. No second serialization of connection/Source input.
        const selected = Object.freeze({principalId: operation.principalId,
          connection: (request as ExplanationRequest).connection, ref: operation.indexKey,
          maxWireBytes: (request as ExplanationRequest).maxWireBytes, maxNodes: (request as ExplanationRequest).maxNodes,
          maxDepth: (request as ExplanationRequest).maxDepth, signal: (request as ExplanationRequest).signal});
        entry.explanation = {operation, selected, prepared: false};
        return operation;
      }
    } catch (cause) {
      entry.active = false;
      try {retire(entry);} catch {throw cleanupFailure(entry, cause);}
      throw cause;
    }
  }
  const workspace = Object.freeze({
    sameExplanationOriginal: runtime.clientProgramSameSavedRunExplanationOriginal,
    begin(request: Request, control?: object) {
      if (closing || reads.has(request)) unavailable();
      if ([reserve, grow, beginWire, fundRows, metadata, retainData, releaseMetadata, finishMetadata, reconcileSerializer].some(method => typeof method !== 'function')) {
        throw Object.assign(new Error('ResultReadCapacityUnavailable'), {code: 'ResultReadCapacityUnavailable'});
      }
      // Retain the original before any fallible platform/Core constructor.
      beginEntry(request, control, false);
    },
    beginExplanation(request: ExplanationRequest) {
      if (typeof beginExplanation !== 'function' || typeof reserveExplanation !== 'function' ||
          typeof renderExplanation !== 'function' || typeof explanationIssueCode !== 'function') {
        throw Object.assign(new Error('RunExplanationReadCapacityUnavailable'),
          {code: 'RunExplanationReadCapacityUnavailable'});
      }
      return beginEntry(request, undefined, 'run-explanation');
    },
    beginExplanationContext(request: ExplanationRequest) {
      if (typeof beginExplanationContext !== 'function' || typeof reserveExplanationContext !== 'function' ||
          typeof renderExplanationContext !== 'function' || typeof explanationIssueCode !== 'function') {
        throw Object.assign(new Error('RunExplanationReadCapacityUnavailable'),
          {code: 'RunExplanationReadCapacityUnavailable'});
      }
      return beginEntry(request, undefined, 'run-explanation-context');
    },
    explanationRequest(request: ExplanationRequest) {
      const entry = original(request);
      if (!entry.active || entry.explanation === undefined) unavailable();
      assertCurrent();
      return entry.explanation.selected;
    },
    prepareExplanation(request: ExplanationRequest, extent: number | ExplanationExtent): undefined {
      const entry = original(request);
      const companion = entry.explanation?.operation.purpose === 'run-explanation-context';
      const storedBytes = companion ? (extent as ExplanationExtent)?.storedBytes : extent as number;
      if (companion && (!nonnegativeInt32((extent as ExplanationExtent)?.contextBytes) ||
          !nonnegativeInt32((extent as ExplanationExtent)?.invocationTemplateBytes))) unavailable();
      if (!entry.active || entry.explanation === undefined || entry.explanation.prepared ||
          !Number.isSafeInteger(storedBytes) || storedBytes < 1 || storedBytes > 2147483647) unavailable();
      assertCurrent();
      const selected = entry.explanation.selected;
      const result = companion
        ? Reflect.apply(reserveExplanationContext, runtime, [entry.state.parent, request, storedBytes,
            (extent as ExplanationExtent).contextBytes, (extent as ExplanationExtent).invocationTemplateBytes, selected.maxWireBytes, selected.maxNodes, selected.maxDepth])
        : Reflect.apply(reserveExplanation, runtime, [entry.state.parent, request, storedBytes,
            selected.maxWireBytes, selected.maxNodes, selected.maxDepth]);
      checkedExplanation(result, runtime, explanationIssueCode);
      entry.explanation.prepared = true;
      entry.explanation.storedBytes = storedBytes;
    },
    renderExplanation(request: ExplanationRequest, stored: unknown): string {
      const entry = original(request);
      if (!entry.active || entry.explanation?.prepared !== true || entry.explanation.rendered) unavailable();
      assertCurrent();
      // The native Journal already bounds every selected original. Parsing
      // this retained Host-private wrapper is physical codec work under the
      // SAME read admission; Common alone interprets the Plan/Facts binding.
      const rejected = (cause?: unknown) => Object.assign(new Error('RunExplanationEncodingRejected', {cause}),
        {code: 'RunExplanationEncodingRejected'});
      if (stored === null || typeof stored !== 'object' || nodeTypes.isProxy(stored)) throw rejected();
      const own = (name: string, optional = false): unknown => {
        const field = Object.getOwnPropertyDescriptor(stored, name);
        if (field === undefined && optional) return undefined;
        if (field === undefined || !Object.hasOwn(field, 'value')) throw rejected();
        return field.value;
      };
      const definition = own('definitionWire'), evidence = own('admissionEvidenceWire', true),
        facts = own('factsWire', true), program = own('programDefinitionCid'), parameters = own('parameterValuesCid');
      if (typeof definition !== 'string' || typeof program !== 'string' || typeof parameters !== 'string' ||
          evidence !== undefined && typeof evidence !== 'string' || facts !== undefined && typeof facts !== 'string') throw rejected();
      entry.explanation.rendered = true;
      const {selected, operation} = entry.explanation;
      const companion = operation.purpose === 'run-explanation-context';
      const contextWire = companion ? own('contextWire', true) : undefined;
      const templateWire = companion ? own('invocationTemplateWire', true) : undefined;
      const storedCompiledPlan = own('compiledPlanWire', true);
      const storedPlanView = own('planViewWire', true);
      if (contextWire !== undefined && typeof contextWire !== 'string' ||
          templateWire !== undefined && typeof templateWire !== 'string' ||
          (storedCompiledPlan === undefined) !== (storedPlanView === undefined) ||
          storedCompiledPlan !== undefined && (typeof storedCompiledPlan !== 'string' ||
            typeof storedPlanView !== 'string' || facts === undefined || companion && contextWire === undefined)) throw rejected();
      let plan;
      if (facts !== undefined && (!companion || contextWire !== undefined)) {
        let inline;
        try {inline = evidence === undefined ? undefined : JSON.parse(evidence)?.logicalPlanOriginal;}
        catch (cause) {throw Object.assign(new Error('RunExplanationEncodingRejected', {cause}),
          {code: 'RunExplanationEncodingRejected'});}
        if (storedCompiledPlan !== undefined && inline !== undefined) throw rejected();
        plan = storedCompiledPlan === undefined ? inline :
          {compiledPlanWire: storedCompiledPlan, planViewWire: storedPlanView};
        if (plan === null || typeof plan !== 'object' || Array.isArray(plan) ||
            Object.keys(plan).length !== 2 || typeof plan.compiledPlanWire !== 'string' ||
            typeof plan.planViewWire !== 'string') throw rejected();
      }
      const result = companion
        ? Reflect.apply(renderExplanationContext, runtime, [entry.state.parent, request,
            definition, plan?.compiledPlanWire, plan?.planViewWire, facts, contextWire, templateWire,
            program, parameters, selected.ref.namespaceId, selected.ref.authorityScopeCid, selected.ref.runDefinitionCid,
            entry.explanation.storedBytes, selected.maxWireBytes, selected.maxNodes, selected.maxDepth])
        : Reflect.apply(renderExplanation, runtime, [entry.state.parent, request,
            definition, plan?.compiledPlanWire, plan?.planViewWire, facts,
            program, parameters, selected.ref.namespaceId, selected.ref.authorityScopeCid, selected.ref.runDefinitionCid,
            entry.explanation.storedBytes, selected.maxWireBytes, selected.maxNodes, selected.maxDepth,
            own('executionDecisions', true)]);
      return checkedExplanation(result, runtime, explanationIssueCode) as string;
    },
    metadata(request: Request, bytes: number): undefined {
      const entry = original(request);
      if (!entry.active) unavailable();
      return reserveMetadata(entry, bytes);
    },
    deliveryJournalFunding(request: ResultRequest) {
      const entry = original(request);
      if (!entry.active) unavailable();
      // Only the ordinary delivery journal retains this loan for its terminal retry.
      return (bytes: number) => {
        if (!entry.active && (entry.physical.length === 0 || reads.get(request) !== entry)) unavailable();
        return reserveMetadata(entry, bytes);
      };
    },
    construction(request: Request, peak: number): undefined {
      const entry = original(request);
      if (!entry.active || typeof construction !== 'function' ||
          !Number.isSafeInteger(peak) || peak < 1 || peak > 2147483647) unavailable();
      assertCurrent();
      checked(Reflect.apply(construction, runtime, [entry.state.parent, request, peak]));
      entry.metadataActive = true;
    },
    withCaptureScratch<Value extends SynchronousRuntimeData>(
      request: ResultMetadataRequest, use: (reserve: ReserveCaptureScratch) => Value,
    ): Value {
      const entry = original(request);
      if (!entry.active || typeof captureScratch !== 'function') return unavailable();
      assertCurrent();
      let returned: {value: Value} | undefined, failed: {cause: unknown} | undefined;
      checked(captureScratch(entry.state.parent, request, reserveCapture => {
        try {
          returned = {value: use(reserveCapture)};
          return true;
        } catch (cause) {
          failed = {cause};
          return false;
        }
      }));
      if (failed !== undefined) throw failed.cause;
      if (returned === undefined) return unavailable();
      return returned.value;
    },
    withEffectDispatchOriginal(request: ResultMetadataRequest, write: (fund: ReserveJournalScratch) => void): void {
      const entry = original(request);
      const bind = runtime.clientProgramWithRequestEffectDispatchOriginal;
      if (!entry.active || bind === undefined) return unavailable();
      checked(bind(entry.state.parent, request, fund => {
        write(fund);
        return true;
      }));
    },
    journalConstruction(request: ResultMetadataRequest, bytes: number, nodes: number, depth: number): true {
      const entry = original(request);
      if (!entry.active || typeof journalConstruction !== 'function') unavailable();
      assertCurrent();
      checked(Reflect.apply(journalConstruction!, runtime, [entry.state.parent, request, bytes, nodes, depth]));
      entry.metadataActive = true;
      return true;
    },
    journalDecode(request: ResultMetadataRequest, submission: boolean, phase: string, bytes: number,
      textUnits: bigint, nodes: number, depth: number): true {
      const entry = original(request);
      if (!entry.active || typeof journalDecode !== 'function') unavailable();
      assertCurrent();
      checked(Reflect.apply(journalDecode, runtime,
        [entry.state.parent, request, submission, phase, bytes, textUnits, nodes, depth]));
      entry.metadataActive = true;
      return true;
    },
    journalFunding(request: ResultMetadataRequest, reserveBody = (bytes: number) => workspace.metadata(request, bytes)): JournalReadFunding {
      return runtime.clientBindNodeJournalReadFunding(
        (submission, phase, bytes, textUnits, nodes, depth) =>
          workspace.journalDecode(request, submission, phase, bytes, textUnits, nodes, depth),
        peak => workspace.construction(request, peak),
        (bytes, nodes, depth) => workspace.journalConstruction(request, bytes, nodes, depth),
        reserveBody,
      );
    },
    metadataRetain(request: ResultRequest, slot: number, originalContract: Parameters<ResultWorkspace['metadataRetain']>[2], mode: number) {
      const entry = original(request);
      if (!entry.active || typeof entry.retained !== 'function') unavailable();
      Reflect.apply(entry.retained, entry.control, [entry.state.parent, request, slot, originalContract, mode]);
    },
    metadataData(request: ResultRequest, slot: number, nodes: number, textUnits: number) {
      const entry = original(request);
      if (!entry.active) unavailable();
      checked(Reflect.apply(retainData, runtime,
        [entry.state.parent, request, slot, nodes, textUnits]));
    },
    metadataRelease(request: ResultRequest, slot: number) {
      const entry = original(request);
      if (!entry.active) unavailable();
      checked(Reflect.apply(releaseMetadata, runtime,
        [entry.state.parent, request, slot]));
    },
    metadataFinish(request: Request, retain?: true) {
      const entry = original(request);
      if (!entry.active) unavailable();
      if (!entry.metadataActive) return;
      const finish = retain === true ? holdMetadata : finishMetadata;
      if (typeof finish !== 'function') return unavailable();
      checked(Reflect.apply(finish, runtime, [entry.state.parent, request]));
      entry.metadataActive = false;
    },
    prepare(request: ResultRequest, metadata: Metadata, limits: Limits, frames: FrameLimits,
      canonicalWindow?: number) {
      const entry = original(request);
      if (!entry.active || entry.prepared || canonicalWindow !== undefined &&
          (!Number.isSafeInteger(canonicalWindow) || canonicalWindow < 1)) unavailable();
      assertCurrent();
      const payload = metadata.payloadBytes;
      const rows = metadata.rowCount;
      if (!Number.isSafeInteger(payload) || payload < 0 ||
          !Number.isSafeInteger(rows) || rows < 0) unavailable();
      const maxRow = Math.max(1, Math.min(frames.maxRowBytes, payload));
      const frame = Math.max(1, Math.min(frames.maxFrameBytes, payload));
      let schemaUnits = metadata.resultSchemaWire.length;
      for (const field of metadata.resultFields) schemaUnits += field.length;
      if (!Number.isSafeInteger(schemaUnits) || schemaUnits > 2147483647) unavailable();
      const desired = Math.max(1, Math.min(physicalContentReadWindowBytes,
        frames.maxFrameBytes, limits.maxWireBytes, payload, canonicalWindow ?? physicalContentReadWindowBytes));
      const window = checked(Reflect.apply(reserve, runtime,
        [entry.state.parent, request, maxRow, frame, schemaUnits, limits.maxNodes, desired])) as number;
      if (!Number.isSafeInteger(window) || window < 1 || window > desired) unavailable();
      const begin = canonicalWindow === undefined ? beginWire : beginCanonicalWire;
      if (typeof begin !== 'function') return unavailable();
      checked(Reflect.apply(begin, runtime, [entry.state.parent, request, BigInt(payload), BigInt(rows)]));
      entry.prepared = true;
      entry.window = window;
      return window;
    },
    serializer(request: ResultRequest, value: unknown) {
      const entry = original(request);
      if (!entry.active || entry.prepared !== true) unavailable();
      checked(Reflect.apply(reconcileSerializer, runtime, [entry.state.parent, request, value]));
    },
    rows(request: ResultRequest, rows: readonly string[]) {
      const entry = original(request);
      if (!entry.active || entry.prepared !== true) unavailable();
      checked(Reflect.apply(fundRows, runtime, [entry.state.parent, request, rows]));
    },
    row(request: ResultRequest, units: number): RowAdmission {
      const entry = original(request);
      if (!entry.active || entry.prepared !== true) unavailable();
      if (!Number.isSafeInteger(units) || units < 0) unavailable();
      // Pure local counters consume an already acquired window. Core/current
      // is crossed only at a new geometric high-water constructor boundary.
      if (units <= entry.rowUnits) return {units: entry.rowUnits, window: entry.window!};
      assertCurrent();
      const admitted = checked(Reflect.apply(grow, runtime,
        [entry.state.parent, request, units]));
      const high = runtimeField(admitted, 0) as number, window = runtimeField(admitted, 1) as number;
      if (!Number.isSafeInteger(high) || high < units || !Number.isSafeInteger(window) ||
          window < 1 || window > entry.window!) unavailable();
      entry.rowUnits = high;
      entry.window = window;
      return {units: high, window};
    },
    close(request: Request, failure?: unknown, joinPhysical?: true): undefined {
      const entry = original(request);
      entry.active = false;
      // The canonical delivery failure can join a failed terminal-record
      // write with its SAME original reader failure. Both duties survive;
      // record completion alone cannot release an outstanding physical FD.
      const primary = failure instanceof ResultDeliveryError
        ? Object.getOwnPropertyDescriptor(failure, 'primaryFailure')?.value : undefined;
      for (const original of [failure, primary]) {
        if (original === null || typeof original !== 'object') continue;
        try {
          const pending = Object.getOwnPropertyDescriptor(original, 'cleanupPending');
          const handle = Object.getOwnPropertyDescriptor(original, 'cleanupHandle');
          if (handle === undefined) {
            if (pending?.value === true) entry.unknownPhysical = true;
            continue;
          }
          if (!Object.hasOwn(handle, 'value')) {entry.unknownPhysical = true;continue;}
          const receiver = handle.value;
          // An execution failure wrapper can explicitly report completed
          // cleanup while carrying an empty handle slot.
          if (receiver === undefined && pending?.value === false) continue;
          if (entry.physical.some(child => child.receiver === receiver)) continue;
          const status = Object.getOwnPropertyDescriptor(receiver, 'status')?.value;
          const retry = Object.getOwnPropertyDescriptor(receiver, 'retry')?.value;
          if (typeof status !== 'function' || typeof retry !== 'function') {
            entry.unknownPhysical = true;
          } else entry.physical.push({receiver, status, retry});
        } catch {entry.unknownPhysical = true;}
      }
      let retired: boolean;
      try {retired = retire(entry);} catch (cause) {throw cleanupFailure(entry, failure ?? cause);}
      if (joinPhysical === true && !retired) throw cleanupFailure(entry, failure);
    },
    async closeAll() {
      closing = true;
      for (const entry of reads.values()) await retry(entry);
      return Object.freeze({pending: reads.size !== 0});
    },
  });
  return workspace;
}
