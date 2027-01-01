import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {access, mkdir, mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {EventEmitter, once} from 'node:events';
import {syncBuiltinESMExports} from 'node:module';
import type {AddressInfo} from 'node:net';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test, {type TestContext} from 'node:test';
import {promisify} from 'node:util';
import {graphCombinedCancellationStateName, graphCombinedSnapshotStateName, graphKeyedStateName, graphPresenceStateName,
  graphPublicHostCases, graphRelationSubgraphCases, graphProjectionStateName, graphRelationSubgraphStateName, graphRowSelectionStateName,
  graphSelectorDeriveStateName, graphTraversalStateName,
  isGraphRowSelectionProfile, type GraphRowSelectionProfile,
  graphRemainingStateName, isGraphRemainingProfile, type GraphRemainingProfile,
  isGraphPresenceAggregationProfile, type GraphPresenceAggregationProfile} from './fixtures/graph-host-cases.mjs';
import {observeGraphSnapshotFiles} from './fixtures/graph-snapshot-observation.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {graphPresenceOracle, deltaApplicationScenario as deltaScenario,
  deltaRelationCompositionScenario, deltaDiffScenario} from
  './fixtures/graph-delta-application.mjs';
import {unionGraphScenario,unionEndpointConflictScenario} from './fixtures/graph-union.mjs';
import {subtractionScenario} from './fixtures/graph-subtraction.mjs';
import {graphReachSourceSuccesses} from './fixtures/graph-reach-source-input.mjs';
import {graphShortestSourceSuccesses} from './fixtures/graph-shortest-source-input.mjs';
import {graphMeanSourceOracles, graphMeanSourcePartition} from './fixtures/graph-mean-source-input.mjs';
import {graphGraftSourceSuccesses} from './fixtures/graph-graft-source-input.mjs';

type SdkModule = typeof import('../packages/sdk/index.mjs');
type Client = Awaited<ReturnType<SdkModule['connect']>>;
type Run = Awaited<ReturnType<Client['run']>>;
type SubmissionOutcome = NonNullable<ReturnType<SdkModule['getSubmissionOutcome']>>;
type RejectedSubmission = Extract<SubmissionOutcome, {kind: 'not_accepted'}>;
type GraphProperties = GraphRow & {p?: number | null; weight?: number | null};
type GraphProjection = 'node_rows' | 'edge_rows';
type GraphRow = Record<string, unknown> & {node_ids?: readonly unknown[]; edge_ids?: readonly unknown[]};
type FixtureStep = {values: {schema: object; rows: Record<string, unknown>[]}; graph?: object; as?: string};
// The same independent oracle runs against source and repository-external
// tarballs. The packed branch imports no checkout implementation or toolchain.
const packed = process.env.ACTQL_GRAPH_PACKED === '1';
const {connect, ClientError, getSubmissionOutcome}: Pick<SdkModule, 'connect'|'ClientError'|'getSubmissionOutcome'> = await import(packed ? '@actql/sdk' : '../packages/sdk/index.mjs');

// Refusal is durable intent evidence, never an accepted Run or a missing legacy ID.
async function assertRejectedSubmission(client: Client, source: string, submissionRef: ReturnType<Client['newSubmission']>, code: string) {
  let outcome: ReturnType<SdkModule['getSubmissionOutcome']>;
  await assert.rejects(client.run(source, {format: 'json', submissionRef}), error => {
    assert.ok(error instanceof ClientError);
    assert.equal(error.code, 'SubmissionNotAccepted');
    outcome = getSubmissionOutcome(error);
    assert.equal(outcome!.kind, 'not_accepted');
    assert.deepEqual(outcome!.submissionRef, submissionRef);
    assert.equal((outcome as RejectedSubmission).problem.code, code);
    assert.equal(Object.hasOwn(outcome!, 'admission'), false);
    return true;
  });
  assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
}

const fixture = JSON.parse(await readFile(new URL('./fixtures/graph-parallel.program.json', import.meta.url), 'utf8'));
const presenceFixture = JSON.parse(await readFile(new URL('./fixtures/graph-presence.program.json', import.meta.url), 'utf8'));
const definitionFixture = JSON.parse(await readFile(new URL('./fixtures/graph-definition-rows.program.json', import.meta.url), 'utf8'));
const labelFixture = JSON.parse(await readFile(new URL('./fixtures/graph-label-rows.program.json', import.meta.url), 'utf8'));
const selectorDeriveFixture = JSON.parse(await readFile(new URL('./fixtures/graph-selector-derive.program.json', import.meta.url), 'utf8'));
const traversalFixture = JSON.parse(await readFile(new URL('./fixtures/graph-traverse-nodes.expected.json', import.meta.url), 'utf8'));
// Use the shared profile classification, not a second supported-operation
// list or hand-authored per-consumer request fixtures. The common checker
// refuses unsupported operation keys before interpreting their payloads.
const classification: Record<string, string> = JSON.parse(await readFile(new URL(packed
  ? './graph-profile-classification.json'
  : './fixtures/graph-profile-classification.json', import.meta.url), 'utf8'));
const unsupported = Object.entries(classification).filter(([, state]) => state === 'blocked')
  .map(([operation]) => ({operation}));
const scratch = new URL(packed ? './state/' : '../_build/graph-public-host/', import.meta.url);
await mkdir(scratch, {recursive:true});

test('installed Node preserves both one-hop endpoint occurrences and path controls', {skip: !packed}, async () => {
  const {checkGraphEndpointMatch} = await import('./fixtures/packed-graph-endpoint-match.mjs');
  await checkGraphEndpointMatch(fileURLToPath(new URL('./endpoint-match/', import.meta.url)));
});
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');

// These authored Relation fixtures declare the following identity columns as
// JSON and the path columns as ARRAY<JSON>. Apply the common JSON cell wire to
// their independent semantic oracles, including retained Relation bytes. This
// does not infer types from product rows or change Graph/Delta identity bodies.
const graphIdentityRowWire = (rows: readonly GraphRow[]) => rows.map(row => {
  const wire = {...row};
  for (const name of ['id','src','dst','start_id','end_id','node_id','source_id','target_id'] as const) {
    if (Object.hasOwn(row,name) && row[name] !== null) wire[name] = {$json:row[name]};
  }
  for (const name of ['node_ids','edge_ids'] as const) {
    if (Object.hasOwn(row,name)) wire[name] = row[name as 'node_ids'|'edge_ids']!.map((value: unknown) => ({$json:value}));
  }
  return wire;
});

// Independent definition preimage: source aliases become ordered occurrences;
// input data is an inline VALUES definition here, not a bound Artifact or Run.
const constructor = structuredClone(fixture.stages[0].steps[2].graph);
let occurrence = 0;
for (const family of ['nodes','edges'] as const) for (const element of constructor[family]) {
  delete element.from;
  element.input_occurrence = occurrence++;
}
const expectedDomain = cid({constructor,
  producer_definitions:fixture.stages[0].steps.slice(0, 2)
    .map((step: FixtureStep) => ({body:{values:step.values},dependencies:[]})),
  version:'actql-graph-definition/0.1'});
const identity = (definition: string, key: number) => ({definition,domain:expectedDomain,
  key:['a',key],key_types:[{kind:'string'},{kind:'number'}]});
// Independent canonical snapshot oracle: the constructor definition fixes
// the schema/domain; input rows fix two distinct edge identities. No product
// encoder output is copied into an expected value.
const number = {type:'number',nullable:false};
const string = {type:'string',nullable:false};
const lawCid = 'sha256:6a6da6032f71b2b5e629ece1155c98e9dc92fd16e7b204a5f4925e2d74453e34';
const graphContract = {version:'actql-graph-contract/0.1',domain:expectedDomain,
  identity_law_cid:lawCid,value_law_cid:lawCid,
  node_definitions:[{name:'N',key_columns:['tenant','id'],key_contracts:[string,number],
    labels:{Node:['id','tenant'],Person:[]},properties:{id:number,tenant:string}}],
  edge_definitions:[{name:'E',key_columns:['tenant','key'],key_contracts:[string,number],labels:{Link:[],R:['dst','key','src','tenant']},
    properties:{dst:number,key:number,src:number,tenant:string},source_definition:'N',target_definition:'N'}]};
const expectedSnapshot = canonicalText(['actql-graph-snapshot/0.1',cid(graphContract),graphContract,
  [{id:identity('N',1),key:['a',1],props:{id:1,tenant:'a'}}],
  [10,11].map(key => ({id:identity('E',key),key:['a',key],props:{key,src:1,dst:1,tenant:'a'},
    src:identity('N',1),dst:identity('N',1)}))]);

const {contract:presenceContract,identity:presenceIdentity,nodeIdentity,
  snapshot:presenceSnapshot,snapshotCid:presenceSnapshotCid,rows:presenceRows} =
  graphPresenceOracle(presenceFixture);
// The source fixture deliberately supplies descending keys. Canonical Graph
// order must be established, not inherited accidentally from already sorted input.
assert.deepEqual(presenceFixture.stages[0].steps[0].values.rows.map((row: {person_key: number})=>row.person_key),[2,1]);
assert.deepEqual(presenceFixture.stages[0].steps[2].values.rows.map((row: {edge_key: number})=>row.edge_key),[11,10]);

function presenceFilterScenario(empty: boolean, selection = false, companyKey = 3) {
  const document = structuredClone(presenceFixture);
  document.id = `presence-${selection ? 'selection' : 'filter'}-${empty ? 'empty' : 'values'}`;
  const steps = document.stages[0].steps;
  steps[0].values.rows.unshift({person_key:4,tenant_key:'a',p:8});
  steps[1].values = {schema:{person_key:number,tenant_key:string},
    rows:[{person_key:companyKey,tenant_key:'a'}]};
  steps[3].graph.nodes[1].key = ['person_key','tenant_key'];
  if (empty) for (const step of steps.slice(0,3)) step.values.rows = [];
  steps[5] = {filter:selection ? 'person_key > 0' : 'person_key < 4',as:'filtered'};
  if (selection) steps.push({sort:[{person_key:'desc'}],as:'sorted'},
    {take:{count:3,offset:1},as:'taken'});
  steps.push({select:['id','labels','person_key'],as:'projected'});
  document.stages[0].results.out.fields = ['id','labels','person_key'];
  const constructor = structuredClone(steps[3].graph);
  let occurrence = 0;
  for (const family of ['nodes','edges'] as const) for (const element of constructor[family]) {
    delete element.from;
    element.input_occurrence = occurrence++;
  }
  const domain = cid({constructor,producer_definitions:steps.slice(0,3)
    .map((step: FixtureStep)=>({body:{values:step.values},dependencies:[]})),
    version:'actql-graph-definition/0.1'});
  const identity = (definition: string,key: number)=>({definition,domain,key:[key,'a'],
    key_types:[{kind:'number'},{kind:'string'}]});
  // Independently authored canonical order and presence states. The fourth
  // row is removed without removing any of omission, explicit NULL or value.
  const before = empty ? [] : [
    {id:identity('M',companyKey),labels:[],person_key:companyKey,tenant_key:'a'},
    {id:identity('N',1),labels:['Owner','Person'],p:7,person_key:1,tenant_key:'a'},
    {id:identity('N',2),labels:['Owner','Person'],p:null,person_key:2,tenant_key:'a'},
    {id:identity('N',4),labels:['Owner','Person'],p:8,person_key:4,tenant_key:'a'},
  ];
  const sorted = empty ? [] : [before[3],before[0],before[2],before[1]];
  const retained = selection ? sorted.slice(1) : before.slice(0,3);
  const expected = retained.map(({id,labels,person_key})=>({id,labels,person_key}));
  // The physical boundary is the Graph projection followed by one checked
  // Relation interval. Its saved body is the independent projected oracle.
  return {document,before,retained,snapshots:[before,expected],expected};
}

// Authored heterogeneous declarations and expected streams. The second edge
// uses the same endpoints and raw keys, but remains a distinct definition.
function definitionScenario(projection: GraphProjection, empty: boolean, alternate = false) {
  const document = structuredClone(presenceFixture);
  document.id = `definition-${projection}-${empty ? 'empty' : 'values'}`;
  const steps = document.stages[0].steps;
  steps[1].values.schema.q = number;
  steps[1].values.rows[0].q = 9;
  steps[3].graph.nodes[1].labels = [{name:'Company',properties:
    {mode:'columns',columns:[{from:'q',to:'q'}]}}];
  steps[3].graph.edges[0].labels[0].properties =
    {mode:'columns',columns:[{from:'source_key',to:'weight'}]};
  steps[3].graph.edges.push({...structuredClone(steps[3].graph.edges[0]),
    name:'F',labels:[{name:'Other',properties:{mode:'columns',columns:[{from:'target_key',to:'score'}]}}]});
  if (empty) steps[0].values.rows = [];
  const selected = projection === 'node_rows' ? (alternate ? 'M' : 'N') : (alternate ? 'F' : 'E');
  const property = projection === 'node_rows' ? (alternate ? 'q' : 'p') : (alternate ? 'score' : 'weight');
  const key = projection === 'node_rows' ? (alternate ? 'company_key' : 'person_key') : 'edge_key';
  steps[4] = {from:'g',[projection]:{definition:selected.toLowerCase()},as:'rows'};
  steps[5] = {filter:`${property} IS NULL OR ${property} > 0`,as:'filtered'};
  steps.push({rename:{[property]:'value'},as:'renamed'},
    {select:['id',key,'value'],as:'projected'});
  document.stages[0].results.out.fields = ['id',key,'value'];
  const ctor = structuredClone(steps[3].graph);
  const producerDefinitions = [];
  let occurrence = 0;
  for (const family of ['nodes','edges'] as const) for (const element of ctor[family]) {
    const source = steps.slice(0,3).find((step: FixtureStep)=>step.as === element.from);
    producerDefinitions.push({body:{values:source.values},dependencies:[]});
    delete element.from;
    element.input_occurrence = occurrence++;
  }
  const domain = cid({constructor:ctor,producer_definitions:producerDefinitions,
    version:'actql-graph-definition/0.1'});
  const identity = (definition: string,key: readonly (string|number)[],kinds: readonly string[]) => ({definition,domain,key,key_types:kinds.map((kind: string)=>({kind}))});
  const node = (key: number)=>identity('N',[key,'a'],['number','string']);
  const contract = structuredClone(presenceContract) as {
    node_definitions: {name: string;key_columns: string[];key_contracts: readonly object[];
      labels: Record<string, readonly string[]>;properties: Record<string, object>}[];
    edge_definitions: {name: string;key_columns: string[];key_contracts: readonly object[];
      labels: Record<string, readonly string[]>;properties: Record<string, object>;
      source_definition: string;target_definition: string}[];
    } & Omit<typeof presenceContract,'node_definitions'|'edge_definitions'>;
  contract.domain = domain;
  Object.assign(contract.node_definitions[0],{labels:{Company:['q']},properties:{q:number}});
  Object.assign(contract.edge_definitions[0],{labels:{Link:['weight']},properties:{weight:number}});
  contract.edge_definitions.push({...structuredClone(contract.edge_definitions[0]),
    name:'F',labels:{Other:['score']},properties:{score:number}});
  const nodes = [{id:identity('M',[3],['number']),key:[3],props:{q:9}},
    ...(empty ? [] : [1,2].map(key=>({id:node(key),key:[key,'a'],props:{p:key===1 ? 7 : null}})))];
  const edges = empty ? [] : ['E','F'].flatMap(definition=>[10,11].map(key=>({
    id:identity(definition,[key,'a'],['number','string']),key:[key,'a'],
    props:definition==='E' ? {weight:1} : {score:2},src:node(1),dst:node(2)})));
  const snapshot = canonicalText(['actql-graph-snapshot/0.1',cid(contract),contract,nodes,edges]);
  const retained = projection === 'node_rows' && alternate
    ? [{id:identity('M',[3],['number']),labels:['Company'],company_key:3,q:9}]
    : empty ? [] : projection === 'node_rows'
      ? [1,2].map(key=>({id:node(key),labels:['Owner','Person'],person_key:key,tenant_key:'a',p:key===1 ? 7 : null}))
      : [10,11].map(key=>({id:identity(selected,[key,'a'],['number','string']),src:node(1),dst:node(2),
        labels:[alternate ? 'Other' : 'Link'],edge_key:key,tenant_key:'a',[property]:alternate ? 2 : 1}));
  const expected = retained.map(row=>({id:row.id,[key]:(row as GraphRow)[key],value:(row as GraphRow)[property]}));
  return {document,retained,expected,snapshot,property,key};
}
const traversalProgram = structuredClone(fixture);
traversalProgram.stages[0].steps[0].values.rows = traversalFixture.node_keys.map((id: number)=>({id,tenant:'a'}));
traversalProgram.stages[0].steps[1].values.rows = traversalFixture.edges.map((edge: {key: number; src: number; dst: number})=>({...edge,tenant:'a'}));
const traversalDomain = cid({constructor,
  producer_definitions:traversalProgram.stages[0].steps.slice(0,2)
    .map((step: FixtureStep)=>({body:{values:step.values},dependencies:[]})),
  version:'actql-graph-definition/0.1'});
const traversalIdentity = (definition: string,key: number)=>({definition,domain:traversalDomain,
  key:['a',key],key_types:[{kind:'string'},{kind:'number'}]});
const traversalContract = {...graphContract,domain:traversalDomain};
// Explicitly canonical expected order, independent of descending source input.
const traversalSnapshot = canonicalText(['actql-graph-snapshot/0.1',cid(traversalContract),traversalContract,
  [1,2,3].map(id=>({id:traversalIdentity('N',id),key:['a',id],props:{id,tenant:'a'}})),
  [10,11,12,13,14].map(key=>{
    const edge=traversalFixture.edges.find((edge: {key: number; src: number; dst: number})=>edge.key===key);
    return {id:traversalIdentity('E',key),key:['a',key],props:{...edge,tenant:'a'},
      src:traversalIdentity('N',edge.src),dst:traversalIdentity('N',edge.dst)};
  })]);

// Independent label candidate oracle: two definitions declare the label and
// a third does not. Extra properties/raw aliases remain Conditional, including
// when no candidate row exists. No captured schema or runtime output is used.
function labelScenario(projection: GraphProjection, empty: boolean) {
  const document = structuredClone(presenceFixture);
  document.id = `label-${projection}-${empty ? 'empty' : 'values'}`;
  const steps = document.stages[0].steps;
  Object.assign(steps[1].values.schema,{p:number,q:number});
  Object.assign(steps[1].values.rows[0],{p:9,q:5});
  steps[3].graph.nodes[1].labels = [
    {name:'PERSON',properties:{mode:'columns',columns:[{from:'p',to:'p'}]}},
    {name:'Company',properties:{mode:'columns',columns:[{from:'q',to:'q'}]}},
  ];
  steps[3].graph.nodes.push({...structuredClone(steps[3].graph.nodes[0]),
    name:'O',labels:[{name:'Other',properties:{mode:'columns',columns:[{from:'p',to:'p'}]}}]});
  const baseEdge = steps[3].graph.edges[0];
  baseEdge.labels[0].properties = {mode:'columns',columns:[{from:'source_key',to:'weight'}]};
  steps[3].graph.edges.push({...structuredClone(baseEdge),name:'F',labels:[
    {name:'LINK',properties:{mode:'columns',columns:[{from:'target_key',to:'weight'}]}},
    {name:'Extra',properties:{mode:'columns',columns:[{from:'target_key',to:'score'}]}},
  ]}, {...structuredClone(baseEdge),name:'G',labels:[
    {name:'Excluded',properties:{mode:'columns',columns:[{from:'target_key',to:'score'}]}},
  ]});
  if (empty) for (const step of steps.slice(0,3)) step.values.rows = [];
  const label = projection==='node_rows' ? 'Person' : 'Link';
  const property = projection==='node_rows' ? 'p' : 'weight';
  steps[4] = {from:'g',[projection]:{label:label.toLowerCase()},as:'rows'};
  // Existing ordinary Relation kernels require dense input. First use the
  // existing presence-aware Select to prove/retain guaranteed columns; do not
  // weaken their guard or silently fill the remaining Conditional columns.
  steps[5] = {select:['id',property],as:'guaranteed'};
  steps.push({filter:`${property} IS NULL OR ${property} > 0`,as:'filtered'},
    {rename:{[property]:'value'},as:'renamed'}, {select:['id','value'],as:'projected'});
  document.stages[0].results.out.fields = ['id','value'];
  const ctor = structuredClone(steps[3].graph);
  const producerDefinitions = [];
  let occurrence = 0;
  for (const family of ['nodes','edges'] as const) for (const element of ctor[family]) {
    const source = steps.slice(0,3).find((step: FixtureStep)=>step.as===element.from);
    producerDefinitions.push({body:{values:source.values},dependencies:[]});
    delete element.from;
    element.input_occurrence = occurrence++;
  }
  const domain = cid({constructor:ctor,producer_definitions:producerDefinitions,
    version:'actql-graph-definition/0.1'});
  const identity = (definition: string,key: readonly (string|number)[],kinds: readonly string[]) => ({definition,domain,key,key_types:kinds.map((kind: string)=>({kind}))});
  const node = (key: number)=>identity('N',[key,'a'],['number','string']);
  const contract = structuredClone(presenceContract) as {
    node_definitions: {name: string;key_columns: string[];key_contracts: readonly object[];
      labels: Record<string, readonly string[]>;properties: Record<string, object>}[];
    edge_definitions: {name: string;key_columns: string[];key_contracts: readonly object[];
      labels: Record<string, readonly string[]>;properties: Record<string, object>;
      source_definition: string;target_definition: string}[];
    } & Omit<typeof presenceContract,'node_definitions'|'edge_definitions'>;
  contract.domain = domain;
  Object.assign(contract.node_definitions[0],{labels:{Company:['q'],PERSON:['p']},properties:{p:number,q:number}});
  contract.node_definitions.push({...structuredClone(contract.node_definitions[1]),name:'O',labels:{Other:['p']}});
  Object.assign(contract.edge_definitions[0],{labels:{Link:['weight']},properties:{weight:number}});
  contract.edge_definitions.push({...structuredClone(contract.edge_definitions[0]),
    name:'F',labels:{Extra:['score'],LINK:['weight']},properties:{score:number,weight:number}},
    {...structuredClone(contract.edge_definitions[0]),name:'G',labels:{Excluded:['score']},properties:{score:number}});
  const nodes = empty ? [] : [{id:identity('M',[3],['number']),key:[3],props:{p:9,q:5}},
    ...['N','O'].flatMap(definition=>[1,2].map(key=>({
      id:identity(definition,[key,'a'],['number','string']),key:[key,'a'],props:{p:key===1 ? 7 : null}})))];
  const edges = empty ? [] : ['E','F','G'].flatMap(definition=>[10,11].map(key=>({
    id:identity(definition,[key,'a'],['number','string']),key:[key,'a'],
    props:definition==='E' ? {weight:1} : definition==='F' ? {score:2,weight:2} : {score:2},
    src:node(1),dst:node(2)})));
  const snapshot = canonicalText(['actql-graph-snapshot/0.1',cid(contract),contract,nodes,edges]);
  const retained = empty ? [] : projection==='node_rows'
    ? [{company_key:3,id:identity('M',[3],['number']),labels:['Company','PERSON'],p:9,q:5},
      ...[1,2].map(key=>({id:node(key),labels:['Owner','Person'],p:key===1 ? 7 : null,person_key:key,tenant_key:'a'}))]
    : ['E','F'].flatMap(definition=>[10,11].map(key=>({edge_key:key,tenant_key:'a',
      id:identity(definition,[key,'a'],['number','string']),src:node(1),dst:node(2),
      labels:definition==='E' ? ['Link'] : ['Extra','LINK'],
      ...(definition==='E' ? {weight:1} : {score:2,weight:2})})));
  return {document,retained,snapshot,expected:retained.map(row=>({id:row.id,value:(row as GraphRow)[property]}))};
}

// Reuse each selector's declaration oracle. Required derivation takes place
// before projection so all unrelated Conditional columns cross the Store.
function selectorDeriveScenario(selector: string, projection: GraphProjection, empty: boolean) {
  const scenario = selector === 'definition'
    ? definitionScenario(projection,empty) : labelScenario(projection,empty);
  const {document,retained} = scenario;
  document.id = `selector-derive-${selector}-${projection}-${empty ? 'empty' : 'values'}`;
  const property = projection === 'node_rows' ? 'p' : 'weight';
  const steps = document.stages[0].steps;
  steps.splice(5,steps.length - 5,
    {filter:`${property} IS NULL OR ${property} > 0`,as:'filtered'},
    {derive:{z:`${property} + 1`},as:'derived'},
    {select:['id','z'],as:'projected'});
  document.stages[0].results.out.fields = ['id','z'];
  const derived = retained.map(row=>({...row,z:(row as GraphProperties)[property] === null ? null : (row as GraphProperties)[property]! + 1}));
  return {...scenario,derived,expected:derived.map(row=>({id:row.id,z:row.z}))};
}

function minimalSelectorDeriveScenario() {
  const document=structuredClone(selectorDeriveFixture);
  const ctor=structuredClone(document.stages[0].steps[2].graph);
  const producers=document.stages[0].steps.slice(0,2).map((step: FixtureStep)=>({body:{values:step.values},dependencies:[]}));
  for (const [index,node] of ctor.nodes.entries()) { delete node.from; node.input_occurrence=index; }
  const domain=cid({constructor:ctor,producer_definitions:producers,version:'actql-graph-definition/0.1'});
  const identity=(definition: string,key: number)=>({definition,domain,key:[key],key_types:[{kind:'number'}]});
  const contract={version:'actql-graph-contract/0.1',domain,identity_law_cid:lawCid,value_law_cid:lawCid,
    node_definitions:[
      {name:'Company',key_columns:['company_key'],key_contracts:[number],labels:{Company:['q'],PERSON:['p']},properties:{p:number,q:string}},
      {name:'Person',key_columns:['person_key'],key_contracts:[number],labels:{Person:['p']},properties:{p:{type:'number',nullable:true}}},
    ],edge_definitions:[]};
  const nodes=[{id:identity('Company',3),key:[3],props:{p:9,q:'company'}},
    {id:identity('Person',1),key:[1],props:{p:7}},{id:identity('Person',2),key:[2],props:{p:null}}];
  const snapshot=canonicalText(['actql-graph-snapshot/0.1',cid(contract),contract,nodes,[]]);
  const retained=[{id:identity('Company',3),company_key:3,labels:['Company','PERSON'],p:9,q:'company'},
    {id:identity('Person',1),person_key:1,labels:['Person'],p:7},
    {id:identity('Person',2),person_key:2,labels:['Person'],p:null}];
  const derived=retained.map(row=>({...row,z:row.p===null ? null : row.p+1}));
  return {document,retained,derived,snapshot,expected:derived.map(({id,z})=>({id,z}))};
}

function relationSubgraphScenario(empty: boolean, subset = false, external = false) {
  const document = structuredClone(presenceFixture);
  document.id = `relation-subgraph-${empty ? 'empty' : subset ? 'subset' : 'all'}-${external ? 'external' : 'inline'}`;
  const construction = structuredClone(document.stages[0].steps.slice(0,4));
  if (empty) for (const step of construction.slice(0,3)) step.values.rows = [];
  document.stages = [{id:'selections',inputs:{},steps:[...structuredClone(construction),
    subset ? {from:'g',match_nodes:{definition:'N',bindings:{identity:'id'},
      where:'p IS NULL',fields:['id']},as:'rows'}
      : {from:'g',node_rows:true,as:'rows'},
    {from:'rows',select:['id'],as:'selected'}],
  results:{out:{from:'selected',fields:['id']}}},
  {id:'query',inputs:{selected:{result:{stage:'selections',result:'out'}}},
    steps:[...structuredClone(construction),
      {from:'g',subgraph:{nodes:{from:'selected',id:'id'}},as:'slice'},
      {from:'slice',node_rows:true,as:'rows'},
      {from:'rows',select:['id','labels'],as:'projected'}],
    results:{out:{from:'projected',fields:['id','labels']}}}];
  document.results = {answer:{from:{stage:'query',result:'out'}}};
  if (external) {
    // The regression shape has no inline VALUES or later Relation operation
    // to force task segmentation: constructor -> Subgraph -> MATCH reads its
    // selector from another Stage through the ordinary checked task graph.
    const sources = construction.slice(0,3).map((step: FixtureStep)=>({id:step.as,inputs:{},
      steps:[structuredClone(step)],results:{out:{from:step.as,
        fields:Object.keys(step.values.schema)}}}));
    const inputs = Object.fromEntries(sources.map((stage: {id: string;steps: FixtureStep[]})=>[stage.id,
      {result:{stage:stage.id,result:'out'}}]));
    document.stages[0].inputs = structuredClone(inputs);
    document.stages[0].steps.splice(0,3);
    document.stages[1].inputs = {...inputs,...document.stages[1].inputs};
    document.stages[1].steps = [structuredClone(construction[3]),
      {from:'g',subgraph:{nodes:{from:'selected',id:'id'}},as:'slice'},
      {from:'slice',match_nodes:{definition:'N',bindings:{identity:'id'},
        where:'true',fields:['id','p']},as:'projected'}];
    document.stages[1].results.out.fields = ['id','p'];
    document.stages.unshift(...sources);
  }
  // Independent snapshot/row expectations keep all three property states in
  // the full selection. The subset retains N:2, with explicit NULL, and must
  // exclude both edges because their N:1 endpoint is not selected.
  const full = JSON.parse(presenceSnapshot);
  if (empty || external) {
    const constructor = structuredClone(construction[3].graph);
    let occurrence = 0;
    for (const family of ['nodes','edges'] as const) for (const element of constructor[family]) {
      delete element.from;
      element.input_occurrence = occurrence++;
    }
    // Retained Results preserve the producer definition and its declared
    // projection. Neither bound data CIDs nor product output form this oracle.
    full[2].domain = cid({constructor,producer_definitions:construction.slice(0,3)
      .map((step: FixtureStep)=>{
        const producer={body:{values:step.values},dependencies:[]};
        // Result publication checks the fields array itself as Select's
        // source body, not a newly authored {select: ...} operation wrapper.
        return external ? {producer,projection:Object.keys(step.values.schema)} : producer;
      }),
      version:'actql-graph-definition/0.1'});
    full[1] = cid(full[2]);
    for (const node of full[3]) node.id.domain = full[2].domain;
    for (const edge of full[4]) {
      edge.id.domain = full[2].domain;
      edge.src.domain = full[2].domain;
      edge.dst.domain = full[2].domain;
    }
    if (empty) { full[3] = []; full[4] = []; }
  }
  const selected = structuredClone(full);
  if (subset) {
    selected[3] = empty ? [] : [full[3][2]];
    selected[4] = [];
  }
  const allRows = structuredClone(presenceRows.node_rows);
  for (const row of allRows) row.id.domain = full[2].domain;
  const retained = empty ? [] : subset ? [allRows[2]] : allRows;
  return {document,retained,full:canonicalText(full),snapshot:canonicalText(selected),
    expected:external ? retained.filter(row=>row.id.definition==='N').map(({id,p})=>({id,p}))
      : retained.map(({id,labels})=>({id,labels})),
    columns:external ? ['id','p'] : ['id','labels'],
    graphTasks:external ? [3,6,7] : [3,9,10],
    relationTasks:external ? (subset ? [] : [4]) : (subset ? [11] : [4,11])};
}

function presenceKeyedDistinctScenario(empty: boolean) {
  const scenario = presenceFilterScenario(empty, false, 1);
  const {document,before} = scenario;
  document.id = `presence-keyed-distinct-${empty ? 'empty' : 'values'}`;
  // Two definitions share a raw key value, but not their typed Graph id.
  // The chosen key projection alone determines DISTINCT equality.
  const steps = document.stages[0].steps;
  steps.splice(5,steps.length-5,{distinct:['person_key'],as:'projected'});
  document.stages[0].results.out.fields = ['person_key'];
  // Input canonical order is M:1, N:1, N:2, N:4. DISTINCT retains the
  // first complete projected occurrence; optional p never participates.
  const expected = empty ? [] : [{person_key:1},{person_key:2},{person_key:4}];
  return {document,before,expected};
}

function presenceGroupScenario(empty: boolean) {
  const {document,before} = presenceFilterScenario(empty, false, 1);
  document.id = `presence-group-${empty ? 'empty' : 'values'}`;
  document.stages[0].steps.splice(5,document.stages[0].steps.length-5,
    {group:{by:['person_key'],aggregates:{
      m:{fn:'max',expr:'person_key',filter:'person_key > 0'},n:{fn:'count'},
    }},as:'grouped'});
  document.stages[0].results.out.from = 'grouped';
  document.stages[0].results.out.fields = ['person_key','m','n'];
  // M:1 and N:1 coalesce on the guaranteed raw key. Their optional property
  // states do not change the count/max; canonical GROUP key order is numeric.
  const expected = empty ? [] : [
    {person_key:1,m:1,n:2},{person_key:2,m:2,n:1},{person_key:4,m:4,n:1},
  ];
  return {document,before,expected};
}


function presenceWholeDistinctScenario(empty: boolean) {
  const {document,before} = presenceKeyedDistinctScenario(empty);
  document.id = `presence-whole-distinct-${empty ? 'empty' : 'values'}`;
  const steps = document.stages[0].steps;
  steps[5] = {distinct:true,as:'unique'};
  steps.push({select:['person_key'],as:'projected'});
  // M:1 and N:1 have different typed identities and optional p presence.
  // They remain separate complete rows even though their final keys coincide.
  const expected = empty ? [] : [{person_key:1},{person_key:1},{person_key:2},{person_key:4}];
  return {document,before,expected};
}

function deltaApplicationScenario(projection: GraphProjection, failure?: Parameters<typeof deltaScenario>[2]) {
  return deltaScenario(presenceFixture, projection, failure);
}

type TraversalScenario = {
  name: string;
  conditions?: Record<string, unknown>;
  hops?: readonly unknown[];
  relation_start?: boolean;
  start_keys: readonly number[];
  path_mode: string;
  min_hops?: number;
  max_hops?: number;
  rows: readonly {start_key: number; node_key: number; depth: number}[];
};

function traversalCases(profile: string) {
  assert.ok(['graph-traversal-modes', 'graph-traversal-selectors'].includes(profile));
  return Array.from((traversalFixture.cases as TraversalScenario[]).entries()).filter(([, scenario]) => {
    const selector = scenario.conditions !== undefined || scenario.hops !== undefined || scenario.relation_start === true;
    return selector === (profile === 'graph-traversal-selectors');
  });
}

async function checkGraphTraversal(client: Client, mode: 'local' | 'remote', index: number,
  scenario: TraversalScenario, verifySnapshots: (run: Run, rows: readonly GraphRow[]) => Promise<void>) {
  const document = structuredClone(traversalProgram);
  document.id = `property-traverse-nodes-${index}`;
  const start = scenario.relation_start ? {from:'seeds',id:'element'}
    : {ids:scenario.start_keys.map(key => traversalIdentity('N',key))};
  const body = scenario.hops ? {hops:scenario.hops}
    : {direction:'out',min_hops:scenario.min_hops,max_hops:scenario.max_hops,...scenario.conditions};
  document.stages[0].steps[3] = {from:'g',traverse:{start,...body,path_mode:scenario.path_mode,emit:'nodes'},as:'visited'};
  if (scenario.relation_start) document.stages[0].steps.splice(3,0,
    {from:'g',match_nodes:{definition:'N',label:'Node',bindings:{identity:'element'},
      where:'id = 1',fields:['element']},as:'seeds'});
  document.stages[0].steps.push({from:'visited',select:['start_id','node_id','depth'],as:'projected'});
  document.stages[0].results.out = {from:'projected',fields:['start_id','node_id','depth']};
  let traversed;
  try {
    traversed = await client.run(canonicalText(document),
      {format:'json',submissionRef:client.newSubmission({nonce:`traverse-nodes-${index}-${mode}`})});
  } catch (cause) {
    throw new Error(`Traversal submission failed: ${scenario.name}; ${String((cause as {cause?: {cause?: unknown};code?: string}).cause?.cause ?? (cause as NodeJS.ErrnoException).code)}`,{cause});
  }
  const state = await traversed.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  const expected = graphIdentityRowWire(scenario.rows.map(({start_key,node_key,depth}) => ({
    start_id:traversalIdentity('N',start_key),node_id:traversalIdentity('N',node_key),depth,
  })));
  assert.deepEqual(await traversed.result('answer').all(),expected,scenario.name);
  assert.deepEqual((await traversed.result('answer').describe()).columns.map(column=>column.name),
    ['start_id','node_id','depth']);
  await verifySnapshots(traversed, expected);
  assert.deepEqual(await (await client.attach(traversed.ref)).result('answer').all(),expected,scenario.name);
}

async function useGraphFixtureTls(t: TestContext, mode: 'local' | 'remote') {
  if (mode === 'local') return undefined;
  let tls: [Buffer, Buffer, Buffer];
  if (packed) {
    const readTls = (name: string) => readFile(new URL(`./tls/${name}`, import.meta.url));
    tls = await Promise.all([readTls('ca.crt'), readTls('site.key'), readTls('site.crt')]);
  } else {
    const directory = await mkdtemp(join(fileURLToPath(scratch), 'graph-tls-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const {certificates} = await import('../adapters/site-node/https-test-certificates.mjs');
    const {ca, siteKey, siteCertificate} = await certificates(directory);
    tls = [ca, siteKey, siteCertificate];
  }
  const previous = getCACertificates('default');
  setDefaultCACertificates([...previous, tls[0].toString('utf8')]);
  t.after(() => setDefaultCACertificates(previous));
  return tls;
}

type GraphStoreObservation = {
  starts: readonly string[];
  snapshots: ReturnType<typeof observeGraphSnapshotFiles>;
  nextPhysicalStart(signal: AbortSignal): Promise<Run['ref']>;
};

function assertGraphSnapshotStagingEmpty(directory: string) {
  const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const pending = database.prepare(`SELECT 1 FROM actql_records
      WHERE namespace = 'publication_result_staging' LIMIT 1`).get();
    assert.equal(pending, undefined, 'reclaimed snapshots leave no Store staging reservation');
  } finally {
    database.close();
  }
}

async function withAdoptedGraphStore<T>(t: TestContext, mode: 'local' | 'remote', directory: string,
  tls: Awaited<ReturnType<typeof useGraphFixtureTls>>,
  use: (client: Client, observation: GraphStoreObservation) => Promise<T>) {
  const {connect: connectNode} = await import('@actql/node');
  const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
  const journal = join(directory, 'state', 'client.sqlite3');
  const snapshots = observeGraphSnapshotFiles(t.mock, await realpath(join(directory, 'results')), journal);
  t.after(snapshots.close);
  const starts: string[] = [];
  const physicalStarts = new EventEmitter<{start: [Run['ref']]}>();
  const nextPhysicalStart = async (signal: AbortSignal) => (await once(physicalStarts, 'start', {signal}))[0];
  const observe: NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe']> =
    (operation, detail) => {
      if (operation === 'physical_start_reserved') {
        starts.push(detail.ref.runDefinitionCid);
        physicalStarts.emit('start', detail.ref);
      }
    };
  let client: Client | undefined;
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: Server | undefined;
  try {
    if (mode === 'local') {
      client = await connectNode({mode, owner: 'local', installation: {directory, authorization: {observe}}});
    } else {
      const account = await readFile(join(directory, 'source', 'account.json'));
      host = await openInstalledRemoteHttpHost({directory, authorization: {
        principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: subject => subject === 'operator' ? account : undefined, observe,
      }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
      const listening = createServer({key: tls![1], cert: tls![2]}, host.handler);
      // Keep idle HTTPS socket timers outside the cancellation clock.
      listening.maxRequestsPerSocket = 1;
      server = listening;
      await new Promise<void>((resolve, reject) => {
        listening.once('error', reject);
        listening.listen(0, '127.0.0.1', resolve);
      });
      client = await connect({mode, endpoint: `https://127.0.0.1:${(listening.address() as AddressInfo).port}/`,
        token: 'fixture-token'});
    }
    const result = await use(client, {starts, snapshots, nextPhysicalStart});
    assertGraphSnapshotStagingEmpty(directory);
    return result;
  } finally {
    try {
      await client?.close();
    } finally {
      try {
        if (server?.listening) {
          server.closeAllConnections();
          await new Promise<void>((resolve, reject) => server!.close(error => error ? reject(error) : resolve()));
        }
      } finally {
        try { if (host !== undefined) assert.deepEqual(await host.close(), {pending: false}); }
        finally { snapshots.close(); }
      }
    }
  }
}

async function checkAdoptedGraphTraversals(t: TestContext, profile: string, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  for (const [index, scenario] of traversalCases(profile)) {
    const directory = await prepareAdoptedGraphStoreFixture(t, graphTraversalStateName(mode, index));
    await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
      let establishedSnapshots: ReturnType<typeof snapshots> | undefined;
      let originalRef: string | undefined;
      await checkGraphTraversal(client, mode, index, scenario, async (run, rows) => {
        originalRef = run.ref.runDefinitionCid;
        establishedSnapshots = snapshots();
        const relation = canonicalText(rows);
        assertFixedGraphSnapshot(establishedSnapshots, run, 2, traversalSnapshot, undefined, scenario.name);
        assertFixedGraphSnapshot(establishedSnapshots, run, scenario.relation_start ? 4 : 3, relation, rows.length, scenario.name);
        assert.equal(establishedSnapshots.length, 2);
      });
      assert.ok(originalRef);
      assert.deepEqual(starts, [originalRef], 'reattachment uses the original published result');
      assert.deepEqual(snapshots(), establishedSnapshots);
    });
  }
}

function assertFixedGraphSnapshot(observed: ReturnType<ReturnType<typeof observeGraphSnapshotFiles>>, run: Run,
  task: number, body: string, rowCount?: number, label?: string) {
  const bytes = Buffer.byteLength(body);
  const original = {run: run.ref.runDefinitionCid, task};
  assert.deepEqual(observed.filter(item => item.original?.run === original.run && item.original.task === task)
    .map(({path: _, ...item}) => item), [{original,
      cid: 'sha256:' + createHash('sha256').update(body).digest('hex'),
      bytes, verifiedReadBytes: bytes, reclaimed: true, rowCount}], label);
}

async function checkAdoptedKeyedGraph(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphKeyedStateName(mode));
  const runs = await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    const evidence: string[] = [];
    const originals = await checkKeyedGraph(client, mode, t, {starts, snapshotCount: () => snapshots().length}, async run => {
      const carriers = snapshots().filter(item => item.original?.run === run.ref.runDefinitionCid && item.rowCount === undefined);
      assert.equal(carriers.length, 1);
      assertFixedGraphSnapshot(carriers, run, 2, expectedSnapshot);
      evidence.push(run.ref.runDefinitionCid);
    });
    assert.deepEqual(starts, evidence, 'each Graph is executed once and attach uses the published original');
    return originals;
  });
  const receipts = await mkdtemp(join(dirname(directory), `${graphKeyedStateName(mode)}-receipts-`));
  const original = join(receipts, 'keyed-graph-warm.json');
  const receipt = join(receipts, 'keyed-graph-cold.json');
  await writeFile(original, JSON.stringify({mode, directory, producerPid: process.pid, ...runs}));
  t.diagnostic(`closed warm Graph host; retained MATCH/TRAIL originals at ${original}`);
  const environment: NodeJS.ProcessEnv = {...process.env, ACTQL_TEST_KEYED_GRAPH_REOPEN: original};
  delete environment.NODE_TEST_CONTEXT;
  await promisify(execFile)(process.execPath, [
    '--test', '--test-name-pattern', '^cold keyed graph retained originals$', fileURLToPath(import.meta.url),
  ], {env: environment, signal: t.signal});
  const cold = JSON.parse(await readFile(receipt, 'utf8'));
  assert.ok(Number.isSafeInteger(cold.readerPid));
  assert.notEqual(cold.readerPid, process.pid);
  assert.deepEqual(cold, {mode, producerPid: process.pid, readerPid: cold.readerPid,
    matchRef: runs.match.ref, trailRef: runs.trail.ref, physicalStarts: 0, newSnapshots: 0});
  t.diagnostic(`cold Graph receipt at ${receipt}`);
}

const keyedGraphReopenPath = process.env.ACTQL_TEST_KEYED_GRAPH_REOPEN;
if (keyedGraphReopenPath !== undefined) {
  test('cold keyed graph retained originals', {timeout:60_000}, async t => {
    const original: Awaited<ReturnType<typeof checkKeyedGraph>> & {
      mode: 'local' | 'remote'; directory: string; producerPid: number;
    } = JSON.parse(await readFile(keyedGraphReopenPath, 'utf8'));
    const {mode, directory, producerPid, match, trail} = original;
    assert.notEqual(process.pid, producerPid);
    await withAdoptedGraphStore(t, mode, directory, await useGraphFixtureTls(t, mode),
      async (client, {starts, snapshots}) => {
        for (const expected of [match, trail]) {
          const attached = await client.attach(expected.ref);
          assert.deepEqual(attached.ref, expected.ref);
          const state = await attached.status();
          assert.deepEqual(keyedGraphStateFacts(state), keyedGraphStateFacts(expected.state));
          assert.equal(state.control?.physical_stop, 'confirmed');
          const result = attached.result('answer');
          assert.deepEqual((await result.describe()).columns, expected.columns);
          assert.deepEqual(await result.all(), expected.rows);
        }
        assert.deepEqual(starts, []);
        assert.deepEqual(snapshots(), []);
      });
    assertCombinedGraphRun(directory, match.ref, 2);
    assertCombinedGraphRun(directory, trail.ref, 2);
    await writeFile(join(dirname(keyedGraphReopenPath), 'keyed-graph-cold.json'), JSON.stringify({
      mode, producerPid, readerPid: process.pid, matchRef: match.ref, trailRef: trail.ref,
      physicalStarts: 0, newSnapshots: 0,
    }));
  });
}

function keyedGraphStateFacts({updated_at: _, result_availability, ...state}: Awaited<ReturnType<Run['status']>>) {
  const availability = Object.fromEntries(Object.entries(result_availability).map(
    ([name, {observed_at: _time, ...fact}]) => [name, fact],
  ));
  return {...state, result_availability: availability};
}

async function checkKeyedGraph(client: Client, mode: 'local' | 'remote', t: TestContext,
  observation: {starts: readonly string[]; snapshotCount(): number}, assertSnapshot: (run: Run) => Promise<void>) {
  // Both public transports must refuse before durable Run acceptance,
  // acquisition I/O or dispatch. A checker-only verdict is not enough.
  for (const entry of unsupported) for (const externalInput of [false,true] as const) {
    const requestId = `unsupported-${entry.operation}-${mode}-${externalInput}`;
    const submissionRef = client.newSubmission({nonce: requestId});
    const rejected = structuredClone(fixture);
    rejected.id = requestId;
    // An unavailable external binding must not turn an unsupported
    // consumer into a Source acquisition or obscure the typed refusal.
    if (externalInput) rejected.stages[0].inputs = {
      unopened:{connector:'unavailable/graph-source',resource:'never-read'},
    };
    rejected.stages[0].steps[3] = {
      from:'g', [entry.operation]:true, as:'matched',
    };
    const before = observation.starts.length;
    await assertRejectedSubmission(client, canonicalText(rejected), submissionRef, 'ClientProgramImplementationLimit');
    assert.deepEqual(observation.starts.slice(before), [],
      `${entry.operation} reached Run admission, acquisition or dispatch`);
    assert.equal(observation.snapshotCount(), 0);
  }
  t.diagnostic(`${unsupported.length} inventory-classified unsupported consumers refused with and without external input; no Run or physical work`);
  const run = await client.run(canonicalText(fixture), {format:'json',submissionRef:client.newSubmission({nonce:`property-match-${mode}`})});
  const state = await run.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  const result = run.result('answer');
  const description = await result.describe();
  assert.deepEqual(description.columns,[{name:'key',contract:{type:'number',nullable:false}}]);
  const matchRows = [{key:10},{key:11}];
  assert.deepEqual(await result.all(),matchRows);
  await assertSnapshot(run);
  assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),matchRows);

  const trail = structuredClone(fixture);
  trail.id = 'graph-trail';
  trail.stages[0].steps.splice(3,1,
    {from:'g',match_nodes:{definition:'N',label:'Node',bindings:{identity:'element'},where:'true',fields:['element']},as:'seeds'},
    {from:'g',traverse:{start:{from:'seeds',id:'element'},direction:'out',min_hops:2,max_hops:2,path_mode:'trail',emit:'paths'},as:'paths'});
  trail.stages[0].results.out = {from:'paths',fields:['start_id','end_id','hop_count','node_ids','edge_ids']};
  const paths = await client.run(canonicalText(trail), {format:'json',submissionRef:client.newSubmission({nonce:`property-trail-${mode}`})});
  const pathsState = await paths.wait();
  assert.equal(pathsState.status,'succeeded',JSON.stringify(pathsState));
  const trailResult = paths.result('answer');
  const rows = await trailResult.all();
  // Independent TRAIL oracle: two different self-loop keys can each be used
  // once; the two ordered two-hop permutations survive. No order is invented.
  const expected = [[10,11],[11,10]].map(keys => ({start_id:identity('N',1),end_id:identity('N',1),
    hop_count:2,node_ids:[identity('N',1),identity('N',1),identity('N',1)],edge_ids:keys.map(key=>identity('E',key))}));
  assert.deepEqual(rows.map(canonicalText).sort(),graphIdentityRowWire(expected).map(canonicalText).sort());
  await assertSnapshot(paths);
  return {match: {ref: run.ref, state, columns: description.columns, rows: matchRows},
    trail: {ref: paths.ref, state: pathsState, columns: (await trailResult.describe()).columns, rows}};
}

async function checkPresenceFilter(client: Client, mode: 'local' | 'remote', empty: boolean, profile: string,
  assertSnapshots: (run: Run, expected: readonly (readonly GraphRow[])[]) => Promise<void>) {
  const {document,snapshots,expected} = presenceFilterScenario(empty, profile === 'presence-selection');
  const run = await client.run(canonicalText(document),
    {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
  const state = await run.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected));
  assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected));
  assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),
    ['id','labels','person_key']);
  await assertSnapshots(run, snapshots.map(graphIdentityRowWire));
}

async function checkAdoptedPresenceFilter(t: TestContext, profile: string, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  for (const empty of [false,true] as const) {
    const name = graphPresenceStateName(profile, mode, empty);
    const directory = await prepareAdoptedGraphStoreFixture(t, name);
    await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
      await checkPresenceFilter(client, mode, empty, profile, async (run, expected) => {
        const relations = snapshots().filter(item => item.rowCount !== undefined);
        assert.equal(relations.length, expected.length);
        for (const [index, rows] of expected.entries()) {
          assertFixedGraphSnapshot(relations, run, 4 + index, canonicalText(rows), rows.length, name);
        }
        assert.deepEqual(starts, [run.ref.runDefinitionCid]);
      });
    });
  }
}

async function checkRelationSubgraph(client: Client, mode: 'local' | 'remote',
  [empty, subset, external]: typeof graphRelationSubgraphCases[number], assertSnapshots: (run: Run,
    carriers: readonly (readonly [number, string])[],
    relations: readonly (readonly [number, readonly GraphRow[]])[],
  ) => Promise<void>) {
  const {document,retained,expected,full,snapshot,columns,graphTasks,relationTasks} =
    relationSubgraphScenario(empty,subset,external);
  const run = await client.run(canonicalText(document),
    {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
  const state = await run.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected));
  assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected));
  assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),columns);
  const rows = graphIdentityRowWire(retained);
  await assertSnapshots(run, [
    [graphTasks[0]!,full], [graphTasks[1]!,full], [graphTasks[2]!,snapshot],
  ], relationTasks.map(task => [task,rows]));
}

async function checkAdoptedRelationSubgraphs(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  for (const [index, scenario] of graphRelationSubgraphCases.entries()) {
    const name = graphRelationSubgraphStateName(mode, index);
    const directory = await prepareAdoptedGraphStoreFixture(t, name);
    await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
      await checkRelationSubgraph(client, mode, scenario, async (run, carriers, relations) => {
        const observed = snapshots();
        assert.equal(observed.length, carriers.length + relations.length, name);
        for (const [task, body] of carriers) {
          assertFixedGraphSnapshot(observed, run, task, body, undefined, name);
        }
        for (const [task, rows] of relations) {
          assertFixedGraphSnapshot(observed, run, task, canonicalText(rows), rows.length, name);
        }
        assert.deepEqual(starts, [run.ref.runDefinitionCid]);
      });
    });
  }
}

async function checkPresenceAggregation(client: Client, mode: 'local' | 'remote',
  profile: GraphPresenceAggregationProfile, empty: boolean,
  assertSnapshots: (run: Run, expected: readonly (readonly GraphRow[])[]) => Promise<void>,
  physicalEvents: () => number) {
  const group = profile === 'presence-group';
  const whole = profile === 'presence-whole-distinct';
  const scenario = group ? presenceGroupScenario
    : whole ? presenceWholeDistinctScenario : presenceKeyedDistinctScenario;
  const {document,before,expected} = scenario(empty);
  const run = await client.run(canonicalText(document),
    {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
  const state = await run.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  const rows = graphIdentityRowWire(expected);
  assert.deepEqual(await run.result('answer').all(),rows);
  assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),rows);
  assert.deepEqual((await run.result('answer').describe()).columns,
    [{name:'person_key',contract:number},...(group
      ? [{name:'m',contract:{type:'number',nullable:true}},{name:'n',contract:number}] : [])]);
  await assertSnapshots(run, [graphIdentityRowWire(before), rows]);

  async function reject(rejected: typeof document, nonce: string) {
    const submissionRef = client.newSubmission({nonce});
    const previouslyObserved = physicalEvents();
    await assertRejectedSubmission(client, canonicalText(rejected), submissionRef, 'ClientProgramInvalidInput');
    assert.equal(physicalEvents(), previouslyObserved);
  }
  if (group) {
    // Unused lanes and empty Relations do not promote a Conditional field to Required.
    for (const aggregation of [
      {by:['p'],aggregates:{n:{fn:'count'}}},
      {by:['person_key'],aggregates:{n:{fn:'count',field:'p'}}},
      {by:['person_key'],aggregates:{n:{fn:'max',expr:'if(false, p, person_key)'}}},
      {by:['person_key'],aggregates:{n:{fn:'count',filter:'false AND p IS NOT NULL'}}},
      {by:['person_key'],aggregates:{n:{fn:'first',field:'person_key',order_by:[{p:'asc'}]}}},
    ] as const) {
      const rejected = scenario(empty).document;
      rejected.stages[0].steps[5].group = aggregation;
      await reject(rejected, `conditional-group-${mode}-${empty}-${cid(aggregation)}`);
    }
  } else if (!empty) {
    const rejected = presenceKeyedDistinctScenario(false).document;
    rejected.stages[0].steps[5].distinct = ['p'];
    await reject(rejected, `conditional-distinct-${mode}-p`);
    if (whole) for (const operation of [{select:['p']},{filter:'p IS NOT NULL'},
      {filter:'true OR p > 0'}] as const) {
      const rejected = presenceWholeDistinctScenario(false).document;
      rejected.stages[0].steps[6] = operation;
      await reject(rejected, `whole-conditional-ref-${mode}-${Object.keys(operation)[0]}-${Object.values(operation)[0]}`);
    }
  }
}

async function checkAdoptedPresenceAggregation(t: TestContext, profile: GraphPresenceAggregationProfile,
  mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  for (const empty of [false,true] as const) {
    const name = graphPresenceStateName(profile, mode, empty);
    const directory = await prepareAdoptedGraphStoreFixture(t, name);
    await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
      await checkPresenceAggregation(client, mode, profile, empty, async (run, expected) => {
        const relations = snapshots().filter(item => item.rowCount !== undefined);
        assert.equal(relations.length, expected.length);
        for (const [index, rows] of expected.entries()) {
          assertFixedGraphSnapshot(relations, run, 4 + index, canonicalText(rows), rows.length, name);
        }
        assert.deepEqual(starts, [run.ref.runDefinitionCid]);
      }, () => starts.length);
    });
  }
}

async function checkGraphProjections(client: Client, mode: 'local' | 'remote',
  {starts, snapshotCount, checkSnapshots}: {
    starts: readonly string[];
    snapshotCount: () => number;
    checkSnapshots: (run: Run, rows: readonly GraphRow[]) => Promise<void>;
  }) {
  // Definitions, not sample values or IS NOT NULL, determine row presence.
  // Refusal precedes durable Run acceptance and every physical step.
  for (const selector of ['select','filter','dead-filter'] as const) {
    const rejected = structuredClone(presenceFixture);
    const requestId = `conditional-property-${selector}-${mode}`;
    const submissionRef = client.newSubmission({nonce: requestId});
    rejected.stages[0].steps[5] = selector === 'select'
      ? {select:['p'],as:'projected'}
      : {filter:selector === 'dead-filter' ? 'if(false, p > 0, true)' : 'p IS NOT NULL',as:'projected'};
    rejected.stages[0].results.out.fields = selector === 'select' ? ['p'] : ['id'];
    const before = starts.length;
    const beforeSnapshots = snapshotCount();
    const checked = await client.check(rejected, {kind: 'program', scope: 'bound_input'});
    assert.equal(checked.outcome, 'completed');
    assert.equal(checked.report?.verdict, 'invalid');
    assert.equal(checked.report?.runnable.verdict, 'no');
    assert.deepEqual(starts.slice(before), []);
    assert.equal(snapshotCount(), beforeSnapshots);
    await assertRejectedSubmission(client, canonicalText(rejected), submissionRef, 'ClientProgramInvalidInput');
    assert.deepEqual(starts.slice(before), []);
    assert.equal(snapshotCount(), beforeSnapshots);
  }
  const retained: Array<{
    ref: Run['ref'];
    state: Awaited<ReturnType<Run['wait']>>;
    rows: readonly GraphRow[];
  }> = [];
  for (const projection of ['node_rows','edge_rows'] as const) {
    const document = structuredClone(presenceFixture);
    document.id = `property-${projection}`;
    document.stages[0].steps[4] = {from:'g',[projection]:true,as:'rows'};
    const before = starts.length;
    const beforeSnapshots = snapshotCount();
    const checked = await client.check(document, {kind: 'program', scope: 'bound_input'});
    assert.equal(checked.outcome, 'completed');
    assert.equal(checked.report?.verdict, 'verified');
    assert.deepEqual(checked.report?.runnable, {verdict: 'yes', reasons: []});
    assert.deepEqual(starts.slice(before), []);
    assert.equal(snapshotCount(), beforeSnapshots);
    const projected = await client.run(canonicalText(document),
      {format:'json',submissionRef:client.newSubmission({nonce:`property-${projection}-${mode}`})});
    const projectedState = await projected.wait();
    assert.equal(projectedState.status,'succeeded',JSON.stringify(projectedState));
    assert.equal(projectedState.control?.physical_stop, 'confirmed');
    const actual = await projected.result('answer').all();
    const expected = projection === 'node_rows'
      ? [{id:presenceIdentity('M',[3],['number']),labels:[]},
        ...[1,2].map(key=>({id:nodeIdentity(key),labels:['Owner','Person']}))]
      : [10,11].map(key=>({id:presenceIdentity('E',[key,'a'],['number','string']),labels:['Link']}));
    // node_rows/edge_rows preserve canonical Graph identity order. Compare
    // the ordered oracle directly; sorting would hide a transport regression.
    const expectedRows = graphIdentityRowWire(expected);
    assert.deepEqual(actual, expectedRows);
    assert.deepEqual((await projected.result('answer').describe()).columns.map(column=>column.name),['id','labels']);
    await checkSnapshots(projected, graphIdentityRowWire(presenceRows[projection]));
    retained.push({ref: projected.ref, state: projectedState, rows: expectedRows});
  }
  return retained;
}

async function checkAdoptedGraphProjections(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphProjectionStateName(mode));
  const retained = await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    return checkGraphProjections(client, mode, {
      starts,
      snapshotCount: () => snapshots().length,
      async checkSnapshots(run, rows) {
        const runId = run.ref.runDefinitionCid;
        const observed = snapshots().filter(item => item.original?.run === runId);
        assert.equal(observed.length, 2);
        assertFixedGraphSnapshot(observed, run, 3, presenceSnapshot);
        assertFixedGraphSnapshot(observed, run, 4, canonicalText(rows), rows.length);
        assert.equal(starts.filter(start => start === runId).length, 1, 'attach uses the published original');
      },
    });
  });
  await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    for (const {ref, state, rows} of retained) {
      const original = await client.attach(ref);
      assert.deepEqual(original.ref, ref);
      const reopened = await original.status();
      // A cold status observes the same saved Run and Store under the current
      // read clock. Compare the complete state independently of that sample.
      const observation = reopened.result_availability.answer.observed_at;
      assert.equal(reopened.updated_at, observation);
      assert.ok(Date.parse(observation!) >= Date.parse(state.updated_at));
      assert.deepEqual(reopened, {...state, updated_at:observation,
        result_availability:{...state.result_availability, answer:{
          ...state.result_availability.answer, observed_at:observation,
        }}});
      assert.deepEqual(await original.result('answer').all(), rows);
    }
    assert.deepEqual(starts, []);
    assert.deepEqual(snapshots(), []);
  });
}

async function checkGraphRowSelection(client: Client, mode: 'local' | 'remote', profile: GraphRowSelectionProfile,
  {starts, snapshotCount, checkSnapshots}: {
    starts: readonly string[];
    snapshotCount: () => number;
    checkSnapshots: (run: Run, graph: string, rows: readonly GraphRow[]) => Promise<void>;
  }) {
  async function reject(document: object, nonce: string) {
    const before = starts.length;
    const beforeSnapshots = snapshotCount();
    await assertRejectedSubmission(client, canonicalText(document), client.newSubmission({nonce}),
      'ClientProgramInvalidInput');
    assert.deepEqual(starts.slice(before), []);
    assert.equal(snapshotCount(), beforeSnapshots);
  }

  if (profile === 'graph-definitions') {
    for (const projection of ['node_rows','edge_rows'] as const) for (const [empty,alternate] of [[false,false],[true,false],[false,true]] as const) {
      const {document,retained,expected,snapshot,key} = definitionScenario(projection,empty,alternate);
      const run = await client.run(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${alternate}-${mode}`})});
      const state = await run.wait();
      assert.equal(state.status,'succeeded',JSON.stringify(state));
      assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
      assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
      const columns = (await run.result('answer').describe()).columns;
      assert.deepEqual(columns.map(column=>column.name),['id',key,'value']);
      assert.deepEqual(columns[2].contract,projection==='node_rows' && !alternate ? {type:'number',nullable:true} : number);
      await checkSnapshots(run, snapshot, graphIdentityRowWire(retained));
    }
    for (const body of [{definition:'Unknown'},{definition:'E'},{definition:'N',label:'Person'},{}] as const) {
      const {document} = definitionScenario('node_rows',false);
      document.stages[0].steps[4].node_rows = body;
      const requestId = `invalid-definition-${JSON.stringify(body)}-${mode}`;
      await reject(document, requestId);
    }
    for (const collision of ['id','person_key'] as const) {
      const {document} = definitionScenario('node_rows',false);
      for (const label of document.stages[0].steps[3].graph.nodes[0].labels)
        label.properties.columns[0].to = collision;
      const requestId = `selected-collision-${collision}-${mode}`;
      await reject(document, requestId);
    }
    const minimal = await client.run(canonicalText(definitionFixture),
      {format:'json',submissionRef:client.newSubmission({nonce:`minimal-definition-${mode}`})});
    const minimalState = await minimal.wait();
    assert.equal(minimalState.status,'succeeded',JSON.stringify(minimalState));
    assert.deepEqual(await minimal.result('answer').all(),[{value:7},{value:null}]);
    assert.deepEqual((await minimal.result('answer').describe()).columns,
      [{name:'value',contract:{type:'number',nullable:true}}]);
    return;
  }
  for (const projection of ['node_rows','edge_rows'] as const) for (const empty of [false,true] as const) {
    const {document,retained,snapshot,expected} = labelScenario(projection,empty);
    const run = await client.run(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
    const state = await run.wait();
    assert.equal(state.status,'succeeded',JSON.stringify(state));
    assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
    assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
    const columns = (await run.result('answer').describe()).columns;
    assert.deepEqual(columns.map(column=>column.name),['id','value']);
    assert.deepEqual(columns[1].contract,projection==='node_rows' ? {type:'number',nullable:true} : number);
    await checkSnapshots(run, snapshot, graphIdentityRowWire(retained));
  }
  for (const projection of ['node_rows','edge_rows'] as const) {
    const invalid = [{label:'Unknown'},
      {label:projection==='node_rows' ? 'Link' : 'Person'},
      {label:'Person',definition:'N'}, {label:'Person',extra:true}, {label:7}];
    for (const body of invalid) {
      const {document} = labelScenario(projection,false);
      document.stages[0].steps[4][projection] = body;
      const requestId = `invalid-label-${projection}-${JSON.stringify(body)}-${mode}`;
      await reject(document, requestId);
    }
    // Actual non-NULL sample data cannot prove Conditional presence. Both
    // populated and empty selection must reject before Run/I/O/dispatch.
    for (const empty of [false,true] as const) for (const reference of ['projection','predicate'] as const) {
      const {document} = labelScenario(projection,empty);
      const field = projection==='node_rows' ? 'q' : 'score';
      document.stages[0].steps[5] = reference==='projection'
        ? {select:['id',field],as:'guaranteed'}
        : {filter:`${field} IS NOT NULL`,as:'guaranteed'};
      const requestId = `conditional-label-${projection}-${empty}-${reference}-${mode}`;
      await reject(document, requestId);
    }
  }
  const labelMinimal = await client.run(canonicalText(labelFixture),
    {format:'json',submissionRef:client.newSubmission({nonce:`minimal-label-${mode}`})});
  const labelMinimalState = await labelMinimal.wait();
  assert.equal(labelMinimalState.status,'succeeded',JSON.stringify(labelMinimalState));
  assert.deepEqual(await labelMinimal.result('answer').all(),[{value:9},{value:7},{value:null}]);
  assert.deepEqual((await labelMinimal.result('answer').describe()).columns,
    [{name:'value',contract:{type:'number',nullable:true}}]);
}

async function checkAdoptedGraphRowSelection(t: TestContext, profile: GraphRowSelectionProfile,
  mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphRowSelectionStateName(profile, mode));
  await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    await checkGraphRowSelection(client, mode, profile, {
      starts,
      snapshotCount: () => snapshots().length,
      async checkSnapshots(run, graph, rows) {
        const runId = run.ref.runDefinitionCid;
        const observed = snapshots().filter(item => item.original?.run === runId);
        assert.equal(observed.length, 2);
        // The Graph handoff and Local Relation physical batches whitebox
        // tests assert that the original handles are revoked before reload.
        assertFixedGraphSnapshot(observed, run, 3, graph);
        assertFixedGraphSnapshot(observed, run, 4, canonicalText(rows), rows.length);
        assert.equal(starts.filter(start => start === runId).length, 1, 'attach uses the published original');
      },
    });
  });
}

async function prepareAdoptedGraphStoreFixture(t: TestContext, name: string,
  adopt?: (installation: string, directory: string) => Promise<void>) {
  if (packed) return fileURLToPath(new URL(name, import.meta.url));
  const parent = await mkdtemp(join(fileURLToPath(scratch), name + '-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const directory = join(parent, name);
  const installation = fileURLToPath(new URL('../', import.meta.url));
  if (adopt !== undefined) {
    await adopt(installation, directory);
  } else {
    const {adoptNativeGraphResultFixture} = await import('./fixtures/native-graph-source-host.mjs');
    await adoptNativeGraphResultFixture(installation, directory, 'answer');
  }
  return directory;
}

async function checkAdoptedSelectorDerive(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphSelectorDeriveStateName(mode));
  await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    for (const [selector,projection,empty] of [
      ['definition','node_rows',false], ['definition','edge_rows',false], ['definition','edge_rows',true],
      ['label','node_rows',true], ['label','node_rows',false], ['label','edge_rows',false],
      ['fixture','node_rows',false],
    ] as const) {
      const {document,retained,expected,snapshot} = selector === 'fixture'
        ? minimalSelectorDeriveScenario() : selectorDeriveScenario(selector,projection,empty);
      const run = await client.run(canonicalText(document),
        {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
      const state = await run.wait();
      assert.equal(state.status,'succeeded',JSON.stringify(state));
      assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
      assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
      const columns = (await run.result('answer').describe()).columns;
      assert.deepEqual(columns.map(column=>column.name),['id','z']);
      assert.equal(columns[1].contract.nullable,projection === 'node_rows');
      const projectionTask = selector === 'fixture' ? 3 : 4;
      const stages: [number, readonly GraphRow[]][] =
        [[projectionTask,retained],[projectionTask+1,expected]];
      const runId = run.ref.runDefinitionCid;
      const observed = snapshots().filter(item => item.original?.run === runId);
      assert.equal(observed.length, stages.length + 1, document.id);
      // The Graph handoff and Local Relation physical batches whitebox tests
      // cover revocation of the original handle before restoration.
      assertFixedGraphSnapshot(observed, run, selector === 'fixture' ? 2 : 3, snapshot, undefined, document.id);
      for (const [task, rows] of stages) {
        assertFixedGraphSnapshot(observed, run, task, canonicalText(graphIdentityRowWire(rows)), rows.length, document.id);
      }
      assert.equal(starts.filter(start => start === runId).length, 1, 'attach uses the published original');
    }
    // A common label cannot prove a property belonging to just one candidate,
    // not even when no rows exist or the branch would never be evaluated.
    for (const empty of [false,true] as const) {
      const {document} = selectorDeriveScenario('label','node_rows',empty);
      document.stages[0].steps[6].derive.z = 'if(false, q, 0)';
      const requestId=`conditional-derive-${mode}-${empty}`;
      const submissionRef=client.newSubmission({nonce:requestId});
      const before = starts.length;
      const beforeSnapshots = snapshots().length;
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(starts.slice(before), []);
      assert.equal(snapshots().length, beforeSnapshots);
    }
  });
}

function assertCombinedGraphRun(directory: string, ref: Run['ref'], count = 1) {
  const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly:true});
  try {
    const rows = db.prepare(
      "SELECT json_extract(CAST(body AS TEXT), '$.run_definition') AS definition, " +
      "json_extract(CAST(body AS TEXT), '$.physical_start_claimed') AS claimed " +
      "FROM actql_records WHERE namespace = 'client_runs'").all();
    assert.equal(rows.length, count);
    const row = rows.find(entry => JSON.parse(String(entry.definition)).run_definition_cid === ref.runDefinitionCid);
    assert.equal(row?.claimed, 1);
  } finally {
    db.close();
  }
}

async function checkAdoptedCombinedGraphSnapshots(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphCombinedSnapshotStateName(mode));
  await checkAdoptedCombinedGraphSnapshotRun(t, mode, directory, tls);
}

async function checkAdoptedCombinedGraphSnapshotRun(t: TestContext, mode: 'local' | 'remote', directory: string,
  tls: Awaited<ReturnType<typeof useGraphFixtureTls>>) {
  const document = structuredClone(presenceFixture);
  document.id = 'combined-graph-node-rows';
  document.stages[0].steps[4] = {from:'g',node_rows:true,as:'rows'};
  const expected = graphIdentityRowWire([{id:presenceIdentity('M',[3],['number']),labels:[]},
    ...[1,2].map(key => ({id:nodeIdentity(key),labels:['Owner','Person']}))]);
  const original = await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    assert.deepEqual(snapshots(), []);
    const run = await client.run(canonicalText(document),
      {format:'json',submissionRef:client.newSubmission({nonce:document.id})});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.deepEqual(await run.result('answer').all(), expected);
    assert.deepEqual((await run.result('answer').describe()).columns.map(column => column.name), ['id','labels']);
    assertCombinedGraphRun(directory, run.ref);
    await assert.rejects(access(join(directory, 'requests', 'client-requests.sqlite3')), {code:'ENOENT'});
    assert.deepEqual(starts, [run.ref.runDefinitionCid]);
    const observed = snapshots();
    const retainedRows = graphIdentityRowWire(presenceRows.node_rows);
    assert.equal(observed.length, 2);
    // The Graph handoff and Local Relation snapshot whiteboxes assert
    // that the source is revoked before the verified reload.
    assertFixedGraphSnapshot(observed, run, 3, presenceSnapshot);
    assertFixedGraphSnapshot(observed, run, 4, canonicalText(retainedRows), retainedRows.length);
    return run.ref;
  });

  await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    const attached = await client.attach(original);
    assert.deepEqual(attached.ref, original);
    assert.deepEqual(await attached.result('answer').all(), expected);
    assert.deepEqual(starts, [], 'cold attachment does not claim another physical start');
    assert.deepEqual(snapshots(), [], 'cold attachment does not reproduce the Graph or Relation snapshots');
  });
  assertCombinedGraphRun(directory, original);
}

async function checkAdoptedCombinedGraphCancellation(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphCombinedCancellationStateName(mode),
    async (installation, state) => {
      const {adoptNativeGraphCancellationFixture} = await import('./fixtures/native-graph-source-host.mjs');
      await adoptNativeGraphCancellationFixture(installation, state);
    });
  await checkAdoptedCombinedGraphSnapshotRun(t, mode, directory, tls);

  const stopped = await withAdoptedGraphStore(t, mode, directory, tls, async (client, observation) => {
    assert.deepEqual(observation.snapshots(), []);
    const result = await assertAdoptedGraphOperationCancellation(t, mode, client, observation, graphGraftSourceSuccesses[0]);
    await assert.rejects(access(join(directory, 'requests', 'client-requests.sqlite3')), {code:'ENOENT'});
    return result;
  });

  assertCombinedGraphRun(directory, stopped.ref, 2);
  await checkColdCancelledGraphRun(t, mode, directory, tls, stopped);
  assertCombinedGraphRun(directory, stopped.ref, 2);
}

async function checkColdCancelledGraphRun(t: TestContext, mode: 'local' | 'remote', directory: string,
  tls: Awaited<ReturnType<typeof useGraphFixtureTls>>,
  stopped: Awaited<ReturnType<typeof assertAdoptedGraphOperationCancellation>>) {
  await withAdoptedGraphStore(t, mode, directory, tls, async (client, {starts, snapshots}) => {
    const recovered = await client.attach(stopped.ref);
    assert.deepEqual(recovered.ref, stopped.ref);
    const state = await recovered.status();
    assert.equal(state.status, 'cancelled');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(state.result_availability, stopped.status.result_availability);
    for (const name of Object.keys(state.result_availability)) {
      await assert.rejects(recovered.result(name).all());
    }
    assert.deepEqual(starts, []);
    assert.deepEqual(snapshots(), []);
  });
}

async function assertAdoptedGraphOperationCancellation(t: TestContext, mode: 'local' | 'remote', client: Client,
  {starts, snapshots, nextPhysicalStart}: GraphStoreObservation, sample: {text: string; results: object}) {
  const document = JSON.parse(sample.text);
  document.id += '-cancel-operation';
  const text = JSON.stringify(document);
  const startsBefore = starts.length;
  const snapshotsBefore = snapshots().length;
  const currentSnapshots = () => snapshots().slice(snapshotsBefore);
  const submissionRef = client.newSubmission({nonce: `${document.id}-${mode}`});
  const options = {format: 'json' as const, submissionRef};
  const signal = AbortSignal.timeout(15_000);
  const started = nextPhysicalStart(signal);

  // Hold the submitting Host's cooperative turn until public cancellation
  // commits. Keep the physical start as the independent Run observation.
  t.mock.timers.enable({apis: [mode === 'local' ? 'setImmediate' : 'setTimeout']});
  syncBuiltinESMExports();
  let paused = true;
  const resume = () => {
    if (!paused) return;
    paused = false;
    try { t.mock.timers.tick(1); }
    finally {
      t.mock.timers.reset();
      syncBuiltinESMExports();
    }
  };
  const submission = client.run(text, options);
  try {
    const ref = await Promise.race([
      started,
      submission.then(() => assert.fail('Graph submission settled before its physical start was observed')),
    ]);
    const lookup = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    const run = await client.attach(ref, {signal});
    assert.deepEqual(run.ref, ref);
    const before = currentSnapshots();
    assert.deepEqual(starts.slice(startsBefore), [ref.runDefinitionCid]);
    for (const item of before) {
      assert.equal(item.original?.run, ref.runDefinitionCid);
      assert.ok(item.bytes > 0);
      assert.equal(item.verifiedReadBytes, item.bytes);
      assert.equal(item.reclaimed, true);
    }

    assert.equal((await run.cancel({signal})).kind, 'accepted');
    const pending = await run.status({signal});
    assert.equal(pending.control?.cancellation_requested, true);
    assert.equal(pending.control?.physical_stop, 'unknown');
    assert.equal(pending.status, 'running');
    assert.deepEqual(currentSnapshots(), before);

    resume();
    assert.deepEqual((await submission).ref, ref);
    const status = await run.wait({signal});
    assert.equal(status.status, 'cancelled', JSON.stringify(status));
    assert.equal(status.control?.physical_stop, 'confirmed');
    for (const name of Object.keys(sample.results)) {
      assert.equal(status.result_availability[name]?.state, 'unavailable', `missing availability for ${name}`);
      await assert.rejects(run.result(name).all({signal}));
    }
    const replay = await client.run(text, options);
    assert.deepEqual(replay.ref, ref);
    assert.equal((await replay.status({signal})).status, 'cancelled');
    assert.deepEqual(starts.slice(startsBefore), [ref.runDefinitionCid]);
    assert.deepEqual(currentSnapshots(), before, 'cancellation and replay leave only reclaimed snapshots');
    return {ref, status};
  } finally {
    resume();
    await submission.catch(() => {});
  }
}

async function assertFailedGraphRun(client: Client, run: Run, message: string) {
  const state = await run.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.terminal_error?.message, message);
  assert.equal(state.result_availability.answer.state, 'unavailable');
  await assert.rejects(run.result('answer').all());
  const attached = await client.attach(run.ref);
  assert.deepEqual(await attached.status(), state);
  await assert.rejects(attached.result('answer').all());
}

async function checkRemainingAdoptedGraph(t: TestContext, profile: GraphRemainingProfile,
  mode: 'local' | 'remote', partition?: string) {
  const tls = await useGraphFixtureTls(t, mode);
  const directory = await prepareAdoptedGraphStoreFixture(t, graphRemainingStateName(profile, mode, partition),
    async (installation, state) => {
      const {adoptNativeRemainingGraphFixture} = await import('./fixtures/native-graph-source-host.mjs');
      await adoptNativeRemainingGraphFixture(installation, state, profile, partition);
    });
  const cancelled = await withAdoptedGraphStore(t, mode, directory, tls, async (client, observation) => {
    const {snapshots, starts} = observation;
    const forRun = (run: Run) => snapshots().filter(item => item.original?.run === run.ref.runDefinitionCid);
    const checkGraphSnapshots = (run: Run, expected: readonly (readonly [number, string])[]) => {
      const observed = forRun(run).filter(item => item.rowCount === undefined);
      assert.deepEqual(observed.map(item => item.original?.task), expected.map(([task]) => task));
      // These physical reads and reclamation pair with the independent Graph
      // handoff and Local Relation source-revocation whiteboxes.
      for (const [task, bytes] of expected) assertFixedGraphSnapshot(observed, run, task, bytes);
    };
    if (['graph-reach', 'graph-shortest', 'graph-mean'].includes(profile)) {
      const samples = profile === 'graph-reach' ? graphReachSourceSuccesses
        : profile === 'graph-shortest' ? graphShortestSourceSuccesses
          : graphMeanSourcePartition(partition);
      for (const sample of samples) {
        const submissionRef = client.newSubmission({nonce: `${sample.name}-${mode}`});
        let run;
        try {
          run = await client.run(sample.text, {format: sample.format, submissionRef});
        } catch (error) {
          t.diagnostic(`${sample.name} rejected: ${JSON.stringify(getSubmissionOutcome(error))}`);
          throw error;
        }
        const state = await run.wait();
        assert.equal(state.status, 'succeeded', JSON.stringify(state));
        const started = starts.slice();
        const completed = snapshots();
        assert.equal(started.filter(ref => ref === run.ref.runDefinitionCid).length, 1);
        const attached = await client.attach(run.ref);
        for (const [name, expected] of Object.entries(sample.results)) {
          assert.ok(expected);
          assert.deepEqual(await run.result(name).all(), expected.rows, sample.name);
          assert.deepEqual((await run.result(name).describe()).columns, expected.columns, sample.name);
          assert.deepEqual(await attached.result(name).all(), expected.rows, sample.name);
        }
        const repeated = await client.run(sample.text, {format: sample.format, submissionRef});
        assert.deepEqual(repeated.ref, run.ref);
        assert.deepEqual(starts, started, 'Result reads and same intent must not claim another physical start');
        assert.deepEqual(snapshots(), completed, 'Result reads and same intent must not produce another snapshot');
        const retained = forRun(run).filter(item => item.rowCount !== undefined);
        if (Object.values(sample.results).some(result => result !== undefined && result.rows.length > 0)) {
          assert.ok(retained.length > 0, `${sample.name}: Graph query must traverse the retained Relation Store`);
        }
        for (const receipt of retained) {
          assert.equal(receipt.verifiedReadBytes, receipt.bytes);
          assert.equal(receipt.reclaimed, true);
        }
        assertGraphSnapshotStagingEmpty(directory);
        t.diagnostic(`Completed authored Graph fixture: ${sample.name}`);
      }
      // Use the authored operations with an incomplete scheduler turn so the
      // public Run stays available for cancellation while the clock is stopped.
      if (profile !== 'graph-mean' || partition === 'asymmetric') {
        const cancellationSample = profile === 'graph-reach'
          ? graphReachSourceSuccesses.find(sample => sample.name === 'graph-reach-json-connected-out')
          : profile === 'graph-shortest'
            ? graphShortestSourceSuccesses.find(sample => sample.name === 'graph-shortest-json-weighted-parallel-edges')
            : graphMeanSourceOracles[0];
        assert.ok(cancellationSample, 'the operation-specific cancellation control must exist');
        let text = cancellationSample.text;
        if (profile === 'graph-shortest') {
          // Extra heavier parallel edges keep the authored winner and give
          // Shortest itself enough work to yield before its output is saved.
          const weighted = JSON.parse(cancellationSample.text);
          const edges = weighted.stages[0].steps[1].values.rows;
          for (let index = 0; index < 14; index++) {
            edges.push({edge_key:20 + index, src:1, dst:2, w:3 + index});
          }
          weighted.id += '-bounded-advance';
          text = JSON.stringify(weighted);
          const control = await client.run(text,
            {format:'json', submissionRef:client.newSubmission({nonce:weighted.id})});
          assert.equal((await control.wait()).status, 'succeeded');
          for (const [name, expected] of Object.entries(cancellationSample.results)) {
            assert.ok(expected);
            assert.deepEqual(await control.result(name).all(), expected.rows);
            assert.deepEqual((await control.result(name).describe()).columns, expected.columns);
          }
        }
        const stopped = await assertAdoptedGraphOperationCancellation(t, mode, client, observation,
          {...cancellationSample, text});
        assertGraphSnapshotStagingEmpty(directory);
        if (profile !== 'graph-mean') return stopped;
      }
      return;
    }
    if (profile === 'graph-subtraction') {
      // Small authored cases cover both projections without multiplying every
      // property strategy by every transport/failure. Conditional p crosses the
      // real Relation Store before the guaranteed final projection.
      for (const [kind,projection] of [
        ['empty-right','node_rows'], ['empty-right','edge_rows'],
        ['self-remove','node_rows'], ['explicit-equality-keeps-nodes','node_rows'],
        ['remove-one-node-endpoint-closure','node_rows'],
        ['keep-nodes-remove-one-parallel-edge','edge_rows'],
        ['numeric-strategy-is-addition','node_rows'], ['numeric-strategy-is-addition','edge_rows'],
      ] as const) {
        const {document,rightSnapshot,expectedSnapshot,expectedRows,expected,fields} =
          subtractionScenario(presenceFixture,kind,projection);
        const run = await client.run(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        checkGraphSnapshots(run, ([[3,presenceSnapshot],[5,rightSnapshot!],[6,expectedSnapshot!]] as const));
        assertFixedGraphSnapshot(forRun(run), run, 7,
          canonicalText(graphIdentityRowWire(expectedRows!)), expectedRows!.length, `subtraction retained ${kind}/${projection}`);
        assertGraphSnapshotStagingEmpty(directory);
      }
      for (const kind of ['shared-payload-conflict','shared-null-numeric-rejected','endpoint-conflict-before-induced-closure'] as const) {
        const {document} = subtractionScenario(presenceFixture,kind);
        const run = await client.run(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const message = kind === 'endpoint-conflict-before-induced-closure' ? 'compute.graph_endpoint_conflict'
          : kind === 'shared-null-numeric-rejected' ? 'compute.graph_numeric_property_input' : 'compute.graph_property_conflict';
        await assertFailedGraphRun(client, run, message);
        assertGraphSnapshotStagingEmpty(directory);
      }
      for (const invalid of [{with:['right']},{with:'right',extra:true}] as const) {
        const {document} = subtractionScenario(presenceFixture,'empty-right');
        document.stages[0].steps[6].subtract_graphs = invalid;
        const requestId = `subtraction-invalid-${mode}-${cid(invalid)}`;
        const submissionRef = client.newSubmission({nonce: requestId});
        const before = {starts: starts.slice(), snapshots: snapshots()};
        await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
        assert.deepEqual(starts, before.starts);
        assert.deepEqual(snapshots(), before.snapshots);
      }
      return;
    }
    if (profile === 'graph-union' || profile === 'graph-graft') {
      const graft = profile === 'graph-graft';
      const graftDocument = (document: {id: string; stages: {steps: Record<string, unknown>[]}[]}) => {
        if (!graft) return;
        document.id = document.id.replace('union-', 'graft-');
        for (const step of document.stages[0].steps) if (step.union_graphs) {
          if ((step.union_graphs as {with: string[]}).with[0] === 'applied') step.from = 'applied';
          step.graft_graph = {with: (step.union_graphs as {with: string[]}).with[0] === 'applied' ? 'g' : (step.union_graphs as {with: string[]}).with[0]};
          delete step.union_graphs;
        }
      };
      for (const projection of ['node_rows','edge_rows'] as const) for (const numeric of [false,true] as const) for (const empty of [false,true] as const) {
        if (graft && numeric) continue;
        const {document,graphSnapshots,relationSnapshots:expectedStores,fields,expected} =
          unionGraphScenario(presenceFixture,projection,{numeric,empty});
        graftDocument(document);
        const run = await client.run(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        // Preserve the independently specified canonical Graph row order on
        // both initial read and reattach; sorting actual results hides damage.
        const startsBeforeRead = starts.slice();
        const snapshotsBeforeRead = snapshots();
        assert.equal(startsBeforeRead.filter(ref => ref === run.ref.runDefinitionCid).length, 1);
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(starts, startsBeforeRead);
        assert.deepEqual(snapshots(), snapshotsBeforeRead);
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        checkGraphSnapshots(run, graphSnapshots);
        const observed = forRun(run);
        for (const [task,rows] of expectedStores) {
          assertFixedGraphSnapshot(observed, run, task, canonicalText(graphIdentityRowWire(rows)), rows.length, `union retained task ${task}`);
        }
        assertGraphSnapshotStagingEmpty(directory);
      }
      const conflict = unionEndpointConflictScenario(presenceFixture);
      graftDocument(conflict.document);
      const rejected = await client.run(canonicalText(conflict.document),{
        format:'json',submissionRef:client.newSubmission({nonce:`${conflict.document.id}-${mode}`}),
      });
      await assertFailedGraphRun(client, rejected, 'compute.graph_endpoint_conflict');
      assertGraphSnapshotStagingEmpty(directory);
      const {document} = unionGraphScenario(presenceFixture,'node_rows');
      graftDocument(document);
      (document.stages[0].steps[6][graft ? 'graft_graph' : 'union_graphs'] as {extra?: boolean}).extra = true;
      const before = {starts: starts.slice(), snapshots: snapshots()};
      const requestId = `union-extra-field-${mode}`;
      const submissionRef = client.newSubmission({nonce: requestId});
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(starts, before.starts);
      assert.deepEqual(snapshots(), before.snapshots);
      if (graft) {
        await assertAdoptedGraphOperationCancellation(t, mode, client, observation, graphGraftSourceSuccesses[0]);
        assertGraphSnapshotStagingEmpty(directory);
      }
      return;
    }
    if (profile === 'delta-diff') {
      for (const projection of ['node_rows','edge_rows'] as const) for (const unchanged of [false,true] as const) {
        const {document,delta,target,retained,expected,fields} =
          deltaDiffScenario(presenceFixture,projection,{unchanged});
        const run = await client.run(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        checkGraphSnapshots(run, ([[3,presenceSnapshot],[5,target],[7,target]] as const));
        const observed = forRun(run);
        // The generated Delta itself crosses the real Relation Store; final
        // Graph equivalence alone cannot prove its exact actions or custody.
        // Its JSON column wraps the complete independent Delta body once.
        for (const [task,rows] of [[6,[{delta:{$json:delta}}]],[8,graphIdentityRowWire(retained)]] as const) {
          assertFixedGraphSnapshot(observed, run, task, canonicalText(rows), rows.length, `Graph diff retained task ${task}`);
        }
        assertGraphSnapshotStagingEmpty(directory);
      }
      const {document} = deltaDiffScenario(presenceFixture,'node_rows');
      (document.stages[0].steps[6].graph_diff as {extra?: boolean}).extra = true;
      const requestId = `delta-diff-extra-field-${mode}`;
      const submissionRef = client.newSubmission({nonce: requestId});
      const before = {starts: starts.slice(), snapshots: snapshots()};
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(starts, before.starts);
      assert.deepEqual(snapshots(), before.snapshots);
      return;
    }
    if (profile === 'delta-relation-composition') {
      for (const [operation,emptyTarget] of [
        ['keyed-distinct',false],['whole-distinct',false],['group',false],['edge-group',false],
        ['group',true],['edge-group',true],
      ] as const) {
        const {document,target,retained,expected,fields,columns} =
          deltaRelationCompositionScenario(presenceFixture,operation,{emptyTarget});
        if (emptyTarget) {
          // An ignored fixture option must not turn this into a duplicate
          // populated case. Empty data retains the admitted declaration body.
          const [,contractCid,contract,nodes,edges] = JSON.parse(target);
          assert.deepEqual([nodes,edges],[[],[]]);
          assert.deepEqual(contract,presenceContract);
          assert.equal(contractCid,cid(presenceContract));
          assert.deepEqual(retained,[]);
          assert.deepEqual(expected,[]);
        }
        const run = await client.run(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        const observedColumns = (await run.result('answer').describe()).columns;
        assert.deepEqual(observedColumns.map(column=>column.name),fields);
        if (columns) assert.deepEqual(observedColumns,columns);
        else assert.deepEqual(observedColumns[1],{name:'bucket',contract:number});
        checkGraphSnapshots(run, ([[3,presenceSnapshot],[5,target]] as const));
        // Do not infer intermediate optional cells from a dense final Result.
        // The real Store revokes each saved output before verified reload.
        const observed = forRun(run);
        const expectedStores: [number, readonly GraphRow[]][] = operation === 'edge-group' ? [[6,retained!]]
          : [[6,retained!],[7,expected!]];
        for (const [task,rows] of expectedStores) {
          assertFixedGraphSnapshot(observed, run, task, canonicalText(graphIdentityRowWire(rows)), rows.length, `${operation} retained task ${task}`);
        }
        assertGraphSnapshotStagingEmpty(directory);
      }
      const {document} = deltaRelationCompositionScenario(presenceFixture,'group');
      (document.stages[0].steps[8].group as {aggregates: {m: {expr: string}}}).aggregates.m.expr = 'if(false, p, bucket)';
      const requestId = `delta-conditional-group-${mode}`;
      const submissionRef = client.newSubmission({nonce: requestId});
      const before = {starts: starts.slice(), snapshots: snapshots()};
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(starts, before.starts);
      assert.deepEqual(snapshots(), before.snapshots);
      return;
    }
    if (profile === 'delta-application') {
      for (const projection of ['node_rows','edge_rows'] as const) {
        const {document,target,retained,expected,fields} = deltaApplicationScenario(projection);
        const run = await client.run(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        checkGraphSnapshots(run, ([[3,presenceSnapshot],[5,target]] as const));
        // Observe the full sparse rows before projection, through the real
        // Relation Store. Missing, NULL and value must not be reconstructed
        // from the final result, nor from a Graph-only snapshot roundtrip.
        const observed = forRun(run);
        // The bridge retains all sparse cells before the final Relation
        // interval. On the node case the next saved task is that interval's
        // projected result, with its own canonical bytes and original owner.
        assertFixedGraphSnapshot(observed, run, 6,
          canonicalText(graphIdentityRowWire(retained)), retained.length);
        if (projection === 'node_rows') assertFixedGraphSnapshot(observed, run, 7,
          canonicalText(graphIdentityRowWire(expected)), expected.length);
        assertGraphSnapshotStagingEmpty(directory);
      }
      for (const failure of ['malformed','wrong-base','wrong-target'] as const) {
        const {document} = deltaApplicationScenario('node_rows',failure);
        const run = await client.run(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        await assertFailedGraphRun(client, run, 'compute.graph_delta_' + failure.replaceAll('-', '_'));
        assertGraphSnapshotStagingEmpty(directory);
      }
      return;
    }
  });
  if (cancelled !== undefined) await checkColdCancelledGraphRun(t, mode, directory, tls, cancelled);
}

// The shared registration retains scientific names and drives packed selection.
for (const {mode,profile,name,partition} of graphPublicHostCases as readonly (typeof graphPublicHostCases[number] & {mode: 'local'|'remote';partition?: string})[]) {
  test(name, {timeout:60_000}, async t => {
    if (profile === 'combined-graph-snapshots') {
      await checkAdoptedCombinedGraphSnapshots(t, mode);
      return;
    }
    if (profile === 'combined-graph-cancellation') {
      await checkAdoptedCombinedGraphCancellation(t, mode);
      return;
    }
    if (profile === 'selector-derive') {
      await checkAdoptedSelectorDerive(t, mode);
      return;
    }
    if (isGraphRowSelectionProfile(profile)) {
      await checkAdoptedGraphRowSelection(t, profile, mode);
      return;
    }
    if (profile === 'graph-projections') {
      await checkAdoptedGraphProjections(t, mode);
      return;
    }
    if (isGraphPresenceAggregationProfile(profile)) {
      await checkAdoptedPresenceAggregation(t, profile, mode);
      return;
    }
    if (profile === 'relation-subgraph') {
      await checkAdoptedRelationSubgraphs(t, mode);
      return;
    }
    if (profile === 'presence-filter' || profile === 'presence-selection') {
      await checkAdoptedPresenceFilter(t, profile, mode);
      return;
    }
    if (profile === 'graph') {
      await checkAdoptedKeyedGraph(t, mode);
      return;
    }
    if (profile === 'graph-traversal-modes' || profile === 'graph-traversal-selectors') {
      await checkAdoptedGraphTraversals(t, profile, mode);
      return;
    }
    if (isGraphRemainingProfile(profile)) {
      await checkRemainingAdoptedGraph(t, profile, mode, partition);
      return;
    }
    assert.fail(`unhandled Graph fixture profile ${profile}`);
  });
}
