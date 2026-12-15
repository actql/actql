// Host-owned physical source installation. Programs select a checked Catalog
// source; they cannot provide a file path, account grant, or transport policy.
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {setImmediate as yieldEventLoop} from 'node:timers/promises';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {startInstalledRowRun} from './installed-row-run.mjs';
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import {AcquisitionOpenError, acquisitionFailure} from '../host-common/acquisition-outcome.mjs';
import {contentCid} from './local-account-config.mjs';
import {duckDBPhysicalTarget} from './duckdb-physical-target.mjs';
import {validInstallationBinding} from './ordinary-source-binding.mjs';
import {installedConnectors} from '../connectors-builtin/installations.generated.mjs';
import {INSTALLED_DUCKDB_SOURCE_VERSION} from './installed-duckdb-profile.mjs';
import {computePhysicalCapacity} from '../connectors/duckdb/node/physical-capacity.mjs';
import {loadDuckDBNativeRuntime} from '../connectors/duckdb/node/native-runtime.mjs';
import {assertInstalledSourceConstruction, retainInstalledSourceConstruction, closeInstalledSourceConstruction, readInstalledSourceAcquisitionContract} from './installed-host-services.mjs';
import {openCapturedDuckDBSource, prepareCapturedDuckDBSource, prepareRetainedCapturedDuckDBSource,
  capturedDuckDBConfiguration, capturedDuckDBPhysicalCapacity,
  capturedDuckDBPendingCapacity, capturedDuckDBRequirement} from
  './captured-duckdb-source.mjs';
export {INSTALLED_DUCKDB_SOURCE_VERSION, checkInstalledDuckDBSourceProfile,
  installDuckDBSourceProfile, loadInstalledDuckDBSource} from './installed-duckdb-profile.mjs';

import type {installDuckDBSourceProfile} from './installed-duckdb-profile.mjs';

type Profile = Awaited<ReturnType<typeof installDuckDBSourceProfile>>;
type CaptureInput = Parameters<typeof prepareCapturedDuckDBSource>[0];
type CaptureOpen = Parameters<typeof openCapturedDuckDBSource>[0];
type RetainedInput = Parameters<typeof prepareRetainedCapturedDuckDBSource>[0];
type CapturePreparation = Awaited<ReturnType<typeof prepareCapturedDuckDBSource>>;
type Occurrence = NonNullable<CaptureInput['occurrence']> & Readonly<{computeTask?: number}>;
type SourceAccess = CaptureInput['sourceAccess'];
type WholeAccess = SourceAccess & Required<Pick<SourceAccess, 'authorization'>>;
type Runtime = CaptureInput['moon'] & Readonly<{
  clientProgramDuckDBWholeSourcePageDepth(): number;
  clientProgramInstalledSourceReadRetire(read: unknown): unknown;
  clientProgramInstalledSourceReadCheckCurrent(read: unknown): unknown;
  clientProgramInstalledSourceReadCheckLedger(read: unknown, ledger: unknown): unknown;
  clientProgramInstalledManagedDuckDBWholeSourceRead(run: unknown, owner: unknown,
    identity: unknown, capacity: unknown): unknown;
  clientProgramWholeSourceFacts(acquisition: unknown): readonly unknown[] | undefined;
  clientProgramWholeSourceInputIdentity(owner: unknown, source: unknown): unknown;
  clientProgramRowSourceBeginWithPageLimits(run: unknown, maxBytes: number,
    maxNodes: number, maxDepth: number, maxPageRows: number, maxCaptureRows: number,
    referenceIssuer?: unknown): unknown;
  clientProgramDuckDBStaticSourceOrder?(capacity: unknown, schema: string, table: string,
    sqlBytes: number, work: number): unknown;
  clientProgramDuckDBWholeSourceSql(capacity: unknown, schema: string, table: string, maxBytes: number): unknown;
  clientProgramWholeSourceBorrowResponses(run: unknown, acquisition: unknown): unknown;
  clientProgramRowSourceBindResponseCleanup(borrow: unknown, cleanup: () => boolean): unknown;
  clientProgramDuckDBWholeSourceAcceptPage(run: unknown, acquisition: unknown, charge: unknown,
    fields: string, columns: string, rows: number): unknown;
  clientProgramPrepareDuckDBOrderedRead(prepared: unknown, run: unknown, capacity: unknown,
    schema: string, table: string, maxSqlBytes: number, wholeRows: number, wholeCells: bigint,
    usedBytes: bigint, maxRows: number, maxCells: bigint, maxBytes: bigint,
    headerBytes: bigint, widestRowBytes: bigint): unknown;
  clientProgramDuckDBOrderedStatement(read: unknown): string;
  clientProgramAcceptDuckDBOrderedPage(read: unknown, charge: unknown,
    fields: string, columns: string, rows: number): unknown;
  clientProgramFinishDuckDBOrderedRead(read: unknown, original: unknown): unknown;
  clientProgramDrainDuckDBOrderedRead(read: unknown, yieldTurn: () => Promise<void>): Promise<unknown>;
  clientProgramDuckDBWholeSourceBeginTransport(borrow: unknown): unknown;
  clientProgramRowSourceConsumeObservationCharge(run: unknown, charge: unknown): unknown;
  clientProgramDuckDBWholeSourceChargeResponse(run: unknown, bytes: bigint): unknown;
  clientProgramSelectedSourceInputRef(selection: unknown): string | undefined;
  clientProgramPrepareDuckDBWholeSourceCapacity(owner: unknown, selection: unknown, contracts: unknown, registration: string,
    maxRows: number, maxBytes: number, maxNodes: number, maxDepth: number, maxPageRows: number): unknown;
  clientProgramWholeSourceCapacityAcquisition(capacity: unknown): unknown;
  clientProgramDuckDBWholeSourceConnector(capacity: unknown): string;
  clientProgramQueryRequirementSourceRef(requirement: unknown): string;
  clientProgramPrepareDuckDBCaptureCapacity: NonNullable<CaptureInput['moon']['clientProgramPrepareDuckDBCaptureCapacity']>;
  clientProgramInstalledPendingDuckDBCaptureCapacity(pending: unknown): unknown;
  clientProgramInstalledDuckDBCaptureCapacity(configuration: unknown): unknown;
  clientProgramInstalledEffectManagedDuckDBCapture?(run: unknown, owner: unknown, identity: unknown, task: number): unknown;
  clientProgramInstalledManagedDuckDBCapture?(run: unknown, owner: unknown, identity: unknown, task: number): unknown;
}>;
type Catalog = Readonly<{connector_id: string; source_views: readonly Readonly<{contract_cid: string}>[]}>;
type SourceEnvironment = Readonly<{wire: string; body?: Readonly<{connector_catalogs: readonly Catalog[]}>}>;
type InstallOptions = Readonly<{
  root: string; principalId: string;
  installation?: Readonly<{registration?: string; revision?: string}>;
}> & (Readonly<{sourceInitialization?: undefined; environment?: SourceEnvironment}> |
  Readonly<{sourceInitialization: object; environment: SourceEnvironment}>);
type Binding = Readonly<{
  connectorId: string | undefined;
  connectorRegistration: string | undefined;
  connectorRevision: string | undefined;
  bindingCid: string;
}>;
type ReadTuple = CapturePreparation['readTuple'];
type WholePreparation = Readonly<{
  checkedSource: Readonly<{
    sourceInput: readonly unknown[]; sourceRef: unknown; sourceContractCid: unknown;
    carrierSchemaContractCid: unknown; sourceDataPolicyCid: unknown;
    dataClassification: unknown; sourceViewContractCid: unknown;
  }>;
  occurrence: Occurrence; physicalBinding: CapturePreparation['physicalBinding']; readTuple: ReadTuple;
}>;
type Prepared = CapturePreparation | WholePreparation;
type OriginalIdentity = Readonly<{
  checkedOwner?: unknown; requestIdentity?: unknown; managedRun?: unknown; occurrence?: Occurrence;
}>;
type RetainedRead = OriginalIdentity & Readonly<{
  wholeInput?: false; physicalBinding: Prepared['physicalBinding'];
  binding: Binding; captureCapacity: unknown; retainedOnly: boolean;
}>;
type RowSession = ReturnType<typeof startInstalledRowRun>;
type WholeReadState = {
  read: unknown; source: unknown; acquisition: unknown; capacity: unknown; retired: boolean;
  checkedOwner: unknown; requestIdentity: unknown; managedRun: unknown; occurrence: Occurrence;
  sourceAccess: WholeAccess; session?: RowSession;
};
type WholeRead = WholeReadState & Readonly<{
  wholeInput: true; retainedOnly: false;
  physicalBinding: WholePreparation['physicalBinding']; binding: Binding;
}>;
type WholeLimits = Readonly<{
  maxRows: number; maxBytes: number; maxPageRows: number; maxPageNodes: number; maxPageDepth: number;
}>;
type WholeCapacity = Readonly<{
  capacity: unknown; wholeInput: true; transferBytes: bigint; executionBytes: bigint;
}>;
type PreparationInput = Pick<CaptureInput, 'preparedEffect' | 'registry' | 'values' | 'fragment' | 'ordered' |
  'requireImmediateReadAuthorization' | 'queryTimePreparation' | 'requestIdentity'> & Readonly<{
  preparedProgram?: object; sourceAccess: WholeAccess | undefined; occurrence: Occurrence;
  managedRun?: unknown; preparedSource?: WholePreparation;
}>;
type OpenInput = Pick<CaptureOpen, 'preparedProgram' | 'preparedEffect' | 'registry' | 'values' |
  'fragment' | 'ordered' | 'signal' | 'reportAcquisitionFailure' | 'occurrence' | 'ledger' |
  'retainedRelationOutput'> & Readonly<{sourceAccess: SourceAccess; preparedSource?: Prepared}>;
type CleanupHandle = Readonly<{retry(): unknown; status(): Readonly<{pending: boolean}>}>;

const cidPattern = /^sha256:[0-9a-f]{64}$/u;

// The known builtin constructor, selected only by the bound Host factory.
// Its Query/native-acquisition behavior remains the original implementation.
export async function createInstalledDuckDBSource(profile: Profile, moon: Runtime,
  {root, principalId, sourceInitialization, environment, installation}: InstallOptions) {
  if (sourceInitialization !== undefined) {
    assertInstalledSourceConstruction(sourceInitialization, undefined, undefined, environment);
    if (profile.environmentWire !== environment.wire) throw new TypeError('ForeignInstalledSourceConstruction');
  }
  const authorization = profile.sourceAccess.authorization;
  const closeAuthorization = Object.getOwnPropertyDescriptor(authorization, 'close')?.value;
  if (typeof closeAuthorization !== 'function') throw new TypeError('InstalledSourceAuthorizationCleanupMissing');
  let closing = false, closed = false;
  const current = () => {if (closing) throw new TypeError('InstalledSourceReaderNotCurrent');};
  await loadDuckDBNativeRuntime();
  const capacityContracts = Object.freeze(await Promise.all([
    'actql-query-acquisition.json', 'actql-query-process-evidence.json',
    'actql-query-two-receipt.json',
  ].map(name => {
    const path = new URL('../../spec/contracts/' + name, import.meta.url);
    return sourceInitialization === undefined ? readFile(path, 'utf8')
      : readInstalledSourceAcquisitionContract(sourceInitialization, path) as Promise<string>;
  }))) as NonNullable<CaptureInput['originalContracts']>;
  if (sourceInitialization !== undefined) assertInstalledSourceConstruction(sourceInitialization, undefined, undefined, environment);
  const common = {moon, database: profile.database, schema: profile.schema,
    table: profile.table, acquisitionPlanning: profile.acquisitionPlanning};
  const catalogs: readonly Catalog[] = (environment?.body ?? JSON.parse(profile.environmentWire)).connector_catalogs;
  const catalogIds = catalogs.map(catalog => catalog.connector_id);
  const physicalBinding = duckDBPhysicalTarget(profile);
  const bindingCid = contentCid({version: 'actql-installed-duckdb-source-binding/0.1',
    root, principalId, physicalBinding, sourceRef: profile.sourceRef});
  const preparations = new WeakMap<object, RetainedRead | WholeRead>();
  const retainPrepared = <Value extends Prepared,>(prepared: Value, captureCapacity: unknown, retainedOnly = false,
    original: OriginalIdentity | undefined = preparations.get(prepared)) => {
    const matches = catalogs.filter(value => value.source_views.some(view =>
      view.contract_cid === prepared.checkedSource.sourceViewContractCid));
    const catalog = matches.length === 1 ? matches[0] : undefined;
    const binding = Object.freeze({connectorId: catalog?.connector_id,
      connectorRegistration: installation?.registration,
      connectorRevision: installation?.revision, bindingCid});
    if (sourceInitialization !== undefined && !validInstallationBinding(binding)) {
      throw new TypeError('InstalledSourcePreparationMismatch');
    }
    preparations.set(prepared, Object.freeze({physicalBinding: prepared.physicalBinding, binding,
      captureCapacity, retainedOnly, checkedOwner: original?.checkedOwner,
      requestIdentity: original?.requestIdentity, managedRun: original?.managedRun,
      occurrence: original?.occurrence}));
    return prepared;
  };
  const wholeCapacities = new WeakMap<object, WholeCapacity>(), wholeReads = new Set<WholeReadState>();
  let wholePhysical: ReturnType<typeof computePhysicalCapacity>, wholeLimits: WholeLimits | undefined;
  const prepareWholeLimits = () => {
    if (wholeLimits !== undefined) return wholeLimits;
    const bounds = profile.wholeSourceTransportLimits;
    wholePhysical = computePhysicalCapacity(bounds, moon);
    const maxPageDepth = moon.clientProgramDuckDBWholeSourcePageDepth();
    // Column frames are one array of column arrays with at most one scalar
    // per row. The field header's five nodes per column also fit this shape.
    const maxPageNodes = 1 + bounds.maxColumns * (1 + bounds.maxChunkRows);
    if (!Number.isSafeInteger(maxPageNodes) || maxPageNodes > 2147483647 ||
        !Number.isSafeInteger(maxPageDepth) || maxPageDepth < 1) {
      throw new TypeError('InstalledSourceCapacityUnavailable');
    }
    wholeLimits = Object.freeze({maxRows: bounds.maxRows,
      maxBytes: bounds.maxSingleRowBytes, maxPageRows: bounds.maxChunkRows,
      maxPageNodes, maxPageDepth});
    return wholeLimits;
  };
  const authorizeWhole = async (access: WholeAccess, signal?: AbortSignal) => {
    current(); signal?.throwIfAborted();
    const decision = await access.authorization.authorize('acquisition', {
      connection: access.connection ?? 'local-database', resource: access.resource ?? profile.database,
      operation: 'read'}, {subjectCid: access.subjectCid, signal});
    current(); signal?.throwIfAborted();
    return decision;
  };
  const retireWhole = (original: WholeReadState) => {
    if (original.retired) return;
    if (original.session !== undefined) original.session.close();
    else checked(moon.clientProgramInstalledSourceReadRetire(original.read));
    original.retired = true; wholeReads.delete(original);
  };
  const prepareWhole = async (facts: PreparationInput & Readonly<{preparedProgram: object}>) => {
    const {preparedProgram, requestIdentity, managedRun, occurrence, sourceAccess = profile.sourceAccess} = facts;
    const selected = wholeCapacities.get(preparedProgram);
    if (selected === undefined || occurrence.stage !== 0 || occurrence.input !== 0 || occurrence.task !== 0 ||
        facts.preparedEffect !== undefined || sourceAccess.sourceRef !== profile.sourceRef) {
      throw new TypeError('InstalledSourcePreparationMismatch');
    }
    if (facts.preparedSource !== undefined) {
      const original = preparations.get(facts.preparedSource);
      if (!original?.wholeInput || original.retired || original.session !== undefined ||
          original.checkedOwner !== preparedProgram || original.requestIdentity !== requestIdentity ||
          original.managedRun !== managedRun || original.capacity !== selected.capacity ||
          original.occurrence.stage !== occurrence.stage || original.occurrence.input !== occurrence.input ||
          original.occurrence.task !== occurrence.task ||
          (sourceAccess.connection ?? 'local-database') !== facts.preparedSource.readTuple.connection ||
          (sourceAccess.resource ?? profile.database) !== facts.preparedSource.readTuple.resource) {
        throw new TypeError('InstalledSourcePreparationMismatch');
      }
      checked(moon.clientProgramInstalledSourceReadCheckCurrent(original.read));
      const decision = await authorizeWhole(sourceAccess);
      if (decision.action !== 'dispatch') throw new ExecutionAuthorizationError(decision);
      checked(moon.clientProgramInstalledSourceReadCheckCurrent(original.read));
      original.sourceAccess = sourceAccess;
      return facts.preparedSource;
    }
    const tuple = checked(moon.clientProgramInstalledManagedDuckDBWholeSourceRead(
      managedRun, preparedProgram, requestIdentity, selected.capacity));
    const original: WholeReadState = {read: runtimeField(tuple, 0), source: runtimeField(tuple, 1),
      acquisition: runtimeField(tuple, 2), capacity: runtimeField(tuple, 3), retired: false,
      checkedOwner: preparedProgram, requestIdentity, managedRun, sourceAccess, occurrence: Object.freeze({...occurrence})};
    wholeReads.add(original);
    try {
      const data = moon.clientProgramWholeSourceFacts(original.acquisition);
      const identity = moon.clientProgramWholeSourceInputIdentity(preparedProgram, original.source);
      if (!Array.isArray(data) || data.length !== 6 || data[0] !== profile.sourceRef ||
          !Array.isArray(identity) || identity.length !== 2 ||
          typeof identity[0] !== 'string' || !cidPattern.test(identity[0]) ||
          typeof identity[1] !== 'string' || !cidPattern.test(identity[1])) {
        throw new TypeError('InstalledSourcePreparationMismatch');
      }
      const [sourceRef, sourceContractCid, carrierSchemaContractCid,
        sourceDataPolicyCid, dataClassification, sourceViewContractCid] = data;
      const prepared = Object.freeze({checkedSource: Object.freeze({
        sourceInput: Object.freeze([...identity]), sourceRef, sourceContractCid,
        carrierSchemaContractCid, sourceDataPolicyCid, dataClassification, sourceViewContractCid}),
      occurrence: original.occurrence, physicalBinding,
      readTuple: Object.freeze({connection: sourceAccess.connection ?? 'local-database',
        resource: sourceAccess.resource ?? profile.database, operation: 'read'})});
      retainPrepared(prepared, original.capacity, false, original);
      Object.assign(original, preparations.get(prepared), {wholeInput: true, prepared});
      preparations.set(prepared, original as WholeRead);
      const decision = await authorizeWhole(sourceAccess);
      if (decision.action === 'deny' || facts.requireImmediateReadAuthorization && decision.action === 'unsupported') {
        throw new ExecutionAuthorizationError(decision);
      }
      checked(moon.clientProgramInstalledSourceReadCheckCurrent(original.read));
      return prepared;
    } catch (cause) {
      try {retireWhole(original);} catch { /* Same original remains with this Source owner. */ }
      throw cause;
    }
  };
  const openWhole = async (options: OpenInput & Readonly<{captureOnly?: boolean}>) => {
    const original = preparations.get(options.preparedSource as object);
    const occurrence = options.occurrence ?? original?.occurrence;
    if (original === undefined || !original.wholeInput || original.retired || original.session !== undefined ||
        original.checkedOwner !== options.preparedProgram || original.sourceAccess !== (options.sourceAccess ?? profile.sourceAccess) ||
        original.occurrence.stage !== occurrence!.stage || original.occurrence.input !== occurrence!.input ||
        original.occurrence.task !== occurrence!.task || options.ledger === undefined) {
      throw new TypeError('InstalledSourcePreparationMismatch');
    }
    const verifyRead = async () => {
      const decision = await authorizeWhole(original.sourceAccess, options.signal);
      if (decision.action !== 'dispatch') throw new ExecutionAuthorizationError(decision);
      checked(moon.clientProgramInstalledSourceReadCheckCurrent(original.read));
    };
    let native, grant, rowSession: RowSession | undefined, charge: unknown;
    let nativeStarted = false, nativeStopped = false;
    const state: Parameters<RowSession['closeAfterFailure']>[0] = {closeFailed: false};
    try {
      await verifyRead();
      checked(moon.clientProgramInstalledSourceReadCheckLedger(original.read, options.ledger));
      rowSession = startInstalledRowRun({moon: moon as Parameters<typeof startInstalledRowRun>[0]['moon'], acquisition: original.acquisition, nonce: `duckdb-whole-${randomUUID()}`,
        ledger: options.ledger, originalRead: original.read, wholeInput: true,
        capacity: {transferBytes: wholePhysical.transferBytes, executionBytes: wholePhysical.executionBytes}});
      original.session = rowSession;
      current(); options.signal?.throwIfAborted();
      const run = rowSession.run;
      checked(moon.clientProgramRowSourceBeginWithPageLimits(run, wholeLimits!.maxBytes, wholeLimits!.maxPageNodes, wholeLimits!.maxPageDepth,
        wholeLimits!.maxPageRows, wholeLimits!.maxRows));
      const sql = checked(moon.clientProgramDuckDBWholeSourceSql(original.capacity, profile.schema, profile.table,
        profile.transportLimits.maxSqlBytes)) as string;
      native = await loadDuckDBNativeRuntime();
      grant = await native.session.authorizeLocalDatabase(profile.database, original.sourceAccess);
      current(); options.signal?.throwIfAborted();
      const borrow = checked(moon.clientProgramWholeSourceBorrowResponses(run, original.acquisition));
      checked(moon.clientProgramRowSourceBindResponseCleanup(borrow, () => !nativeStarted || nativeStopped));
      const transport = profile.wholeSourceTransportLimits;
      const {value: orderedRead} = await native.session.withSourceDatabase(grant, transport, async session => {
        type AcceptPage = (charge: unknown, fields: string, columns: string, rows: number) => unknown;
        const readCommand = (statement: string, accept: AcceptPage) => {
          const acceptFrame: Parameters<typeof session.command>[2] = async frame => {
            await verifyRead();
            if (charge === undefined) throw new TypeError('InstalledSourcePageChargeUnavailable');
            checked(accept(charge, JSON.stringify(frame.fields.map(({name, type}) => [name, type.id,
              type.precision === undefined ? null : String(type.precision),
              type.scale === undefined ? null : String(type.scale)])),
            JSON.stringify(frame.columns), frame.rowCount));
            charge = undefined;
            await verifyRead();
          };
          return session.command(statement, [], acceptFrame, false, 'ordinary',
            fields => acceptFrame({fields, columns: fields.map(() => []), rowCount: 0}));
        };
        await readCommand(sql, (ticket, fields, columns, rows) =>
          moon.clientProgramDuckDBWholeSourceAcceptPage(run, original.acquisition, ticket, fields, columns, rows));
        // Keep this transport open for an admitted sibling statement. MoonBit
        // selects the checked shape and owns the allowance and retained output.
        const usage = session.usage();
        const framing = session.lastReadFraming();
        const orderedRead = checked(moon.clientProgramPrepareDuckDBOrderedRead(
          options.preparedProgram, run, original.capacity, profile.schema, profile.table, transport.maxSqlBytes,
          usage.rows, BigInt(usage.cells), BigInt(usage.transportBytes),
          transport.maxRows, BigInt(transport.maxCells!), BigInt(transport.maxTransportBytes!),
          BigInt(framing.headerBytes), BigInt(framing.widestRowBytes)));
        if (orderedRead !== undefined) {
          await verifyRead();
          await readCommand(moon.clientProgramDuckDBOrderedStatement(orderedRead),
            (ticket, fields, columns, rows) =>
              moon.clientProgramAcceptDuckDBOrderedPage(orderedRead, ticket, fields, columns, rows));
        }
        return orderedRead;
      }, options.signal, {
        started() { checked(moon.clientProgramDuckDBWholeSourceBeginTransport(borrow)); nativeStarted = true; },
        chargeTransfer(bytes) {
          if (charge !== undefined) checked(moon.clientProgramRowSourceConsumeObservationCharge(run, charge));
          charge = checked(moon.clientProgramDuckDBWholeSourceChargeResponse(run, BigInt(bytes)));
        },
        settled(confirmed) {nativeStopped = confirmed === true; if (nativeStopped) rowSession!.confirmTransportStopped();},
      });
      if (charge !== undefined) {checked(moon.clientProgramRowSourceConsumeObservationCharge(run, charge));charge=undefined;}
      await verifyRead();
      const completed = await rowSession.complete({owner: {checkedOwner: original.checkedOwner,
        occurrence: original.occurrence, effectful: false, wholeInput: true,
        providerCaptureCapacity: original.capacity}, prepared: options.preparedSource!,
      registry: options.registry, values: options.values, fragment: options.fragment, ordered: options.ordered,
      retainedRelationOutput: options.retainedRelationOutput ?? false, signal: options.signal,
      currentRead: verifyRead, captureOnly: options.captureOnly ?? false});
      // The original dispatch caller immediately retains this same capture.
      // Keep only unreturned/pending children in the Source's fallback bag.
      if (orderedRead !== undefined) checked(
        moon.clientProgramFinishDuckDBOrderedRead(orderedRead, completed.capture.originalWholeInput?.()));
      wholeReads.delete(original);
      if (orderedRead === undefined) return completed;
      return Object.freeze({...completed, async close() {
        checked(await moon.clientProgramDrainDuckDBOrderedRead(orderedRead, yieldEventLoop));
        return completed.close();
      }});
    } catch (cause) {
      const handle = (cause as {cleanupHandle?: CleanupHandle} | null | undefined)?.cleanupHandle;
      const recovery = handle === undefined ? undefined : Object.freeze({
        async cleanup() {await handle.retry();return !handle.status().pending;},
        cleanupPending: () => handle.status().pending,
      });
      if (rowSession !== undefined) rowSession.closeAfterFailure(state, recovery);
      if (state.closeFailed) {
        const failure = new AcquisitionOpenError(cause, 'unknown', state.recovery);
        options.reportAcquisitionFailure?.(failure); throw failure;
      }
      const failure = acquisitionFailure(cause, nativeStarted ? 'stopped' : 'not_started');
      options.reportAcquisitionFailure?.(failure); throw failure;
    }
  };
  function wholeSourceCapacity({preparedProgram, sourceSelection, installedContracts}: Readonly<{
    preparedProgram: object; sourceSelection: unknown; installedContracts: unknown}>) {
    current();
    const declared = installedConnectors.find(entry => entry.source?.profileVersion === INSTALLED_DUCKDB_SOURCE_VERSION);
    const registration = installation?.registration;
    if (registration === undefined || registration !== declared?.registration || installation?.revision !== declared.revision) {
      throw new TypeError('InstalledSourceRegistrationMismatch');
    }
    prepareWholeLimits();
    if (moon.clientProgramSelectedSourceInputRef(sourceSelection) !== profile.sourceRef) throw new TypeError('InstalledSourceProgramMismatch');
    const capacity = checked(moon.clientProgramPrepareDuckDBWholeSourceCapacity(preparedProgram,
      sourceSelection, installedContracts, registration, wholeLimits!.maxRows, wholeLimits!.maxBytes, wholeLimits!.maxPageNodes, wholeLimits!.maxPageDepth, wholeLimits!.maxPageRows));
    const facts = moon.clientProgramWholeSourceFacts(moon.clientProgramWholeSourceCapacityAcquisition(capacity));
    const declaredCatalogs = catalogs.filter(catalog => catalog.source_views.some(view => view.contract_cid === facts?.[5]));
    if (!Array.isArray(facts) || facts[0] !== profile.sourceRef || declaredCatalogs.length !== 1 ||
        declaredCatalogs[0].connector_id !== moon.clientProgramDuckDBWholeSourceConnector(capacity)) {
      throw new TypeError('InstalledSourcePreparationMismatch');
    }
    return capacity;
  }
  const adapter = Object.freeze({
    realizationKey: 'duckdb-acquired',
    connectorRegistration: installation?.registration,
    connectorRevision: installation?.revision,
    supportsRetainedRelationOutput: true,
    environmentWire: profile.environmentWire,
    ...(sourceInitialization === undefined ? {} : {environmentOriginal: environment}),
    connectorBindings: Object.freeze(catalogIds.map(connectorId =>
      Object.freeze({connectorId, bindingCid}))),
    ordinaryRecoveryBinding(prepared: Prepared, expected?: OriginalIdentity) {
      current();
      const original = preparations.get(prepared);
      if (original === undefined || prepared.physicalBinding !== original.physicalBinding ||
          prepared.checkedSource.sourceRef !== profile.sourceRef ||
          expected !== undefined && (original.checkedOwner !== expected.checkedOwner ||
            original.requestIdentity !== expected.requestIdentity ||
            (['stage', 'input', 'task', 'computeTask'] as const).some(name =>
              original.occurrence?.[name] !== expected.occurrence?.[name]))) {
        throw new TypeError('InstalledSourcePreparationMismatch');
      }
      return original.binding;
    },
    readAuthorization: profile.readAuthorization,
    sourceAccess: profile.sourceAccess,
    admitsSource: (sourceRef: unknown) => !closing && sourceRef === profile.sourceRef,
    managedEffectPlanSelection() {
      current();
      // Inert inputs to the SAME Plan's native capture constructor. The Plan
      // prepares its Query once; this neither selects an acquisition nor
      // replaces the original Account gate with a row-backed declaration.
      const physical = computePhysicalCapacity(profile.transportLimits, moon);
      return Object.freeze({nativeSource: Object.freeze({sourceRef: profile.sourceRef,
        schema: profile.schema, table: profile.table, contracts: capacityContracts}),
      transferBytes: physical.transferBytes, executionBytes: physical.executionBytes});
    },
    managedWholeSourceCapacity(facts: Parameters<typeof wholeSourceCapacity>[0]) {
      const capacity = wholeSourceCapacity(facts);
      const selected: WholeCapacity = Object.freeze({capacity, wholeInput: true,
        transferBytes: wholePhysical.transferBytes, executionBytes: wholePhysical.executionBytes});
      wholeCapacities.set(facts.preparedProgram, selected);
      return selected;
    },
    staticSourcePushdown(preparedProgram: object, sourceSelection: unknown, installedContracts: unknown, work: number) {
      const assess = moon.clientProgramDuckDBStaticSourceOrder;
      if (assess === undefined) return undefined;
      const capacity = wholeSourceCapacity({preparedProgram, sourceSelection, installedContracts});
      return assess(capacity, profile.schema, profile.table,
        profile.wholeSourceTransportLimits.maxSqlBytes, work);
    },
    retirePreparedSource(prepared: object) {
      const original = preparations.get(prepared);
      if (original?.wholeInput) retireWhole(original);
    },
    managedCaptureCapacity(requirement: unknown) {
      current();
      if (moon.clientProgramQueryRequirementSourceRef(requirement) !== profile.sourceRef) {
        throw new TypeError('InstalledSourceProgramMismatch');
      }
      const pending = checked(moon.clientProgramPrepareDuckDBCaptureCapacity(
        requirement, profile.schema, profile.table, ...capacityContracts));
      const capacity = moon.clientProgramInstalledPendingDuckDBCaptureCapacity(pending);
      if (capacity === undefined) throw new TypeError('InstalledSourceCapacityUnavailable');
      const physical = computePhysicalCapacity(profile.transportLimits, moon);
      return Object.freeze({capacity, transferBytes: physical.transferBytes,
        executionBytes: physical.executionBytes});
    },
    retainedCapture(prepared: object) {
      current();
      const original = preparations.get(prepared);
      if (original === undefined || original.retainedOnly) throw new TypeError('InstalledSourcePreparationMismatch');
      if (original.wholeInput) return Object.freeze({inputKind: 'whole-input', wholeInput: true, capacity: original.capacity});
      return Object.freeze({requirement: capturedDuckDBRequirement(prepared),
        capacity: original.captureCapacity ?? moon.clientProgramInstalledPendingDuckDBCaptureCapacity(
          capturedDuckDBPendingCapacity(prepared))});
    },
    ledgerCapacity(prepared: object) {
      current();
      const original = preparations.get(prepared);
      if (original?.wholeInput) return Object.freeze({capacity: original.capacity, wholeInput: true,
        transferBytes: wholePhysical.transferBytes, executionBytes: wholePhysical.executionBytes});
      const queryPhysical = capturedDuckDBPhysicalCapacity(prepared);
      if (original === undefined) throw new TypeError('InstalledSourcePreparationMismatch');
      const capacity = original.captureCapacity ?? moon.clientProgramInstalledDuckDBCaptureCapacity(
        capturedDuckDBConfiguration(prepared));
      if (capacity === undefined) {
        throw new TypeError('InstalledSourceCapacityUnavailable');
      }
      return Object.freeze({
        capacity,
        transferBytes: queryPhysical.transferBytes,
        executionBytes: queryPhysical.executionBytes,
      });
    },
    prepareRetained({preparedProgram, requestIdentity, occurrence, registry, values, fragment, ordered,
      sourceAccess = profile.sourceAccess}: Omit<RetainedInput, keyof typeof common | 'transportLimits' | 'sourceAccess'> &
      Readonly<{sourceAccess?: SourceAccess}>) {
      current();
      const prepared = prepareRetainedCapturedDuckDBSource({...common,
        preparedProgram, requestIdentity, occurrence, registry, values, fragment, ordered, sourceAccess,
        transportLimits: profile.transportLimits});
      current();
      return retainPrepared(prepared, undefined, true,
        {checkedOwner: preparedProgram, requestIdentity, occurrence: prepared.occurrence});
    },
    prepareRetainedCapture(facts: Parameters<typeof adapter.prepareRetained>[0]) {
      // This checked metadata constructor opens no database or Source reader.
      // The original recovery Request funds it before restoring its exact
      // saved capture against the same Ledger and current Source binding.
      const prepared = adapter.prepareRetained(facts);
      const original = adapter.managedCaptureCapacity(capturedDuckDBRequirement(prepared));
      current();
      return retainPrepared(prepared, original.capacity);
    },
    prepare: async ({preparedProgram, preparedEffect, registry, values, fragment, ordered,
      sourceAccess, occurrence, requireImmediateReadAuthorization,
      queryTimePreparation, requestIdentity, managedRun, preparedSource}: PreparationInput) => {
      current();
      if (managedRun !== undefined && preparedProgram !== undefined && wholeCapacities.has(preparedProgram)) {
        return prepareWhole({preparedProgram, preparedEffect, registry, values, fragment, ordered,
          sourceAccess, occurrence, requireImmediateReadAuthorization, queryTimePreparation, requestIdentity, managedRun, preparedSource});
      }
      let originalCapture;
      if (managedRun !== undefined) {
        const effectful = preparedEffect !== undefined;
        const readOriginal = effectful ? moon.clientProgramInstalledEffectManagedDuckDBCapture
          : moon.clientProgramInstalledManagedDuckDBCapture;
        if (typeof readOriginal !== 'function' || effectful && preparedProgram !== undefined) {
          throw new TypeError('InstalledSourcePreparationMismatch');
        }
        const original = checked(Reflect.apply(readOriginal, moon,
          [managedRun, effectful ? preparedEffect : preparedProgram, requestIdentity, occurrence.task]));
        current();
        originalCapture = Object.freeze({requirement: runtimeField(original, 0),
          capacity: runtimeField(original, 1)});
      }
      const prepared = await prepareCapturedDuckDBSource({...common,
      preparedProgram, preparedEffect, registry, values, fragment, ordered,
      queryTimePreparation, requestIdentity, originalCapture, originalContracts: capacityContracts,
      sourceAccess: sourceAccess!, occurrence, requireImmediateReadAuthorization, transportLimits: profile.transportLimits});
      current();
      retainPrepared(prepared, originalCapture?.capacity, false,
        {checkedOwner: preparedEffect ?? preparedProgram, requestIdentity, managedRun,
          occurrence: prepared.occurrence});
      return prepared;
    },
    open: ({preparedProgram, preparedEffect, registry, values, fragment, ordered,
      sourceAccess, signal, preparedSource, reportAcquisitionFailure, occurrence, ledger,
      retainedRelationOutput}: OpenInput) => {
      current();
      if (preparations.get(preparedSource as object)?.wholeInput) return openWhole({preparedProgram, preparedEffect,
        registry, values, fragment, ordered, sourceAccess, signal, preparedSource, reportAcquisitionFailure,
        occurrence, ledger, retainedRelationOutput});
      return openCapturedDuckDBSource({
      ...common, preparedProgram, preparedEffect, registry, values, fragment, ordered,
      sourceAccess, transportLimits: profile.transportLimits, signal,
      preparedSource: preparedSource as CapturePreparation | undefined, reportAcquisitionFailure, occurrence, ledger,
      retainedRelationOutput});
    },
    openCapture(options: OpenInput) {
      // The existing native opener already omits its standalone Host when
      // borrowing this Ledger. Capture-only must never select a fresh Ledger.
      if (options.ledger === undefined) throw new TypeError('InstalledSourceCaptureLedgerUnavailable');
      return adapter.open(options);
    },
    close() {
      if (closed) return;
      closing = true;
      for (const original of wholeReads) retireWhole(original);
      if (Reflect.apply(closeAuthorization, authorization, []) !== true) {
        throw new TypeError('InstalledSourceAuthorizationCleanupPending');
      }
      if (sourceInitialization !== undefined) closeInstalledSourceConstruction(sourceInitialization, adapter);
      closed = true;
    },
  });
  if (sourceInitialization !== undefined) {
    retainInstalledSourceConstruction(sourceInitialization, adapter, undefined, undefined, environment);
  }
  return adapter;
}
