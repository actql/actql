import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';

// Execute the actual entry, handoff and cleanup coordination with explicit
// nominal/physical ports. This does not start a Runtime or prove a Host/FD ACK.
function source(path) {
  const text = readFileSync(new URL(path, import.meta.url), 'utf8');
  return {text, tree: parse(text, {ecmaVersion: 'latest', sourceType: 'module'})};
}
const entry = source('./entry.mjs');
function select(original, predicate) {
  const found = [];
  function visit(node) {
    if (!node || typeof node !== 'object') return;
    if (predicate(node)) found.push(node);
    for (const value of Object.values(node)) {
      for (const child of Array.isArray(value) ? value : [value]) visit(child);
    }
  }
  visit(original.tree);
  assert.equal(found.length, 1);
  return found[0];
}
function fn(original, name, ports) {
  const node = select(original, node => node.type === 'FunctionDeclaration' && node.id.name === name);
  return new Function(...Object.keys(ports), `return (${original.text.slice(node.start, node.end)});`)(...Object.values(ports));
}
function effectEntry(runCapturedStrategyTarget) {
  const target = fn(entry, 'runCapturedEffectComputationTarget', {runCapturedStrategyTarget});
  return fn(entry, 'createNodeHostEntry', {runCapturedEffectComputationTarget: target});
}

test('Effect preflight passes the original installed receiver without consuming options as custody', async () => {
  const owner = {}, setup = {}, child = {}, holder = {}, signal = new AbortController().signal;
  const cleanup = Object.freeze({preparationHolder: holder,
    retainPreflightCleanup(actual) {assert.strictEqual(actual, child);}});
  const poison = {get retainPreflightCleanup() {assert.fail('options cannot replace installed custody');}};
  let loads = 0, calls = 0;
  const moon = {clientProgramLocalEffectHostRuntime(actual) {assert.strictEqual(actual, owner);return setup;},
    strategyHostHasEffects(actual) {assert.strictEqual(actual, setup);return true;}};
  const installed = effectEntry(facts => {
    calls++;
    assert.strictEqual(facts.setup, setup);assert.strictEqual(facts.control.signal, signal);
    assert.strictEqual(facts.cleanup, cleanup);assert.notStrictEqual(facts.cleanup, facts.options.cleanup);
    assert.equal(facts.results.publishCheckedResults, false);
    facts.cleanup.retainPreflightCleanup(child);
    return child;
  })(async () => {loads++;return moon;}, () => assert.fail('no runtime installation in this control'));
  assert.strictEqual(await installed.runCapturedEffectComputation(owner, {cleanup: poison}, signal, undefined, cleanup), child);
  assert.deepEqual({loads, calls}, {loads: 1, calls: 1});
});

test('an invalid captured Effect owner cannot issue a preflight cleanup handoff', async () => {
  let handoffs = 0, starts = 0;
  const installed = effectEntry(() => {starts++;})(async () => ({
    clientProgramLocalEffectHostRuntime() {throw new Error('ForeignOriginal');},
  }), () => assert.fail('no installation'));
  await assert.rejects(installed.runCapturedEffectComputation({}, {}, undefined, undefined,
    {retainPreflightCleanup() {handoffs++;}}), /InvalidCapturedEffectComputation/);
  assert.deepEqual({handoffs, starts}, {handoffs: 0, starts: 0});
});
