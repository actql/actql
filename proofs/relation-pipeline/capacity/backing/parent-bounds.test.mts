import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {retainedParentCoreBound,checkParentCensus} from '../parent-control/bounds.mjs';
import {inspectCurrentChain} from '../parent-control/current-inspect.mjs';
import {currentChainSyntheticFixture} from '../parent-control/current-chain.synthetic.fixture.mjs';
const root=fileURLToPath(new URL('../../../../',import.meta.url));
const read=(p: string)=>readFileSync(join(root,p));
// Current-source inputs are explicitly synthetic. The archived Native capture
// remains unchanged at its original execution revision and is not relabelled.
const records=()=>currentChainSyntheticFixture().records;
type Records = ReturnType<typeof records>;
test('conditional core uses five Refs plus state and input-derived overlap',()=>{
  assert.equal(retainedParentCoreBound(2).bytes,816n);assert.equal(retainedParentCoreBound(10).bytes,1072n);
  assert(retainedParentCoreBound(2147483647).bytes<9223372036854775807n);
  for(const n of [0,1,-1,2147483648,1.5])assert.throws(()=>retainedParentCoreBound(n));
  assert.equal(retainedParentCoreBound(2).fullParentUpper,false);
});
test('current census binds state, metadata preparation and all provider construction',()=>{
  const census=checkParentCensus(read);
  assert.deepEqual(census.chainReferences,['used','cancelled','terminal','reclaimed','cleanup_index']);
  assert.equal(census.providerConstructors.length,11);
  assert.deepEqual(census.sourceFields.find(state=>state.struct==='GeneratedSequence')!
    .fields.find(field=>field.name==='working'),{name:'working',type:'WorkspaceGrowth?'});
  const p='src/connectors/local/selected_relation_provider.mbt',source=read(p).toString();
  assert.throws(()=>checkParentCensus(path=>path===p?source.replace('Array::make(count, None)','Array::make(count - 1, None)'):read(path)));
  const changed = source.replace('family : Array[ManagedProvider],\n) -> Int {',
    'family : Array[ManagedProvider],\n  custody : RelationChainExecutionState,\n) -> Int {');
  assert.notEqual(changed, source);
  assert.throws(()=>checkParentCensus(path=>path===p?changed:read(path)), /reclaimed-prefix borrowed input types/);
  const generated='src/execution_relation/generated_sequence.mbt';
  assert.throws(()=>checkParentCensus(path=>path===generated?read(path).toString().replace('traversal_ceilings : Array[(Int, Int64, Int64)]','traversal_ceilings : Array[(Int, String, Int64)]'):read(path)));
});
for(const [name,replacement] of [
  ['missing borrowed workspace growth',''],
  ['retyped borrowed workspace growth','  working : Array[WorkspaceGrowth]\n'],
  ['additional workspace owner','  working : WorkspaceGrowth?\n  extra_working : WorkspaceGrowth?\n'],
]) test('current census rejects '+name,()=>{
  const path='src/execution_relation/generated_sequence.mbt';
  const original=read(path).toString(),declaration='  working : WorkspaceGrowth?\n';
  assert.equal(original.split(declaration).length,2,'Mutation must reach the unique borrowed field');
  const changed=original.replace(declaration,replacement);
  assert.throws(()=>checkParentCensus(file=>file===path?changed:read(file)),
    /Unreviewed parent\/edge field or type GeneratedSequence/);
});
test('synthetic current source/ABI inputs bind capture roles and every lifecycle phase',()=>{
  assert.match(currentChainSyntheticFixture().role,/^synthetic-current-source-abi;/);
  // actualPhases is the verifier's accepted input count, not observed execution.
  const result=inspectCurrentChain(records());assert.equal(result.actualPhases,7);assert.equal(result.completePhysicalUpper,false);
  for(const mutate of ([r=>r[0].callbacks[0].requestedBytes=88,
    r=>r[0].callbacks[0].captures[0].id=r[0].roots.state,
    r=>r[0].environments[0].captures.pop(),r=>r.splice(4,1),
    r=>r[1].callbacks[0].captures[0].id='1'] satisfies ((r: Records) => void)[])) {
    const r=records(),before=structuredClone(r);mutate(r);assert.notDeepEqual(r,before);assert.throws(()=>inspectCurrentChain(r));
  }
});
test('pending/error cleanup cannot lose the completed occurrence or nested cursor',()=>{
  for(const mutate of ([r=>r[3].preparation=null,r=>r[4].read=null,
    r=>r[3].completed.elements[0]=null,r=>r[4].completed.completions[0]='1',
    r=>r[3].completed.slots=0,r=>r[3].children.elements[0]='1',
    r=>r[3].completed.backing=r[3].children.backing,
    r=>r[5].preparation=r[1].preparation,r=>r[6].children.length=1,
    r=>r[1].state.captures.find(c=>c.offset===8)!.id='1',
    r=>r[6].state.captures.find(c=>c.offset===8)!.id='1',
    r=>r[7].state.captures.find(c=>c.offset===8)!.id='1'] satisfies ((r: Records) => void)[])) {
    const r=records(),before=structuredClone(r);mutate(r);assert.notDeepEqual(r,before);assert.throws(()=>inspectCurrentChain(r));
  }
});

for(const [name,mutate] of [
  ['retained seven-slot owner', (r: Records)=>r[0].owner.requestedBytes=64],
  ['missing owner slot', (r: Records)=>r[0].owner.captures.pop()],
  ['extra owner slot', (r: Records)=>r[0].owner.captures.push({offset:64,id:'999'})],
  ['missing continuation', (r: Records)=>r[0].cleanupContinuation=null],
  ['substituted callback', (r: Records)=>r[0].owner.captures.at(-1)!.id='999'],
  ['different state', (r: Records)=>r[0].cleanupContinuation!.captures[0].id='999'],
  ['extra capture', (r: Records)=>r[0].cleanupContinuation!.captures.push({offset:40,id:'999'})],
  ['changed cleanup custody', (r: Records)=>r[4].cleanupContinuation!.id='999'],
] as const) test('current owner census rejects '+name,()=>{
  const r=records();mutate(r);assert.throws(()=>inspectCurrentChain(r));
});
