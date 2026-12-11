import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {installClientRunPlan} from './client-run-plan.mjs';
import {ref, cid} from '../../scripts/fixtures/interactive-run-control-vectors.mjs';
import {definition, planOriginal, request as originalRequest} from './fixtures/original-plan-journal.mjs';
const request = () => ({connection:{mode:'local' as const,owner:'local' as const,consentRefs:[],runners:[]},
  principalId:'original-caller',ref:structuredClone(ref),maxWireBytes:65536,maxNodes:4096,maxDepth:64});
const control = runtimeCore(moon as unknown as Parameters<typeof runtimeCore>[0]).publicationControl;
function fixture(changes: Partial<Parameters<typeof installClientRunPlan>[0]> = {}) {
  let allowed=true, reads=0;
  const original = {runDefinition:control.admit('run_definition',definition.wire,request()),
    programDefinitionCid:originalRequest.programDefinitionCid,
    runAdmissionEvidence:{} as {logicalPlanOriginal?: typeof planOriginal}};
  original.runAdmissionEvidence.logicalPlanOriginal = planOriginal;
  const service=installClientRunPlan({authorize:()=> allowed,lookupOriginal:()=> {reads++;return original;},control,...changes});
  return {service,original,setAllowed(value: boolean){allowed=value;},reads:()=> reads};
}
test('original plan service reads saved bytes and retains Run identity without control changes',async()=>{
  const f=fixture(),value=await f.service(request());assert.deepEqual(value.run_ref,ref);
  assert.deepEqual(value.plan_view,JSON.parse(planOriginal.planViewWire));assert.equal(f.reads(),2);
  assert.equal(Object.hasOwn(value,'revision'),false);
});
test('current access is rechecked after reading and old missing map remains unavailable',async()=>{
  const f=fixture();f.setAllowed(false);
  await assert.rejects(f.service(request()),{code:'RunObservationAccessDenied'});assert.equal(f.reads(),0);
  f.setAllowed(true);delete f.original.runAdmissionEvidence.logicalPlanOriginal;
  await assert.rejects(f.service(request()),{code:'ClientOperationUnavailable'});assert.equal(f.reads(),1);
  let authorityCalls=0;
  const revoked=fixture({authorize:()=> ++authorityCalls===1});
  await assert.rejects(revoked.service(request()),{code:'RunObservationAccessDenied'});assert.equal(revoked.reads(),1);
});
test('current callback cannot substitute original bytes or mutate the captured requested ref',async()=>{
  const given=request();let calls=0;
  const f=fixture({authorize:()=>{calls++;given.ref.runDefinitionCid=cid('0');return true;}});
  assert.deepEqual((await f.service(given)).run_ref,ref);assert.equal(calls,2);
  let snapshots=0;
  const changed=fixture({lookupOriginal:()=> ({...f.original,
    runAdmissionEvidence:{logicalPlanOriginal:++snapshots===1?planOriginal:{...planOriginal,planViewWire:'changed'}}})});
  await assert.rejects(changed.service(request()),{code:'InvalidClientHostRunPlanView'});
});
test('aborted reads and invalid limits do not read or dispatch',async()=>{
  const f=fixture();await assert.rejects(f.service({...request(),signal:AbortSignal.abort()}));
  await assert.rejects(f.service({...request(),maxNodes:0}),TypeError);assert.equal(f.reads(),0);
});
