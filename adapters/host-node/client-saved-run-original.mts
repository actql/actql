import type {NodeSqliteRecordLoan} from '../host-common/sqlite-transaction.mjs';
import type {NodeJournalFactStamp} from '../host-common/runtime-result-delivery-control.mjs';
import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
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
    fundNested: Funding['nested'], current: () => boolean) => unknown;
export type JournalPointRuntime = Readonly<{
  clientNewNodeJournalPointSelection(stamp?: NodeJournalFactStamp): SavedReadSelection;
  clientBindNodePublicationRead(loan: NodeSqliteRecordLoan, fund: Funding['body'],
    selection: SavedReadSelection | undefined): PublicationRead;
  clientNodeJournalPointsMatch(loan: NodeSqliteRecordLoan, selection: SavedReadSelection,
    stamp?: NodeJournalFactStamp): boolean;
}>;
type Runtime = Readonly<{
  clientReadJournalSavedRunOriginal: ReadOriginal;
  clientJournalSavedRunSupported(saved: object): boolean;
}> & JournalPointRuntime;

function readOriginal(runtime: Runtime, ref: Reference, rows: ReadRows,
  current: () => boolean, fund: Funding, installedPolicy: NodeValuesInstalledPolicy, evidence?: SavedReadSelection) {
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
    });
}

function journalRuntime(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadJournalSavedRunOriginal !== 'function' ||
      typeof runtime.clientJournalSavedRunSupported !== 'function') {
    throw new TypeError('ClientJournalSavedOriginalUnavailable');
  }
  return runtime;
}

export function bindJournalSavedRunRead(moon: unknown) {
  const runtime = journalRuntime(moon);
  return (ref: Reference, rows: ReadRows, current: () => boolean, fund: Funding,
    installedPolicy: NodeValuesInstalledPolicy, evidence?: SavedReadSelection) => {
    const answer = checked(readOriginal(runtime, ref, rows, current, fund, installedPolicy, evidence));
    const original = runtimeField(answer, 0) as object;
    return Object.freeze({original, snapshot: runtimeField(answer, 1) as object,
      supported: runtime.clientJournalSavedRunSupported(original)});
  };
}

const attachLookupFailure = (code: string, cause?: unknown) => Object.assign(
  new Error(code, {cause}), {code});

export function installJournalSavedRunAttach(moon: unknown,
  journal: Pick<NodeValuesJournal, 'store' | 'withPublisherInstallation'>) {
  const runtime = journalRuntime(moon);
  return (ref: Reference, current: () => boolean, fund: Funding) => {
    try {
      return journal.withPublisherInstallation(moon, (_, policy) => {
        if (policy === undefined) throw new TypeError('ClientJournalSavedOriginalUnavailable');
        return journal.store.readStamped(rows => {
          const raw = readOriginal(runtime, ref, rows, current, fund, policy);
          if (runtimeIsError(raw)) {
            const reason = runtimeField(raw, 0);
            if (reason === 1 || reason === 3) return undefined;
            if (reason === 2) throw attachLookupFailure('ClientRequestJournalCorrupt');
          }
          const answer = checked(raw);
          const runDefinition = runtimeField(answer, 2) as object;
          const revision = Number(runtimeField(answer, 3) as bigint);
          if (!Number.isSafeInteger(revision)) throw attachLookupFailure('ClientRequestJournalCorrupt');
          const supported = runtime.clientJournalSavedRunSupported(runtimeField(answer, 0) as object);
          return Object.freeze({ref, durability: 'durable' as const, revision, runDefinition,
            ...(supported ? {} : {operationUnavailable: true as const})});
        });
      });
    } catch (error) {
      const code = (error as {code?: unknown} | undefined)?.code;
      if (code === 'ClientRequestJournalCorrupt') throw error;
      throw attachLookupFailure('ClientRequestLookupUnknown', error);
    }
  };
}
