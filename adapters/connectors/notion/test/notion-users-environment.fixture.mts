import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {checked} from '../../../host-common/runtime-result.mjs';

const schema = '{"email":{"nullable":true,"type":"string"},"id":{"nullable":false,"type":"string"},"name":{"nullable":true,"type":"string"},"type":{"nullable":true,"type":"string"}}';
export async function notionUsersEnvironment(local: URL, connectorId: string) {
  const [moon, base]: [
    typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
    string,
  ] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
  ]);
  const declaration = checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, 'notion', 'notion/0.1', JSON.stringify({views: [{
      resource: 'users', resource_kind: 'notion_users', schema_wire: schema,
      schema_cid: 'sha256:' + createHash('sha256').update(schema).digest('hex'),
      facts_wire: '{"relation_keys":{"candidate_keys":[["id"]]}}',
    }]}), undefined));
  return declaredSourceFixtureEnvironment(base.trimEnd(),
    JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration))).wire;
}
