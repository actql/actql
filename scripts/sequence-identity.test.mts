import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {sequenceIdentityOracle} from './sequence-identity-oracle.mjs';
import {signatureRoleCid} from './sga-signature-role-identity-oracle.mjs';
const read=<Value = unknown,>(path: string): Value=>JSON.parse(readFileSync(path,'utf8'));
const runParts = [['template','bound_invocation_template_cid'],['executable','executable_plan_cid'],
 ['compiled','compiled_plan_cid'],['run','run_definition_cid']] as const;
test('Current contracts bind independent expression and query grammar inputs and containing Run preimages',()=>{
 const current=sequenceIdentityOracle();assert.deepEqual(current,read('scripts/fixtures/current-sequence-values-identities.json'));
 assert.deepEqual(current.grammar,read('spec/manifests/actql-grammar-0.1.json'));
 for(const [part,field] of runParts) {
  const preimage: Record<string, unknown> = current.run_preimages[part];
  const {[field]:pin,...body}=preimage;assert.equal(signatureRoleCid(body),pin);
 }
});
