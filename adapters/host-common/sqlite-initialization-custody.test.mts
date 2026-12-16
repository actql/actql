import assert from 'node:assert/strict';
import test from 'node:test';
import {throwSqliteInitializationFailure} from './sqlite-transaction.mjs';

type Failure = Error & Readonly<{
  primaryFailure: unknown; cleanupPending: boolean;
  cleanupErrors: readonly Readonly<{error: unknown}>[];
  cleanupHandle: Readonly<{retry(): Readonly<{pending: boolean}>}>;
}>;

function retain(database: Parameters<typeof throwSqliteInitializationFailure>[0]) {
  const primary=new Error('OriginalInitializationFailure');let failure!: Failure;
  assert.throws(()=>throwSqliteInitializationFailure(database,primary,'same-journal'),error=>{
    failure=error as Failure;return (error as Failure).primaryFailure===primary&&(error as Failure).cleanupPending===true;
  });
  return failure;
}

test('initialization retries retain only first and latest close diagnostics',()=>{
  const first=new Error('FirstCloseFailure');let calls=0,allow=false,latest: Error | undefined;
  const database={close(){calls++;if(!allow){latest=calls===1?first:new Error('CloseFailure'+calls);throw latest;}}};
  const failure=retain(database);
  for(let count=0;count<64;count++)assert.equal(failure.cleanupHandle.retry().pending,true);
  assert.equal(failure.cleanupErrors.length,2);
  assert.equal(failure.cleanupErrors[0].error,first);
  assert.equal(failure.cleanupErrors[1].error,latest);
  allow=true;assert.equal(failure.cleanupHandle.retry().pending,false);
  assert.equal(failure.cleanupHandle.retry().pending,false);assert.equal(calls,66);
});

test('initialization cleanup retries only the captured original close receiver',()=>{
  let calls=0,allow=false;const database={close(){assert.equal(this,database);calls++;
    database.close=()=>undefined;if(!allow)throw new Error('OriginalClosePending');}};
  const failure=retain(database);
  assert.equal(failure.cleanupHandle.retry().pending,true);assert.equal(calls,2);
  allow=true;assert.equal(failure.cleanupHandle.retry().pending,false);assert.equal(calls,3);
});

test('initialization can capture close after the original receiver lacked a callable method', () => {
  let lookups = 0, calls = 0;
  const database = {
    get close() {
      lookups++;
      if (lookups === 1) return undefined;
      return function (this: object) { assert.equal(this, database); calls++; };
    },
  };
  const failure = retain(database);
  const first = failure.cleanupErrors[0].error;
  assert.ok(first instanceof TypeError);
  assert.equal(first.message, 'SqliteInitializationCloseUnavailable');
  assert.equal(Object.hasOwn(first, 'cause'), false);
  assert.equal(failure.cleanupHandle.retry().pending, false);
  assert.equal(failure.cleanupHandle.retry().pending, false);
  assert.equal(failure.cleanupErrors[0].error, first);
  assert.equal(lookups, 2);
  assert.equal(calls, 1);
});

test('synchronous cleanup reentry only observes the existing close flight',()=>{
  let calls=0,allow=false,failure!: Failure,nested!: ReturnType<Failure['cleanupHandle']['retry']>;
  const database={close(){calls++;if(!allow)throw new Error('OriginalClosePending');
    if(calls===2)nested=failure.cleanupHandle.retry();}};
  failure=retain(database);allow=true;
  assert.equal(failure.cleanupHandle.retry().pending,false);
  assert.equal(nested.pending,true);assert.equal(calls,2);
});

test('a false original close observation remains pending rather than an acknowledgement',()=>{
  let calls=0,allow=false;const database={close(){calls++;return allow?undefined:false;}};
  const failure=retain(database);
  assert.equal(failure.cleanupHandle.retry().pending,true);assert.equal(calls,2);
  allow=true;assert.equal(failure.cleanupHandle.retry().pending,false);assert.equal(calls,3);
});
