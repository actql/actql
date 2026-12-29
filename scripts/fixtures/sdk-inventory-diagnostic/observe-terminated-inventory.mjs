import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, readdir, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';

const [trial, selection] = process.argv.slice(2);
const count = Number(selection);
assert([1,82,101].includes(count));
const label = 'sdk-' + count;
const source = JSON.parse(await readFile(join(trial, label + '-raw.json'),'utf8'));
const [submitted] = source.report.filter(entry=>entry.label==='submit');
const original = JSON.parse(submitted.stdout);
const directory = join(trial, label, 'sdk', 'project-file-store-' + count + 'rows-one-listing', 'installation');
process.env.HOME = join(directory, '..', 'home');
const destination = join(directory,'destination');
const db = new DatabaseSync(join(directory,'state/client.sqlite3'),{readOnly:true});
const cfg = JSON.parse(await readFile(join(directory,'source/run-installation.json'),'utf8')).native.run;
const snapshot = () => ({
  records: db.prepare("SELECT namespace, revision, count(*) AS n FROM actql_records WHERE namespace IN ('client_runs','client_effect_ledger_entries','client_effect_response_meta','client_effect_row_receipt','captured_content','publication_contract') GROUP BY namespace, revision ORDER BY namespace, revision").all(),
  physical: db.prepare("SELECT count(*) AS objects, coalesce(sum(reserved_bytes),0) AS reservedBytes, coalesce(max(reserved_bytes),0) AS largest FROM actql_capacity WHERE namespace='publication_payload'").get(),
  sealed: db.prepare("SELECT body FROM actql_records WHERE namespace='publication_payload'").all()
    .map(({body})=>JSON.parse(Buffer.from(body).toString('utf8')))
    .filter(row=>row.state==='sealed').map(row=>Number(row.actual_bytes)).sort((a,b)=>a-b),
});
const output = async () => Promise.all((await readdir(destination)).sort().map(async name => {
  const path = join(destination, name);
  const bytes = await readFile(path);
  const statInfo = await stat(path, {bigint: true});
  return {name, digest: createHash('sha256').update(bytes).digest('hex'),
    inode: String(statInfo.ino), device: String(statInfo.dev)};
}));
let starts=0;
let client;
try {
  const before = snapshot();
  const files = await output();
  assert.equal(cfg.result_payload_bytes,536870912);
  assert.equal(cfg.store_capacity_bytes,536870912);
  assert.equal(cfg.store_record_bytes,1048576);
  assert.deepEqual(cfg.request_memory,{execution_bytes:536870912,retained_bytes:536870912});
  assert.notEqual(process.pid, submitted.pid);
  client = await connect({mode:'local',durability:'durable',installation:{directory,authorization:{
    observe(event) { if (event==='physical_start_reserved') ++starts; },
  }}});
  const run = await client.attach(original.ref);
  assert.deepEqual(run.ref, original.ref);
  const observed = await run.status({signal:AbortSignal.timeout(90_000)});
  assert.equal(observed.run_id, original.state.run_id);
  if (original.state.status === 'failed') {
    for (const key of ['status','revision','control','terminal_error','result_available']) {
      assert.deepEqual(observed[key],original.state[key]);
    }
    assert.equal(observed.result_available,false);
    assert.equal(observed.control.physical_stop,'confirmed');
    assert.deepEqual(files.map(file => file.name), ['existing.txt']);
  }
  assert.equal(starts,0);
  assert.deepEqual(snapshot(),before);
  assert.deepEqual(await output(),files);
  const payload = {
    candidate:source.candidate, count, firstPid:submitted.pid, coldPid:process.pid, runId:observed.run_id,
    revision:observed.revision, controlRevision:observed.control.revision, failed:observed.terminal_error,
    status:observed.status, stop:observed.control.physical_stop, resultAvailable:observed.result_available, addedStarts:starts,
    physicalWrites:files.length-1, addedWrites:0, publicationCeiling:cfg.result_payload_bytes,
    storeRecordBytes:cfg.store_record_bytes, capturedContent:before.records.filter(row=>row.namespace==='captured_content')
      .reduce((sum,row)=>sum+row.n,0),
    prePublication:before.physical, sealedObjects:before.sealed.length, sealedTotal:before.sealed.reduce((a,b)=>a+b,0),
  };
  await writeFile(join(trial, label + '-early-cold.json'),JSON.stringify(payload,null,2)+'\n',{flag:'wx'});
  console.log(JSON.stringify(payload));
} finally {
  try { await client?.close(); } finally { db.close(); }
}
