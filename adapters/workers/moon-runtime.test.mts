import {createHash} from 'node:crypto';
import {workerdRuntimeOriginals} from '../../scripts/native-cli-default-assets.mjs';
import {createTestRuntime} from './runtime.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {adaptSharedHostRuntime, adaptWorkersRuntime, checkPureRuntime} from './moon-runtime.mjs';

const raw = (name = 'connectors_workers_async_bridge') => readFileSync(new URL(
  `../../_build/js/release/build/actql/actql/${name}/${name}.js`,
  import.meta.url), 'utf8');

test('only the exact pinned physical entropy builtin can be adapted', async () => {
  const source = raw();
  assert.throws(() => checkPureRuntime(source), /GeneratedRuntimeIO/);
  const adapted = adaptWorkersRuntime(source, {adaptNextTurnScheduler: true});
  checkPureRuntime(adapted);
  assert.match(adapted, /instantiate\(\{hashSeed, scheduleNextTurn\}\)/);
  assert.throws(() => adaptWorkersRuntime(source.replace('Math.random()', 'Math.random() + 1')),
    /UnauditedMoonEntropyBuiltin/);
  assert.throws(() => adaptWorkersRuntime('export const x = 1;'), /UnknownMoonExport/);
});

for (const name of ['client_values_host_abi', 'connectors_workers_async_bridge', 'workers_conformance']) {
  test(`${name} gets its physical hash seed from the Host`, async () => {
    const source = raw(name) + '\nexport {_M0FPB12random__seed as observeHashSeed};\n';
    const adapted = name === 'client_values_host_abi'
      ? adaptSharedHostRuntime(source)
      : adaptWorkersRuntime(source, {adaptNextTurnScheduler: true});
    const {instantiate} = await import(`data:text/javascript;base64,${Buffer.from(adapted).toString('base64')}`);
    for (const seed of [-2147483648, 0, 2147483647]) {
      assert.equal(instantiate({hashSeed: seed}).observeHashSeed(), seed);
    }
    assert.throws(() => instantiate({hashSeed: 0.5}), /Invalid physical hash seed/);
    assert.throws(() => instantiate({hashSeed: 2147483648}), /Invalid physical hash seed/);
  });
}

test('generated-runtime gate rejects unreviewed side channels without rejecting comments', () => {
  for (const source of [
    'fetch("https://example.invalid")',
    'const f = globalThis["fetch"];',
    'const r = Math["random"];',
    'const p = process;',
    'Date.now();',
    'setTimeout(() => {}, 0);',
    'import fs from "node:fs";',
    'import("node:fs");',
    'new Function("return 1")();',
  ]) assert.throws(() => checkPureRuntime(source), /GeneratedRuntime(IO|Import)/, source);
  for (const source of ['globalThis.crypto;', 'fetch("/");', 'process.exit(0);',
    'Buffer.alloc(20);', 'import("node:fs");', 'const raw = performance;']) {
    assert.throws(() => checkPureRuntime(source, true), /GeneratedRuntime(IO|Import)/, source);
  }
  checkPureRuntime('Date.now(); performance.now(); setTimeout(() => {}, 0);', true);
  checkPureRuntime('// fetch and process are documentation\nconst description = "node:fs";');
});

test('the conformance timer adapter refuses changed declarations and additional or different calls', () => {
  const timer = '_M0FPC35async8internal11event__loop12set__timeout';
  const reschedule = '_M0FPC35async8internal11event__loop10reschedule';
  const declaration = `var ${timer} = (duration, f) => setTimeout(f, duration);`;
  const call = `${timer}(0, ${reschedule});`;
  const adaptation = {adaptNextTurnScheduler: true};
  assert.throws(() => adaptWorkersRuntime(call, adaptation), /UnauditedMoonSchedulerBuiltin/);
  assert.throws(() => adaptWorkersRuntime(declaration.replace('setTimeout', 'setInterval') + call, adaptation),
    /UnauditedMoonSchedulerBuiltin/);
  for (const use of ['', call + call, `const handle = ${call}`, `${timer}(1, ${reschedule});`,
    `${timer}(0, other);`, `const alias = ${timer};`]) {
    assert.throws(() => adaptWorkersRuntime(declaration + use, adaptation), /UnexpectedMoonSchedulerUse/);
  }
});

test('Workerd package verifies the linked originals before opening a Host', async () => {
  const original = workerdRuntimeOriginals('a'.repeat(40));
  const source = readFileSync(new URL('../../_build/workers/modules/fixture.mjs', import.meta.url), 'utf8');
  const runtime = createTestRuntime(source + `
    export default { async fetch(request) {
      const {wire, sourceSha, sha256} = await request.json();
      const host = instantiate({hashSeed: 0, scheduleNextTurn: callback => setTimeout(callback, 0)});
      return new Response(host.workersRuntimeOriginal(wire, sourceSha, sha256));
    } };
  `);
  const admit = async (input: typeof original) => {
    const response = await runtime.dispatchFetch('http://worker.test/runtime', {
      method: 'POST', body: JSON.stringify(input),
    });
    assert.equal(response.status, 200);
    return response.text();
  };
  try {
    assert.equal(await admit(original), original.wire);
    assert.equal(await admit({...original, sourceSha: 'b'.repeat(40)}), '');
    assert.equal(await admit({...original, wire: original.wire + ' '}), '');
    const changed = JSON.parse(original.wire);
    changed.assets[0].sha256 = '0'.repeat(64);
    const wire = JSON.stringify(changed);
    assert.equal(await admit({...original, wire, sha256: createHash('sha256').update(wire).digest('hex')}), '');
    assert.equal(await admit(original), original.wire);
  } finally { await runtime.dispose(); }
});
