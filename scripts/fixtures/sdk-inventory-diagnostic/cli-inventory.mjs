import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {mkdir, readdir, readFile, stat, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {DatabaseSync} from 'node:sqlite';

const source = '1a20ea93a223f2ef46a4b85f8c05d90663632da1';
const nativeZipDigest = '57e9cc5707661d6961ddab4a73be4d3b6dd8c39bfbd7bd90ff53cfb85f75f339';
const nodeZipDigest = 'cdc34984168bffa28484f484524ebee5ffdaeeaecb4fc91036e383534cfe0b20';
const publicationBytes = 536_870_912;
const plan = JSON.parse(await readFile(new URL('./selection.json', import.meta.url)));
const cliCases = plan.inventory.filter(name => name.startsWith('cli-'));
assert.deepEqual(cliCases, ['cli-82', 'cli-101']);
const argv = process.argv.slice(2);
assert.equal(argv.length, 5, 'expected checkout, verified consumer, Native ZIP, Node ZIP, output directory');
assert.equal(process.platform, 'linux');
assert.equal(process.arch, 'x64');
assert.equal(process.version, 'v22.22.0');
assert.equal(process.env.RUNNER_OS, 'Linux');
assert.equal(process.env.RUNNER_ARCH, 'X64');
const [checkout, consumer, nativeZip, nodeZip, output] = argv.map(value => resolve(value));
const platformPackage = join(consumer, 'node_modules/@actql/cli-linux-x64-gnu');
const sdkPackage = join(consumer, 'node_modules/@actql/local-node');
const launcher = join(consumer, 'node_modules/actql/bin/actql.mjs');
const json = async path => JSON.parse(await readFile(path, 'utf8'));
const importCheckout = path => import(pathToFileURL(join(checkout, path)).href);
const sha256 = async path => {
  const digest = createHash('sha256');
  for await (const chunk of createReadStream(path)) digest.update(chunk);
  return digest.digest('hex');
};

async function physicalRecords(installation) {
  const db = new DatabaseSync(join(installation, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const runs = db.prepare("SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace='client_runs'").all()
      .map(row => JSON.parse(JSON.parse(row.body).run_definition).run_id).sort();
    const records = db.prepare("SELECT namespace, revision, count(*) AS n FROM actql_records WHERE namespace IN " +
      "('captured_content','client_runs','client_effect_ledger_entries','client_effect_response_meta'," +
      "'client_effect_row_receipt','publication_payload','publication_contract') GROUP BY namespace, revision ORDER BY namespace, revision").all();
    const reserved = db.prepare("SELECT reserved_bytes AS bytes FROM actql_capacity WHERE namespace='publication_payload' ORDER BY reserved_bytes").all();
    const sealed = db.prepare("SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace='publication_payload'").all()
      .map(row => JSON.parse(row.body)).filter(row => row.state === 'sealed').map(row => Number(row.actual_bytes)).sort();
    const destination = join(installation, 'destination');
    const writers = await Promise.all((await readdir(destination)).sort().map(async name => {
      const path = join(destination, name);
      const generation = await stat(path, {bigint: true});
      return {name, sha256: await sha256(path), device: String(generation.dev), inode: String(generation.ino)};
    }));
    return {runs, records, reserved, sealed, writers};
  } finally {
    db.close();
  }
}

async function observeFailedCase(root, rows, report) {
  const original = join(root, 'cli', 'project-file-store-' + rows + 'rows-one-listing');
  const installation = join(original, 'installation');
  let before;
  try {
    before = await physicalRecords(installation);
  } catch (error) {
    return {observationError: String(error.message ?? error)};
  }
  if (before.runs.length !== 1 || report.some(item => item.label === 'cold' && item.pid > 0)) {
    return {before};
  }
  const [runId] = before.runs;
  const cold = spawnSync(process.execPath, [
    launcher, '--mode', 'local', '--config-root', join(installation, 'source'),
    '--config-file', 'config.json', '--input-root', original, 'status', runId, '--json',
  ], {cwd: original, env: {...process.env, HOME: join(original, 'home')},
    timeout: plan.phaseTimeoutMs, encoding: 'utf8', maxBuffer: 1048576});
  const observation = {before, runId, pid: cold.pid, status: cold.status, signal: cold.signal,
    error: cold.error?.message, stdout: cold.stdout, stderr: cold.stderr};
  if (cold.status === 0) {
    try {
      const state = JSON.parse(cold.stdout);
      assert.equal(state.run_id, runId);
      assert(!report.some(item => item.pid === cold.pid));
      assert.deepEqual(await physicalRecords(installation), before);
      observation.sameRun = true;
      observation.additionalWrites = 0;
    } catch (error) {
      observation.observationError = error.message;
    }
  }
  return observation;
}

assert.equal(await sha256(nativeZip), nativeZipDigest);
assert.equal(await sha256(nodeZip), nodeZipDigest);
const {admitInstalledNativeArtifact} = await importCheckout('scripts/native-cli-artifact-reader.mjs');
const {checkInstalledProjectFileStore} = await importCheckout('scripts/fixtures/project-file-store-cli-inventory-evidence.mjs');
const artifact = await admitInstalledNativeArtifact(platformPackage, source);
const sdk = await json(join(sdkPackage, '_build/local-runtime/artifact.json'));
assert.equal(sdk.sourceSha, source);
assert.equal(sdk.binarySha256, artifact.binarySha256);
assert.equal(sdk.localRuntime.sha256, artifact.localRuntime.sha256);
const nodeAbi = join(sdkPackage, '_build/js/release/build/client_values_host_abi/client_values_host_abi.js');

await mkdir(output);
const baseline = join(output, 'adopted-defaults');
const home = join(baseline, 'home');
await mkdir(home, {mode:0o700, recursive:true});
await mkdir(join(baseline,'input'));
await writeFile(join(baseline,'input','records.csv'),'id,name\n1,baseline\n',{flag:'wx'});
const documents = {
  'actql.config.json':{version:'actql-config/0.1', connectors:'./connectors.json', model_tasks:'./model-tasks.json', state_dir:'./.actql'},
  'connectors.json':{version:'actql-connectors/0.1', connections:{source:{
    connector:'local', root:'./input', tables:{records:{path:'records.csv',columns:{id:'int64',name:'string'},key:['id']}},
  }} },
  'model-tasks.json':{version:'actql-model-tasks/0.1', tasks:{}, providers:{}},
};
for (const [name, document] of Object.entries(documents)) {
  await writeFile(join(baseline, name), JSON.stringify(document), {flag:'wx'});
}
const adopted = spawnSync(process.execPath, [launcher, 'adopt'], {
  cwd:baseline, env:{...process.env, HOME:home}, timeout:100_000,
  encoding:'utf8', maxBuffer:1048576,
});
assert.ifError(adopted.error);
assert.equal(adopted.status, 0, adopted.stderr);
const db = new DatabaseSync(join(baseline, '.actql/state/client.sqlite3'), {readOnly:true});
let standardCapacity;
let initialResultReservation;
try {
  const setting = name => JSON.parse(db.prepare(
    "SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace='client_local_settings' AND record_key=?",
  ).get('file:' + name + '.json').body);
  standardCapacity = {
    resultPayloadBytes:setting('sdk-read').max_bytes,
    readBytes:setting('file-read').native.result_read.max_bytes,
    storeCapacityBytes:publicationBytes,
  };
  // The existing inventory fixture retains its independent Store and request
  // budgets. Only the two public result settings above come from adoption.
  assert.equal(standardCapacity.resultPayloadBytes, publicationBytes);
  assert.equal(standardCapacity.readBytes, publicationBytes);
  initialResultReservation = db.prepare(
    "SELECT coalesce(sum(reserved_bytes),0) AS bytes FROM actql_capacity WHERE namespace='publication_payload'",
  ).get().bytes;
  assert.equal(initialResultReservation, 0);
  assert.equal(db.prepare("SELECT count(*) AS rows FROM actql_records WHERE namespace='client_runs'").get().rows,0);
} finally {
  db.close();
}
const evidence = {source, nativeZipDigest, nodeZipDigest, binary:artifact.binarySha256,
  runtime:artifact.localRuntime.sha256, abi:await sha256(nodeAbi),
  standardCapacity, initialResultReservation, adoptPid:adopted.pid, cases:[]};
const failures = [];
for (const selection of cliCases) {
  const rows = Number(selection.split('-')[1]);
  const root = join(output, selection);
  await mkdir(root);
  const report = [];
  let resultRecord;
  try {
    await checkInstalledProjectFileStore({root, artifact, consumer, platformPackage,
      cli:launcher, report, inventory:selection, standardCapacity});
    const before = report.find(item => item.stage === 'before-approval');
    const result = report.find(item => item.successfulStores === rows);
    assert(before);
    assert(result);
    assert.equal(before.originalRun, result.runId);
    assert.equal(before.destinationWrites, 0);
    assert.equal(result.rows, rows);
    assert.equal(result.additionalWrites, 0);
    assert.equal(result.additionalAttempts, 0);
    const pids = ['run','approve','cold-result'].map(label => report.find(item => item.label === label)?.pid);
    assert(pids.every(pid => Number.isInteger(pid) && pid > 0));
    assert.equal(new Set(pids).size, pids.length);
    const physical = await physicalRecords(join(root, 'cli', 'project-file-store-' + rows + 'rows-one-listing',
      'installation'));
    resultRecord = {selection, outcome:'passed', pids, rows, runId:result.runId, sealedBytes:before.sealedAtReview,
      beforeApproval:0, successfulStores:result.successfulStores, additionalWrites:0, additionalAttempts:0, physical};
  } catch (error) {
    const first = report.find(item => item.status !== undefined && item.status !== 0);
    const firstType = first?.stderr?.match(/actql-native-client: ([A-Za-z][A-Za-z0-9_.:-]*)/u)?.[1];
    resultRecord = {selection, outcome:'failed', firstCommand:first?.label, firstType,
      exit:first?.status, signal:first?.signal,
      saved:report.find(item => item.savedRecords)?.savedRecords};
    failures.push(new Error(selection + ' failed its original acceptance', {cause:error}));
    resultRecord.failure = String(error.stack ?? error);
    resultRecord.physical = await observeFailedCase(root, rows, report);
  }
  evidence.cases.push(resultRecord);
  await writeFile(join(output, selection + '.json'), JSON.stringify({...resultRecord, report}, null, 2) + '\n', {flag:'wx'});
}
await writeFile(join(output, 'cli-inventory.json'), JSON.stringify(evidence,null,2)+'\n', {flag:'wx'});
if (failures.length) process.exitCode = 1;
