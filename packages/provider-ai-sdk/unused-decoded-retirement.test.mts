import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {setImmediate as turn} from 'node:timers/promises';
import {interceptSdkRequest,pollSdkPreparation,pollSdkDecode,
  takeSavedSdkDecodedResult,retireSdkDecodedResult,cleanupSdkPreparation,prepareSdkTransport,
  startSdkTransport,sdkTransportRawObservation,confirmSavedSdkTransportResponse} from './_internal/intercepted-request.mjs';
import {createSdkStructuredModelPreflight} from './_internal/model-port.mjs';

async function until<T>(read: () => T, accept: (value: T) => boolean) {
  for(let i=0;i<60;i++){const value=read();if(accept(value))return value;await turn();}
  assert.fail('Finite original SDK observation was not reached');
}
async function release(handle: Preparation){await until(()=>cleanupSdkPreparation(handle),v=>v===true);}
type Preparation = ReturnType<typeof interceptSdkRequest>;
type Moon = Parameters<typeof createSdkStructuredModelPreflight>[0]['moon'];
type Preflight = Parameters<Moon['clientProgramModelRequestPreflight']>;
const endpoint='https://fixture.invalid/chat';
function preparation(){return interceptSdkRequest({endpoint,maxRequestBytes:128,
  maxHeaderBytes:128,maxHeaders:4,notify(){},
  async runSdk(fetch){const response=await fetch(endpoint,{method:'POST',body:'{}'});
    return response.json();}});}
async function confirmResponse(handle: Preparation, wire: string) {
  const bytes = new TextEncoder().encode(wire);
  let sends = 0;
  prepareSdkTransport(handle, {responseMode: 'saved-sdk',
    responseLimits: {maxBytes: 128, maxChunkBytes: 128, maxChunks: 2, maxHeaderBytes: 128},
    // Retain the synchronous response of this existing synthetic Fetch port.
    fetch() {assert.equal(++sends, 1);return new Response(bytes) as unknown as ReturnType<typeof fetch>;}});
  startSdkTransport(handle);
  const raw = await until(() => sdkTransportRawObservation(handle), Boolean);
  assert.ok(raw);
  assert.equal(raw.transportComplete, true);
  assert.deepEqual(raw.body, bytes);
  assert.equal(pollSdkDecode(handle).kind, 'pending');
  const receipt = Object.freeze({});
  confirmSavedSdkTransportResponse(handle, raw, {receipt, bytes});
  assert.equal(sends, 1);
  return {receipt, bytes};
}
test('unused decoded alias retires only after the same SDK settles, without full cleanup',async t=>{
  const handle=preparation();t.after(()=>release(handle));
  await until(()=>pollSdkPreparation(handle),v=>v.kind==='ready');
  assert.equal(retireSdkDecodedResult(handle),false);
  const {receipt, bytes} = await confirmResponse(handle, '{"value":"é\\r\\n","unknown":17}');
  await until(()=>pollSdkDecode(handle),v=>v.kind==='ready');
  assert.equal(retireSdkDecodedResult(handle),true);
  assert.equal(retireSdkDecodedResult(handle),true);
  assert.throws(()=>takeSavedSdkDecodedResult(handle, receipt, bytes),{code:'SdkDecodedResultUnavailable'});
  assert.deepEqual(pollSdkDecode(handle),{kind:'ready'},'retirement is not a new SDK outcome');
  assert.throws(()=>retireSdkDecodedResult({...handle}),{code:'ForeignSdkPreparation'});
});
test('retiring the owner alias never mutates an already transferred original SDK view',async t=>{
  const handle=preparation();t.after(()=>release(handle));
  await until(()=>pollSdkPreparation(handle),v=>v.kind==='ready');
  const {receipt, bytes} = await confirmResponse(handle, '{"value":"é\\r\\n","unknown":17}');
  await until(()=>pollSdkDecode(handle),v=>v.kind==='ready');
  const escaped=takeSavedSdkDecodedResult(handle, receipt, bytes);
  assert.equal(retireSdkDecodedResult(handle),true);
  assert.deepEqual(escaped,{value:'é\r\n',unknown:17});
  assert.throws(()=>takeSavedSdkDecodedResult(handle, receipt, bytes),{code:'SdkDecodedResultUnavailable'});
});
test('SDK decode failure observation stays rejected after unused alias retirement',async t=>{
  const handle=preparation();t.after(()=>release(handle));
  await until(()=>pollSdkPreparation(handle),v=>v.kind==='ready');
  await confirmResponse(handle, 'not JSON');
  const before=await until(()=>pollSdkDecode(handle),v=>v.kind==='rejected');
  assert.equal(retireSdkDecodedResult(handle),true);
  assert.deepEqual(pollSdkDecode(handle),before);
});

test('Saved SDK cleanup waits for the same operation after confirmed Raw is delivered',async t=>{
  let finish!: () => void;
  let delivered=false, sends=0;
  const held=new Promise<void>(resolve=>{finish=resolve;});
  const handle=interceptSdkRequest({endpoint,maxRequestBytes:128,maxHeaderBytes:128,maxHeaders:4,notify(){},
    async runSdk(fetch) {
      const response=await fetch(endpoint,{method:'POST',body:'{}'});
      delivered=true;
      await held;
      return response.text();
    }});
  t.after(async()=>{finish();await release(handle);});
  await until(()=>pollSdkPreparation(handle),value=>value.kind==='ready');
  prepareSdkTransport(handle,{responseMode:'saved-sdk',
    responseLimits:{maxBytes:128,maxChunkBytes:128,maxChunks:2,maxHeaderBytes:128},
    fetch(){sends++;return new Response('{"value":1}') as unknown as ReturnType<typeof fetch>;}});
  startSdkTransport(handle);
  const raw=await until(()=>sdkTransportRawObservation(handle),Boolean);
  assert.ok(raw);
  assert.equal(delivered,false);
  const receipt=Object.freeze({});
  confirmSavedSdkTransportResponse(handle,raw,{receipt,bytes:raw.body});
  await until(()=>delivered,Boolean);
  assert.equal(pollSdkDecode(handle).kind,'pending');
  assert.equal(cleanupSdkPreparation(handle),false);
  assert.strictEqual(sdkTransportRawObservation(handle),raw);
  assert.throws(()=>startSdkTransport(handle),{code:'SdkTransportStartRefused'});
  finish();
  await release(handle);
  assert.equal(sends,1);
  assert.equal(Buffer.from(raw.body).toString(),'{"value":1}');
});

// Original SDK and preparation-progress cleanup acknowledge independently.
// Retiring the SDK alias must retain the second owner's pending retry.
test('partial SDK owner cleanup retries while original preparation owner remains pending', async()=>{
  const handle=preparation();
  await until(()=>pollSdkPreparation(handle),v=>v.kind==='ready');
  let cleanupAllowed=false,progressCleanups=0,sends=0;
  const originalProgress={advance:()=>({kind:'ready',preparation:handle}),
    cleanup(){progressCleanups++;return cleanupAllowed;}};
  let preflight: {advance: Preflight[0]; cleanup: Preflight[1]} | undefined;
  const moon = {clientProgramOwnNodeModelRawResponse, clientProgramModelRequestPreflight(advance: Preflight[0], cleanup: Preflight[1]) {
    preflight = {advance, cleanup};
    return preflight;
  }, clientProgramModelStructuredRequestPlan:()=>({originalPlan:true}),
    clientProgramModelPhysicalSavedStructured(){assert.fail('No saved response');}
  } satisfies Pick<Moon, 'clientProgramOwnNodeModelRawResponse' | 'clientProgramModelRequestPreflight' | 'clientProgramModelStructuredRequestPlan' |
      'clientProgramModelPhysicalSavedStructured'>;
  // Only the explicitly selected Common callbacks exist at this fixture boundary.
  const port=createSdkStructuredModelPreflight({moon: moon as unknown as Moon,request:{},preparationProgress:originalProgress,
    profile:{},installation:{},quantities:{tokens:1n,costUnits:0n,durationMs:1n},
    fetch(){sends++;throw Error('Preflight cleanup must not send');},
    responseLimits:{maxBytes:128,maxChunkBytes:128,maxChunks:1,maxHeaderBytes:128},
    persistRaw(){throw Error('Unstarted cleanup must not save');},cleanupRaw:()=>true,
    notify(){},checked:v=>v,observeAt:()=> '2026-10-13T00:00:00Z'}, Object.freeze({}));
  assert.ok(preflight);
  assert.strictEqual(port.preflight, preflight);
  assert.equal(Reflect.get(preflight.advance() as object, '_0'),false);
  assert.deepEqual(preflight.advance(),{_0:true,_1:{originalPlan:true}});
  const originalPreflight = preflight;
  await until(()=>originalPreflight.cleanup(),()=>progressCleanups===1);
  assert.throws(()=>pollSdkDecode(handle),{code:'ForeignSdkPreparation'},
    'SDK cleanup is complete while the other owner remains pending');
  assert.equal(retireSdkDecodedResult(handle),true);
  assert.throws(()=>retireSdkDecodedResult({...handle}),{code:'ForeignSdkPreparation'});
  assert.equal(preflight.cleanup(),false);
  assert.equal(progressCleanups,2,'Same original preparation owner is retried');
  cleanupAllowed=true;
  assert.equal(preflight.cleanup(),true);
  assert.equal(progressCleanups,3);
  assert.equal(preflight.cleanup(),true);
  assert.equal(progressCleanups,3,'Completed cleanup remains idempotent');
  assert.equal(sends,0);
});
