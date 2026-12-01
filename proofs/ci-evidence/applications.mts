import assert from 'node:assert/strict';
import {encode} from '../bounded-session/action-inputs.mjs';
import {catalogPath, preserveProtectedActions, validateCatalog, type Action} from './actions.mjs';
import {actionInputs, compareInputs, gitTree, hash, proofToolingInputs, sharedFiles, type SourceTree} from './inputs.mjs';
import {readOriginReceipts, type readOriginReceipt} from './receipts.mjs';
import {checkPlan} from './check.mjs';
import {runtimeForAction} from './isolated-runtime.mjs';
import {isMainEvidenceEvent} from '../../scripts/ci-main-base.mjs';

type Manifest = ReturnType<typeof actionInputs>;
type Runtime = Manifest['inputs']['runtime'];
type BoundReceipt = Omit<NonNullable<Awaited<ReturnType<typeof readOriginReceipt>>>, 'scientificDigest'>;
type Receipt = BoundReceipt['receipt'];
type LeanReceipt = Pick<Receipt,'action'|'inputs'> & {
  origin: Pick<Receipt['origin'],'testedRevision'|'event'|'branch'>;
  execution: Pick<Receipt['execution'],'units'>;
};
type ArchiveGroup = Parameters<typeof readOriginReceipts>[0];
type Context = ArchiveGroup['expected'] & {candidateRevision: string};
type Acquisition = ArchiveGroup['acquisition'];
type Entry = Pick<ArchiveGroup,'archive'|'artifactId'|'acquisition'> & {actionId: string};
type ApplicabilityInput = {action: Action; receipt: BoundReceipt['receipt']; originTree: SourceTree;
  candidateTree: SourceTree; candidateRevision: string; runtime: Runtime; acquisition: Acquisition};
type Required = {action: string; candidate: string; kind: string; target: string; scope: string; premises: string;
  inputs: string; minimumUnits: number};
type Application = {action: string; origin: string; kind: string; target: string; scope: string; premises: string;
  inputs: string; units: number; authenticated: boolean; successful: boolean; reused: boolean; closed: boolean; mainOrigin: boolean};
type Lean = {accepted: boolean; inputDigest: string};
type Prover = (required: Required[], applications: Application[], provenance: {receiptDigests: {actionId: string; digest: string}[]} & NonNullable<Parameters<typeof checkPlan>[2]>) => Lean;
type ReceiptReader = (input: Omit<ArchiveGroup,'actions'> & {action: Action}) => Promise<BoundReceipt>;
type Arguments = {root?: string; context: Context; runtime: Runtime;
  actionRuntimes?: Parameters<typeof runtimeForAction>[2]; protectedRevision: string; entries: readonly Entry[];
  request?: ArchiveGroup['request']; treeAt?: (revision: string) => SourceTree; read?: ReceiptReader | null; prove?: Prover};
type Checked = {version: typeof applicationVersion; candidateRevision: string; actionId: string;
  acquisition: Acquisition; originReceiptDigest: string; originRevision: string; originRunId: number;
  originRunAttempt: number; artifactId: number; archiveDigest: string; candidateActionKey: string; originActionKey: string;
  kind: string; target: string; scopeDigest: string; checkerResult: 'accepted'};
type Result = {version: 'actql-verification-family-result/0.1'; context: Context; protectedRevision: string;
  catalogDigest: string; requiredActions: string[]; applications: Checked[]; lean: Lean};

export const applicationVersion = 'actql-verification-action-application/0.1';
const identity = (value: unknown) => hash(encode(value));
const exact = (value: unknown, fields: readonly string[]) => assert.deepEqual(Object.keys(value ?? {}).sort(), [...fields].sort(), 'Missing/extra application field');

export function policyUnchanged(originTree: SourceTree, candidateTree: SourceTree): boolean {
  const origin = proofToolingInputs(originTree, sharedFiles);
  const candidate = proofToolingInputs(candidateTree, sharedFiles);
  if (origin.unresolved.length || candidate.unresolved.length ||
      origin.paths.length !== candidate.paths.length) return false;
  const candidatePaths = new Set(candidate.paths);
  return origin.paths.every(path => {
    const a = originTree.entries.get(path), b = candidateTree.entries.get(path);
    return candidatePaths.has(path) && a?.kind === 'blob' && b?.kind === 'blob' && a.mode === b.mode &&
      hash(originTree.read(path)) === hash(candidateTree.read(path));
  });
}

// A receipt hash does not prove its source scope. Rebuild the origin manifest
// from actual Git, using its authenticated runtime observation. Candidate
// runtime is collected locally; it must not come from an origin's JSON.
export function applicability({action, receipt, originTree, candidateTree, candidateRevision, runtime, acquisition}: ApplicabilityInput): Manifest {
  assert(['fresh', 'reused'].includes(acquisition));
  assert.equal(encode(receipt.action), encode(action), 'Wrong action descriptor');
  const reconstructed = actionInputs({tree: originTree, revision: receipt.origin.testedRevision,
    action, runtime: receipt.inputs.inputs.runtime});
  assert.equal(encode(reconstructed), encode(receipt.inputs), 'Receipt does not describe actual origin Git inputs');
  const current = actionInputs({tree: candidateTree, revision: candidateRevision, action, runtime});
  const comparison = compareInputs(reconstructed, current);
  if (acquisition === 'reused') {
    assert(policyUnchanged(originTree, candidateTree), 'Changed reuse policy');
    assert(comparison.eligible, 'Different/open source or runtime input boundary');
  } else {
    assert.equal(receipt.origin.testedRevision, candidateRevision, 'Fresh observation from a different checkout');
    assert(comparison.equal, 'Fresh observation does not describe candidate runtime');
  }
  return current;
}

export function leanRecords(action: Action, manifest: Manifest, original: {receipt: LeanReceipt}, context: Pick<Context,'candidateRevision'>, acquisition: Acquisition): {required: Required; application: Application} {
  const required = {action: action.id, candidate: context.candidateRevision, kind: action.kind,
    target: action.target, scope: identity(action.profile), premises: identity(action.premises),
    inputs: manifest.key, minimumUnits: action.minimumUnits};
  const receipt = original.receipt;
  const application = {action: receipt.action.id, origin: receipt.origin.testedRevision,
    kind: receipt.action.kind, target: receipt.action.target, scope: identity(receipt.action.profile),
    premises: identity(receipt.action.premises), inputs: receipt.inputs.key, units: receipt.execution.units,
    authenticated: true, successful: true, reused: acquisition === 'reused',
    closed: manifest.unresolved.length === 0 && receipt.inputs.unresolved.length === 0,
    mainOrigin: isMainEvidenceEvent(receipt.origin.event, receipt.origin.branch)};
  return {required, application};
}

// The complete inventory is reconstructed, never taken from the requested
// applications. A missing origin is not converted to a successful application.
export async function checkApplications({root, context, runtime, actionRuntimes = {}, protectedRevision, entries, request,
  treeAt = revision => gitTree(root!, revision), read = null, prove = checkPlan}: Arguments): Promise<Result> {
  const trees = new Map<string,SourceTree>();
  const tree = (revision: string) => {
    if (!trees.has(revision)) trees.set(revision, treeAt(revision));
    return trees.get(revision)!;
  };
  const candidateTree = tree(context.candidateRevision), protectedTree = tree(protectedRevision);
  const catalog = validateCatalog(JSON.parse(candidateTree.read(catalogPath).toString('utf8')));
  const protectedCatalog = validateCatalog(JSON.parse(protectedTree.read(catalogPath).toString('utf8')));
  preserveProtectedActions(protectedCatalog, catalog);
  assert(Array.isArray(entries) && entries.length === catalog.actions.length, 'Incomplete required applications');
  const byId = new Map<string,Entry>();
  for (const entry of entries) {
    exact(entry, ['actionId', 'acquisition', 'archive', 'artifactId']);
    assert(catalog.actions.some(action => action.id === entry.actionId) && !byId.has(entry.actionId), 'Extra/duplicate action');
    assert(['fresh', 'reused'].includes(entry.acquisition));
    if (entry.acquisition === 'reused') assert(catalog.actions.some(action => action.id === entry.actionId &&
      protectedCatalog.actions.some(original => encode(original) === encode(action))), 'Unreviewed/changed reusable registration');
    byId.set(entry.actionId, entry);
  }
  const origins = new Map<string,BoundReceipt>();
  if (read === null) {
    const groups = new Map<string,{entry: Entry; actions: Action[]}>();
    for (const action of catalog.actions) {
      const entry = byId.get(action.id)!, key = encode([entry.archive, entry.artifactId, entry.acquisition]);
      if (!groups.has(key)) groups.set(key, {entry, actions: []});
      groups.get(key)!.actions.push(action);
    }
    for (const {entry, actions} of groups.values()) {
      const originals = await readOriginReceipts({...entry, actions, expected: context, request} as ArchiveGroup);
      for (const [id, original] of originals) origins.set(id, original);
    }
  } else assert.equal(typeof read, 'function', 'Invalid internal receipt test seam');
  const requirements: Required[] = [], checked: Application[] = [], applications: Checked[] = [];
  for (const action of catalog.actions) {
    const entry = byId.get(action.id)!;
    const original = read === null ? origins.get(action.id)! : await read({...entry, action, expected: context, request} as Parameters<ReceiptReader>[0]);
    const manifest = applicability({action, receipt: original.receipt,
      originTree: tree(original.receipt.origin.testedRevision), candidateTree,
      candidateRevision: context.candidateRevision, runtime: runtimeForAction(action, runtime, actionRuntimes), acquisition: entry.acquisition});
    const records = leanRecords(action, manifest, original, context, entry.acquisition);
    requirements.push(records.required); checked.push(records.application);
    applications.push({version: applicationVersion, candidateRevision: context.candidateRevision, actionId: action.id,
      acquisition: entry.acquisition, originReceiptDigest: original.receiptDigest,
      originRevision: original.receipt.origin.testedRevision, originRunId: original.receipt.origin.runId,
      originRunAttempt: original.receipt.origin.runAttempt, artifactId: original.artifactId,
      archiveDigest: original.archiveDigest, candidateActionKey: manifest.key, originActionKey: original.receipt.inputs.key,
      kind: action.kind, target: action.target, scopeDigest: identity({profile: action.profile, premises: action.premises}),
      checkerResult: 'accepted'});
  }
  const lean = prove(requirements, checked, {receiptDigests: applications.map(entry =>
    ({actionId: entry.actionId, digest: entry.originReceiptDigest}))});
  assert.equal(lean.accepted, true);
  return {version: 'actql-verification-family-result/0.1', context, protectedRevision,
    catalogDigest: identity(catalog), requiredActions: catalog.actions.map(action => action.id),
    applications, lean};
}
