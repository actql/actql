import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { checkCensus } from './capacity/census.mjs';
import { bound, workspaceBound, admitClaim, subject, unresolved, violation } from './capacity/model.mjs';
import { instrument, replacements, mutations } from './capacity/instrument.mjs';
test('structural quantities are derived from input dimensions independently of output duplicates', () => {
  const b = bound(6, 3);
  assert.equal(b.index, 12n); assert.equal(b.keep, 6n);
  assert.equal(b.outputCells, 18n); assert.equal(b.ownedFilledEntries, 86n);
  assert.equal(b.numericContentOctets, 144n);
  assert.equal(workspaceBound(0, 3), 15); assert.equal(workspaceBound(6, 3), 27);
  assert.throws(() => bound(-1, 3)); assert.throws(() => bound(1, 0));
  const largest = 2147483647;
  assert.equal(bound(largest, largest).outputCells, BigInt(largest) ** 2n);
});
test('the claim boundary refuses unconditional byte claims and omitted runtime premises', () => {
  const claim = { subject, kind: 'structural-model-and-finite-correspondence', units: 'filled entries and numeric content octets',
    unresolved: [...unresolved], unconditionalAllocationBytes: false };
  admitClaim(claim);
  assert.throws(() => admitClaim({ ...claim, unconditionalAllocationBytes: true }));
  assert.throws(() => admitClaim({ ...claim, unresolved: unresolved.slice(0, -1) }));
  assert.throws(() => admitClaim({ ...claim, units: 'physical heap bytes' }));
  assert.throws(() => admitClaim({ ...claim, physicalHeapGuaranteed: true }));
});
test('the source census rejects a new unreviewed holding container', () => {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  checkCensus(root);
  assert.throws(() => checkCensus(root, path => {
    const source = readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
    return path.endsWith('bounded_binding_rows.mbt')
      ? source.replace('struct BoundedBindingRowsState {\n', 'struct BoundedBindingRowsState {\n  unreviewed_backing : Array[Int]\n')
      : source;
  }), /Unreviewed state\/container field/);
});
test('retained row metadata fields cannot disappear from the reviewed census', () => {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  const path = 'src/execution_relation/bounded_binding_rows.mbt';
  const original = readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
  for (const field of ['row_sources', 'stepped_metadata', 'metadata_projection',
    'metadata_projection_field', 'metadata_binding', 'metadata_offset',
    'metadata_lookup', 'name_charge', 'port_preparation']) {
    const pattern = new RegExp(`^  (?:mut )?${field} :[^\\n]*\\n`, 'm');
    assert(pattern.test(original), `Missing expected source field ${field}`);
    assert.throws(() => checkCensus(root, file => file === path
      ? original.replace(pattern, '')
      : readFileSync(new URL(`../../${file}`, import.meta.url), 'utf8')),
    /Unreviewed state\/container field/);
  }
  for (const [file, name] of [
    ['row_metadata_cursor.mbt', 'RowMetadataLookup'],
    ['row_name_charge.mbt', 'RowNameCharge'],
    ['trusted_output.mbt', 'TrustedOutputPreparation'],
  ]) {
    const cursorPath = `src/execution_relation/${file}`;
    assert.throws(() => checkCensus(root, path => {
      const source = readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
      return path === cursorPath ? source.replace(`struct ${name} {\n`,
        `struct ${name} {\n  hidden_buffer : Array[Int]\n`) : source;
    }), /Unreviewed state\/container field/);
  }
});
test('observation overlays bind uniquely to real production sites without storing observed objects', () => {
  for (const path of Object.keys(replacements)) {
    const original = readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
    const changed = instrument(path, original);
    assert(changed.includes(path.endsWith('moon.pkg') ? 'native-stub' : 'ACTQL_PIPELINE_FAULT:'));
    assert.throws(() => instrument(path, original + original));
  }
  const observer = readFileSync(new URL('./capacity/observer.mbt.txt', import.meta.url), 'utf8');
  assert(!/Ref\(|\.push\(|= state\./.test(observer.replace(/let[^\n]+/g, '')));
});
test('same resource fault requires observed reserve/release deltas, not a mutation label', () => {
  assert.equal(violation({ kind: 'capacity observation', event: 'index-admission', n: 3, delta: 6 }), null);
  assert.equal(violation({ kind: 'capacity observation', event: 'index-admission', n: 3, delta: 0 }), mutations[0].fault);
  assert.equal(violation({ kind: 'capacity observation', event: 'index-transfer', n: 3, delta: -6, length: 3 }), mutations[2].fault);
  assert.equal(violation({ kind: 'capacity observation', event: 'premature-release', keep: 0, delta: 0 }), null);
  assert.equal(violation({ kind: 'capacity observation', event: 'output-transfer', sharedOutput: false }), 'output custody lost');
});

test('typed census refuses an old snapshot Map or changed cursor workspace ownership', () => {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  for (const [suffix, before, after] of [
    ['bounded_binding_rows.mbt', 'snapshot : Array[(String, Value)]', 'snapshot : Map[String, Value]'],
    ['bounded_index_sort.mbt', 'numeric_entries : NumericSortEntries?', 'numeric_entries : Array[NumericSortEntry]'],
    ['bounded_index_sort.mbt', 'reserved_slots : Int32', 'reserved_slots : Int64'],
    ['row_metadata_cursor.mbt', 'workspace : RowWorkspace', 'workspace : RowWorkspace?'],
    ['row_name_charge.mbt', 'closed : Bool', 'closed : Int'],
    ['trusted_output.mbt', 'mut bytes : Int32', 'mut bytes : Int64'],
  ]) {
    assert.throws(() => checkCensus(root, path => {
      const source = readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
      if (!path.endsWith(suffix)) return source;
      assert(source.includes(before));
      return source.replace(before, after);
    }), /Unreviewed retained representation/);
  }
});
test('the capacity corpus reaches empty, NULL, duplicate and duplicate-free DISTINCT inputs', async () => {
  const [{ fixedCorpus }, { registrations }, { corpusBaseline: registry }, { oracle }] = await Promise.all([
    import('./corpus.mjs'), import('./obligations.mjs'), import('./registry.mjs'), import('./engine.mjs')]);
  const corpus = fixedCorpus(registry, registrations).filter(c => c.steps.filter(s => s.op === 'distinct').length === 1);
  assert.equal(corpus.length, 28);
  const distinctInputs = corpus.flatMap(c => oracle(c, registry).stages.filter(s => s.operation === 'distinct').map(s => s.input));
  assert(distinctInputs.some(rows => rows.length === 0));
  assert(distinctInputs.some(rows => rows.some(r => Object.values(r.values).includes(null))));
  assert(distinctInputs.some(rows => new Set(rows.map(r => JSON.stringify(r.values))).size < rows.length));
  assert(distinctInputs.some(rows => rows.length > 1 && new Set(rows.map(r => JSON.stringify(r.values))).size === rows.length));
});
