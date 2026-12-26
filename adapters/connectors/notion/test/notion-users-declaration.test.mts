import test from 'node:test';
import {assertRowSourceDeclaration} from '../../../../scripts/fixtures/assert-row-source-declaration.mjs';
import users from './notion-users-read-declaration.fixture.json' with {type: 'json'};

const schema = '{"email":{"nullable":true,"type":"string"},"id":{"nullable":false,"type":"string"},"name":{"nullable":true,"type":"string"},"type":{"nullable":true,"type":"string"}}';

test('the packed Notion users fixture matches its original Source declaration', () => {
  assertRowSourceDeclaration(users, 'workspace', 'notion', 'notion/0.1', {
    resource: 'users', resource_kind: 'notion_users', schema_wire: schema,
    facts_wire: '{"relation_keys":{"candidate_keys":[["id"]]}}',
  });
});
