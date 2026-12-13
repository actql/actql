import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {EventEmitter} from 'node:events';
import {Readable} from 'node:stream';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import https, {createServer} from 'node:https';
import {maxHeaderSize, type IncomingMessage, type RequestListener} from 'node:http';
import type {AddressInfo} from 'node:net';
import test, {type TestContext} from 'node:test';
import {fixtureCertificates} from './https-exchange-fixture.mjs';
import * as resource from './https-credential-resource.mjs';
import {receive} from './https-credential-response.mjs';
import {credentialHttpAdmission, credentialHttpResponseLimits, registerCredentialHttpAdmission}
  from '../host-common/remote-credential-control.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type OpenOptions = Parameters<typeof resource.openHttpsCredentialBinding>[0];
type RunFixture = Extract<OpenOptions, {control: {kind?: never}}>;
type CallOptions = Parameters<typeof resource.callHttpsCredentialResource>[0];
type CallOverrides = Pick<CallOptions, 'observeResponseBytes' | 'maxResponseBytes' |
  'responseCustody' | 'operations' | 'retainRunResponseOriginal' | 'isolateRunResponseBody'>;
type Response = Awaited<ReturnType<typeof resource.callHttpsCredentialResource>>;
type ConsumeResponse<Result> = Parameters<typeof resource.withHttpsCredentialRunResponseOriginal<Result>>[3];
const rawResponseLimits = credentialHttpResponseLimits(
  credentialHttpAdmission(registerCredentialHttpAdmission({}, moon)));
type ReceiveOptions = Parameters<typeof receive>[0];
type FixtureResponse = EventEmitter & Pick<IncomingMessage, 'statusCode' | 'headers' | 'rawHeaders' | 'read'> & {
  destroyed: boolean;
  destroy(error?: unknown): void;
};

// Real original HTTPS binding/request/socket and explicit authority/Journal
// ports. This does not issue a Common grant or prove a normal funded Effect.
async function fixture(t: TestContext, handle: RequestListener, {unjoinedOriginal = false, fenced = true} = {}) {
  const root = await mkdtemp(join(process.env.ACTQL_TEST_SCRATCH_PARENT ?? tmpdir(), 'actql-response-accounting-'));
  const {ca, cert, key} = await fixtureCertificates(root);
  const server = createServer({cert, key}, handle);
  await new Promise<void>((resolve, reject) => {server.once('error', reject); server.listen(0, '127.0.0.1', resolve);});
  const origin = `https://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const scope = Object.freeze({issuerAuthority:'authority',principal:'principal',namespaceId:'namespace',environment:'fixture',
    siteKey:'site',siteGeneration:1,runtimeBundleCid:'runtime',connectorRegistration:'fixture',connectorRevision:'fixture/1',
    resourceOrigin:origin,runInvocationCid:'run',taskAttempt:1,dispatchRequestCid:'dispatch',operation:'create'}) as RunFixture['scope'];
  const grant = {}, use = {}, outcomes: Parameters<OpenOptions['journal']['finish']>[1][] = [];
  let claims = 0;
  // This fixture supplies only the authority and journal methods exercised by the receiver.
  const control = registerCredentialHttpAdmission({identity: () => 'original-grant'},
    moon) as unknown as RunFixture['control'];
  const journal = {claim(){claims++;return {replayed:false,grant,use,record:{useCid:'original-use',grantCid:'original-grant'}};},
    authorize(){},finish(id: string, outcome: Parameters<OpenOptions['journal']['finish']>[1]){
      assert.equal(id,'original-use');outcomes.push(outcome);}} as unknown as OpenOptions['journal'];
  const resolveSecret = async () => 'fixture-secret';
  const binding = resource.openHttpsCredentialBinding({scope,control,journal,resolveSecret,maxSecretBytes:64,
    ...(fenced ? {assertCurrent(){}} : {})});
  t.after(async()=>{
    assert.equal(resource.closeHttpsCredentialBinding(binding),unjoinedOriginal?'pending':'closed');
    await new Promise(resolve=>server.close(resolve));
    if(process.env.ACTQL_TEST_PRESERVE_SCRATCH==='1')t.diagnostic(`Retained owned TLS fixture: ${root}`);
    else await rm(root,{recursive:true,force:true});
  });
  const call = (options: Partial<CallOverrides>) => resource.callHttpsCredentialResource({grant,useId:'use',scope,control,journal,resolveSecret,binding,ca,
    currentBeforeSend:async()=>{},maxRequestBytes:1024,maxResponseBytes:64,
    operations:new Map([['create',{method:'POST',path:'/create',body:'{}'}]]),...options});
  return {call,outcomes,claims:()=>claims,binding,
    original:<Result,>(response: Response, consume: ConsumeResponse<Result>)=>resource.withHttpsCredentialRunResponseOriginal(response,control,journal,consume)};
}

test('bounded original response reader charges the actual refusal byte before discarding its oversized body',async t=>{
  let requests=0;
  const f=await fixture(t,(request,response)=>{requests++;response.writeHead(200);response.end('x'.repeat(8192));});
  const lengths: number[]=[];
  await assert.rejects(f.call({observeResponseBytes:n=>{lengths.push(n);}}),{code:'RemoteCredentialResponseLimitExceeded'});
  assert.deepEqual(lengths,[65]);
  assert.equal(requests,1);assert.equal(f.claims(),1);assert.deepEqual(f.outcomes,['unknown']);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding),'closed');
});

test('credential HTTPS accepts the exact response limit with and without byte observation', async t => {
  for (const observed of [false, true]) {
    const body = Buffer.alloc(64, 'x');
    const f = await fixture(t, (_request, response) => response.end(body));
    const lengths: number[] = [];
    const result = await f.call(observed ? {observeResponseBytes: count => { lengths.push(count); }} : {});
    assert.deepEqual(result.body, body);
    assert.equal(lengths.reduce((total, count) => total + count, 0), observed ? body.length : 0);
    assert.equal(f.claims(), 1);
    assert.deepEqual(f.outcomes, ['succeeded']);
  }
});

test('original binary response lengths and body remain exact through successful completion',async t=>{
  const body=Buffer.from('{"text":"東京"}');
  const f=await fixture(t,(request,response)=>{response.writeHead(200);response.end(body);});
  const lengths: number[]=[];
  const result=await f.call({observeResponseBytes:n=>{assert.equal(f.outcomes.length,0);lengths.push(n);}});
  assert.equal(lengths.reduce((a,b)=>a+b,0),body.byteLength);
  assert.deepEqual(result.body,body);assert.deepEqual(f.outcomes,['succeeded']);
  assert.equal(resource.httpsCredentialResponseWindowBytes(64),65n);
  for(const invalid of [0,-1,NaN,1.5])assert.throws(()=>resource.httpsCredentialResponseWindowBytes(invalid),{code:'InvalidRemoteCredentialResponseWindow'});
});

test('a lost reply preserves its actual consumed prefix without a quota substitution or another request',async t=>{
  let consumed!: () => void;
  const originalRead=new Promise<void>(resolve=>{consumed=resolve;});
  let requests=0;
  const f=await fixture(t,(request,response)=>{
    requests++;response.writeHead(200);response.write(Buffer.alloc(16384,120));
    originalRead.then(()=>request.socket.destroy());
  });
  const lengths: number[]=[];
  await assert.rejects(f.call({maxResponseBytes:32768,observeResponseBytes:n=>{lengths.push(n);consumed();}}));
  assert.deepEqual(lengths,[16384]);assert.equal(requests,1);assert.deepEqual(f.outcomes,['unknown']);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding),'closed');
});

test('an invalid asynchronous byte observer stays joined after socket close until its original settlement',async t=>{
  for(const rejected of [false,true]){
    let ready!: () => void, resolve!: () => void, reject!: (cause: unknown) => void;
    const entered=new Promise<void>(yes=>{ready=yes;});
    const original=new Promise<void>((yes,no)=>{resolve=yes;reject=no;});
    const f=await fixture(t,(request,response)=>{response.writeHead(200);response.end('{}');});
    let completed=false;
    const pending=f.call({observeResponseBytes(){ready();return original;}});
    const refused=assert.rejects(pending,{code:'InvalidRemoteCredentialResponseByteObserver'}).then(()=>{completed=true;});
    await entered;
    assert.equal(resource.closeHttpsCredentialBinding(f.binding),'pending');
    await new Promise(setImmediate);assert.equal(completed,false);assert.deepEqual(f.outcomes,[]);
    if(rejected)reject(new Error('original invalid observer failure'));else resolve();
    await refused;
    assert.deepEqual(f.outcomes,['unknown']);
    assert.equal(resource.closeHttpsCredentialBinding(f.binding),'closed');
  }
});

for (const publicThen of ['throwing getter', 'throwing method']) {
  test(`native byte observer keeps its original pending task despite a ${publicThen}`, async t => {
    let entered!: () => void, settle!: () => void, socketClosed!: () => void;
    const original = new Promise<void>(resolve => {settle = resolve;});
    const observed = new Promise<void>(resolve => {entered = resolve;});
    const closed = new Promise<void>(resolve => {socketClosed = resolve;});
    const primary = new Error('original public then observation failed');
    if (publicThen === 'throwing getter') {
      Object.defineProperty(original, 'then', {get() {throw primary;}});
    } else Object.defineProperty(original, 'then', {value() {throw primary;}});
    let requests = 0;
    const f = await fixture(t, (request, response) => {
      requests++; request.socket.once('close', socketClosed);
      response.writeHead(200); response.end('{}');
    });
    let completed = false;
    const pending = f.call({observeResponseBytes() {entered(); return original;}});
    const refused = assert.rejects(pending, error => publicThen === 'throwing getter'
      ? error === primary : (error as NodeJS.ErrnoException).code === 'InvalidRemoteCredentialResponseByteObserver')
      .then(() => {completed = true;});
    try {
      await observed;
      await closed;
      // A deliberately pending child has no timeout-based ACK. Give the old
      // socket-close continuation a bounded opportunity to expose early release;
      // this is a lifetime assertion, not a latency/performance measurement.
      await new Promise(resolve => setTimeout(resolve, 25));
      assert.equal(completed, false, 'Socket close cannot settle a different native task');
      assert.deepEqual(f.outcomes, []);
      assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'pending');
    } finally {
      settle(); await refused;
    }
    assert.equal(requests, 1); assert.equal(f.claims(), 1);
    assert.deepEqual(f.outcomes, ['unknown']);
    assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
  });
}

test('native byte observer join failure retains the original under existing binding custody', async t => {
  let settle!: () => void;
  const original = new Promise<void>(resolve => {settle = resolve;});
  const primary = new Error('original native species lookup failed');
  Object.defineProperty(original, 'constructor', {get() {throw primary;}});
  let requests = 0;
  const f = await fixture(t, (request, response) => {
    requests++; response.writeHead(200); response.end('{}');
  }, {unjoinedOriginal: true});
  await assert.rejects(f.call({observeResponseBytes() {return original;}}), error => error === primary);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'pending');
  settle(); await new Promise(setImmediate);
  // Failed native registration supplied no observable settlement witness to
  // this binding. A test-owned resolver cannot acknowledge its original duty.
  assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'pending');
  assert.equal(requests, 1); assert.equal(f.claims(), 1); assert.deepEqual(f.outcomes, ['unknown']);
});

for (const port of ['byte observer', 'response custody']) {
  test(`unfenced binding refuses another claim while its original ${port} cannot be joined`, async t => {
    let settle!: () => void;
    const original = new Promise<void>(resolve => {settle = resolve;});
    const primary = new Error('original native species lookup failed');
    Object.defineProperty(original, 'constructor', {get() {throw primary;}});
    let requests = 0;
    const f = await fixture(t, (request, response) => {
      requests++; response.writeHead(200); response.end('{}');
    }, {unjoinedOriginal: true, fenced: false});
    const options = port === 'byte observer'
      ? {observeResponseBytes() {return original;}}
      : {responseCustody: Object.freeze({retain() {return original;}})};
    try {
      await assert.rejects(f.call(options), error => error === primary);
      // No close first: active=false and a completed socket do not retire the
      // original callback task. Refuse BEFORE a second Journal claim or send.
      await assert.rejects(f.call({}), {code: 'RemoteCredentialBindingBusy'});
      assert.equal(requests, 1); assert.equal(f.claims(), 1);
      assert.deepEqual(f.outcomes, ['unknown']);
    } finally {
      settle(); await new Promise(setImmediate);
      // A test-owned resolver supplies no missing native settlement witness.
      assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'pending');
    }
  });
}

test('unfenced binding remains reusable after its original successful response retires', async t => {
  let requests = 0;
  const f = await fixture(t, (request, response) => {
    requests++; response.writeHead(200); response.end('{}');
  }, {fenced: false});
  for (let index = 0; index < 2; index++) {
    const response = await f.call({});
    assert.equal(response.body.toString(), '{}');
  }
  assert.equal(requests, 2); assert.equal(f.claims(), 2);
  assert.deepEqual(f.outcomes, ['succeeded', 'succeeded']);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
});

test('a failed byte charge preserves its original error while the same request and binding stop',async t=>{
  const primary=new Error('original Ledger charge refusal');
  const f=await fixture(t,(request,response)=>{response.writeHead(200);response.end('body');});
  let charges=0;
  await assert.rejects(f.call({observeResponseBytes(){charges++;throw primary;}}),error=>error===primary);
  assert.equal(charges,1);assert.equal(f.claims(),1);assert.deepEqual(f.outcomes,['unknown']);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding),'closed');
});

test('absent byte observation keeps the legacy body and a malformed observer refuses before claim',async t=>{
  let requests=0;
  const f=await fixture(t,(request,response)=>{requests++;response.writeHead(200);response.end('{}');});
  await assert.rejects(f.call({observeResponseBytes:true as unknown as CallOptions['observeResponseBytes']}),{code:'InvalidRemoteCredentialResponseByteObserver'});
  assert.equal(f.claims(),0);assert.equal(requests,0);
  const result=await f.call({});assert.equal(result.body.toString(),'{}');
  assert.equal(f.claims(),1);assert.equal(requests,1);assert.deepEqual(f.outcomes,['succeeded']);
});

test('an empty original response closes without fabricating a zero-byte observation',async t=>{
  const f=await fixture(t,(request,response)=>{response.writeHead(204);response.end();});
  const lengths: number[]=[];
  const result=await f.call({observeResponseBytes:n=>{lengths.push(n);}});
  assert.equal(result.statusCode,204);assert.equal(result.body.byteLength,0);assert.deepEqual(lengths,[]);
  assert.equal(f.claims(),1);assert.equal(resource.closeHttpsCredentialBinding(f.binding),'closed');
});

test('original HTTP header and trailer bounds retain exact body observations and original cleanup', async t => {
  assert.equal(resource.httpsCredentialResponseHeaderByteLimit, maxHeaderSize);
  const f = await fixture(t, (request, response) => {
    response.writeHead(200, {'x-initial': 'a'.repeat(256), trailer: 'x-final'});
    response.write('{}'); response.addTrailers({'x-final': 'b'.repeat(256)}); response.end();
  });
  const charges: number[] = [];
  const result = await f.call({observeResponseBytes: n => {charges.push(n);}});
  assert.equal(result.body.toString(), '{}');
  assert.equal(charges.reduce((a, b) => a + b, 0), 2);
  assert.deepEqual(f.outcomes, ['succeeded']); assert.equal(f.claims(), 1);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
});

test('original HTTP overflow in either header block stays Unknown without another claim', async t => {
  for (const trailers of [false, true]) {
    let requests = 0;
    const f = await fixture(t, (request, response) => {
      requests++;
      if (trailers) {
        response.writeHead(200, {trailer: 'x-overflow'}); response.write('{}');
        response.addTrailers({'x-overflow': 'x'.repeat(maxHeaderSize)}); response.end();
      } else {
        response.writeHead(200, {'x-overflow': 'x'.repeat(maxHeaderSize)}); response.end('{}');
      }
    });
    const charges: number[] = [];
    await assert.rejects(f.call({observeResponseBytes: n => {charges.push(n);}}),
      {code: 'HPE_HEADER_OVERFLOW'});
    assert(charges.reduce((a, b) => a + b, 0) <= 2);
    assert.equal(requests, 1); assert.equal(f.claims(), 1);
    assert.deepEqual(f.outcomes, ['unknown']);
    assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
  }
});

test('original repeated headers preserve the selected normalized value without another response copy', async t => {
  const f = await fixture(t, (request, response) => {
    response.writeHead(200, ['x-repeated', 'one', 'x-repeated', 'two', 'x-repeated', 'three',
      'ETag', 'first', 'ETag', 'second', 'x-undeclared', 'hidden', 'set-cookie', 'fixture=1']);
    response.end('{}');
  });
  const result = await f.call({operations: new Map([['create', {method: 'POST', path: '/create',
    body: '{}', responseHeaders: ['etag', 'link', 'x-repeated']}]])});
  assert.deepEqual(result.headers, [['etag', 'first'], ['x-repeated', 'one, two, three']]);
  assert.equal(result.body.toString(), '{}'); assert.equal(f.claims(), 1);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
});

test('original declared response headers refuse a value or total beyond the observation limits', async t => {
  const cases = [{link: 'x'.repeat(1025)},
    Object.fromEntries(Array.from({length: 9}, (_, index) => [`h${index}`, 'x'.repeat(1000)]))];
  for (const headers of cases) {
    let requests = 0;
    const f = await fixture(t, (request, response) => {
      requests++;
      response.writeHead(200, headers).end('{}');
    });
    await assert.rejects(f.call({operations: new Map([['create', {method: 'POST', path: '/create',
      body: '{}', responseHeaders: Object.keys(headers)}]])}), {code: 'HttpHeaderObservationExceeded'});
    assert.equal(requests, 1);
    assert.equal(f.claims(), 1);
    assert.deepEqual(f.outcomes, ['unknown']);
    assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
  }
});

// Run the actual emitted receiver with an explicit HTTP request port. Restore
// the live Node export before any test response is delivered to its callback.
function startOriginalReceive(response: FixtureResponse,
  options: Pick<ReceiveOptions, 'maxResponseBytes' | 'observeResponseBytes'>) {
  const request = new EventEmitter() as EventEmitter & {end(): void};
  request.end = () => {};
  const originalRequest = https.request;
  let callback!: (response: FixtureResponse) => void, pending!: ReturnType<typeof receive>;
  try {
    https.request = ((_options: unknown, onResponse: typeof callback) => {
      callback = onResponse; return request;
    }) as typeof https.request;
    syncBuiltinESMExports();
    pending = receive({
      hostname: 'fixture.invalid', path: '/read', method: 'GET',
      requestBytes: 0, secret: 'fixture', headers: [], responseLimits: rawResponseLimits,
      ...(options.observeResponseBytes === undefined ? {} : {binding: {request: undefined}}),
      ...options,
    } as ReceiveOptions, code => {throw Object.assign(new Error(code), {code});});
  } finally {
    https.request = originalRequest;
    syncBuiltinESMExports();
  }
  assert.equal(typeof callback, 'function');
  callback(response);
  response.once('end', () => request.emit('close'));
  if (response instanceof Readable) response.once('close', () => request.emit('close'));
  return pending;
}

function originalReceiveComponent({observed = true, concatFailure, readFailure, nodeResponse = false}:
  {observed?: boolean; concatFailure?: {original: unknown}; readFailure?: {original: unknown}; nodeResponse?: boolean} = {}) {
  const response = (nodeResponse ? new Readable({read() {}}) : new EventEmitter()) as FixtureResponse;
  const originalNodeRead = nodeResponse ? response.read : undefined;
  response.statusCode = 200; response.headers = {}; response.rawHeaders = [];
  if (!nodeResponse) {
    response.destroyed = false;
    response.destroy = error => {response.destroyed = true; response.emit('error', error);};
  }
  let copied!: readonly Uint8Array[], copiedAtConcat!: Buffer[];
  const originalBytes = [Buffer.from('one'), Buffer.from('two')];
  const charges: number[] = [];
  if (observed) {
    const reads = [...originalBytes, null];
    response.read = () => reads.shift() ?? null;
    if (readFailure !== undefined) {
      let captured = false;
      Object.defineProperty(response,'read',{get(){
        // Fail the original receiver's first getter, then permit Node's own
        // deferred read(0) housekeeping to use its actual original method.
        if (nodeResponse && captured) return originalNodeRead;
        captured = true;
        throw readFailure.original;
      }});
    }
  }
  const pending = startOriginalReceive(response, {maxResponseBytes: 64,
    ...(observed ? {observeResponseBytes: count => {charges.push(count);}} : {})});
  if (observed) response.emit('readable');
  else for (const chunk of originalBytes) response.emit('data', chunk);
  const end = () => {
    const concat = Buffer.concat;
    try {
      Buffer.concat = function(this: typeof Buffer, chunks, received) {
        copied = chunks; copiedAtConcat = chunks.map(chunk => Buffer.from(chunk));
        if (concatFailure !== undefined) throw concatFailure.original;
        return Reflect.apply(concat, this, [chunks, received]);
      };
      response.emit('end');
    } finally {
      Buffer.concat = concat;
    }
  };
  return {response, pending, charges, originalBytes, end,
    copied: () => copied, copiedAtConcat: () => copiedAtConcat};
}

for (const observed of [false, true]) {
  test(`successful original ${observed ? 'observed' : 'legacy'} receiver severs copied chunks before returning its exact body`, async () => {
    const f = originalReceiveComponent({observed});
    assert.equal(f.response.listenerCount(observed ? 'readable' : 'data'), 1);
    f.end();
    const result = await f.pending;
    assert.equal(result.body.toString(), 'onetwo');
    assert.deepEqual(f.copiedAtConcat(), f.originalBytes);
    assert.equal(f.copied().length, 0, 'No copied chunk remains in the original listener closure');
    assert.equal(f.response.listenerCount('readable'), 0);
    assert.equal(f.response.listenerCount('data'), 0);
    assert.deepEqual(f.charges, observed ? [3, 3] : []);
  });
}

test('failed original response concatenation retains its prefix and rejects with the same primary', async () => {
  const primary = {original: undefined};
  const f = originalReceiveComponent({concatFailure: primary});
  const rejected = assert.rejects(f.pending, error => error === primary.original);
  assert.doesNotThrow(f.end);
  await rejected;
  assert.deepEqual(f.copied(), f.originalBytes);
  assert.equal(f.response.listenerCount('readable'), 1);
});

test('successful original response retains its independent historical byte snapshot after copied chunks retire', async t => {
  const f = await fixture(t, (_request, response) => {response.writeHead(200); response.end('original');});
  const response = await f.call({retainRunResponseOriginal: true, observeResponseBytes() {}});
  assert.equal(response.body.toString(), 'original');
  f.original(response, facts => {
    assert.equal(facts.response, response);
    assert.equal(facts.isolatedBody, false);
  });
  response.body[0] = 0;
  assert.throws(() => f.original(response, () => assert.fail('changed original')),
    {code: 'RemoteCredentialRunResponseChanged'});
  assert.deepEqual(f.outcomes, ['succeeded']); assert.equal(f.claims(), 1);
  assert.equal(resource.closeHttpsCredentialBinding(f.binding), 'closed');
});

test('isolated Run response retains its exact body through custody and private lookups', async t => {
  const content = Buffer.from('original');
  const f = await fixture(t, (_request, response) => {response.writeHead(200); response.end(content);});
  let retained: {body: Buffer} | undefined;
  const response = await f.call({retainRunResponseOriginal: true, isolateRunResponseBody: true,
    responseCustody: Object.freeze({retain(original: {body: Buffer}) {
      retained = original;
      const copy = original.body;
      assert.deepEqual(copy, content);
      copy.fill(0);
    }})});
  assert.ok(retained);
  assert.equal(resource.sameIsolatedCredentialResponseBody(retained, response), true);
  assert.equal(resource.isolatedCredentialResponseByteLength(response), content.byteLength);
  assert.equal(resource.sameIsolatedCredentialResponseBody({...response}, response), false);
  const copied = response.body;
  new Uint8Array(copied.buffer).fill(0);
  assert.deepEqual(retained.body, content);
  assert.deepEqual(response.body, content);
  f.original(response, facts => {
    assert.equal(facts.response, response);
    assert.equal(facts.isolatedBody, true);
  });
  assert.throws(() => f.original({...response}, () => assert.fail('foreign response')),
    {code: 'RemoteCredentialRunResponseOriginalUnavailable'});
  assert.deepEqual(f.outcomes, ['succeeded']);
});


// Actual original receiver body with the pinned Node binary Readable.read(size)
// implementation. The request/socket/authority are explicit component ports;
// this proves copied-buffer geometry, not physical or normal Run admission.
test('observed original binary reader coalesces tiny ingress chunks with one EOF partial and retains its read method', async () => {
  assert.equal(resource.httpsCredentialResponseReadQuantum, 16384);
  for (const bytes of [1,16383,16384,16385,32768,32769]) {
    const response = new Readable({read() {}}) as Readable & FixtureResponse;
    response.statusCode=200;response.headers={};response.rawHeaders=[];
    const nativeRead = response.read;
    const copied: number[] = [], charges: number[] = [];
    let expectedCopy: number | undefined;
    const pending = startOriginalReceive(response, {maxResponseBytes: bytes, observeResponseBytes(count){
      assert.equal(expectedCopy, undefined);
      expectedCopy = count;
      charges.push(count);
      response.read = size => {
        // Node's own deferred read(0) housekeeping remains outside this
        // receiver; all positive reads must use its captured original.
        assert.equal(size,0);
        return Reflect.apply(nativeRead,response,[size]);
      };
    }});
    const from = Buffer.from;
    try {
      Buffer.from = function(this: typeof Buffer, chunk: unknown, ...rest: unknown[]) {
        if (expectedCopy !== undefined) {
          assert(Buffer.isBuffer(chunk));
          assert.equal(chunk.byteLength, expectedCopy);
          copied.push(chunk.byteLength);
          expectedCopy = undefined;
        }
        return Reflect.apply(from, this, [chunk, ...rest]);
      };
      for (let i = 0; i < bytes; i++) {
        response.push(Buffer.from([i % 251]));
        response.emit('readable');
      }
      response.push(null);
      response.emit('readable');
    } finally {
      Buffer.from = from;
    }
    assert.equal(expectedCopy, undefined);
    const result=await pending;
    assert.equal(copied.length,Math.ceil(bytes/16384));
    assert.deepEqual(copied,charges);
    assert.deepEqual(copied,[...Array(Math.floor(bytes/16384)).fill(16384),...(bytes%16384?[bytes%16384]:[])]);
    assert.equal(result.body.length,bytes);
    for(let i=0;i<bytes;i++)assert.equal(result.body[i],i%251);
    assert.equal(response.listenerCount('readable'),0);
  }
});


// Native Readable.destroy(falsy) closes without emitting error. The earlier
// explicit error-emitting port cannot prove settlement of these originals.
for (const original of [undefined,null,false,0,'',NaN,0n,new Error('original read accessor refused')]) {
  test(`observed reader settles original getter failure with actual Readable destroy (${typeof original}:${String(original)})`, async () => {
    const component=originalReceiveComponent({nodeResponse:true,readFailure:{original}});
    let outcome: {kind: 'pending' | 'resolved' | 'rejected'; cause?: unknown}={kind:'pending'};
    component.pending.then(()=>{outcome={kind:'resolved'};},cause=>{outcome={kind:'rejected',cause};});
    await new Promise(resolve=>component.response.once('close',resolve));
    await new Promise(setImmediate);
    assert.equal(component.response.destroyed,true);
    assert.equal(outcome.kind,'rejected');
    assert(Object.is(outcome.cause,original));
    assert.deepEqual(component.charges,[]);
  });
}


for (const original of [undefined,null]) {
  test(`falsey original byte observer failure retains actual request socket cleanup (${String(original)})`, async t => {
    const f=await fixture(t,(_request,response)=>{response.writeHead(200);response.end('body');});
    let caught=false;
    try {await f.call({observeResponseBytes(){throw original;}});}
    catch(cause){caught=true;assert(Object.is(cause,original));}
    assert.equal(caught,true);
    assert.deepEqual(f.outcomes,['unknown']);assert.equal(f.claims(),1);
    assert.equal(resource.closeHttpsCredentialBinding(f.binding),'closed');
  });
}
