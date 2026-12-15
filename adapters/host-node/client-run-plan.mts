// Read the original compiler evidence of an admitted Run. Authorization is
// current; the stored map never creates an inspection or control permission.
import {resumeControlOperationRef, validClientBody, snapshotClientRequest, validWireRunSampleShape,
  withinResultDescriptionLimits} from
  '../../packages/client-wire/index.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import type {WireClientBodyByOperation, WireRunRef} from '../../packages/client-wire/index.js';
import type {ReadRunPlan, RetainedRunSample, RunPlanJournalOriginal, RunSamplePortControl, RunSampleProducer,
  SavedRunPlanOriginal} from '../host-common/runtime-run-plan-control.mjs';
import type {WireControlOperationLookup, WireControlOperationRef, WireRunSample} from
  '../../packages/client-wire/interactive-control.generated.js';

type PlanRequest = WireClientBodyByOperation['run-plan'] & Readonly<{
  principalId: string;
  signal?: AbortSignal;
}>;
type PlanOriginal = Readonly<{compiledPlanWire: string; planViewWire: string}>;
type PlanInstallation<Definition> = Readonly<{
  authorize(request: PlanRequest): boolean | PromiseLike<boolean>;
  lookupOriginal(ref: WireRunRef): RunPlanJournalOriginal<Definition> | undefined;
  control: Readonly<{readRunPlan: ReadRunPlan}>;
}>;

const failure = (code: string) => Object.assign(new Error(code), {code});
export function installClientRunPlan<Definition>({authorize, lookupOriginal, control}: PlanInstallation<Definition>) {
  if (![authorize, lookupOriginal, control?.readRunPlan].every(method => typeof method === 'function')) {
    throw new TypeError('InvalidClientRunPlanInstallation');
  }
  return async (request: PlanRequest) => {
    const {signal, ...data} = request;
    const selected = Object.freeze({...snapshotClientRequest(data) as typeof data,
      ...(signal === undefined ? {} : {signal})});
    const {connection, ref, maxWireBytes, maxNodes, maxDepth} = selected;
    if (!validClientBody('run-plan', {connection, ref, maxWireBytes, maxNodes, maxDepth})) {
      throw new TypeError('InvalidRunPlanRequest');
    }
    return control.readRunPlan(ref, selected, () => authorize(selected), () => {
      signal?.throwIfAborted();
      return undefined;
    }, () => lookupOriginal(ref));
  };
}

type SampleUnavailable = Extract<WireRunSample, {state: 'unavailable'}>['reason'];

type SampleRequest = WireClientBodyByOperation['run-sample'] & Readonly<{
  principalId: string; signal?: AbortSignal; nextRevision?: number;
}>;
type SampleRetained = Readonly<{kind: 'expired' | 'unobserved' | 'ambiguous'}> | RetainedRunSample;
type SampleScope = Readonly<{compiledPlanCid: string; logicalMapCid: string; maxBytes: number}>;
type SampleNextSelection = SampleScope & Readonly<{revision: number; nextStepId: string;
  inputOrdinal: number; maxWork: number}>;
type SampleReserve = (bytes: number) => undefined;
type SampleReadInstallation<Definition extends Readonly<{identity: string}>, Extent extends Readonly<{storedBytes: number}>> = Readonly<{
  authorize(request: SampleRequest): boolean | PromiseLike<boolean>;
  readRetained(ref: WireRunRef, selected: SampleScope & RunSampleProducer,
    custody: Readonly<{current: () => boolean; reserve: SampleReserve}>, request: SampleRequest): SampleRetained;
  readNextRetained?(request: SampleRequest, selected: SampleNextSelection, current: () => boolean,
    reserve: SampleReserve, bindProducer: (producer: RunSampleProducer) => boolean): SampleRetained;
  observeNext?(request: SampleRequest, current: () => boolean): {revision: number; nextStepId?: string} | undefined;
  readWorkspace: Readonly<{
    begin(request: SampleRequest, control: SampleReadControl<Definition>): unknown;
    metadata(request: SampleRequest, bytes: number): unknown;
    close(request: SampleRequest, failure: unknown): unknown;
  }>;
  control: SampleReadControl<Definition>;
}> & (Readonly<{
  probeOriginal(ref: WireRunRef): Extent | undefined;
  lookupOriginal(ref: WireRunRef, extent: Extent): SavedRunPlanOriginal | undefined;
}> | Readonly<{
  selectOriginal(request: SampleRequest, current: () => boolean): () => SavedRunPlanOriginal | undefined;
}>);
type SampleReadControl<Definition> = RunSamplePortControl & Readonly<{
  admit(kind: 'run_definition', wire: string, limits: SampleRequest): Definition;
  sameStoredRunPlanOriginal(original: SavedRunPlanOriginal, current: SavedRunPlanOriginal): boolean;
  readStoredRunPlanOriginal(original: PlanOriginal, definition: Definition, programDefinitionCid: string,
    limits: SampleRequest): string;
}>;
type SampleSink<Value> = (view: WireRunSample) => Value | PromiseLike<Value>;

export function installClientRunSample<Definition extends Readonly<{identity: string}>,
  Extent extends Readonly<{storedBytes: number}>>(installation: SampleReadInstallation<Definition, Extent>) {
  const {authorize, readRetained, readNextRetained, observeNext, readWorkspace, control} = installation;
  const lookup = (request: SampleRequest, current: () => boolean) => {
    if ('selectOriginal' in installation) return installation.selectOriginal(request, current);
    const extent = installation.probeOriginal(request.ref);
    if (extent === undefined || !current()) return undefined;
    readWorkspace.metadata(request, 2 * extent.storedBytes);
    if (!current()) return undefined;
    return () => installation.lookupOriginal(request.ref, extent);
  };
  if (![authorize, ...('selectOriginal' in installation ? [installation.selectOriginal]
    : [installation.probeOriginal, installation.lookupOriginal]), readRetained, readWorkspace?.begin,
    readWorkspace?.metadata, readWorkspace?.close, control?.admit, control?.readStoredRunPlanOriginal,
    control?.sameStoredRunPlanOriginal, control?.selectRunSample, control?.projectRunSample,
    control?.bindRunSampleProducer].every(method => typeof method === 'function')) {
    throw new TypeError('InvalidClientRunSampleInstallation');
  }
  const forbidden = Object.freeze({state: 'forbidden'});
  const unavailable = (reason: SampleUnavailable) => Object.freeze({state: 'unavailable', reason});
  async function readOwned<Value>(request: SampleRequest, consume: SampleSink<Value>) {
    const {ref, selector, nextRevision} = request;
    const current = () => {
      request.signal?.throwIfAborted();
      const permission = authorize(request);
      if (permission !== true && permission !== false && typeof permission?.then === 'function') {
        void Promise.resolve(permission).catch(() => {});
      }
      return permission === true;
    };
    const reply = async (answer: WireRunSample) => await consume(current() ? answer : forbidden);
    if (!current()) return await consume(forbidden);
    const next = nextRevision !== undefined;
    if (next) {
      if (typeof readNextRetained !== 'function' || typeof observeNext !== 'function') {
        return await reply(unavailable('not_supported'));
      }
      if (!Number.isInteger(nextRevision) || nextRevision < 1 || nextRevision > 2147483647 ||
          selector.role !== 'input' || selector.step.by !== 'id' || selector.input_port_id === undefined) {
        throw failure('InvalidRunSampleRequest');
      }
    }
    // Scalar probe and fixed selection/reply controls on this same Read.
    // The Journal charges variable Sample material from its actual extent.
    readWorkspace.metadata(request, 1024);
    if (!current()) return await consume(forbidden);
    const readOriginal = lookup(request, current);
    if (!current()) return await consume(forbidden);
    const original = readOriginal?.();
    if (original === undefined) return await reply(unavailable('not_retained'));
    const inline = original.admissionEvidenceWire === undefined ? undefined :
      (JSON.parse(original.admissionEvidenceWire) as {logicalPlanOriginal?: PlanOriginal}).logicalPlanOriginal;
    const hasCompiledPlan = original.compiledPlanWire !== undefined;
    const hasPlanView = original.planViewWire !== undefined;
    if (hasCompiledPlan !== hasPlanView || hasCompiledPlan && inline !== undefined) {
      throw failure('ForeignClientRunSampleOutput');
    }
    const saved = original.compiledPlanWire !== undefined && original.planViewWire !== undefined ? {
      compiledPlanWire: original.compiledPlanWire, planViewWire: original.planViewWire,
    } : inline;
    if (saved === undefined) return await reply(unavailable('not_retained'));
    const definition = control.admit('run_definition', original.definitionWire, request);
    if (definition.identity !== ref.runDefinitionCid) throw failure('ForeignClientRunSampleOutput');
    const planWire = control.readStoredRunPlanOriginal(saved, definition, original.programDefinitionCid, request);
    if (planWire !== saved.planViewWire) throw failure('ForeignClientRunSampleOutput');
    const selected = control.selectRunSample(planWire, selector, next);
    if ('reason' in selected) return await reply(unavailable(selected.reason));
    const {stepId, inputOrdinal, producer, compiledPlanCid, logicalMapCid} = selected.coordinates;
    const reserve: SampleReserve = bytes => {readWorkspace.metadata(request, bytes);};
    const scope = {compiledPlanCid, logicalMapCid, maxBytes: request.maxWireBytes};
    let stored: SampleRetained;
    try {
      if (next) {
        stored = readNextRetained!(request, Object.freeze({...scope, revision: nextRevision, nextStepId: stepId,
          inputOrdinal, maxWork: request.maxNodes}), current, reserve,
          candidate => control.bindRunSampleProducer(selected.original, candidate));
      } else {
        if (producer === null) throw failure('ForeignClientRunSampleOutput');
        stored = readRetained(ref, {...scope, ...producer}, {current, reserve}, request);
      }
    } catch (issue) {
      const error = issue as {code?: string; outcome?: string} | undefined;
      if (error?.code === 'ClientRelationSampleDenied' ||
          next && error?.code === 'ClientRunDebugEntryDenied') return await consume(forbidden);
      if (error?.code === 'ClientRelationSampleCapacity') return await reply(unavailable('capacity'));
      if (error?.code === 'ClientRelationSampleReadUnknown' && error.outcome === 'unknown') {
        return await reply(Object.freeze({state: 'unknown', reason: 'sample_read_unknown'}));
      }
      throw issue;
    }
    if (!current()) return await consume(forbidden);
    // A final current read of the same bounded Plan owner joins egress. An
    // unrelated Run or same-sized metadata replacement cannot redirect it.
    const retained = readOriginal?.();
    if (retained === undefined || control.sameStoredRunPlanOriginal(original, retained) !== true) {
      throw failure('ForeignClientRunSampleOutput');
    }
    const disclose = !next ? reply : (answer: WireRunSample) => {
      if (!current()) return consume(forbidden);
      let pause;
      try {pause = observeNext!(request, current);}
      catch (error) {
        if ((error as {code?: string} | undefined)?.code === 'ClientRunDebugEntryDenied') return consume(forbidden);
        throw error;
      }
      if (pause?.revision !== nextRevision || pause.nextStepId !== stepId) {
        if (!current()) return consume(forbidden);
        throw failure('ClientRunDebugEntryRevisionConflict');
      }
      // observeNext rechecks the same current Account through the durable
      // read. Enter the original sink without an intervening suspension.
      return consume(answer);
    };
    if (stored.kind === 'expired') return await disclose(Object.freeze({state: 'expired'}));
    if (stored.kind !== 'available') return await reply(unavailable(
      stored.kind === 'ambiguous' ? 'selection_required' : 'not_retained',
    ));
    const view = control.projectRunSample(selected.original, stored);
    if (!withinResultDescriptionLimits(view, request)) return await reply(unavailable('capacity'));
    if (!validWireRunSampleShape(view)) throw failure('InvalidClientHostRunSample');
    return await disclose(view);
  }
  return async <Value,>(request: SampleRequest, consume: SampleSink<Value>) => {
    if (typeof consume !== 'function') throw new TypeError('InvalidRunSampleConsumer');
    let opened = false, primary;
    try {
      request.signal?.throwIfAborted();
      readWorkspace.begin(request, control);
      opened = true;
      return await readOwned(request, consume);
    } catch (error) {primary = error; throw error;}
    finally {if (opened) readWorkspace.close(request, primary);}
  };
}

type ControlReadMeta = Readonly<{principalId: string; signal?: AbortSignal}>;
type ResumeRequest = WireClientBodyByOperation['resume-run'] & ControlReadMeta;
type LookupRequest = WireClientBodyByOperation['lookup-control-operation'] & ControlReadMeta;
export type ControlReadRequest = ResumeRequest | LookupRequest;
type CurrentAccess = Readonly<{principalId: string; connection: ControlReadRequest['connection']; authorize(): boolean}>;
type ControlAcceptance = Readonly<{kind: 'expired'}> | Readonly<{
  kind: 'resume_accepted'; commandCid: string; revision: number;
}>;
type HistoryFunding = Readonly<{authorize(): boolean; reserve: SampleReserve; reserveConstruction: SampleReserve}>;
export type ControlHistoryInstallation = Readonly<{
  authorize(request: ControlReadRequest): boolean | PromiseLike<boolean>;
  lookupHistory(ref: WireControlOperationRef, request: ControlReadRequest, scope: HistoryFunding): WireControlOperationLookup;
  readWorkspace: Readonly<{
    begin(request: ControlReadRequest): unknown;
    metadata(request: ControlReadRequest, bytes: number): undefined;
    construction(request: ControlReadRequest, peak: number): undefined;
    close(request: ControlReadRequest, failure: unknown): unknown;
  }>;
}>;
type ResumeInstallation = ControlHistoryInstallation & Readonly<{
  commandMaxWireBytes: number;
  authorizeResume(request: ResumeRequest): boolean | PromiseLike<boolean>;
  resumeOriginal(ref: WireRunRef, scope: CurrentAccess & Readonly<{
    reserve: SampleReserve; reserveOriginal: SampleReserve; signal?: AbortSignal;
  }>, wire: string): ControlAcceptance | undefined | Promise<ControlAcceptance | undefined>;
  completeResume<Value>(commandCid: string, revision: number, start: () => ReturnType<ResumeInstallation['resumeOriginal']>,
    finishCommand: () => void, readReceipt: () => WireControlOperationLookup,
    consume: (answer: WireControlOperationLookup) => Value | PromiseLike<Value>,
    maxWireBytes: number, maxNodes: number, maxDepth: number): Value | PromiseLike<Value>;
  readWorkspace: {metadataFinish(request: ResumeRequest): unknown};
}>;

async function withControlRead<Value>(request: ControlReadRequest, workspace: ControlHistoryInstallation['readWorkspace'],
  use: () => Value | PromiseLike<Value>) {
  request.signal?.throwIfAborted();
  workspace.begin(request);
  let primary;
  try {return await use();}
  catch (error) {primary = error; throw error;}
  finally {workspace.close(request, primary);}
}

function immediateControlDecision(decision: boolean | PromiseLike<boolean>) {
  if (decision !== true && decision !== false && typeof decision?.then === 'function') void Promise.resolve(decision).catch(() => {});
  return decision === true;
}

function controlFunding(request: ControlReadRequest, workspace: ControlHistoryInstallation['readWorkspace'],
  authorize: () => boolean): HistoryFunding {
  return {authorize, reserve: bytes => workspace.metadata(request, bytes),
    reserveConstruction: peak => workspace.construction(request, peak)};
}

export function installClientControlHistoryLookup({authorize, lookupHistory, readWorkspace}: ControlHistoryInstallation) {
  if (![authorize, lookupHistory, readWorkspace?.begin, readWorkspace?.metadata, readWorkspace?.construction,
    readWorkspace?.close].every(method => typeof method === 'function')) {
    throw new TypeError('InvalidClientControlOperationLookupInstallation');
  }
  return <Value,>(request: LookupRequest, consume: (answer: WireControlOperationLookup) => Value | PromiseLike<Value>) =>
    withControlRead(request, readWorkspace, () => {
      const current = () => {request.signal?.throwIfAborted(); return immediateControlDecision(authorize(request));};
      const answer = lookupHistory(request.operationRef, request, controlFunding(request, readWorkspace, current));
      if (!current()) throw failure('RunObservationAccessDenied');
      return consume(answer);
    });
}

export function installClientRunResume({authorize, authorizeResume, commandMaxWireBytes, lookupHistory,
  resumeOriginal, completeResume, readWorkspace}: ResumeInstallation) {
  if (![authorize, authorizeResume, resumeOriginal, completeResume, lookupHistory, readWorkspace?.begin, readWorkspace?.metadata,
    readWorkspace?.construction, readWorkspace?.metadataFinish, readWorkspace?.close]
    .every(method => typeof method === 'function')) throw new TypeError('InvalidClientControlOperationResumeInstallation');
  return <Value,>(request: ResumeRequest, consume: (answer: WireControlOperationLookup) => Value | PromiseLike<Value>) =>
    withControlRead(request, readWorkspace, async () => {
      const current = () => {
        request.signal?.throwIfAborted();
        return immediateControlDecision(authorize(request)) && immediateControlDecision(authorizeResume(request));
      };
      const operation = resumeControlOperationRef(request.command);
      const fund = controlFunding(request, readWorkspace, current);
      if (!current()) throw failure('RunObservationAccessDenied');
      fund.reserve(commandMaxWireBytes);
      if (!current()) throw failure('RunObservationAccessDenied');
      return completeResume(operation.command_cid, operation.accepted_from_revision, () => {
        const wire = canonicalJson(request.command);
        if (Buffer.byteLength(wire, 'utf8') > commandMaxWireBytes) throw failure('ClientRunDebugEntryInvalidCommand');
        return resumeOriginal(request.ref, {principalId: request.principalId, connection: request.connection,
          authorize: current, reserve: fund.reserveConstruction, reserveOriginal: fund.reserve, signal: request.signal}, wire);
      }, () => {readWorkspace.metadataFinish(request);}, () => lookupHistory(operation, request, fund), answer => {
        if (!current()) throw failure('RunObservationAccessDenied');
        return consume(answer);
      }, request.maxWireBytes, request.maxNodes, request.maxDepth);
    });
}
