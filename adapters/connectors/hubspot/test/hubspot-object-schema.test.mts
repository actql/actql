import assert from 'node:assert/strict';
import test from 'node:test';
import * as provider from '../../../../_build/js/release/build/connectors/hubspot/host_node/host_node.js';
import * as common from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {checked} from '../../../host-common/runtime-result.mjs';

const properties = '{"results":[{"name":"amount","type":"number","fieldType":"number"},{"name":"tags","type":"enumeration","fieldType":"checkbox","options":[{"value":"a"},{"value":"b"}]}]}';
// Independently authored full Common field-map, not inferred from sample rows.
const expectedSchema = '{"amount":{"nullable":true,"precision":38,"scale":10,"type":"decimal"},"id":{"nullable":false,"type":"string"},"tags":{"items":{"nullable":false,"type":"string"},"nullable":true,"type":"array"}}';
const project = () => checked(provider.hubspotProjectProperties(Buffer.from(properties),
  'companies', 4096, 1000, 20, 10, 100));
const schema = (original: unknown) => checked(provider.hubspotObjectSchemaWire(original,
  ['tags', 'amount'], 3, 100, 4096, 100, 10));

test('actual provider schema restores through the original Common full relation declaration', () => {
  const original = project();
  assert.deepEqual(provider.hubspotPropertyCatalogNames(original), ['amount', 'tags']);
  assert.equal(provider.hubspotObjectRelationFactsWire(),
    '{"relation_keys":{"candidate_keys":[["id"]]}}');
  const wire = schema(original);
  assert.equal(wire, expectedSchema);
  const view = {resource: 'companies', resource_kind: 'object', schema_wire: wire,
    schema_cid: 'sha256:13fc10be1d9680b918191baa0c4c324da72be7479bd4dc6b8dc1ffa85db84b8b'};
  const restore = (original: typeof view) => checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    'hubspot-fixture', 'hubspot', 'hubspot/0.1', JSON.stringify({views: [original]}), undefined));
  const declaration = restore(view);
  const admitted = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration));
  assert.deepEqual(admitted.views[0].fields, ['amount', 'id', 'tags']);
  const carrier = admitted.contracts.map(JSON.parse).find((value: {kind: string}) => value.kind === 'carrier_schema');
  assert.deepEqual(carrier.body.fields, JSON.parse(expectedSchema));
  assert.throws(() => restore({...view, schema_cid: `sha256:${'0'.repeat(64)}`}),
    {code: 'MoonBitHostFailure'});
  assert.throws(() => restore({...view,
    schema_wire: wire.replace('"precision":38', '"precision":37')}),
  {code: 'MoonBitHostFailure'});
});
