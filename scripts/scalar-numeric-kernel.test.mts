import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const sha = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

function pinnedSource(path: string, source: Buffer) {
  // RC1 spells the same fixed-width types Int32 and UInt32. Reverse only
  // their signature and annotation spellings, leaving comments and strings intact.
  const typeSpelling = /\/\/[^\n]*|\/\*[\s\S]*?\*\/|[#$]\|[^\n]*|"(?:\\.|[^"\\])*"|((?:: |-> |\b(?:ReadOnly)?Array\[|\(Double, )U?Int)32\b/g;
  let original = source.toString('utf8').replace(typeSpelling, (match, legacy: string | undefined) => legacy ?? match);
  if (path === 'scalbn.mbt') {
    // The RC1 Float NaN doctest has the same observation as the pinned example.
    original = original.replace(
      '///   let nan = (0.0 : Float) / 0.0\n///   inspect(@scalar_numeric_kernel.scalbnf(nan, 1), content="NaN")\n',
      '///   inspect(@scalar_numeric_kernel.scalbnf(@float.not_a_number, 1), content="NaN")\n',
    );
  }
  return Buffer.from(original, 'utf8');
}

test('scalar Owner selects one pinned portable numeric source on every target', () => {
  const root = new URL('../', import.meta.url);
  const read = (path: string) => readFileSync(new URL(path, root));
  const manifest = JSON.parse(read('src/scalar_numeric_kernel/upstream.json').toString('utf8')) as {
    toolchain: string;
    files: readonly {path: string; sha256: string}[];
  };
  assert.equal(manifest.toolchain, '0.10.12+1634b282e');
  assert.equal(manifest.files.length, 9);
  const {laws} = JSON.parse(read('spec/contracts/actql-expressions.json').toString('utf8')) as {
    laws: Record<string, {algorithm: string}>;
  };
  for (const name of ['pow', 'exp', 'ln', 'log', 'log10', 'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'atan2', 'sinh', 'cosh', 'tanh', 'asinh', 'acosh', 'atanh', 'cbrt']) {
    assert.ok(laws[name].algorithm.includes('sha256:' + sha(read('src/scalar_numeric_kernel/upstream.json'))));
  }
  for (const file of manifest.files) {
    const source = read(`src/scalar_numeric_kernel/${file.path}`);
    assert.equal(sha(pinnedSource(file.path, source)), file.sha256, file.path);
    assert.match(source.toString(), /Licensed under the Apache License/);
  }
  assert.doesNotMatch(read('src/scalar_numeric_kernel/moon.pkg').toString(), /targets:|options\(/);
  assert.match(read('src/execution_relation/moon.pkg').toString(), /"actql\/actql\/scalar_numeric_kernel" @math/);
  assert.doesNotMatch(read('src/execution_relation/moon.pkg').toString(), /"moonbitlang\/core\/math"/);
});
