import test from 'node:test';
import assert from 'node:assert/strict';
import fs, {mkdtemp,writeFile,rm,link} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {readBounded as readBoundedLocalMetadata} from '../store-local/publication-store-io.mjs';
import {createPublicationSemanticReader} from '../store-local/publication-semantic-reader.mjs';
import {createLocalResultReadWorkspace} from './local-result-read-workspace.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import * as access from '../host-common/result-access.mjs';
import {createResultDeliveryFixture} from '../../scripts/fixtures/result-delivery-acceptance.mjs';
const raw = await import(process.env.ACTQL_RESULT_READ_COMMON_MODULE ??
  new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',import.meta.url).href);
function owner(bytes=16*1024*1024) {
  const parents=[];
  const runtime=Object.freeze({...raw,clientProgramBeginRequestPreparation(...args) {
    const result=Reflect.apply(raw.clientProgramBeginRequestPreparation,raw,args);
    parents.push(runtimeField(result,0));return result;
  }});
  const workspace=createLocalResultReadWorkspace({runtime,requestMemory:Object.freeze({retainedBytes:bytes,executionBytes:bytes}),assertCurrent(){}});
  const request=Object.freeze({result:'answer',attempt:'metadata'});
  const reserved=()=>{const value=raw.clientProgramRequestPreparationAccounting(parents[0]);return [runtimeField(value,0),runtimeField(value,1)];};
  return {workspace,request,reserved};
}
function observeAllocation(t, onAllocate) {
  const allocate = Buffer.allocUnsafeSlow;
  const mock = t.mock.method(Buffer, 'allocUnsafeSlow', function (bytes) {
    onAllocate(bytes);
    return Reflect.apply(allocate, this, [bytes]);
  });
  return () => mock.mock.restore();
}
async function directory(t,beforeRemove=()=>{}) {const dir=await mkdtemp(join(tmpdir(),'actql-read-metadata-'));t.after(async()=>{await beforeRemove();await rm(dir,{recursive:true,force:true});});return dir;}

test('metadata SAME FD extent reserves actual bytes before buffer construction and JSON admission', async t => {
  const dir = await directory(t), path = join(dir, 'schema.json');
  const o = owner();
  o.workspace.begin(o.request);
  const before = o.reserved();
  for (const [value, extent] of [[{'é': 7}, 8], [{'AA': 123}, 10]]) {
    const original = JSON.stringify(value);
    await writeFile(path, original);
    const demand = [], allocations = [];
    const restore = observeAllocation(t, bytes => {
      allocations.push(bytes);
      assert.equal(o.reserved()[0] - before[0], 174n * BigInt(extent));
    });
    let bytes;
    try {
      bytes = await readBoundedLocalMetadata(path, 1024, undefined, undefined, false, size => {
        demand.push(size);
        o.workspace.metadata(o.request, size);
      });
    } finally { restore(); }
    assert.deepEqual(demand, [extent]);
    assert.deepEqual(allocations, [extent, 1]);
    assert.equal(bytes.toString(), original);
    assert.deepEqual(JSON.parse(bytes), value);
    o.workspace.metadataFinish(o.request);
    assert.deepEqual(o.reserved(), before, 'the same Request releases each metadata allocation');
  }
  o.workspace.close(o.request);
  assert.deepEqual(o.reserved(), [0n, 0n]);
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
});

test('metadata refusal precedes allocation and retains SAME real FD until original close acknowledgement',async t=>{
  let fd,closeCalls=0,alloc=0;
  const dir=await directory(t,()=>{assert(fd===undefined||fd.fd===-1,'a pending original FD keeps its fixture');}),path=join(dir,'schema.json');await writeFile(path,'x'.repeat(16384));
  const o=owner(256*1024);o.workspace.begin(o.request);const before=o.reserved();
  const originalOpen = fs.open;
  let closeOriginal;
  const mock = t.mock.method(fs, 'open', async (...args) => {
    const opened = await Reflect.apply(originalOpen, fs, args);
    if (args[0] !== path) return opened;
    assert.equal(fd, undefined, 'The same FD is retained instead of reopened');
    fd = opened;
    closeOriginal = fd.close.bind(fd);
    fd.close = async () => ++closeCalls === 1 ? false : closeOriginal();
    return fd;
  });
  syncBuiltinESMExports();
  const restore = observeAllocation(t, () => {alloc++;});
  let failure;
  try {
    await assert.rejects(readBoundedLocalMetadata(path,65536,undefined,undefined,false,
      extent=>o.workspace.metadata(o.request,extent)), error=>{
        failure=error; return error.code==='MoonBitHostFailure';
      });
  } finally {
    mock.mock.restore(); syncBuiltinESMExports(); restore();
  }
  assert.equal(alloc,0);assert.equal(closeCalls,1);assert(fd.fd>=0);
  o.workspace.close(o.request,failure);assert.deepEqual(o.reserved(),before);
  assert.deepEqual(await o.workspace.closeAll(),{pending:false});
  assert.equal(closeCalls,2);assert.equal(fd.fd,-1);assert.deepEqual(o.reserved(),[0n,0n]);
});

test('metadata normal Result service forwards one SAME request demand through initial reads and row reader',async()=>{
  const o=owner(),f=createResultDeliveryFixture(access,runtimeCore(raw).publicationControl,{readWorkspace:o.workspace});
  const captured=[],originals={...f.store};let same;
  for(const [name,index] of [['confirmCommittedIndex',1],['readPublicationContract',2],['withCommittedResultRows',7]]) {
    f.store[name]=async function(...args){
      assert.equal(this,f.store);const demand=args[index];assert.equal(typeof demand,'function');
      same??=demand;assert.equal(demand,same);captured.push(name);
      return Reflect.apply(originals[name],this,args);
    };
  }
  await f.deliver();assert(captured.includes('confirmCommittedIndex')&&captured.includes('readPublicationContract')&&captured.includes('withCommittedResultRows'));
  assert.deepEqual(o.reserved(),[0n,0n]);
});


test('metadata actual semantic schema FD reader reserves before stream backing and returns the original digest',async t=>{
  const dir=await directory(t),path=join(dir,'schema-original'),object=join(dir,'physical-original');
  const wire='{"é":7}';await writeFile(path,wire);await link(path,object);
  const identity='sha256:'+createHash('sha256').update(wire).digest('hex');
  const readers=new Set(),o=owner();o.workspace.begin(o.request);const before=o.reserved(),alloc=[];
  const unused=()=>assert.fail('the original schema reader must not select Native contract admission');
  const {readSemanticOriginal} = createPublicationSemanticReader({maxObjectBytes:1024}, readers, 65536, {
    contractPath(cid) {assert.equal(cid,identity); return path;},
    objectPath(cid) {assert.equal(cid,identity); return object;},
    active(){}, currentDeliveryIndex:unused, admitContract:unused, admitOriginalContract:unused,
    nativeContractRead:unused, parseContract:unused,
  });
  const restore = observeAllocation(t, bytes => {
    alloc.push(bytes); assert.equal(o.reserved()[0]-before[0],1392n);
  });
  let value;
  try {
    value = await readSemanticOriginal(identity,false,false,undefined,bytes=>{
      assert.equal(readers.size,1); assert.equal(bytes,8); o.workspace.metadata(o.request,bytes);
    });
  } finally { restore(); }
  assert.equal(value.physicalCid,identity); assert.equal(value.bytes.toString(),wire);
  // The direct reader now observes both the destination and the bounded FD stream allocation.
  assert.deepEqual(alloc,[8,8]);
  assert.equal(readers.size,0);o.workspace.metadataFinish(o.request);assert.deepEqual(o.reserved(),before);
  o.workspace.close(o.request);assert.deepEqual(o.reserved(),[0n,0n]);
});
