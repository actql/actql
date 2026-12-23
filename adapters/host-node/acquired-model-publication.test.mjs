import test from 'node:test';
import assert from 'node:assert/strict';
import {createEffectPreparationControls} from '../host-common/runtime-effect-preparation-control.mjs';
const limits={maxWireBytes:16384,maxNodes:1024,maxDepth:20};

test('Whole Source Unit runtime facade forwards the original typed tuple and registers only the issued dependency',()=>{
  const plan={},prepared={},request={},captured={},identity={},capacity={},input={},observation={},retention={};
  const rawObservation={},rawRetention={},issued={},projected={},tokens=new WeakMap(),calls=[];
  const moon={clientProgramIssueInstalledWholeEffectSourceUnit(...args){
    calls.push(args);
    return {$tag:1,_0:issued};
  }};
  const {issueCheckedWholeEffectSourceUnit: invoke}=createEffectPreparationControls(moon, {
    issuanceLimits(actual,label){
      assert.strictEqual(actual,limits);
      assert.equal(label,'Whole Effect Source Unit');
      return actual;
    },
    evidenceToken(actual){assert.strictEqual(actual,observation);return rawObservation;},
    token(actual){assert.strictEqual(actual,retention);return rawRetention;},
    inspectAcquiredEffectEvidence(actual,original,bounds,deferCatalogs){
      assert.strictEqual(actual,issued);
      assert.strictEqual(original,retention);
      assert.strictEqual(bounds,limits);
      assert.equal(deferCatalogs,false);
      return projected;
    },
    localEffectDependencyTokens:tokens,
  });
  assert.strictEqual(invoke(plan,prepared,request,2,captured,identity,capacity,input,observation,'authority',retention,limits),projected);
  assert.deepEqual(calls,[[plan,prepared,request,2,captured,identity,capacity,input,rawObservation,'authority',rawRetention,16384,1024,20]]);
  assert.deepEqual(tokens.get(projected),{kind:'acquired',issued});
  assert.throws(()=>invoke(plan,prepared,request,-1,captured,identity,capacity,input,observation,'authority',retention,limits),/Invalid acquired Effect Source slot/);
  assert.equal(calls.length,1);
});
