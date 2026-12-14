import type {NodeSqliteRecordLoan} from '../host-common/sqlite-transaction.mjs';
import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import type {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import type {NodeValuesInstalledPolicy} from './client-values-journal-adoption.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type Store = Pick<ReturnType<typeof bindLocalSqliteStore>, 'readStamped'>;
type ReadRows = Parameters<Parameters<Store['readStamped']>[0]>[0];
type Reference = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type FundDecode = (stage: string, sourceBytes: number, retainedLow: number, retainedHigh: number,
  nodes: number, depth: number) => boolean;
type Funding = Readonly<{
  body(bytes: bigint): boolean;
  submission: FundDecode;
  run: FundDecode;
  construction(growth: bigint): boolean;
  nested(bytes: number, nodes: number, depth: number): boolean;
}>;
declare const readSelection: unique symbol;
export type SavedReadSelection = Readonly<{[readSelection]: true}>;
declare const publicationRead: unique symbol;
export type PublicationRead = Readonly<{[publicationRead]: true}>;

type ReadOriginal = (namespace: string, scope: string, definition: string, policy: object,
    read: PublicationRead, fundSubmission: FundDecode, fundRun: FundDecode, fundTaskMaterials: (bytes: bigint) => boolean,
    fundNested: Funding['nested'], current: () => boolean, observeRunRows?: (returned: number) => void) => unknown;
export type JournalPointRuntime = Readonly<{
  clientNewNodeJournalPointSelection(): SavedReadSelection;
  clientBindNodePublicationRead(loan: NodeSqliteRecordLoan, fund: Funding['body'],
    selection: SavedReadSelection | undefined): PublicationRead;
  clientNodeJournalPointsMatch(loan: NodeSqliteRecordLoan, selection: SavedReadSelection): boolean;
}>;
type Runtime = Readonly<{
  clientReadJournalSavedRunOriginal: ReadOriginal;
  clientNodeSavedRunReadError(issue: unknown): unknown;
  clientProjectNodeSavedRunAttachment(result: unknown): unknown;
  clientProjectJournalSavedRunExplanation(result: unknown, records: PublicationRead, context: boolean,
    maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientNodeSavedRunLookupUnknown(cause: unknown): unknown;
  clientJournalSavedRunSupported(saved: object): boolean;
}> & JournalPointRuntime;

function readOriginal(runtime: Runtime, ref: Reference, rows: ReadRows,
  current: () => boolean, fund: Funding, installedPolicy: NodeValuesInstalledPolicy, evidence?: SavedReadSelection,
  observeRunRows?: (returned: number) => void) {
  let taskMaterialsPeak = 0n;
  return runtime.clientReadJournalSavedRunOriginal(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid,
    installedPolicy.original, runtime.clientBindNodePublicationRead(rows.recordLoan(), fund.body, evidence),
    fund.submission, fund.run, peak => {
    // Common quotes include the work and material already live in this Read.
    // The workspace adds each charge, so reserve its growth.
    if (peak <= taskMaterialsPeak) return true;
      if (!fund.construction(peak - taskMaterialsPeak)) return false;
      taskMaterialsPeak = peak;
      return true;
    }, fund.nested, () => {
      rows.matchExact([]);
      return current() === true;
    }, observeRunRows);
}

function journalRuntime(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadJournalSavedRunOriginal !== 'function' ||
      typeof runtime.clientJournalSavedRunSupported !== 'function') {
    throw new TypeError('ClientJournalSavedOriginalUnavailable');
  }
  return runtime;
}

export function bindJournalSavedRunRead(moon: unknown, failure?: Runtime['clientNodeSavedRunReadError']) {
  const runtime = journalRuntime(moon);
  const explainFailure = failure ?? runtime.clientNodeSavedRunReadError;
  return (ref: Reference, rows: ReadRows, current: () => boolean, fund: Funding,
    installedPolicy: NodeValuesInstalledPolicy, evidence?: SavedReadSelection,
    observeRunRows?: (returned: number) => void) => {
    const read = readOriginal(runtime, ref, rows, current, fund, installedPolicy, evidence, observeRunRows);
    if (runtimeIsError(read)) throw explainFailure(runtimeField(read, 0));
    const answer = checked(read);
    const original = runtimeField(answer, 0) as object;
    return Object.freeze({original, snapshot: runtimeField(answer, 1) as object,
      supported: runtime.clientJournalSavedRunSupported(original)});
  };
}

export function bindJournalSavedRunExplanation(moon: unknown) {
  const runtime = journalRuntime(moon);
  return (ref: Reference, rows: ReadRows, current: () => boolean, fund: Funding,
      policy: NodeValuesInstalledPolicy, evidence: SavedReadSelection, context: boolean,
      maxBytes: number, maxNodes: number, maxDepth: number) => {
    const saved = readOriginal(runtime, ref, rows, current, fund, policy, evidence);
    const records = runtime.clientBindNodePublicationRead(rows.recordLoan(), fund.body, evidence);
    const projected = runtimeUnboxedReferenceOption(checked(runtime.clientProjectJournalSavedRunExplanation(
      saved, records, context, maxBytes, maxNodes, maxDepth)));
    if (projected === undefined) return undefined;
    const plan = runtimeUnboxedReferenceOption(runtimeField(projected, 3));
    const attempts = runtimeUnboxedReferenceOption(runtimeField(projected, 4));
    return Object.freeze({
      definitionWire: runtimeField(projected, 0) as string,
      programDefinitionCid: runtimeField(projected, 1) as string,
      parameterValuesCid: runtimeField(projected, 2) as string,
      ...(attempts === undefined ? {} : {
        executionDecisions: runtimeField(attempts, 0) as object,
        executionAttemptsWire: runtimeField(attempts, 1) as string,
      }),
      ...(plan === undefined ? {} : {
        compiledPlanWire: runtimeField(plan, 0) as string,
        planViewWire: runtimeField(plan, 1) as string,
        factsWire: runtimeField(plan, 2) as string,
        contextWire: runtimeUnboxedReferenceOption(runtimeField(plan, 3)) as string | undefined,
        invocationTemplateWire: runtimeUnboxedReferenceOption(runtimeField(plan, 4)) as string | undefined,
      }),
    });
  };
}

export function installJournalSavedRunAttach(moon: unknown,
  journal: Pick<NodeValuesJournal, 'store' | 'withPublisherInstallation'>) {
  const runtime = journalRuntime(moon);
  return (ref: Reference, current: () => boolean, fund: Funding) => {
    let refused: {cause: unknown} | undefined;
    try {
      return journal.withPublisherInstallation(moon, (_, policy) => {
        if (policy === undefined) throw new TypeError('ClientJournalSavedOriginalUnavailable');
        return journal.store.readStamped(rows => {
          const attachment = runtime.clientProjectNodeSavedRunAttachment(readOriginal(runtime, ref, rows, current, fund, policy));
          if (runtimeIsError(attachment)) {
            refused = {cause: runtimeField(attachment, 0)};
            throw refused.cause;
          }
          const found = runtimeUnboxedReferenceOption(checked(attachment));
          if (found === undefined) return undefined;
          const runDefinition = runtimeField(found, 0) as object;
          const revision = runtimeField(found, 1) as number;
          const supported = runtimeField(found, 2) as boolean;
          return Object.freeze({ref, durability: 'durable' as const, revision, runDefinition,
            ...(supported ? {} : {operationUnavailable: true as const})});
        });
      });
    } catch (error) {
      if (refused !== undefined && error === refused.cause) throw error;
      throw runtime.clientNodeSavedRunLookupUnknown(error);
    }
  };
}
