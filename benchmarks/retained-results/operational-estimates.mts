// Local descriptive references. No planner selection, Source access or exporter.
import assert from 'node:assert/strict';
import {open, constants} from 'node:fs/promises';
import {join} from 'node:path';
import {readLocalNativeProfile} from './read-local-native-profile.mjs';
import {profileDigest} from './local-performance-profile.mjs';
import type {prepareNativeDirectProduct} from './native-direct-product.mjs';

type Assignment = [position: number, estimate: unknown, transfer: unknown, retained: unknown,
  execution: unknown, offers: unknown[]];
type Projection = [version: string, program: unknown, revision: unknown, work: unknown,
  exhaustive: unknown, assignments: Assignment[]];
type Conditions = {captureMode: string} & Record<string, unknown>;
type Observation = {observedAt: number; conditions: Conditions; outcome: string; ownerAccepted: boolean;
  unknown: readonly unknown[]; capture: {status: string}; metrics: {captureMs: number | null};
  mapping: {candidateProjections: {task: number; body: Projection}[]; choices: {task: number; position: number}[]};
  operatorMeasurements: {status: string; tasks: {task: number; executionMicroseconds: number;
    releaseMicroseconds: number}[]; physicalPhases?: {intervals: {task: number; phase: string;
      elapsedMicroseconds: number}[]}}};
type Profile = {profileRevision: string; report: {observations: Observation[]}};
type NativeControl = Pick<Parameters<typeof prepareNativeDirectProduct>[0],
  'residentPolicy' | 'nativeRates' | 'residentEstimates'>;
type LoadedObservation = Observation & {mapping: {attempts: unknown; acquisition: unknown}};
type LoadedReport = {
  revision: string; binaryDigest: string; scheduleKind: string;
  controls: Record<'fresh' | 'resident', NativeControl>;
  observations: LoadedObservation[];
};
type TemplateInput = {profile: Profile; conditions: Conditions; task: number;
  candidates: {canonical_json: string; cid: string}; now: number; maxAgeMs?: number};

export async function loadLocalOperationalProfile(directory: string, options?: Parameters<typeof readLocalNativeProfile>[1]) {
  // The directory is supplied by the trusted caller, never by a sidecar.
  const admitted = await readLocalNativeProfile(directory, options);
  const file = await open(join(directory, 'experiment.json'), constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    assert((await file.stat()).size <= 40 * 1024 * 1024, 'OperationalProfileLimit');
    const bytes = await file.readFile(); assert(bytes.length <= 40 * 1024 * 1024);
    assert.equal(profileDigest(bytes), admitted.reportDigest, 'ProfileChangedDuringAdmission');
    const report: LoadedReport = JSON.parse(bytes.toString('utf8'));
    assert.equal(report.revision, admitted.revision);
    return freeze({report, admitted, profileRevision: profileDigest(bytes)});
  } finally {await file.close();}
}

const freeze = <T,>(value: T): T => {
  if (value && typeof value === 'object') {Object.values(value).forEach(freeze); Object.freeze(value);}
  return value;
};

const duration = (value: unknown): value is number =>
  typeof value === 'number' && Number.isFinite(value) && value >= 0;
const summary = (values: readonly (number | null)[]) => {
  if (!values.length) return {median_ms: null, minimum_ms: null, maximum_ms: null};
  assert(values.every(duration));
  const sorted = [...values].sort((a, b) => a - b), middle = Math.floor(sorted.length / 2);
  return {median_ms: sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2,
    minimum_ms: sorted[0], maximum_ms: sorted[sorted.length - 1]};
};

export function localOperationalTemplate({profile, conditions, task, candidates, now, maxAgeMs = 86400000}: TemplateInput) {
  assert(Number.isSafeInteger(now) && now >= 0 && Number.isSafeInteger(maxAgeMs) && maxAgeMs > 0 && maxAgeMs <= 86400000);
  assert(Number.isSafeInteger(task) && task > 0);
  const body: Projection = JSON.parse(candidates.canonical_json);
  assert.equal(profileDigest(candidates.canonical_json), candidates.cid, 'CandidateBytesMismatch');
  assert.equal(body[0], 'actql-policy-candidates/0.1');
  assert(profile.report.observations.length > 0, 'ProfileHasNoObservations');
  const compatible = profile.report.observations.filter(item =>
    profileDigest(item.conditions) === profileDigest(conditions));
  const oldest = Math.min(...(compatible.length ? compatible : profile.report.observations).map(o => o.observedAt));
  const newest = Math.max(...(compatible.length ? compatible : profile.report.observations).map(o => o.observedAt));
  const complete = compatible.filter(item => item.outcome === 'succeeded' && item.ownerAccepted &&
    !item.unknown.length && item.capture.status === 'complete' && item.operatorMeasurements.status === 'observed');
  const commonReason = !compatible.length ? 'conditions-mismatch' : conditions.captureMode === 'off'
    ? 'physical-phase-observer-off' : now < newest || now - oldest > maxAgeMs
      ? 'freshness-insufficient' : complete.length < 3 ? 'samples-insufficient' : null;
  const entries = [];
  for (const assignment of body[5]) {
    if (!assignment[5][task]) continue;
    const position = assignment[0];
    const attributed = complete.filter(item => {
      const snapshot = item.mapping.candidateProjections.find(p => p.task === task);
      const choice = item.mapping.choices.find(p => p.task === task);
      return snapshot && profileDigest(JSON.stringify(snapshot.body)) === candidates.cid &&
        choice?.position === position && snapshot.body[5].some(a => a[0] === position);
    });
    for (const quantity of ['task-processing', 'task-release', 'resident-preparation', 'resident-import']) {
      const values = attributed.map(item => {
        const cost = item.operatorMeasurements;
        const measured = cost.tasks.find(p => p.task === task);
        if (quantity === 'task-processing') return Number(measured?.executionMicroseconds) / 1000;
        if (quantity === 'task-release') return Number(measured?.releaseMicroseconds) / 1000;
        const phase = quantity === 'resident-preparation' ? 'environment' : 'import';
        const actual = cost.physicalPhases?.intervals.filter(p => p.task === task && p.phase === phase);
        return actual?.length ? actual.reduce((sum, p) => sum + p.elapsedMicroseconds, 0) / 1000 : null;
      });
      const valid = values.filter(duration);
      const reason = commonReason ?? (attributed.length < 3 ? 'candidate-attribution-insufficient'
        : valid.length < 3 ? 'quantity-unobserved' : null);
      entries.push({position, task, quantity, status: reason ? 'unknown' : 'reference', reason: reason ?? '',
        ...summary(reason ? [] : valid), sample_count: valid.length});
    }
  }
  assert(entries.length <= 64, 'EstimateEntryLimit');
  const template = {version: 'actql-operational-estimate/0.1', profile_revision: profile.profileRevision,
    candidate_snapshot_cid: candidates.cid, conditions, oldest_ms: String(oldest), newest_ms: String(newest),
    max_age_ms: String(maxAgeMs), capture_ms: summary(complete.map(o => o.metrics.captureMs)).median_ms,
    overhead: 'unknown-no-off-comparison', entries};
  assert(Buffer.byteLength(JSON.stringify(template)) <= 60 * 1024, 'EstimateTemplateLimit');
  return template;
}

export function bindOperationalTemplate<Pending extends {candidate_set_cid: string}>(
  template: ReturnType<typeof localOperationalTemplate>, pending: Pending) {
  assert.equal(template.candidate_snapshot_cid, pending.candidate_set_cid, 'SnapshotBindingMismatch');
  const body = {binding: {...pending}, ...template};
  assert(Buffer.byteLength(JSON.stringify(body)) <= 65536, 'EstimateBodyLimit');
  return body;
}
