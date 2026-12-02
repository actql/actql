import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash, type BinaryLike} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
type Json = null | boolean | number | string | Json[] | {[key: string]: Json};
type GrammarPreimage = {[key: string]: Json} & {grammar_manifest_cid: string};
const canonical = (value: Json): string => Array.isArray(value) ? `[${value.map(canonical).join(',')}]` :
  value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);
const sha = (bytes: BinaryLike): string => createHash('sha256').update(bytes).digest('hex');
const vector=JSON.parse(readFileSync('scripts/fixtures/initial-from-join/independent-vector.json','utf8')) as {
  parent_source: string;
  before: GrammarPreimage;
  after: GrammarPreimage;
  left_rows: readonly {id: number; amount: number | null}[];
  right_rows: readonly {id: number; tag: string}[];
  expected_rows: readonly unknown[];
  expected_fields: readonly {name: string; type: string; nullable: boolean}[];
};
// This completed vector belongs to the genuine initial-FROM source; later
// current grammar additions must not reseal its independent historical body.
const initialFromSource='b8023350a1abf552b022c29c44ace570b5099d6b';
const initialFromFile=(path: string)=>execFileSync('git',['show',`${initialFromSource}:${path}`]);
const seal=(manifest: GrammarPreimage)=>{const {grammar_manifest_cid,...body}=manifest;return ['sha256:'+sha(canonical(body)),grammar_manifest_cid];};
test('initial FROM/JOIN grammar identity is independently bound without resealing history',()=>{
  assert.deepEqual(vector.before,JSON.parse(execFileSync('git',['show',`${vector.parent_source}:spec/manifests/actql-grammar-0.1.json`],{encoding:'utf8'})));
  for(const value of [vector.before,vector.after]){const [computed,pin]=seal(value);assert.equal(computed,pin);}
  assert.equal(vector.after.query_text_grammar_sha256,sha(initialFromFile('spec/grammar/actql-query-0.1.ebnf')));
  assert.equal(vector.after.query_text_rules_sha256,sha(initialFromFile('docs/spec/query-text.md')));
  assert.deepEqual(vector.after,JSON.parse(initialFromFile('spec/manifests/actql-grammar-0.1.json').toString('utf8')));
  assert.notEqual(vector.before.grammar_manifest_cid,vector.after.grammar_manifest_cid);
  for(const key of Object.keys(vector.before))if(!['query_text_grammar_sha256','query_text_rules_sha256','grammar_manifest_cid'].includes(key))assert.deepEqual(vector.after[key],vector.before[key],key);
});
test('only the two existing initial FROM productions gain their existing JOIN repetition',()=>{
  let before=execFileSync('git',['show',`${vector.parent_source}:spec/grammar/actql-query-0.1.ebnf`],{encoding:'utf8'});
  for(const production of ['cte_pipe      =','pipe_query    ='])before=before.replace(`${production} "FROM", carrier_source, { "|>",`,`${production} "FROM", carrier_source, { join }, { "|>",`);
  assert.equal(initialFromFile('spec/grammar/actql-query-0.1.ebnf').toString('utf8'),before);
  const current=readFileSync('spec/grammar/actql-query-0.1.ebnf','utf8');
  for(const production of ['cte_pipe      =','pipe_query    =']) {
    const admitted=before.split(String.fromCharCode(10)).find(line=>line.startsWith(production));
    assert.ok(admitted);
    assert.ok(admitted.includes('carrier_source, { join }'));
    assert.ok(current.split(String.fromCharCode(10)).includes(admitted.replace('{ join }','{ from_join }')));
  }
  assert.equal(current.split('from_join     = join | ",", ( table_source, [ join_bound ] | unnest_source ) ;\n').length,2);
});
test('independent initial JOIN oracle retains NULL duplicate rows and public field order',()=>{
  const rows=vector.left_rows.flatMap(left=>vector.right_rows.filter(right=>left.id===right.id).map(right=>({id:left.id,amount:left.amount,tag:right.tag})));
  rows.sort((a,b)=>a.amount===b.amount?(a.tag<b.tag?-1:a.tag>b.tag?1:0):a.amount===null?-1:b.amount===null?1:a.amount-b.amount);
  assert.deepEqual(rows,vector.expected_rows);assert.equal(rows.length,4);
  for(const row of rows)assert.deepEqual(Object.keys(row),vector.expected_fields.map(field=>field.name));
  assert.deepEqual(vector.expected_fields,[{name:'id',type:'number',nullable:false},{name:'amount',type:'number',nullable:true},{name:'tag',type:'string',nullable:false}]);
});
