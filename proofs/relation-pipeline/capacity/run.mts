import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { execute, executions, createExecutor, root, toolchain } from '../execute.mjs';
import { finishCapacityCampaign, capacityReportPath } from './finish.mjs';
import { workspaceIdentity } from '../workspaces.mjs';
import { selectShard } from '../shard.mjs';
import { hash, snapshot } from '../inventory.mjs';
import { generate, shrink, candidates } from '../engine.mjs';
import { fixedCorpus } from '../corpus.mjs';
import { registrations } from '../obligations.mjs';
// The restricted capacity proof retains the complete six-descriptor cohort.
import { corpusBaseline as registry } from '../registry.mjs';
import { compareSemantics } from '../evidence.mjs';
import { applyMutation } from '../sites.mjs';
import { replacements, instrument, mutations, workspaceOverlay, generatedObservers,
  installGeneratedObservers, restoreGeneratedObservers } from './instrument.mjs';
import { inspectEvents, violation, admitClaim, subject, unresolved, inputs, workspaceBound } from './model.mjs';
import { checkCensus } from './census.mjs';
import { runCoreProbe } from './backing/core-probe.mjs';
import { inspectPipelineBacking } from './backing/pipeline.mjs';
import type { Case, ShrinkResult } from '../engine.mjs';
import type { ExecutionTarget } from '../fixture.mjs';
import type { RawPipelineObservation } from '../execute.mjs';
import type { CapacityFault } from './model.mjs';

type Anchor = {step: string; resource: string; event: string; fault: string; receiver?: string};
type TargetTimes = Partial<Record<ExecutionTarget, number>>;
type ByTarget<T> = Partial<Record<ExecutionTarget, T>>;
type MutationRecord = ShrinkResult<CapacityObservation> & {name: string; site: string; anchor: Anchor;
  replay: ByTarget<CapacityObservation>; healthy: ByTarget<CapacityObservation>;
  timings: {searchMs: number; shrinkMs: number; replayMs: TargetTimes; restoredMs: TargetTimes};
  activeDurationMs?: number; durationMs?: number};
type BackingObservation = Parameters<typeof inspectPipelineBacking>[1];
type CapacityObservation = Omit<RawPipelineObservation, 'stepCount' | 'work' | 'orderOrigin'> & {
  faults: (BackingObservation['faults'][number] & CapacityFault & {rows?: number; consumer?: number})[];
  tableRows: unknown[][];
};
type Campaign = {
  revision: string; source: ReturnType<typeof snapshot>; toolchain: typeof toolchain; claim: ReturnType<typeof admitClaim>;
  overlays: Record<string, string>; corpus: Case[]; seed: number; search: Case[];
  shrinkMeaning: string; mutationTimingMeaning: string;
  normal?: ByTarget<CapacityObservation[]>; boundaries?: Record<number, ByTarget<CapacityObservation[]>>;
  backingCore?: ReturnType<typeof runCoreProbe>; custody?: unknown; parentStartup?: unknown;
  mutations?: MutationRecord[];
  postRestore?: {records: {name: string; minimal: Case; observations: ByTarget<CapacityObservation>}[];
    timings: {totalMs: number; replayMs: Record<string, TargetTimes>}};
  timings: TargetTimes & {boundaries: Record<number, TargetTimes>};
};

const targets: ExecutionTarget[] = process.argv[2] === 'js' ? ['js'] : ['js', 'wasm', 'native'];
// Roles: normal (registered corpus and workspace boundaries), support (backing
// probes, Lean structure checks and parent-control probes), mutants (capacity
// mutations, optionally one "index/count" shard). Omitting the role runs all.
const role = process.argv[3];
assert(role === undefined || ['normal', 'support', 'mutants'].includes(role), 'Use normal, support or mutants');
const normalPart = role === undefined || role === 'normal';
const supportPart = role === undefined || role === 'support';
const mutationPart = role === undefined || role === 'mutants';
const selectedMutations = selectShard(mutations, role === 'mutants' ? process.argv[4] ?? null : null);
const directory = join(root, '.artifacts/relation-pipeline/capacity');
mkdirSync(directory, { recursive: true });
const source = snapshot(root), revision = spawnSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).stdout.trim();
checkCensus(root);
const originals = Object.fromEntries(Object.keys(replacements).map(path => [path, readFileSync(join(root, path), 'utf8')]));
const overlays = Object.fromEntries(Object.entries(originals).map(([path, code]) => [path, instrument(path, code)]));
function install(variant?: (typeof mutations)[number], boundary?: number) {
  installGeneratedObservers(root);
  for (const [path, code] of Object.entries(originals)) {
    let changed = variant?.path === path ? applyMutation(code, variant) : code;
    if (boundary !== undefined && path.endsWith('bounded_binding_rows.mbt')) changed = workspaceOverlay(changed, boundary);
    writeFileSync(join(root, path), instrument(path, changed));
  }
}
function restore() {
  for (const [path, code] of Object.entries(originals)) writeFileSync(join(root, path), code);
  restoreGeneratedObservers(root);
  assert.equal(snapshot(root).digest, source.digest, 'Capacity observer/mutation was not restored');
}
function eligible(c: Case) { return c.steps.filter(s => s.op === 'distinct').length === 1; }
function fault(c: Case, o: CapacityObservation, anchor: Anchor) {
  return eligible(c) && c.steps.some(s => s.id === anchor.step && s.op === 'distinct') &&
    (!anchor.receiver || c.steps[c.steps.findIndex(s => s.id === anchor.step) + 1]?.id === anchor.receiver) &&
    o.faults.some(e => e.event === anchor.event && violation(e) === anchor.fault &&
      (!anchor.receiver || e.rows! > 0 && e.consumer === c.steps.findIndex(s => s.id === anchor.receiver)));
}
function probe(cases: readonly Case[], target: ExecutionTarget, label: string, correspondence = false, run = execute): CapacityObservation[] {
  return run(cases, registry, target, correspondence, `capacity-${label}`) as CapacityObservation[];
}
const corpus = fixedCorpus(registry, registrations).filter(eligible);
const search = generate(registry, 148256, 24).filter(eligible);
const report: Campaign = { revision, source, toolchain,
  claim: admitClaim({ subject, kind: 'structural-model-and-finite-correspondence',
    units: 'filled entries and numeric content octets', unresolved: [...unresolved], unconditionalAllocationBytes: false }),
  overlays: Object.fromEntries(Object.entries({ ...overlays, ...generatedObservers }).map(([p, c]) => [p, hash(c)])),
  corpus, ...(normalPart ? { normal: {}, boundaries: {} } : {}), ...(mutationPart ? { mutations: [] } : {}), seed: 148256, search,
  shrinkMeaning: 'local minimum under existing typed reductions, same DISTINCT operation occurrence and accounting resource fault',
  mutationTimingMeaning: 'durationMs is wall span through restored completion, including intervening mutations; activeDurationMs sums this mutation\'s mutated and healthy blocks, excluding the shared restored installation; phase timers include build, execution, hashing and I/O',
  timings: { boundaries: {} } };
if (supportPart) {
  report.backingCore = runCoreProbe(targets);
  for (const [checker, summaries] of [
    ['proofs/relation-pipeline/capacity/backing/check.mjs', ['6 array backing model propositions checked',
      '4 restricted Map model propositions checked', '3 conditional native Map extent propositions checked',
      '3 selected native Array extent propositions checked']],
    ['proofs/relation-pipeline/capacity/check.mjs', ['8 structural model propositions checked']],
  ] as const) {
    const model = spawnSync(process.execPath, [checker], { cwd: root, encoding: 'utf8' });
    const log = `${model.stdout ?? ''}${model.stderr ?? ''}`;
    assert.equal(model.status, 0, log);
    for (const summary of summaries) assert(log.includes(summary), `Missing model result: ${summary}`);
    process.stdout.write(log);
  }
}
function inspectBacking(c: Case, o: CapacityObservation, target: ExecutionTarget) {
  return inspectPipelineBacking(c, o, registry, target, executions.at(-1)!.receipt.target);
}
try {
  if (normalPart) {
    install();
    for (const target of targets) {
      const began = performance.now();
      const observed = probe(corpus, target, 'normal', true);
      observed.forEach((o, i) => { compareSemantics(corpus[i], o, registry); inspectEvents(corpus[i], o, registry); inspectBacking(corpus[i], o, target); });
      report.normal![target] = observed;
      report.timings[target] = performance.now() - began;
      console.log(`${target}: ${corpus.length} real registered pipelines; independent structural bounds and semantics`);
    }
    for (const offset of [-1, 0, 1]) {
      install(undefined, offset);
      report.boundaries![offset] = {};
      report.timings.boundaries[offset] = {};
      for (const target of targets) {
        const began = performance.now();
        const observed = probe(corpus, target, `boundary-${offset}`);
        observed.forEach((o, i) => {
          const b = inputs(corpus[i], registry)[0], expected = workspaceBound(b.rows, b.width);
          const starts = o.faults.filter(e => e.event === 'start');
          assert.equal(starts.length, 1); assert.equal(starts[0].limit, expected + offset);
          if (offset < 0) assert.equal(o.kind, 'failed', 'One-short workspace was accepted');
          else { compareSemantics(corpus[i], o, registry); inspectEvents(corpus[i], o, registry); inspectBacking(corpus[i], o, target); }
        });
        report.boundaries![offset][target] = observed;
        report.timings.boundaries[offset][target] = performance.now() - began;
        console.log(`${target}: independently derived workspace bound ${offset < 0 ? 'one-short rejected' : offset === 0 ? 'exact accepted' : 'one-extra accepted'}`);
      }
    }
  }
  const pending: {started: number; mutatedMs: number; result: MutationRecord}[] = [];
  if (mutationPart) for (const variant of selectedMutations) {
    install(variant);
    const started = performance.now();
    const observations = probe(search, 'js', `${variant.name}-search`);
    const searched = performance.now();
    const index = observations.findIndex((o, i) => {
      const c = search[i], at = c.steps.findIndex(s => s.op === 'distinct');
      return eligible(c) && o.faults.some(e => e.event === variant.event && violation(e) === variant.fault &&
        (!variant.edge || c.steps[at + 1] && e.consumer === at + 1 && e.rows! > 0));
    });
    assert(index >= 0, `No actual detection ${variant.name}`);
    const anchor: Anchor = { step: search[index].steps.find(s => s.op === 'distinct')!.id,
      resource: variant.resource, event: variant.event, fault: variant.fault };
    if (variant.edge) anchor.receiver = search[index].steps[search[index].steps.findIndex(s => s.op === 'distinct') + 1].id;
    const minimum = await shrink(search[index], registry, cs => probe(cs, 'js', `${variant.name}-shrink`), (c, o) => fault(c, o, anchor));
    const shrunk = performance.now();
    assert(!minimum.finalObservations.some((o, i) => fault(minimum.finalCandidates[i], o, anchor)));
    assert.deepEqual(minimum.finalCandidates, candidates(minimum.minimal, registry));
    const replay: ByTarget<CapacityObservation> = {}, replayMs: TargetTimes = {};
    for (const target of targets) {
      const began = performance.now();
      replay[target] = probe([minimum.minimal], target, `${variant.name}-minimal`)[0];
      assert(fault(minimum.minimal, replay[target]!, anchor));
      replayMs[target] = performance.now() - began;
    }
    pending.push({ started, mutatedMs: performance.now() - started,
      result: { name: variant.name, site: variant.path, anchor, ...minimum, replay, healthy: {},
        timings: { searchMs: searched - started, shrinkMs: shrunk - searched, replayMs, restoredMs: {} } } });
  }
  // Keep the restored sources contiguous. Every minimum still gets its own
  // fresh execution/receipt on every target; only incremental builds persist.
  if (pending.length) install();
  for (const { started, mutatedMs, result } of pending) {
    const restored = performance.now();
    for (const target of targets) {
      const began = performance.now();
      result.healthy[target] = probe([result.minimal], target, `${result.name}-restored`, true)[0];
      compareSemantics(result.minimal, result.healthy[target]!, registry);
      inspectEvents(result.minimal, result.healthy[target]!, registry);
      inspectBacking(result.minimal, result.healthy[target]!, target);
      assert(!fault(result.minimal, result.healthy[target]!, result.anchor));
      result.timings.restoredMs[target] = performance.now() - began;
    }
    result.activeDurationMs = mutatedMs + performance.now() - restored;
    result.durationMs = performance.now() - started;
    report.mutations!.push(result);
    console.log(`${result.name}: fresh JS detection/shrink, same-resource minimum, ${targets.length} mutated/restored targets`);
  }
} finally {
  if (normalPart || mutationPart) restore();
  else assert.deepEqual(snapshot(root), source, 'Support verification changed source');
}
// Save observations and close this executor before either child verification
// or the fresh post-restore executor uses the same checkout.
finishCapacityCampaign(report, targets, role);
if (role === 'mutants') {
  // Additional observations of the restored, uninstrumented source by a fresh
  // executor, distinct from the healthy instrumented replays above.
  assert.deepEqual(snapshot(root), source, 'Post-restore source differs');
  const began = performance.now();
  const replayMs: Record<string, TargetTimes> = {};
  const executor = createExecutor(workspaceIdentity(root, 'normal', source));
  const records = [];
  try {
    for (const mutation of report.mutations!) {
      const observations: ByTarget<CapacityObservation> = {};
      replayMs[mutation.name] = {};
      for (const target of targets) {
        const targetBegan = performance.now();
        const observed = probe([mutation.minimal], target, `${mutation.name}-post-restore`, true, executor.execute)[0];
        compareSemantics(mutation.minimal, observed, registry);
        assert.deepEqual(observed.faults, [], 'Post-restore execution remains instrumented');
        observations[target] = observed;
        replayMs[mutation.name][target] = performance.now() - targetBegan;
      }
      records.push({ name: mutation.name, minimal: mutation.minimal, observations });
    }
  } finally { executor.close(); }
  assert.deepEqual(snapshot(root), source, 'Post-restore source changed');
  report.postRestore = { records, timings: { totalMs: performance.now() - began, replayMs } };
}
if (supportPart) {
  const custody = spawnSync(process.execPath,
    ['proofs/relation-pipeline/capacity/parent-control/custody-check.mjs', targets.length === 1 ? 'js' : 'all'],
    { cwd: root, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
  process.stdout.write(custody.stdout ?? ''); process.stderr.write(custody.stderr ?? '');
  assert.equal(custody.status, 0, 'Missing actual chain cleanup/reservation correspondence');
  report.custody = JSON.parse(readFileSync(join(directory, 'custody', `${targets.length === 1 ? 'js' : 'all'}.json`)) as unknown as string);
  if (targets.includes('native')) {
    // Keep this receipt separate: the diagnostic observes native parent roots,
    // not the portable child campaign, and must not contaminate its source set.
    const parent = spawnSync(process.execPath, ['proofs/relation-pipeline/capacity/parent-control/run.mjs'],
      { cwd: root, encoding: 'utf8', maxBuffer: 1024 * 1024 });
    process.stdout.write(parent.stdout ?? ''); process.stderr.write(parent.stderr ?? '');
    assert.equal(parent.status, 0, 'Missing actual parent startup correspondence');
    report.parentStartup = JSON.parse(readFileSync(join(directory, 'parent-control-probe/all.json')) as unknown as string);
  }
}
writeFileSync(capacityReportPath(targets, role), JSON.stringify({ ...report, executions }, null, 2) + '\n');
console.log('Source restored byte-for-byte; structural evidence does not close the runtime/256-byte premise');
