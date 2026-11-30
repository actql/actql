import {readHistoricalJson} from './historical-json.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
type HistoricalContract = {id: string; body: unknown; cid: string};
type RetainedContracts = {contracts: HistoricalContract[]};
type History = RetainedContracts & {
  source_revision: string;
  source_revision_kind: string;
  recovery_revision: string;
  source_tree: string;
  expression_fragments: {cases: {body: unknown; canonical: string; cid: string; bytes: number}[]};
  ordered_fragment: Record<string, unknown> & {preimages: {id: string; canonical: string; cid: string}[]};
  policy_candidates: {body: unknown; expected_cid: string};
};
type Preimages = {
  source_revision: string;
  expression_contract_cid: string;
  sources: {source: string; body: unknown; cid: string}[];
  identity_envelopes: {envelope: unknown; canonical: string; expected_cid: string}[];
};
type ExpressionContract = {laws: Record<string, unknown>; grammar_sha256: string};
type ContractBodies = Record<string, unknown> & {expression_contract: ExpressionContract; program_schema: unknown};
type Schema = {
  additionalProperties?: boolean;
  required?: string[];
  properties?: Record<string, Schema | undefined>;
  oneOf?: Schema[];
  const?: string;
  type?: string;
  minItems?: number;
  maxItems?: number;
  items?: Schema;
  $ref?: string;
};
// Independently hash fixed authored JSON and retained envelopes, never runtime output.
const canonical=(value: unknown): string=>Array.isArray(value)?'['+value.map(canonical).join(',')+']':value!==null&&typeof value==='object'?'{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+canonical((value as Record<string, unknown>)[k])).join(',')+'}':JSON.stringify(value);
const cid=(value: unknown)=>'sha256:'+createHash('sha256').update(canonical(value)).digest('hex');
const read = readHistoricalJson as <T>(path: string) => T;
const history=read<History>('portability/corpus/historical/pre-pad-sides-contract-identities.json');
const earlier=Object.fromEntries(history.contracts.map(v=>[v.id,v.body])) as ContractBodies;

test('pad-sides retains complete predecessor bodies and identity preimages',()=>{
  assert.equal(history.source_revision,"584d01284b18411fcbaaa4c30094c6962dc46a52");
  assert.equal(history.source_revision_kind, 'published-parent-with-exact-recovery-tree-match');
  assert.equal(history.recovery_revision, '3f8d0461dace5ebaf506e11c388c9b8b6757e128');
  assert.equal(history.source_tree, 'f8bb4257debbcc737d8595421f6dab2eaa3fbf91');
  assert.equal(cid(history),"sha256:f6464dc5b379788f1b6a7e278aa0cfd759e1b24bc6aed4d18d53cadddd5c842f");
  assert.equal(history.contracts.length,12);
  for(const item of history.contracts)assert.equal(cid(item.body),item.cid,item.id);
  for(const item of history.expression_fragments.cases){assert.equal(canonical(item.body),item.canonical);assert.equal(cid(item.body),item.cid);assert.equal(Buffer.byteLength(item.canonical),item.bytes);}
  for(const item of history.ordered_fragment.preimages){assert.equal(canonical(history.ordered_fragment[item.id]),item.canonical);assert.equal(cid(history.ordered_fragment[item.id]),item.cid);}
  assert.equal(cid(history.policy_candidates.body),history.policy_candidates.expected_cid);
  const preimages=read<Preimages>('portability/corpus/historical/pre-pad-sides-preimages.json');
  assert.equal(cid(preimages),"sha256:cce60eda97ffbc7a4dda7c36c2b44724d787557bc63d1de659f9452651072646");
  assert.equal(preimages.source_revision,history.source_revision);
  assert.equal(preimages.expression_contract_cid,cid(earlier.expression_contract));
  assert.equal(preimages.sources.length,17);assert.equal(new Set(preimages.sources.map(v=>v.source)).size,17);
  for(const item of preimages.sources)assert.equal(cid(item.body),item.cid,item.source);
  assert.equal(preimages.identity_envelopes.length,21);
  for(const item of preimages.identity_envelopes){assert.equal(canonical(item.envelope),item.canonical);assert.equal(cid(item.envelope),item.expected_cid);}
});

test('pad-sides adds only its exact closed source and machine alternatives and laws',()=>{
  // Preserve adopted text bodies while SPLIT extends the current inputs.
  const adopted=Object.fromEntries(read<RetainedContracts>('portability/corpus/historical/pre-split-contract-identities.json').contracts.map(item=>[item.id,item.body])) as ContractBodies;
  const expression=adopted.expression_contract;
  const program=adopted.program_schema;
  const shapes: Record<string, {min?: number; max?: number}>={"left":{"min":2,"max":2},"right":{"min":2,"max":2},"lpad":{"min":2,"max":3},"rpad":{"min":2,"max":3}},names=new Set(Object.keys(shapes)),counts: Record<string, number>={};
  function withoutIncrement(value: unknown): unknown{
    if(Array.isArray(value))return value.map(withoutIncrement);
    if(value===null||typeof value!=='object')return value;
    const result=Object.fromEntries(Object.entries(value).map(([k,v])=>[k,withoutIncrement(v)])) as Schema;
    if(result.oneOf)result.oneOf=result.oneOf.filter(shape=>{
      const name=shape.properties?.op?.const??(shape.required?.length===1?shape.required[0]:null);
      if(!names.has(name!))return true;
      const node=Boolean(shape.properties?.op),body=shape.properties![node?'body':name!]!;
      assert.equal(shape.additionalProperties,false);assert.deepEqual(shape.required,node?['op','body']:[name]);
      assert.equal(body.type,'array');assert.equal(body.minItems,shapes[name!]!.min);
      assert.equal(body.maxItems,shapes[name!]!.max??undefined);
      assert.deepEqual(Object.keys(body.items!),['$ref']);
      counts[name!]=(counts[name!]??0)+1;return false;
    });return result;
  }
  const before=withoutIncrement(expression) as ExpressionContract;
  for(const name of names){assert.ok(expression.laws[name]);delete before.laws[name];}
  before.grammar_sha256=earlier.expression_contract.grammar_sha256;
  assert.deepEqual(before,earlier.expression_contract);
  assert.deepEqual(withoutIncrement(program),earlier.program_schema);
  assert.deepEqual(Object.keys(counts).sort(),[...names].sort());
  for(const count of Object.values(counts))assert.equal(count,8);
  assert.notEqual(cid(expression),cid(earlier.expression_contract));assert.notEqual(cid(program),cid(earlier.program_schema));
  for(const [id,path] of [['scalar_law_manifest','spec/dependencies/aoa-rela-scalar-laws.json'],['production_profile_registry','spec/contracts/actql-production-profile-schemas.json'],['barrier_manifest','spec/manifests/actql-barrier-contracts-0.1.json']])assert.deepEqual(adopted[id],earlier[id]);
});
