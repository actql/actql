import test from 'node:test';
import {assertRowSourceDeclaration} from '../../../../scripts/fixtures/assert-row-source-declaration.mjs';
import threads from './gmail-threads-read-declaration.fixture.json' with {type: 'json'};
import labels from './gmail-labels-read-declaration.fixture.json' with {type: 'json'};

const threadSchemaWire = '{"id":{"nullable":false,"type":"string"},"labels":{"items":{"nullable":false,"type":"string"},"nullable":false,"type":"array"},"last_message_date":{"nullable":true,"type":"timestamp"},"message_count":{"nullable":false,"type":"int64"},"subject":{"nullable":true,"type":"string"}}';
const labelSchemaWire = '{"id":{"nullable":false,"type":"string"},"name":{"nullable":false,"type":"string"},"type":{"nullable":false,"type":"string"}}';

for (const [resource, schema_wire, expected] of [
  ['threads', threadSchemaWire, threads],
  ['labels', labelSchemaWire, labels],
] as const) {
  test(`the packed Gmail ${resource} fixture matches its original Source declaration`, () => {
    assertRowSourceDeclaration(expected, 'mailbox', 'gmail', 'gmail/0.1', {
      resource, resource_kind: `gmail_${resource}`, schema_wire,
      facts_wire: '{"relation_keys":{"candidate_keys":[["id"]]}}',
    });
  });
}
