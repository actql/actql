import assert from 'node:assert/strict';
import test from 'node:test';
import {contentGenerationControl} from '../host-common/runtime-core.mjs';
import type {contentGenerationControl as createContentControl} from '../host-common/content-generation-control.mjs';

type PrefixMoon = Pick<Parameters<typeof createContentControl>[0], 'clientProgramEffectInputExportLimits' |
  'clientProgramPreparedInstalledKeyedPrefixRequirements' | 'clientProgramInstalledManagedKeyedSerializationPrefixStart' |
  'clientProgramInstalledManagedKeyedSerializationPrefixCleanup' | 'clientProgramSerializationPrefixCancel'>;

test('keyed prefix facade preserves the original native receiver, Result, capacity and pending cleanup',()=>{
  const run={},program={},selected={},source={},lookup={},prefix={},calls: string[]=[];
  const original=new Error('original native keyed prefix');let fail=false,pending=true,requirements=[0n,1n,0n,0n,7n,9n];
  const moon: PrefixMoon={clientProgramEffectInputExportLimits:()=>({}),
    clientProgramPreparedInstalledKeyedPrefixRequirements(s){assert.equal(this,moon);assert.equal(s,selected);
      return{$tag:1,_0:requirements};},
    clientProgramInstalledManagedKeyedSerializationPrefixStart(...args){assert.equal(this,moon);
      assert.deepEqual(args,[run,program,selected,source,lookup]);calls.push('start');if(fail)throw original;
      return{$tag:1,_0:prefix};},
    clientProgramInstalledManagedKeyedSerializationPrefixCleanup(r,s){assert.equal(this,moon);
      assert.deepEqual([r,s],[run,selected]);calls.push('cleanup');return{$tag:1,_0:!pending};},
    clientProgramSerializationPrefixCancel(p){assert.equal(p,prefix);return true;},
  };
  const control=(contentGenerationControl as typeof createContentControl)(
    moon as Parameters<typeof createContentControl>[0], {} as Parameters<typeof createContentControl>[1]);
  assert.deepEqual(control.requestKeyedPrefixCapacity(selected),{retainedBytes:7n,executionBytes:9n});
  assert.equal(control.startRequestKeyedPrefix(run,program,selected,source,lookup),prefix);
  assert.equal(control.prefixCancel(prefix),true);
  assert.equal(control.cleanupRequestKeyedPrefix(run,selected),false);
  pending=false;assert.equal(control.cleanupRequestKeyedPrefix(run,selected),true);
  requirements=[0n,0n,0n,0n,7n,9n];assert.throws(()=>control.requestKeyedPrefixCapacity(selected),/Invalid keyed/);
  fail=true;assert.throws(()=>control.startRequestKeyedPrefix(run,program,selected,source,lookup),e=>e===original);
  assert.deepEqual(calls,['start','cleanup','cleanup','start']);
});
