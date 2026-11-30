import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
// The ordinary chain proof-check imports this file. Keep real child/source
// custody and interruption refusals beside the existing recipe observations.
import '../bounded-session/mutation-command.test.mjs';
import '../bounded-session/mutation-detection.test.mjs';
import {retirementCases, selectCases, retirementWitness, requireRetirementDetection, requireNormalLifetime} from './mutation-retirement.mjs';
const root = new URL('../../', import.meta.url);
const read = (path: string) => readFileSync(new URL(path, root), 'utf8');
const old = ['reset-consumed-budget','omit-handoff-accounting','fresh-budget-for-next-child','cleanup-reenters-advance','handoff-failure-drops-children','pending-cleanup-reported-complete','cancel-not-forwarded-to-session','row-adapter-cumulative-as-delta','premature-chain-terminal'].map(id => [id] as const);
const all = [...old, ...retirementCases];
test('default mutation plan retains nine original and all three retirement obligations', () => {
  assert.deepEqual(selectCases(all, []), all);
  assert.deepEqual(selectCases(all, ['all']), all);
  for (const [id] of old) assert(read('proofs/relation-chain/mutations.mjs').includes(`['${id}',`));
});
test('explicit local retirement selection cannot become an empty or partial campaign', () => {
  assert.deepEqual(selectCases(all, ['retirement']), retirementCases);
  for (const args of [['unknown'], ['retirement','extra']]) assert.throws(() => selectCases(all,args));
  assert.throws(() => selectCases(all.slice(0,-1),['retirement']));
  assert.throws(() => selectCases([...all,all[0]],[]));
});
for (const recipe of retirementCases) test(`recipe and assertion use current authored source: ${recipe[0]}`, () => {
  assert.equal(read(recipe[1]).split(recipe[2]).length, 2);
  assert(retirementWitness(recipe, read(recipe[4])).line > 0);
});
const witness = retirementWitness(retirementCases[0], read(retirementCases[0][4]));
const output = `[actql/actql] test connectors/local/relation_chain_lifetime_wbtest.mbt:258 ("${witness.test}") failed: ${witness.suite}:${witness.line}:3-1:2@actql/actql FAILED: 0 is not 1\nTotal tests: 1, passed: 0, failed: 1.\n`;
test('controlled expected assertion record admits exact case and source location', () => {
  requireRetirementDetection({status:1},output,witness);
});
for(const [label,result,text] of [
  ['compile failure',{status:1},`Error: [3001] invalid source\n${output}`],
  ['timeout',{status:null,error:new Error('timeout')},output],
  ['signal',{status:null,signal:'SIGTERM'},output],
  ['zero execution',{status:1},output.replace('Total tests: 1, passed: 0, failed: 1.','Total tests: 0, passed: 0, failed: 0.')],
  ['unrelated assertion',{status:1},output.replace(`${witness.suite}:${witness.line}:`,`${witness.suite}:${witness.line+1}:`)],
  ['unwrap failure',{status:1},output.replace('FAILED:','panicked:')],
  ['successful process',{status:0},output],
] as const) test(`controlled retirement observation refuses ${label}`,()=>assert.throws(()=>requireRetirementDetection(result,text,witness)));

const normalFixture = read(retirementCases[0][4]);
// Synthetic validator inputs only. The real caller executes the entire Moon
// fixture and binds its immutable Source snapshot before and after execution.
const normalOutput = 'Total tests: 12, passed: 12, failed: 0.\n';
test('normal lifetime accepts current witnesses and actual successful totals', () => {
  assert.equal(requireNormalLifetime({status: 0}, normalOutput, normalFixture), 12);
  assert.equal(requireNormalLifetime({status: 0}, 'Total tests: 17, passed: 17, failed: 0.\n', normalFixture), 17);
});
test('normal lifetime tolerates unrelated label comments and added cases', () => {
  const changed = normalFixture.replace('reclaimed bounded chain does not fund an unused generic measurement forest',
    'same finite operation under a different presentation') + '\n// harmless note\ntest "extra independent case" { assert_true(true) }\n';
  assert.notEqual(changed, normalFixture);
  assert.equal(requireNormalLifetime({status: 0}, normalOutput, changed), 12);
});
for (const [label, fixture] of [
  ['missing required test', normalFixture.replace(`test "${retirementCases[0][5]}" {`, 'fn missing_case() {')],
  ['duplicate required test', normalFixture + `\ntest "${retirementCases[0][5]}" {}\n`],
  ['missing intended assertion', normalFixture.replace(retirementCases[0][6], 'assert_eq(unrelated, 1)')],
] as const) test(`normal lifetime refuses ${label}`, () => {
  assert.throws(() => requireNormalLifetime({status: 0}, normalOutput, fixture));
});
for (const [label, result, output] of [
  ['zero', {status: 0}, 'Total tests: 0, passed: 0, failed: 0.'],
  ['required witnesses omitted', {status: 0}, 'Total tests: 1, passed: 1, failed: 0.'],
  ['missing summary', {status: 0}, ''],
  ['duplicate summary', {status: 0}, normalOutput.repeat(2)],
  ['inconsistent count', {status: 0}, 'Total tests: 12, passed: 11, failed: 0.'],
  ['failed case', {status: 1}, 'Total tests: 12, passed: 11, failed: 1.'],
  ['compile failure', {status: 0}, 'Error: [3001] invalid source\n' + normalOutput],
  ['process error', {status: 0, error: new Error('failed')}, normalOutput],
  ['signal', {status: 0, signal: 'SIGTERM'}, normalOutput],
] as const) test(`normal lifetime refuses ${label}`, () => {
  assert.throws(() => requireNormalLifetime(result, output, normalFixture));
});
