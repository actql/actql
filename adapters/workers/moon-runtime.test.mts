import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {explicitSeedRuntime, checkPureRuntime} from './moon-runtime.mjs';

const raw = (name = 'connectors_workers_bridge') => readFileSync(new URL(
  `../../_build/js/release/build/${name}/${name}.js`,
  import.meta.url), 'utf8');

test('only the exact pinned physical entropy builtin can be adapted', async () => {
  const source = raw();
  assert.throws(() => checkPureRuntime(source), /GeneratedRuntimeIO/);
  const adapted = explicitSeedRuntime(source);
  checkPureRuntime(adapted);
  assert.match(adapted, /instantiate\(hostHashSeed\)/);
  assert.throws(() => explicitSeedRuntime(source.replace('Math.random()', 'Math.random() + 1')),
    /UnauditedMoonEntropyBuiltin/);
  assert.throws(() => explicitSeedRuntime('export const x = 1;'), /UnknownMoonExport/);
});

for (const name of ['connectors_workers_bridge', 'connectors_workers_async_bridge', 'workers_conformance']) {
  test(`${name} gets its physical hash seed from the Host`, async () => {
    const source = raw(name) + '\nexport {_M0FPB12random__seed as observeHashSeed};\n';
    const adapted = explicitSeedRuntime(source);
    const {instantiate} = await import(`data:text/javascript;base64,${Buffer.from(adapted).toString('base64')}`);
    for (const seed of [-2147483648, 0, 2147483647]) {
      assert.equal(instantiate(seed).observeHashSeed(), seed);
    }
    assert.throws(() => instantiate(2147483648), /Invalid physical hash seed/);
  });
}

test('generated-runtime gate rejects unreviewed side channels without rejecting comments', () => {
  for (const source of [
    'fetch("https://example.invalid")',
    'const f = globalThis["fetch"];',
    'const r = Math["random"];',
    'const p = process;',
    'Date.now();',
    'import fs from "node:fs";',
    'import("node:fs");',
    'new Function("return 1")();',
  ]) assert.throws(() => checkPureRuntime(source), /GeneratedRuntime(IO|Import)/, source);
  checkPureRuntime('// fetch and process are documentation\nconst description = "node:fs";');
});
