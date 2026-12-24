import {connect, open, type HostCapacityPolicy, type HostLookupExecutionPolicy} from '@actql/node';
import {publishEffect} from '@actql/local-node';
import {openInstalledRemoteHttpHost, type InstalledRemoteHostOptions} from '@actql/local-node/http-host';

// HTTPS selects these policies from the adopted Host configuration.
type AdoptedPolicies = 'hostCapacityPolicy' | 'hostLookupExecutionPolicy' |
  'sourceNamespace' | 'sourceSelectorNamespace' | 'sourceFreeMaxWork';
type Assert<T extends true> = T;
export type RemotePoliciesComeFromAdoption =
  Assert<Extract<AdoptedPolicies, keyof InstalledRemoteHostOptions> extends never ? true : false>;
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
// @ts-expect-error The adopted Host establishes the Source namespace.
void connect({mode: 'local', owner: 'local', installation: {sourceNamespace: 'queries'}});
// @ts-expect-error A partial map is not a complete capacity policy.
void connect({mode: 'local', owner: 'local', installation: {hostCapacityPolicy: {max_effect_items: 1}}});
// @ts-expect-error Capacity values are numeric contract fields.
void connect({mode: 'local', owner: 'local', installation: {hostCapacityPolicy: {...policy, max_effect_items: '1'}}});
// @ts-expect-error A caller cannot mutate the selected policy through its public type.
policy.max_effect_items = 2;

// @ts-expect-error The adopted Host establishes the selector namespace.
void connect({mode: 'local', owner: 'local', installation: {sourceSelectorNamespace: 'registrations'}});

const lookup: HostLookupExecutionPolicy = {
  version: 'actql-lookup-execution-policy/0.1', max_network_attempts_per_request: 3,
  max_request_bytes_per_attempt: 4096, max_total_request_bytes: 32768,
  max_total_response_bytes: 32768, max_total_decoded_response_bytes: 32768,
  max_total_duration_ms: 30000,
};
// @ts-expect-error Connections use the Host's adopted lookup policy.
void connect({mode: 'local', owner: 'local', installation: {hostLookupExecutionPolicy: lookup}});
void publishEffect({hostLookupExecutionPolicy: lookup});
// @ts-expect-error Lookup ceilings are a complete closed contract.
void publishEffect({hostLookupExecutionPolicy: {max_total_request_bytes: 1}});
// @ts-expect-error A caller cannot mutate the captured policy through its public type.
lookup.max_total_response_bytes = 1;

// @ts-expect-error A Local connection cannot supply its own value policy authority.
void open({installation: {verifyRequestValuePolicy: () => undefined}});
// @ts-expect-error An adopted Host selects its result policy.
void open({installation: {resultDataPolicy: {}}});
// @ts-expect-error Local uses the adopted Result publication contract.
void open({installation: {retainedRelationOutput: true}});
// @ts-expect-error Connector tables belong to explicit publication.
void open({installation: {connectorTable: undefined}});
void open({installation: {authorization: {observe() {}}}});
void open({installation: {authorization: {decide() {}}}});
// @ts-expect-error The Host only accepts an authorization record with an actual callback.
void open({installation: {authorization: {}}});
// @ts-expect-error Answering authorities are selected by the adopted Host.
void open({installation: {authorization: {observe() {}, answeringAuthorities: ['app']}}});

// Finite source-free runtime work is a Host installation selection, distinct
// from the normative capacity contract and compiler/check work.
void open({installation: {sourceFreeMaxWork: 30000000}});
void connect({mode: 'local', installation: {sourceFreeMaxWork: 30000000}});
// @ts-expect-error Work selection is a numeric signed-Int boundary, not text.
void open({installation: {sourceFreeMaxWork: '30000000'}});

// Finite memory selects the initial Request/Run ceiling, not an allocation.
const memory = {retainedBytes: 1073741824, executionBytes: 1073741824} as const;
void open({installation: {requestMemory: memory}});
void connect({mode: 'local', installation: {requestMemory: memory}});
void openInstalledRemoteHttpHost({directory: '/tmp/typecheck-only',
  authenticate: () => 'owner', authorization: httpsAuthorization, requestMemory: memory});
// @ts-expect-error Both independent byte ceilings are required.
void open({installation: {requestMemory: {retainedBytes: 1073741824}}});
// @ts-expect-error Byte ceilings are exact numeric configuration, not text.
void open({installation: {requestMemory: {retainedBytes: '1073741824', executionBytes: 1073741824}}});
