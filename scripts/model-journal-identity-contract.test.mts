import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {machineCid} from './actql-spec-family.mjs';
import {verifyIdentity} from './check-canonical-json.mjs';
import {occurrences, violations} from './check-owned-contract-versions.mjs';
import {modelJournalIdentitySchemas, applyModelJournalIdentitySchemas,
  checkModelJournalIdentitySchemas, type SchemaRegistry} from './model-journal-identity-contract.mjs';
import {checkJournalIdentityVectors, originalEntry, originalSettlement}
  from './model-journal-identity-vectors.mjs';

test('original journal data kinds preserve every preexisting schema and CID', () => {
  const registry: SchemaRegistry = JSON.parse(readFileSync('spec/contracts/actql-protocol-schemas.json', 'utf8'));
  checkModelJournalIdentitySchemas(registry);
  const prior = structuredClone(registry);
  for (const name of Object.keys(modelJournalIdentitySchemas())) {
    delete prior.artifact_schemas[name];
    delete prior.artifact_schema_cids[name];
  }
  prior.artifact_registry_cid = machineCid(prior.artifact_schemas);
  // All other currently registered artifacts, including later additions, keep
  // their exact independent CIDs through the two-kind update.
  assert.ok(Object.keys(prior.artifact_schemas).length > 0);
  assert.deepEqual(applyModelJournalIdentitySchemas(structuredClone(prior)), registry);
  for (const [name, schema] of Object.entries(prior.artifact_schemas)) {
    assert.equal(machineCid(schema), registry.artifact_schema_cids[name]);
  }
});

test('generated descriptor chunks share one array and index the original roots', () => {
  const source = readFileSync('src/run_publication/protocol_schema.generated.mbt', 'utf8');
  assert.equal([...source.matchAll(/Array\(capacity=/gu)].length, 1);
  assert.equal(source.includes('.concat('), false);
  const segments = source.split(/^\/\/\/\|$/gmu);
  assert(segments.every(segment => segment.split('\n').length < 16384));
  const extent = /Array\(capacity=(\d+)\)/u.exec(source);
  assert.ok(extent);
  const capacity = Number(extent[1]);
  assert.equal([...source.matchAll(/nodes\.push\(/gu)].length, capacity);
  const roots = [...source.matchAll(
    /\("(model_original_resource_state|model_journal_entry|model_journal_settlement)", true\) => Some\((\d+)\)/gu)];
  assert.deepEqual(roots.map(root => root[1]).sort(),
    ['model_journal_entry', 'model_journal_settlement', 'model_original_resource_state']);
  const offsets = roots.map(root => Number(root[2]));
  assert.equal(new Set(offsets).size, roots.length);
  assert.ok(offsets.every(offset => offset < capacity));
});

test('reviewed descriptor and native refusal contexts have no spare allowance', () => {
  const inventory: Parameters<typeof violations>[1] =
    JSON.parse(readFileSync('scripts/owned-contract-version-legacy.json', 'utf8'));
  for (const path of ['src/run_publication/protocol_schema.generated.mbt',
    'src/run_publication_host/client_journal_row_decoding_wbtest.mbt']) {
    const found = occurrences(readFileSync(path, 'utf8'), path);
    const registered = inventory.entries.filter(entry => entry.path === path);
    const expectedCount = registered.reduce((total, entry) => total + entry.count, 0);
    assert.ok(expectedCount > 0);
    assert.equal(found.length, expectedCount);
    assert.deepEqual(violations(found, inventory), []);
    assert.equal(violations([...found, found[0]], inventory).length, 1);
    assert.equal(violations(found.map(entry => ({...entry,
      contextSha256: '0'.repeat(64)})), inventory).length, expectedCount);
    assert.equal(violations(found.map(entry => ({...entry,
      path: 'src/model_execution/unreviewed_writer.mbt'})), inventory).length, expectedCount);
  }
});

test('original journal independent canonical vectors and generated consumer are fresh', () => {
  checkJournalIdentityVectors();
  const corpus = JSON.parse(readFileSync('portability/corpus/model-journal-identities.json', 'utf8'));
  assert.equal(corpus.cases.length, 6);
  assert.equal(corpus.invalid.length, 12);
  for (const fixture of corpus.cases) verifyIdentity(fixture.body,
    fixture.expected_cid, fixture.expected_canonical_bytes);
});

test('original journal data identity covers each original binding without a self cycle', () => {
  for (const [name, value] of Object.entries(originalEntry)) {
    if (typeof value === 'string') assert.notEqual(machineCid(originalEntry),
      machineCid({...originalEntry, [name]: value + '-changed'}), name);
    if (typeof value === 'number') assert.notEqual(machineCid(originalEntry),
      machineCid({...originalEntry, [name]: value + 1}), name);
  }
  assert.equal(originalEntry.immediate.parent_resume_fence, null);
  assert.equal(originalEntry.deferred, null);
  assert.equal(Object.hasOwn(originalEntry, 'holding_cid'), false);
  assert.equal(Object.hasOwn(originalEntry, 'self_cid'), false);
  assert.notEqual(machineCid(originalEntry), originalEntry.attempt_cid);
});

test('original journal values preserve Unicode, line endings and observed absence', () => {
  assert.notEqual(machineCid(originalEntry), machineCid({...originalEntry,
    run_id: originalEntry.run_id.normalize('NFC')}));
  assert.notEqual(machineCid(originalEntry), machineCid({...originalEntry,
    run_id: originalEntry.run_id.replaceAll('\r\n', '\n')}));
  const nullFact = {...originalSettlement, evidence: {...originalSettlement.evidence,
    terminal_failure: null}};
  const falseFact = {...originalSettlement, evidence: {...originalSettlement.evidence,
    terminal_failure: false}};
  assert.notEqual(machineCid(nullFact), machineCid(falseFact));
});
