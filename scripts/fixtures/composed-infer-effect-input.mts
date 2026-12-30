// Independent acceptance input for #182. One Program owns every operation;
// the harness installs fixtures and submits it, never runs its stages itself.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {cid} from './installed-infer-fixture.mjs';

type FixtureStage = {id: string; inputs?: object; steps: object[]; results?: object; effects?: {save: {update: {mapping: string}}}};
type FixtureProgram = {stages: FixtureStage[]; id: string; version: string};
type DatabaseRow = {id: number; amount: number};
type ClassifiedRow = {id: number; left_amount: number; right_amount: number; risk: string};
type ResultColumn = {name: string; contract: {type: string; nullable: boolean}};
type FixtureExpectations = {
  databaseRows: {left: DatabaseRow[]; right: DatabaseRow[]};
  classified: ClassifiedRow[];
  updates: (ClassifiedRow & {target_id: string; next_name: string})[];
  writes: {id: string; body: {Name: string}}[];
  modelInputs: number[]; classifiedColumns: ResultColumn[]; updateColumns: ResultColumn[];
};
type FixtureEnvironment = {
  contract_registry: {kind: string; cid: string; body: {classification: string}}[];
  source_views: {contract_cid: string; output: {data_policy: {cid: string}}}[];
  connector_capabilities: {source_contract_cid: string; source_view_contract_cid: string}[];
  connector_catalogs: {contracts: FixtureEnvironment['contract_registry'];
    source_views: FixtureEnvironment['source_views']; catalog_cid?: string}[];
  schema_snapshots: {source_contract_cid: string; source_view_contract_cid: string;
    source_data_policy_cid: string; data_classification: string}[];
  host_policy_profile?: unknown; evidence_bundle_cid?: string;
};

const fixture = <T,>(name: string): T => JSON.parse(readFileSync(new URL(name, import.meta.url), 'utf8')) as T;
export const compositionTemplate = fixture<FixtureProgram>('./composed-infer-effect.program.template.json');
export const compositionExpectations = fixture<FixtureExpectations>('./composed-infer-effect.expected.json');
export const databaseRows = compositionExpectations.databaseRows;
export const expectedClassified = compositionExpectations.classified;
export const expectedUpdates = compositionExpectations.updates;
export const expectedWrites = compositionExpectations.writes;
export const expectedModelInputs = compositionExpectations.modelInputs;
export const classifiedColumns = compositionExpectations.classifiedColumns;
export const updateColumns = compositionExpectations.updateColumns;

// Only the newly published Effect MappingRef is installation-specific.
// Bind that one field; retain every authored expression and literal verbatim.
export function compositionProgram(mappingRef: string) {
  assert.equal(typeof mappingRef, 'string');
  assert.ok(mappingRef.length > 0);
  const program = structuredClone(compositionTemplate);
  const update = program.stages.find(stage => stage.id === 'apply')!.effects!.save.update;
  assert.equal(update.mapping, '__PUBLICATION_MAPPING_REF__');
  update.mapping = mappingRef;
  return program;
}

// The two-table JOIN projects nullable amount columns. The Site derives
// both amounts from numeric literals on every branch, even for a missing Name.
const siteColumns = (columns: ResultColumn[]) => columns.map(column =>
  column.name === 'left_amount' || column.name === 'right_amount'
    ? {...column, contract: {type: 'number', nullable: false}} : column);
export const siteApprovalExpectations = {...compositionExpectations,
  classifiedColumns: siteColumns(classifiedColumns), updateColumns: siteColumns(updateColumns)};

export const siteReceiverTask = 'model-task:composition-risk-receiver.v1';

// Keep the same Model, Effect and Named Results, using one adopted Site table.
export function siteApprovalProgram(mapping: string, twice = false, inlineSource = false) {
  const program = compositionProgram(mapping);
  const [left, , classify, apply] = program.stages;
  const choose = (amount: number) => ({if: [
    {eq: [{field: 'Name'}, {literal: 'record-1'}]}, {literal: amount},
    {if: [{eq: [{field: 'Name'}, {literal: 'record-2'}]}, {literal: 2 * amount}, {literal: 3 * amount}]},
  ]});
  const site = {...left, inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
    steps: [{select: ['Name']}, {derive: {id: choose(1), left_amount: choose(10), right_amount: choose(100)},
      as: 'captured'}],
    results: {rows: {from: 'captured', fields: ['id', 'left_amount', 'right_amount']}}};
  const classifyRows = (id: string, source: string) => ({...classify, id,
    inputs: {left_rows: {result: {stage: source, result: 'rows'}}},
    steps: [{from: 'left_rows', filter: 'id < 3'}, ...classify.steps.slice(1)]});
  // Both invocations depend on the one adopted Site read. The second can
  // only run on the rows produced by the first, with its own approval.
  const prior = twice ? [classifyRows('first_pass', site.id)] : [];
  const final = classifyRows(classify.id, prior[0]?.id ?? site.id);
  if (twice) {
    const siteInferStep = final.steps.findIndex(step => 'infer' in step);
    const infer = final.steps[siteInferStep]!;
    assert('infer' in infer && typeof infer.infer === 'object' && infer.infer !== null);
    final.steps[siteInferStep] = {...infer, infer: {...infer.infer, contract: siteReceiverTask}};
  }
  const stages: FixtureStage[] = [site, ...prior, final, apply];
  if (inlineSource) {
    const first = prior[0] ?? final;
    stages.splice(0, 2, {...first, inputs: site.inputs,
      steps: [...site.steps, {filter: 'id < 3'}, ...first.steps.slice(1)]});
  }
  return {...program, id: program.id + '.site', stages};
}

// Independently authored text: bind only the installed MappingRef, never a
// generated Program, operation or Effect. Exact bytes are persisted on submit.
export const compositionTextTemplate = readFileSync(new URL(
  './composed-infer-effect.aql.template', import.meta.url), 'utf8');
const nullAssertionText = readFileSync(new URL(
  './composed-infer-effect-null-assert.aql.template', import.meta.url), 'utf8');
export function compositionText(mappingRef: string, variant = 'normal') {
  assert.equal(typeof mappingRef, 'string');
  assert.ok(mappingRef.length > 0 && !/[`\\\r\n]/u.test(mappingRef));
  assert.ok(['normal', 'duplicate', 'null'].includes(variant));
  const template = variant === 'null' ? nullAssertionText : compositionTextTemplate;
  assert.equal(template.split('__PUBLICATION_MAPPING_REF__').length, 2);
  return template.replace('__PUBLICATION_MAPPING_REF__', mappingRef);
}

// Installed contract and deterministic test provider remain separate from the
// Program. No real service, credential, charge or external write is involved.
export function compositionModelTask(promptTemplateCid: string) {
  const input = {type: 'object', nullable: false,
    additional_properties: false,
    fields: {score: {type: 'number', nullable: true}}};
  const output = {type: 'object', nullable: false,
    additional_properties: false,
    fields: {risk: {type: 'string', nullable: false}}};
  return {schema: 'actql.model_task/0.1',
    task_id: 'model-task:composition-risk.v1', version: '1',
    task_kind: 'structured_generate',
    authored_model_selector: 'composition-risk-model',
    connector_id: 'models/composition', input_contract: input,
    input_schema_cid: cid(input), output_contract: output,
    output_schema_cid: cid(output), prompt_template_cid: promptTemplateCid,
    max_items: 2, generation_config: {max_output_tokens: 32,
      seed_requested: -7, temperature: 0, top_p: 1},
    data_handling: {accepted_classifications: ['public', 'internal'],
      allowed_regions: ['fixture-region'],
      contract_cid: `sha256:${'a'.repeat(64)}`,
      retention: 'none', training_use: 'forbidden'},
    retrieval_policy: 'none', streaming: false, tool_policy: 'none'};
}

// These databases contain only this fixture's authored public rows. Reissue
// the declaration graph as a unit; do not relabel a captured provider result.
export async function publicFixtureEnvironment<Environment extends FixtureEnvironment>(
  original: Environment, hostPolicyProfile?: unknown,
) {
  const {cid} = await import('./installed-infer-fixture.mjs');
  const environment = structuredClone(original);
  const policy = environment.contract_registry.find(item =>
    item.kind === 'data_policy')!;
  const {cid: oldPolicy, ...policyBody} = policy;
  if (cid(policyBody) !== oldPolicy) throw new Error('InvalidFixturePolicy');
  policy.body.classification = 'public';
  policy.cid = cid({...policyBody, body: policy.body});
  const view = environment.source_views[0];
  const {contract_cid: oldView, ...viewBody} = view;
  if (cid(viewBody) !== oldView) throw new Error('InvalidFixtureView');
  view.output.data_policy.cid = policy.cid;
  view.contract_cid = cid({...viewBody, output: view.output});
  for (const capability of environment.connector_capabilities) {
    if (capability.source_contract_cid !== oldView ||
        capability.source_view_contract_cid !== oldView) {
      throw new Error('InvalidFixtureSourceCapability');
    }
    capability.source_contract_cid = view.contract_cid;
    capability.source_view_contract_cid = view.contract_cid;
  }
  const catalog = environment.connector_catalogs[0];
  catalog.contracts = environment.contract_registry.map(item =>
    structuredClone(item)).sort((a, b) => a.cid < b.cid ? -1 : a.cid > b.cid ? 1 : 0);
  catalog.source_views = [structuredClone(view)];
  delete catalog.catalog_cid;
  catalog.catalog_cid = cid(catalog);
  for (const snapshot of environment.schema_snapshots) {
    snapshot.source_contract_cid = view.contract_cid;
    snapshot.source_view_contract_cid = view.contract_cid;
    snapshot.source_data_policy_cid = policy.cid;
    snapshot.data_classification = 'public';
  }
  // A newly authored publication uses its installing Host's complete policy.
  // Keep this before the evidence CID and provider installation; never rewrite
  // an admitted publication or infer a policy from its sample rows.
  if (hostPolicyProfile !== undefined) {
    environment.host_policy_profile = structuredClone(hostPolicyProfile);
  }
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = cid(environment);
  return environment;
}

// Isolate the D-owned acquisition-to-Effect handoff while the acquired Infer
// owner is developed by A. This does not stand in for the full Program above.
export function twoSourceEffectProgram(mappingRef: string, reuseFirst = false) {
  const full = compositionProgram(mappingRef);
  const joined = full.stages[2];
  const apply = full.stages[3];
  return {...full, id: 'fixture.two-source-effect', stages: [
    full.stages[0], reuseFirst ? {...full.stages[1], inputs: full.stages[0].inputs} : full.stages[1],
    {...joined, steps: [joined.steps[0],
      {filter: reuseFirst ? 'right_amount = 20' : 'right_amount >= 200'},
      {derive: {risk: {literal: 'high'}}}, ...apply.steps.slice(1)],
    results: apply.results, effects: apply.effects},
  ], results: {updates: {from: {stage: 'classify', result: 'rows'}}}};
}
