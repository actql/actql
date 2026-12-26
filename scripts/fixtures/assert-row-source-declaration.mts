import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {checked} from '../../adapters/host-common/runtime-result.mjs';
import {clientProgramRowSourceDeclarationJson, clientProgramRowSourceRestoreRelationDeclaration}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import type {FixtureSourceDeclaration} from './declared-source-environment.mjs';

// Use the checkout bridge only in the declaration test. The packed consumer
// receives the authored catalog, contracts and evidence as plain data.
export function assertRowSourceDeclaration(
  expected: FixtureSourceDeclaration & {catalog_cid: string},
  connectorId: string, registration: string, revision: string,
  view: {resource: string; resource_kind: string; schema_wire: string; facts_wire: string},
) {
  const schema_cid = 'sha256:' + createHash('sha256').update(view.schema_wire).digest('hex');
  const original = checked(clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, registration, revision, JSON.stringify({views: [{...view, schema_cid}]}), expected.catalog_cid));
  const actual = JSON.parse(clientProgramRowSourceDeclarationJson(original)) as Record<string, unknown>;
  for (const [key, value] of Object.entries(expected)) assert.deepEqual(actual[key], value, key);
}
