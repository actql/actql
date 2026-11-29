import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { auditRevisionReport, auditDiagnosticReport, renderRevisionReport } from './report-revision-comparison.mjs';
import type {RevisionReport} from './report-revision-comparison.mjs';
import { revisionCells, supplementalRevisionCells, diagnosticRevisionCells, revisionPairs, regressionMetric } from './revision-regression-support.mjs';

const manifest: Parameters<typeof revisionCells>[0] = JSON.parse(readFileSync(
  new URL('../benchmarks/local-relation/columnar-experiment.json', import.meta.url), 'utf8'));
function fixture() {
  const raw = new Map<string, string>();
  const report: RevisionReport = {
    status: 'complete', matrix_gate: 'within_tolerance', host: { platform: 'darwin' },
    sources: { baseline: { commit: 'before' }, candidate: { commit: 'after' } },
    samples: [], decisions: [],
  };
  const metrics = ['time', 'rss'].map(m => regressionMetric(Array(7).fill(100), Array(7).fill(100), m));
  for (const cell of [...revisionCells(manifest), ...supplementalRevisionCells()]) {
    report.decisions.push({ id: cell.id, screening: metrics, metrics });
    for (const expected of revisionPairs(cell)) {
      const measurement = {
        kind: cell.mode === 'prepared' ? 'prepared-layout-sample' : 'layout-sample',
        candidate: 'A', rows: cell.rows, columns: cell.columns,
        same_keys: cell.same_keys, ...('case_id' in cell && cell.case_id ? { case_id: cell.case_id } : {}),
        ...(cell.mode === 'prepared'
          ? { reused_input: true, fresh_budgets: true, operation_us: 100, warmup_operation_us: 100 }
          : { disposal_included: true, phases_us: [10, 10, 10, 10, 10], end_to_end_us: 100 }),
      };
      const name = `${report.samples.length}-${expected.revision}-${cell.target}`;
      raw.set(name + '.stdout', JSON.stringify(measurement) + '\n' + JSON.stringify({
        type: 'result', file: 'sequence_profile_wbtest.mbt', index: 0, message: '',
      }));
      raw.set(name + '.stderr', '100 maximum resident set size\n');
      report.samples.push({ ...expected, raw: name, measurement, peak_rss_bytes: 100, process_wall_ms: 1 });
    }
  }
  return { report, raw, read: (path: string) => {
    const content = raw.get(path);
    assert.ok(content !== undefined);
    return content;
  } };
}

test('full matrix is independently reconstructed from successful raw assertions', () => {
  const f = fixture();
  const decisions = auditRevisionReport(f.report, manifest, f.read);
  assert.equal(decisions.length, 136);
  assert.equal(f.report.samples.length, 1904);
  assert.match(renderRevisionReport(f.report, decisions), /1904 measured processes/);
});

test('diagnostic evidence requires its exact subset and cannot pass the full gate', () => {
  const f = fixture();
  const ids = new Set(diagnosticRevisionCells(manifest).map(c => c.id));
  f.report.scope = 'bounded representative diagnostic; not full-matrix gate';
  f.report.matrix_gate = 'not_evaluated';
  f.report.samples = f.report.samples.filter(s => ids.has(s.id));
  f.report.decisions = f.report.decisions.filter(d => ids.has(d.id));
  assert.equal(auditDiagnosticReport(f.report, manifest, f.read).length, 16);
  assert.throws(() => auditRevisionReport(f.report, manifest, f.read));
  f.report.decisions.pop();
  assert.throws(() => auditDiagnosticReport(f.report, manifest, f.read));
});

test('partial and smoke reports cannot become regression evidence', () => {
  const edits: ((report: RevisionReport) => unknown)[] = [r => { r.status = 'running'; }, r => { r.status = 'stopped'; }, r => { r.matrix_gate = 'not_evaluated'; },
    r => { r.decisions.pop(); }];
  for (const edit of edits) {
    const f = fixture(); edit(f.report);
    assert.throws(() => auditRevisionReport(f.report, manifest, f.read));
  }
});

test('missing raw success, RSS tampering and changed stored timing are rejected', () => {
  const edits: ((value: ReturnType<typeof fixture>) => unknown)[] = [
    f => f.raw.set(f.report.samples[0].raw + '.stdout', JSON.stringify(f.report.samples[0].measurement)),
    f => { f.report.samples[0].peak_rss_bytes++; },
    f => {
      const measurement = f.report.samples[0].measurement;
      assert.ok(measurement.end_to_end_us !== undefined);
      measurement.end_to_end_us++;
    },
    f => { f.report.samples[0].raw = '../outside'; },
    f => { f.report.samples[0].revision = 'candidate'; },
  ];
  for (const edit of edits) {
    const f = fixture(); edit(f);
    assert.throws(() => auditRevisionReport(f.report, manifest, f.read));
  }
});
