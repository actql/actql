// Additional post-restoration observations, distinct from the fifteen healthy
// instrumented replays. This owner starts only after the instrumented one closes.
import assert from 'node:assert/strict';
import { createExecutor, executions, root } from '../execute.mjs';
import { workspaceIdentity } from '../workspaces.mjs';
import { snapshot } from '../inventory.mjs';
import { compareSemantics } from '../evidence.mjs';
// The restricted capacity proof retains the complete six-descriptor cohort.
import { corpusBaseline as registry } from '../registry.mjs';
import { recordCapacityOwner } from './parts.mjs';
import type { Case } from '../engine.mjs';
import type { execute } from '../execute.mjs';
import type { ExecutionTarget } from '../fixture.mjs';
import type { CapacityObservation } from './audit.mjs';

type Owner = ReturnType<typeof recordCapacityOwner>;
type TargetTimes = Partial<Record<ExecutionTarget, number>>;
type ReplayRecord = {name: string; minimal: Case; observations: Partial<Record<ExecutionTarget, CapacityObservation>>};
type ReplayRequest = {report: {mutations: readonly Pick<ReplayRecord, 'name' | 'minimal'>[]};
  targets: readonly ExecutionTarget[]; source: ReturnType<typeof snapshot>; predecessor: Owner;
  probe(cases: readonly Case[], target: ExecutionTarget, label: string, correspondence: boolean, run: typeof execute): CapacityObservation[]};
type ReplayResult = {owner: Owner; evidence: {owner: string; predecessor: string; sourceDigest: string; records: ReplayRecord[];
  timings: {totalMs: number; replayMs: Record<string, TargetTimes>}}};
export function replayRestoredMinima({ report, targets, source, predecessor, probe }: ReplayRequest): ReplayResult {
  assert(predecessor.closed, 'Instrumented owner has not closed');
  assert.deepEqual(snapshot(root), source, 'Post-restore source differs');
  const began = performance.now();
  const replayMs: Record<string, TargetTimes> = {};
  const first = executions.length;
  const executor = createExecutor(workspaceIdentity(root, 'normal', source));
  const records = [];
  try {
    for (const mutation of report.mutations) {
      const observations: ReplayRecord['observations'] = {};
      replayMs[mutation.name] = {};
      for (const target of targets) {
        const targetBegan = performance.now();
        observations[target] = probe([mutation.minimal], target, `${mutation.name}-post-restore`, true, executor.execute)[0];
        compareSemantics(mutation.minimal, observations[target], registry);
        assert.deepEqual(observations[target].faults, [], 'Post-restore execution remains instrumented');
        replayMs[mutation.name][target] = performance.now() - targetBegan;
      }
      records.push({ name: mutation.name, minimal: mutation.minimal, observations });
    }
  } finally { executor.close(); }
  assert.deepEqual(snapshot(root), source, 'Post-restore source changed');
  const owner = recordCapacityOwner(executions.slice(first), 'post-restore', predecessor.id);
  assert.equal(owner.root, predecessor.root, 'Post-restore replay changed checkout');
  assert.notEqual(owner.id, predecessor.id, 'Post-restore replay reused its predecessor');
  return { owner, evidence: { owner: owner.id, predecessor: predecessor.id, sourceDigest: source.digest, records,
    timings: { totalMs: performance.now() - began, replayMs } } };
}
