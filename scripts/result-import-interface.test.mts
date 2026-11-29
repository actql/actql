import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {schema, observationSchema, checkResultImportInterface} from './result-import-interface.mjs';
import {machineCid, type FamilyManifest} from './actql-spec-family.mjs';
import {verifyIdentity} from './check-canonical-json.mjs';
type FixtureObject = Record<string, unknown>;
type Vectors = {version: string; base: FixtureObject;
  cases: {id: string; expected_cid: string; changes: FixtureObject}[]};
type InterfaceVectors = Vectors & {rejections: {id: string; changes: FixtureObject; remove?: string}[]};
const read = <T,>(path: string): T => JSON.parse(readFileSync(path,'utf8'));
const corpus = read<InterfaceVectors>('portability/corpus/result-import-interface.json');
const object = (value: unknown): value is FixtureObject =>
  value !== null && typeof value === 'object' && !Array.isArray(value);
const keys = (value: unknown, expected: readonly string[]): value is FixtureObject =>
  object(value) && Object.keys(value).sort().join(',') === [...expected].sort().join(',');
const name = (value: unknown) => typeof value === 'string' && value.length > 0;
const cid = (value: unknown) => typeof value === 'string' && /^sha256:[0-9a-f]{64}$/.test(value);
// Closed wire-shape oracle only. Producer/type ownership needs compiler checks;
// the a/b/c/d pins in these encoding vectors are symbolic dependency handles.
function accepts(v: unknown) {
  return keys(v,schema.required)&&v.version==='actql-result-import-interface/0.1'
    &&name(v.input_name)&&name(v.producer_result)
    &&keys(v.producer_namespace,['program_id','node_id'])
    &&name(v.producer_namespace.program_id)&&name(v.producer_namespace.node_id)
    &&cid(v.producer_unit_definition_cid)&&cid(v.value_contract_cid)&&cid(v.self_cid)
    &&v.availability==='stage_success';
}
test('Result interface schema binds semantic dependencies without replacing receipt roles',()=>{
  checkResultImportInterface(read('spec/contracts/actql-stage-contracts.json'));
  const family = read<FamilyManifest>('spec/spec-family.json');
  assert.ok(family.documents.find(d=>d.spec_id==='actql.language')?.machine_contracts?.some(
    r=>r.path==='spec/contracts/actql-stage-contracts.json'
      &&r.pointer==='/schemas/result_import_interface'&&r.cid===machineCid(schema)));
});
test('fixed interface preimages distinguish aliases, namespaces, producer definitions and types',()=>{
  assert.equal(corpus.version,'actql-result-import-interface-vectors/0.1');
  const identities=new Set();
  for(const c of corpus.cases) {
    const preimage={...corpus.base,...c.changes};
    assert.ok(accepts({...preimage,self_cid:c.expected_cid}),c.id);
    verifyIdentity(preimage,c.expected_cid);
    verifyIdentity(Object.fromEntries(Object.entries(preimage).reverse()),c.expected_cid);
    assert.notEqual(machineCid({...preimage,self_cid:c.expected_cid}),c.expected_cid);
    identities.add(c.expected_cid);
  }
  assert.equal(identities.size,corpus.cases.length);
  for(const c of corpus.rejections) {
    const v: FixtureObject = {...corpus.base,self_cid:corpus.cases[0].expected_cid,...c.changes};
    if(c.remove)delete v[c.remove];
    assert.equal(accepts(v),false,c.id);
  }
});

test('dynamic import observation binds input position and exact producer output', () => {
  const vectors = read<Vectors>('portability/corpus/result-import-observation.json');
  assert.equal(vectors.version, 'actql-result-import-observation-vectors/0.1');
  const references = read<FamilyManifest>('spec/spec-family.json').documents.flatMap(
    document => document.machine_contracts ?? []);
  assert.ok(references.some(reference =>
    reference.path === 'spec/contracts/actql-stage-contracts.json' &&
    reference.pointer === '/schemas/result_import_observation' &&
    reference.cid === machineCid(observationSchema)));
  const identities = new Set();
  for (const vector of vectors.cases) {
    const body = {...vectors.base, ...vector.changes};
    assert.ok(keys({...body, self_cid: vector.expected_cid},
      observationSchema.required));
    verifyIdentity(body, vector.expected_cid);
    verifyIdentity(Object.fromEntries(Object.entries(body).reverse()),
      vector.expected_cid);
    identities.add(vector.expected_cid);
  }
  assert.equal(identities.size, vectors.cases.length);
  for (const field of ['run_definition_cid', 'consumer_invocation_cid',
    'namespace_id', 'physical_artifact_cid']) {
    assert.equal(Reflect.get(observationSchema.properties, field), undefined);
  }
  assert.equal(observationSchema.additionalProperties, false);
});
