import {createHash} from 'node:crypto';
import {canonicalText} from '../check-canonical-json.mjs';

export const nativeFixtureContractCid = (value: unknown) =>
  'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');

export const nativeFiniteGraphConstructionCapacity = {
  max_graph_construction_edges: 1000,
  max_graph_construction_input_rows: 1000,
  max_graph_construction_nodes: 1000,
};

// Numeric Local controls publish up to 100,000 rows through the same Store.
export const numericResultStore = {
  store_capacity_bytes: 33554432, store_objects: 32, store_record_bytes: 16777216,
};
export function numericPublicationCapacity(rows: number) {
  return {max_relation_output_rows: rows, max_artifact_rows: rows,
    max_artifact_bytes: numericResultStore.store_record_bytes};
}

// Explicit operator originals shared by the Native Local acceptance cases.
// The Host still admits and binds the policy to the first accepted Run.
export function nativeFiniteRunPolicyFixture(policyCid: string, configuredHttps = false) {
  const dependencies = [
    ['retention_contract', 'local-result-retention'],
    ['metadata_retention_policy', 'local-result-metadata'],
    ['clock_contract', 'local-clock'],
  ].map(([kind, name]) => {
    const body = {name, version: 'actql-installed-local-policy/0.1'};
    return {kind, cid: nativeFixtureContractCid(body), wire: canonicalText(body)};
  });
  const originals = {
    effective_data_policy_cid: policyCid,
    retention_contract_cid: dependencies[0].cid,
    metadata_retention_policy_cid: dependencies[1].cid,
    clock_contract_cid: dependencies[2].cid,
  };
  const retention = {
    version: 'actql-result-retention-policy/0.1', ...originals,
    available_until: '2099-01-01T00:00:00.000Z', delete_by: '2099-01-02T00:00:00.000Z',
    extension_ceiling_at: '2099-01-02T00:00:00.000Z', metadata_delete_by: '2099-01-03T00:00:00.000Z',
  };
  const availableForMs = configuredHttps ? 3600000 : 86400000;
  return {
    dependencies,
    retainedPolicy: {...retention, effective_retention_policy_cid: nativeFixtureContractCid(retention)},
    profile: {
      version: 'actql-local-run-policy-profile/0.1', ...originals,
      available_for_ms: availableForMs, delete_after_ms: availableForMs * 2,
      metadata_after_ms: 604800000, read_for_ms: availableForMs,
    },
  };
}
