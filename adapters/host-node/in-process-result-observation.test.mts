import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {parse} from 'acorn';
import {createHostObservationConnection,installHostObservation} from '../host-common/observation.mjs';
import {createNodeInProcessClientHost, type HostInstallation} from './in-process-client.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';

import type {ObservationRecord} from '../../packages/local-node/observation.js';

type FixtureRows = {frames: AsyncIterable<unknown>};
type FixtureResult = FixtureRows & {close(): Promise<void>};
type FixtureObservation = {run(work: () => unknown): unknown; release(): void};
type ObservationStorage = NonNullable<Parameters<typeof installHostObservation>[1]>;
type LiveResult = {frames: AsyncIterable<{value: Record<string, unknown>}>; close(): Promise<void>};
type WrapRows = (response: FixtureRows, onConsumed?: () => unknown,
  observation?: FixtureObservation) => FixtureResult;

// Actual transport constructor with explicit row/cleanup ports. This is not
// an ordinary installed Host or a nominal Core usage qualification.
const source=readFileSync(new URL('./in-process-client.mjs',import.meta.url),'utf8');
const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'});
const node=ast.body.find(value=>value.type==='FunctionDeclaration'&&value.id!.name==='publicResultRows');
assert(node);
const wrap: WrapRows=new Function('publicFailure','publicError',source.slice(node.start,node.end)+';return publicResultRows;')(
  (error: unknown)=>error,(code: string)=>Object.assign(new Error(code),{code}));

const trace={traceId:'1'.repeat(32),spanId:'2'.repeat(16),traceFlags:1};
const ref={namespaceId:'local',authorityScopeCid:`sha256:${'a'.repeat(64)}`,runDefinitionCid:`sha256:${'b'.repeat(64)}`};
const selected=()=>({ref,rowOwner:'request-journal',selection:'run-definition' as const,rowKind:'run',returnedRows:1,unrelatedRows:0,coverage:'selected-returned'});
function observing(){
  const records: ObservationRecord[]=[];
  const observer=installHostObservation(createHostObservationConnection({deliver:((r: ObservationRecord)=>records.push(r)) as (record: ObservationRecord) => void,
    include:['run'],measurements:{include:['rows']},events:{level:'diagnostic'}}),
    {journal:{observationStorage:()=>({consume:()=>({accepted:true})})}} as unknown as ObservationStorage)!;
  return{observer,records};
}

async function readLiveResult(deliverResult: NodeResultDelivery, onConsumed?: () => void,
  captureResultOperation?: HostInstallation['captureResultOperation']) {
  const host = createNodeInProcessClientHost({
    authenticate: () => 'principal',
    authorizeConnection({operation, ref: target, principalId}) {
      assert.equal(operation, 'read');
      assert.equal(principalId, 'principal');
      assert.deepEqual(target, ref);
      return true;
    },
    negotiate: () => assert.fail('The existing read needs no new connection'),
    maxRowBytes: 1024,
    captureResultObservation: () => onConsumed,
    captureResultOperation,
    deliverResult,
  });
  const response = await host.perform('read', {
    connection: {mode: 'local', owner: 'local', consentRefs: [], runners: []},
    ref, resultName: 'answer', attemptId: 'original-read',
  });
  assert(response && typeof response === 'object' && 'frames' in response && 'close' in response);
  return response as LiveResult;
}

function writeLiveRow(sink: Parameters<NodeResultDelivery>[1], id: number) {
  return sink.write(Buffer.from(JSON.stringify({id}) + '\n'));
}

test('actual Result iterator continues the one ingress context through its original finally',async()=>{
  const {observer,records} = observing();
  let rows!: LiveResult, starts = 0;
  await observer.run('read', trace, async () => {
    rows = await readLiveResult(async (request, sink) => {
      starts++;
      assert.deepEqual(request.indexKey, ref);
      assert.equal(request.attemptId, 'original-read');
      try {
        await new Promise(resolve => setImmediate(resolve));
        observer.diagnostic('selected_rows_observed', selected());
        await writeLiveRow(sink, 1);
      } finally {
        observer.diagnostic('selected_rows_observed', selected());
      }
      await sink.finish();
    }, undefined, () => observer.captureCurrentOperation());
  });
  assert.equal(observer.status().activeSegments, 1);
  assert.equal(starts, 0);
  const values = [];
  for await (const row of rows.frames) values.push(row.value);
  assert.deepEqual(values, [{id: 1}]);
  assert.equal(starts, 1);
  await rows.close();
  assert.equal(observer.status().activeSegments, 0);
  await observer.close();
  const selectedRecords = records.filter(record => record.event === 'selected_rows_observed');
  assert.equal(selectedRecords.length, 1);
  assert.equal(selectedRecords[0].attributes['actql.rows.returned'], 2);
  assert.deepEqual(selectedRecords[0].parent, trace);
  assert.deepEqual(observer.status().loss, {});
});

test('failed row cleanup retains original observation until the same close-only retry confirms',async()=>{
  const{observer,records}=observing();let rows!: LiveResult,allow=false,retries=0,usage=0,starts=0;
  const handle={pending:true,status(){assert.strictEqual(this,handle);return{pending:this.pending};},
    async retry(){assert.strictEqual(this,handle);retries++;observer.diagnostic('selected_rows_observed',selected());if(allow)this.pending=false;}};
  const failure=Object.assign(new Error('OriginalCleanup'), {
    code: 'ResultUnavailable', cleanupPending: true, cleanupHandle: handle,
  });
  await observer.run('read', trace, async () => {
    rows = await readLiveResult(async (_request, sink) => {
      starts++;
      observer.diagnostic('selected_rows_observed', selected());
      await writeLiveRow(sink, 1);
      throw failure;
    }, () => {usage++;}, () => observer.captureCurrentOperation());
  });
  const values: Record<string, unknown>[] = [];
  await assert.rejects(async () => {
    for await (const row of rows.frames) values.push(row.value);
  }, {code: 'ResultUnavailable'});
  assert.deepEqual(values, [{id: 1}]);
  assert.equal(usage,0);assert.equal(observer.status().activeSegments,1);
  await assert.rejects(rows.close(),error=>(error as {code: string}).code==='ResultReadCleanupUnknown');
  assert.equal(retries,1);assert.equal(observer.status().activeSegments,1);
  allow=true;await rows.close();assert.equal(retries,2);assert.equal(observer.status().activeSegments,0);
  assert.equal(starts, 1);
  await observer.close();assert.deepEqual(observer.status().loss,{});
  assert.equal(records.filter(r=>r.event==='selected_rows_observed').length,1);
});

test('partial and unopened Result responses release optional context without inventing successful usage',async()=>{
  const{observer}=observing();let partial!: FixtureResult,unopened!: FixtureResult,usage=0,returns=0,starts=0;
  await observer.run('read',trace,()=>{
    partial=wrap({frames:{async *[Symbol.asyncIterator](){try{yield 1;yield 2;}finally{returns++;}}}},()=>{usage++;},observer.captureCurrentOperation());
  });
  for await(const row of partial.frames){assert.equal(row,1);break;}
  assert.equal(returns,1);assert.equal(usage,0);assert.equal(observer.status().activeSegments,0);
  await observer.run('read',trace,()=>{
    unopened=wrap({frames:{async *[Symbol.asyncIterator](){starts++;yield 1;}}},()=>{usage++;},observer.captureCurrentOperation());
  });
  assert.equal(observer.status().activeSegments,1);await unopened.close();
  assert.equal(starts,0);assert.equal(usage,0);assert.equal(observer.status().activeSegments,0);await observer.close();
});

test('an optional context callback cannot repeat iterator work or replace its error',async()=>{
  let starts = 0, releases = 0;
  const marker = Object.assign(new Error('OriginalIterator'), {code: 'ResultUnavailable'});
  const rows = await readLiveResult(() => {starts++; throw marker;}, undefined, () => ({
    run(work) {try {return work();} finally {work();}},
    release() {releases++; throw new Error('OptionalRelease');},
  }));
  await assert.rejects(async () => {for await (const row of rows.frames) assert.fail(String(row));},
    {code: 'ResultUnavailable'});
  assert.equal(starts, 1);
  assert.equal(releases, 1);
  await rows.close();
  assert.equal(releases, 1);
});

test('Result usage observation follows actual successful frame completion once',async()=>{
  const log: string[] = [];
  const rows = await readLiveResult(async (_request, sink) => {
    try {
      log.push('row');
      await writeLiveRow(sink, 1);
    } finally {
      log.push('original cleanup');
    }
    await sink.finish();
  }, () => {log.push('usage');});
  assert.deepEqual(log, []);
  const actual = [];
  for await (const row of rows.frames) actual.push(row.value);
  assert.deepEqual(actual, [{id: 1}]);
  assert.deepEqual(log, ['row', 'original cleanup', 'usage']);
  await rows.close();
  assert.deepEqual(log, ['row', 'original cleanup', 'usage']);
});

test('partial or failed rows never fabricate quiescent usage and observation errors preserve rows',async()=>{
  let reads = 0, closes = 0;
  const marker = Object.assign(new Error('OriginalRows'), {code: 'ResultUnavailable'});
  const partial = await readLiveResult(async (_request, sink) => {
    try {
      await writeLiveRow(sink, 1);
      await writeLiveRow(sink, 2);
      await sink.finish();
    } finally {
      closes++;
    }
  }, () => {reads++;});
  for await (const row of partial.frames) {
    assert.deepEqual(row.value, {id: 1});
    break;
  }
  assert.equal(reads, 0);
  assert.equal(closes, 1);
  const failed = await readLiveResult(() => {throw marker;}, () => {reads++;});
  await assert.rejects(async () => {for await (const row of failed.frames) assert.fail(String(row));},
    {code: 'ResultUnavailable'});
  assert.equal(reads, 0);
  const successful = await readLiveResult(async (_request, sink) => {
    await writeLiveRow(sink, 3);
    await sink.finish();
  }, () => {reads++; throw new Error('OptionalObserver');});
  const result = [];
  for await (const row of successful.frames) result.push(row.value);
  assert.deepEqual(result, [{id: 3}]);
  await successful.close();
  assert.equal(reads, 1);
});
