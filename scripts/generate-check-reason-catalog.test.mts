import './fixtures/structured-program-diagnostic-identities.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import type {JsonValue} from './historical-json.mjs';
import {readCheckReasonCatalog, validateCheckReasonCatalog, checkReasonSchemaFromCatalog} from './check-reason-catalog.mjs';
import {buildCheckReasonCatalog, generateCheckReasonCatalog} from './generate-check-reason-catalog.mjs';
const registry = JSON.parse(readFileSync(new URL('../spec/contracts/actql-protocol-schemas.json', import.meta.url), 'utf8'));
const catalog = readCheckReasonCatalog();
const fixed = JSON.parse(readFileSync(new URL('./fixtures/check-domain-carrier-identities.json', import.meta.url), 'utf8'));
const canonicalPreimage = (value: JsonValue): string => value && typeof value === 'object'
  ? Array.isArray(value) ? '[' + value.map(canonicalPreimage).join(',') + ']'
    : '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonicalPreimage(value[key])).join(',') + '}'
  : JSON.stringify(value);
test('public Reason catalog retains the canonical Parameter schema pin without substitution', () => {
  const expected = 'sha256:' + createHash('sha256')
    .update(canonicalPreimage(registry.schemas.canonical_value_contract)).digest('hex');
  assert.equal(expected, fixed.canonicalValueContractCid);
  const declarations = catalog.reason_schema.properties.facts.oneOf.filter(facts => facts.properties.admission);
  assert.equal(declarations.length, 1);
  const declaration = declarations[0].properties.admission;
  assert(declaration);
  assert.equal(declaration.properties.contract_schema_cid.const, expected);
  assert.deepEqual(catalog.reason_schema, registry.artifact_schemas.check_reason);
  const stale = structuredClone(catalog);
  const staleAdmission = stale.reason_schema.properties.facts.oneOf
    .find(facts => facts.properties.admission)?.properties.admission;
  assert(staleAdmission);
  Object.assign(staleAdmission.properties.contract_schema_cid, {const: 'sha256:' + '0'.repeat(64)});
  assert.throws(() => checkReasonSchemaFromCatalog(stale, expected),
    {code: 'ERR_ASSERTION', operator: 'strictEqual', expected,
      actual: 'sha256:' + '0'.repeat(64), message: /^StaleCheckReasonParameterContractSchema(?:\n|$)/u});
  assert.throws(() => buildCheckReasonCatalog(stale, registry),
    {code: 'ERR_ASSERTION', operator: 'strictEqual', expected,
      actual: 'sha256:' + '0'.repeat(64), message: /^StaleCheckReasonParameterContractSchema(?:\n|$)/u});
});
test('catalog generates current facts wire, SDK metadata and reference outputs with independently fixed current pins', () => {
  assert.equal(registry.artifact_schema_cids.check_reason,
    fixed.checkSchemas.reason.cid);
  assert.equal(registry.artifact_schema_cids.check_outcome,
    fixed.checkSchemas.outcome.cid);
  // The public catalog already names the current checked grammar. Generation
  // validates the original body instead of substituting an old template pin.
  assert.deepEqual(catalog.reason_schema, registry.artifact_schemas.check_reason);
  assert.deepEqual(checkReasonSchemaFromCatalog(catalog,
    fixed.canonicalValueContractCid),
    registry.artifact_schemas.check_reason);
  assert.deepEqual(registry.artifact_schemas.check_reason, fixed.checkSchemas.reason.body);
  assert.deepEqual(registry.artifact_schemas.check_outcome, fixed.checkSchemas.outcome.body);
  assert.equal(buildCheckReasonCatalog(catalog, registry).size, 4);
  generateCheckReasonCatalog();
});
test('catalog rejects malformed authoring and schema drift before generation', () => {
  const duplicate = structuredClone(catalog);
  Object.assign(duplicate, {entries: [...duplicate.entries, duplicate.entries[0]]});
  assert.throws(() => validateCheckReasonCatalog(duplicate));
  const leaked = structuredClone(catalog); Object.assign(leaked.entries[0], {private: 'provider-message'});
  assert.throws(() => validateCheckReasonCatalog(leaked));
  const malformed = structuredClone(catalog);
  const presentation = malformed.entries[0].presentation.default;
  assert(presentation);
  Object.assign(presentation, {english: ['']});
  assert.throws(() => validateCheckReasonCatalog(malformed));
  const missingMatch = structuredClone(catalog);
  const variant = missingMatch.entries.find(entry => entry.presentation.variants.length)?.presentation.variants[0];
  assert(variant);
  assert(Reflect.deleteProperty(variant, 'when'));
  assert.throws(() => validateCheckReasonCatalog(missingMatch));
  const changed = structuredClone(catalog);
  const required: unknown = Reflect.get(changed.reason_schema, 'required');
  assert(Array.isArray(required));
  required.push('severity');
  assert.throws(() => buildCheckReasonCatalog(changed, registry));
});

test('Native CLI advice is generated from the same catalog including conditional variants', () => {
  const native = buildCheckReasonCatalog(catalog, registry).get('src/cmd/native_client/check_reason_catalog.generated.mbt');
  assert(native);
  assert.match(native, /fn local_check_reason_presentation/u);
  for (const entry of catalog.entries) {
    assert(native.includes(JSON.stringify(entry.code)));
    for (const item of [entry.presentation.default, ...entry.presentation.variants].filter(item => item !== undefined)) {
      for (const text of item.english) assert(native.includes(JSON.stringify(text)));
    }
  }
  assert(native.includes('facts.get("issue") == Some(Json::string("expected_boolean"))'));
  assert(native.includes('_ => None'));
});
