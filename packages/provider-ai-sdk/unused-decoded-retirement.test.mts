import test from 'node:test';
import assert from 'node:assert/strict';
import {setImmediate as turn} from 'node:timers/promises';
import {interceptSdkRequest,pollSdkPreparation,pollSdkDecode,
  takeSavedSdkDecodedResult,cleanupSdkPreparation,prepareSdkTransport,
  startSdkTransport,sdkTransportRawObservation,confirmSavedSdkTransportResponse} from './_internal/intercepted-request.mjs';

async function until<T>(read: () => T, accept: (value: T) => boolean) {
  for(let i=0;i<60;i++){const value=read();if(accept(value))return value;await turn();}
  assert.fail('Finite original SDK observation was not reached');
}
async function release(handle: Preparation){await until(()=>cleanupSdkPreparation(handle),v=>v===true);}
type Preparation = ReturnType<typeof interceptSdkRequest>;
const endpoint='https://fixture.invalid/chat';
const expectedDecoded = {value: 'é\r\n', unknown: 17};
const decodedWire = JSON.stringify(expectedDecoded);
function preparation(){return interceptSdkRequest({endpoint,maxRequestBytes:128,
  maxHeaderBytes:128,maxHeaders:4,notify(){},
  async runSdk(fetch){const response=await fetch(endpoint,{method:'POST',body:'{}'});
    return response.json();}});}
async function confirmResponse(handle: Preparation, wire: string) {
  const bytes = new TextEncoder().encode(wire);
  let sends = 0;
  prepareSdkTransport(handle, {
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
test('cleanup returns the original preparation with an unused decoded result', async t => {
  const handle = preparation();
  t.after(() => release(handle));
  await until(() => pollSdkPreparation(handle), value => value.kind === 'ready');
  const {receipt, bytes} = await confirmResponse(handle, decodedWire);
  await until(() => pollSdkDecode(handle), value => value.kind === 'ready');
  assert.throws(() => cleanupSdkPreparation({...handle}), {code: 'ForeignSdkPreparation'});
  assert.deepEqual(pollSdkDecode(handle), {kind: 'ready'});
  await release(handle);
  assert.equal(cleanupSdkPreparation(handle), true);
  assert.throws(() => takeSavedSdkDecodedResult(handle, receipt, bytes), {code: 'ForeignSdkPreparation'});
});

test('cleanup never mutates an already transferred original SDK view', async t => {
  const handle = preparation();
  t.after(() => release(handle));
  await until(() => pollSdkPreparation(handle), value => value.kind === 'ready');
  const {receipt, bytes} = await confirmResponse(handle, decodedWire);
  await until(() => pollSdkDecode(handle), value => value.kind === 'ready');
  const escaped = takeSavedSdkDecodedResult(handle, receipt, bytes);
  assert.throws(() => takeSavedSdkDecodedResult(handle, receipt, bytes), {code: 'SdkDecodedResultUnavailable'});
  await release(handle);
  assert.deepEqual(escaped, expectedDecoded);
});

test('a rejected SDK decode cannot supply a result before original cleanup', async t => {
  const handle = preparation();
  t.after(() => release(handle));
  await until(() => pollSdkPreparation(handle), value => value.kind === 'ready');
  const {receipt, bytes} = await confirmResponse(handle, 'not JSON');
  const rejected = await until(() => pollSdkDecode(handle), value => value.kind === 'rejected');
  assert.throws(() => takeSavedSdkDecodedResult(handle, receipt, bytes), {code: 'SdkDecodedResultUnavailable'});
  assert.deepEqual(pollSdkDecode(handle), rejected);
  await release(handle);
  assert.throws(() => pollSdkDecode(handle), {code: 'ForeignSdkPreparation'});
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
  prepareSdkTransport(handle,{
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
