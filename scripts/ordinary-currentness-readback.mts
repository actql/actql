import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstat, readFile, realpath} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {summarizeCurrentness} from './ordinary-currentness-observation.mjs';
import {currentnessSelectOne, ordinaryWorkloadPlan, type CurrentnessProcess} from './ordinary-parity-workloads.mjs';

function object(value: unknown) {
  assert(value && typeof value === 'object' && !Array.isArray(value), 'Expected a retained ordinary receipt object');
  return value as Record<string, unknown>;
}

function pin(value: unknown) {
  assert(typeof value === 'string' && /^[a-f0-9]{64}$/u.test(value), 'Missing retained ordinary SHA-256');
  return value;
}

async function originalJson(root: string, member: string, digest: unknown) {
  const expected = pin(digest);
  const path = join(root, member);
  assert.equal(await realpath(path), path, 'Linked retained ordinary member: ' + member);
  const info = await lstat(path);
  assert(info.isFile() && info.size <= 32 * 1024 ** 2, 'Invalid retained ordinary member extent: ' + member);
  const bytes = await readFile(path);
  assert.equal(createHash('sha256').update(bytes).digest('hex'), expected, 'Changed retained ordinary member: ' + member);
  return object(JSON.parse(new TextDecoder('utf8', {fatal:true}).decode(bytes)));
}

async function readCurrentness(root: string, requestSha256: string, observation: Record<string, unknown>, requirePair: boolean) {
  if (observation.currentness === undefined) return null;
  const reference = object(observation.currentness);
  assert(reference.path === 'currentness.json', 'Unexpected retained currentness member name');
  const sha256 = pin(reference.sha256);
  const tape = await originalJson(root, 'currentness.json', sha256);
  assert(tape.kind === 'ordinary-workload-currentness' && tape.requestSha256 === requestSha256 &&
    Array.isArray(tape.processes) && tape.processes.length > 0 && tape.processes.length === reference.processes,
  'Foreign retained currentness workload or process inventory');
  const pids = new Set<number>(), phases = new Set<string>();
  const evidence = object(observation.evidence);
  const processes = [];
  for (const item of tape.processes) {
    const selected = object(item);
    const {pid, operations, completeCapture, tape: events} = selected as unknown as CurrentnessProcess;
    assert(Number.isSafeInteger(pid) && pid > 0 && !pids.has(pid) && Array.isArray(operations) && Array.isArray(events),
      'Invalid retained currentness process identity or tape');
    const origin = object(selected.receipt), mode = origin.mode;
    assert((mode === 'fresh' || mode === 'saved') && !phases.has(mode) && origin.path === mode + '.json',
      'Missing unique original child currentness receipt');
    const phase = object(evidence[mode]);
    assert(phase.pid === pid && phase.path === origin.path && phase.sha256 === origin.sha256,
      'Currentness is not attached to the observed child');
    const wait = object(phase.command);
    assert.equal(wait.path, mode + '-child.json', 'Unexpected original child wait member');
    const childSha256 = pin(origin.sha256);
    const [child, processWait] = await Promise.all([
      originalJson(root, mode + '.json', childSha256), originalJson(root, mode + '-child.json', wait.sha256),
    ]);
    const close = object(processWait.close);
    assert(child.pid === pid && child.mode === mode && child.requestSha256 === requestSha256 && child.firstClose === true &&
      processWait.pid === pid && processWait.code === 0 && processWait.signal === null && close.pid === pid &&
      close.aliveAfterClose === true && close.scopedStateFd0 === true && processWait.closeObservationAcknowledged === true,
    'Retained currentness child did not acknowledge its original first close');
    assert.deepEqual(child.currentness, {pid, operations, completeCapture, tape: events},
      'Currentness tape differs from the retained original child');
    if (phase.clientOperations !== undefined) {
      const originalPhases = child.clientOperationPhases;
      assert(Array.isArray(originalPhases), 'Missing original Client operation phases for currentness');
      const labels = originalPhases.map(item => object(item).phase);
      assert.deepEqual(operations, completeCapture ? labels : labels.filter(label => operations.includes(label as string)),
        'Currentness tape does not cover the original Client operation phases');
    }
    const counts = summarizeCurrentness(operations, completeCapture, events);
    assert.deepEqual(selected.counts, counts, 'Retained currentness counts do not match the original tape');
    phases.add(mode);
    pids.add(pid);
    processes.push({pid, mode, receiptSha256: childSha256, counts});
  }
  return {sha256, processes,
    complete: processes.length === (requirePair || evidence.saved !== undefined ? 2 : 1) &&
      processes.every(process => Object.values(process.counts).every(count => count.repeatCount !== null))};
}

// A readback checks the original retained files. Only the caller can establish
// the producer authority of the known receipt digest.
export async function verifyRetainedOrdinaryCurrentness(directory: string, receiptSha256: string) {
  const root = await realpath(directory);
  const receipt = await originalJson(root, 'receipt.json', receiptSha256);
  assert(receipt.selection === currentnessSelectOne || receipt.selection === 'ordinary-w0-observation',
    'Expected a retained ordinary currentness or W0 observation');
  const workload = object(receipt.workloads), source = workload.source;
  assert(typeof source === 'string' && source === receipt.sourceSha, 'Foreign retained ordinary source');
  const manifests = object(workload.manifests);
  assert.deepEqual(manifests, receipt.manifests, 'Foreign retained ordinary package manifests');
  const selection = workload.selectedCase;
  assert(selection === null || typeof selection === 'string', 'Invalid retained case selector');
  assert((receipt.selection === currentnessSelectOne) === (selection === currentnessSelectOne));
  const {corpus, requests} = await ordinaryWorkloadPlan(source,
    {node:pin(manifests.node), native:pin(manifests.native), python:pin(manifests.python)}, selection ?? undefined);
  const entries = workload.records;
  assert(workload.corpusSha256 === (corpus?.corpusSha256 ?? null) && workload.scheduledInvocations === requests.length &&
    Array.isArray(entries) && entries.length === requests.length, 'Incomplete retained ordinary workload schedule');
  const records = [];
  for (const [index, request] of requests.entries()) {
    const entry = object(entries[index]);
    const relativeScope = join(request.id, request.profile, request.facade);
    const scope = join('workloads', relativeScope);
    assert(entry.id === request.id && entry.profile === request.profile && entry.facade === request.facade &&
      entry.path === join(relativeScope, 'observation.json'), 'Foreign retained workload member');
    const [rawRequest, observation] = await Promise.all([
      originalJson(root, join(scope, 'request.json'), entry.requestSha256),
      originalJson(root, join(scope, 'observation.json'), entry.sha256),
    ]);
    assert.deepEqual(rawRequest, request, 'Retained workload differs from the selected corpus or package');
    assert(observation.requestSha256 === entry.requestSha256 && observation.kind === entry.kind &&
      (entry.kind === 'observed' || entry.kind === 'capability-unavailable' || entry.kind === 'harness-failure'),
    'Foreign retained workload observation');
    assert(entry.kind === 'observed' || observation.currentness === undefined, 'A refused workload cannot supply counts');
    let rejectedSha256: string | null = null;
    if (observation.rejectedCurrentness !== undefined) {
      const rejected = object(observation.rejectedCurrentness);
      assert(entry.kind === 'harness-failure' && rejected.path === 'rejected-currentness.json',
        'Unexpected rejected currentness member');
      rejectedSha256 = pin(rejected.sha256);
      const raw = await originalJson(root, join(scope, 'rejected-currentness.json'), rejectedSha256);
      assert(raw.kind === 'ordinary-workload-currentness-refused' && raw.requestSha256 === entry.requestSha256,
        'Foreign rejected currentness workload');
    }
    const currentness = entry.kind === 'observed'
      ? await readCurrentness(join(root, scope), pin(entry.requestSha256), observation, request.id === currentnessSelectOne) : null;
    records.push({id: request.id, profile: request.profile, facade: request.facade, observation: entry.kind,
      requestSha256: entry.requestSha256, observationSha256: entry.sha256,
      currentness: currentness?.complete ? 'complete' : currentness ? 'partial' : 'unavailable',
      evidence: currentness, rejectedSha256});
  }
  return {source, receiptSha256, corpusSha256: workload.corpusSha256, records};
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const [directory, digest, ...extra] = process.argv.slice(2);
  assert(directory && digest && extra.length === 0, 'Expected the retained ordinary directory and original receipt SHA-256');
  console.log(JSON.stringify(await verifyRetainedOrdinaryCurrentness(directory, digest), null, 2));
}
