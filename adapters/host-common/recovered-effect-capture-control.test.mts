// Exact private adapter membership/projection ports. Core admission/funding is
// explicit here; actual Core and Store cases are selected separately.
import test from 'node:test';
import assert from 'node:assert/strict';
import {runtimeCore} from './runtime-core.mjs';
const ok=<Value,>(value: Value)=>({$tag:1,_0:value});
const cid=(i: number)=>'sha256:'+i.toString(16).padStart(64,'0');
type RawContract = Readonly<{name: string; identity: string; wire: string}>;
function fixture({admissionFailure}: {admissionFailure?: unknown}={}){
  const parent={},input={},request={},prepared={},calls: string[]=[];
  const limits={maxWireBytes:1048576,maxNodes:65536,maxDepth:64};
  const original={name:'captured_run',wire:'opaque original wire',identity:cid(1)};
  const payloads=Array.from({length:4097},(_,i)=>cid(i+10));
  const capturePorts={
    strategyRemoteManagedOutputEvidenceKind:()=> 'fixture metadata',
    strategyPublicationAdmit:(name: string,wire: string)=>ok({name,wire,identity:cid(2)}),
    strategyPublicationContractName:(v: RawContract)=>v.name,
    strategyPublicationContractIdentityField:()=> 'cid',
    strategyPublicationContractIdentity:(v: RawContract)=>v.identity,
    strategyPublicationContractJson:(v: RawContract)=>v.wire,
    strategyRunEvidenceAdmit:(name: string,wire: string)=>ok({name,wire,identity:cid(3)}),
    strategyRunEvidenceName:(v: RawContract)=>v.name,
    strategyRunEvidenceIdentity:(v: RawContract)=>v.identity,
    strategyRunEvidenceJson:(v: RawContract)=>v.wire,
    strategyAdmitEffectComputationPreview:()=>ok({originalPreview:true}),
    clientProgramAdmitRequestEffectCapturedRun(p: unknown,i: unknown,r: unknown,d: RawContract,wire: string){
      assert.equal(p,parent);assert.equal(i,input);assert.equal(r,request);assert.equal(d.name,'run_definition');
      assert.equal(wire,original.wire);calls.push('admit');if(admissionFailure!==undefined)throw admissionFailure;return ok(prepared);
    },
    clientProgramRecoveredEffectCapturedRunContract(p: unknown){assert.equal(p,prepared);return original;},
    clientProgramRecoveredEffectCapturedRunLimits(p: unknown){assert.equal(p,prepared);return {_0:2000000,_1:100000,_2:64};},
    clientProgramRecoveredEffectCapturedRunPayloads(p: unknown){assert.equal(p,prepared);calls.push('payloads');return payloads;},
  };
  const control=runtimeCore(capturePorts).publicationControl;
  const definition=control.admit('run_definition','{}',limits);
  return {control,payloads,calls,limits,
    admit(){return control.admitRecoveredEffectCapturedRun(parent,input,request,definition,original.wire,limits);}};
}

test('4097 recovered payload projections use exact prepared DATA without reparsing wire',()=>{
  const f=fixture(),captured=f.admit();
  assert.equal(f.admit(),captured);
  const bindings=f.payloads.map((artifact_cid,i)=>({artifact_cid,physical_cid:cid(i+5000),byte_count:1}));
  assert.equal(f.control.capturedEffectDependencyPayloadBindings(captured,bindings).length,4097);
  assert.throws(()=>f.control.capturedEffectDependencyPayloadBindings(captured,bindings.slice(1)),/IncompleteEffectDependencyPayloadBindings/);
  assert.throws(()=>f.control.capturedEffectDependencyPayloadBindings(captured,[bindings[0],...bindings]),/InvalidEffectDependencyPayloadBindings/);
  f.control.retireRecoveredEffectCapturedRun(captured);
  assert.throws(()=>f.control.retireRecoveredEffectCapturedRun(captured),/Foreign recovered Effect captured Run/);
});

test('original cold admission refusal has no legacy parse fallback or prepared projection',()=>{
  const primary=new Error('same original Read capacity/current refused'),f=fixture({admissionFailure:primary});
  assert.throws(()=>f.admit(),e=>e===primary);assert.deepEqual(f.calls,['admit']);
});
