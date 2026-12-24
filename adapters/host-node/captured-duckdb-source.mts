// Bind the admitted DuckDB configuration and capacity to the checked Source
// preparation. The common Source Work owns opening and reading the database.
import {readFile} from 'node:fs/promises';
import {duckDBPhysicalTarget} from './duckdb-physical-target.mjs';
import {validateLimits} from '../connectors/duckdb/node/configuration.mjs';
import {checkDuckDBAcquisitionPlanning, installedDuckDBQueryReceiveLimits, selectInstalledDuckDBAcquisition} from './installed-duckdb-planning.mjs';
import {type DuckDBCapacityRuntime, computePhysicalCapacity} from '../connectors/duckdb/node/physical-capacity.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {prepareOriginalSourceQuery} from './original-query-preparation.mjs';
import {ExecutionAuthorizationError} from
  '../host-common/authorization-gate.mjs';
import type {createAuthorizationGate} from '../host-common/authorization-gate.mjs';

type QueryOptions = Parameters<typeof prepareOriginalSourceQuery>[0];
type SelectionInputs = Parameters<typeof selectInstalledDuckDBAcquisition>[0];
type Selection = ReturnType<typeof selectInstalledDuckDBAcquisition>['selection'];
type TransportLimits = Parameters<typeof validateLimits>[0];
type Authorize = ReturnType<typeof createAuthorizationGate>['authorize'];
type ReadDecision = Pick<Awaited<ReturnType<Authorize>>, 'action' | 'basis' | 'reason'>;
type SourceAccess = Readonly<{
  authorization?: {authorize(...args: Parameters<Authorize>): ReadDecision | Promise<ReadDecision>};
  connection?: string;
  resource?: string;
  sourceRef: string;
  subjectCid?: string;
}>;
type Occurrence = Readonly<{stage: number; input: number; task: number}>;
type Runtime = DuckDBCapacityRuntime & QueryOptions['moon'] & SelectionInputs['moon'] & Readonly<{
  clientProgramMatchesRequestIdentity(owner: unknown, request: unknown): boolean;
  clientProgramPrepareLocalQueryRequirement: NonNullable<QueryOptions['moon']['clientProgramPrepareLocalQueryRequirement']>;
  clientProgramQueryRequirementSourceEvidenceFacts(requirement: unknown): unknown;
  clientProgramQueryRequirementCid(requirement: unknown): string;
  clientProgramQueryRequirementInputContractCid(requirement: unknown): string;
  clientProgramQueryRequirementOutputContractCid(requirement: unknown): string;
  clientProgramPrepareDuckDBSourceEvidenceContext(requirement: unknown): unknown;
  clientProgramPrepareDuckDBCaptureCapacity?(requirement: unknown, schema: string, table: string,
    query: string, evidence: string, receive: object): unknown;
  clientProgramCapturedBroadConfiguration(acquisition: unknown): unknown;
  clientProgramCapturedNativeConfiguration(acquisition: unknown): unknown;
}>;
type CaptureOptions = Omit<QueryOptions, 'moon' | 'stage' | 'input' | 'fragment' | 'ordered'> & Readonly<{
  moon: Runtime;
  database: string;
  schema: string;
  table: string;
  fragment: string;
  ordered: string;
  sourceAccess: SourceAccess;
  transportLimits: TransportLimits;
  acquisitionPlanning?: unknown;
  occurrence?: Occurrence;
}>;
type PrepareCaptureOptions = CaptureOptions & Readonly<{
  originalCapture?: Readonly<{requirement: unknown; capacity?: unknown}>;
  originalContracts?: SelectionInputs['contracts'];
  requireImmediateReadAuthorization?: boolean;
}>;
type Preparation = Readonly<{
  moon: Runtime;
  requirement: unknown;
  acquisition: unknown;
  broad: boolean;
  transportLimits: TransportLimits;
  capacityEnvelope: unknown;
}>;
type RetainedPreparation = Readonly<{
  requirement: unknown;
  broad?: never;
  acquisition?: never;
  moon?: never;
  transportLimits?: never;
  capacityEnvelope?: never;
}>;

const contractRoot = new URL('../../spec/contracts/', import.meta.url);
const contractFiles = [
  'actql-query-acquisition.json',
  'actql-query-process-evidence.json',
] as const;
const preparations = new WeakMap<object, Preparation | RetainedPreparation>();
const transportLimitKeys = Object.freeze(['maxRows', 'maxCells', 'maxTransportBytes',
  'maxSqlBytes', 'maxParameters', 'maxColumns', 'memoryBytes', 'threads',
  'cancelWaitMs', 'maxChunkRows', 'maxChunkBytes', 'maxSingleRowBytes', 'maxContainerBytes']);
function admittedTransportPolicy(limits: TransportLimits, moon: Runtime) {
  const validated = validateLimits(limits);
  computePhysicalCapacity(validated, moon);
  return Object.freeze(Object.fromEntries(transportLimitKeys.map(key => [key, validated[key]])));
}

function sourceQueryRows(sourceRef: string, limits: ReturnType<typeof admittedTransportPolicy>) {
  return Object.freeze({source_ref: sourceRef, max_rows: Math.min(limits.maxRows!, 2_147_483_647)});
}

// This pure authorization check precedes comparison. The provider still
// checks the current gate again immediately before opening its read session.
async function currentReadDecision(database: string, access: SourceAccess | undefined, signal?: AbortSignal): Promise<ReadDecision> {
  if (typeof access?.authorization?.authorize !== 'function') {
    return {action: 'deny', basis: 'account', reason: 'configuration_missing'};
  }
  return access.authorization.authorize('acquisition', {
    connection: access.connection ?? 'local-database',
    resource: access.resource ?? database, operation: 'read',
  }, {subjectCid: access.subjectCid, signal});
}

function checkedSourceForRequirement(moon: Runtime, requirement: unknown, sourceAccess: SourceAccess | undefined) {
  const sourceFacts = checked(
    moon.clientProgramQueryRequirementSourceEvidenceFacts(requirement));
  if (!Array.isArray(sourceFacts) || sourceFacts.length !== 6 ||
      !sourceFacts.every(value => typeof value === 'string')) {
    throw new Error('InstalledSourceEvidenceFactsUnavailable');
  }
  const [sourceRef, sourceContractCid, carrierSchemaContractCid,
    sourceDataPolicyCid, dataClassification, sourceViewContractCid] =
    sourceFacts;
  if (sourceRef !== sourceAccess?.sourceRef) {
    throw new Error('InstalledSourceProgramMismatch');
  }
  const checkedSource = Object.freeze({
    requirementCid: moon.clientProgramQueryRequirementCid(requirement),
    sourceRef, sourceContractCid, carrierSchemaContractCid,
    sourceDataPolicyCid, dataClassification, sourceViewContractCid,
    inputContractCid:
      moon.clientProgramQueryRequirementInputContractCid(requirement),
    outputContractCid:
      moon.clientProgramQueryRequirementOutputContractCid(requirement),
  });
  return checkedSource;
}

function describeCapturedSource(checkedSource: ReturnType<typeof checkedSourceForRequirement>,
  selection: Selection | undefined, admittedLimits: TransportLimits,
  planning: unknown, occurrence: Occurrence,
  sourceAccess: SourceAccess, database: string, schema: string, table: string) {
  return Object.freeze({checkedSource, selection,
    physicalPolicy: Object.freeze({transportLimits: admittedLimits,
      acquisitionPlanning: planning ?? null}),
    occurrence: Object.freeze({...occurrence}),
    readTuple: Object.freeze({connection: sourceAccess.connection ??
      'local-database', resource: sourceAccess.resource ?? database,
    operation: 'read'}),
    physicalBinding: duckDBPhysicalTarget({database, schema, table})});
}

// Readonly target metadata for an already saved Model input. The original
// recovery Request backs this call; it selects no acquisition or physical read.
export function prepareRetainedCapturedDuckDBSource({moon, preparedProgram, requestIdentity,
  registry, values, fragment, ordered, sourceAccess, database, schema, table,
  transportLimits, acquisitionPlanning, occurrence}: CaptureOptions) {
  if (requestIdentity === undefined ||
      moon.clientProgramMatchesRequestIdentity(preparedProgram, requestIdentity) !== true ||
      occurrence === undefined || !['stage', 'input', 'task'].every(name =>
        Number.isSafeInteger(occurrence[name as keyof Occurrence]) && occurrence[name as keyof Occurrence] >= 0)) {
    throw new Error('InstalledSourcePreparationMismatch');
  }
  const admittedLimits = admittedTransportPolicy(transportLimits, moon);
  const requirement = checked(moon.clientProgramPrepareLocalQueryRequirement(preparedProgram,
    occurrence.stage, occurrence.input, registry, values, fragment, ordered,
    sourceQueryRows(sourceAccess.sourceRef, admittedLimits)));
  const checkedSource = checkedSourceForRequirement(moon, requirement, sourceAccess);
  const planning = acquisitionPlanning === undefined ? undefined
    : checkDuckDBAcquisitionPlanning(acquisitionPlanning, moon);
  const prepared = describeCapturedSource(checkedSource, undefined, admittedLimits, planning?.data,
    occurrence, sourceAccess, database, schema, table);
  // Retain only this checked requirement for explicit saved-capture restoration.
  // This record has no acquisition, physical configuration or new-read owner.
  preparations.set(prepared, Object.freeze({requirement}));
  return prepared;
}

// Checked preparation for the Host's acquisition Checkpoint. It does not
// open the database or infer authority from the source CID. The returned
// handle can only be consumed with the same checked Program and Host profile.
export async function prepareCapturedDuckDBSource({moon, preparedProgram,
  preparedEffect,
  queryTimePreparation, requestIdentity, originalCapture, originalContracts,
  registry, values, fragment, ordered, database, schema, table,
  sourceAccess, transportLimits, acquisitionPlanning, requireImmediateReadAuthorization = false,
  occurrence = {stage: 0, input: 0, task: 0}}: PrepareCaptureOptions) {
  if (typeof database !== 'string' || typeof schema !== 'string' ||
      typeof table !== 'string' || registry === undefined || registry === null ||
      typeof values !== 'string' || typeof fragment !== 'string' ||
      typeof ordered !== 'string' || typeof requireImmediateReadAuthorization !== 'boolean' ||
      (preparedProgram === undefined) ===
        (preparedEffect === undefined)) {
    throw new TypeError('InvalidInstalledSourceConfiguration');
  }
  if (![occurrence.stage, occurrence.input, occurrence.task].every(Number.isSafeInteger) ||
      occurrence.stage < 0 || occurrence.input !== 0 || occurrence.task !== occurrence.stage ||
      occurrence.task > 1) throw new TypeError('InvalidAcquisitionOccurrence');
  // This installed profile has one captured source at the first task. The
  // owner rejects a different checked source rather than using file settings
  // as a substitute for the Program's source declaration.
  const admittedLimits = admittedTransportPolicy(transportLimits, moon);
  const {requirement} = originalCapture ?? prepareOriginalSourceQuery({moon,
    preparedProgram, preparedEffect, stage: occurrence.stage, input: occurrence.input,
    registry, values, fragment, ordered, queryTimePreparation, requestIdentity,
    registeredRows: sourceQueryRows(sourceAccess.sourceRef, admittedLimits)});
  const checkedSource = checkedSourceForRequirement(moon, requirement, sourceAccess);
  const sourceRef = checkedSource.sourceRef;
  checked(moon.clientProgramPrepareDuckDBSourceEvidenceContext(requirement));
  const contracts = originalContracts ?? await Promise.all(contractFiles.map(name =>
    readFile(new URL(name, contractRoot), 'utf8'))) as [...SelectionInputs['contracts']];
  const planning = acquisitionPlanning === undefined ? undefined
    : checkDuckDBAcquisitionPlanning(acquisitionPlanning, moon);
  const receive = installedDuckDBQueryReceiveLimits(moon, admittedLimits);
  const selectionInputs = {moon, requirement, contracts, receive,
    source: {database, schema, table, sourceRef}, policy: planning?.policy};
  // A bounded capacity envelope is preparation, not a selected acquisition
  // or a read grant. It lets the existing pair ledger retain a completed
  // first input while the second input still awaits its own authorization.
  const capacityEnvelope = originalCapture?.capacity ?? (typeof moon.clientProgramPrepareDuckDBCaptureCapacity === 'function'
    ? checked(moon.clientProgramPrepareDuckDBCaptureCapacity(requirement,
      schema, table, ...contracts, receive)) : undefined);
  let acquisition: unknown, broad = false, selection: Selection | undefined;
  const decision = await currentReadDecision(database, sourceAccess);
  if (decision.action === 'dispatch') {
    ({acquisition, broad, selection} = selectInstalledDuckDBAcquisition(selectionInputs));
  } else if (decision.action === 'deny' ||
      requireImmediateReadAuthorization && decision.action === 'unsupported') {
    // This requirement only stops pre-Run preparation when no later Host
    // authorization owner exists. Actual reads still check current authority.
    throw new ExecutionAuthorizationError(decision);
  }
  // A delegated/held read has no execution authority yet. Its existing
  // Checkpoint owner handles approval; comparison waits for resumed access.
  // Source count and downstream Effects do not change candidate eligibility.
  // The Host-resolved physical target is part of what an approval covers:
  // the same checked source read from another schema or table is another
  // read. Physical names are bound by their exact UTF-8 bytes (hex): the
  // database distinguishes names that ActQL's logical text normalization
  // treats as equal. The readable names are display only.
  const prepared = describeCapturedSource(checkedSource, selection, admittedLimits, planning?.data,
    occurrence, sourceAccess, database, schema, table);
  preparations.set(prepared, Object.freeze({moon, requirement, acquisition, broad,
    transportLimits: admittedLimits, capacityEnvelope}));
  return prepared;
}

// Keep the selected configuration's typed owner. Broad remains Broad, with
// the existing Client/Local residual represented in capacity admission.
export function capturedDuckDBConfiguration(prepared: object) {
  const owner = preparations.get(prepared);
  if (owner === undefined) {
    throw new TypeError('InstalledSourcePreparationMismatch');
  }
  if (owner.acquisition === undefined) {
    throw new TypeError('InstalledSourceSelectionRequired');
  }
  return (owner.broad ? owner.moon.clientProgramCapturedBroadConfiguration
    : owner.moon.clientProgramCapturedNativeConfiguration)(owner.acquisition);
}

export function capturedDuckDBPhysicalCapacity(prepared: object) {
  const owner = preparations.get(prepared);
  if (owner === undefined || owner.transportLimits === undefined) {
    throw new TypeError('InstalledSourcePreparationMismatch');
  }
  return computePhysicalCapacity(owner.transportLimits, owner.moon);
}

export function capturedDuckDBPendingCapacity(prepared: object) {
  const owner = preparations.get(prepared);
  if (owner?.capacityEnvelope === undefined) {
    throw new TypeError('InstalledSourceCapacityEnvelopeUnavailable');
  }
  return owner.capacityEnvelope;
}

export function capturedDuckDBRequirement(prepared: object) {
  const owner = preparations.get(prepared);
  if (owner === undefined) throw new TypeError('InstalledSourcePreparationMismatch');
  return owner.requirement;
}
