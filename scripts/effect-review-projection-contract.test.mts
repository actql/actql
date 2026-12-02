import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import test from 'node:test';
import {correctedEffectReviewContracts} from './run-publication-contracts.mjs';
import {machineCid} from './actql-spec-family.mjs';
import {verifyIdentity} from './check-canonical-json.mjs';
import {canonicalText,hash,vectors,expectedCids,legacy,legacyBody,legacyCid,mutations} from
  './fixtures/effect-review-projection-vectors.mjs';

type Registry = Parameters<typeof correctedEffectReviewContracts>[0];
type Schema = Registry['artifact_schemas'][string];
const registry: Registry = JSON.parse(readFileSync('spec/contracts/actql-protocol-schemas.json', 'utf8'));
function properties(schema: Schema) {
  assert.ok(schema.properties);
  return schema.properties;
}
function items(schema: Schema) {
  assert.ok(schema.items);
  return schema.items;
}
function alternatives(schema: Schema) {
  assert.ok(schema.oneOf);
  return schema.oneOf;
}

test('Effect review reuses the exact closed strength guard change and ResourceRef owners', () => {
  const member = properties(items(properties(registry.artifact_schemas.effect_preview).effects));
  const review = registry.artifact_schemas.review_projection;
  const fields = properties(review);
  const row = items(fields.displayed_rows);
  const rowFields = properties(row);
  const changes = properties(items(member.changes));
  assert.ok(review.required && row.required);
  assert.equal(review.required.length, 14);
  assert.equal(review.additionalProperties, false);
  assert.equal(row.additionalProperties, false);
  for (const name of ['preview_strength', 'target_guard', 'intended_changes']) {
    assert(!row.required.includes(name), 'legacy absent bytes remain structurally admitted');
    assert.deepEqual(rowFields[name], name === 'preview_strength' ? member[name] : changes[name]);
  }
  assert.deepEqual(row.required, ['effect_id', 'row_preview_cid', 'target_row_identity', 'before', 'after']);
  assert.deepEqual(rowFields.before, {});
  assert.deepEqual(rowFields.after, {});
  const identity = changes.target_row_identity;
  assert.deepEqual(rowFields.target_row_identity, identity);
  assert.deepEqual(alternatives(identity).filter(branch => branch.type === 'array'), [
    {type: 'array', minItems: 2, items: {type: 'string'}},
  ]);
  const displayedEffects = items(properties(fields.displayed_scope).effects);
  for (const scope of [member.target, properties(displayedEffects).target]) {
    const shapes = alternatives(scope);
    assert.equal(shapes.length, 3, 'only String, field selector and the closed ResourceRef');
    assert.deepEqual(shapes.at(-1), registry.schemas.resource_ref);
    assert.equal(properties(shapes[1]).field.type, 'string');
  }
});

test('scoped review generation preserves every unrelated adopted schema and old alternatives',()=>{
  const next=correctedEffectReviewContracts(registry);
  assert.deepEqual(next,registry,'read-only review freshness');
  const changed=structuredClone(registry);
  delete properties(items(properties(changed.artifact_schemas.review_projection).displayed_rows)).target_guard;
  const refreshed=correctedEffectReviewContracts(changed);
  for(const [name,schema]of Object.entries(registry.artifact_schemas)){
    if(!['effect_preview','review_projection'].includes(name))assert.deepEqual(refreshed.artifact_schemas[name],schema,name);
  }
  assert.deepEqual(refreshed,registry);
  for(const name of ['effect_preview','review_projection'])assert.equal(
    registry.artifact_schema_cids[name],machineCid(registry.artifact_schemas[name]));
});

test('independent Effect review preimages and historical absence have fixed identities',()=>{
  assert.deepEqual(vectors.map(value=>value.cid),expectedCids);
  for(const v of vectors){
    assert.equal(hash(v.body),v.cid);assert.equal(canonicalText(v.review),v.reviewWire);
    assert.equal(v.review.displayed_rows[0].preview_strength,v.preview.effects[0].preview_strength);
    for(const name of ['before','after','target_guard','intended_changes'] as const)assert.deepEqual(
      v.review.displayed_rows[0][name],v.preview.effects[0].changes[0][name]);
  }
  verifyIdentity(legacyBody,legacyCid);assert.equal(legacy.review_projection_cid,legacyCid);
  assert.notEqual(legacyCid,expectedCids[0]);
  assert(mutations.length>=35,'all fourteen top fields and original row/scope/policy bindings');
});

test('no-control schema pattern alias retains exact existing finite matcher meaning',()=>{
  const module=readFileSync('scripts/run-publication-protocol.mjs','utf8');
  assert(module.includes("case '^[^\\\\u0000-\\\\u001f\\\\u007f]+(?![\\\\s\\\\S])': return 9;"));
  const exact=/^[^\u0000-\u001f\u007f]+(?![\s\S])/u;
  assert(exact.test('original-e\u0301'));for(const value of ['', 'x\n','x\r','x\u007f'])assert(!exact.test(value));
});

test('independent Python SHA agrees on literal legacy and exact Unicode data preimages',()=>{
  const bodies=[...vectors.map(value=>value.body),legacyBody];
  const actual=JSON.parse(execFileSync('python3',['-B','-c',
    'import sys,json,hashlib; b=json.load(sys.stdin); print(json.dumps(["sha256:"+hashlib.sha256(json.dumps(v,ensure_ascii=False,sort_keys=True,separators=(",",":")).encode("utf-8")).hexdigest() for v in b]))'],
  {input:JSON.stringify(bodies),encoding:'utf8',timeout:15000}));
  assert.deepEqual(actual,[...expectedCids,legacyCid]);
  const exact = vectors.at(-1)?.review.displayed_rows[0];
  assert.ok(exact);
  const value = exact.before.value;
  assert.ok(value && typeof value === 'object' && !Array.isArray(value));
  const fields: Readonly<Record<string, unknown>> = value;
  assert.equal(Object.keys(fields).length, 3);
  assert.notEqual(fields['e\u0301'], fields['é']);
  assert.equal(fields.line, 'raw\r\n');
});
