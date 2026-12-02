import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {machineCid} from './actql-spec-family.mjs';
import {applyContentGenerationSchema} from './content-generation-contract.mjs';
import type {ProtocolSchema} from './interactive-run-control-schema.mjs';

type ObjectSchema = ProtocolSchema & {properties: Record<string, ProtocolSchema>; required: string[]};
type ContentRef = {properties: {metadata: {properties: {issuer_evidence: ObjectSchema}}}};
export type MediaRegistry = Parameters<typeof applyContentGenerationSchema>[0] & {
  schemas: Record<string, unknown> & {content_ref: ContentRef};
  schema_cids: Record<string, string>;
  registry_cid: string;
};

// Closed schema contribution for the existing Content issuer evidence. This
// function does not write a registry, repin history, or grant Ref authority.
// Coordinate both current occurrences and their dependent pins before adoption.
const report = Object.freeze({type: 'string', minLength: 1, maxLength: 256});
const condition = Object.freeze({
  if: {properties: {issuer_kind: {const: 'connector_capture'}}, required: ['issuer_kind']},
  then: {required: ['reported_media_type']},
  else: {not: {required: ['reported_media_type']}},
});
const fields = ['version', 'issuer_kind', 'issuer_contract_cid', 'content_store_cid',
  'workspace_scope_cid', 'content_cid', 'effective_data_policy_cid',
  'capture_authority_cid', 'evidence_cid'];

export function capturedMediaEvidenceSchema(original: ObjectSchema) {
  assert.equal(original.type, 'object');
  assert.equal(original.additionalProperties, false);
  assert.equal(original.properties.version.const, 'actql-content-issuer-evidence/0.1');
  assert.deepEqual(original.properties.issuer_kind.enum, ['connector_capture', 'content_derivation']);
  assert.deepEqual([...original.required].sort(), [...fields].sort());
  assert.deepEqual(Object.keys(original.properties).filter(name => name !== 'reported_media_type').sort(),
    [...fields].sort());
  const schema = structuredClone(original);
  if (Object.hasOwn(schema.properties, 'reported_media_type')) {
    assert.deepEqual(schema.properties.reported_media_type, report);
    assert.deepEqual(schema.allOf, [condition]);
    return schema;
  }
  assert.equal(schema.allOf, undefined, 'do not overwrite another closed evidence rule');
  schema.properties.reported_media_type = structuredClone(report);
  schema.allOf = [structuredClone(condition)];
  // This is a character bound only. Core separately enforces the existing
  // 256 UTF-8 byte MIME limit; neither bound is physical reservation evidence.
  return schema;
}

// Update only current normative schemas. The existing generation owner embeds
// that exact same Ref body and refreshes its artifact identities. Fixed data
// vectors, historical evidence and unrelated source bodies are not rewritten.
export function applyCapturedMediaEvidenceSchema<Registry extends MediaRegistry>(original: Registry) {
  let registry = structuredClone(original);
  registry.schemas.content_ref.properties.metadata.properties.issuer_evidence =
    capturedMediaEvidenceSchema(registry.schemas.content_ref.properties.metadata.properties.issuer_evidence);
  registry.schema_cids.content_ref = machineCid(registry.schemas.content_ref);
  registry.registry_cid = machineCid(registry.schemas);
  registry = applyContentGenerationSchema(registry);
  return registry;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  assert.ok(process.argv.length === 2 || process.argv.length === 3 && process.argv[2] === '--write');
  const path = 'spec/contracts/actql-protocol-schemas.json';
  const original: MediaRegistry = JSON.parse(readFileSync(path, 'utf8'));
  const next = applyCapturedMediaEvidenceSchema(original);
  if (process.argv[2] === '--write') writeFileSync(path, JSON.stringify(next, null, 2) + '\n');
  else assert.deepEqual(original, next, 'Stale captured MIME evidence schema or embedding');
}
