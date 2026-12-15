import {checked} from './runtime-result.mjs';
import {runtimeField, runtimeIsError} from './compiler-binding.generated.mjs';
import type {WireControlOperationLookup, WireRunPlanView, WireRunSample, WireSampleCapture, WireSampleSelector,
  WireSampleSource} from '../../packages/client-wire/interactive-control.generated.js';
import type {WireRunRef} from '../../packages/client-wire/index.js';

type Limits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Contract = Readonly<{identity: string; wire: string}>;
type ControlHistoryJournal = Readonly<{
  readControlHistoryRow(namespace: string, scope: string, run: string, operation: string,
    receiptBytes: number, receiptCid: string | null, definitionBytes: number): object | undefined;
  controlHistoryDefinitionLimit: number;
}>;
type PlanWires = Readonly<{compiledPlanWire: string; planViewWire: string}>;
type RunPlanOutcome = {wire: string} | {failure: unknown};
type RunPlanAuthorization = () => boolean | PromiseLike<boolean>;
type RunPlanLive = () => undefined;
export type RunPlanJournalOriginal<Definition = unknown> = Readonly<{
  runDefinition: Definition;
  programDefinitionCid: string;
  runAdmissionEvidence?: Readonly<{logicalPlanOriginal?: PlanWires}>;
}>;
export type NodeRunPlan = (namespaceId: string, scopeCid: string, runDefinitionCid: string,
  bytes: number, nodes: number, depth: number, authorize: RunPlanAuthorization, live: RunPlanLive,
  lookup: () => readonly [unknown, string, PlanWires?] | undefined) => Promise<RunPlanOutcome>;
export type ReadRunPlan = (ref: WireRunRef, limits: Limits, authorize: RunPlanAuthorization,
  live: RunPlanLive, lookup: () => RunPlanJournalOriginal | undefined) => Promise<WireRunPlanView>;
export type SavedRunPlanOriginal = Readonly<{definitionWire: string; programDefinitionCid: string;
  admissionEvidenceWire?: string; compiledPlanWire?: string; planViewWire?: string}>;
export type RunSampleProducer = Readonly<{stepId: string; outputPortId: string; carrierContractCid: string}>;
export type RetainedRunSample = Readonly<{
  kind: 'available';
  source: Pick<WireSampleSource, 'run_ref' | 'compiled_plan_cid' | 'logical_map_cid' |
    'carrier' | 'carrier_contract_cid'> & Readonly<{self_cid: string}>;
  capture: Pick<WireSampleCapture, 'strategy'> & Readonly<{self_cid: string}>;
  emission: Pick<WireSampleCapture, 'sampled_items' | 'total' | 'completeness' | 'truncation'> & Readonly<{self_cid: string}>;
  reference: Readonly<{self_cid: string}>;
  receipt: Readonly<{receiptCid: string}>;
  relation: unknown;
}>;
type RunSampleCoordinates = Readonly<{stepId: string; inputOrdinal: number; compiledPlanCid: string;
  logicalMapCid: string; producer: RunSampleProducer | null}>;
type UnavailableRunSample = Extract<WireRunSample, {state: 'unavailable'}>;
export type RunSamplePortControl = Readonly<{
  selectRunSample(plan: string, selector: WireSampleSelector, next: boolean):
    Readonly<{original: object; coordinates: RunSampleCoordinates}> | Readonly<{reason: UnavailableRunSample['reason']}>;
  bindRunSampleProducer(original: object, producer: RunSampleProducer): boolean;
  projectRunSample(original: object, sample: RetainedRunSample): WireRunSample;
}>;
type PlanEvidence = Readonly<{prepared: unknown; authorization: unknown}>;
type CompiledPlan = Readonly<{
  compiledPlan: Readonly<{wire: string}>;
  preparedEvidence: Readonly<{wire: string}>;
  authorization: Readonly<{wire: string}>;
}>;
type ExecutionOwner = Readonly<{compiled: unknown; program: unknown}>;
type ExplanationState = {
  preparation?: unknown;
  scope?: unknown;
  definition?: unknown;
  plan?: PlanWires;
  factsWire?: unknown;
  contextWire?: string;
  invocationTemplateWire?: string;
  journal?: unknown;
  offered?: boolean;
  acknowledged?: boolean;
  returning?: boolean;
  dispatchReady?: boolean;
  methods?: Readonly<{returnCapture(scope: unknown, definition: unknown, abandoned: boolean): unknown}>;
};
type RunPlanOwner = {
  original?: PlanWires;
  explanation?: ExplanationState;
  runDefinitionCid: string;
  programCid: string;
  prepared: unknown;
  authorization: unknown;
};
type RunPlanControl = Readonly<{
  originalRunPlanAdmissionEvidence(selected: unknown, definition: Contract,
    programCid: string, evidence: PlanEvidence | undefined): PlanWires | undefined;
}>;

// The installed Common namespace keeps its opaque compiler and evidence types.
type CommonRunPlanBindings = Readonly<{
  clientNodeLocalDebugEvidenceLimits(): unknown;
  clientNodeLookupControlOperation(operationWire: string, current: () => boolean, read: ControlHistoryJournal['readControlHistoryRow'],
    metadata: (bytes: number) => void, construction: (bytes: bigint) => void, maxDefinition: number,
    maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientProgramAcknowledgeOriginalExplanationCapture(original: unknown): unknown;
  clientProgramCaptureRequestOriginalExplanation(original: unknown, compiled: unknown,
    definition: unknown): unknown;
  clientProgramCheckCompiledRunDefinition(compiled: unknown, definition: unknown): boolean;
  clientNodeReadRunPlan: NodeRunPlan;
  clientNodeSelectRunSample(plan: string, selectorWire: string, next: boolean):
    ReturnType<RunSamplePortControl['selectRunSample']> | {failure: unknown};
  clientNodeBindRunSampleProducer(original: object, stepId: string, outputPortId: string,
    carrierContractCid: string): boolean;
  clientNodeProjectRunSample(original: object, sample: RetainedRunSample): WireRunSample | {failure: unknown};
  clientNodeReadStoredRunPlan(original: PlanWires, definition: unknown, programCid: string,
    bytes: number, nodes: number, depth: number): RunPlanOutcome;
  clientProgramSameSavedRunPlanOriginal(definition: string, admission: string | undefined, program: string,
    compiledPlan: string | undefined, planView: string | undefined, currentDefinition: string,
    currentAdmission: string | undefined, currentProgram: string, currentCompiledPlan: string | undefined,
    currentPlanView: string | undefined): boolean;
  clientProgramCompiledRunMatches(value: unknown, prepared: unknown): boolean;
  clientProgramCompiledRunStaticPlanView(compiled: unknown, original: unknown, maxBytes: number,
    maxNodes: number, maxDepth: number): unknown;
  clientProgramCurrentRunView(run: unknown, prepared: unknown, authorization: unknown,
    runRefWire: string, stateWire: string, snapshotCid: string, maxBytes: number, maxNodes: number,
    maxDepth: number, debugParkWire: string): unknown;
  clientProgramLocalDebugResumeReceiptConstructionBytes(maxBytes: number, maxNodes: number, maxDepth: number,
    issuing: boolean): unknown;
  clientProgramIssueLocalDebugResumeReceipt(run: unknown, command: unknown, parkWire: string, revision: number,
    acceptedAt: string, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientProgramDefinitionCid(prepared: unknown): string;
  clientProgramEffectDefinitionCid(value: unknown): string;
  clientProgramObserveOriginalDispatchFailure(original: unknown, host: unknown): unknown;
  clientProgramOriginalExplanationFactsWire(original: unknown): unknown;
  clientProgramOriginalExplanationPlanWire(original: unknown): unknown;
  clientProgramPrepareLogicalObservation(run: unknown, prepared: unknown, compiled: unknown,
    definition: unknown, bytes: number, nodes: number, depth: number): unknown;
  clientProgramReturnOriginalExplanationCapture(original: unknown): unknown;
  strategyPublicationContractIdentity(contract: unknown): string;
  strategyPublicationContractJson(contract: unknown): string;
}>;

type RunPlanPorts = Readonly<{
  compiledRunTokens: WeakMap<object, unknown>;
  originalRunPlanTokens: WeakMap<object, Readonly<RunPlanOwner>>;
  compiledRunResult: (result: unknown, code: string) => unknown;
  issuanceLimits: (limits: Limits, label: string) => Limits;
  token: (value: unknown) => unknown;
  evidenceToken: (value: unknown) => unknown;
  currentControl: () => RunPlanControl;
  prepareLogicalObservation: CommonRunPlanBindings['clientProgramPrepareLogicalObservation'] | undefined;
  captureRequestExplanation: CommonRunPlanBindings['clientProgramCaptureRequestOriginalExplanation'] | undefined;
  originalExplanationPlanWire: CommonRunPlanBindings['clientProgramOriginalExplanationPlanWire'] | undefined;
  originalExplanationFactsWire: CommonRunPlanBindings['clientProgramOriginalExplanationFactsWire'] | undefined;
  returnExplanationCapture: CommonRunPlanBindings['clientProgramReturnOriginalExplanationCapture'] | undefined;
  acknowledgeExplanationCapture: CommonRunPlanBindings['clientProgramAcknowledgeOriginalExplanationCapture'] | undefined;
  observeOriginalDispatchFailure: CommonRunPlanBindings['clientProgramObserveOriginalDispatchFailure'] | undefined;
}>;

export function createRunPlanControls(moon: CommonRunPlanBindings, {
  compiledRunTokens, originalRunPlanTokens, compiledRunResult, issuanceLimits, token, evidenceToken,
  captureRequestExplanation, originalExplanationPlanWire, originalExplanationFactsWire, returnExplanationCapture,
  acknowledgeExplanationCapture, observeOriginalDispatchFailure, prepareLogicalObservation, currentControl,
}: RunPlanPorts) {
  return {
    controlHistoryLimits(): Limits {
      const limits = moon.clientNodeLocalDebugEvidenceLimits();
      return Object.freeze({maxWireBytes: runtimeField(limits, 0) as number, maxNodes: runtimeField(limits, 1) as number,
        maxDepth: runtimeField(limits, 2) as number});
    },
    readConfiguredControlHistory(journal: ControlHistoryJournal, operationWire: string, limits: Limits,
      current: () => boolean, metadata: (bytes: number) => void, construction: (bytes: number) => void) {
      const result = moon.clientNodeLookupControlOperation(operationWire, current, journal.readControlHistoryRow,
        metadata, bytes => construction(Number(bytes)), journal.controlHistoryDefinitionLimit,
        limits.maxWireBytes, limits.maxNodes, limits.maxDepth);
      if (runtimeIsError(result)) {
        const code = runtimeField(result, 0) as string;
        throw Object.assign(new Error(code), {code});
      }
      return JSON.parse(checked(result) as string) as WireControlOperationLookup;
    },
    readCurrentClientRunView(runDefinition: unknown, prepared: unknown, authorization: unknown,
      ref: unknown, state: unknown, snapshotCid: string, limits: Limits, debugParkWire = '') {
      if (typeof moon.clientProgramCurrentRunView !== 'function') {
        throw Object.assign(new Error('ClientOperationUnavailable'),
          {code: 'ClientOperationUnavailable'});
      }
      return compiledRunResult(moon.clientProgramCurrentRunView(
        token(runDefinition), evidenceToken(prepared), evidenceToken(authorization),
        JSON.stringify(ref), JSON.stringify(state), snapshotCid,
        limits.maxWireBytes, limits.maxNodes, limits.maxDepth, debugParkWire),
      'RunHostInspectRejected') as string;
    },
    prepareClientLogicalObservation(run: unknown, executionOwner: ExecutionOwner | undefined,
      definition: unknown, limits: Limits) {
      issuanceLimits(limits, 'Original logical boundary');
      const compiled = compiledRunTokens.get(executionOwner?.compiled as object);
      const prepared = executionOwner?.program;
      if (compiled === undefined || prepared === undefined ||
          !moon.clientProgramCompiledRunMatches(compiled, prepared) ||
          !moon.clientProgramCheckCompiledRunDefinition(compiled, token(definition))) {
        throw new TypeError('Foreign Client logical boundary original');
      }
      if (typeof prepareLogicalObservation !== 'function') {
        throw new TypeError('ClientLogicalObservationUnavailable');
      }
      // Keep this actual typed Result intact so the receiving owner can take
      // its original failed-constructor cleanup token without parsing Errors.
      return Reflect.apply(prepareLogicalObservation, moon,
        [run, prepared, compiled, token(definition), limits.maxWireBytes,
          limits.maxNodes, limits.maxDepth]);
    },
    captureOriginalClientRunPlan(compiled: CompiledPlan, original: unknown, definition: Contract,
      limits: Limits, explanation?: ExplanationState) {
      issuanceLimits(limits, 'Original Run plan');
      if (limits.maxWireBytes < 1 || limits.maxNodes < 1 || limits.maxDepth < 1) {
        throw new TypeError('Invalid Original Run plan issuance limits');
      }
      const value = compiledRunTokens.get(compiled);
      if (value === undefined ||
          !moon.clientProgramCompiledRunMatches(value, original) ||
          !moon.clientProgramCheckCompiledRunDefinition(value, token(definition))) {
        throw new TypeError('Foreign Client original plan compilation');
      }
      if (typeof moon.clientProgramCompiledRunStaticPlanView !== 'function') {
        throw Object.assign(new Error('ClientOperationUnavailable'), {code: 'ClientOperationUnavailable'});
      }
      let wire;
      if (explanation === undefined) {
        wire = compiledRunResult(moon.clientProgramCompiledRunStaticPlanView(
          value, original, limits.maxWireBytes, limits.maxNodes, limits.maxDepth),
        'RunHostOriginalPlanRejected');
      } else {
        if (explanation.preparation === undefined || explanation.scope !== undefined ||
            typeof captureRequestExplanation !== 'function' ||
            typeof originalExplanationPlanWire !== 'function' ||
            typeof originalExplanationFactsWire !== 'function' ||
            typeof returnExplanationCapture !== 'function') {
          throw new TypeError('Foreign Client original explanation preparation');
        }
        // Retain in the SAME managed Run before another current getter can
        // fail. The Core issuer validates the actual Request/Run/compiler;
        // neither this record nor equal wires supplies admission authority.
        explanation.scope = compiledRunResult(Reflect.apply(captureRequestExplanation, moon, [
          explanation.preparation, value, token(definition)]), 'RunHostOriginalExplanationRejected');
        explanation.preparation = undefined;
        wire = compiledRunResult(Reflect.apply(originalExplanationPlanWire, moon, [
          explanation.scope]), 'RunHostOriginalExplanationRejected');
        explanation.factsWire = compiledRunResult(Reflect.apply(originalExplanationFactsWire, moon, [
          explanation.scope]), 'RunHostOriginalExplanationRejected');
        if (typeof explanation.factsWire !== 'string' ||
            Buffer.byteLength(explanation.factsWire) > limits.maxWireBytes) {
          throw new TypeError('Invalid Client original explanation evidence');
        }
      }
      if (typeof compiled.compiledPlan.wire !== 'string' || typeof wire !== 'string' ||
          Buffer.byteLength(compiled.compiledPlan.wire) > limits.maxWireBytes ||
          Buffer.byteLength(wire) > limits.maxWireBytes) {
        throw new TypeError('Invalid Client original plan evidence');
      }
      const originalBytes = Object.freeze({compiledPlanWire: compiled.compiledPlan.wire,
        planViewWire: wire});
      const programCid = moon.clientProgramDefinitionCid(original);
      // The nominal compiler projection already bound its map to this Plan
      // and Program. Capture those immutable outputs, not a second stored-input
      // admission. Independent durable reads still use the full reader below.
      const selected = Object.freeze({});
      const retained: RunPlanOwner = {original: originalBytes,
        runDefinitionCid: definition.identity, programCid,
        prepared: compiled.preparedEvidence.wire, authorization: compiled.authorization.wire};
      if (explanation !== undefined) retained.explanation = explanation;
      originalRunPlanTokens.set(selected, Object.freeze(retained));
      return selected;
    },
    captureOriginalEffectRunPlan(explanation: ExplanationState, definition: Contract, prepared: unknown,
      evidence: PlanEvidence) {
      token(definition);
      if (explanation.scope === undefined || explanation.plan === undefined ||
          moon.strategyPublicationContractIdentity(explanation.definition) !== definition.identity ||
          moon.strategyPublicationContractJson(explanation.definition) !== definition.wire) {
        throw new TypeError('Foreign Client original Effect plan admission');
      }
      const selected = Object.freeze({});
      originalRunPlanTokens.set(selected, Object.freeze({explanation,
        runDefinitionCid: definition.identity, programCid: moon.clientProgramEffectDefinitionCid(prepared),
        prepared: evidence.prepared, authorization: evidence.authorization}));
      return selected;
    },
    originalRunPlanAdmissionEvidence(selected: unknown, definition: Contract, programCid: string,
      evidence: PlanEvidence | undefined) {
      const retained = originalRunPlanTokens.get(selected as object);
      // Exact first-admission provenance is independent of current read or
      // control permission. A copied wire/CID cannot create this selection.
      token(definition);
      if (retained === undefined || retained.runDefinitionCid !== definition.identity ||
          retained.programCid !== programCid || retained.prepared !== evidence?.prepared ||
          retained.authorization !== evidence?.authorization) {
        throw new TypeError('Foreign Client original plan admission');
      }
      return retained.original ?? retained.explanation?.plan;
    },
    originalRunExplanationAdmissionEvidence(selected: unknown, definition: Contract, programCid: string,
      evidence: PlanEvidence | undefined) {
      // Reuse the existing nominal original-Plan selection, not another
      // identity registry or a caller's structural wire/CID.
      currentControl().originalRunPlanAdmissionEvidence(selected, definition, programCid, evidence);
      const explanation = originalRunPlanTokens.get(selected as object)!.explanation;
      if (explanation === undefined || explanation.acknowledged ||
          typeof explanation.factsWire !== 'string' || explanation.scope === undefined) {
        throw new TypeError('Foreign Client original explanation admission');
      }
      explanation.offered = true;
      return Object.freeze(explanation.definition === undefined ? {factsWire: explanation.factsWire} : {
        factsWire: explanation.factsWire, contextWire: explanation.contextWire,
        invocationTemplateWire: explanation.invocationTemplateWire,
      });
    },
    originalRunExplanationAdmissionAcknowledged(selected: unknown, definition: Contract, programCid: string,
      evidence: PlanEvidence | undefined) {
      currentControl().originalRunPlanAdmissionEvidence(selected, definition, programCid, evidence);
      const explanation = originalRunPlanTokens.get(selected as object)!.explanation;
      if (explanation === undefined || !explanation.offered) {
        throw new TypeError('Foreign Client original explanation acknowledgement');
      }
      if (explanation.acknowledged && (explanation.scope === undefined || explanation.dispatchReady)) return;
      if (explanation.returning) throw new TypeError('RunHostOriginalExplanationCleanupPending');
      // The Journal has already dropped its transient Facts aliases after
      // actual COMMIT. Cut the last new managed payload BEFORE lower return
      // can settle/refund; retain the exact cleanup token on a declined return.
      explanation.factsWire = undefined;
      explanation.journal = undefined;
      explanation.acknowledged = true;
      explanation.returning = true;
      try {
        if (explanation.definition !== undefined) {
          explanation.contextWire = explanation.invocationTemplateWire = explanation.plan = undefined;
          compiledRunResult(explanation.methods!.returnCapture(explanation.scope, explanation.definition, true),
            'RunHostOriginalExplanationCleanupPending');
          explanation.scope = undefined;
        } else if (typeof acknowledgeExplanationCapture === 'function') {
          // The existing manager owns this SAME borrow through execution.
          // Journal ACK drops only committed payload aliases, not that owner.
          compiledRunResult(Reflect.apply(acknowledgeExplanationCapture, moon, [
            explanation.scope]), 'RunHostOriginalExplanationCleanupPending');
          explanation.dispatchReady = true;
        } else {
          // Old namespaces cannot supply a post-ACK original observation.
          compiledRunResult(Reflect.apply(returnExplanationCapture!, moon, [
            explanation.scope]), 'RunHostOriginalExplanationCleanupPending');
          explanation.scope = undefined;
        }
      } finally {explanation.returning = false;}
    },
    originalClientDispatchFailureAvailable(selected: unknown) {
      // Facility DATA only: the actual read still checks current and the SAME
      // Core owners. Unselected/old profiles allocate no observation callback.
      const explanation = originalRunPlanTokens.get(selected as object)?.explanation;
      return explanation?.dispatchReady === true && !explanation.returning &&
        explanation.scope !== undefined && typeof observeOriginalDispatchFailure === 'function';
    },
    observeOriginalClientDispatchFailure(selected: unknown, host: object) {
      const explanation = originalRunPlanTokens.get(selected as object)?.explanation;
      if (explanation?.dispatchReady !== true || explanation.returning ||
          explanation.scope === undefined || typeof observeOriginalDispatchFailure !== 'function') return undefined;
      return checked(Reflect.apply(observeOriginalDispatchFailure, moon, [explanation.scope, host]));
    },
    sameStoredRunPlanOriginal(original: SavedRunPlanOriginal, current: SavedRunPlanOriginal) {
      return moon.clientProgramSameSavedRunPlanOriginal(original.definitionWire, original.admissionEvidenceWire,
        original.programDefinitionCid, original.compiledPlanWire, original.planViewWire, current.definitionWire,
        current.admissionEvidenceWire, current.programDefinitionCid, current.compiledPlanWire, current.planViewWire);
    },
    async readRunPlan(ref: WireRunRef, limits: Limits, authorize: RunPlanAuthorization,
        live: RunPlanLive, lookup: () => RunPlanJournalOriginal | undefined) {
      const outcome = await moon.clientNodeReadRunPlan(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid,
        limits.maxWireBytes, limits.maxNodes, limits.maxDepth, authorize, live, () => {
          const original = lookup();
          return original && [token(original.runDefinition), original.programDefinitionCid,
            original.runAdmissionEvidence?.logicalPlanOriginal];
        });
      if ('failure' in outcome) throw outcome.failure;
      return JSON.parse(outcome.wire) as WireRunPlanView;
    },
    selectRunSample(plan: string, selector: WireSampleSelector, next: boolean): ReturnType<RunSamplePortControl['selectRunSample']> {
      const result = moon.clientNodeSelectRunSample(plan, JSON.stringify(selector), next);
      if ('failure' in result) throw result.failure;
      return result;
    },
    bindRunSampleProducer(original: object, producer: RunSampleProducer) {
      return moon.clientNodeBindRunSampleProducer(original, producer.stepId, producer.outputPortId, producer.carrierContractCid);
    },
    projectRunSample(original: object, sample: RetainedRunSample): WireRunSample {
      const result = moon.clientNodeProjectRunSample(original, sample);
      if ('failure' in result) throw result.failure;
      return result;
    },
    readStoredRunPlanOriginal(original: PlanWires, definition: Contract, programCid: string, limits: Limits) {
      const run = token(definition);
      issuanceLimits(limits, 'Original Run plan');
      const outcome = moon.clientNodeReadStoredRunPlan(original, run, programCid,
        limits.maxWireBytes, limits.maxNodes, limits.maxDepth);
      if ('failure' in outcome) throw outcome.failure;
      return outcome.wire;
    },
  };
}
