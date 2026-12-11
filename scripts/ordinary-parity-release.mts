import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {currentnessSelectOne, currentnessSelectOneRow} from './ordinary-parity-workloads.mjs';
import {readNativeWorkloadCounters} from './ordinary-parity-workload-native.mjs';

const facades = ['node','native','python-sync','python-async'] as const;
type Facade = typeof facades[number];
type Manifests = Readonly<{node: string; native: string; python: string}>;
const sql = 'SELECT 1 AS n';
const sha = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');
const rowSha256 = sha(currentnessSelectOneRow);
const rowBytes = Buffer.byteLength(currentnessSelectOneRow);
const validId = (value: unknown) => typeof value === 'number' && Number.isSafeInteger(value) && value > 0;

function record(value: unknown) {
  assert(value && typeof value === 'object' && !Array.isArray(value), 'Expected original release parity evidence');
  return value as Record<string, unknown>;
}

function cid(value: unknown) {
  assert(typeof value === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value), 'Expected original release parity CID');
  return value;
}

function pin(value: unknown) {
  assert(typeof value === 'string' && /^[a-f0-9]{64}$/u.test(value), 'Missing original release parity digest');
  return value;
}

async function raw(root: string, member: string, expected?: unknown) {
  const bytes = await readFile(join(root,member));
  assert(bytes.length > 0 && bytes.length <= 8 * 1024 ** 2, 'Invalid release parity member size: ' + member);
  const sha256 = sha(bytes);
  if (expected !== undefined) assert.equal(sha256,pin(expected),'Changed original release parity member: ' + member);
  return {bytes,sha256};
}

async function object(root: string, member: string, expected?: unknown) {
  const {bytes,sha256} = await raw(root,member,expected);
  return {value:record(JSON.parse(new TextDecoder('utf8',{fatal:true}).decode(bytes))),sha256};
}

function delivered(value: unknown, name: string, expectedRun?: string) {
  const receipt = record(value), run = cid(receipt.run_definition_cid);
  assert(!expectedRun || run === expectedRun, 'Release parity delivered another original Run');
  assert(receipt.result_name === name && receipt.delivered_byte_count === rowBytes &&
    receipt.delivered_sha256 === rowSha256, 'Release parity delivery changed its original typed rows');
  return {run,artifact:cid(receipt.result_artifact_cid),manifest:cid(receipt.result_manifest_cid),
    ack:cid(receipt.result_delivery_receipt_cid)};
}

function sameDelivery(fresh: ReturnType<typeof delivered>, saved: ReturnType<typeof delivered>) {
  assert.deepEqual([fresh.run,fresh.artifact,fresh.manifest],[saved.run,saved.artifact,saved.manifest],
    'Saved release parity selected another original Result');
  assert.notEqual(fresh.ack,saved.ack,'Saved release parity reused its original acknowledgement');
}

async function processPair(root: string, facade: Exclude<Facade,'native'>,
  requestSha256: string, evidence: Record<string, unknown>) {
  const node = facade === 'node', resultName = node ? 'main' : 'answer';
  const pair = [];
  for (const phase of ['fresh','saved'] as const) {
    const proof = record(evidence[phase]), wait = record(proof.command);
    assert.equal(proof.path,phase + '.json');
    assert.equal(wait.path,phase + '-child.json');
    const [{value:observed,sha256:observationSha},{value:child,sha256:waitSha}] = await Promise.all([
      object(root,phase + '.json',pin(proof.sha256)),object(root,phase + '-child.json',pin(wait.sha256)),
    ]);
    const close = record(child.close);
    assert(validId(observed.pid) && observed.pid === proof.pid && observed.pid === child.pid &&
      observed.pid === close.pid && observed.mode === phase && observed.requestSha256 === requestSha256 &&
      observed.firstClose === true && child.code === 0 && child.signal === null &&
      child.closeObservationAcknowledged === true && close.aliveAfterClose === true && close.scopedStateFd0 === true,
    'Missing original release parity first close or child exit');
    const result = record(observed.result), reference = record(result.ref);
    assert(record(result.status).status === 'succeeded' && result.submissionCalls === (phase === 'fresh' ? 1 : 0),
      'Missing successful original release parity Run or Saved non-submission');
    const selected = node ? result.named : result.results;
    assert(Array.isArray(selected) && selected.length === 1, 'Expected one original release parity Result');
    const named = record(selected[0]), delivery = record(node ? named.attempt : named.delivery);
    const rowPath = node ? phase + '.json.0.rows.jsonl' : phase + '-result-0.jsonl';
    assert(named.name === resultName && (node ? named.rowsFile : named.output) === rowPath && delivery.kind === 'found',
      'Missing original named release parity delivery');
    assert.equal((await raw(root,rowPath)).bytes.toString('utf8'),currentnessSelectOneRow,'Different original release parity rows');
    const ack = delivered(delivery.hostReleaseReceipt,resultName,cid(reference.runDefinitionCid));
    const terminal = record(delivery.record);
    assert(terminal.state === 'succeeded' && terminal.sequence === 1 && terminal.result_delivery_receipt_cid === ack.ack,
      'Missing original release parity terminal delivery');
    pair.push({phase,pid:observed.pid,reference,ack,observationSha,waitSha});
  }
  const [fresh,saved] = pair;
  assert.notEqual(fresh.pid,saved.pid,'Saved release parity requires a separate process');
  assert.deepEqual(fresh.reference,saved.reference,'Saved release parity selected another original Run reference');
  sameDelivery(fresh.ack,saved.ack);
  return {facade,resultName,runDefinitionCid:fresh.ack.run,originalResultManifestCid:fresh.ack.manifest,
    observations:pair.map(({phase,pid,ack,observationSha,waitSha}) => ({phase,pid,ack:ack.ack,observationSha,waitSha,firstClose:true}))};
}

async function nativePair(root: string, evidence: Record<string, unknown>) {
  const state = record(evidence.state), run = cid(state.run_id), resultName = 'answer';
  assert(evidence.terminalOperation === 'saved' && state.status === 'succeeded' && Array.isArray(evidence.results) &&
    evidence.results.length === 1 && Array.isArray(evidence.operations) && evidence.operations.length === 3,
  'Missing original Native Run or Saved delivery');
  const [init,fresh,saved] = evidence.operations.map(record);
  const deliveries = [record(evidence.fresh),record(evidence.results[0])];
  const routes = [
    ['open',['init','--template','source-free','project']],
    ['start-wait',['run','query.sql','--format','sql','--output','fresh.jsonl','--receipt','fresh.json','--json']],
    ['saved-0',['result',run,'--result',resultName,'--format','jsonl','--output','saved-0.jsonl','--receipt','saved-0.json','--json']],
  ] as const;
  const operations = [];
  for (const [index,original] of [init,fresh,saved].entries()) {
    const [label,argv] = routes[index];
    assert.equal(original.label,label);
    assert.deepEqual(original.argv,argv,'Foreign Native release parity command');
    assert(original.code === 0 && original.signal === null && original.firstClose === true &&
      validId(original.nativePid) && validId(original.launcherPid), 'Missing original Native release parity first close or child exit');
    const stderr = record(original.stderr), stdout = record(original.stdout);
    const logs = await Promise.all([raw(root,label+'.stderr',pin(stderr.sha256)),raw(root,label+'.stdout',pin(stdout.sha256))]);
    assert.equal(readNativeWorkloadCounters(logs[0].bytes.toString('utf8'),Number(original.launcherPid)).nativePid,original.nativePid,
      'Different Native release parity child identity');
    if (index > 0) {
      const originalOutput = record(JSON.parse(logs[1].bytes.toString('utf8')));
      if (index === 1) {
        const admitted = record(originalOutput.run);
        assert(admitted.run_id === run && admitted.status === 'succeeded', 'Foreign original waited Native Run');
      }
      const output = originalOutput.deliveries;
      assert(Array.isArray(output) && output.length === 1, 'Missing original waited Native delivery');
      const selected = record(output[0]);
      assert.equal(selected.run_id,run,'Native Saved selected another original public Run');
      assert.deepEqual(selected.receipt,deliveries[index-1].material);
    }
    operations.push({label,pid:original.nativePid,stdoutSha256:logs[1].sha256,stderrSha256:logs[0].sha256,firstClose:true});
  }
  assert.notEqual(fresh.nativePid,saved.nativePid,'Native Saved requires a separate process');
  const pair = [];
  for (const [index,material] of deliveries.entries()) {
    const label = index === 0 ? 'fresh' : 'saved-0';
    const rowPath = 'project/' + label + '.jsonl';
    assert.equal(material.output,rowPath);
    assert.equal((await raw(root,rowPath)).bytes.toString('utf8'),currentnessSelectOneRow,'Different original Native release parity rows');
    await raw(root,'project/'+label+'.json',pin(material.receiptSha256));
    pair.push(delivered(material.material,resultName));
  }
  sameDelivery(pair[0],pair[1]);
  return {facade:'native',resultName,runDefinitionCid:pair[0].run,originalResultManifestCid:pair[0].manifest,
    observations:operations,acknowledgements:pair.map(entry => entry.ack)};
}

export async function verifyOrdinaryReleaseSelectOne(root: string, selected: unknown) {
  const workloads = record(selected), manifests = record(workloads.manifests) as Manifests;
  const listed = workloads.records;
  assert(workloads.selectedCase === currentnessSelectOne && workloads.scheduledInvocations === facades.length &&
    Array.isArray(listed) && listed.length === facades.length, 'Missing all original release parity facades');
  const observations = [];
  for (const [index,facade] of facades.entries()) {
    const item = record(listed[index]), scope = join(currentnessSelectOne,'default',facade);
    assert(item.facade === facade && item.kind === 'observed' && item.id === currentnessSelectOne &&
      item.profile === 'default' && item.path === scope + '/observation.json',
    'Missing original release parity facade: ' + facade);
    const original = join(root,scope);
    const [request,observation] = await Promise.all([
      object(original,'request.json',pin(item.requestSha256)),object(original,'observation.json',pin(item.sha256)),
    ]);
    const family = facade.startsWith('python-') ? 'python' : facade;
    assert(family === 'python' || family === 'node' || family === 'native');
    assert.deepEqual(request.value,{id:currentnessSelectOne,text:sql,format:'sql',sqlSha256:sha(sql),profile:'default',
      facade,source:workloads.source,packageManifestSha256:manifests[family],outputKind:'result'},
    'Foreign original release parity request');
    assert(observation.value.kind === 'observed' && observation.value.requestSha256 === request.sha256,
      'Foreign original release parity observation');
    const evidence = record(observation.value.evidence);
    const verified = facade === 'native' ? await nativePair(original,evidence)
      : await processPair(original,facade,request.sha256,evidence);
    observations.push({...verified,requestSha256:request.sha256,observationSha256:observation.sha256});
  }
  return {fixtureSqlSha256:sha(sql),rowSha256,rowBytes,observations};
}
