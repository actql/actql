// Issue the original Run through the same MoonBit compiler and publication
// owners that the Native Site uses to admit the wire. The test keeps these
// handles within one linked module, including when it selects the Node pack.
import assert from 'node:assert/strict';
import {checked} from '../../adapters/host-common/runtime-result.mjs';
import type {FixtureTaskIssuer, Handle} from './source-program.fixture.mjs';
export type {Handle} from './source-program.fixture.mjs';

export type Result<T> = {readonly $tag: 1; readonly _0: T} | {readonly $tag: 0; readonly _0: unknown};
type Environment = Handle<'environment'>;
export type Program = Handle<'program'>;
export type Tasks = Handle<'tasks'>;
export type Admission = Handle<'admission'>;
export type Definition = Handle<'definition'>;
type Allowed = Handle<'allowed'>;
type Values = Handle<'values'>;
type EffectProgram = Handle<'effect-program'>;
type EffectCompilation = Handle<'effect-compilation'>;
export type EffectAdmission = Handle<'effect-admission'>;
type EffectMaterials = Handle<'effect-materials'>;
export type Request = Handle<'request'>;
type Progress = Handle<'task-progress'>;
type RunProjection = Handle<'run-projection'>;
export type Dispatch = Handle<'dispatch'>;
export type SiteSelection = {
  taskAttempt: number; dispatchId: string; siteKey: string; siteGeneration: number;
  runtimeBundleCid: string; connectorRegistration: string; connectorRevision: string;
  strategyRevision: string; obligationsCid: string; budgetCid: string;
  evidenceIssuerCapabilityCid: string; grantCid: string;
};

export function siteArguments(site: SiteSelection) {
  return [site.taskAttempt, site.dispatchId, site.siteKey, site.siteGeneration, site.runtimeBundleCid,
    site.connectorRegistration, site.connectorRevision, site.strategyRevision, site.obligationsCid,
    site.budgetCid, site.evidenceIssuerCapabilityCid, site.grantCid] as const;
}

type TaskOriginal = [Program, Tasks, Admission, Definition];
type Claim = {taskKey: string; dispatchCid: string; definitionCid: string; reserved: boolean;
  unstarted: boolean; authorized: boolean; cancelled: boolean; failed: boolean};
type SourceEvidence = {sourceEvidenceWire: string; inputLogicalWire: string; sourceRef: string;
  sourceContractCid: string; authorityScopeCid: string; dataPolicyCid: string; captureStartedAt: string;
  captureCompletedAt: string};
type EvidenceLimits = {maxWireBytes: number; maxNodes: number; maxDepth: number};

type DefinitionArguments = [scope: string, run: string, created: string, until: string];
type AdmissionArguments = [context: string, policy: string, expiresAt: string];
type MaterialsArguments = [environment: Environment, wire: string, document: string, parameters?: string];

export interface ResidentProgramBindings extends FixtureTaskIssuer {
  clientValuesHostCompile(prepared: Program): Result<Values>;
  clientValuesHostCompiledPlanWire(values: Values): string;
  clientValuesHostIssueAllowedRun(program: Program, values: Values, ...facts: AdmissionArguments): Result<Allowed>;
  clientValuesHostIssueSourceFreeRunDefinition(program: Program, values: Values, admission: Admission,
    ...facts: DefinitionArguments): Result<Definition>;
  clientValuesHostIssueSourceFreeRunMaterials(program: Program, values: Values, admission: Admission,
    definition: Definition, ...facts: MaterialsArguments): Result<string>;
  clientValuesHostIssueTaskRunMaterials(program: Program, tasks: Tasks, admission: Admission,
    definition: Definition, ...facts: MaterialsArguments): Result<string>;
  clientValuesHostResultNames(compilation: Values): string[];
  clientValuesHostResultDefinitions(program: Program, values: Values): Result<string[]>;
  clientValuesHostTaskResultDefinitions(program: Program, tasks: Tasks): Result<string[]>;
  clientValuesHostTaskExecutionShape(program: Program): [taskCount: number, acquisitionCount: number];
  clientValuesHostTaskKeys(program: Program): Result<string[]>;
  clientValuesHostTaskInputBinding(program: Program, task: number): Result<string>;
  clientValuesHostDispatchCid(dispatch: Dispatch): string;
  clientValuesHostDispatchWire(dispatch: Dispatch): Result<string>;
  clientValuesHostPrepareTaskDispatch(...arguments_: [...TaskOriginal, Request, number,
    ...ReturnType<typeof siteArguments>]): Result<Dispatch>;
  clientValuesHostPrepareEffectSourceDispatch(...arguments_: [EffectAdmission, Definition, Request,
    ...ReturnType<typeof siteArguments>]): Result<Dispatch>;
  clientValuesHostInspectTaskProgress(...arguments_: [...TaskOriginal, string, readonly string[]]): Result<Progress>;
  clientValuesHostPrepareRemoteTaskPhysicalStart(progress: Progress, taskKey: string, dispatchCid: string,
    requested: Request, retained: Request, definitionCid: string, reserved: boolean, unstarted: boolean,
    authorized: boolean, cancelled: boolean, failed: boolean): Result<boolean>;
  clientValuesHostProjectRemoteTaskRun(progress: Progress, observedAt: string, cancelled: boolean,
    claimed: string[]): Result<RunProjection>;
  clientValuesHostRemoteTaskRunFields(projection: RunProjection): string[];
  clientValuesHostRemoteTaskRunWork(projection: RunProjection): string[];
  clientValuesHostTaskProgressFields(progress: Progress): string[][];
  clientValuesHostTaskProgressExecutionComplete(progress: Progress): boolean;
  clientValuesHostTaskProgressResultTasks(progress: Progress): number[];
  clientValuesHostSourceEvidenceFacts(program: Program, stage: number, source: number): string[] | undefined;
  clientValuesHostIssueTaskInvocation(...arguments_: [...TaskOriginal,
    evidenceWire: string, inputWire: string, ref: string, contractCid: string, authorityCid: string,
    policyCid: string, started: string, completed: string, bytes: number, nodes: number, depth: number]): Result<string[]>;
  clientValuesHostAdmitRunEvidenceValue(kind: string, wire: string, bytes: number,
    nodes: number, depth: number): Result<Handle<'run-evidence'>>;
  clientValuesHostAdmitPublicationContract(kind: string, wire: string, bytes: number,
    nodes: number, depth: number): Result<Handle<'publication-contract'>>;
  clientValuesHostRunEvidenceValueIdentity(evidence: Handle<'run-evidence'>): string;
  clientValuesHostPublicationContractIdentity(contract: Handle<'publication-contract'>): string;
  clientValuesHostTaskResultNames(tasks: Tasks): string[];
  clientValuesHostTaskResultSchema(program: Program, ordinal: number): Result<string[]>;
  clientValuesHostSourceFreeRequestIdentity(program: Program, authority: string, request: string): Result<Request>;
  clientValuesHostPrepareEffect(document: string, format: 'json', environment: Environment,
    parameters: undefined, publication: undefined): Result<EffectProgram>;
  clientValuesHostCompileEffect(prepared: EffectProgram, completionFree: boolean): Result<EffectCompilation>;
  clientValuesHostEffectShape(compilation: EffectCompilation): [number, number, number];
  clientValuesHostEffectSourceInputBinding(compilation: EffectCompilation, request: undefined): Result<string>;
  clientValuesHostIssueAllowedEffectRun(compilation: EffectCompilation, ...facts: AdmissionArguments): Result<EffectAdmission>;
  clientValuesHostAllowedEffectPreparedWire(allowed: EffectAdmission): string;
  clientValuesHostAllowedEffectAuthorizationWire(allowed: EffectAdmission): string;
  clientValuesHostIssueEffectRunDefinition(allowed: EffectAdmission, ...facts: DefinitionArguments): Result<Definition>;
  clientValuesHostIssueEffectRunMaterials(allowed: EffectAdmission, definition: Definition,
    environment: Environment, wire: string, document: string, parameters: string | undefined, request: undefined): Result<string>;
  clientValuesHostAdmitEffectRunMaterials(wire: string, definitionCid: string, textTime: boolean, veca: boolean,
    rela: boolean, sga: boolean, tea: boolean, calendar: boolean, textRank: boolean, issued: undefined,
    expectedRequest: undefined, source: undefined, numericProfileCid: undefined): Result<EffectMaterials>;
  clientValuesHostRestoredEffectAllowed(materials: EffectMaterials): EffectAdmission;
  clientValuesHostRestoredEffectCompilation(materials: EffectMaterials): EffectCompilation;
  clientValuesHostRestoredEffectDefinition(materials: EffectMaterials): Definition;
  clientValuesHostRestoredEffectPrepared(materials: EffectMaterials): EffectProgram;
  clientValuesHostEffectRequestIdentity(prepared: EffectProgram, authority: string, request: string): Result<Request>;
}

type AdmissionFacts = {executionContextCid: string; hostPolicyCid: string; expiresAt: string};
type Materials = {environment: Environment; environmentWire: string; document: string;
  format: 'json'; parametersWire?: string};

export function value<T>(result: Result<T>): T {
  return checked(result) as T;
}

function originalMaterials(result: Result<string>) {
  if (result.$tag === 0) {
    throw Object.assign(new Error('RunHostRunMaterialsRejected', {cause: result._0}),
      {code: 'RunHostRunMaterialsRejected'});
  }
  return value(result);
}

function resultDefinitions(result: Result<string[]>, names: readonly string[]) {
  const fields = value(result);
  assert.equal(fields.length, names.length * 3, 'MoonBit Result inventory triples');
  const definitions = [];
  for (let index = 0; index < fields.length; index += 3) {
    assert.equal(fields[index], names[index / 3], 'original declared Result name');
    definitions.push({name: fields[index], cid: fields[index + 1], wire: fields[index + 2]});
  }
  return definitions;
}

export function dispatchFacts(host: ResidentProgramBindings, dispatch: Result<Dispatch>) {
  const request = value(dispatch);
  return {cid: host.clientValuesHostDispatchCid(request), wire: value(host.clientValuesHostDispatchWire(request))};
}

export function residentProgramIssuer(host: ResidentProgramBindings) {
  const allowedFacts = (issued: Allowed) => ({
    admission: host.clientValuesHostAllowedRunAdmission(issued),
    preparedInvocationWire: host.clientValuesHostAllowedRunPreparedWire(issued),
    authorizationWire: host.clientValuesHostAllowedRunAuthorizationWire(issued),
  });
  return {
    admitEnvironment(wire: string, evidenceCid: string): Environment {
      const environment = host.clientValuesHostEnvironment(
        wire, evidenceCid, false, false, true, false, false, false, false, undefined);
      assert.ok(environment, 'MoonBit admitted the original Resident environment');
      return environment;
    },
    prepare(document: string, format: 'json', environment: Environment): Program {
      return value(host.clientValuesHostPrepare(document, format, environment, undefined, undefined));
    },
    compileValues: (prepared: Program) => value(host.clientValuesHostCompile(prepared)),
    compileTasks: (prepared: Program): Tasks => value(host.clientValuesHostCompileTasks(prepared)),
    issueAllowedRun(prepared: Program, compilation: Values, facts: AdmissionFacts) {
      return allowedFacts(value(host.clientValuesHostIssueAllowedRun(prepared, compilation,
        facts.executionContextCid, facts.hostPolicyCid, facts.expiresAt)));
    },
    issueAllowedTaskRun(prepared: Program, compilation: Tasks, facts: AdmissionFacts) {
      return allowedFacts(value(host.clientValuesHostIssueAllowedTaskRun(prepared, compilation,
        facts.executionContextCid, facts.hostPolicyCid, facts.expiresAt)));
    },
    issueSourceFreeRunDefinition(prepared: Program, compilation: Values, admission: Admission,
      ...facts: DefinitionArguments) {
      return value(host.clientValuesHostIssueSourceFreeRunDefinition(prepared, compilation, admission, ...facts));
    },
    issueTaskRunDefinition(prepared: Program, compilation: Tasks, admission: Admission,
      ...facts: DefinitionArguments): Definition {
      return value(host.clientValuesHostIssueTaskRunDefinition(prepared, compilation, admission, ...facts));
    },
    privateRunDefinition: (definition: Definition) => ({
      wire: host.clientValuesHostRunDefinitionWire(definition),
      cid: host.clientValuesHostRunDefinitionCid(definition),
    }),
    privateCompilationWires: (compilation: Values) => ({compiledPlan: host.clientValuesHostCompiledPlanWire(compilation)}),
    privateTaskCompilationWires: (compilation: Tasks) => ({compiledPlan: host.clientValuesHostTaskCompiledPlanWire(compilation)}),
    issueSourceFreeRunMaterials(prepared: Program, compilation: Values, admission: Admission,
      definition: Definition, materials: Materials) {
      return originalMaterials(host.clientValuesHostIssueSourceFreeRunMaterials(prepared, compilation, admission,
        definition, materials.environment, materials.environmentWire, materials.document, materials.parametersWire));
    },
    issueTaskRunMaterials(prepared: Program, compilation: Tasks, admission: Admission,
      definition: Definition, materials: Materials) {
      return originalMaterials(host.clientValuesHostIssueTaskRunMaterials(prepared, compilation, admission,
        definition, materials.environment, materials.environmentWire, materials.document, materials.parametersWire));
    },
    resultDefinitions: (prepared: Program, compilation: Values) =>
      resultDefinitions(host.clientValuesHostResultDefinitions(prepared, compilation),
        host.clientValuesHostResultNames(compilation)),
    taskResultDefinitions: (prepared: Program, compilation: Tasks) =>
      resultDefinitions(host.clientValuesHostTaskResultDefinitions(prepared, compilation),
        host.clientValuesHostTaskResultNames(compilation)),
    taskExecutionShape(prepared: Program, _compilation: Tasks) {
      const [taskCount, acquisitionCount] = host.clientValuesHostTaskExecutionShape(prepared);
      return {taskCount, acquisitionCount};
    },
    taskKeys: (prepared: Program, _compilation: Tasks) => value(host.clientValuesHostTaskKeys(prepared)),
    taskInputBinding: (prepared: Program, task: number) => value(host.clientValuesHostTaskInputBinding(prepared, task)),
    taskResultSchema(prepared: Program, compilation: Tasks, name: string) {
      const ordinal = host.clientValuesHostTaskResultNames(compilation).indexOf(name);
      assert.notEqual(ordinal, -1, 'original named Result');
      const [cid, wire, ...fields] = value(host.clientValuesHostTaskResultSchema(prepared, ordinal));
      assert.deepEqual(Object.keys(JSON.parse(wire)).sort(), fields);
      return {cid, wire, fields};
    },
    prepareTaskRequest: (prepared: Program, _compilation: Tasks, authority: string, request: string) =>
      value(host.clientValuesHostSourceFreeRequestIdentity(prepared, authority, request)),
    issueTaskDispatch(...args: [...TaskOriginal, Request, number, SiteSelection]) {
      const [prepared, compilation, admission, definition, request, task, site] = args;
      return dispatchFacts(host, host.clientValuesHostPrepareTaskDispatch(
        prepared, compilation, admission, definition, request, task, ...siteArguments(site)));
    },
    prepareTaskPhysicalStart(...args: [...TaskOriginal, string, readonly string[], Request, Request, Claim]) {
      const [prepared, compilation, admission, definition, authority, records, requested, retained, claim] = args;
      const progress = value(host.clientValuesHostInspectTaskProgress(
        prepared, compilation, admission, definition, authority, records));
      return value(host.clientValuesHostPrepareRemoteTaskPhysicalStart(progress, claim.taskKey,
        claim.dispatchCid, requested, retained, claim.definitionCid, claim.reserved, claim.unstarted,
        claim.authorized, claim.cancelled, claim.failed));
    },
    projectTaskSiteRun(...args: [...TaskOriginal, string, readonly string[], string, boolean]) {
      const [prepared, compilation, admission, definition, authority, records, observedAt, cancelled] = args;
      const progress = value(host.clientValuesHostInspectTaskProgress(
        prepared, compilation, admission, definition, authority, records));
      const projection = value(host.clientValuesHostProjectRemoteTaskRun(progress, observedAt, cancelled, []));
      const [stateWire, , next, publication, cleanup] = host.clientValuesHostRemoteTaskRunFields(projection);
      const work = host.clientValuesHostRemoteTaskRunWork(projection);
      return {stateWire, nextTask: Number(next) < 0 ? undefined : Number(next),
        publicationReady: publication === '1', cleanupComplete: cleanup === '1',
        executionComplete: host.clientValuesHostTaskProgressExecutionComplete(progress),
        resultTasks: host.clientValuesHostTaskProgressResultTasks(progress),
        tasks: host.clientValuesHostTaskProgressFields(progress).map((row, index) =>
          ({cleanup: row[3], nextWork: work[index]}))};
    },
    sourceEvidenceFacts(prepared: Program, stage: number, source: number) {
      const facts = host.clientValuesHostSourceEvidenceFacts(prepared, stage, source);
      assert.ok(facts, 'original checked Source evidence');
      const [sourceRef, sourceContractCid, , sourceDataPolicyCid] = facts;
      return {sourceRef, sourceContractCid, sourceDataPolicyCid};
    },
    issueTaskInvocation(...args: [...TaskOriginal, SourceEvidence, EvidenceLimits]) {
      const [prepared, compilation, admission, definition, source, limits] = args;
      const capacity = [limits.maxWireBytes, limits.maxNodes, limits.maxDepth] as const;
      const [observationCid, observationWire, invocationCid, invocationWire] = value(
        host.clientValuesHostIssueTaskInvocation(prepared, compilation, admission, definition,
          source.sourceEvidenceWire, source.inputLogicalWire, source.sourceRef, source.sourceContractCid,
          source.authorityScopeCid, source.dataPolicyCid, source.captureStartedAt, source.captureCompletedAt, ...capacity));
      const observation = value(host.clientValuesHostAdmitRunEvidenceValue('observation_set', observationWire, ...capacity));
      const invocation = value(host.clientValuesHostAdmitPublicationContract('run_invocation', invocationWire, ...capacity));
      assert.equal(host.clientValuesHostRunEvidenceValueIdentity(observation), observationCid);
      assert.equal(host.clientValuesHostPublicationContractIdentity(invocation), invocationCid);
      return {observation: {cid: observationCid, wire: observationWire}};
    },
    issueEffectSourceDispatch(allowed: EffectAdmission, definition: Definition, request: Request, site: SiteSelection) {
      return dispatchFacts(host, host.clientValuesHostPrepareEffectSourceDispatch(
        allowed, definition, request, ...siteArguments(site)));
    },
    prepareEffect: (document: string, format: 'json', environment: Environment) =>
      value(host.clientValuesHostPrepareEffect(document, format, environment, undefined, undefined)),
    compileEffect: (prepared: EffectProgram) => value(host.clientValuesHostCompileEffect(prepared, false)),
    effectExecutionShape(_prepared: EffectProgram, compilation: EffectCompilation) {
      const [taskCount, acquisitionCount, effectCount] = host.clientValuesHostEffectShape(compilation);
      return {taskCount, acquisitionCount, effectCount};
    },
    effectSourceInputBinding: (compilation: EffectCompilation) =>
      value(host.clientValuesHostEffectSourceInputBinding(compilation, undefined)),
    issueAllowedEffectRun(_prepared: EffectProgram, compilation: EffectCompilation, facts: AdmissionFacts) {
      return value(host.clientValuesHostIssueAllowedEffectRun(compilation,
        facts.executionContextCid, facts.hostPolicyCid, facts.expiresAt));
    },
    privateEffectRunEvidence: (allowed: EffectAdmission) => ({
      preparedInvocationWire: host.clientValuesHostAllowedEffectPreparedWire(allowed),
      authorizationWire: host.clientValuesHostAllowedEffectAuthorizationWire(allowed),
    }),
    issueEffectRunDefinition: (allowed: EffectAdmission, ...facts: DefinitionArguments) =>
      value(host.clientValuesHostIssueEffectRunDefinition(allowed, ...facts)),
    issueEffectRunMaterials(allowed: EffectAdmission, definition: Definition, materials: Materials) {
      return value(host.clientValuesHostIssueEffectRunMaterials(allowed, definition,
        materials.environment, materials.environmentWire, materials.document, materials.parametersWire, undefined));
    },
    admitEffectRunMaterials(wire: string, definitionCid: string) {
      const restored = value(host.clientValuesHostAdmitEffectRunMaterials(wire, definitionCid,
        false, false, true, false, false, false, false, undefined, undefined, undefined, undefined));
      return {
        prepared: host.clientValuesHostRestoredEffectPrepared(restored),
        compilation: host.clientValuesHostRestoredEffectCompilation(restored),
        allowed: host.clientValuesHostRestoredEffectAllowed(restored),
        definition: host.clientValuesHostRestoredEffectDefinition(restored),
      };
    },
    prepareEffectRequest: (prepared: EffectProgram, _compilation: EffectCompilation, authority: string, request: string) =>
      value(host.clientValuesHostEffectRequestIdentity(prepared, authority, request)),
  };
}
