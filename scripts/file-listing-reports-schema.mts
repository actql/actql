import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {machineCid} from './actql-spec-family.mjs';
import type {ArtifactRegistry} from './invocation-bindings-contract.mjs';
import type {ProtocolSchema} from './interactive-run-control-schema.mjs';

export type ListingRegistry = ArtifactRegistry & {
  schemas: Record<string, unknown>;
  schema_cids: Record<string, string>;
  registry_cid: string;
  artifact_schemas: {source_evidence: ProtocolSchema & {properties: Record<string, ProtocolSchema>}};
};

const cid = {type: 'string', pattern: '^sha256:[0-9a-f]{64}$'};
const count = {type: 'integer', minimum: 0, maximum: 2147483647};
const nullableText = {anyOf: [{type: 'string'}, {type: 'null'}]};
const reportRow = {
  type: 'object', additionalProperties: false,
  required: ['row_ordinal', 'resource_ref_cid', 'version', 'reported_media_type', 'media_type'],
  properties: {row_ordinal: count, resource_ref_cid: cid, version: nullableText,
    reported_media_type: nullableText, media_type: nullableText},
};
const inlineReports = {
  type: 'object', additionalProperties: false, required: ['row_count', 'rows'],
  properties: {row_count: count, rows: {type: 'array', items: reportRow}},
};
export const fileListingReportsSchema = Object.freeze({
  oneOf: [inlineReports, {
    type: 'object', additionalProperties: false, required: ['row_count', 'page_cids'],
    properties: {
      row_count: {...count, minimum: 1},
      page_cids: {type: 'array', minItems: 1, items: cid},
    },
  }] satisfies [ProtocolSchema, ProtocolSchema],
});
const pageVersion = 'actql-file-listing-report-page/0.1';
export const fileListingReportPageSchema = Object.freeze({
  $schema: 'https://json-schema.org/draft/2020-12/schema',
  $id: 'https://smooth.dev/schemas/actql-file-listing-report-page-0.1.json',
  title: 'actql-file-listing-report-page-0.1',
  type: 'object', additionalProperties: false,
  required: ['version', 'input_logical_cid', 'authority_scope_cid', 'snapshot_ref',
    'page_ordinal', 'first_row_ordinal', 'rows', 'report_page_cid'],
  properties: {
    version: {const: pageVersion},
    input_logical_cid: cid, authority_scope_cid: cid, snapshot_ref: cid,
    page_ordinal: count, first_row_ordinal: count,
    rows: {type: 'array', minItems: 1, items: reportRow},
    report_page_cid: cid,
  },
});

// Current protocol schema occurrences only. No fixture, stored body, signed
// receipt or historical hash is rewritten. Core/Row Owners separately enforce
// cardinality, ordinal, projection and original capture/custody binding.
export function applyFileListingReportsSchema(original: ListingRegistry) {
  const next = structuredClone(original);
  let occurrences = 0;
  function visit(node: unknown) {
    if (node === null || typeof node !== 'object') return;
    const value = node as ProtocolSchema;
    if (value.properties?.version?.const === 'actql-source-evidence/0.1') {
      assert.equal(value.type, 'object');
      assert.equal(value.additionalProperties, false);
      assert.ok(!value.required!.includes('file_listing_reports'),
        'The generic schema cannot infer listing kind or rewrite non-listing bodies');
      value.properties.file_listing_reports = structuredClone(fileListingReportsSchema);
      occurrences++;
    }
    for (const child of Object.values(value)) visit(child);
  }
  visit(next.artifact_schemas);
  assert.ok(occurrences > 0);
  next.artifact_schemas.file_listing_report_page = structuredClone(fileListingReportPageSchema);
  for (const [name, schema] of Object.entries(next.artifact_schemas)) {
    next.artifact_schema_cids[name] = machineCid(schema);
  }
  next.artifact_registry_cid = machineCid(next.artifact_schemas);
  return next;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  assert.ok(process.argv.length === 2 || process.argv.length === 3 && process.argv[2] === '--write');
  const path = 'spec/contracts/actql-protocol-schemas.json';
  const original: ListingRegistry = JSON.parse(readFileSync(path, 'utf8'));
  const next = applyFileListingReportsSchema(original);
  if (process.argv[2] === '--write') writeFileSync(path, JSON.stringify(next, null, 2) + '\n');
  else assert.deepEqual(original, next, 'Stale file-listing report schema or embedding');
}
