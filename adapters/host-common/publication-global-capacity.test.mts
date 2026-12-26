import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runtimeCore} from './runtime-core.mjs';
import {finishResolvedCommit} from './run-publication.mjs';
import type {createPublicationContractControls} from './runtime-publication-contract-control.mjs';
import type {publicationProgressControl} from './publication-progress-control.mjs';
import type {PublicationFrontierBounds} from './publication-capacity.mjs';

type ContractControls = ReturnType<typeof createPublicationContractControls>['contractControls'];
type Original = ReturnType<ContractControls['issueResultManifest']>;
type Limits = Parameters<ContractControls['issueResultManifest']>[4];
type FrontierState = Exclude<keyof PublicationFrontierBounds['current'], 'terminal'>;
type GoldenBody = {
  committed_at: string; public_index_entry_cid: string; publication_record_cid: string;
  publication_attempt_cid: string; fence_cid: string; observed_at: string; result_manifest: unknown;
  sequence: number; state: FrontierState | 'succeeded';
};
type GoldenSource = {contracts: {name: string; wire: string}[]};

const moon = await import(new URL(
  '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js', import.meta.url,
).href);
const control = runtimeCore(moon).publicationControl as ContractControls & {
  admit(name: string, wire: string, limits: Limits): Original;
} & ReturnType<typeof publicationProgressControl>;
const limits={maxWireBytes:1000000,maxNodes:100000,maxDepth:100};
const fixture=JSON.parse(readFileSync(new URL('./fixtures/publication-global-golden.json',import.meta.url),'utf8')) as GoldenSource;
const all=fixture.contracts.map(c=>({...c,body:JSON.parse(c.wire) as GoldenBody,original:control.admit(c.name,c.wire,limits)}));
const one=(name: string)=>all.find(c=>c.name===name)!;
const chain={runDefinition:one('run_definition').original,invocation:one('run_invocation').original,
 manifest:control.admit('result_manifest',JSON.stringify(one('run_receipt').body.result_manifest),limits),
 receipt:one('run_receipt').original,capturedRun:one('captured_run').original,
 durableBindings:all.filter(c=>c.name==='durable_result_binding').map(c=>c.original),
 request:one('publication_request').original,attempt:one('publication_attempt').original};
test('shared index emitter retains original canonical wire and CID, exact/one-short',()=>{
 const golden=one('public_index_entry');
 const actual=control.issuePublicIndexEntry(chain,golden.body.committed_at,limits);
 assert.equal(actual.wire,golden.wire);assert.equal(actual.identity,golden.body.public_index_entry_cid);
 const exact=Buffer.byteLength(actual.wire);
 assert.equal(control.issuePublicIndexEntry(chain,golden.body.committed_at,{...limits,maxWireBytes:exact}).wire,golden.wire);
 assert.throws(()=>control.issuePublicIndexEntry(chain,golden.body.committed_at,{...limits,maxWireBytes:exact-1}));
});
test('shared progress emitter retains each prior canonical wire and CID, exact/one-short',()=>{
 const records=all.filter(c=>c.name==='publication_record').sort((a,b)=>a.body.sequence-b.body.sequence);
 let previous: Original | undefined;
 for(const golden of records){
  const update={state:golden.body.state,observedAt:golden.body.observed_at,
   publicIndexEntry:golden.body.public_index_entry_cid?one('public_index_entry').original:undefined,
   cleanupOwnerCids:[],uncommittedConfirmed:false};
  const actual=control.issuePublicationRecord(chain.attempt,previous,update,limits);
  assert.equal(actual.wire,golden.wire);assert.equal(actual.identity,golden.body.publication_record_cid);
  const exact=Buffer.byteLength(actual.wire);
  assert.equal(control.issuePublicationRecord(chain.attempt,previous,update,{...limits,maxWireBytes:exact}).wire,golden.wire);
  assert.throws(()=>control.issuePublicationRecord(chain.attempt,previous,update,{...limits,maxWireBytes:exact-1}));
  previous=actual;
 }
});
test('resolved foreign winner missing terminal adds its success and unknown loser cancellation',async()=>{
 const loser=control.issuePublicationAttempt(chain.request,chain.runDefinition,{attemptId:'frontier-loser',fenceCid:one('publication_attempt').body.fence_cid,externalIdempotencyKey:'frontier-loser',startedAt:'2026-10-24T03:49:58.644Z'},limits);
 const history=new Map<string, Original | undefined>(),written: Original[]=[];
 const emit=(attempt: Original,previous: Original | undefined,state: string,index?: Original)=>control.issuePublicationRecord(attempt,previous,
  {state,observedAt:'2026-10-24T03:49:58.781Z',publicIndexEntry:index,
   cleanupOwnerCids:[],uncommittedConfirmed:false},limits);
 let previous: Original | undefined;
 for(const state of ['preparing','committing','publication_unknown']){
  previous=emit(loser,previous,state);written.push(previous);
 }
 history.set(loser.identity,previous);
 const winnerCommitting=all.find(c=>c.name==='publication_record'&&c.body.state==='committing')!.original;
 history.set(chain.attempt.identity,winnerCommitting);
 const store: Parameters<typeof finishResolvedCommit>[0]={
  async latestRecordContract(cid){return history.get(cid);},
  async readPublicationContract(cid,kind){assert.equal(cid,chain.attempt.identity);assert.equal(kind,'publication_attempt');return chain.attempt;},
  async appendRecord(wire){const record=control.admit('publication_record',wire,limits);written.push(record);history.set(JSON.parse(wire).publication_attempt_cid,record);},
  async retireUncommittedPublication(cid){assert.equal(cid,'loser-candidate');return {cleanup:undefined};},
 };
 await finishResolvedCommit(store,control,loser,{identity:'loser-candidate'},one('public_index_entry').original,
  ()=>'2026-10-24T03:49:58.781Z',limits);
 assert.equal(written.length,5);
 assert.deepEqual(written.slice(3).map(c=>JSON.parse(c.wire).state),['succeeded','cancelled']);
 assert.equal(JSON.parse(written[3].wire).publication_attempt_cid,chain.attempt.identity);
 assert.equal(JSON.parse(written[4].wire).publication_attempt_cid,loser.identity);
});

test('shared Manifest contains the full canonical artifacts',()=>{
 const golden=JSON.stringify(one('run_receipt').body.result_manifest);
 const actual=control.issueResultManifest(chain.runDefinition,chain.invocation,
  [one('result_definition').original],[one('result_artifact').original],limits);
 assert.equal(actual.wire,golden);
});

test('capacity checks reject foreign originals before measurement',()=>{
 assert.throws(()=>control.ordinaryPublicationFrontierByteBounds({...chain.request},1,limits),/Foreign/);
 assert.throws(()=>control.ordinaryPublicationReceiptByteBound({admission:{},receiptEvidence:{}} as Parameters<ContractControls['ordinaryPublicationReceiptByteBound']>[0],chain.request,limits),/Foreign Run publication admission/);
});
