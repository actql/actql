import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {access, mkdir, mkdtemp, readFile, readdir, realpath, rm} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {registerHooks} from 'node:module';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test, {type TestContext} from 'node:test';
import {graphCombinedSnapshotStateName, graphKeyedStateName, graphPresenceStateName, graphPublicHostCases, graphRelationSubgraphCases,
  graphProjectionStateName, graphRelationSubgraphStateName, graphRowSelectionStateName,
  graphSelectorDeriveStateName, graphTraversalStateName,
  isGraphRowSelectionProfile, type GraphRowSelectionProfile,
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
type EmbeddedModule = typeof import('../adapters/host-node/embedded-local.mjs');
type Client = Awaited<ReturnType<SdkModule['connect']>>;
type Run = Awaited<ReturnType<Client['startSource']>>;
type SubmissionOutcome = NonNullable<ReturnType<SdkModule['getSubmissionOutcome']>>;
type RejectedSubmission = Extract<SubmissionOutcome, {kind: 'not_accepted'}>;
type SampleResult = {rows: readonly GraphRow[]; columns: readonly object[]};
type GraphSample = {name: string; text: string; format: NonNullable<Parameters<Client['startSource']>[1]>['format'];
  results: Record<string, SampleResult>};
type GraphProperties = GraphRow & {p?: number | null; weight?: number | null};
type CheckObservation = {kind?: string; code?: string; report?: {diagnostics?: unknown}};
type GraphProjection = 'node_rows' | 'edge_rows';
type GraphRow = Record<string, unknown> & {node_ids?: readonly unknown[]; edge_ids?: readonly unknown[]};
type FixtureStep = {values: {schema: object; rows: Record<string, unknown>[]}; graph?: object; as?: string};
type SnapshotObservation = {task: number; cid: string; bytes: number; verifiedReadBytes: number;
  sourceReleased: boolean; restored: boolean; temporaryBodyReclaimed: boolean};
type PhysicalObservation = {task: number; work: string|number|bigint; ref: Run['ref'];
  carrierSnapshots?: readonly SnapshotObservation[]; relationSnapshots?: readonly SnapshotObservation[]; code?: string};
// The same independent oracle runs against source and repository-external
// tarballs. The packed branch imports no checkout implementation or toolchain.
const packed = process.env.ACTQL_GRAPH_PACKED === '1';
const {connect, ClientError, getSubmissionOutcome}: Pick<SdkModule, 'connect'|'ClientError'|'getSubmissionOutcome'> = await import(packed ? '@actql/sdk' : '../packages/sdk/index.mjs');
const combinedCancellationGate = 'actql.test.graph-combined-cancellation';
const computeHook = registerHooks({
  load(url, context, nextLoad) {
    const loaded = nextLoad(url, context);
    if (!url.endsWith('/adapters/local-node/strategy-bundle.mjs')) return loaded;
    computeHook.deregister();
    const source = String(loaded.source);
    const advance = /if \(faultInjection !== undefined && observation\.work > 0n &&\s+!observation\.complete\) \{/gu;
    assert.equal([...source.matchAll(advance)].length, 1);
    // Hold the same incomplete advance on the ordinary route, whose Host
    // configuration does not supply the legacy faultInjection option.
    return {...loaded, source: source.replace(advance, boundary =>
      `if (observation.work > 0n && !observation.complete) {
        const gate = globalThis[Symbol.for('${combinedCancellationGate}')];
        if (gate !== undefined) await gate(task);
      }\n${boundary}`)};
  },
});

// Refusal is durable intent evidence, never an accepted Run or a missing legacy ID.
async function assertRejectedSubmission(client: Client, source: string, submissionRef: ReturnType<Client['newSubmission']>, code: string) {
  let outcome: ReturnType<SdkModule['getSubmissionOutcome']>;
  await assert.rejects(client.startSource(source, {format: 'json', submissionRef}), error => {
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
const snapshotCid = 'sha256:' + createHash('sha256').update(expectedSnapshot).digest('hex');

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
  const snapshots = selection ? [before,before,sorted,retained] : [before,retained];
  return {document,before,retained,snapshots,expected:retained.map(({id,labels,person_key})=>({id,labels,person_key}))};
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
    traversed = await client.startSource(canonicalText(document),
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

async function useGraphFixtureTls(t: TestContext, mode: 'local' | 'remote', sourceTls?: [Buffer, Buffer, Buffer]) {
  const readTls = (name: string) => readFile(new URL(`./tls/${name}`, import.meta.url));
  const tls = mode === 'remote'
    ? sourceTls ?? await Promise.all([readTls('ca.crt'), readTls('site.key'), readTls('site.crt')])
    : undefined;
  if (tls) {
    const previous = getCACertificates('default');
    setDefaultCACertificates([...previous, tls[0].toString('utf8')]);
    t.after(() => setDefaultCACertificates(previous));
  }
  return tls;
}

async function withAdoptedGraphStore<T>(t: TestContext, mode: 'local' | 'remote', name: string,
  tls: Awaited<ReturnType<typeof useGraphFixtureTls>>, use: (client: Client, observation: {
    starts: readonly string[];
    snapshots: ReturnType<typeof observeGraphSnapshotFiles>;
  }) => Promise<T>) {
  const {connect: connectNode} = await import('@actql/node');
  const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
  const directory = fileURLToPath(new URL(name, import.meta.url));
  const journal = join(directory, 'state', 'client.sqlite3');
  const snapshots = observeGraphSnapshotFiles(t.mock, await realpath(join(directory, 'results')), journal);
  t.after(snapshots.close);
  const starts: string[] = [];
  const observe: NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe']> =
    (operation, detail) => {
      if (operation === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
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
      server = listening;
      await new Promise<void>((resolve, reject) => {
        listening.once('error', reject);
        listening.listen(0, '127.0.0.1', resolve);
      });
      client = await connect({mode, endpoint: `https://127.0.0.1:${(listening.address() as AddressInfo).port}/`,
        token: 'fixture-token'});
    }
    const result = await use(client, {starts, snapshots});
    const database = new DatabaseSync(journal, {readOnly: true});
    try {
      const pending = database.prepare(`SELECT 1 FROM actql_records
        WHERE namespace = 'publication_result_staging' LIMIT 1`).get();
      assert.equal(pending, undefined, 'reclaimed snapshots leave no Store staging reservation');
    } finally { database.close(); }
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
    await withAdoptedGraphStore(t, mode, graphTraversalStateName(mode, index), tls, async (client, {starts, snapshots}) => {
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
  await withAdoptedGraphStore(t, mode, graphKeyedStateName(mode), tls, async (client, {starts, snapshots}) => {
    const evidence: string[] = [];
    await checkKeyedGraph(client, mode, t, {starts, snapshotCount: () => snapshots().length}, async run => {
      const carriers = snapshots().filter(item => item.original?.run === run.ref.runDefinitionCid && item.rowCount === undefined);
      assert.equal(carriers.length, 1);
      assertFixedGraphSnapshot(carriers, run, 2, expectedSnapshot);
      evidence.push(run.ref.runDefinitionCid);
    });
    assert.deepEqual(starts, evidence, 'each Graph is executed once and attach uses the published original');
  });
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
  const run = await client.startSource(canonicalText(fixture), {format:'json',submissionRef:client.newSubmission({nonce:`property-match-${mode}`})});
  const state = await run.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  const result = run.result('answer');
  const description = await result.describe();
  assert.deepEqual(description.columns,[{name:'key',contract:{type:'number',nullable:false}}]);
  assert.deepEqual(await result.all(),[{key:10},{key:11}]);
  await assertSnapshot(run);
  assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),[{key:10},{key:11}]);

  const trail = structuredClone(fixture);
  trail.id = 'graph-trail';
  trail.stages[0].steps.splice(3,1,
    {from:'g',match_nodes:{definition:'N',label:'Node',bindings:{identity:'element'},where:'true',fields:['element']},as:'seeds'},
    {from:'g',traverse:{start:{from:'seeds',id:'element'},direction:'out',min_hops:2,max_hops:2,path_mode:'trail',emit:'paths'},as:'paths'});
  trail.stages[0].results.out = {from:'paths',fields:['start_id','end_id','hop_count','node_ids','edge_ids']};
  const paths = await client.startSource(canonicalText(trail), {format:'json',submissionRef:client.newSubmission({nonce:`property-trail-${mode}`})});
  const pathsState = await paths.wait();
  assert.equal(pathsState.status,'succeeded',JSON.stringify(pathsState));
  const rows = await paths.result('answer').all();
  // Independent TRAIL oracle: two different self-loop keys can each be used
  // once; the two ordered two-hop permutations survive. No order is invented.
  const expected = [[10,11],[11,10]].map(keys => ({start_id:identity('N',1),end_id:identity('N',1),
    hop_count:2,node_ids:[identity('N',1),identity('N',1),identity('N',1)],edge_ids:keys.map(key=>identity('E',key))}));
  assert.deepEqual(rows.map(canonicalText).sort(),graphIdentityRowWire(expected).map(canonicalText).sort());
  await assertSnapshot(paths);
}

async function checkPresenceFilter(client: Client, mode: 'local' | 'remote', empty: boolean, profile: string,
  assertSnapshots: (run: Run, expected: readonly (readonly GraphRow[])[]) => Promise<void>) {
  const {document,snapshots,expected} = presenceFilterScenario(empty, profile === 'presence-selection');
  const run = await client.startSource(canonicalText(document),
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
    await withAdoptedGraphStore(t, mode, name, tls, async (client, {starts, snapshots}) => {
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
  const run = await client.startSource(canonicalText(document),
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
    await withAdoptedGraphStore(t, mode, name, tls, async (client, {starts, snapshots}) => {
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
  const run = await client.startSource(canonicalText(document),
    {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
  const state = await run.wait();
  assert.equal(state.status,'succeeded',JSON.stringify(state));
  const rows = graphIdentityRowWire(expected);
  assert.deepEqual(await run.result('answer').all(),rows);
  assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),rows);
  assert.deepEqual((await run.result('answer').describe()).columns,
    [{name:'person_key',contract:number},...(group
      ? [{name:'m',contract:{type:'number',nullable:true}},{name:'n',contract:number}] : [])]);
  await assertSnapshots(run, [graphIdentityRowWire(before), whole ? graphIdentityRowWire(before) : rows]);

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
    await withAdoptedGraphStore(t, mode, name, tls, async (client, {starts, snapshots}) => {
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
    await assertRejectedSubmission(client, canonicalText(rejected), submissionRef, 'ClientProgramInvalidInput');
    assert.deepEqual(starts.slice(before), []);
    assert.equal(snapshotCount(), beforeSnapshots);
  }
  for (const projection of ['node_rows','edge_rows'] as const) {
    const document = structuredClone(presenceFixture);
    document.id = `property-${projection}`;
    document.stages[0].steps[4] = {from:'g',[projection]:true,as:'rows'};
    const projected = await client.startSource(canonicalText(document),
      {format:'json',submissionRef:client.newSubmission({nonce:`property-${projection}-${mode}`})});
    const projectedState = await projected.wait();
    assert.equal(projectedState.status,'succeeded',JSON.stringify(projectedState));
    const actual = await projected.result('answer').all();
    const expected = projection === 'node_rows'
      ? [{id:presenceIdentity('M',[3],['number']),labels:[]},
        ...[1,2].map(key=>({id:nodeIdentity(key),labels:['Owner','Person']}))]
      : [10,11].map(key=>({id:presenceIdentity('E',[key,'a'],['number','string']),labels:['Link']}));
    // node_rows/edge_rows preserve canonical Graph identity order. Compare
    // the ordered oracle directly; sorting would hide a transport regression.
    assert.deepEqual(actual,graphIdentityRowWire(expected!));
    assert.deepEqual((await projected.result('answer').describe()).columns.map(column=>column.name),['id','labels']);
    assert.deepEqual(await (await client.attach(projected.ref)).result('answer').all(),graphIdentityRowWire(expected!));
    await checkSnapshots(projected, graphIdentityRowWire(presenceRows[projection]));
  }
}

async function checkAdoptedGraphProjections(t: TestContext, mode: 'local' | 'remote') {
  const tls = await useGraphFixtureTls(t, mode);
  await withAdoptedGraphStore(t, mode, graphProjectionStateName(mode), tls, async (client, {starts, snapshots}) => {
    await checkGraphProjections(client, mode, {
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
      const run = await client.startSource(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${alternate}-${mode}`})});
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
    const minimal = await client.startSource(canonicalText(definitionFixture),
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
    const run = await client.startSource(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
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
  const labelMinimal = await client.startSource(canonicalText(labelFixture),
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
  await withAdoptedGraphStore(t, mode, graphRowSelectionStateName(profile, mode), tls, async (client, {starts, snapshots}) => {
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

async function prepareAdoptedGraphStoreFixture(t: TestContext, mode: 'local' | 'remote', name: string) {
  let selected = new URL(name, import.meta.url);
  let sourceTls: [Buffer, Buffer, Buffer] | undefined;
  if (!packed) {
    const parent = await mkdtemp(join(fileURLToPath(scratch), name + '-'));
    t.after(() => rm(parent, {recursive: true, force: true}));
    const directory = join(parent, name);
    const {adoptNativeGraphResultFixture} = await import('./fixtures/native-graph-source-host.mjs');
    await adoptNativeGraphResultFixture(fileURLToPath(new URL('../', import.meta.url)), directory, 'answer');
    selected = pathToFileURL(directory);
    if (mode === 'remote') {
      const tlsDirectory = join(parent, 'tls');
      await mkdir(tlsDirectory);
      const {certificates} = await import('../adapters/site-node/https-test-certificates.mjs');
      const {ca, siteKey, siteCertificate} = await certificates(tlsDirectory);
      sourceTls = [ca, siteKey, siteCertificate];
    }
  }
  return {name: selected.href, directory: fileURLToPath(selected), tls: await useGraphFixtureTls(t, mode, sourceTls)};
}

async function checkAdoptedSelectorDerive(t: TestContext, mode: 'local' | 'remote') {
  const {name, tls} = await prepareAdoptedGraphStoreFixture(t, mode, graphSelectorDeriveStateName(mode));
  await withAdoptedGraphStore(t, mode, name, tls, async (client, {starts, snapshots}) => {
    for (const [selector,projection,empty] of [
      ['definition','node_rows',false], ['definition','edge_rows',false], ['definition','edge_rows',true],
      ['label','node_rows',true], ['label','node_rows',false], ['label','edge_rows',false],
      ['fixture','node_rows',false],
    ] as const) {
      const {document,retained,derived,expected,snapshot} = selector === 'fixture'
        ? minimalSelectorDeriveScenario() : selectorDeriveScenario(selector,projection,empty);
      const run = await client.startSource(canonicalText(document),
        {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
      const state = await run.wait();
      assert.equal(state.status,'succeeded',JSON.stringify(state));
      assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
      assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
      const columns = (await run.result('answer').describe()).columns;
      assert.deepEqual(columns.map(column=>column.name),['id','z']);
      assert.equal(columns[1].contract.nullable,projection === 'node_rows');
      const stages: [number, readonly GraphRow[]][] = selector === 'label' ? [[4,retained],[5,retained],[6,derived]]
        : selector === 'fixture' ? [[3,retained],[4,retained],[5,derived]]
        : [[4,retained],[6,derived]];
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
  const {name, directory, tls} = await prepareAdoptedGraphStoreFixture(t, mode, graphCombinedSnapshotStateName(mode));
  const document = structuredClone(presenceFixture);
  document.id = 'combined-graph-node-rows';
  document.stages[0].steps[4] = {from:'g',node_rows:true,as:'rows'};
  const expected = graphIdentityRowWire([{id:presenceIdentity('M',[3],['number']),labels:[]},
    ...[1,2].map(key => ({id:nodeIdentity(key),labels:['Owner','Person']}))]);
  const original = await withAdoptedGraphStore(t, mode, name, tls, async (client, {starts, snapshots}) => {
    assert.deepEqual(snapshots(), []);
    const run = await client.startSource(canonicalText(document),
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
    assertFixedGraphSnapshot(observed, run, 3, presenceSnapshot);
    assertFixedGraphSnapshot(observed, run, 4, canonicalText(retainedRows), retainedRows.length);
    return run.ref;
  });

  await withAdoptedGraphStore(t, mode, name, tls, async (client, {starts, snapshots}) => {
    const attached = await client.attach(original);
    assert.deepEqual(attached.ref, original);
    assert.deepEqual(await attached.result('answer').all(), expected);
    assert.deepEqual(starts, [], 'cold attachment does not claim another physical start');
    assert.deepEqual(snapshots(), [], 'cold attachment does not reproduce the Graph or Relation snapshots');
  });
  assertCombinedGraphRun(directory, original);
}

// The shared registration retains scientific names and drives packed selection.
for (const {mode,profile,name,partition} of graphPublicHostCases as readonly (typeof graphPublicHostCases[number] & {mode: 'local'|'remote';partition?: string})[]) {
  test(name, {timeout:60_000}, async t => {
    if (profile === 'combined-graph-snapshots') {
      await checkAdoptedCombinedGraphSnapshots(t, mode);
      return;
    }
    if (profile === 'selector-derive') {
      await checkAdoptedSelectorDerive(t, mode);
      return;
    }
    if (packed && isGraphRowSelectionProfile(profile)) {
      await checkAdoptedGraphRowSelection(t, profile, mode);
      return;
    }
    if (packed && profile === 'graph-projections') {
      await checkAdoptedGraphProjections(t, mode);
      return;
    }
    if (packed && isGraphPresenceAggregationProfile(profile)) {
      await checkAdoptedPresenceAggregation(t, profile, mode);
      return;
    }
    if (packed && profile === 'relation-subgraph') {
      await checkAdoptedRelationSubgraphs(t, mode);
      return;
    }
    if (packed && (profile === 'presence-filter' || profile === 'presence-selection')) {
      await checkAdoptedPresenceFilter(t, profile, mode);
      return;
    }
    if (packed && profile === 'graph') {
      await checkAdoptedKeyedGraph(t, mode);
      return;
    }
    if (packed && (profile === 'graph-traversal-modes' || profile === 'graph-traversal-selectors')) {
      await checkAdoptedGraphTraversals(t, profile, mode);
      return;
    }
    const directory = await mkdtemp(new URL(`${mode}-`, scratch) as unknown as string);
    t.diagnostic(`Retained Host regression evidence: ${directory}`);
    const snapshots = new Map<string, readonly SnapshotObservation[] | undefined>();
    const relationSnapshots = new Map<string, readonly SnapshotObservation[] | undefined>();
    const snapshotWaiters = new Map<string, () => void>();
    const physicalSteps: string[] = [];
    let cancellationTask: number | undefined;
    let cancellationBarrier: PromiseWithResolvers<number> | undefined;
    let releaseCancellation: PromiseWithResolvers<void> | undefined;
    // Never leave a fixture-held physical execution blocking Host close.
    t.after(() => releaseCancellation?.resolve());
    function recordSnapshots(detail: PhysicalObservation) {
      snapshots.set(detail.ref.runDefinitionCid, detail.carrierSnapshots);
      relationSnapshots.set(detail.ref.runDefinitionCid, detail.relationSnapshots);
      snapshotWaiters.get(detail.ref.runDefinitionCid)?.();
    }
    const combinedCancellation = profile === 'combined-graph-cancellation';
    const keys = combinedCancellation ? undefined : generateKeyPairSync('ed25519');
    const authorization = {accountConfiguration:canonicalText({
      version:'actql-execution-account-config/0.1', account_id:'graph-test-owner',
      entries:[{entry_id:'graph-test-allow', outcome:'allow', principal:{all:true},
        connection:{all:true}, resource:{all:true}, operation:{all:true}, exclusions:[]}]}),
      observe(name: string, detail: PhysicalObservation) {
        if (name === 'dispatch_failed') t.diagnostic(`Dispatch failure: ${detail.code}`);
        if (combinedCancellation) {
          physicalSteps.push(name);
          if (name === 'computed') recordSnapshots(detail);
        }
      },
      ...(keys === undefined ? {} : {
        hostKey:{keyId:'graph-test-host', privateKey:keys.privateKey.export({type:'pkcs8',format:'pem'})},
        reviewers:[{keyId:'graph-test-reviewer', reviewerId:'graph-test-reviewer',
          principalId:userInfo().username, publicKey:keys.publicKey.export({type:'spki',format:'pem'})}],
        async faultInjection(name: string, detail: PhysicalObservation) {
          physicalSteps.push(name);
          if (name === 'local_compute_advanced' && detail.task === cancellationTask) {
            assert.ok(BigInt(detail.work) > 0n);
            cancellationBarrier!.resolve(detail.task);
            await releaseCancellation!.promise;
          }
          if (name === 'computed') recordSnapshots(detail);
        },
      })};
    const waitForCompletedSnapshots = async (run: Run) => {
      if (relationSnapshots.has(run.ref.runDefinitionCid)) return;
      const signal = AbortSignal.timeout(5_000);
      await new Promise<void>((resolve, reject) => {
        const abort = () => reject(signal.reason);
        signal.addEventListener('abort', abort, {once: true});
        snapshotWaiters.set(run.ref.runDefinitionCid, () => {
          signal.removeEventListener('abort', abort);
          snapshotWaiters.delete(run.ref.runDefinitionCid);
          resolve();
        });
      });
    };
    const assertSnapshot = async (run: Run, task = 2, expectedCid = snapshotCid, expectedBytes = expectedSnapshot) => {
      // This awaited installed fault hook observes the completed physical
      // route, not an SDK-created diagnostic or a new execution authority.
      if (!snapshots.has(run.ref.runDefinitionCid)) await new Promise<void>(resolve =>
        snapshotWaiters.set(run.ref.runDefinitionCid,resolve));
      assert.deepEqual(snapshots.get(run.ref.runDefinitionCid), [{task,cid:expectedCid,
        bytes:Buffer.byteLength(expectedBytes),verifiedReadBytes:Buffer.byteLength(expectedBytes),
        sourceReleased:true,restored:true,temporaryBodyReclaimed:true}]);
      assert.deepEqual(await readdir(`${directory}/carrier-snapshots`), []);
    };
    let material: {ca: Buffer; siteKey: Buffer; siteCertificate: Buffer} | undefined;
    if (mode === 'remote') {
      if (packed) {
        const read = (name: string) => readFile(new URL(`./tls/${name}`, import.meta.url));
        material = {ca:await read('ca.crt'),siteKey:await read('site.key'),siteCertificate:await read('site.crt')};
      } else {
        const {certificates} = await import('../adapters/site-node/https-agent-harness.mjs');
        const tlsDirectory = await mkdtemp(new URL('tls-', scratch) as unknown as string);
        material = await certificates(tlsDirectory);
      }
      const previousCAs = getCACertificates('default');
      // Trust the synthetic fixture CA; TLS and hostname checks stay enabled.
      setDefaultCACertificates([...previousCAs,material!.ca.toString('utf8')]);
      t.after(() => setDefaultCACertificates(previousCAs));
    }
    const {connectEmbeddedLocal, openInstalledRemoteHttpHost}: Pick<EmbeddedModule, 'connectEmbeddedLocal'|'openInstalledRemoteHttpHost'> = await import(packed
      ? new URL('./adapters/host-node/embedded-local.mjs', import.meta.resolve('@actql/local-node')) as unknown as string
      : '../adapters/host-node/embedded-local.mjs');
    async function openClient() {
      let client: Client | undefined;
      let host: Awaited<ReturnType<EmbeddedModule['openInstalledRemoteHttpHost']>> | undefined;
      let server: Server | undefined;
      let closing: Promise<void> | undefined;
      const close = () => closing ??= (async () => {
        try {
          await client?.close();
        } finally {
          try {
            if (server?.listening) {
              await new Promise<void>((resolve, reject) =>
                server!.close(error => error ? reject(error) : resolve()));
            }
          } finally {
            await host?.close();
          }
        }
      })();
      t.after(close);
      if (mode === 'local') {
        client = await connectEmbeddedLocal({mode, owner:'local', installation:{directory,authorization}}) as unknown as Client;
      } else {
        host = await openInstalledRemoteHttpHost({directory,authorization,
          authenticate:(header: string | undefined) => header === 'Bearer synthetic-test-token' ? userInfo().username : undefined});
        server = createServer({key:material!.siteKey, cert:material!.siteCertificate},host.handler);
        const listening = server;
        await new Promise<void>((resolve,reject) => {listening.once('error',reject);listening.listen(0,'127.0.0.1',resolve);});
        const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
        client = await connect({mode,endpoint,token:'synthetic-test-token'});
      }
      return {client,close};
    }
    const {client,close} = await openClient();
    if (combinedCancellation) {
      const snapshotDirectory = join(directory, 'carrier-snapshots');
      await assert.rejects(access(snapshotDirectory), {code:'ENOENT'});
      const document = structuredClone(presenceFixture);
      document.id = 'combined-graph-node-rows';
      document.stages[0].steps[4] = {from:'g',node_rows:true,as:'rows'};
      const run = await client.startSource(canonicalText(document),
        {format:'json',submissionRef:client.newSubmission({nonce:document.id})});
      const state = await run.wait();
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      const expected = graphIdentityRowWire([{id:presenceIdentity('M',[3],['number']),labels:[]},
        ...[1,2].map(key => ({id:nodeIdentity(key),labels:['Owner','Person']}))]);
      assert.deepEqual(await run.result('answer').all(), expected);
      assert.deepEqual((await run.result('answer').describe()).columns.map(column => column.name), ['id','labels']);

      assertCombinedGraphRun(directory, run.ref);
      await assert.rejects(access(join(directory, 'requests', 'client-requests.sqlite3')), {code:'ENOENT'});
      await waitForCompletedSnapshots(run);
      const runWork = () => physicalSteps.filter(name => name === 'physical_start_reserved' || name === 'computed');
      assert.deepEqual(runWork(), ['physical_start_reserved','computed']);
      await close();
      const reopened = await openClient();
      const attached = await reopened.client.attach(run.ref);
      assert.deepEqual(attached.ref, run.ref);
      assert.deepEqual(await attached.result('answer').all(), expected);
      await reopened.close();
      assertCombinedGraphRun(directory, run.ref);
      assert.deepEqual(runWork(), ['physical_start_reserved','computed']);

      const retainedRows = graphIdentityRowWire(presenceRows.node_rows);
      const retainedBytes = Buffer.byteLength(canonicalText(retainedRows));
      const graphBytes = Buffer.byteLength(presenceSnapshot);
      assert.deepEqual({
        graph: snapshots.get(run.ref.runDefinitionCid),
        relation: relationSnapshots.get(run.ref.runDefinitionCid),
      }, {
        graph: [{task:3,cid:presenceSnapshotCid,bytes:graphBytes,verifiedReadBytes:graphBytes,
          sourceReleased:true,restored:true,temporaryBodyReclaimed:true}],
        relation: [{task:4,cid:cid(retainedRows),bytes:retainedBytes,verifiedReadBytes:retainedBytes,
          rows:retainedRows.length,sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true}],
      });
      assert.deepEqual(await readdir(snapshotDirectory), []);
      const cancellation = await openClient();
      const stopped = await assertOperationCancellation(graphGraftSourceSuccesses[0], 3, cancellation.client);
      await cancellation.close();
      assertCombinedGraphRun(directory, stopped.ref, 2);
      const afterCancellation = await openClient();
      const recovered = await afterCancellation.client.attach(stopped.ref);
      const recoveredState = await recovered.status();
      assert.equal(recoveredState.status, 'cancelled');
      assert.equal(recoveredState.control?.physical_stop, 'confirmed');
      assert.deepEqual(recoveredState.result_availability, stopped.status.result_availability);
      for (const name of Object.keys(recoveredState.result_availability)) {
        await assert.rejects(recovered.result(name).all());
      }
      await afterCancellation.close();
      return;
    }
    async function assertOperationCancellation(sample: {text: string;results: object}, task: number,
      cancellationClient = client) {
      // Hold after positive work from an incomplete advance of the operation itself.
      const document = JSON.parse(sample.text);
      document.id += '-cancel-operation';
      const text = JSON.stringify(document);
      const options = {format: 'json' as const, submissionRef: cancellationClient.newSubmission({
        nonce: `${document.id}-${mode}`,
      })};
      cancellationTask = task;
      cancellationBarrier = Promise.withResolvers();
      releaseCancellation = Promise.withResolvers();
      const starts = () => physicalSteps.filter(name => name === 'physical_start_reserved').length;
      const completed = () => physicalSteps.filter(name => name === 'computed').length;
      const startsBefore = starts();
      const completedBefore = completed();
      const gate = Symbol.for(combinedCancellationGate);
      if (combinedCancellation) Reflect.set(globalThis, gate, (advancedTask: number) => {
        if (advancedTask !== task) return undefined;
        cancellationBarrier!.resolve(advancedTask);
        return releaseCancellation!.promise;
      });
      let cancelled: Run;
      try {
        cancelled = await cancellationClient.startSource(text, options);
        const observedTask = await Promise.race([
          cancellationBarrier.promise,
          cancelled.wait({signal: AbortSignal.timeout(15_000)}).then(state => {
            throw new Error(`Graph operation settled before its cancellation barrier: ${JSON.stringify(state)}`);
          }),
        ]);
        assert.equal(observedTask, task);
        assert.equal(starts(), startsBefore + 1);
        await cancelled.cancel();
        const pending = await cancelled.status();
        assert.equal(pending.control!.cancellation_requested, true);
        assert.notEqual(pending.control!.physical_stop, 'confirmed');
        assert.notEqual(pending.status, 'cancelled');
        assert.equal(completed(), completedBefore);
        assert.equal(snapshots.has(cancelled.ref.runDefinitionCid), false);
      } finally {
        if (combinedCancellation) Reflect.deleteProperty(globalThis, gate);
        cancellationTask = undefined;
        releaseCancellation.resolve();
      }
      const stopped = await cancelled.wait({signal: AbortSignal.timeout(15_000)});
      assert.equal(stopped.status, 'cancelled', JSON.stringify(stopped));
      assert.equal(stopped.control!.physical_stop, 'confirmed');
      for (const name of Object.keys(sample.results)) {
        assert.equal(stopped.result_availability[name]?.state, 'unavailable', `missing availability for ${name}`);
        await assert.rejects(cancelled.result(name).all());
      }
      const advanced = physicalSteps.filter(name => name === 'local_compute_advanced').length;
      const repeated = await cancellationClient.startSource(text, options);
      assert.deepEqual(repeated.ref, cancelled.ref);
      assert.equal((await repeated.status()).status, 'cancelled');
      assert.equal(starts(), startsBefore + 1);
      assert.equal(completed(), completedBefore);
      assert.equal(physicalSteps.filter(name => name === 'local_compute_advanced').length, advanced);
      assert.deepEqual(await readdir(`${directory}/carrier-snapshots`), []);
      return {ref: cancelled.ref, status: stopped};
    }
    if (['graph-reach', 'graph-shortest', 'graph-mean'].includes(profile)) {
      const samples = profile === 'graph-reach' ? graphReachSourceSuccesses
        : profile === 'graph-shortest' ? graphShortestSourceSuccesses
          : graphMeanSourcePartition(partition);
      for (const sample of samples as readonly GraphSample[]) {
        const submissionRef = client.newSubmission({nonce: `${sample.name}-${mode}`});
        let run;
        try {
          run = await client.startSource(sample.text, {format: sample.format, submissionRef});
        } catch (error) {
          let checked: CheckObservation;
          try {
            checked = await (client.check as (input: unknown, options: object) => Promise<CheckObservation>)(sample.format === 'json' ? JSON.parse(sample.text) : sample.text,
              {kind: sample.format === 'json' ? 'program' : 'text', scope: 'bound_input',
                ...(sample.format === 'json' ? {} : {format: sample.format}), parameters: null,
                signal: AbortSignal.timeout(5_000)});
          } catch (checkError) { checked = {kind: 'unavailable', code: (checkError as NodeJS.ErrnoException).code}; }
          t.diagnostic(`${sample.name} rejected: ${JSON.stringify({
            problem: (getSubmissionOutcome(error) as RejectedSubmission | undefined)?.problem, kind: checked.kind,
            diagnostics: checked.report?.diagnostics, code: checked.code,
          })}`);
          throw error;
        }
        const state = await run.wait();
        assert.equal(state.status, 'succeeded', JSON.stringify(state));
        // Result publication is durable before the physical completion hook.
        // Observe that exact hook before asserting its Store receipts/counts;
        // an absent observation must never become an empty successful receipt.
        await waitForCompletedSnapshots(run);
        const physicalCount = () => physicalSteps.filter(name =>
          name === 'physical_start_reserved' || name === 'computed').length;
        const completedCount = physicalCount();
        const attached = await client.attach(run.ref);
        for (const [name, expected] of Object.entries(sample.results)) {
          assert.deepEqual(await run.result(name).all(), expected.rows, sample.name);
          assert.deepEqual((await run.result(name).describe()).columns, expected.columns, sample.name);
          assert.deepEqual(await attached.result(name).all(), expected.rows, sample.name);
        }
        const repeated = await client.startSource(sample.text, {format: sample.format, submissionRef});
        assert.deepEqual(repeated.ref, run.ref);
        assert.equal(physicalCount(), completedCount, 'Result reads and same intent must not repeat Compute');
        const retained = relationSnapshots.get(run.ref.runDefinitionCid) ?? [];
        if (Object.values(sample.results).some(result => result.rows.length > 0)) {
          assert.ok(retained.length > 0, `${sample.name}: Graph query must traverse the retained Relation Store`);
        }
        for (const receipt of retained) {
          assert.equal(receipt.restored, true);
          assert.equal(receipt.sourceReleased, true);
          assert.equal(receipt.temporaryBodyReclaimed, true);
        }
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`), []);
        t.diagnostic(`Completed authored Graph fixture: ${sample.name}`);
      }
      // Observe the operation itself, not its small constructor or zero-hop
      // control, which may finish without yielding. These authored controls
      // retain their independent success expectations above.
      if (profile !== 'graph-mean' || partition === 'asymmetric') {
        const cancellationSample = profile === 'graph-reach'
          ? graphReachSourceSuccesses.find(sample => sample.name === 'graph-reach-json-connected-out')
          : profile === 'graph-shortest'
            ? graphShortestSourceSuccesses.find(sample => sample.name === 'graph-shortest-json-weighted-parallel-edges')
            : graphMeanSourceOracles[0];
        assert.ok(cancellationSample, 'the operation-specific cancellation control must exist');
        await assertOperationCancellation(cancellationSample, 3);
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
        const run = await client.startSource(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        assert.deepEqual(snapshots.get(run.ref.runDefinitionCid),
          ([[3,presenceSnapshot],[5,rightSnapshot!],[6,expectedSnapshot!]] as const).map(([task,bytes])=>({
            task,cid:'sha256:'+createHash('sha256').update(bytes).digest('hex'),
            bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
            sourceReleased:true,restored:true,temporaryBodyReclaimed:true,
          })));
        const bytes = canonicalText(graphIdentityRowWire(expectedRows!));
        const rowsStore = relationSnapshots.get(run.ref.runDefinitionCid)!.find(entry=>entry.task === 7);
        assert.deepEqual(rowsStore,{
          task:7,cid:cid(graphIdentityRowWire(expectedRows!)),bytes:Buffer.byteLength(bytes),
          verifiedReadBytes:Buffer.byteLength(bytes),rows:expectedRows!.length,
          sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true,
        },`subtraction retained ${kind}/${projection}`);
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      for (const kind of ['shared-payload-conflict','shared-null-numeric-rejected','endpoint-conflict-before-induced-closure'] as const) {
        const {document} = subtractionScenario(presenceFixture,kind);
        const run = await client.startSource(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'failed',JSON.stringify(state));
        assert.equal(state.control!.physical_stop,'confirmed');
        await assert.rejects(run.result('answer').all());
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      for (const invalid of [{with:['right']},{with:'right',extra:true}] as const) {
        const {document} = subtractionScenario(presenceFixture,'empty-right');
        document.stages[0].steps[6].subtract_graphs = invalid;
        const requestId = `subtraction-invalid-${mode}-${cid(invalid)}`;
        const submissionRef = client.newSubmission({nonce: requestId});
        const before = physicalSteps.length;
        await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
        assert.deepEqual(physicalSteps.slice(before),[]);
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
        const run = await client.startSource(canonicalText(document),{format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        // Preserve the independently specified canonical Graph row order on
        // both initial read and reattach; sorting actual results hides damage.
        // The original computed hook follows publication; include it before
        // freezing the no-recomputation counters for subsequent Saved reads.
        await waitForCompletedSnapshots(run);
        const startsBeforeRead = physicalSteps.filter(step => step === 'physical_start_reserved').length;
        const computesBeforeRead = physicalSteps.filter(step => step === 'computed').length;
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.equal(physicalSteps.filter(step => step === 'physical_start_reserved').length,startsBeforeRead);
        assert.equal(physicalSteps.filter(step => step === 'computed').length,computesBeforeRead);
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        assert.deepEqual(snapshots.get(run.ref.runDefinitionCid),graphSnapshots.map(([task,bytes])=>({
          task,cid:'sha256:'+createHash('sha256').update(bytes).digest('hex'),
          bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
          sourceReleased:true,restored:true,temporaryBodyReclaimed:true,
        })));
        const observed = relationSnapshots.get(run.ref.runDefinitionCid);
        for (const [task,rows] of expectedStores) {
          const bytes = canonicalText(graphIdentityRowWire(rows));
          assert.deepEqual(observed!.find(entry=>entry.task === task),{
            task,cid:cid(graphIdentityRowWire(rows)),bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),rows:rows.length,
            sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true,
          },`union retained task ${task}`);
        }
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      const conflict = unionEndpointConflictScenario(presenceFixture);
      graftDocument(conflict.document);
      const rejected = await client.startSource(canonicalText(conflict.document),{
        format:'json',submissionRef:client.newSubmission({nonce:`${conflict.document.id}-${mode}`}),
      });
      const failure = await rejected.wait();
      assert.equal(failure.status,'failed',JSON.stringify(failure));
      assert.equal(failure.control!.physical_stop,'confirmed');
      await assert.rejects(rejected.result('answer').all());
      await assert.rejects((await client.attach(rejected.ref)).result('answer').all());
      assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      const {document} = unionGraphScenario(presenceFixture,'node_rows');
      graftDocument(document);
      (document.stages[0].steps[6][graft ? 'graft_graph' : 'union_graphs'] as {extra?: boolean}).extra = true;
      const before = physicalSteps.length;
      const requestId = `union-extra-field-${mode}`;
      const submissionRef = client.newSubmission({nonce: requestId});
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(physicalSteps.slice(before),[]);
      if (graft) await assertOperationCancellation(graphGraftSourceSuccesses[0], 3);
      return;
    }
    if (profile === 'delta-diff') {
      for (const projection of ['node_rows','edge_rows'] as const) for (const unchanged of [false,true] as const) {
        const {document,delta,target,retained,expected,fields} =
          deltaDiffScenario(presenceFixture,projection,{unchanged});
        const run = await client.startSource(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        assert.deepEqual(snapshots.get(run.ref.runDefinitionCid),
          ([[3,presenceSnapshot],[5,target],[7,target]] as const).map(([task,bytes])=>({
            task,cid:'sha256:'+createHash('sha256').update(bytes).digest('hex'),
            bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
            sourceReleased:true,restored:true,temporaryBodyReclaimed:true,
          })));
        const observed = relationSnapshots.get(run.ref.runDefinitionCid);
        // The generated Delta itself crosses the real Relation Store; final
        // Graph equivalence alone cannot prove its exact actions or custody.
        // Its JSON column wraps the complete independent Delta body once.
        for (const [task,rows] of [[6,[{delta:{$json:delta}}]],[8,graphIdentityRowWire(retained)]] as const) {
          const bytes = canonicalText(rows);
          assert.deepEqual(observed!.find(entry=>entry.task === task),{
            task,cid:cid(rows),bytes:Buffer.byteLength(bytes),
            verifiedReadBytes:Buffer.byteLength(bytes),rows:rows.length,
            sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true,
          },`Graph diff retained task ${task}`);
        }
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      const {document} = deltaDiffScenario(presenceFixture,'node_rows');
      (document.stages[0].steps[6].graph_diff as {extra?: boolean}).extra = true;
      const requestId = `delta-diff-extra-field-${mode}`;
      const submissionRef = client.newSubmission({nonce: requestId});
      const before = physicalSteps.length;
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(physicalSteps.slice(before),[]);
      return;
    }
    if (profile === 'delta-relation-composition') {
      for (const [operation,emptyTarget] of [
        ['keyed-distinct',false],['whole-distinct',false],['group',false],['edge-group',false],
        ['group',true],['edge-group',true],
      ] as const) {
        const {document,target,retained,derived,output,expected,fields,columns} =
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
        const run = await client.startSource(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        const observedColumns = (await run.result('answer').describe()).columns;
        assert.deepEqual(observedColumns.map(column=>column.name),fields);
        if (columns) assert.deepEqual(observedColumns,columns);
        else assert.deepEqual(observedColumns[1],{name:'bucket',contract:number});
        assert.deepEqual(snapshots.get(run.ref.runDefinitionCid),
          ([[3,presenceSnapshot],[5,target]] as const).map(([task,bytes])=>({
            task,cid:'sha256:'+createHash('sha256').update(bytes).digest('hex'),
            bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
            sourceReleased:true,restored:true,temporaryBodyReclaimed:true,
          })));
        // Do not infer intermediate optional cells from a dense final Result.
        // The real Store revokes each saved output before verified reload.
        const observed = relationSnapshots.get(run.ref.runDefinitionCid);
        const expectedStores: [number, readonly GraphRow[]][] = operation === 'edge-group' ? [[6,retained!]]
          : [[6,retained!],[7,derived!],[8,output!]];
        for (const [task,rows] of expectedStores) {
          const bytes = canonicalText(graphIdentityRowWire(rows));
          assert.deepEqual(observed!.find(entry=>entry.task === task),{
            task,cid:cid(graphIdentityRowWire(rows)),bytes:Buffer.byteLength(bytes),
            verifiedReadBytes:Buffer.byteLength(bytes),rows:rows!.length,
            sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true,
          },`${operation} retained task ${task}`);
        }
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      const {document} = deltaRelationCompositionScenario(presenceFixture,'group');
      (document.stages[0].steps[8].group as {aggregates: {m: {expr: string}}}).aggregates.m.expr = 'if(false, p, bucket)';
      const requestId = `delta-conditional-group-${mode}`;
      const submissionRef = client.newSubmission({nonce: requestId});
      const before = physicalSteps.length;
      await assertRejectedSubmission(client, canonicalText(document), submissionRef, 'ClientProgramInvalidInput');
      assert.deepEqual(physicalSteps.slice(before),[]);
      return;
    }
    if (profile === 'delta-application') {
      for (const projection of ['node_rows','edge_rows'] as const) {
        const {document,target,retained,expected,fields} = deltaApplicationScenario(projection);
        const run = await client.startSource(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'succeeded',JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual(await (await client.attach(run.ref)).result('answer').all(),graphIdentityRowWire(expected!));
        assert.deepEqual((await run.result('answer').describe()).columns.map(column=>column.name),fields);
        assert.deepEqual(snapshots.get(run.ref.runDefinitionCid),
          ([[3,presenceSnapshot],[5,target]] as const).map(([task,bytes])=>({
            task,cid:'sha256:'+createHash('sha256').update(bytes).digest('hex'),
            bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
            sourceReleased:true,restored:true,temporaryBodyReclaimed:true,
          })));
        // Observe the full sparse rows before projection, through the real
        // Relation Store. Missing, NULL and value must not be reconstructed
        // from the final result, nor from a Graph-only snapshot roundtrip.
        const observed = relationSnapshots.get(run.ref.runDefinitionCid);
        // Sparse node filtering retains a separate selected-operation output.
        // The dense edge suffix stays fused; its bridge output is still saved
        // and revoked before that suffix, without inventing another checkpoint.
        for (const task of projection === 'node_rows' ? [6,7] : [6]) {
          const bytes = canonicalText(graphIdentityRowWire(retained));
          assert.deepEqual(observed!.find(entry=>entry.task === task),{
            task,cid:cid(graphIdentityRowWire(retained)),bytes:Buffer.byteLength(bytes),
            verifiedReadBytes:Buffer.byteLength(bytes),rows:retained.length,
            sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true,
          });
        }
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      for (const failure of ['malformed','wrong-base','wrong-target'] as const) {
        const {document} = deltaApplicationScenario('node_rows',failure);
        const run = await client.startSource(canonicalText(document),
          {format:'json',submissionRef:client.newSubmission({nonce:`${document.id}-${mode}`})});
        const state = await run.wait();
        assert.equal(state.status,'failed',JSON.stringify(state));
        assert.equal(state.control!.physical_stop,'confirmed');
        await assert.rejects(run.result('answer').all());
        assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
      }
      return;
    }
    if (profile === 'relation-subgraph') {
      for (const scenario of graphRelationSubgraphCases) {
        await checkRelationSubgraph(client, mode, scenario, async (run, carriers, relations) => {
          assert.deepEqual(snapshots.get(run.ref.runDefinitionCid),carriers.map(([task,bytes])=>({
            task,cid:cid(JSON.parse(bytes)),bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
            sourceReleased:true,restored:true,temporaryBodyReclaimed:true,
          })));
          assert.deepEqual(relationSnapshots.get(run.ref.runDefinitionCid),relations.map(([task,rows])=>{
            const bytes=canonicalText(rows);
            return {task,cid:cid(rows),bytes:Buffer.byteLength(bytes),verifiedReadBytes:Buffer.byteLength(bytes),
              rows:rows.length,sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true};
          }));
          assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
        });
      }
      return;
    }
    if (isGraphPresenceAggregationProfile(profile)) {
      for (const empty of [false,true] as const) {
        await checkPresenceAggregation(client, mode, profile, empty, async (run, expected) => {
          assert.deepEqual(relationSnapshots.get(run.ref.runDefinitionCid), expected.map((rows,index) => {
            const bytes = canonicalText(rows);
            return {task:4+index,cid:cid(rows),bytes:Buffer.byteLength(bytes),
              verifiedReadBytes:Buffer.byteLength(bytes),rows:rows.length,
              sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true};
          }));
          await assert.deepEqual(await readdir(`${directory}/carrier-snapshots`),[]);
        }, () => physicalSteps.length);
      }
      return;
    }
    if (profile === 'presence-filter' || profile === 'presence-selection') {
      for (const empty of [false,true] as const) {
        await checkPresenceFilter(client, mode, empty, profile, async (run, expectedSnapshots) => {
          // Save each sparse intermediate through the real Relation Store,
          // revoke source cell access, and reload before the next operation.
          assert.deepEqual(relationSnapshots.get(run.ref.runDefinitionCid),
            expectedSnapshots.map((rows,index) => {
              const bytes = canonicalText(rows);
              return {task:4+index,cid:cid(rows),bytes:Buffer.byteLength(bytes),
                verifiedReadBytes:Buffer.byteLength(bytes),rows:rows.length,
                sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true};
            }));
        });
      }
      return;
    }
    if (profile === 'graph') {
      await checkKeyedGraph(client, mode, t, {starts: physicalSteps, snapshotCount: () => snapshots.size}, assertSnapshot);
      return;
    }
    if (profile === 'graph-projections') {
      await checkGraphProjections(client, mode, {
        starts: physicalSteps,
        snapshotCount: () => snapshots.size + relationSnapshots.size,
        async checkSnapshots(run, rows) {
          await assertSnapshot(run, 3, presenceSnapshotCid, presenceSnapshot);
          const bytes = Buffer.byteLength(canonicalText(rows));
          assert.deepEqual(relationSnapshots.get(run.ref.runDefinitionCid), [
            {task:4,cid:cid(rows),bytes,verifiedReadBytes:bytes,rows:rows.length,
              sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true},
          ]);
        },
      });
      return;
    }
    if (isGraphRowSelectionProfile(profile)) {
      await checkGraphRowSelection(client, mode, profile, {
        starts: physicalSteps,
        snapshotCount: () => snapshots.size + relationSnapshots.size,
        async checkSnapshots(run, graph, rows) {
          const bytes = Buffer.byteLength(canonicalText(rows));
          const graphCid = 'sha256:' + createHash('sha256').update(graph).digest('hex');
          await assertSnapshot(run, 3, graphCid, graph);
          assert.deepEqual(relationSnapshots.get(run.ref.runDefinitionCid), [
            {task:4,cid:cid(rows),bytes,verifiedReadBytes:bytes,rows:rows.length,
              sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true},
          ]);
        },
      });
      return;
    }
    for (const [index, scenario] of traversalCases(profile)) {
      await checkGraphTraversal(client, mode, index, scenario, async (traversed, expected) => {
        await assertSnapshot(traversed,2,cid(JSON.parse(traversalSnapshot)),traversalSnapshot);
        const stream = canonicalText(expected);
        assert.deepEqual(relationSnapshots.get(traversed.ref.runDefinitionCid),[
          {task:scenario.relation_start ? 4 : 3,cid:cid(expected),bytes:Buffer.byteLength(stream),verifiedReadBytes:Buffer.byteLength(stream),
            rows:expected.length,sourceReleased:true,sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true},
        ]);
      });
    }
  });
}
