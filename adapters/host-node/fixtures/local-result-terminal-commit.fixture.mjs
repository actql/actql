import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {writeSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import {registerHooks} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

const {directory, phase, ref, attemptId: priorAttempt, failRead = false} = JSON.parse(process.argv[2]);
const terminalState = failRead ? 'failed' : 'succeeded';
const databasePath = join(directory, 'state/client.sqlite3');
const point = (db, namespace, key) => db.prepare(
  'SELECT revision, CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = ? AND record_key = ?',
).get(namespace, key);
const contract = (db, cid) => cid && JSON.parse(point(db, 'publication_contract', cid).body);

function delivery(db, id) {
  const key = createHash('sha256').update(id).digest('hex');
  const pointer = point(db, 'delivery_attempt', key);
  if (!pointer) return undefined;
  const attempt = contract(db, pointer.body);
  const head = point(db, 'delivery_record_head', pointer.body);
  const record = JSON.parse(head.body);
  const receipt = contract(db, record.result_delivery_receipt_cid);
  const grants = JSON.parse(point(db, 'result_read_grant_usage', attempt.result_read_grant_cid).body);
  return {revision: head.revision, record, receipt, grants};
}

function savedDelivery(id) {
  const db = new DatabaseSync(databasePath, {readOnly: true});
  try {
    const receipts = db.prepare(`SELECT count(*) AS count FROM actql_records
      WHERE namespace = 'publication_contract'
      AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-result-delivery-receipt/0.1'`).get().count;
    return {...delivery(db, id), receipts};
  }
  finally { db.close(); }
}

let payloadReads = 0;
let reading;
const boundary = new URL('../../connectors/local/site/root-payload-reader.mjs', import.meta.url);
const recordRead = Symbol.for('actql.test.local-terminal-commit');
const sinkBoundary = new URL('../../host-common/result-delivery.mjs', import.meta.url);
const recordSink = Symbol.for('actql.test.local-terminal-commit-sink');
const sinkCalls = {writes: 0, finishes: 0};
globalThis[recordSink] = kind => { if (reading !== undefined) sinkCalls[kind]++; };
globalThis[recordRead] = () => {
  payloadReads++;
  if (failRead && phase !== 'restart' && reading !== undefined) {
    throw Object.assign(new Error('Injected physical payload reader refusal'),
      {code: 'LocalPayloadReadRejected'});
  }
};
const hooks = registerHooks({load(url, options, next) {
  if (url === sinkBoundary.href) {
    const original = JSON.stringify(sinkBoundary.href + '?unwrapped');
    const source = `
      import * as delivery from ${original};
      export * from ${original};
      const count = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(recordSink))})];
      export function writeResultDeliverySink(...args) {
        count('writes');
        return delivery.writeResultDeliverySink(...args);
      }
      export function finishResultDeliverySink(...args) {
        count('finishes');
        return delivery.finishResultDeliverySink(...args);
      }
    `;
    return {format: 'module', source, shortCircuit: true};
  }
  if (url !== boundary.href) return next(url, options);
  const source = `
    import {prepareLocalPayloadReader as prepare} from ${JSON.stringify(boundary.href + '?unwrapped')};
    const opened = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(recordRead))})];
    export function prepareLocalPayloadReader(...args) {
      const reader = prepare(...args);
      return Object.freeze({...reader, start(...request) {
        opened();
        return reader.start(...request);
      }});
    }
  `;
  return {format: 'module', source, shortCircuit: true};
}});

const exec = DatabaseSync.prototype.exec;
const writes = new WeakSet();
let lost = 0;
let terminalCommits = 0, terminalCommitAttempts = 0;
let sinkCallsAtLoss, originalTerminal;
DatabaseSync.prototype.exec = function(sql) {
  if (this.location('main') !== databasePath) return Reflect.apply(exec, this, [sql]);
  if (sql === 'BEGIN IMMEDIATE') {
    const result = Reflect.apply(exec, this, [sql]);
    writes.add(this);
    return result;
  }
  if (sql === 'ROLLBACK') writes.delete(this);
  if (sql !== 'COMMIT' || !writes.delete(this) || reading === undefined) {
    return Reflect.apply(exec, this, [sql]);
  }
  const staged = delivery(this, reading);
  if (staged?.revision !== 1 || staged.record.state !== terminalState) {
    return Reflect.apply(exec, this, [sql]);
  }
  if (failRead) assert.equal(staged.receipt, undefined);
  else assert(staged.receipt);
  if (originalTerminal === undefined) originalTerminal = staged;
  else assert.deepEqual(staged, originalTerminal);
  terminalCommitAttempts++;
  const interrupt = lost === 0 && phase !== 'restart';
  if (interrupt) sinkCallsAtLoss = {...sinkCalls};
  if (interrupt && phase === 'before') {
    lost++;
    throw new Error('Injected original terminal COMMIT before SQLite');
  }
  const result = Reflect.apply(exec, this, [sql]);
  terminalCommits++;
  if (interrupt && phase === 'after') {
    lost++;
    throw new Error('Injected original terminal COMMIT after SQLite');
  }
  return result;
};

let client;
let records;
try {
  const {connectEmbeddedLocal} = await import('../embedded-local.mjs');
  client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
  const rows = [];
  let run;
  if (phase === 'restart') {
    run = await client.attach(ref);
    reading = priorAttempt;
  } else {
    const program = await readFile(new URL('../../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
    run = await client.startSource(program, {format: 'json'});
    assert.equal((await run.wait()).status, 'succeeded');
    const reader = run.result('answer').rows();
    reading = reader.attemptId;
    async function readRows() {
      for await (const row of reader) rows.push(row);
    }
    if (failRead) await assert.rejects(readRows, {code: 'ClientHostFailure'});
    else await readRows();
  }
  const status = (await run.status()).status;
  const observed = await run.result('answer').deliveryAttempt(reading);
  records = {ref: run.ref, status, attemptId: reading, rows, observed};
} finally {
  try { if (phase === 'restart' || records === undefined) await client?.close(); }
  finally {
    DatabaseSync.prototype.exec = exec;
    hooks.deregister();
    delete globalThis[recordRead];
    delete globalThis[recordSink];
  }
}
const report = {...records, lost, terminalCommits, terminalCommitAttempts, payloadReads,
  sinkCalls, sinkCallsAtLoss, delivery: savedDelivery(reading)};
writeSync(1, `${JSON.stringify(report)}\n`);
// End the original process without a graceful Host close to exercise cold observation.
if (phase !== 'restart') process.exit(0);
