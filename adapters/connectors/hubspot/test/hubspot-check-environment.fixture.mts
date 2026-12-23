import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';

export const hubSpotSchemaWire = '{"amount":{"nullable":true,"precision":38,"scale":10,"type":"decimal"},"id":{"nullable":false,"type":"string"},"tags":{"items":{"nullable":false,"type":"string"},"nullable":true,"type":"array"}}';

export async function hubSpotCheckEnvironment(local: URL, schemaWire: string) {
  const [moon, publication, runtimeResult, base]: [
    typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
    typeof import('../../../host-node/installed-row-source-environment.mjs'),
    typeof import('../../../host-common/runtime-result.mjs'), string,
  ] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    import(new URL('adapters/host-common/runtime-result.mjs', local).href),
    readFile(new URL('spec/local-check-environment.json', local), 'utf8'),
  ]);
  const declaration = runtimeResult.checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
    'hubspot', 'hubspot', 'hubspot/0.1', JSON.stringify({views: [{
      resource: 'companies', resource_kind: 'object', schema_wire: schemaWire,
      schema_cid: 'sha256:' + createHash('sha256').update(schemaWire).digest('hex'),
      facts_wire: '{"relation_keys":{"candidate_keys":[["id"]]}}',
    }]}), undefined));
  return publication.rowSourceCheckEnvironment(base.trimEnd(),
    JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration))).wire;
}
