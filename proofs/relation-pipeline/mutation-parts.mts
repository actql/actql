// Structural admission and truthful union of immutable per-owner reports.
// Semantic/minimality auditing remains in audit.mjs; no receipt is rewritten.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mutationNamesByPart, logicalMutationNamesByPart, planDigest, partFamily } from './proof-parts.mjs';
import type {ExecutionBoundary, PipelineExecution, PipelineReceipt} from './execute.mjs';
import type {snapshot} from './inventory.mjs';

type Snapshot = ReturnType<typeof snapshot>;
type Role = 'mutable' | 'pristine';
type Workspace = Pick<ExecutionBoundary, 'root'> & {id: string};
type Workspaces = Record<Role, Workspace>;
type SourceExecution = Pick<PipelineExecution, 'path'> & {receipt:
  Pick<PipelineReceipt, 'target' | 'sourceDigest' | 'correspondence'> & {
    boundary: Pick<ExecutionBoundary, 'workspace' | 'root' | 'role' | 'sourceDigest'>;
    cases: readonly {id: string; testCase: unknown; observation: unknown}[];
  }};
type MinimumObservations = Readonly<Record<string, unknown>>;
export type MutationPartIdentity = {version: string; id: string; planDigest: string; variants: string[]};
export type MutationResult<Execution extends SourceExecution = SourceExecution> = {
  owner?: string;
  name: string;
  source: Snapshot;
  minimal: unknown;
  killed: boolean;
  localMinimal: boolean;
  history?: readonly {attempted: number}[];
  executions: readonly Execution[];
  replay: MinimumObservations;
  healthyExecutions: readonly Execution[];
  healthy: MinimumObservations;
  postRestore: {executions: readonly Execution[]; observations: MinimumObservations};
};
type Decision = {revision: string | null; required?: boolean};
export type MutationPartReport<Result extends MutationResult = MutationResult> = {
  version: string;
  part: MutationPartIdentity;
  closure: Record<'mutable' | 'pristine' | 'restoration' | 'sourceRestored', boolean>;
  restorationOwner: Workspace;
  source: Snapshot;
  workspaces: Workspaces;
  revision: string | null;
  toolchain: {moonc: string};
  mode: string;
  decision: Decision;
  seed: number | null;
  explorationTarget: string | null;
  searchDomain: string;
  meaning: string;
  results: readonly Result[];
};
type Inspection = {partId?: string; mode?: string; source?: Snapshot; decision?: Decision};
type ReportSlot<Report extends MutationPartReport> = {path: string; report: Report};
type MutationUnion<Report extends MutationPartReport> =
  Omit<Report, 'part' | 'workspaces' | 'restorationOwner' | 'closure' | 'results'> & {
    partUnion: {planDigest: string; parts: {id: string; path: string; digest: string}[]; owners: Record<string, string>};
    workspaceOwners: Record<string, Workspaces>;
    restorationOwners: Record<string, Workspace>;
    results: Report['results'][number][];
  };

const digest = (value: unknown): string => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const targets = ['js', 'wasm', 'native'];
const partIds = Object.keys(mutationNamesByPart);
export const mutationPartSchema = 'actql-relation-pipeline-mutation-part/0.1';
export function mutationPart(id: string): MutationPartIdentity {
  assert.equal(partFamily(id), 'mutations');
  return { version: mutationPartSchema, id, planDigest, variants: [...mutationNamesByPart[id]] };
}
export function logicalMutationPart(id: string): MutationPartIdentity {
  assert(Object.hasOwn(logicalMutationNamesByPart, id), 'Unknown logical mutation part');
  return {version: mutationPartSchema, id, planDigest, variants: [...logicalMutationNamesByPart[id]]};
}
export function mutationReportPath(id: string, mode: string): string {
  assert(partIds.includes(id), 'Unknown mutation part');
  assert(['fixed', 'explore'].includes(mode), 'Unknown mutation mode');
  return `.artifacts/relation-pipeline/${mode === 'fixed' ? 'fixed-mutations' : 'mutations'}-${id}.json`;
}
function exactTargets(value: unknown, message: string): void {
  assert(value && typeof value === 'object' && !Array.isArray(value), message);
  assert.deepEqual(Object.keys(value).sort(), [...targets].sort(), message);
}
function workspacePair(pair: Workspaces): void {
  assert(pair && typeof pair === 'object');
  assert.deepEqual(Object.keys(pair).sort(), ['mutable', 'pristine']);
  for (const owner of Object.values(pair)) {
    assert.deepEqual(Object.keys(owner).sort(), ['id', 'root']);
    assert(typeof owner.id === 'string' && owner.id && typeof owner.root === 'string' && owner.root);
  }
  assert.notEqual(pair.mutable.id, pair.pristine.id, 'Mutation owners share workspace identity');
  assert.notEqual(pair.mutable.root, pair.pristine.root, 'Mutation owners share workspace root');
}
function owner(execution: SourceExecution, workspace: Workspace, role: Role, source: Snapshot): void {
  assert(execution?.receipt?.boundary, 'Missing mutation execution boundary');
  const run = execution.receipt;
  assert.equal(source.digest, digest(source.sources), 'Wrong mutation execution source snapshot');
  assert.equal(run.boundary.workspace, workspace.id, 'Wrong mutation owner');
  assert.equal(run.boundary.root, workspace.root, 'Wrong mutation owner root');
  assert.equal(run.boundary.role, role, 'Wrong mutation owner role');
  assert.equal(run.sourceDigest, source.digest, 'Wrong mutation observation source');
  assert.equal(run.boundary.sourceDigest, source.digest, 'Wrong mutation boundary source');
  assert(targets.includes(run.target), 'Unexpected mutation observation target');
  assert(Array.isArray(run.cases) && run.cases.length > 0, 'Missing mutation observations');
}
function minimumExecutions<Selected extends Role>(executions: readonly SourceExecution[], observations: MinimumObservations,
  minimum: unknown, pair: Pick<Workspaces, Selected>, role: Selected, source: Snapshot, correspondence = role === 'pristine',
): void {
  assert.equal(executions?.length, 3, 'Missing or extra minimum executions');
  assert.deepEqual(executions.map(e => e.receipt.target), targets, 'Missing or duplicate minimum target');
  exactTargets(observations, 'Missing or extra minimum observations');
  for (const execution of executions) {
    owner(execution, pair[role], role, source);
    assert.equal(execution.receipt.correspondence, correspondence, 'Wrong minimum correspondence');
    assert.equal(execution.receipt.cases.length, 1, 'Missing or extra minimum observation');
    const entry = execution.receipt.cases[0];
    assert.deepEqual(entry.testCase, minimum, 'Wrong minimum replay input');
    assert.deepEqual(entry.observation, observations[execution.receipt.target], 'Wrong minimum replay observation');
  }
}
export function inspectMutationPart<Result extends MutationResult>(report: MutationPartReport<Result>, options: Inspection = {}): Result['executions'][number][] {
  return inspectMutationPartAgainst(report, mutationPart(options.partId ?? report.part?.id), options);
}
export function inspectLogicalMutationPart<Result extends MutationResult>(report: MutationPartReport<Result>, options: Inspection = {}): Result['executions'][number][] {
  return inspectMutationPartAgainst(report, logicalMutationPart(options.partId ?? report.part?.id), options);
}
// This one immutable record predates the 114-case final-normal plan. Its exact
// canonical report and original source pin are required before any projection.
export function inspectArchivedMutationPart<Result extends MutationResult>(report: MutationPartReport<Result>): Result['executions'][number][] {
  assert.equal(digest(report), '5589e86432f710b6283efa75302d5a1d2a7df517d41ca3bb7c3a28aaa5580326',
    'Changed immutable historical mutation report');
  assert.equal(report.revision, '7c4bcb61b8d7e7c37b4be8eb986e1811842d345b');
  assert.equal(report.source.sources['proofs/relation-pipeline/proof-parts.mjs'],
    '836199c57261b877a36f41851e1e2a756a7b0a43eb5b1121d920c10ded9f4209');
  const requiredPart = { version: mutationPartSchema, id: 'L-M0',
    planDigest: '2bf06c72bdcf5f92cc5f24517a8aaab7186aa9570f5c16512d8c103f9d6dc42c',
    variants: ['handoff-wrong-port', 'stable-tie-reversed', 'rename-nullability-widened', 'rename-type-changed'] };
  return inspectMutationPartAgainst(report, requiredPart, { mode: 'fixed' });
}
function inspectMutationPartAgainst<Result extends MutationResult>(report: MutationPartReport<Result>, requiredPart: MutationPartIdentity,
  { partId = requiredPart.id, mode = report.mode, source, decision }: Inspection = {}): Result['executions'][number][] {
  assert.deepEqual(Object.keys(report).sort(), ['version', 'part', 'closure', 'restorationOwner', 'source', 'workspaces',
    'revision', 'toolchain', 'mode', 'decision', 'seed', 'explorationTarget', 'searchDomain', 'meaning', 'results'].sort(),
    'Unknown mutation part fields');
  assert.deepEqual(report.part, requiredPart, 'Wrong mutation part plan');
  assert.equal(report.source.digest, digest(report.source.sources), 'Wrong mutation source snapshot');
  assert.equal(report.version, 'actql-relation-pipeline-mutations/0.1');
  assert(['fixed', 'explore'].includes(mode), 'Unknown mutation mode');
  assert.equal(report.mode, mode, 'Wrong mutation report mode');
  if (source) assert.deepEqual(report.source, source, 'Wrong mutation part source');
  if (decision) assert.deepEqual(report.decision, decision, 'Wrong mutation exploration decision');
  assert.equal(report.revision, report.decision.revision, 'Wrong mutation revision');
  assert(mode !== 'explore' || report.decision.required, 'Unexpected fresh exploration report');
  assert.equal(report.seed, mode === 'explore' ? 105106 : null);
  assert.equal(report.explorationTarget, mode === 'explore' ? 'js' : null);
  assert.deepEqual(report.closure, { mutable: true, pristine: true, restoration: true, sourceRestored: true }, 'Unclosed mutation owners');
  workspacePair(report.workspaces);
  assert.deepEqual(Object.keys(report.restorationOwner ?? {}).sort(), ['id', 'root']);
  assert(typeof report.restorationOwner.id === 'string' && report.restorationOwner.id);
  assert.equal(report.restorationOwner.root, report.workspaces.mutable.root, 'Restoration changed mutable root');
  for (const previous of Object.values(report.workspaces)) {
    assert.notEqual(report.restorationOwner.id, previous.id, 'Restoration reused an old owner');
  }
  assert.deepEqual(report.results.map(r => r.name), requiredPart.variants, 'Missing, duplicate, extra or wrong-owner mutation variant');
  const refs: Result['executions'][number][] = [], paths = new Set<string>(), observations = new Set<string>();
  for (const result of report.results) {
    assert.equal(result.owner, partId, 'Wrong mutation result owner');
    assert(result.killed, 'Mutation was not detected');
    assert.equal(result.localMinimal, mode === 'explore');
    assert(Array.isArray(result.executions), 'Missing mutation executions');
    if (mode === 'fixed') assert.equal(result.executions.length, 3, 'Missing or extra fixed mutation executions');
    else {
      assert(Array.isArray(result.history) && result.history.length > 0, 'Missing shrink history');
      assert.equal(result.executions.length, 4 + result.history.filter(h => h.attempted > 0).length,
        'Missing or extra fresh mutation executions');
      assert(result.executions.slice(0, -3).every(e => e.receipt.target === 'js'), 'Fresh search/shrink used wrong target');
    }
    result.executions.forEach(e => owner(e, report.workspaces.mutable, 'mutable', result.source));
    minimumExecutions(result.executions.slice(-3), result.replay, result.minimal, report.workspaces, 'mutable', result.source);
    minimumExecutions(result.healthyExecutions, result.healthy, result.minimal, report.workspaces, 'pristine', report.source);
    assert.deepEqual(Object.keys(result.postRestore ?? {}).sort(), ['executions', 'observations']);
    minimumExecutions(result.postRestore.executions, result.postRestore.observations, result.minimal,
      { mutable: report.restorationOwner }, 'mutable', report.source, true);
    for (const execution of [...result.executions, ...result.healthyExecutions, ...result.postRestore.executions]) {
      assert(!paths.has(execution.path), 'Mutation receipt reused across obligations'); paths.add(execution.path);
      for (const entry of execution.receipt.cases) {
        assert(typeof entry.id === 'string' && entry.id, 'Missing mutation observation identity');
        assert(!observations.has(entry.id), 'Mutation observation reused across obligations'); observations.add(entry.id);
      }
      refs.push(execution);
    }
  }
  return refs;
}
export function joinMutationParts<Report extends MutationPartReport>(parts: readonly ReportSlot<Report>[],
  { mode = parts[0]?.report.mode, source, decision }: Inspection = {}): MutationUnion<Report> {
  assert.equal(parts.length, partIds.length, 'Missing or extra mutation parts');
  assert.deepEqual(parts.map(p => p.report.part?.id).sort(), [...partIds].sort(), 'Missing or duplicate mutation part');
  const ordered = partIds.map(id => parts.find(p => p.report.part.id === id)!);
  const original = ordered[0].report;
  const paths = new Set(), observations = new Set(), ownerIds = new Set(), roots = new Set();
  for (const { path, report } of ordered) {
    assert.equal(path, mutationReportPath(report.part.id, mode), 'Wrong immutable mutation report slot');
    for (const key of ['version', 'source', 'revision', 'toolchain', 'mode', 'decision', 'seed', 'explorationTarget', 'searchDomain', 'meaning'] as const) {
      assert.deepEqual(report[key], original[key], `Mutation part ${key} differs`);
    }
    const refs = inspectMutationPart(report, { mode, source, decision });
    for (const workspace of Object.values(report.workspaces)) {
      assert(!roots.has(workspace.root), 'Mutation parts share a source/build root'); roots.add(workspace.root);
    }
    for (const workspace of [...Object.values(report.workspaces), report.restorationOwner]) {
      assert(!ownerIds.has(workspace.id), 'Mutation parts share an owner'); ownerIds.add(workspace.id);
    }
    for (const ref of refs) {
      assert(!paths.has(ref.path), 'Mutation receipt shared across parts'); paths.add(ref.path);
      for (const entry of ref.receipt.cases) {
        assert(!observations.has(entry.id), 'Mutation observation shared across parts'); observations.add(entry.id);
      }
    }
  }
  const { part: _part, workspaces: _workspaces, restorationOwner: _restorationOwner, closure: _closure, results: _results, ...common } = original;
  return { ...common,
    partUnion: { planDigest, parts: ordered.map(({ path, report }) => ({ id: report.part.id, path, digest: digest(report) })),
      owners: Object.fromEntries(ordered.flatMap(({ report }) => report.results.map(result => [result.name, report.part.id]))) },
    workspaceOwners: Object.fromEntries(ordered.map(({ report }) => [report.part.id, report.workspaces])),
    restorationOwners: Object.fromEntries(ordered.map(({ report }) => [report.part.id, report.restorationOwner])),
    results: ordered.flatMap(({ report }) => report.results),
  };
}
export const unionMutationParts: typeof joinMutationParts = joinMutationParts;
export function resolveMutationUnion<Report extends MutationPartReport>(report: MutationUnion<Report>, read: (path: string) => Report): MutationUnion<Report> {
  assert(report.partUnion, 'Missing immutable mutation union');
  assert.equal(report.partUnion.planDigest, planDigest, 'Wrong mutation union plan');
  const parts = report.partUnion.parts.map(entry => {
    assert(partIds.includes(entry.id), 'Unknown mutation union owner');
    assert.equal(entry.path, mutationReportPath(entry.id, report.mode), 'Wrong mutation union report path');
    const original = read(entry.path);
    assert.equal(original.part.id, entry.id, 'Wrong mutation union report owner');
    assert.equal(digest(original), entry.digest, 'Immutable mutation report changed');
    return { path: entry.path, report: original };
  });
  const joined = joinMutationParts(parts, { mode: report.mode, source: report.source, decision: report.decision });
  assert.deepEqual(report, joined, 'Derived mutation union differs from immutable originals');
  return joined;
}
