// Benchmark-owned semantic projection for acquisition evidence comparison.
// Per-leg authority identities remain distinct and are checked within each
// evidence chain; they are never normalized into a shared fake identity.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {benchmarkEnvironment} from
  '../../../../../benchmarks/retained-results/environment.mjs';
import {workloads} from '../../../../../benchmarks/retained-results/fixtures.mjs';
import type {retainedCase} from '../../../../../benchmarks/retained-results/fixtures.mjs';
import {canonicalText} from '../../../../../scripts/check-canonical-json.mjs';

type Fixture = ReturnType<typeof retainedCase>;
type Environment = {
  source_views: {contract_cid: string; output: {schema: {cid: string}; data_policy: {cid: string}}}[];
  contract_registry: {cid: string; body: {fields?: Record<string, unknown>; source_ref?: string}}[];
};
type Measurement = {rows: number; bytes: number; cid: string; fields: readonly string[]};
type ActualAccess = {scope_cid: string; provider_scope_cid: string | null;
  received_rows: number; received_fields: readonly string[]; received_bytes: number};
type Output = {contract_cid: string; row_count: number; rows_cid: string};
type RecordEvidence = {issuer: string; attempt: string; version: string; role: string; snapshot: unknown;
  requirement_cid: string; scan_scope_cid: string; actual_access: ActualAccess; output: Output};
export type AcquisitionEvidence = {records: readonly RecordEvidence[];
  observation: {owner: {program_source_cid: string; stage: string; input: string};
    requirement_cid: string; source_ref: string; source_contract_cid: string; parameter_values_cid: string;
    resolved_request_cid: string; version: string; snapshot: unknown;
    retention: string; actual_access: ActualAccess; output: Output;
    coverage: {scope_cid: string; source_validation_evidence_cid: string;
      filter_evidence_cid: string; select_evidence_cid: string}}};

const cidPattern = /^sha256:[0-9a-f]{64}$/;
const hash = (value: unknown) => `sha256:${createHash('sha256')
  .update(canonicalText(value)).digest('hex')}`;
const evidenceContractCid = hash(JSON.parse(readFileSync(new URL(
  '../../../../../spec/contracts/actql-query-process-evidence.json',
  import.meta.url,
), 'utf8')));

function assertCid(value: string, label: string) {
  assert.equal(typeof value, 'string', label);
  assert.match(value, cidPattern, label);
}

function fixtureMaterial(fixture: Fixture) {
  const environment: Environment = JSON.parse(benchmarkEnvironment(fixture).text);
  assert.equal(environment.source_views.length, 1);
  const view = environment.source_views[0];
  const contract = (cid: string) => environment.contract_registry.find(value =>
    value.cid === cid);
  const rowContract = contract(view.output.schema.cid);
  const policyContract = contract(view.output.data_policy.cid);
  assert(rowContract && policyContract, 'MissingBenchmarkAcquisitionContract');
  const fields = fixture.workload === workloads[2]
    ? [...fixture.fields].sort() : ['id'];
  const outputContractCid = hash(Object.fromEntries(fields.map(name => {
    const value = rowContract.body.fields![name];
    assert(value, `MissingBenchmarkField:${name}`);
    return [name, value];
  })));
  const parameterValuesCid = hash({
    values: {minimum: fixture.minimum},
    version: 'actql-parameter-values/0.1',
  });
  const resolvedRequestCid = hash({});
  const sourceRef = policyContract.body.source_ref!;
  const sourceContractCid = view.contract_cid;
  const scopeCid = hash({
    resolved_request_cid: resolvedRequestCid,
    source_contract_cid: sourceContractCid,
    source_ref: sourceRef,
    version: 'actql-query-scan-scope/0.1',
  });
  return Object.freeze({
    fields: Object.freeze([...fields]),
    outputContractCid,
    parameterValuesCid,
    resolvedRequestCid,
    sourceRef,
    sourceContractCid,
    scopeCid,
  });
}

export function equivalentAcquisitionMetadata(fixture: Fixture, output: Measurement) {
  const material = fixtureMaterial(fixture);
  assert(Number.isSafeInteger(output.rows) && output.rows >= 0);
  assert(Number.isSafeInteger(output.bytes) && output.bytes >= 0);
  assertCid(output.cid, 'InvalidAcquisitionOutputCid');
  assert.deepEqual(output.fields, material.fields, 'NoncanonicalResultReceiptFields');
  return Object.freeze({
    version: 'actql-query-observation/0.1',
    evidenceContractCid,
    owner: Object.freeze({stage: 'acquire', input: 'remote'}),
    sourceRef: material.sourceRef,
    sourceContractCid: material.sourceContractCid,
    parameterValuesCid: material.parameterValuesCid,
    resolvedRequestCid: material.resolvedRequestCid,
    snapshot: null,
    scopeCid: material.scopeCid,
    recordRoles: Object.freeze(['source_validation', 'filter', 'select']),
    actualAccess: Object.freeze({
      receivedRowsCid: output.cid,
      receivedRows: output.rows,
      receivedFields: Object.freeze([...output.fields]),
      receivedBytes: output.bytes,
    }),
    output: Object.freeze({
      contractCid: material.outputContractCid,
      rowsCid: output.cid,
      rowCount: output.rows,
    }),
    retention: 'process',
  });
}

export function productAcquisitionMetadata(fixture: Fixture, evidence: AcquisitionEvidence) {
  assert(evidence && Array.isArray(evidence.records) && evidence.observation,
    'MissingProductAcquisitionEvidence');
  const {records, observation} = evidence;
  const material = fixtureMaterial(fixture);
  const access = observation.actual_access;
  assert.deepEqual(records.map(value => value.role), ['source_validation', 'filter', 'select']);
  assertCid(observation.requirement_cid, 'InvalidAcquisitionRequirementCid');
  assertCid(observation.owner.program_source_cid, 'InvalidAcquisitionProgramSourceCid');
  assert(records[0].issuer.length > 0 && records[0].attempt.length > 0);
  for (const record of records) {
    assert.equal(record.version, 'actql-query-process-evidence/0.1');
    assert.equal(record.issuer, records[0].issuer);
    assert.equal(record.attempt, records[0].attempt);
    assert.equal(record.requirement_cid, observation.requirement_cid);
    assert.equal(record.scan_scope_cid, material.scopeCid);
    assert.equal(record.snapshot, null);
    assert.equal(canonicalText(record.actual_access), canonicalText(access));
    assert.equal(canonicalText(record.output), canonicalText(observation.output));
  }
  const recordCids = records.map(hash);
  assert.equal(canonicalText(observation.coverage), canonicalText({
    complete: true,
    filter_evidence_cid: recordCids[1],
    scope_cid: material.scopeCid,
    select_evidence_cid: recordCids[2],
    source_validation_evidence_cid: recordCids[0],
  }));
  assert.equal(observation.version, 'actql-query-observation/0.1');
  assert.equal(observation.owner.stage, 'acquire');
  assert.equal(observation.owner.input, 'remote');
  assert.equal(observation.source_ref, material.sourceRef);
  assert.equal(observation.source_contract_cid, material.sourceContractCid);
  assert.equal(observation.parameter_values_cid, material.parameterValuesCid);
  assert.equal(observation.resolved_request_cid, material.resolvedRequestCid);
  assert.equal(observation.snapshot, null);
  assert.equal(observation.retention, 'process');
  assert.equal(access.provider_scope_cid, null);
  assert.equal(access.scope_cid, hash({
    version: 'actql-query-access-scope/0.1',
    requirement_cid: observation.requirement_cid,
    received_fields: access.received_fields,
    received_rows_cid: observation.output.rows_cid,
  }));
  assert.equal(observation.output.contract_cid, material.outputContractCid);
  assert.equal(observation.output.row_count, access.received_rows);
  return equivalentAcquisitionMetadata(fixture, {
    cid: observation.output.rows_cid,
    rows: access.received_rows,
    fields: access.received_fields,
    bytes: access.received_bytes,
  });
}
