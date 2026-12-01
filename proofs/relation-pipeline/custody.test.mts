import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { hash, snapshot } from './inventory.mjs';
import { generatedObservers } from './capacity/instrument.mjs';
import { auditCustody, auditCustodyMutations, custodyInput, custodyCleanupStep, custodyOverlay, custodyDirectory } from './capacity/parent-control/custody.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
function fixture(target: Parameters<typeof auditCustody>[1] = 'js', mode: Parameters<typeof auditCustody>[2] = 'normal') {
  const entries = new Map<string, Buffer>();
  const read = (path: string) => entries.get(path) ?? readFileSync(join(root, path));
  const current = snapshot(root);
  const { overlay, fixture: sourceFixture, variable } = custodyOverlay(read, mode);
  const overlays = Object.fromEntries(Object.entries({ ...generatedObservers, ...overlay }).map(([p, code]) => [p, hash(code)]));
  const sources = { ...current.sources, ...overlays };
  const exact = Object.fromEntries(Object.keys(sources).sort().map(p => [p, sources[p]]));
  const observation = { executionCapacity: 100, before: 100, after: 100, workBefore: 6, workAfter: 6 };
  if (mode === 'success') Object.assign(observation, { before: 16484, after: 16484,
    beforeFinalization: 100, afterFinalization: 16484, heldAtCompletion: 40, unusedRetentionAtCompletion: 0 });
  const cleanupStep = mode === 'success' ? 2 : 1;
  const child = `ACTQL_CUSTODY_CLEANUP:${cleanupStep}:before\nACTQL_CUSTODY_CLEANUP:${cleanupStep}:after\n`;
  // The eligible chain has already reclaimed intermediate DISTINCT scratch
  // before successful finalization. It cannot stand in for final-owner cleanup.
  const earlier = mode === 'success' ? '"event":"before-cleanup"\n"event":"after-cleanup"\n' : '';
  const stage = mode === 'success' ? 'ACTQL_CUSTODY_STAGE:after-completion-before-cleanup\n' :
    'ACTQL_CUSTODY_STAGE:after-settlement-before-cleanup\n';
  const log = 'ACTQL_CUSTODY_CHAIN:started\n' + earlier +
    (mode === 'success' ? 'ACTQL_CUSTODY_FINALIZATION:before\n' +
      'ACTQL_CUSTODY_WORKSPACE:{"slotPeak":1,"initialSlots":0,"logicalPeak":0,"initialLive":0,"textPeak":0,"retained":0,"extra":256,"funded":0,"ceiling":32768,"metered":1,"preferred":16384}\n' +
      'ACTQL_CUSTODY_DRIVER_GROWTH:{"base":100,"workingBefore":0,"working":16384,"metadata":0,"transport":0,"imported":0,"scratch":16484}\n' +
      'ACTQL_CUSTODY_TASK_GROWTH:{"task":0,"before":100,"after":16484,"extra":16384,"scratchAfter":16484}\n' +
      'ACTQL_CUSTODY_FINALIZATION:after\n' +
      'ACTQL_CUSTODY_STAGE:before-success-settlement\nACTQL_CUSTODY_RETRY:false\n' : '') +
    stage + (mode === 'normal' ? child :
    (mode === 'pending' ? 'ACTQL_CUSTODY_RETRY:false\n' : '') + 'ACTQL_CUSTODY_RETRY:error\n' + child) +
    `ACTQL_CUSTODY:${JSON.stringify(observation)}\nTotal tests: 1, passed: 1, failed: 0.\n`;
  const binary = Buffer.from(`synthetic audit-unit-test artifact for ${target}`), digest = hash(binary);
  const artifact = `_build/${target}/debug/test/query_integration/query_integration.whitebox_test.${{ js: 'js', wasm: 'wasm', native: 'exe' }[target]}`;
  const archive = `${custodyDirectory}/binaries/${digest}`;
  entries.set('test-input.json', Buffer.from(JSON.stringify(custodyInput())));
  entries.set('test-fixture.mbt', Buffer.from(overlay[sourceFixture]));
  entries.set('test.log', Buffer.from(log)); entries.set(archive, binary);
  const report: Parameters<typeof auditCustody>[0] = { version: 'actql-relation-custody/0.1', target, mode, source: current,
    toolchain: JSON.parse(read('toolchain.json') as unknown as string), overlays,
    executedSource: { sources: exact, digest: hash(JSON.stringify(exact)) },
    command: ['moon', 'test', sourceFixture, '--target', target, '--deny-warn'], exit: 0,
    inputVariable: variable, inputPath: 'test-input.json', fixturePath: 'test-fixture.mbt',
    inputDigest: hash(JSON.stringify(custodyInput().program)), logPath: 'test.log', logDigest: hash(log),
    artifacts: { [artifact]: digest }, archives: { [artifact]: archive }, observation,
    physicalGcCompletion: false, completeAllocationUpper: false, prematureReleaseCandidate: false };
  return { report, current, read, entries };
}
for (const target of ['js', 'wasm', 'native'] as const) for (const mode of ['normal', 'pending', 'success'] as const) {
  test(`custody auditor accepts internally bound ${target}/${mode} records`, () => {
    const f = fixture(target, mode);
    assert.equal(auditCustody(f.report, target, mode, f.current, f.read).target, target);
  });
}
for (const target of ['js', 'wasm'] as const) {
  test(`custody auditor rejects a whole consistent native record requested as ${target}`, () => {
    const f = fixture('native');
    assert.throws(() => auditCustody(f.report, target, 'normal', f.current, f.read), /target differs/);
  });
}
test('custody auditor rejects a normal record requested for false/error cleanup', () => {
  const f = fixture();
  assert.throws(() => auditCustody(f.report, 'js', 'pending', f.current, f.read), /mode differs/);
});
test('custody auditor rejects cancellation evidence requested for successful completion', () => {
  const f = fixture();
  assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read), /mode differs/);
});
for (const [name, patch] of [['premature scratch credit', { after: 0 }],
  ['missing accepted holding', { heldAtCompletion: 0 }],
  ['unused retention kept after completion', { unusedRetentionAtCompletion: 1 }]]) {
  test(`successful completion evidence rejects ${name} with a consistent log`, () => {
    const f = fixture('js', 'success');
    const before = JSON.stringify(f.report.observation);
    Object.assign(f.report.observation, patch);
    const log = f.read('test.log').toString().replace(before, JSON.stringify(f.report.observation));
    f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
    assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read));
  });
}
for (const [name, mutate] of [
  ['missing success-time pending observation', log => log.replace('ACTQL_CUSTODY_RETRY:false\n', '')],
  ['cleanup succeeded before completion while scratch remains pending', log => {
    const child = 'ACTQL_CUSTODY_CLEANUP:2:before\nACTQL_CUSTODY_CLEANUP:2:after\n';
    return log.replace(child, '').replace('ACTQL_CUSTODY_RETRY:false\n', child);
  }],
  ['pending observation moved to explicit retry', log => log.replace('ACTQL_CUSTODY_RETRY:false\n', '')
    .replace('ACTQL_CUSTODY_RETRY:error\n', 'ACTQL_CUSTODY_RETRY:false\nACTQL_CUSTODY_RETRY:error\n')],
] satisfies [string, (log: string) => string][]) test(`successful completion custody rejects ${name}`, () => {
  const f = fixture('js', 'success'), log = mutate(f.read('test.log').toString());
  f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read));
});
for (const [name, mutate] of [
  ['unconditional byte claim', f => { f.report.completeAllocationUpper = true; }],
  ['cleanup polled during settlement', f => {
    const stage = 'ACTQL_CUSTODY_STAGE:after-settlement-before-cleanup\n';
    const child = 'ACTQL_CUSTODY_CLEANUP:1:before\nACTQL_CUSTODY_CLEANUP:1:after\n';
    const log = f.read('test.log').toString().replace(stage + child, child + stage);
    f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  }],
  ['missing actual chain', f => {
    const log = f.read('test.log').toString().replace('ACTQL_CUSTODY_CHAIN:started\n', '');
    f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  }],
  ['provider source drift', f => { f.report.executedSource.sources['src/connectors/local/selected_relation_provider.mbt'] = '0'.repeat(64); }],
  ['detached fixture', f => { f.entries.set('test-fixture.mbt', Buffer.from('test "unrelated" {}')); }],
  ['different operation domain', f => {
    const input = custodyInput(); input.case.steps[0].op = 'select';
    f.entries.set('test-input.json', Buffer.from(JSON.stringify(input)));
  }],
] satisfies [string, (value: ReturnType<typeof fixture>) => void][]) {
  test(`custody auditor rejects ${name}`, () => {
    const f = fixture(); mutate(f);
    assert.throws(() => auditCustody(f.report, 'js', 'normal', f.current, f.read));
  });
}

function mutationFixture() {
  const entries = new Map<string, Buffer>();
  const read = (path: string) => entries.get(path) ?? readFileSync(join(root, path));
  const current = snapshot(root);
  const site = 'src/physical_strategy_host/task_execution.mbt', code = read(site).toString();
  const variants = [
    { name: 'drop-installed-scratch-release-condition', mode: 'normal',
      before: '(execution.hooks.unwrap().scratch_released)()', after: 'physical_equal(execution, execution)' },
    { name: 'settle-success-before-scratch-release', mode: 'success',
      before: 'if task_execution_scratch_released(execution) {', after: 'if true {' },
  ];
  const records = variants.map((v, i) => {
    assert.equal(code.split(v.before).length, 2);
    const sources = { ...current.sources, [site]: hash(code.replace(v.before, v.after)) };
    const logPath = `mutation-${i}.log`, log = 'Scratch credited before child cleanup';
    entries.set(logPath, Buffer.from(log));
    return { name: v.name, mode: v.mode, target: 'js', site, beforeDigest: hash(code),
      source: { sources, digest: hash(JSON.stringify(sources)) }, exit: 1, logPath, logDigest: hash(log) };
  });
  return { records, current, read, entries };
}
test('custody mutation audit binds both distinct product sites and cleanup modes', () => {
  const f = mutationFixture(); auditCustodyMutations(f.records, f.current, f.read);
});
for (const [name, patch] of [
  ['missing successful completion mutation', f => { f.records.pop(); }],
  ['whole cancellation record relabeled as successful completion', f => {
    f.records[1] = { ...f.records[0], name: f.records[1].name, mode: 'success' };
  }],
  ['unrelated execution failure', f => {
    const log = 'Compilation failed';
    f.entries.set(f.records[1].logPath, Buffer.from(log)); f.records[1].logDigest = hash(log);
  }],
  ['normal success counted as mutation detection', f => { f.records[1].exit = 0; }],
] satisfies [string, (value: ReturnType<typeof mutationFixture>) => void][]) test(`custody mutation audit rejects ${name}`, () => {
  const f = mutationFixture(); patch(f);
  assert.throws(() => auditCustodyMutations(f.records, f.current, f.read));
});

test('custody modes select the checked cancellation and final-completion owners', () => {
  assert.equal(custodyCleanupStep('normal'), 1);
  assert.equal(custodyCleanupStep('pending'), 1);
  assert.equal(custodyCleanupStep('success'), 2);
  const read = (path: string) => readFileSync(join(root, path));
  const selected = 'src/connectors/local/selected_relation_provider.mbt';
  for (const [mode, step] of [['normal', 1], ['pending', 1], ['success', 2]] as const) {
    const {overlay,fixture: path}=custodyOverlay(read, mode);
    const code = overlay[selected];
    // The corpus's three-field output is independent of its two-column import
    // frame. Reuse the existing Task output/schema profile without widening
    // the input frame or bypassing the explicit schema admission.
    assert.equal(custodyInput().program.stages[0].results.r.fields.length,3);
    assert.match(overlay[path], /configure_local_managed_test_inputs\(\s*installed,[\s\S]*?wire: retained_attempt_wire_limits\(\),[\s\S]*?max_batch_bytes: 64,[\s\S]*?\n    limits,\n  \)/);
    assert.match(overlay[path], /configure_local_managed_test_output\(installed, limits\)/);
    assert(code.includes(`if step == ${step} {`));
    assert(code.includes(`if step == ${step} && reclaimed.val {`));
    assert.equal(code.split('ACTQL_CUSTODY_CHAIN:started').length, 2);
    assert.equal(code.split('custody_started_children.val += 1').length, 3);
  }
});
for (const [name, change] of [
  ['cleanup of another checked child', log => log.replaceAll('ACTQL_CUSTODY_CLEANUP:2:', 'ACTQL_CUSTODY_CLEANUP:1:')],
  ['only intermediate DISTINCT cleanup', log => log.replaceAll(/ACTQL_CUSTODY_CLEANUP:2:(?:before|after)\n/g, '')],
  ['duplicate selected cleanup', log => log.replace('ACTQL_CUSTODY_CLEANUP:2:before\n',
    'ACTQL_CUSTODY_CLEANUP:2:before\nACTQL_CUSTODY_CLEANUP:2:before\n')],
] satisfies [string, (log: string) => string][]) test(`successful custody refuses ${name} even with a consistent log digest`, () => {
  const f = fixture('js', 'success'), log = change(f.read('test.log').toString());
  f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read));
});


for (const [name, mutate] of [
  ['missing same-Task resize', log => log.replace(/^ACTQL_CUSTODY_TASK_GROWTH:.*\n/m, '')],
  ['another Task resize', log => log.replace('"task":0', '"task":1')],
  ['incorrect workspace price', log => log.replace('"extra":256', '"extra":255')],
  ['incorrect common page quote', log => log.replace('"preferred":16384', '"preferred":16383')],
  ['detached driver request', log => log.replace('"working":16384', '"working":16385')],
  ['detached reservation before growth', log => log.replace('"before":100,"after":16484', '"before":99,"after":16483')],
  ['resize outside finalization', log => {
    const row = log.match(/^ACTQL_CUSTODY_TASK_GROWTH:.*\n/m)![0];
    return row + log.replace(row, '');
  }],
  ['duplicated constructor resize', log => log.replace(/^(ACTQL_CUSTODY_TASK_GROWTH:.*\n)/m, '$1$1')],
  ['missing workspace constructor', log => log.replace(/^ACTQL_CUSTODY_WORKSPACE:.*\n/m, '')],
  ['missing driver constructor', log => log.replace(/^ACTQL_CUSTODY_DRIVER_GROWTH:.*\n/m, '')],
  ['different workspace debt', log => log.replace('"metadata":0', '"metadata":1')],
  ['missing constructor boundary', log => log.replace('ACTQL_CUSTODY_FINALIZATION:before\n', '')],
] satisfies [string, (log: string) => string][]) test(`successful custody rejects ${name} with a recomputed log digest`, () => {
  const f = fixture('js', 'success'), log = mutate(f.read('test.log').toString());
  f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read));
});
for (const [name, patch] of [
  ['unexplained growth before constructor', { beforeFinalization: 101 }],
  ['unexplained final reservation', { before: 16485, after: 16485, afterFinalization: 16485 }],
]) test(`successful custody rejects ${name} with consistent observation and digest`, () => {
  const f = fixture('js', 'success'), original = JSON.stringify(f.report.observation);
  Object.assign(f.report.observation, patch);
  const log = f.read('test.log').toString().replace(original, JSON.stringify(f.report.observation));
  f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read));
});
test('successful custody rejects a false page quote even when all growth totals agree', () => {
  const f = fixture('js', 'success'), original = JSON.stringify(f.report.observation);
  Object.assign(f.report.observation, { before: 8292, after: 8292, afterFinalization: 8292 });
  const log = f.read('test.log').toString().replace(original, JSON.stringify(f.report.observation))
    .replaceAll('16384', '8192').replaceAll('16484', '8292');
  f.entries.set('test.log', Buffer.from(log)); f.report.logDigest = hash(log);
  assert.throws(() => auditCustody(f.report, 'js', 'success', f.current, f.read), /common page quote/);
});
