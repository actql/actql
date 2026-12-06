import assert from 'node:assert/strict';
import test from 'node:test';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { canonicalText, generateTests, resolvePointer, verifyIdentity } from './check-canonical-json.mjs';
import {occurrences} from './check-owned-contract-versions.mjs';
import type {loadSpecFamily} from './actql-spec-family.mjs';

test('Stage canonical identity dependency matches the adopted kernel manifest', () => {
  const body = JSON.parse(readFileSync('spec/dependencies/aoa-kernel-laws.json', 'utf8'));
  const adopted = JSON.parse(readFileSync('spec/contracts/actql-aoa.json', 'utf8'));
  assert.equal(body.manifest_version, adopted.kernel_law_manifest);
  const cid = 'sha256:' + createHash('sha256').update(canonicalText(body)).digest('hex');
  assert.equal(cid, adopted.kernel_law_manifest_cid);
  const source = readFileSync('src/pipeline_check_context/core_contracts.mbt', 'utf8').replace(/\s+/g, ' ');
  assert.ok(source.includes(`CanonicalIdentityRules => "${cid}"`));
});

test('canonical reference preserves string data, normalizes keys and rejects collisions', () => {
  assert.equal(canonicalText({ '\ue000': 1, '😀': 2, a: 'e\u0301\r\n' }), '{"a":"e\u0301\\r\\n","😀":2,"":1}');
  assert.throws(() => canonicalText({ é: 1, 'e\u0301': 2 }));
  assert.throws(() => canonicalText({ 'a\r': 1, 'a\n': 2 }));
  for (const invalid of [NaN, Infinity, -Infinity, -0, '\ud800', '\udfff']) {
    assert.throws(() => canonicalText(invalid));
  }
});

test('identity checking rejects altered bytes or CID without rewriting either', () => {
  const cid = 'sha256:efbd0040190fb0871831e606c581f8a66db79d8e2bb836745a70051306956070';
  verifyIdentity({ b: [2, 3], a: 1 }, cid, '{"a":1,"b":[2,3]}');
  assert.throws(() => verifyIdentity({ a: 2, b: [2, 3] }, cid));
  assert.throws(() => verifyIdentity({ a: 1, b: [2, 3] }, cid, '{"b":[2,3],"a":1}'));
  assert.throws(() => verifyIdentity({}, 'sha256:bad'));
});

test('contract pointers resolve exact bodies including escaped member names', () => {
  const body = { 'a/b': { '~': 7 } };
  assert.equal(resolvePointer(body, '/a~1b/~0'), 7);
  assert.equal(resolvePointer(body, ''), body);
  for (const pointer of ['/missing', '/toString', 'a/b', '/a~2b']) {
    assert.throws(() => resolvePointer(body, pointer));
  }
});

const pinOnly = new Set(['check_reason', 'check_outcome', 'source_evidence', 'run_receipt']);
for (const [name, path, pointer] of [
  ...['check_reason', 'check_outcome', 'source_evidence', 'run_receipt',
    'captured_run'].map(name => [name,
    'spec/contracts/actql-protocol-schemas.json', `/artifact_schemas/${name}`]),
  ['local_signing_public_key',
    'spec/contracts/actql-local-signing-public-key.schema.json', ''],
]) {
  const checkGeneratedVector = !pinOnly.has(name);
  const title = checkGeneratedVector
    ? `current ${name} canonical vector matches its schema and pin`
    : `current ${name} schema matches its canonical pin`;
  test(title, () => {
    const family = JSON.parse(readFileSync('spec/spec-family.json', 'utf8')) as ReturnType<typeof loadSpecFamily>['manifest'];
    const refs = family.documents.flatMap(owner => owner.machine_contracts ?? [])
      .filter(ref => ref.path === path && ref.pointer === pointer);
    assert.equal(refs.length, 1, 'one authoritative schema pin');
    const value = resolvePointer(JSON.parse(readFileSync(path, 'utf8')), pointer);
    if (!checkGeneratedVector) {
      verifyIdentity(value, refs[0].cid);
      return;
    }
    const id = `contract ${path}#${pointer}`;
    const expected = generateTests([{id, value, cid: refs[0].cid}])
      .split('\n///|\n')[1].trimEnd();
    const source = readFileSync('src/canonical_json/identity_vectors.generated_test.mbt', 'utf8');
    const actual = source.split('\n///|\n')
      .filter(block => block.startsWith(`test "${id}" {`));
    assert.equal(actual.length, 1, 'one current generated schema case');
    assert.equal(actual[0].trimEnd(), expected,
      `${name} canonical vector is stale; run npm run generate:canonical`);
  });
}

test('generated tests require fixed identities and reject duplicate cases', () => {
  const fixture = {
    id: 'null',
    value: null,
    text: 'null',
    cid: 'sha256:74234e98afe7498fb5daf1f36ac2d78acc339464f950703b8c019892f982b90b',
  };
  const generated = generateTests([fixture]);
  assert.equal(generateTests([fixture]), generated);
  assert.match(generated, /from_json\(input, 1, 0, 4\)/);
  assert.throws(() => generateTests([]));
  assert.throws(() => generateTests([fixture, fixture]));
  assert.throws(() => generateTests([{ ...fixture, text: ' null' }]));
});

test('large fixture strings are split without breaking supplementary scalars', () => {
  const value = 'a'.repeat(1023) + '😀' + 'b'.repeat(70000);
  const text = canonicalText(value);
  const fixture = { id: 'long', value, cid: 'sha256:' + createHash('sha256').update(text).digest('hex') };
  const generated = generateTests([fixture]);
  assert.match(generated, /\\u\{1f600\}/);
  assert.ok(generated.split('\n').every(line => line.length < 2000));
});

test('generated chunks preserve complete owned version spellings and JSON bytes', () => {
  for (const prefix of ['actql-check-outcome/', 'aoa.pipeline.effect.v', 'urn:actql:expression:']) {
    for (const version of ['0.1', ['0', '2'].join('.')]) {
      for (let padding = 980; padding < 1025; padding++) {
        const value = {padding: 'a'.repeat(padding), version: prefix + version};
        const text = canonicalText(value);
        const generated = generateTests([{id: 'chunk-boundary', value,
          cid: 'sha256:' + createHash('sha256').update(text).digest('hex')}]);
        const input = generated.match(/let input = @json.parse\(\[\n([\s\S]*?)\n  \]\.join/)![1];
        const reconstructed = input.trim().split(',\n    ').map(chunk =>
          JSON.parse(chunk.replace(/,$/u, ''))).join('');
        assert.equal(reconstructed, JSON.stringify(value));
        assert.deepEqual(occurrences(generated, 'fixture.mbt').map(item => item.token),
          version === '0.1' ? [] : [prefix + version]);
      }
    }
  }
});
