import assert from 'node:assert/strict';
import test from 'node:test';
import {createNodeInProcessClientHost, type HostInstallation} from './in-process-client.mjs';
import {submissionEpoch,originalSubmission,readySubmissionAttempt} from '../../packages/sdk/submission-fixture.mjs';
type TextInput = Readonly<{text: string}>;

const connection={mode:'local',owner:'local',durability:'durable',consentRefs:[],runners:[]} as const;
const ref={namespaceId:'original',authorityScopeCid:submissionEpoch.authorityScopeCid,
  runDefinitionCid:'sha256:'+'d'.repeat(64)};
const deferred=<Value = void,>()=>{
  let resolve!: (value: Value | PromiseLike<Value>) => void;
  const promise=new Promise<Value>(done=>{resolve=done;});return {promise,resolve};
};

test('deferred ingress keeps the original admitted reference across authentication and installation waits',async()=>{
  const auth=deferred<string>(),install=deferred(),entered=deferred();let observed: object | undefined;
  const host={authenticate:()=>auth.promise,
    authorizeConnection:({ref:actual}: {ref?: typeof ref})=>actual!.runDefinitionCid===ref.runDefinitionCid,
    negotiate:()=>{throw Error('No negotiation');},maxRowBytes:65536};
  const port=createNodeInProcessClientHost(host, async (operation,execute)=>{
    assert.equal(operation,'attach');entered.resolve();await install.promise;
    return execute({...host, attach(body){
      observed=body;
      return {ref:body.ref,revision:0,durability:'durable'};
    }});
  });
  const packet={connection:{...connection},ref:{...ref}};
  const flight=port.perform('attach',packet);
  packet.ref.runDefinitionCid='sha256:'+'e'.repeat(64);
  auth.resolve('actor');
  await Promise.race([entered.promise,flight.then(()=>assert.fail('Missing deferred entry'))]);
  packet.ref.namespaceId='replacement';install.resolve();
  const actual=await flight as {ref: typeof ref};
  assert.deepEqual(actual.ref,ref);assert.notStrictEqual(actual.ref,packet.ref);
  assert.ok(Object.isFrozen(observed));assert.ok(Object.isFrozen((observed as {ref: typeof ref}).ref));
});

test('selected deferred copies retain the same original Source lineage into installed operations',async()=>{
  const originals=new WeakMap<object, typeof packet | undefined>(),seen: object[]=[];
  const packet={connection:{...connection},kind:'aql',input:{text:'SELECT 1 AS n',format:'sql'},parameters:null,
    submissionRef:originalSubmission('deferred-original-lineage'),intentCid:'sha256:'+'f'.repeat(64),
    attemptRef:{operation:'submit' as const,attemptId:'original-attempt'}};
  originals.set(packet,packet);
  const bindOwnedRequest=(parent: object,derived: object): undefined=>{
    assert.ok(originals.has(parent));originals.set(derived,originals.get(parent));seen.push(derived);
  };
  const handler={authenticate:()=> 'actor',authorizeConnection:()=>true,
    negotiate:()=>{throw Error('No negotiation');},maxRowBytes:65536,bindOwnedRequest};
  const stopped=readySubmissionAttempt(packet,{ref,durability:'durable',revision:0});
  const installed: HostInstallation={...handler,submitIntent(body){
    assert.strictEqual(originals.get(body),packet);assert.equal((body.input as TextInput).text,'SELECT 1 AS n');
    return stopped;
  }};
  const before=deferred(),after=deferred();
  const first=createNodeInProcessClientHost(handler, async (operation,execute)=>{
    assert.equal(operation,'submit-intent');before.resolve();await after.promise;
    return execute(installed);
  });
  const flight=first.perform('submit-intent',packet);
  const observed=flight.catch(error=>error);
  await Promise.race([before.promise,observed.then(()=>assert.fail('Missing Source entry'))]);
  packet.input.text='SELECT 99 AS replaced';after.resolve();
  assert.strictEqual(await observed,stopped);
  assert.equal(seen.length,2);assert.equal((seen[0] as typeof packet).input.text,'SELECT 1 AS n');
  for(const alias of seen)assert.strictEqual(originals.get(alias),packet);
});

test('deferred ingress serializes once and uses only current authorization after installation',async()=>{
  const packet={connection:{...connection},kind:'aql',input:{text:'SELECT 1 AS captured_once',format:'sql'},parameters:null,
    submissionRef:originalSubmission('deferred-single-snapshot'),intentCid:'sha256:'+'f'.repeat(64),
    attemptRef:{operation:'submit' as const,attemptId:'single-snapshot-attempt'}};
  const stopped=readySubmissionAttempt(packet,{ref,durability:'durable',revision:0});
  let snapshots=0,submits=0,checks=0,preflights=0,starts=0,deny=false,ready=false;
  const base={authenticate:()=> 'actor',negotiate:()=>{throw Error('No negotiation');},maxRowBytes:65536};
  const installation: HostInstallation={...base,
    authorizeConnection:()=>{checks++;return !deny;},
    submitIntent(body){submits++;assert.equal((body.input as TextInput).text,'SELECT 1 AS captured_once');return stopped;}};
  const active={installation,run: (_operation: unknown,execute: ()=>Promise<unknown>)=>execute()};
  const first=createNodeInProcessClientHost({...base,authorizeConnection:()=>{preflights++;return true;}},
    async (_operation,execute)=>{starts++;ready=true;return execute(installation);},
    ()=>ready ? active : undefined);
  const stringify=JSON.stringify;
  JSON.stringify=function(value: unknown,replacer?: unknown,...rest: unknown[]){
    if(typeof replacer==='function'&&(value as {intentCid?: unknown} | null | undefined)?.intentCid===packet.intentCid)snapshots++;
    return Reflect.apply(stringify,JSON,[value,replacer,...rest]);
  };
  try {
    assert.strictEqual(await first.perform('submit-intent',packet),stopped);
    assert.equal(snapshots,1,'one real request serialization through deferred startup');
    assert.equal(submits,1);
    assert.equal(checks,1);
    assert.equal(preflights,1);
    assert.strictEqual(await first.perform('submit-intent',packet),stopped);
    assert.equal(submits,2);
    assert.equal(checks,2);
    deny=true;
    await assert.rejects(first.perform('submit-intent',packet),{code:'ClientConnectionDenied'});
    assert.equal(submits,2);
    assert.equal(checks,3);
    assert.equal(preflights,1);
    assert.equal(starts,1);
    assert.equal(snapshots,3,'each submission is captured once');
  } finally {JSON.stringify=stringify;}
});
