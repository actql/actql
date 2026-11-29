// Audit one completed measurement subset; never authorize a product migration.
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { resolve, dirname, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { additionalSchedule, legacySchedule } from './layout-measurement-support.mjs';
import { pairedSummary, bootstrapMethod } from './layout-statistics.mjs';

type Manifest = Parameters<typeof additionalSchedule>[0];
type Sample = {
  case_id?: string; case_index: number; candidate: string; repeat: number; rows: number; columns: number;
  same_keys?: boolean; process_wall_ms: number; peak_rss_bytes: number;
  kind: string; reused_input?: boolean; fresh_budgets?: boolean; operation_us?: number;
  warmup_operation_us?: number; disposal_included?: boolean; end_to_end_us?: number; phases_us?: number[];
};
type Report = {
  status: string; measured_repetitions: number; warmups: number; manifest_sha256: string;
  working_tree_status: string; source_commit: string; source_tree_sha256: string;
  script_sha256: string; host: unknown; compiler: string;
  targets: {target: string; artifact_sha256: string; samples: Sample[]}[];
};
function positive(value: unknown): value is number {
  return typeof value === 'number' && Number.isFinite(value) && value > 0;
}

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.chdir(root);
const [mode, path, outputPath] = process.argv.slice(2);
if (![4, 5].includes(process.argv.length) || !['additional', 'legacy', 'prepared', 'prepared-legacy'].includes(mode)) {
  throw new Error('Usage: summarize-layout-report.mjs additional|legacy|prepared|prepared-legacy REPORT.json [SUMMARY.json under _build]');
}
const prepared = mode.startsWith('prepared');
const additional = mode === 'additional' || mode === 'prepared';
const bytes = readFileSync(path);
const report: Report = JSON.parse(bytes.toString('utf8'));
const hash = (input: Buffer) => createHash('sha256').update(input).digest('hex');
const manifestBytes = readFileSync('benchmarks/local-relation/columnar-experiment.json');
const manifest: Manifest = JSON.parse(manifestBytes.toString('utf8'));
if (report.status !== 'complete' || report.measured_repetitions !== 7 || report.warmups !== 1 ||
    report.manifest_sha256 !== hash(manifestBytes) || report.working_tree_status !== '' ||
    !/^[a-f0-9]{40}$/.test(report.source_commit) ||
    !/^[a-f0-9]{64}$/.test(report.source_tree_sha256) ||
    !Array.isArray(report.targets) || report.targets.map(t => t.target).join() !== 'native,js,wasm') {
  throw new Error('Incomplete, unpaired, dirty or incompatible measurement provenance');
}
// Verify the complete recorded source tree against its own commit, not HEAD.
// This also permits later benchmark-only work without relabeling old binaries.
const paths = ['src', 'scripts', 'spec', 'vendor', 'moon.mod', 'moon.mod.json',
  'moon.lock', 'toolchain.json', 'benchmarks/local-relation/columnar-experiment.json'];
const gitOutputLimit = 100 * 1024 * 1024;
const entries = execFileSync('git', ['ls-tree', '-r', '--long', '-z', report.source_commit, '--', ...paths],
  {maxBuffer: gitOutputLimit})
  .toString('utf8').split('\0').filter(Boolean).map(line => {
    const entry = /^[0-7]+ blob ([a-f0-9]{40}) +([0-9]+)\t([^]+)$/u.exec(line);
    if (!entry) throw new Error('Invalid recorded source tree entry');
    const [, oid, extent, file] = entry;
    const size = Number(extent);
    const header = Buffer.from(oid + ' blob ' + extent + '\n');
    if (!Number.isSafeInteger(size) || size + header.length + 1 > gitOutputLimit) {
      throw new Error(`Invalid source blob extent ${file}`);
    }
    return {oid, file, size, header, wireSize: header.length + size + 1};
  }).sort((a, b) => a.file < b.file ? -1 : a.file > b.file ? 1 : 0);
const tree = createHash('sha256');
let next = 0;
while (next < entries.length) {
  const start = next;
  let extent = 0;
  while (next < entries.length && extent + entries[next].wireSize <= gitOutputLimit) {
    extent += entries[next++].wireSize;
  }
  const batch = entries.slice(start, next);
  const blobs = execFileSync('git', ['cat-file', '--batch'], {
    input: batch.map(entry => entry.oid).join('\n') + '\n',
    maxBuffer: gitOutputLimit,
  });
  if (blobs.length !== extent) throw new Error('Invalid recorded source batch extent');
  let offset = 0;
  for (const {file, size, header} of batch) {
    const body = offset + header.length;
    const end = body + size;
    if (!blobs.subarray(offset, body).equals(header) || blobs[end] !== 10) {
      throw new Error(`Invalid source blob ${file}`);
    }
    tree.update(file + '\0').update(blobs.subarray(body, end));
    offset = end + 1;
  }
}
const runner = entries.some(entry => entry.file === 'scripts/measure-layouts.mts')
  ? 'scripts/measure-layouts.mts' : 'scripts/measure-layouts.mjs';
if (tree.digest('hex') !== report.source_tree_sha256 ||
    hash(execFileSync('git', ['show', `${report.source_commit}:${runner}`])) !== report.script_sha256) {
  throw new Error('Recorded source or measurement runner does not match its commit');
}
const summaries = [];
for (const target of report.targets) {
  if (!/^[a-f0-9]{64}$/.test(target.artifact_sha256)) throw new Error('Missing executable identity');
  const schedule = (additional ? additionalSchedule : legacySchedule)(manifest, target.target, false);
  if (!Array.isArray(target.samples) || target.samples.length !== schedule.length) throw new Error('Missing samples');
  for (const [index, expected] of schedule.entries()) {
    const sample = target.samples[index];
    const authored: Partial<Sample> = expected;
    for (const key of ['case_id', 'case_index', 'candidate', 'repeat', 'rows', 'columns'] as const) {
      if (sample[key] !== authored[key]) throw new Error(`Wrong pair/order/shape: ${target.target}/${index}/${key}`);
    }
    // The first prepared additional report omitted this redundant false field;
    // never permit omission for legacy all-equal/all-different fixtures.
    if (!(prepared && additional && sample.same_keys === undefined) && sample.same_keys !== expected.same_keys) {
      throw new Error('Mismatched same-key fixture');
    }
    if (![sample.process_wall_ms, sample.peak_rss_bytes].every(positive) ||
        !Number.isSafeInteger(sample.peak_rss_bytes)) throw new Error('Invalid process measurement');
    if (prepared) {
      if (sample.kind !== 'prepared-layout-sample' || sample.reused_input !== true || sample.fresh_budgets !== true ||
          ![sample.operation_us, sample.warmup_operation_us].every(positive) ||
          'end_to_end_us' in sample || 'phases_us' in sample) throw new Error('Invalid prepared-only scope');
    } else if (sample.kind !== 'layout-sample' || sample.disposal_included !== true ||
        !positive(sample.end_to_end_us) ||
        !Array.isArray(sample.phases_us) || sample.phases_us.length !== 5 ||
        sample.phases_us.some(n => !Number.isFinite(n) || n < 0) ||
        sample.phases_us.reduce((a, b) => a + b, 0) > sample.end_to_end_us + 1) {
      throw new Error('Invalid five-phase enclosing disposal scope');
    }
  }
  for (const index of new Set(schedule.map(s => s.case_index))) {
    const byCandidate = Object.fromEntries(['A', 'B', 'C'].map(candidate =>
      [candidate, target.samples.filter(s => s.case_index === index && s.candidate === candidate)]));
    const first = byCandidate.A[0];
    const metrics = prepared ? ['operation_us', 'peak_rss_bytes'] as const : ['end_to_end_us', 'peak_rss_bytes'] as const;
    for (const candidate of ['B', 'C']) {
      const metricsSummary = Object.fromEntries(metrics.map(metric => {
        const values = (samples: Sample[]) => samples.map(sample => {
          const value = sample[metric];
          if (value === undefined) throw new Error(`Missing admitted measurement: ${metric}`);
          return value;
        });
        return [metric, pairedSummary(values(byCandidate.A), values(byCandidate[candidate]))];
      }));
      const phases = prepared ? undefined : Object.fromEntries(['A', candidate].map(c => [c,
        Array.from({ length: 5 }, (_, phase) => {
          const values = byCandidate[c].map(sample => {
            if (!sample.phases_us) throw new Error('Missing admitted phase measurements');
            return sample.phases_us[phase];
          }).sort((a, b) => a - b);
          return { median_us: values[3], min_us: values[0], max_us: values[6] };
        })]));
      summaries.push({ target: target.target, case_index: index, case_id: first.case_id,
        rows: first.rows, columns: first.columns, same_keys: first.same_keys ?? false,
        candidate, metrics: metricsSummary, phases });
    }
  }
}
const summary = {
  scope: mode, adoption_eligible: false,
  limitation: 'One subset only; prepared operation time/RSS cannot replace enclosing E2E evidence. Apply full semantic, physical and mandatory-matrix checks separately.',
  report_sha256: hash(bytes), source_commit: report.source_commit,
  source_tree_sha256: report.source_tree_sha256, source_files_verified: entries.length,
  manifest_sha256: report.manifest_sha256, host: report.host, compiler: report.compiler,
  method: bootstrapMethod, summaries,
};
const destination = outputPath ?? `_build/layout-measurements/${mode}-summary.json`;
if (!resolve(destination).startsWith(resolve('_build') + sep)) throw new Error('Summaries must remain under ignored _build');
mkdirSync(dirname(resolve(destination)), { recursive: true });
writeFileSync(destination, JSON.stringify(summary, null, 2) + '\n');
console.log(`Validated ${report.targets.reduce((n, t) => n + t.samples.length, 0)} samples; summary: ${destination}; not an adoption gate.`);
