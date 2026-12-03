import assert from 'node:assert/strict';
import {dirname} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {boundedSorterAliases, isProductionMoonSource, loadLocalResourceApiSources,
  localResourceApiIssues} from './local-resource-api-guard.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const current = loadLocalResourceApiSources(root);
const workspace = [
  ['src/managed_record_storage/append_steps.mbt', 'pub fn start_append(external_workspace_slots~ : Int32) -> Unit {}'],
  ['src/managed_record_runtime/output.mbt', 'pub fn start_record_append(external_workspace_slots~ : Int32) -> Unit {}'],
] as const;

function consumer(code: string, descriptor = 'import { "actql/actql/bounded_tuple_sort" @sort }',
  name = 'consumer.mbt') {
  return new Map<string, string>([...workspace,
    ['src/sorter_consumer/moon.pkg', descriptor], [`src/sorter_consumer/${name}`, code]]);
}

test('current sources pass and every deferred consumer is rejected once it prepares eagerly', () => {
  assert.deepEqual(localResourceApiIssues(current), []);
  let checked = 0;
  for (const [file, text] of current) {
    if (!isProductionMoonSource(file)) continue;
    const descriptor = current.get(`${dirname(file)}/moon.pkg`);
    if (descriptor === undefined) continue;
    for (const alias of boundedSorterAliases(descriptor)) {
      const marker = `@${alias}.prepare_deferred`;
      if (!text.includes(marker)) continue;
      checked++;
      const changed = new Map(current).set(file, text.replace(marker, `@${alias}.prepare`));
      assert.deepEqual(localResourceApiIssues(changed),
        [`${file}: eager bounded_tuple_sort.prepare reference; bounded consumers must use prepare_deferred`]);
    }
  }
  assert.ok(checked > 0, 'the current tree must contain bounded sorter consumers');
});

test('import aliases and function-value references are resolved', () => {
  for (const [descriptor, code] of [
    ['import { "actql/actql/bounded_tuple_sort" @alternate }',
      'fn bad() { @alternate.prepare(keys, slots) }'],
    ['import { "actql/actql/bounded_tuple_sort"\n @alternate }',
      'fn bad() { @alternate \n . /* gap */ prepare \n (keys, slots) }'],
    ['import { "actql/actql/bounded_tuple_sort" }',
      'fn bad() { let eager = @bounded_tuple_sort.prepare }'],
    ['import { "actql/actql/bounded_tuple_sort" @sort }',
      String.raw`fn bad() { let label = "sort: \{@sort.prepare([["a"]], slots)}" }`],
  ]) {
    const issues = localResourceApiIssues(consumer(code, descriptor));
    assert.equal(issues.length, 1, code);
    assert.match(issues[0], /^src\/sorter_consumer\/consumer\.mbt: eager/u);
  }
});

test('comments, literal text, test blocks, test files and test-only imports are not consumers', () => {
  const code = String.raw`
    // @sort.prepare(keys, slots)
    /* @sort.prepare /* nested comment */ (keys, slots) */
    fn allowed() {
      let quoted = "@sort.prepare with an escaped \" quote"
      let raw =
        #|@sort.prepare(keys, slots)
      let sorter = @sort.prepare_deferred(keys, slots)
    }
    test "eager compatibility still works" {
      let eager = @sort.prepare
      if true { eager(keys, slots) }
    }
  `;
  assert.deepEqual(localResourceApiIssues(consumer(code)), []);
  assert.equal(localResourceApiIssues(consumer(code + '\nfn bad() { @sort.prepare }')).length, 1);
  for (const name of ['compatibility_test.mbt', 'compatibility_wbtest.mbt', 'compatibility_bbtest.mbt']) {
    assert.deepEqual(localResourceApiIssues(consumer('fn f() { @sort.prepare(keys, slots) }', undefined, name)), []);
  }
  assert.deepEqual(localResourceApiIssues(consumer('fn f() { @sort.prepare(keys, slots) }',
    'import { "actql/actql/bounded_tuple_sort" @sort } for "test"')), []);
  assert.deepEqual(localResourceApiIssues(consumer('fn f() { @sort.prepare(keys, slots) }',
    'import { "actql/actql/other_sort" @sort }')), []);
});

test('append entry points must take the caller workspace without a default', () => {
  for (const [file, declaration] of workspace) {
    for (const replacement of ['external_workspace_slots? : Int32 = 0', 'external_workspace_slots? : Int32',
      'external_workspace_slots~ : Int32 = 0', 'external_workspace_slots : Int32',
      'external_workspace_slots~ : Int64']) {
      const changed = new Map<string, string>(workspace)
        .set(file, declaration.replace('external_workspace_slots~ : Int32', replacement));
      const issues = localResourceApiIssues(changed);
      assert.equal(issues.length, 1, replacement);
      assert.match(issues[0], /must require external_workspace_slots~ : Int32 without a default/u);
      assert.ok(issues[0].startsWith(file));
    }
  }
  assert.equal(localResourceApiIssues(new Map()).length, 2, 'a missing entry point is not a pass');
});
