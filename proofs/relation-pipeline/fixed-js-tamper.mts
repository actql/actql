import assert from 'node:assert/strict';
import {hash} from './inventory.mjs';
import {validateFixedJsReport, type FixedJsContext, type FixedJsReport} from './fixed-js-replay.mjs';

type Payload = {report: FixedJsReport; files: Record<string, string>};

// Remove an actually captured defect while keeping the altered copy's receipt,
// input and compiled-boundary digests consistent. The independent anchor still
// must refuse it; a successful log or killed label cannot replace detection.
export function eraseFixedJsDetection(payload: Payload): void {
  const result = payload.report.results[0], execution = result.executions[0], run = execution.receipt;
  const observed = {...structuredClone(result.healthy.js!), id: run.cases[0].id};
  run.cases[0].observation = observed; result.replay.js = observed;
  const {rows: _derivedRows, tableRows, faults: _faults, ...raw} = observed;
  const log = payload.files[run.logPath].split('\n')
    .filter(line => !line.startsWith('ACTQL_PIPELINE_FAULT:'))
    .map(line => line.startsWith('ACTQL_PIPELINE:') ? `ACTQL_PIPELINE:${JSON.stringify({...raw, rows: tableRows})}` : line).join('\n');
  payload.files[run.logPath] = log; run.logDigest = hash(log);
  execution.digest = hash(JSON.stringify(run));
  payload.files[execution.path] = `${JSON.stringify(run, null, 2)}\n`;
}

export function verifyFixedJsTamperRefusals(payload: Payload, context: FixedJsContext): string[] {
  const rejected = [];
  for (const [name, alter] of [
    ['missing-execution', p => p.report.results[0].executions.pop()],
    ['missing-restoration', p => Reflect.deleteProperty(p.report.results[0], 'postRestore')],
    ['wrong-target', p => Object.assign(p.report.action!, {target: 'native'})],
    ['changed-phase', p => Reflect.set(p.report.action!.phases, 0, 'pristine')],
    ['changed-owner', p => p.report.workspaces.mutable.id = 'another-owner'],
    ['old-restoration-owner', p => p.report.restorationOwner.id = p.report.workspaces.mutable.id],
    ['changed-source', p => p.report.source.digest = '0'.repeat(64)],
    ['changed-log', p => p.files[p.report.results[0].executions[0].receipt.logPath] += 'changed'],
    ['changed-input', p => p.files[p.report.results[0].executions[0].receipt.inputPath] = '[]'],
    ['changed-program', p => p.report.results[0].executions[0].receipt.cases[0].program.source = '[]'],
    ['replaced-anchor', p => Object.assign(p.report.results[0].anchor, {usedPort: 99})],
    ['erased-detection', eraseFixedJsDetection],
    ['reuse-promotion', p => Object.assign(p.report, {reuseAuthorized: true})],
  ] satisfies [string, (candidate: Payload) => unknown][]) {
    const changed = structuredClone(payload); alter(changed);
    assert.notDeepEqual(changed, payload, `Tamper fixture made no change: ${name}`);
    assert.throws(() => validateFixedJsReport({report: changed.report, files: changed.files, ...context}), name);
    rejected.push(name);
  }
  return rejected;
}
