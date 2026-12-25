// Independent installed-app contract and oracle for acquired input inference.
import assert from 'node:assert/strict';
import type {FixtureEnvironment} from './source-multi-infer-evidence.mjs';
import {canonical, cid} from './installed-infer-fixture.mjs';

export {canonical, cid};

export const sourceRef = 'connector://crm/main/r#v';
export const instructions = 'Classify the acquired row.';

export const program = {version: 'actql/0.1', id: 'packed-acquired-infer',
  stages: [{id: 'main', inputs: {source: {connector: 'crm/main', resource: 'r'}},
    steps: [{filter: 'id > 0'}, {select: ['id', 'amount']},
      {assert_rows: {unique_by: ['id']}},
      {infer: {contract: 'model-task:packed-acquired-risk.v1', key: 'id',
        input: {text: {literal: 'urgent'}}}, as: 'captured'}],
    results: {captured: {from: 'captured',
      fields: ['id', 'outcome', 'value']}}}],
  results: {answer: {from: {stage: 'main', result: 'captured'}}}};

export function configureAcquiredInferSource<T extends FixtureEnvironment>(environment: T,
  hostPolicy: FixtureEnvironment['host_policy_profile'], classification: 'public' | 'restricted' = 'public') {
  const policy = environment.contract_registry.find(item => item.kind === 'data_policy')!;
  const {cid: oldPolicy, ...policyBody} = policy;
  assert.equal(cid(policyBody), oldPolicy);
  policy.body.classification = classification;
  policy.cid = cid({...policyBody, body: policy.body});
  const schema = environment.contract_registry.find(item => item.kind === 'carrier_schema')!;
  const {cid: oldSchema, ...schemaBody} = schema;
  assert.equal(cid(schemaBody), oldSchema);
  schema.body.fields.amount = {nullable: true, type: 'string'};
  schema.cid = cid({...schemaBody, body: schema.body});
  const view = environment.source_views[0]!;
  const {contract_cid: oldView, ...viewBody} = view;
  assert.equal(cid(viewBody), oldView);
  view.output.data_policy.cid = policy.cid;
  view.output.schema.cid = schema.cid;
  view.contract_cid = cid({...viewBody, output: view.output});
  const catalog = environment.connector_catalogs[0]!;
  catalog.contracts = environment.contract_registry.map(item => structuredClone(item))
    .sort((a, b) => a.cid < b.cid ? -1 : a.cid > b.cid ? 1 : 0);
  catalog.source_views = [structuredClone(view)];
  delete catalog.catalog_cid;
  catalog.catalog_cid = cid(catalog);
  for (const capability of environment.connector_capabilities) {
    capability.source_contract_cid = view.contract_cid;
    capability.source_view_contract_cid = view.contract_cid;
    capability.capability_contract_cids = [...new Set([...capability.capability_contract_cids,
        'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3'])].sort();
  }
  for (const snapshot of environment.schema_snapshots) {
    snapshot.carrier_schema_contract_cid = schema.cid;
    snapshot.source_contract_cid = view.contract_cid;
    snapshot.source_view_contract_cid = view.contract_cid;
    snapshot.source_data_policy_cid = policy.cid;
    snapshot.data_classification = classification;
  }
  environment.host_policy_profile = hostPolicy;
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = cid(environment);
  // Use the contributing Source policy and the separately derived response
  // policy. Model output has unknown provenance even when input is public.
  const response = cid({version: 'actql-source-response-policy/0.1',
    classification, minimum_classification: null,
    source_data_policy_cid: policy.cid, source_ref: sourceRef,
    source_view_contract_cid: view.contract_cid});
  return {environment, dataPolicy: {
    version: 'actql-effective-data-policy/0.1',
    classification: 'unknown', unknown_provenance: true,
    source_data_policy_cids: [policy.cid], source_response_policy_cids: [response],
  }};
}

export const expected = [{id: 1, outcome: 'ok',
  value: {reason: null, risk: 'high'}}];

export function configuration(base: Record<string, unknown>) {
  const input = {additional_properties: false,
    fields: {text: {nullable: true, type: 'string'}},
    nullable: false, type: 'object'};
  const output = {additional_properties: false, fields: {
    reason: {nullable: true, type: 'string'},
    risk: {nullable: false, type: 'string'}}, nullable: false, type: 'object'};
  const bodies = [
    {version: 'actql-model-prompt/0.1', payload: {
      format: 'packed-acquired-risk/0.1', instructions}},
    {version: 'actql-model-retry-policy/0.1', retryable_failures: []},
    {version: 'actql-model-backoff/0.1', delays_ms: []},
  ].map(body => ({cid: cid(body),
    bodyWire: canonical({...body, self_cid: cid(body)})}));
  const task = {
    schema: 'actql.model_task/0.1', task_id: 'model-task:packed-acquired-risk.v1',
    version: '1', task_kind: 'structured_generate',
    authored_model_selector: 'packed-acquired-risk-model',
    connector_id: 'models/packed', input_contract: input,
    input_schema_cid: cid(input), output_contract: output,
    output_schema_cid: cid(output), prompt_template_cid: bodies[0].cid,
    max_items: 2, generation_config: {max_output_tokens: 32,
      seed_requested: -7, temperature: 0, top_p: 1},
    data_handling: {accepted_classifications: ['public', 'internal'],
      allowed_regions: ['fixture-region'],
      contract_cid: `sha256:${'a'.repeat(64)}`,
      retention: 'none', training_use: 'forbidden'},
    retrieval_policy: 'none', streaming: false, tool_policy: 'none',
  };
  const taskCid = cid(task);
  const {evidence_bundle_cid: ignored, ...environment} = base;
  void ignored;
  environment.model_task_contracts = [{...task, contract_cid: taskCid}];
  const execution = {version: 'actql-model-execution-contract/0.1',
    model_task_contract_cid: taskCid,
    retry_classification_contract_cid: bodies[1].cid,
    backoff_contract_cid: bodies[2].cid, max_attempts_per_slot: 1,
    max_total_attempts: 1, max_total_cost_units: 0,
    max_total_duration_ms: 500, max_total_wire_bytes: 66536,
    max_total_token_reservation: 33, media_input_contracts: {},
    default_publication: 'outcomes'};
  return {taskCid, installation: Object.freeze({
    environmentWire: canonical({...environment,
      evidence_bundle_cid: cid(environment)}),
    executionContracts: Object.freeze([Object.freeze({modelTaskCid: taskCid, cid: cid(execution),
      bodyWire: canonical({...execution, self_cid: cid(execution)})})]),
    dependencyBodies: Object.freeze(bodies.map(body => Object.freeze(body))),
  })};
}
