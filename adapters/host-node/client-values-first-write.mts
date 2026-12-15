import type {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {
  bindDeliveryStorageRead, encodeJournalWord64, stageSdkDeliveryStoragePlan,
} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import {sourceFreePlanExecutionOwner, sourceFreePlanExplanation, sourceFreePlanOriginal, sourceFreeValuesAdmissionEvidence,
  sourceFreeValuesPolicyOriginal, type acquiredTaskRunAdmission, type sourceFreeValuesPlan}
  from './local-source-free-plan.mjs';
import type {bindNodeSubmissionEpochCustody} from './client-submission-epoch-store.mjs';

import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {NodeValuesInstalledPolicy} from './client-values-journal-adoption.mjs';
import type {inferTaskRunAdmission, serializationTaskRunAdmission} from './local-model-content-publication.mjs';
import {localContractLimits} from './local-publication-limits.mjs';
import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import type {SourceAcquisitionOriginals} from './ordinary-source-binding.mjs';

type Store = Pick<ReturnType<typeof bindLocalSqliteStore>, 'read' | 'writeStamped'>;
type Epoch = ReturnType<typeof bindNodeSubmissionEpochCustody>;
type Rows = Parameters<Parameters<Store['read']>[0]>[0];
type FundBody = Parameters<typeof bindDeliveryStorageRead>[1];
type Result = SynchronousRuntimeData;
type Authenticate = (payload: string, tag: Uint8Array) => boolean;
type ReadBody = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => Result,
  absent: Result) => Result;
type ReadHeader = (namespace: string, key: string,
  present: (key: string, revisionLow: number, revisionHigh: number, bytesLow: number, bytesHigh: number) => Result,
  absent: Result) => Result;
type FundDecode = (stage: string, sourceBytes: number, retainedLow: number, retainedHigh: number,
  nodes: number, depth: number) => boolean;
type FundConstruction = (bytes: number, nodes: number, depth: number) => boolean;
type VisitStorage = Parameters<typeof stageSdkDeliveryStoragePlan>[1];

declare const acceptedValuesWrite: unique symbol;
export type AcceptedNodeValuesFirstWrite = Readonly<{[acceptedValuesWrite]: true; then?: never}>;

declare const valuesPublicationBinding: unique symbol;
export type NodeValuesPublicationBinding = Readonly<{[valuesPublicationBinding]: true; then?: never}>;

type Runtime = Readonly<{
  clientProgramDefinitionCid(prepared: object): string;
  clientProgramAcquisitionCount(prepared: object): number;
  clientProgramPublicationDataPolicyCid(prepared: object): string | undefined;
  clientSelectNodeValuesPublicationBinding(definition: object, namespaceId: string, authorityCid: string,
    deviceLow: number, deviceHigh: number, inodeLow: number, inodeHigh: number): unknown;
  clientAdmitNodeValuesOriginal(prepared: object, compiled: object, compilation: object | undefined,
    definition: object, request: object, intent: object, referenceWire: string, scope: string,
    runStartedAt: string, nowLow: number, nowHigh: number,
    withAuthority: (use: (custody: object, authenticate: Authenticate) => Result) => Result,
    read: ReadBody, fundDecode: FundDecode, current: () => boolean, inferMaterials?: object,
    compiledPlanView?: string, terminalRun?: object, capturedTaskOriginal?: object): unknown;
  clientPrepareNodeModelFirstWriteMaterials?(managed: object, prepared: object, request: object,
    material: object, current: () => boolean): unknown;
  clientPrepareNodeCapturedTaskFirstWriteMaterials(managed: object, prepared: object, request: object,
    material: object, current: () => boolean): unknown;
  clientPrepareNodeValuesFirstWrite(admitted: object, installedPolicy: object, retention: object,
    publication: NodeValuesPublicationBinding, maxRecords: number,
    read: ReadBody, header: ReadHeader, fundConstruction: FundConstruction, current: () => boolean,
    inferMaterials: object | undefined, capturedTaskMaterials: object | undefined, explanationFacts: string | undefined,
    sourceOriginals: SourceAcquisitionOriginals['originals'] | undefined, legacySourceInventory: string | undefined,
    preparationRefused: (code: string) => void): unknown;
  clientVisitNodeValuesFirstWriteStorage(plan: object, ...callbacks: Parameters<VisitStorage>): boolean;
  clientConfirmNodeValuesFirstWrite(plan: object, referenceWire: string, scope: string,
    withAuthentication: (use: (authenticate: Authenticate) => Result) => Result,
    read: ReadBody, current: () => boolean): unknown;
  clientRestoreNodeValuesStart(saved: object, compiled: object, definition: object,
    request: object, publication: NodeValuesPublicationBinding, installed: object,
    sources: SourceAcquisitionOriginals['originals'] | undefined, retention: object | undefined,
    read: ReadBody, fund: FundConstruction, current: () => boolean, reopenDebug: boolean): unknown;
  clientInspectNodeSourcePhysicalStart(saved: object, read: ReadBody, fund: FundConstruction, current: () => boolean): unknown;
  clientCheckNodeSavedModelSourceAcquisition(saved: object, sources: SourceAcquisitionOriginals['originals'],
    read: ReadBody, fund: FundConstruction, current: () => boolean): boolean;
}>;
type Originals = Readonly<{
  prepared: object;
  compiled: object;
  compilation: object | undefined;
  definition: object;
  request: object;
  intent: object;
  installedPolicy: NodeValuesInstalledPolicy;
  retention: object;
}>;
type Admission = Originals & Readonly<{
  referenceWire: string;
  scope: string;
  runStartedAt: string;
  submissionObservedAt: bigint;
  maxRecords: number;
  current(): boolean;
  selectPublicationBinding(definition: object): NodeValuesPublicationBinding;
  fundBody: FundBody;
  fundDecode: FundDecode;
  fundConstruction: FundConstruction;
  infer?: Readonly<{original: object; material: object}>;
  capturedTask?: Readonly<{original: object; material: object}>;
  compiledPlanView?: string;
  explanationFacts?: string;
  sourceOriginals?: SourceAcquisitionOriginals;
  terminalRun?: object;
  observeUnadmittedPreparationFailure?(error: unknown): never;
}>;

function rawOriginal(outcome: unknown): object & {then?: never} {
  const value = checked(outcome);
  if (typeof value !== 'object' || value === null || Reflect.has(value, 'then')) {
    throw new TypeError('InvalidClientNodeValuesOriginal');
  }
  return value as object & {then?: never};
}

// Select the actual Publisher DB again at each existing authorization boundary.
export function installNodeValuesPublicationBinding(moon: unknown, publisher: object, namespaceId: string) {
  const runtime = moon as Pick<Runtime, 'clientSelectNodeValuesPublicationBinding'>;
  if (typeof runtime?.clientSelectNodeValuesPublicationBinding !== 'function') {
    throw new TypeError('ClientNodeValuesPublicationBindingUnavailable');
  }
  return (definition: object): NodeValuesPublicationBinding => {
    const {authorityCid, device, inode} = observeOriginalLocalPublisherDatabase(publisher);
    return rawOriginal(runtime.clientSelectNodeValuesPublicationBinding(definition, namespaceId, authorityCid,
      ...encodeJournalWord64(device, 'u64'), ...encodeJournalWord64(inode, 'u64'))) as NodeValuesPublicationBinding;
  };
}

function currentBody(rows: Rows, fund: FundBody): ReadBody {
  const read = bindDeliveryStorageRead(rows, fund);
  return (namespace, key, low, high, present, absent) => {
    const row = read(namespace, key, [low, high]);
    return row === undefined ? absent : present(row.key, ...row.revision, row.body);
  };
}

const currentHeader = (rows: Rows): ReadHeader => (namespace, key, present, absent) => {
  const header = rows.observe({kind: 'key', key: {namespace, key}});
  return header === undefined ? absent : present(header.key,
    ...encodeJournalWord64(header.revision, 'i64'), ...encodeJournalWord64(header.bodyBytes, 'i64'));
};

export function restoreNodeValuesStart(moon: unknown, store: Store,
    saved: object, compiled: object, definition: object, request: object, publication: NodeValuesPublicationBinding,
    installed: object, sources: SourceAcquisitionOriginals['originals'] | undefined, retention: object | undefined,
    fundBody: FundBody, fundConstruction: FundConstruction, current: () => boolean, reopenDebug = false) {
  const runtime = moon as Pick<Runtime, 'clientRestoreNodeValuesStart'>;
  return store.read(rows => {
    const outcome = runtime.clientRestoreNodeValuesStart(saved, compiled,
      definition, request, publication, installed, sources, retention, currentBody(rows, fundBody), fundConstruction, () => {
        rows.matchExact([]);
        return current() === true;
      }, reopenDebug);
    if (runtimeIsError(outcome)) {
      const code = runtimeField(outcome, 0);
      if (code === 'ClientRunStartDenied' || code === 'ClientSubmissionUnresolvable') throw Object.assign(new Error(code), {code});
    }
    const restored = rawOriginal(outcome);
    const pending = runtimeField(restored, 0), acceptedPublication = runtimeField(restored, 1);
    if (typeof pending !== 'object' || pending === null || typeof acceptedPublication !== 'object' || acceptedPublication === null) {
      throw new TypeError('ClientNodeValuesSourceStartUnavailable');
    }
    return Object.freeze({pending, acceptedPublication});
  });
}

export function inspectNodeSourcePhysicalStart(moon: unknown, saved: object, rows: Rows,
    fundBody: FundBody, fund: FundConstruction, current: () => boolean) {
  const runtime = moon as Pick<Runtime, 'clientInspectNodeSourcePhysicalStart'>;
  const observed = checked(runtime.clientInspectNodeSourcePhysicalStart(saved, currentBody(rows, fundBody), fund, current));
  if (typeof observed !== 'boolean') throw new TypeError('ClientNodeValuesSourceStartUnavailable');
  return observed;
}

export function checkNodeSavedModelSourceAcquisition(moon: unknown, saved: object, rows: Rows,
    sources: SourceAcquisitionOriginals['originals'], fundBody: FundBody, fund: FundConstruction, current: () => boolean) {
  const runtime = moon as Pick<Runtime, 'clientCheckNodeSavedModelSourceAcquisition'>;
  if (runtime.clientCheckNodeSavedModelSourceAcquisition(saved, sources, currentBody(rows, fundBody), fund, current) !== true) {
    throw new Error('HeldAcquisitionChanged');
  }
}

// Installs one physical acceptance operation for a still-held Values caller.
// Returning authority to start a Run is the caller's existing dispatch step.
export function installNodeValuesFirstWrite(moon: unknown, store: Store, epoch: Epoch) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientAdmitNodeValuesOriginal !== 'function' ||
      typeof runtime.clientPrepareNodeValuesFirstWrite !== 'function' ||
      typeof runtime.clientVisitNodeValuesFirstWriteStorage !== 'function' ||
      typeof runtime.clientConfirmNodeValuesFirstWrite !== 'function') {
    throw new TypeError('ClientNodeValuesFirstWriteUnavailable');
  }
  return (input: Admission): AcceptedNodeValuesFirstWrite => {
    const {referenceWire, scope, runStartedAt, submissionObservedAt, maxRecords, fundBody,
      fundDecode, fundConstruction, current, infer, capturedTask} = input;
    if (!Number.isInteger(maxRecords) || maxRecords < 1 || maxRecords > 0x7fff_ffff) {
      throw new RangeError('ClientNodeValuesJournalCapacityInvalid');
    }
    const assertCurrent = (rows: Rows) => () => {
      rows.matchExact([]);
      return current() === true;
    };
    let staged: object | undefined;
    let rollbackAcknowledged = false;
    let preparationRefusal: Error | undefined;
    try {
      store.writeStamped(rows => {
        const read = currentBody(rows, fundBody);
        const authorized = assertCurrent(rows);
        const admitted = rawOriginal(runtime.clientAdmitNodeValuesOriginal(input.prepared, input.compiled,
          input.compilation, input.definition, input.request, input.intent, referenceWire, scope, runStartedAt,
          ...encodeJournalWord64(submissionObservedAt, 'i64'),
          use => epoch.withOriginal(rows, fundBody, original =>
            use(original.custody, original.authenticate)),
          read, fundDecode, authorized, infer?.original, input.compiledPlanView, input.terminalRun,
          capturedTask?.original));
        let refusalCode: string | undefined;
        const prepared = runtime.clientPrepareNodeValuesFirstWrite(admitted, input.installedPolicy.original, input.retention,
          input.selectPublicationBinding(input.definition), maxRecords, read, currentHeader(rows), fundConstruction, authorized,
          infer?.material, capturedTask?.material, input.explanationFacts, input.sourceOriginals?.originals,
          input.sourceOriginals?.legacyInventory, code => { refusalCode = code; });
        if (refusalCode !== undefined) {
          preparationRefusal = Object.assign(new Error(refusalCode, {cause: runtimeField(prepared, 0)}), {code: refusalCode});
          throw preparationRefusal;
        }
        const plan = rawOriginal(prepared);
        stageSdkDeliveryStoragePlan(rows, (guard, mutation) =>
          runtime.clientVisitNodeValuesFirstWriteStorage(plan, guard, mutation));
        if (!authorized()) throw new Error('ClientNodeValuesCurrentRefused');
        staged = plan;
        return undefined;
      }, () => {
        rollbackAcknowledged = true;
        return undefined;
      });
    } catch (primary) {
      if (rollbackAcknowledged && preparationRefusal !== undefined && primary === preparationRefusal) {
        input.observeUnadmittedPreparationFailure?.(primary);
      }
      const plan = staged;
      if (plan === undefined || rollbackAcknowledged) throw primary;
      try {
        store.read(rows => {
          const outcome = runtime.clientConfirmNodeValuesFirstWrite(plan, referenceWire, scope,
            use => epoch.withOriginal(rows, fundBody, original =>
              use(original.authenticate)),
            currentBody(rows, fundBody), assertCurrent(rows));
          if (checked(outcome) !== undefined) throw new TypeError('InvalidClientNodeValuesWriteAcknowledgment');
          return undefined;
        });
      } catch {
        // The fresh read did not establish the original acceptance. Preserve
        // the first physical outcome and leave recovery to the same owner.
        throw primary;
      }
    }
    if (staged === undefined) throw new Error('ClientNodeValuesWriteAcknowledgmentUnavailable');
    return staged as AcceptedNodeValuesFirstWrite;
  };
}

type ValuesPlan = ReturnType<typeof sourceFreeValuesPlan>;
type ModelPlan = ReturnType<typeof inferTaskRunAdmission> & Readonly<{originalInferRun: object}>;
type ContentPlan = ReturnType<typeof serializationTaskRunAdmission>;
type CapturedTaskPlan = ReturnType<typeof acquiredTaskRunAdmission>;
type CapturedTaskOriginal = Readonly<{compilation: object; original: object; logicalPlanOriginal?: object}>;
type PublicationControl = ReturnType<typeof runtimeCore>['publicationControl'];
type InstalledRetention = ReturnType<PublicationControl['issueNodeValuesInstalledRetention']>;
const acceptedPlanOriginals = new WeakMap<AcceptedNodeValuesFirstWrite,
  Readonly<{plan: ValuesPlan | ModelPlan | ContentPlan | CapturedTaskPlan;
    request: object; contentRetention?: InstalledRetention}>>();
type ModelRetention = Readonly<{
  dataPolicyCid: string;
  forPublication(): InstalledRetention;
}>;
type ModelRetentionOriginal = {
  journal: Pick<NodeValuesJournal, 'store' | 'epoch' | 'withPublisherInstallation'>;
  installedPolicy: NodeValuesInstalledPolicy; managedRun: object; prepared: object; request: object;
  initialRetention: InstalledRetention;
  policy: ModelRetention;
  accepted?: AcceptedNodeValuesFirstWrite;
  materials?: object;
  materialsRefusal?: Readonly<{cause: unknown}>;
};
const modelRetentions = new WeakMap<object, ModelRetentionOriginal>();

export function borrowNodeModelFirstWriteRetention(plan: object,
  managedRun: unknown, prepared: unknown, request: unknown): ModelRetention | undefined {
  const original = modelRetentions.get(plan);
  if (original === undefined) return undefined;
  if (!original.accepted || original.managedRun !== managedRun || original.prepared !== prepared ||
      original.request !== request) {
    throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
  }
  return original.policy;
}

export function matchesNodeValuesFirstWritePlan(accepted: AcceptedNodeValuesFirstWrite,
  plan: object, request: unknown): boolean {
  const original = acceptedPlanOriginals.get(accepted);
  return original !== undefined && original.plan === plan && original.request === request;
}

export function borrowNodeContentFirstWriteRetention(accepted: AcceptedNodeValuesFirstWrite,
  plan: unknown): InstalledRetention {
  const original = acceptedPlanOriginals.get(accepted);
  if (original === undefined || original.plan !== plan || original.contentRetention === undefined) {
    throw new TypeError('ClientNodeValuesFirstWritePlanUnavailable');
  }
  return original.contentRetention;
}

type PlanAdmission = Omit<Admission,
  'prepared' | 'compiled' | 'definition' | 'runStartedAt' | 'installedPolicy' | 'retention' | 'infer' | 'capturedTask' |
  'compiledPlanView'>;
type ManagedPlanAdmission = Omit<PlanAdmission, 'compilation' | 'terminalRun'> &
  Pick<Admission, 'prepared' | 'installedPolicy'> & Readonly<{
    managedRun: object;
  }>;

// The same checked Plan used by the installed publisher supplies first-write
// originals. The caller keeps the existing Request, compilation and authority.
export function installNodeValuesPlanFirstWrite(moon: unknown,
  journal: Pick<NodeValuesJournal, 'store' | 'epoch' | 'withPublisherInstallation'>,
  control: Pick<PublicationControl,
    'withNodeValuesFirstWriteOriginals' | 'issueNodeValuesInstalledRetention' | 'compiledInferEvaluationPolicy' |
    'rebindAcceptedModelResultRetention' | 'originalRunPlanAdmissionEvidence' | 'originalRunExplanationAdmissionEvidence' |
    'originalRunExplanationAdmissionAcknowledged'>) {
  const write = installNodeValuesFirstWrite(moon, journal.store, journal.epoch);
  const admitValues = (plan: ValuesPlan, input: PlanAdmission): AcceptedNodeValuesFirstWrite => {
    const owner = sourceFreePlanExecutionOwner(plan);
    const policy = sourceFreeValuesPolicyOriginal(plan);
    if (owner === undefined || policy === undefined || typeof owner.program !== 'object' || owner.program === null) {
      throw new TypeError('ClientNodeValuesFirstWritePlanUnavailable');
    }
    const prepared = owner.program;
    const program = (moon as Runtime).clientProgramDefinitionCid(prepared);
    const evidence = sourceFreeValuesAdmissionEvidence(plan);
    const original = control.originalRunPlanAdmissionEvidence(sourceFreePlanOriginal(plan), plan.runDefinition, program, evidence);
    const explanation = sourceFreePlanExplanation(plan);
    const facts = explanation === undefined ? undefined :
      control.originalRunExplanationAdmissionEvidence(explanation, plan.runDefinition, program, evidence).factsWire;
    const accepted = journal.withPublisherInstallation(moon, (_, installedPolicy) => {
      if (installedPolicy === undefined || installedPolicy !== policy.installedPolicy) {
        throw new TypeError('ClientNodeValuesFirstWritePlanUnavailable');
      }
      return control.withNodeValuesFirstWriteOriginals(owner.compiled, plan.runDefinition, policy.retention,
        (compiled, definition, retention) => write({...input, prepared, compiled, definition, retention,
          installedPolicy, runStartedAt: policy.createdAt, compiledPlanView: original?.planViewWire, explanationFacts: facts}));
    });
    if (explanation !== undefined) {
      control.originalRunExplanationAdmissionAcknowledged(explanation, plan.runDefinition, program, evidence);
    }
    acceptedPlanOriginals.set(accepted, {plan, request: input.request});
    return accepted;
  };
  const admitManaged = (plan: ContentPlan | CapturedTaskPlan, input: ManagedPlanAdmission,
      capture?: Readonly<{original: object; compilation?: object; logicalPlanOriginal?: object}>) => {
    const {prepared, request, managedRun, installedPolicy} = input;
    const logicalPlan = capture?.logicalPlanOriginal === undefined ? undefined :
      control.originalRunPlanAdmissionEvidence(capture.logicalPlanOriginal, plan.runDefinition,
        (moon as Runtime).clientProgramDefinitionCid(prepared), {
          prepared: plan.compiled.preparedEvidence.wire, authorization: plan.compiled.authorization.wire,
        });
    const {accepted, retention} = journal.withPublisherInstallation(moon, (_, selectedPolicy) => {
      if (selectedPolicy !== installedPolicy || input.current() !== true) {
        throw new TypeError('ClientNodeValuesFirstWritePlanUnavailable');
      }
      const retention = control.issueNodeValuesInstalledRetention(
        managedRun, prepared, request, selectedPolicy.original, plan.createdAt, localContractLimits);
      const capturedTask = capture === undefined ? undefined : {original: capture.original,
        material: rawOriginal((moon as Runtime).clientPrepareNodeCapturedTaskFirstWriteMaterials(
          managedRun, prepared, request, capture.original, input.current))};
      const accepted = control.withNodeValuesFirstWriteOriginals(plan.compiled, plan.runDefinition, retention,
        (compiled, definition, originalRetention) => write({...input, compiled, compilation: capture?.compilation,
          definition, retention: originalRetention, runStartedAt: plan.createdAt, capturedTask,
          compiledPlanView: logicalPlan?.planViewWire,
          terminalRun: capture?.compilation === undefined ? managedRun : undefined}));
      return {accepted, retention};
    });
    acceptedPlanOriginals.set(accepted, {plan, request, contentRetention: capture?.compilation === undefined ? retention : undefined});
    return accepted;
  };
  return Object.assign(admitValues, {
    content: (plan: ContentPlan, input: ManagedPlanAdmission, original?: object) =>
      admitManaged(plan, input, original === undefined ? undefined : {original}),
    capturedTask: (plan: CapturedTaskPlan, input: ManagedPlanAdmission, capture: CapturedTaskOriginal) =>
      admitManaged(plan, input, capture),
    model(plan: ModelPlan, input: ManagedPlanAdmission): AcceptedNodeValuesFirstWrite {
      const {prepared, request, managedRun, installedPolicy} = input;
      const runtime = moon as Runtime;
      const prepareMaterials = runtime.clientPrepareNodeModelFirstWriteMaterials;
      if (plan.kind !== 'infer' || plan.requestIdentity !== request ||
          modelRetentions.get(plan)?.accepted !== undefined || typeof prepareMaterials !== 'function' || input.current() !== true) {
        throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
      }
      const material = plan.originalInferRun;
      const accepted = journal.withPublisherInstallation(moon, (_, selectedPolicy) => {
        if (selectedPolicy === undefined || selectedPolicy !== installedPolicy) {
          throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
        }
        return control.withNodeValuesFirstWriteOriginals(plan.compiled, plan.runDefinition, () => {
          const previous = modelRetentions.get(plan);
          if (previous !== undefined) {
            if (previous.journal !== journal || previous.installedPolicy !== selectedPolicy ||
                previous.managedRun !== managedRun || previous.prepared !== prepared || previous.request !== request) {
              throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
            }
            return previous.initialRetention;
          }
          const checkedPolicy = control.compiledInferEvaluationPolicy(plan.compiled);
          const effectivePolicyCid = runtime.clientProgramAcquisitionCount(prepared) === 0
            ? selectedPolicy.dataPolicyCid : runtime.clientProgramPublicationDataPolicyCid(prepared);
          if (effectivePolicyCid === undefined || checkedPolicy?.cid !== effectivePolicyCid) {
            throw new TypeError('ClientNodeModelFirstWritePolicyMismatch');
          }
          const retention = control.issueNodeValuesInstalledRetention(
            managedRun, prepared, request, selectedPolicy.original, plan.createdAt, localContractLimits);
          let publication = effectivePolicyCid === selectedPolicy.dataPolicyCid ? retention : undefined;
          const entry: ModelRetentionOriginal = {journal, installedPolicy, managedRun, prepared, request,
            initialRetention: retention, policy: Object.freeze({dataPolicyCid: effectivePolicyCid,
              forPublication() {
                const first = entry.accepted;
                if (first === undefined) throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
                return publication ??= control.rebindAcceptedModelResultRetention(
                  managedRun, prepared, request, first, effectivePolicyCid, localContractLimits);
              }})};
          modelRetentions.set(plan, entry);
          return retention;
        }, (compiled, definition, originalRetention, compilation) => {
          const original = modelRetentions.get(plan);
          if (compilation === undefined || original === undefined) {
            throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
          }
          if (original.materialsRefusal !== undefined) throw original.materialsRefusal.cause;
          if (original.materials === undefined) {
            try {
              original.materials = rawOriginal(Reflect.apply(prepareMaterials, runtime,
                [managedRun, prepared, request, material, input.current]));
            } catch (cause) {
              original.materialsRefusal = {cause};
              throw cause;
            }
          }
          return write({...input, compiled, compilation, definition, retention: originalRetention,
            runStartedAt: plan.createdAt, infer: {original: material, material: original.materials}});
        }, {material, prepared, request});
      });
      const retention = modelRetentions.get(plan);
      if (retention === undefined) throw new TypeError('ClientNodeModelFirstWritePlanUnavailable');
      retention.accepted = accepted;
      acceptedPlanOriginals.set(accepted, {plan, request});
      return accepted;
    },
  });
}
