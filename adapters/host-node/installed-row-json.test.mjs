// Typed JSON values through the real installed row Effect, checked Program,
// Preview, the combined Journal and restart. Only the provider transport and its
// credential Site are test doubles; neither performs network I/O. A neutral
// Mapping is intentional: Salesforce fields and the row-source declaration
// generator do not currently support JSON write fields.
// Source identities bind raw Effect literal keys before target typing.
// Checked Object fields still normalize identifiers; checked JSON payloads
// retain exact data keys. The fixture uses the existing inline literal form.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {inspect} from 'node:util';
import {withFixtureConnector} from
  '../host-common/connector-manifest.fixture.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {createInstalledRowEffect} from './installed-row-effect.mjs';
import {createLocalAuthorizationGate} from './local-account-config.mjs';
import {currentEffectLiteralKeyVectors} from '../../scripts/effect-literal-key-vectors.mjs';

const target = 'connector://fixture/records';
const connection = 'fixture:records';
const mappingRef = 'mapping:fixture.records.json.v1';
const recordId = 'record-1';
const transportLimit = 16_384;

// Independent expected-byte encoder: fixtures already contain valid finite
// JSON values. In particular this does not call the SDK encoder under test.
const dataJson = value => {
  if (Array.isArray(value)) return `[${value.map(dataJson).join(',')}]`;
  if (value !== null && typeof value === 'object') {
    return `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${dataJson(value[key])}`).join(',')}}`;
  }
  const wire = JSON.stringify(value);
  assert.notEqual(wire, undefined, 'fixture values must be JSON');
  return wire;
};
const cid = value => `sha256:${createHash('sha256')
  .update(dataJson(value), 'utf8').digest('hex')}`;
const withoutSelf = (value, key) => {
  const body = {...value};
  delete body[key];
  return cid(body);
};
const diagnostic = error => inspect(error, {depth: 8});

function programFor(payload) {
  return {version: 'actql/0.1', id: 'installed-json-update', stages: [{
    id: 'source', inputs: {}, steps: [
      {values: {schema: {id: {type: 'string', nullable: false}},
        rows: [{id: recordId}]}, as: 'selected'},
    ], results: {rows: {from: 'selected', fields: ['id']}},
    effects: {save: {update: {target, mapping: mappingRef,
      from: {result: 'rows'}, id: 'id', set: {payload: {literal: payload}}}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

async function mappingEnvironment(payloadContract = {nullable: false, type: 'json'}, kind = 'update') {
  const environment = JSON.parse(await readFile(new URL(
    '../../spec/local-check-environment.json', import.meta.url), 'utf8'));
  const schema = {additional_properties: false, fields: {
    Id: {nullable: false, type: 'string'},
    payload: payloadContract,
  }, nullable: false, type: 'object'};
  const mapping = {
    connector_manifest_cid: withFixtureConnector(environment, target),
    conversions: [], mapping_contract_cid: '', mapping_ref: mappingRef,
    minimum_approval: 'none',
    permission_rules: [{effect_kind: kind, permissions: [`scope:${kind}`],
      selector_class: kind === 'create' ? 'none' : 'id', write_fields: ['payload']}],
    primary_identity: 'Id', required_fields: [],
    required_permissions: [],
    resource_identity_cid: cid({resource: target}),
    row_mapping: kind === 'create' ? {payload: {field: 'payload', null_behavior: 'reject'}} : {},
    schema: 'actql.mapping_contract/0.1', target_ref: target,
    target_schema: schema, target_schema_identity: cid(schema),
    version: 'fixture', writable_fields: ['payload'],
  };
  mapping.mapping_contract_cid = withoutSelf(mapping, 'mapping_contract_cid');
  environment.mapping_contracts = [mapping];
  environment.evidence_bundle_cid = withoutSelf(environment,
    'evidence_bundle_cid');
  const environmentWire = dataJson(environment);
  assert.ok(moon.clientProgramCheckEnvironment(environmentWire,
    environment.evidence_bundle_cid,
    false, false, true, false, false, false, false),
  'the neutral JSON Mapping must pass the actual Check Environment');
  return {environmentWire, mapping};
}





function responseRecords(root) {
  const database = new DatabaseSync(join(root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const records = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
    return {
      responses: records.all('client_effect_response_bytes').map(({body}) => Buffer.from(body).toString('utf8')),
      outcomes: records.all('client_effect_row_receipt').map(({body}) =>
        JSON.parse(Buffer.from(body).toString('utf8')).typed_outcome),
    };
  } finally {
    database.close();
  }
}














const literalKeyVectors = {cases: currentEffectLiteralKeyVectors()};

async function literalPreparation(payloadContract) {
  const {environmentWire} = await mappingEnvironment(payloadContract);
  const environment = moon.clientProgramCheckEnvironment(environmentWire,
    JSON.parse(environmentWire).evidence_bundle_cid,
    false, false, true, false, false, false, false);
  assert.ok(environment);
  // Only the authored JSON checker vectors below use this raw input port.
  // This returns no Request/Run owner or provider permission.
  return request => {
    const document = request.kind === 'program'
      ? JSON.stringify(request.input) : request.input.text;
    const outcome = moon.clientProgramPrepareEffectComputationWithParameters(
      document, 'json', environment, undefined, []);
    const original = moon.clientProgramEffectPreparationReady(outcome);
    assert.ok(original, moon.clientProgramEffectPreparationIssueCode(outcome));
    return original;
  };
}

test('raw Effect literal source identities match independent Stage and Program vectors', async () => {
  const prepare = await literalPreparation({type: 'json', nullable: true});
  for (const vector of literalKeyVectors.cases) {
    for (const kind of ['program', 'aql']) {
      const program = programFor(vector.payload);
      const prepared = prepare({kind, parameters: null,
        input: kind === 'program' ? program : {format: 'json', text: JSON.stringify(program)}});
      assert.equal(moon.clientProgramEffectDefinitionCid(prepared),
        vector.expected_definition_cid, `${vector.name}: ${kind} definition`);
      assert.equal(moon.clientProgramEffectSemanticsCid(prepared),
        vector.expected_program_cid, `${vector.name}: ${kind} semantics`);
    }
  }
});





function createChildProgram() {
  return {version: 'actql/0.1', id: 'installed-create-original-child', stages: [{
    id: 'source', inputs: {}, steps: [{values: {schema: {
      payload: {type: 'string', nullable: false}}, rows: [{payload: 'original create'}]}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['payload']}},
    effects: {save: {create: {target, mapping: mappingRef, from: {result: 'rows'}}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}
