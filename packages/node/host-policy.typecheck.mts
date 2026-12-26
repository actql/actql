import {connect, open, type HostCapacityPolicy, type HostLookupExecutionPolicy} from '@actql/node';
import {publishEffect} from '@actql/local-node';
import {openInstalledRemoteHttpHost, type InstalledRemoteHostOptions} from '@actql/local-node/http-host';

declare const httpsAuthorization: InstalledRemoteHostOptions['authorization'];
const policy: HostCapacityPolicy = {
  "max_aggregate_array_items": 1000,
  "max_artifact_bytes": 1000,
  "max_artifact_rows": 1000,
  "max_effect_items": 1000,
  "max_graph_input_edges": 1000,
  "max_graph_input_nodes": 1000,
  "max_graph_output_rows": 1000,
  "max_graph_paths": 1000,
  "max_infer_items": 1000,
  "max_model_input_tokens_per_item": 1000,
  "max_model_request_bytes_per_item": 1000,
  "max_model_total_duration_ms": 1000,
  "max_nested_value_bytes": 1000,
  "max_nested_value_depth": 1000,
  "max_relation_output_rows": 1000,
  "max_temporal_matches_per_key": 1000,
  "max_temporal_output_rows": 1000,
  "version": "actql-capacity-host-policy/0.1"
};
void connect({mode: 'local', owner: 'local', installation: {hostCapacityPolicy: policy}});

const lookup: HostLookupExecutionPolicy = {
  version: 'actql-lookup-execution-policy/0.1', max_network_attempts_per_request: 3,
  max_request_bytes_per_attempt: 4096, max_total_request_bytes: 32768,
  max_total_response_bytes: 32768, max_total_decoded_response_bytes: 32768,
  max_total_duration_ms: 30000,
};
void publishEffect({effectProfilePath: './effect.json'});
// @ts-expect-error Lookup limits come from the adopted Host policy.
void publishEffect({hostLookupExecutionPolicy: lookup});

void open({installation: {authorization: {observe() {}}}});
void open({installation: {authorization: {decide() {}}}});

// @ts-expect-error The adopted Run selects source-free work.
void open({installation: {sourceFreeMaxWork: 30000000}});

// Finite memory selects the initial Request/Run ceiling, not an allocation.
const memory = {retainedBytes: 1073741824, executionBytes: 1073741824} as const;
// @ts-expect-error The adopted Run selects both memory dimensions.
void open({installation: {requestMemory: memory}});
void openInstalledRemoteHttpHost({directory: '/tmp/typecheck-only',
  // @ts-expect-error HTTPS uses the same adopted Run.
  authenticate: () => 'owner', authorization: httpsAuthorization, requestMemory: memory});

declare const approvedModels: readonly import('@actql/node').InstalledModelSdkRegistration[];
declare const llm: NonNullable<InstalledRemoteHostOptions['llm']>;
void openInstalledRemoteHttpHost({directory: './state', authenticate: () => 'owner',
  authorization: httpsAuthorization, hostCapacityPolicy: policy, modelSdkRegistrations: approvedModels, llm});
