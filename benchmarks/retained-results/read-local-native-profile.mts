// Offline readback: original records remain immutable and no execution is launched.
import assert from 'node:assert/strict';
import {open, constants} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {performance} from 'node:perf_hooks';
import {nativeOwnerObservations, admitNativeOwnerObservations} from './native-owner-observations.mjs';
import type {NativeChoice, NativeHolding, NativeUsage} from './native-owner-observations.mjs';
import {retainedCase, workloads} from './fixtures.mjs';
import {profileDigest, nativeProfileSchedule, nativeOperationalSchedule, nativeEmpiricalSchedule, validateLocalObservation,
  aggregateLocalProfiles, describeObservationOverhead} from './local-performance-profile.mjs';
import type {CaptureMode, LocalObservation} from './local-performance-profile.mjs';
import {captureLimitBytes} from './local-profile-capture.mjs';
import {managedCaseLedgerLimits} from './managed-configuration.mjs';

type NativeMapping = Omit<NonNullable<LocalObservation['mapping']>, 'choices'> & {
  choices: NativeChoice[]; holdings: NativeHolding[]; finalUsage: NativeUsage;
  attempts: unknown; candidateProjections: unknown;
};
type CaptureFile = {path: string; bytes: number; digest: string};
type ReadbackObservation = Omit<LocalObservation, 'capture' | 'mapping'> & {
  originalRecordDigest?: string; failure?: unknown; intervention?: unknown;
  rawEvidence?: {stdoutDigest: string; stderrDigest: string; stdoutBytes: number; stderrBytes: number;
    recordingAndDigestMs: number};
  empirical?: {templatePreparationMs: number}; mapping?: NativeMapping;
  capture: {status: string; files?: CaptureFile[]; bytes?: number; failureDiagnostic?: boolean};
};
type ScheduleStep = {round: number; mode: CaptureMode; realization: string; arm?: string; index: number};
type ProfileReport = {version: string; scheduleKind: string; schedule: ScheduleStep[];
  observations: ReadbackObservation[]; caseId: string; dataStatistics: {expectedOutput: unknown};
  revision: string; binaryDigest: string; instrumentationRevision: string;
  freshnessPolicy: {minimumSamples: number}};
type NativeTerminal = {rows_cid: string; usage: NativeUsage};

async function boundedRead(path: string, maximum: number) {
  const file = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const stat = await file.stat();
    assert(stat.isFile() && stat.size <= maximum, 'ProfileReadLimit');
    const bytes = await file.readFile(); assert(bytes.length <= maximum, 'ProfileReadLimit');
    return bytes;
  } finally {await file.close();}
}

export async function readLocalNativeProfile(directory: string, {now = Date.now(), maxAgeMs = 86400000} = {}) {
  const started = performance.now();
  const reportBytes = await boundedRead(join(directory, 'experiment.json'), 40 * 1024 * 1024);
  const report: ProfileReport = JSON.parse(reportBytes.toString('utf8'));
  assert.equal(report.version, 'actql-local-native-profile-experiment/0.1');
  assert(['operational-six','capture-mode-eighteen','empirical-comparison','empirical-evaluation'].includes(report.scheduleKind), 'UnknownExperimentSchedule');
  assert.deepEqual(report.schedule, report.scheduleKind.startsWith('empirical-')
    ? nativeEmpiricalSchedule(report.scheduleKind.slice('empirical-'.length))
    : report.scheduleKind === 'operational-six' ? nativeOperationalSchedule() : nativeProfileSchedule(), 'ChangedExperimentSchedule');
  assert(report.observations.length <= 18);
  const fixture = retainedCase(workloads[2], 'text-1024', 1000);
  assert.equal(report.caseId, fixture.id);
  assert.deepEqual(report.dataStatistics.expectedOutput, fixture.identity(), 'IndependentExpectedOutputMismatch');
  for (const [index, item] of report.observations.entries()) {
    validateLocalObservation(item);
    const step = report.schedule[index];
    assert.equal(item.id, `trial-${index}`); assert.equal(item.round, step.round);
    assert.equal(item.conditions.captureMode, step.mode);
    assert.equal(item.conditions.realization, step.realization);
    if (report.scheduleKind.startsWith('empirical-') && item.outcome === 'succeeded') {
      const rawEvidence = item.rawEvidence!, empirical = item.empirical!, mapping = item.mapping!;
      assert.deepEqual(item.intervention,{phase:report.scheduleKind.slice('empirical-'.length),arm:step.arm});
      const child=join(directory,item.id), stdout=await boundedRead(join(child,'native-stdout.log'),captureLimitBytes);
      const stderr=await boundedRead(join(child,'native-stderr.log'),captureLimitBytes);
      assert.equal(profileDigest(stdout),rawEvidence.stdoutDigest,'EmpiricalOriginalStreamMismatch');
      assert.equal(profileDigest(stderr),rawEvidence.stderrDigest,'EmpiricalOriginalStreamMismatch');
      assert.equal(stdout.length,rawEvidence.stdoutBytes);assert.equal(stderr.length,rawEvidence.stderrBytes);
      assert(Number.isFinite(rawEvidence.recordingAndDigestMs)&&rawEvidence.recordingAndDigestMs>=0,'MissingEmpiricalRecordingCost');
      assert(Number.isFinite(empirical.templatePreparationMs)&&empirical.templatePreparationMs>=0,'MissingEmpiricalTemplateCost');
      const terminal: NativeTerminal = JSON.parse(stdout.toString('utf8').trim().split('\n').at(-1)!);
      assert.equal(terminal.rows_cid,fixture.identity().rowsCid);assert.deepEqual(terminal.usage,mapping.finalUsage);
      const owner=admitNativeOwnerObservations(nativeOwnerObservations(stdout.toString('utf8')),
        mapping.holdings,mapping.choices.map(choice=>choice.name),terminal.usage,
        managedCaseLedgerLimits(fixture).retained_bytes);
      assert.deepEqual(owner.observations.choices,mapping.choices);assert.deepEqual(owner.attempts,mapping.attempts);
      assert.deepEqual(owner.observations.candidates,mapping.candidateProjections);
    }
    assert.equal(item.conditions.runtimeRevision, report.revision);
    assert.equal(item.conditions.binaryDigest, report.binaryDigest);
    assert.equal(item.conditions.instrumentationRevision, report.instrumentationRevision);
    const child = join(directory, item.id);
    const bytes = await boundedRead(join(child, 'observation.json'), captureLimitBytes);
    assert.equal(profileDigest(bytes), item.originalRecordDigest, 'OriginalObservationMismatch');
    const original: unknown = JSON.parse(bytes.toString('utf8'));
    const projected = structuredClone(item); delete projected.originalRecordDigest;
    projected.metrics.recordingMs = null; projected.metrics.observedEndToEndMs = null;
    assert.deepEqual(original, projected, 'ObservationProjectionMismatch');
    if (item.capture.status === 'complete') {
      const files = item.capture.files!;
      const expected = step.mode === 'metadata-only' && !item.capture.failureDiagnostic ? ['capture-metadata.json']
        : ['capture-metadata.json', 'stdout.log', 'stderr.log'];
      assert.deepEqual(files.map(file => file.path), expected, 'CaptureMemberMismatch');
      assert(item.capture.bytes! <= captureLimitBytes);
      let total = 0; const contents = new Map<string, string>();
      for (const file of files) {
        const raw = await boundedRead(join(child, file.path), captureLimitBytes);
        assert.equal(raw.length, file.bytes); assert.equal(profileDigest(raw), file.digest, 'CaptureDigestMismatch');
        total += raw.length; contents.set(file.path, raw.toString('utf8'));
      }
      assert.equal(total, item.capture.bytes);
      const metadata: {actualRowsCid?: string; expectedRowsCid?: string; candidates?: unknown; choices?: unknown} =
        JSON.parse(contents.get('capture-metadata.json')!);
      if (item.outcome !== 'succeeded') {
        assert.equal(item.capture.failureDiagnostic, true);
        assert.deepEqual(metadata, item.failure);
        continue;
      }
      const mapping = item.mapping!;
      assert.equal(metadata.actualRowsCid, fixture.identity().rowsCid);
      assert.equal(metadata.expectedRowsCid, fixture.identity().rowsCid);
      assert.deepEqual(metadata.candidates, mapping.candidateProjections);
      assert.deepEqual(metadata.choices, mapping.choices);
      assert.equal(profileDigest(metadata.candidates), item.candidateSnapshotDigest);
      if (step.mode === 'evidence-enabled') {
        const stdout = contents.get('stdout.log')!;
        const terminal: NativeTerminal = JSON.parse(stdout.trim().split('\n').at(-1)!);
        assert.equal(terminal.rows_cid, fixture.identity().rowsCid);
        assert.deepEqual(terminal.usage, mapping.finalUsage);
        const owner = admitNativeOwnerObservations(nativeOwnerObservations(stdout),
          mapping.holdings, mapping.choices.map(choice => choice.name), terminal.usage,
          managedCaseLedgerLimits(fixture).retained_bytes);
        assert.deepEqual(owner.attempts, mapping.attempts);
        assert.deepEqual(owner.observations.candidates, metadata.candidates);
        assert.deepEqual(owner.observations.choices, metadata.choices);
      }
    }
  }
  const profiles = aggregateLocalProfiles(report.observations,
    {now, maxAgeMs, minimumSamples: report.freshnessPolicy.minimumSamples});
  return {revision: report.revision, reportDigest: profileDigest(reportBytes), executions: report.observations.length,
    profiles, overhead: describeObservationOverhead(report.observations),
    readbackAndAggregationMs: performance.now() - started,
    scope: 'offline local readback; no Actions provenance or empirical planner admission'};
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  assert.equal(process.argv.length, 3, 'ExpectedLocalProfileDirectory');
  console.log(JSON.stringify(await readLocalNativeProfile(resolve(process.argv[2])), null, 2));
}
