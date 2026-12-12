// Independent, complete JSON inputs. Only the installation-specific MappingRef
// is bound; no operation, result or assertion is appended by the consumer.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';

type GraphFamily = 'node' | 'edge';
type RefusalVariant = 'duplicate-key' | 'null-property';
type GraphElement = Record<string, unknown> & {from?: unknown; input_occurrence?: number};
type GraphDefinition = {nodes: GraphElement[]; edges: GraphElement[]};
type FixtureStep = {graph?: GraphDefinition; values?: {rows: Record<string, unknown>[]; schema: Record<string, unknown>};
  join?: {kind: string; select: Record<string, unknown>}; infer?: unknown;
  node_rows?: boolean; select?: unknown[]; assert_rows?: unknown};
type ActQLFixture = {stages: {steps: FixtureStep[]; inputs?: Record<string, unknown>;
  effects?: {save: {update: {mapping: string}}}}[]};
type CustodyObservation = {pendingScratch?: boolean; name: string;
  resourceUsage?: {transferredBytes?: string}};
export type ComputationCustody = {resourceUsage: {
  heldBytes: string; reservedExecutionBytes: string; transferredBytes: string; planningWork: string;
}};
type RetainedResult = {name: string; rows: number};

// Explicit Host Result Policy admitted by #339's common owner. This original
// records unknown provenance; it is separate from the Model egress contract.
export const graphResultDataPolicy = Object.freeze({
  kind: 'data_policy',
  cid: 'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563',
  wire: '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}',
});

const fixture = (name: string): ActQLFixture => JSON.parse(readFileSync(new URL(name, import.meta.url), 'utf8'));
const templates = Object.fromEntries(['node','edge'].map(family => [family,
  fixture(`./graph-${family}-infer-effect.program.template.json`)])) as Record<GraphFamily, ActQLFixture>;
const refusalTemplates = Object.fromEntries(['duplicate-key','null-property']
  .map(variant => [variant,
    fixture(`./graph-node-infer-effect-${variant}.program.template.json`)])) as Record<RefusalVariant, ActQLFixture>;
const normalize = (value: unknown): unknown => Array.isArray(value) ? value.map(normalize)
  : value && typeof value === 'object' ? Object.fromEntries(Object.keys(value)
    .sort().map(key => [key, normalize((value as Record<string, unknown>)[key])])) : value;
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(
  JSON.stringify(normalize(value))).digest('hex');

// Graph definition identity is derived from the authored canonical preimage,
// never an admitted Graph, checker, snapshot encoder or observed Result.
const definitionConstructor = structuredClone(templates.node.stages[0].steps[2].graph!);
let occurrence = 0;
for (const family of ['nodes','edges'] as const) for (const element of definitionConstructor[family]) {
  delete element.from;
  element.input_occurrence = occurrence++;
}
export const graphDefinitionCid = cid({constructor:definitionConstructor,
  producer_definitions: templates.node.stages[0].steps.slice(0,2)
    .map(step => ({body:{values:step.values},dependencies:[]})),
  version:'actql-graph-definition/0.1'});
const identity = (definition: string, key: number) => ({definition,domain:graphDefinitionCid,
  key:['a',key],key_types:[{kind:'string'},{kind:'number'}]});
const classified = (definition: string) => [
  {id:1,graph_identity:{$json:identity(definition,1)},tenant_key:'a',note:7,
    left_amount:10,right_amount:100,risk:'low'},
  {id:2,graph_identity:{$json:identity(definition,2)},tenant_key:'a',note:null,
    left_amount:20,right_amount:200,risk:'high'},
];
const columns = [
  {name:'id',contract:{type:'number',nullable:false}},
  {name:'graph_identity',contract:{type:'json',nullable:false}},
  {name:'tenant_key',contract:{type:'string',nullable:false}},
  {name:'note',contract:{type:'number',nullable:true}},
  {name:'left_amount',contract:{type:'number',nullable:false}},
  {name:'right_amount',contract:{type:'number',nullable:false}},
  // The same INFER outcome/value survives the inner join; outcome='ok'
  // restores the non-null output object and its declared non-null risk field.
  {name:'risk',contract:{type:'string',nullable:false}},
];
export function graphCompositionExpectations(family: GraphFamily) {
  assert.ok(['node','edge'].includes(family));
  const rows = classified(family === 'node' ? 'N' : 'E');
  return {classified:rows,updates:[{...rows[1],target_id:'a00000000000002',
    next_name:'review-required'}],classifiedColumns:structuredClone(columns),
    updateColumns:[...structuredClone(columns),
      {name:'target_id',contract:{type:'string',nullable:false,max_utf8_bytes:15}},
      {name:'next_name',contract:{type:'string',nullable:false,max_utf8_bytes:15}}],
    writes:[{id:'a00000000000002',body:{Name:'review-required'}}],
    modelInputs:[100,200],sourceReadSessions:[0,0,0,0],
    effectWriteCounts:[0,0,1,1],restartBoundaries:['capture-waiting','approval-committed']};
}
export function graphCompositionProgram(mappingRef: string, family: GraphFamily) {
  assert.ok(['node','edge'].includes(family));
  return bindMapping(templates[family], mappingRef);
}
function bindMapping(template: ActQLFixture, mappingRef: string) {
  assert.equal(typeof mappingRef,'string');
  assert.ok(mappingRef.length > 0);
  const document = structuredClone(template);
  const update = document.stages[2].effects!.save.update;
  assert.equal(update.mapping,'__PUBLICATION_MAPPING_REF__');
  update.mapping = mappingRef;
  return document;
}
export function graphCompositionRefusalProgram(mappingRef: string, variant: RefusalVariant) {
  assert.ok(Object.hasOwn(refusalTemplates, variant));
  return bindMapping(refusalTemplates[variant], mappingRef);
}
export const graphCompositionTemplates = templates;
export const graphCompositionRefusalTemplates = refusalTemplates;

// The acceptance supervisor runs one dedicated execution child at a time.
// Select its append-only observation window before comparing cleanup counters.
export function computationCustodySince(contents: string, offset: number) {
  assert.ok(Number.isSafeInteger(offset) && offset >= 0);
  return contents.trim().split('\n').filter(Boolean).slice(offset).map(line => JSON.parse(line) as CustodyObservation)
    .filter(record => record.pendingScratch);
}

export function assertReleasedComputationCleanup(completed: ComputationCustody | undefined, released: ComputationCustody | undefined) {
  assert.ok(completed && released,
    'the same completed computation owner must report its actual release');
  assert.equal(released.resourceUsage.heldBytes, '0',
    'temporary computation holdings must be released');
  // These snapshots cover the shared Request Ledger. Preview and control
  // reservations can remain after the computation's actual custody retires;
  // its later Preview read may also charge transfer and work. Neither that
  // progress nor cleanup may refund cumulative use. The caller separately
  // verifies original Model/Source call counts and no unapproved Effect send.
  for (const name of ['transferredBytes', 'planningWork'] as const) {
    assert.ok(BigInt(released.resourceUsage[name]) >= BigInt(completed.resourceUsage[name]),
      name + ' must not be refunded by cleanup');
  }
}

export function assertCompletedComputationCleanup(completed: ComputationCustody | undefined, pending: ComputationCustody | undefined, released: ComputationCustody | undefined) {
  assert.ok(completed && pending && released,
    'the original completed computation must report pending and then actual release');
  assert.ok(BigInt(pending.resourceUsage.reservedExecutionBytes) > 0n);
  assertReleasedComputationCleanup(pending, released);
  for (const name of ['transferredBytes', 'planningWork'] as const) {
    assert.ok(BigInt(pending.resourceUsage[name]) >= BigInt(completed.resourceUsage[name]),
      name + ' must not be refunded while cleanup is pending');
  }
}

export async function observeGraphCompositionAcceptance({installedSourceProfiles, retainedNamedResults,
  custodyBefore, readCustody, readJournal, runDefinitionCid}: {
  installedSourceProfiles: number; retainedNamedResults: readonly RetainedResult[]; custodyBefore: number;
  readCustody: () => Promise<string>; readJournal: () => readonly Record<string, unknown>[];
  runDefinitionCid: string;
}) {
  assert.equal(installedSourceProfiles, 0,
    'source-free Graph acceptance must not borrow an unused Source Policy');
  const custody = (await readCustody()).trim().split('\n').filter(Boolean).slice(custodyBefore)
    .map(line => JSON.parse(line) as ComputationCustody & {name: string});
  const completed = custody.find(item => item.name === 'effect_computation_completed');
  const released = custody.find(item => item.name === 'effect_computation_cleanup_completed');
  assert.ok(released, 'the original owner confirms cleanup before the capture-waiting crash');
  assertReleasedComputationCleanup(completed, released);
  assert.deepEqual(retainedNamedResults.map(({name, rows}) => ({name, rows})),
    [{name:'classified', rows:2}, {name:'updates', rows:1}]);
  const retained = readJournal().find(row => row.run_definition_cid === runDefinitionCid);
  assert.ok(retained, 'the same Run retains its accepted Policy dependency');
  let resultPolicyOriginal: unknown;
  if ('publication_policy_originals' in retained) {
    const wire = retained.publication_policy_originals;
    assert.ok(typeof wire === 'string', 'the accepted Run retains its Policy packet');
    const packet = JSON.parse(wire) as {
      root_policy_cid: string; bodies: readonly {cid: string; kind: string; body: string}[];
    };
    assert.equal(packet.root_policy_cid, graphResultDataPolicy.cid);
    const selected = packet.bodies[0];
    assert.ok(selected, 'the checked Policy root has its original body');
    resultPolicyOriginal = {kind: selected.kind, cid: selected.cid, wire: selected.body};
  } else {
    const evidence: {resultPolicyOriginal?: unknown} = JSON.parse(retained.run_admission_evidence_json as string);
    resultPolicyOriginal = evidence.resultPolicyOriginal;
  }
  assert.deepEqual(resultPolicyOriginal, graphResultDataPolicy,
    'restart uses the exact accepted Policy original, without a current Host binding');
  return {temporaryRetention: {cleanupConfirmed:true, resourceUsage:released.resourceUsage},
    namedResultRetention: retainedNamedResults, installedSourceProfiles,
    resultPolicyOriginal, recoveryHostPolicy: 'absent'};
}
