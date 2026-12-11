import assert from 'node:assert/strict';
import test from 'node:test';
import {createHostObservationConnection,installHostObservation} from '../host-common/observation.mjs';
import {createNodeInProcessClientHost, type HostInstallation} from './in-process-client.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';

import type {ObservationRecord} from '../../packages/local-node/observation.js';

type ObservationStorage = NonNullable<Parameters<typeof installHostObservation>[1]>;
type LiveResult = {frames: AsyncIterable<{value: Record<string, unknown>}>; close(): Promise<void>};

const trace={traceId:'1'.repeat(32),spanId:'2'.repeat(16),traceFlags:1};
const ref={namespaceId:'local',authorityScopeCid:`sha256:${'a'.repeat(64)}`,runDefinitionCid:`sha256:${'b'.repeat(64)}`};
const selected=()=>({ref,rowOwner:'request-journal' as const,selection:'run-definition' as const,rowKind:'run',returnedRows:1,unrelatedRows:0,coverage:'selected-returned'});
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
  const {observer} = observing();
  let partial!: LiveResult, unopened!: LiveResult, usage = 0, returns = 0, starts = 0;
  const observeUsage = () => {usage++;};
  const captureOperation = () => observer.captureCurrentOperation();
  await observer.run('read', trace, async () => {
    partial = await readLiveResult(async (_request, sink) => {
      try {
        await writeLiveRow(sink, 1);
        await writeLiveRow(sink, 2);
        await sink.finish();
      } finally {
        returns++;
      }
    }, observeUsage, captureOperation);
  });
  for await (const row of partial.frames) {
    assert.deepEqual(row.value, {id: 1});
    break;
  }
  assert.equal(returns, 1);
  assert.equal(usage, 0);
  assert.equal(observer.status().activeSegments, 0);
  await observer.run('read', trace, async () => {
    unopened = await readLiveResult(() => {starts++;}, observeUsage, captureOperation);
  });
  assert.equal(observer.status().activeSegments, 1);
  await unopened.close();
  assert.equal(starts, 0);
  assert.equal(usage, 0);
  assert.equal(observer.status().activeSegments, 0);
  await observer.close();
});

test('an optional context callback cannot repeat iterator work or replace its error',async()=>{
  let starts = 0, releases = 0;
  const marker = Object.assign(new Error('OriginalIterator'), {code: 'ResultUnavailable'});
  const rows = await readLiveResult(async (_request, sink) => {
    starts++;
    for (const id of [1, 2, 3]) await writeLiveRow(sink, id);
    throw marker;
  }, undefined, () => ({
    run(work) {
      const original = work();
      void Promise.resolve(work()).catch(() => {});
      return original;
    },
    release() {releases++; throw new Error('OptionalRelease');},
  }));
  const values: Record<string, unknown>[] = [];
  let failure: unknown;
  try {
    for await (const row of rows.frames) values.push(row.value);
  } catch (error) {
    failure = error;
  }
  assert.deepEqual(values, [{id: 1}, {id: 2}, {id: 3}]);
  assert(failure instanceof Error && 'code' in failure);
  assert.equal(failure.code, 'ResultUnavailable');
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
