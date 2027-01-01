import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, mkdir, readFile, rm, unlink, writeFile} from 'node:fs/promises';
import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createCaptureSink} from '../../examples/infer-evaluation/capture-sink.mjs';
import {checkResolvedEvidence, checkModelCaptureCorrespondence} from '../../examples/infer-evaluation/evidence-reference.mjs';
import {runEvaluatorProcess} from '../../examples/infer-evaluation/evaluator-process.mjs';
import {compareSourceInstructions, sourceEvaluationCases} from '../../examples/infer-evaluation/compare-source-instructions.mjs';
import {instructionCandidate, evaluationValueCid} from '../../examples/infer-evaluation/evaluate.mjs';
import {readOriginalModelCalls, readRunSourceCustody} from '../../scripts/fixtures/committed-model-settlement.fixture.mjs';

const runtime = process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS === undefined ? undefined :
  JSON.parse(await readFile(process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS, 'utf8'));
if (runtime === undefined) await (await import('./fixtures/source-node-client.mjs')).prepareSourceNodeClient({assemble: true, includeOtel: true});
const {expectedItems, instructionsA, instructionsB, unchangedInstructions} =
  await import(runtime?.sourceInferFixture ?? '../../scripts/fixtures/source-multi-infer-evidence.mjs');
const worker = fileURLToPath(new URL('./source-multi-infer-evidence-worker.fixture.mjs', import.meta.url));
async function executeHost(root, transport, scenario = 'unicode', observationMode = 'disabled', phase = 'complete', expectedCode = 0, inputShape) {
  const args = [worker, root, transport, scenario, observationMode, phase];
  if (inputShape !== undefined) args.push(inputShape);
  const child = spawn(process.execPath, args, {stdio: ['ignore', 'pipe', 'pipe']});
  let output = '', bytes = 0, exceeded = false;
  const collect = chunk => {
    bytes += chunk.length;
    if (bytes > 65536) {exceeded = true; child.kill('SIGTERM');}
    else output += chunk.toString();
  };
  child.stdout.on('data', collect); child.stderr.on('data', collect);
  let expired = false;
  const timer = setTimeout(() => {expired = true; child.kill('SIGTERM');}, 90000);
  const hardStop = setTimeout(() => child.kill('SIGKILL'), 95000);
  try {
    const exit = await new Promise((resolve, reject) => {
      child.once('error', reject);
      child.once('close', (code, signal) => resolve({code, signal}));
    });
    assert.equal(expired, false, output);
    assert.equal(exceeded, false, output);
    assert.deepEqual(exit, {code: expectedCode, signal: null}, output);
    return child.pid;
  } finally {clearTimeout(timer); clearTimeout(hardStop);}
}

function matchOriginalProviderSend(calls, slotCid, facts) {
  const matches = calls.filter(call => call.providerRequestId !== undefined
    ? call.providerRequestId === facts.validation.evidence.provider_request_id
    : call.slotCid === slotCid);
  assert.equal(matches.length, 1);
  const [sent] = matches;
  assert.deepEqual(sent.key, facts.typedInput.key);
  assert.equal(sent.taskCid, facts.typedInput.model_task_contract_cid);
  if (sent.providerRequestId === undefined) {
    assert.equal(sent.semanticRequestCid, facts.typedInput.semantic_request_cid);
  }
  assert.deepEqual(facts.renderedInput, {instructions: sent.instructions, text: sent.text});
  return sent;
}

function fileModelScopeOriginals(path, definitionCid, count = 2) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    const selected = database.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const index = selected.get('client_model_call_scopes', definitionCid);
    assert.equal(index?.revision, count - 1);
    const locations = Buffer.from(index.body).toString('ascii').match(/sha256:[a-f0-9]{64}/gu);
    assert.equal(locations?.length, count * 2);
    assert.equal(new Set(locations).size, count * 2);
    const entriesInScope = database.prepare(`SELECT count(*) AS count FROM actql_records AS ordinal
      JOIN actql_records AS entry ON entry.record_key = CAST(ordinal.body AS TEXT)
      WHERE ordinal.namespace = 'client_model_call_ordinals' AND ordinal.record_key LIKE ?
      AND entry.namespace = 'client_model_call_originals'
      AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?`);
    const settlementsInScope = database.prepare(`SELECT count(*) AS count FROM actql_records
      WHERE namespace = 'client_model_call_settlements'
      AND json_extract(CAST(body AS TEXT), '$.scope_cid') = ?
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?`);
    const scopes = [];
    for (let index = 0; index < locations.length; index += 2) {
      const [scope, input] = locations.slice(index, index + 2);
      assert.equal(selected.get('model_evidence_custody', `captured-input:${definitionCid}:${input}`)?.revision, 0);
      const empty = selected.get('client_model_empty_scope_originals', `${definitionCid}:${scope}`);
      if (empty !== undefined) {
        assert.equal(empty.revision, 0);
        assert.equal(Buffer.from(empty.body).toString('utf8'), input);
      }
      scopes.push({
        scope,
        input,
        empty: empty !== undefined,
        entries: entriesInScope.get(`${scope}:%`, definitionCid).count,
        settlements: settlementsInScope.get(scope, definitionCid).count,
      });
    }
    const sources = readRunSourceCustody(database, definitionCid).filter(({holding, capacity}) => {
      if (holding === undefined && capacity === undefined) return false;
      assert(typeof holding?.bytes === 'number' && holding.bytes > 0);
      assert.deepEqual({...capacity}, {bytes: holding.bytes, objects: 1});
      return true;
    }).length;
    return {sources, scopes};
  } finally {database.close();}
}

test('public File INFER retains the empty original and one Source receipt across both decisions',
  {skip: runtime === undefined, timeout: 360000}, async t => {
    for (const [transport, approval] of [['local', false], ['https', true]]) {
      await t.test(transport, {timeout: 180000}, async t => {
        const root = await mkdtemp(join(tmpdir(), 'actql-source-empty-first-'));
        let complete = false;
        t.after(async () => {
          if (complete && !runtime.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
            await rm(root, {recursive: true, force: true});
          } else t.diagnostic(`Retained empty-first Model Run: ${root}`);
        });
        const read = async name => JSON.parse(await readFile(join(root, name + '.json'), 'utf8'));
        const execute = (phase, exit = 0) => executeHost(root, transport, 'unicode', 'disabled', phase, exit, 'empty-first');
        const journal = join(root, 'host', 'state', 'client.sqlite3');
        const first = await execute(approval ? 'stop-second-adopted' : 'complete', approval ? 77 : 0);
        const ref = await read('run-ref');
        let restored = first;
        let waiting;
        if (approval) {
          const stopped = await read('stop');
          assert.equal(stopped.pid, first);
          assert.equal(stopped.sourceCalls, 1);
          assert.deepEqual(stopped.calls, []);
          waiting = fileModelScopeOriginals(journal, ref.runDefinitionCid);
          assert.equal(waiting.sources, 1);
          assert(waiting.scopes.every(scope => scope.entries === 0 && scope.settlements === 0));
          assert.equal(waiting.scopes.filter(scope => scope.empty).length, 1);
          restored = await execute('approve-second-adopted');
          assert.notEqual(restored, first);
        }
        const completed = await read('empty-first-result');
        assert.equal(completed.pid, restored);
        assert.deepEqual(completed.ref, ref);
        assert.equal(completed.sourceCalls, 1);
        assert.equal(completed.calls.length, 2);
        const saved = fileModelScopeOriginals(journal, ref.runDefinitionCid);
        assert.deepEqual(saved.scopes.map(scope => [scope.entries, scope.settlements, scope.empty]).sort(),
          [[0, 0, true], [2, 2, false]]);
        if (waiting !== undefined) {
          assert.deepEqual(saved.scopes.map(({scope, input}) => [scope, input]),
            waiting.scopes.map(({scope, input}) => [scope, input]));
        }
        const readCold = async () => {
          const pid = await execute('read-empty-first-adopted');
          assert.notEqual(pid, first);
          assert.notEqual(pid, restored);
          const cold = await read('empty-first-cold');
          assert.equal(cold.pid, pid);
          assert.deepEqual(cold.ref, ref);
          assert.equal(cold.sourceCalls, 1);
          assert.deepEqual(cold.calls, completed.calls);
          assert.equal(cold.physicalStop, 'confirmed');
          assert.deepEqual(fileModelScopeOriginals(journal, ref.runDefinitionCid), {sources: 0, scopes: saved.scopes});
          return cold;
        };
        const cold = await readCold();
        if (!approval) {
          await writeFile(join(root, 'empty-first-first-cold.json'), JSON.stringify(cold));
          assert.notEqual((await readCold()).pid, cold.pid);
        }
        complete = true;
      });
    }
  });

test('public HTTPS resumes both approvals through the same empty middle File INFER original',
  {skip: runtime === undefined, timeout: 360000}, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-source-empty-middle-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
        await rm(root, {recursive: true, force: true});
      } else t.diagnostic(`Retained empty-middle Model Run: ${root}`);
    });
    const read = async name => JSON.parse(await readFile(join(root, name + '.json'), 'utf8'));
    const execute = (phase, exit = 0) => executeHost(root, 'https', 'unicode', 'disabled', phase, exit, 'empty-middle');
    const scopesByCid = scopes => new Map(scopes.map(original => [original.scope, original]));
    const journal = join(root, 'host', 'state', 'client.sqlite3');
    const first = await execute('stop-second-adopted', 77);
    const ref = await read('run-ref');
    const stopped = await read('stop');
    assert.equal(stopped.pid, first);
    assert.equal(stopped.sourceCalls, 1);
    assert.deepEqual(stopped.calls, []);
    const initial = fileModelScopeOriginals(journal, ref.runDefinitionCid, 1);
    assert.deepEqual(initial.scopes.map(({entries, settlements, empty}) => [entries, settlements, empty]),
      [[0, 0, false]]);

    const resumed = await execute('approve-before-empty-middle-adopted', 77);
    const second = await read('stop');
    assert.equal(second.pid, resumed);
    assert.notEqual(second.summary.checkpointCid, stopped.summary.checkpointCid);
    assert.equal(second.sourceCalls, 1);
    assert.equal(second.calls.length, 2);
    const waiting = fileModelScopeOriginals(journal, ref.runDefinitionCid, 3);
    assert.equal(initial.sources, 1);
    assert.equal(waiting.sources, 1);
    const firstScope = initial.scopes[0];
    const expectedScopes = scopesByCid(waiting.scopes);
    assert.deepEqual(expectedScopes.get(firstScope.scope), {...firstScope, entries: 2, settlements: 2});
    const emptyScopes = waiting.scopes.filter(original => original.empty);
    assert.equal(emptyScopes.length, 1);
    const [emptyScope] = emptyScopes;
    assert.deepEqual([emptyScope.entries, emptyScope.settlements], [0, 0]);
    const lastScopes = waiting.scopes.filter(original =>
      original.scope !== firstScope.scope && original.scope !== emptyScope.scope);
    assert.equal(lastScopes.length, 1);
    const [lastScope] = lastScopes;
    assert.deepEqual([lastScope.entries, lastScope.settlements, lastScope.empty], [0, 0, false]);

    const approved = await execute('approve-second-adopted');
    const result = await read('empty-middle-result');
    assert.equal(result.pid, approved);
    assert.deepEqual(result.ref, ref);
    assert.equal(result.sourceCalls, 1);
    assert.equal(result.calls.length, 4);
    assert.deepEqual(result.calls.slice(0, 2), second.calls);
    const saved = fileModelScopeOriginals(journal, ref.runDefinitionCid, 3);
    const savedScopes = scopesByCid(saved.scopes);
    expectedScopes.set(lastScope.scope, {...lastScope, entries: 2, settlements: 2});
    assert.deepEqual(savedScopes, expectedScopes);

    const cold = await execute('read-empty-first-adopted');
    const observed = await read('empty-middle-cold');
    assert.equal(new Set([first, resumed, approved, cold]).size, 4);
    assert.equal(observed.pid, cold);
    assert.deepEqual(observed.ref, ref);
    assert.equal(observed.sourceCalls, 1);
    assert.deepEqual(observed.calls, result.calls);
    const coldOriginals = fileModelScopeOriginals(journal, ref.runDefinitionCid, 3);
    assert.equal(observed.physicalStop, 'confirmed');
    assert.equal(coldOriginals.sources, 0);
    assert.deepEqual(scopesByCid(coldOriginals.scopes), savedScopes);
    complete = true;
  });

async function evaluateOriginalInventory(sink, saved) {
  const associations = [], attempts = new Set(), evaluatorPids = new Set();
  const slotsBySend = new Map();
  for (const target of ['second_assessment', 'first_assessment']) {
    const receipt = await sink.lookup(saved.subject, target);
    assert.equal(receipt.manifest.status, 'complete');
    assert.equal(receipt.manifest.items.length, 2);
    for (const item of [...receipt.manifest.items].reverse()) {
      const job = {subject: saved.subject, evidence: {...receipt.manifest, ...item},
        caseId: `${target}-${item.modelCallSlotCid}`, expected: 'low', role: 'selection',
        deadline: Date.now() + 10000};
      const reply = await sink.withEvaluatorEvidence({subject: saved.subject,
        attemptCid: item.attemptCid, references: item.references}, async resolvedEvidence => {
        const facts = checkModelCaptureCorrespondence(job, checkResolvedEvidence(job, resolvedEvidence));
        const sent = matchOriginalProviderSend(saved.calls, item.modelCallSlotCid, facts);
        slotsBySend.set(sent, item.modelCallSlotCid);
        associations.push({target, key: facts.typedInput.key,
          keyContracts: facts.typedInput.key_contracts, text: facts.typedInput.inputs.text});
        attempts.add(item.attemptCid);
        assert.equal(JSON.parse(item.references.typedInput.policy.wire).unknown_provenance, true);
        assert.deepEqual(JSON.parse(item.references.typedInput.policy.wire).source_data_policy_cids,
          [saved.originalSourcePolicy]);
        return runEvaluatorProcess({job, resolvedEvidence, deadline: job.deadline,
          onProcess(pid) {assert.notEqual(pid, process.pid); evaluatorPids.add(pid);}});
      });
      assert.equal(reply.score, 1);
    }
  }
  associations.sort((a, b) => a.target.localeCompare(b.target) || a.key[0] - b.key[0]);
  assert.deepEqual(associations, expectedItems);
  assert.equal(attempts.size, 4);
  assert.equal(sink.pendingBytes(), 0);
  assert.equal(sink.cleanupPending(), false);
  assert.equal(evaluatorPids.size, 4);
  const originalSlots = saved.calls.slice(0, 2).map(call => slotsBySend.get(call));
  assert.equal(new Set(originalSlots).size, 2);
  assert(originalSlots.every(Boolean));
  return {associations, evaluatorPids: [...evaluatorPids], originalSlots};
}

function originalModelCallCounts(database, runDefinitionCid) {
  const journal = new DatabaseSync(database, {readOnly: true});
  try {
    return journal.prepare(`SELECT
      count(CASE WHEN namespace = 'client_model_call_originals' THEN 1 END) AS entries,
      count(CASE WHEN namespace = 'client_model_call_settlements' THEN 1 END) AS settlements
      FROM actql_records WHERE namespace IN ('client_model_call_originals', 'client_model_call_settlements')
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?`).get(runDefinitionCid);
  } finally {journal.close();}
}

async function recordInterruptedAcceptance({transport, boundary, root, firstPid, restoredPid, saved, evaluated, cold}) {
  if (runtime === undefined) return;
  assert.equal(saved.revision, runtime.revision);
  await writeFile(join(runtime.evidenceDirectory, `source-recovery-${transport}-${boundary}.json`),
    JSON.stringify({revision: runtime.revision, transport, boundary, root, firstPid, restoredPid,
      ref: saved.ref, status: saved.terminal.status, sourceCalls: saved.sourceCalls,
      providerCalls: saved.calls.length, originalSlots: evaluated.originalSlots,
      columns: saved.description.columns,
      ...(cold === undefined ? {} : {coldPid: cold.pid}),
      restoredItems: evaluated.associations, evaluatorPids: evaluated.evaluatorPids,
      observationMode: saved.observationMode, otlpRequests: saved.otlpRequests, complete: true}, null, 2) + '\n');
}

for (const [boundary, entries, settlements] of [['entry', 0, 0], ['settlement', 1, 0], ['successor', 3, 2]]) {
  test(`public Local preserves original Model recovery at the ${boundary} cut with optional Evidence`,
    {timeout: 180000}, async t => {
      assert(runtime, 'The Source and both Models must use the adopted installation');
      const recovery = [];
      for (const capture of ['plain', 'capture']) {
        const root = await mkdtemp(join(tmpdir(), 'actql-preflight-model-recovery-'));
        let complete = false;
        t.after(async () => {
          if (complete && !runtime.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
            await rm(root, {recursive: true, force: true});
          } else t.diagnostic(`Retained preflight recovery Run: ${root}`);
        });
        const shape = `${boundary}-${capture}`;
        const firstPid = await executeHost(root, 'local', 'unicode', 'disabled', 'stop-preflight-adopted', 77, shape);
        const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
        const definition = stopped.detail.runDefinitionCid;
        const journal = join(root, 'host', 'state', 'client.sqlite3');
        const readIndex = () => {
          const database = new DatabaseSync(journal, {readOnly: true});
          try {
            return database.prepare(`SELECT revision, body FROM actql_records
              WHERE namespace = 'client_model_call_scopes' AND record_key = ?`).get(definition);
          } finally {database.close();}
        };
        const index = readIndex();
        assert.equal((index?.revision ?? -1) + 1, (settlements > 0 ? 1 : 0) + (capture === 'capture' ? 1 : 0));
        assert.equal(stopped.calls.length, entries);
        assert.deepEqual({...originalModelCallCounts(journal, definition)}, {entries, settlements});
        const recoveredPid = await executeHost(root, 'local', 'unicode', 'disabled', 'recover-preflight-adopted', 0, shape);
        const saved = JSON.parse(await readFile(join(root, 'preflight-recovery.json'), 'utf8'));
        assert.notEqual(firstPid, recoveredPid);
        assert.equal(saved.pid, recoveredPid);
        assert.equal(saved.status, 'needs_reconciliation');
        assert.deepEqual(readIndex(), index);
        assert.deepEqual({...originalModelCallCounts(journal, definition)}, {entries, settlements});
        const providerLog = await readFile(join(root, 'provider-calls.jsonl'), 'utf8').catch(error => {
          if (error.code !== 'ENOENT') throw error;
          return '';
        });
        const providerCalls = providerLog.trim().split('\n').filter(Boolean).map(JSON.parse);
        assert.deepEqual(providerCalls, stopped.calls);
        recovery.push(saved.physicalStop);
        complete = true;
      }
      assert.equal(recovery[0], recovery[1]);
    });
}

test('public Local observes the same accepted Model cancellation with optional unsettled Evidence',
  {timeout: 180000}, async t => {
    assert(runtime, 'The Source and both Models must use the adopted installation');
    const statuses = [];
    for (const capture of ['plain', 'capture']) {
      const root = await mkdtemp(join(tmpdir(), 'actql-preflight-model-recovery-'));
      let complete = false;
      t.after(async () => {
        if (complete && !runtime.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
          await rm(root, {recursive: true, force: true});
        } else t.diagnostic(`Retained cancelled Model Run: ${root}`);
      });
      const shape = `cancellation-${capture}`;
      const firstPid = await executeHost(root, 'local', 'unicode', 'disabled',
        'stop-preflight-cancellation', 77, shape);
      const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
      const reference = JSON.parse(await readFile(join(root, 'run-ref.json'), 'utf8'));
      const definition = stopped.detail.runDefinitionCid;
      const journalPath = join(root, 'host', 'state', 'client.sqlite3');
      assert.equal(stopped.pid, firstPid);
      assert.equal(stopped.calls.length, 1);
      assert.equal(stopped.sourceCalls, 1);
      const original = readOriginalModelCalls(journalPath, definition, 2, capture === 'plain');
      assert.equal(original.runId, stopped.runId);
      assert.deepEqual(original.calls.map(call => call.kind), ['unknown', 'unsent']);
      assert.deepEqual({...originalModelCallCounts(journalPath, definition)}, {entries: 1, settlements: 0});
      const readCut = () => {
        const database = new DatabaseSync(journalPath, {readOnly: true});
        try {
          const run = database.prepare(`SELECT revision, body FROM actql_records WHERE namespace = 'client_runs'
            AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(definition);
          const {cancellation_head: head} = JSON.parse(Buffer.from(run.body).toString('utf8'));
          const accepted = database.prepare(`SELECT revision, body FROM actql_records WHERE namespace = 'client_cancellations'
            AND record_key = ? AND json_extract(CAST(body AS TEXT), '$.action') = 'accepted'`).get(head.record_key);
          const digest = bytes => createHash('sha256').update(bytes).digest('hex');
          return {run: [run.revision, digest(run.body)], accepted: [accepted.revision, digest(accepted.body)]};
        } finally {database.close();}
      };
      const cut = readCut();
      assert.equal(cut.run[0], stopped.revision);
      const observedPid = await executeHost(root, 'local', 'unicode', 'disabled',
        'read-preflight-cancellation', 0, shape);
      const observed = JSON.parse(await readFile(join(root, 'preflight-recovery.json'), 'utf8'));
      assert.notEqual(observedPid, firstPid);
      assert.equal(observed.pid, observedPid);
      assert.deepEqual(observed.ref, reference);
      assert.equal(observed.terminal.run_id, stopped.runId);
      assert.equal(observed.terminal.control.cancellation_requested, true);
      assert.equal(observed.terminal.control.physical_stop, 'unknown');
      assert.equal(observed.terminal.result_available, false);
      assert.deepEqual(readCut(), cut);
      assert.deepEqual(readOriginalModelCalls(journalPath, definition, 2, capture === 'plain'), original);
      assert.deepEqual({...originalModelCallCounts(journalPath, definition)}, {entries: 1, settlements: 0});
      statuses.push(observed.terminal.status);
      complete = true;
    }
    assert.equal(statuses[0], statuses[1]);
  });

test('public Local requests separate Evidence permission when a resumed successor changes kind',
  {timeout: 180000}, async t => {
    assert(runtime, 'The Source and both Models must use the adopted installation');
    const root = await mkdtemp(join(tmpdir(), 'actql-preflight-model-recovery-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
        await rm(root, {recursive: true, force: true});
      } else t.diagnostic(`Retained Evidence kind change Run: ${root}`);
    });
    const shape = 'successor-entry-capture';
    const stopPid = await executeHost(root, 'local', 'unicode', 'disabled',
      'stop-preflight-adopted', 77, shape);
    const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    const definition = stopped.detail.runDefinitionCid;
    const journal = join(root, 'host', 'state', 'client.sqlite3');
    assert.equal(stopped.pid, stopPid);
    assert.equal(stopped.calls.length, 2);
    assert.equal(stopped.sourceCalls, 1);
    assert.deepEqual({...originalModelCallCounts(journal, definition)}, {entries: 2, settlements: 2});
    assert.equal(stopped.captureScopes.length, 1);
    const [allowed] = stopped.captureScopes;
    assert.equal(allowed.kind, 'full');
    assert.equal(allowed.target, 'second_assessment');
    assert.equal(allowed.maxCalls, 2);

    const resumedPid = await executeHost(root, 'local', 'unicode', 'disabled',
      'resume-first-saved-adopted', 0, shape);
    const resumed = JSON.parse(await readFile(join(root, 'recovery.json'), 'utf8'));
    assert.notEqual(resumedPid, stopPid);
    assert.equal(resumed.ref.runDefinitionCid, definition);
    assert.equal(resumed.terminal.run_id, stopped.runId);
    assert.equal(resumed.terminal.status, 'succeeded');
    assert.equal(resumed.terminal.control.physical_stop, 'confirmed');
    assert.equal(resumed.sourceCalls, 1);
    assert.equal(resumed.calls.length, 4);
    assert.deepEqual(resumed.calls.slice(0, 2), stopped.calls);
    assert.deepEqual(resumed.captureScopes, [{...allowed, kind: 'typed-input'}]);
    assert.equal(resumed.sinkCaptureCalls, 0);
    assert.deepEqual(resumed.manifests.map(receipt => receipt.target), [allowed.target]);
    const {manifest} = resumed.manifests[0];
    assert.equal(manifest.kind, 'typed-input');
    assert.equal(manifest.status, 'incomplete');
    assert.equal(manifest.reason, 'EvidenceReadDenied');
    assert.deepEqual(manifest.items.map(item => item.modelCallSlotCid), allowed.slots);
    assert(manifest.items.every(item => item.references === undefined));
    assert.deepEqual({...originalModelCallCounts(journal, definition)}, {entries: 4, settlements: 4});
    complete = true;
  });

for (const capped of [false, true]) {
  const title = capped
    ? 'public Local keeps the settled predecessor within its originally authorized Evidence bytes'
    : 'public Local records a selected settled predecessor once when only its sibling starts';
  test(title, {timeout: 180000}, async t => {
    assert(runtime, 'The Source and both Models must use the adopted installation');
    const root = await mkdtemp(join(tmpdir(), 'actql-settled-predecessor-evidence-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
        await rm(root, {recursive: true, force: true});
      } else t.diagnostic(`Retained predecessor Evidence Run: ${root}`);
    });
    const shape = capped ? 'first-evidence-cap' : 'first-evidence-only';
    const firstPid = await executeHost(root, 'local', 'unicode', 'disabled',
      'stop-first-saved-adopted', 77, shape);
    const original = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    if (capped) assert.deepEqual(original.captureLimits, [{target: 'first_assessment', maxBytes: 4096}]);
    const restoredPid = await executeHost(root, 'local', 'unicode', 'disabled',
      'resume-first-saved-adopted', 0, shape);
    const restored = JSON.parse(await readFile(join(root, 'recovery.json'), 'utf8'));
    assert.equal(restored.ref.runDefinitionCid, original.detail.runDefinitionCid);
    assert.equal(restored.terminal.run_id, original.runId);
    assert.equal(restored.sourceCalls, 1);
    assert.deepEqual(restored.calls.slice(0, 2), original.calls);
    assert.deepEqual(restored.manifests.map(receipt => receipt.target), ['first_assessment']);
    const {manifest} = restored.manifests[0];
    assert.equal(manifest.items.length, 2);
    if (capped) {
      assert.equal(manifest.status, 'incomplete');
      assert.equal(manifest.reason, 'EvaluationBudgetExceeded');
      assert(manifest.items.every(item => item.references === undefined));
      assert.deepEqual(restored.captureScopes, []);
      assert.equal(restored.sinkCaptureCalls, 0);
    } else assert.equal(manifest.status, 'complete');
    const journal = join(root, 'host', 'state', 'client.sqlite3');
    const counts = originalModelCallCounts(journal, restored.ref.runDefinitionCid);
    assert.deepEqual({...counts}, {entries: 4, settlements: 4});
    const coldPid = await executeHost(root, 'local', 'unicode', 'disabled',
      'read-first-saved-adopted', 0, shape);
    assert.equal(new Set([firstPid, restoredPid, coldPid]).size, 3);
    const cold = JSON.parse(await readFile(join(root, 'first-saved-cold.json'), 'utf8'));
    assert.deepEqual(cold.ref, restored.ref);
    assert.deepEqual(cold.calls, restored.calls);
    assert.deepEqual(originalModelCallCounts(journal, restored.ref.runDefinitionCid), counts);
    complete = true;
  });
}

for (const transport of ['local', 'https']) {
  test(`public ${transport} restores original approval materials for the second Source-backed INFER`, {timeout: 180000}, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-source-multi-infer-approval-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime?.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') await rm(root, {recursive: true, force: true});
      else t.diagnostic(`Retained Model approval Run: ${root}`);
    });
    const firstPid = await executeHost(root, transport, 'unicode', 'disabled',
      runtime === undefined ? 'stop-second-waiting' : 'stop-second-adopted', 77);
    const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    assert.equal(stopped.pid, firstPid);
    assert.equal(stopped.boundary, 'infer_waiting_checkpoint');
    assert.equal(stopped.calls.length, 2);
    assert.equal(stopped.sourceCalls, 1);
    assert.deepEqual(stopped.calls.map(call => call.instructions), ['Return the original text.', 'Return the original text.']);
    const originalRef = JSON.parse(await readFile(join(root, 'run-ref.json'), 'utf8'));
    const restoredPid = await executeHost(root, transport, 'unicode', 'disabled',
      runtime === undefined ? 'approve-second' : 'approve-second-adopted');
    assert.notEqual(firstPid, restoredPid);
    const saved = JSON.parse(await readFile(join(root, 'recovery.json'), 'utf8'));
    assert.deepEqual(saved.ref, originalRef);
    assert.equal(saved.terminal.status, 'succeeded');
    assert.equal(saved.sourceCalls, 1);
    assert.equal(saved.calls.length, 4);
    assert.deepEqual(saved.calls.slice(0, 2), stopped.calls);
    const sink = await createCaptureSink({directory: join(root, 'evidence'),
      destination: 'local:source-multi-infer-evaluator', maxBytes: 131072,
      maxPendingBytes: 1048576, retentionMs: 300000, authorize: () => true});
    const evaluated = await evaluateOriginalInventory(sink, saved);
    await recordInterruptedAcceptance({transport, boundary: 'second-approval', root,
      firstPid, restoredPid, saved, evaluated});
    complete = true;
  });

  test(`public ${transport} resumes the original two-INFER Run after the first response set is saved`, {timeout: 180000}, async t => {
    assert(runtime, 'The Source and both Models must use the adopted installation');
    const root = await mkdtemp(join(tmpdir(), 'actql-source-multi-infer-recovery-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime?.preserveArtifacts && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') await rm(root, {recursive: true, force: true});
      else t.diagnostic(`Retained interrupted Run: ${root}`);
    });
    const firstPid = await executeHost(root, transport, 'unicode', 'disabled', 'stop-first-saved-adopted', 77);
    const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    assert.equal(stopped.pid, firstPid);
    assert.equal(stopped.boundary, 'infer_model_settlement_committed');
    assert.equal(stopped.calls.length, 2);
    assert.equal(stopped.sourceCalls, 1);
    assert.deepEqual(stopped.calls.map(call => call.instructions), ['Return the original text.', 'Return the original text.']);
    const journal = join(root, 'host', 'state', 'client.sqlite3');
    const original = readOriginalModelCalls(journal, stopped.detail.runDefinitionCid, 2);
    assert.equal(original.runId, stopped.runId);
    assert.deepEqual(original.calls.map(call => call.kind), ['saved', 'saved']);
    assert.equal(original.calls[1].attemptCid, stopped.detail.attemptCid);
    const restoredPid = await executeHost(root, transport, 'unicode', 'disabled', 'resume-first-saved-adopted');
    assert.notEqual(firstPid, restoredPid);
    const restored = JSON.parse(await readFile(join(root, 'recovery.json'), 'utf8'));
    assert.equal(restored.ref.runDefinitionCid, stopped.detail.runDefinitionCid);
    assert.equal(restored.terminal.run_id, stopped.runId);
    assert.equal(restored.terminal.status, 'succeeded');
    assert.equal(restored.sourceCalls, 1);
    assert.equal(restored.calls.length, 4);
    assert.deepEqual(restored.calls.slice(0, 2), stopped.calls);
    assert.equal(new Set(restored.calls.map(call => call.providerRequestId)).size, 4);
    assert(restored.calls.slice(2).every(call => call.taskCid === restored.modelTaskCids[1]));
    assert.equal(restored.manifests.length, 2);
    assert(restored.manifests.every(receipt => receipt.manifest.status === 'complete' && receipt.manifest.items.length === 2));
    const sink = await createCaptureSink({directory: join(root, 'evidence'),
      destination: 'local:source-multi-infer-evaluator', maxBytes: 131072,
      maxPendingBytes: 1048576, retentionMs: 300000, authorize: () => true});
    const evaluated = await evaluateOriginalInventory(sink, restored);
    assert.equal((await readFile(join(root, 'provider-calls.jsonl'), 'utf8')).trim().split('\n').length, 4);
    const counts = originalModelCallCounts(journal, restored.ref.runDefinitionCid);
    assert.equal(counts.entries, 4);
    assert.equal(counts.settlements, 4);
    const coldPid = await executeHost(root, transport, 'unicode', 'disabled', 'read-first-saved-adopted');
    assert.deepEqual(originalModelCallCounts(journal, restored.ref.runDefinitionCid), counts);
    const cold = JSON.parse(await readFile(join(root, 'first-saved-cold.json'), 'utf8'));
    assert.equal(cold.pid, coldPid);
    assert.equal(new Set([firstPid, restoredPid, coldPid]).size, 3);
    assert.deepEqual(cold.ref, restored.ref);
    assert.equal(cold.terminal.run_id, stopped.runId);
    assert.deepEqual(cold.description.columns, restored.description.columns);
    assert.deepEqual(cold.calls, restored.calls);
    assert.equal(cold.sourceCalls, 1);
    await recordInterruptedAcceptance({transport, boundary: 'first-saved', root,
      firstPid, restoredPid, saved: restored, evaluated, cold});
    complete = true;
  });
}

for (const transport of ['local', 'https']) {
  test(`public ${transport} restores two Source-backed INFER Evidence inventories after Host process exit`, {timeout: 120000}, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-source-multi-infer-evidence-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime?.preserveArtifacts) await rm(root, {recursive: true, force: true});
      else console.error(JSON.stringify({retainedSourceMultiInferEvidence: root}));
    });
    const hostPid = await executeHost(root, transport);
    const saved = JSON.parse(await readFile(join(root, 'recovery.json'), 'utf8'));
    assert.equal(saved.pid, hostPid);
    assert.notEqual(hostPid, process.pid);
    assert.equal(saved.sourceCalls, 1);
    assert.equal(saved.calls.length, 4);
    assert.equal(saved.terminal.status, 'succeeded');
    const {subject} = saved;
    const destination = 'local:source-multi-infer-evaluator';
    let readAllowed = true, sendAllowed = true, at = Date.now();
    let fullEvidencePassed = false;
    await t.test('evaluates the original full inventory in separate processes', async () => {
      // This process receives saved references only: it has no Source session,
      // Model provider, execution owner or replay/send callback.
      const sink = await createCaptureSink({directory: join(root, 'evidence'), destination,
        maxBytes: 131072, maxPendingBytes: 1048576, retentionMs: 300000,
        now: () => at,
        authorize: facts => readAllowed && facts.destination === destination &&
          (facts.purpose !== 'external_evaluation' || sendAllowed)});
      // Reuse the same identity and reversed-delivery checks after either
      // completed-Run restoration or interrupted original-Run continuation.
      const {associations} = await evaluateOriginalInventory(sink, saved);
      if (runtime !== undefined) {
        for (const target of ['first_assessment', 'second_assessment']) {
          const scopes = saved.captureScopes.filter(scope => scope.target === target);
          const {manifest} = await sink.lookup(subject, target);
          assert.equal(scopes.length, 1);
          assert.equal(scopes[0].maxCalls, 2);
          assert.deepEqual(scopes[0].slots, manifest.items.map(item => item.modelCallSlotCid));
        }
      }
      const receipt = await sink.lookup(subject, 'first_assessment');
      const item = receipt.manifest.items[0];
      const request = {subject, attemptCid: item.attemptCid, references: item.references};
      let evaluatorCalls = 0;
      const forbidden = () => {evaluatorCalls++; assert.fail('unavailable Evidence reached the evaluator');};
      readAllowed = false;
      await assert.rejects(sink.withEvaluatorEvidence(request, forbidden), {code: 'EvidenceReadDenied'});
      readAllowed = true; sendAllowed = false;
      await assert.rejects(sink.withEvaluatorEvidence(request, forbidden), {code: 'EvidenceExternalSendDenied'});
      sendAllowed = true;
      await assert.rejects(sink.withEvaluatorEvidence({...request,
        attemptCid: receipt.manifest.items[1].attemptCid}, forbidden), {code: 'EvidenceSubjectMismatch'});
      await assert.rejects(sink.withEvaluatorEvidence({...request,
        subject: {...subject, runDefinitionCid: 'sha256:' + 'b'.repeat(64)}}, forbidden), {code: 'EvidenceSubjectMismatch'});
      const altered = structuredClone(request);
      altered.references.typedInput.content.cid = 'sha256:' + 'b'.repeat(64);
      await assert.rejects(sink.withEvaluatorEvidence(altered, forbidden), {code: 'InvalidEvidenceReference'});
      const limited = await createCaptureSink({directory: join(root, 'evidence'), destination,
        maxBytes: 131072, maxPendingBytes: 32768, maxRetainedBytes: 1048576,
        retentionMs: 300000, authorize: () => true});
      await assert.rejects(limited.withEvaluatorEvidence(request, forbidden), {code: 'EvaluationBudgetExceeded'});
      assert.equal(limited.pendingBytes(), 0);
      await sink.withEvaluatorEvidence(request, async resolvedEvidence => {
        await assert.rejects(runEvaluatorProcess({job: {subject, evidence: {...receipt.manifest, ...item},
          caseId: 'invalid-evaluator-input', expected: 'unsupported-rubric', role: 'selection'},
          resolvedEvidence, deadline: Date.now() + 10000}), {code: 'EvaluatorInfrastructureFailure'});
      });
      at += 300000;
      await assert.rejects(sink.withEvaluatorEvidence(request, forbidden), {code: 'EvidenceExpired'});
      at -= 300000;
      await unlink(join(root, 'evidence', item.references.typedOutput.evidenceRefCid.slice(7)));
      await assert.rejects(sink.withEvaluatorEvidence(request, forbidden), {code: 'EvidenceOriginalMissing'});
      assert.equal(evaluatorCalls, 0);
      assert.equal(sink.pendingBytes(), 0);
      assert.equal(sink.cleanupPending(), false);
      assert.deepEqual(JSON.parse(await readFile(join(root, 'recovery.json'), 'utf8')), saved);
      if (runtime) await writeFile(join(runtime.evidenceDirectory, `source-evidence-${transport}-disabled.json`),
        JSON.stringify({revision: runtime.revision, transport, root, hostPid,
          sourceCalls: saved.sourceCalls, providerCalls: saved.calls.length, restoredItems: associations,
          refusalChecks: ['read', 'external-send', 'foreign-attempt', 'foreign-run', 'tamper', 'budget', 'expiry', 'missing'],
          runStatus: saved.terminal.status, otlpRequests: saved.otlpRequests, complete: true}, null, 2) + '\n');
      fullEvidencePassed = true;
    });
    if (runtime === undefined) {
      complete = fullEvidencePassed;
      return;
    }
    await t.test('serial INFER refuses an unattested upstream Model Result before acquisition', async () => {
      const serial = JSON.parse(await readFile(join(root, 'serial-infer-refusal.json'), 'utf8'));
      assert.equal(serial.providerCalls, saved.calls.length);
      assert.equal(serial.sourceCalls, saved.sourceCalls);
      assert.deepEqual(serial.refusal, {code: 'SubmissionPreparationFailed',
        problem: 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN', classification: 'operation_failed'});
      complete = fullEvidencePassed;
    });
  });
}

for (const transport of ['local', 'https']) {
  test(`public ${transport} compares fresh two-INFER A/B Runs after process exit with real trace sampling zero`, {timeout: 180000}, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-source-infer-comparison-'));
    let complete = false;
    t.after(async () => {
      if (complete && !runtime?.preserveArtifacts) await rm(root, {recursive: true, force: true});
      else console.error(JSON.stringify({retainedSourceInferComparison: root}));
    });
    const candidates = [{id: 'A', target: 'first_assessment', instructions: instructionsA},
      {id: 'B', target: 'first_assessment', instructions: instructionsB}];
    assert.throws(() => instructionCandidate({...candidates[0], sourcePolicy: 'public'}, 'first_assessment'),
      {code: 'ForbiddenEvaluationEdit'});
    assert.throws(() => instructionCandidate({...candidates[0], target: 'second_assessment'}, 'first_assessment'),
      {code: 'ForbiddenEvaluationEdit'});
    const trials = [], evaluatorPids = new Set();
    const result = await compareSourceInstructions({candidates,
      async executeTrial({candidate, role}) {
        const scenario = role === 'final_test' ? 'final' : candidate.id;
        if (role === 'final_test') assert.equal(candidate.id, 'B', 'freeze the winner before the final input is submitted');
        const trialRoot = join(root, scenario); await mkdir(trialRoot);
        const pid = await executeHost(trialRoot, transport, scenario, 'sampling-zero');
        const saved = JSON.parse(await readFile(join(trialRoot, 'recovery.json'), 'utf8'));
        assert.equal(saved.pid, pid); assert.notEqual(pid, process.pid);
        assert.equal(saved.sourceCalls, 1); assert.equal(saved.calls.length, 4);
        assert.equal(saved.observationMode, 'sampling-zero'); assert.equal(saved.otlpRequests, 0);
        assert.equal(saved.terminal.status, 'succeeded');
        const sink = await createCaptureSink({directory: join(trialRoot, 'evidence'),
          destination: 'local:source-multi-infer-evaluator', maxBytes: 131072,
          maxPendingBytes: 1048576, retentionMs: 300000, authorize: () => true});
        const trial = {subject: saved.subject, sink, saved, candidate, role, trialRoot};
        trials.push(trial); return trial;
      },
      async collectEvidence(trial) {
        const items = [];
        // Independent two-item chunks, delivered in reverse target/call order.
        for (const target of ['second_assessment', 'first_assessment']) {
          const {manifest} = await trial.sink.lookup(trial.subject, target);
          assert.equal(manifest.status, 'complete'); assert.equal(manifest.items.length, 2);
          for (const original of [...manifest.items].reverse()) {
            const evidence = {...manifest, ...original,
              instructionCid: evaluationValueCid(target === 'first_assessment' ? trial.candidate.instructions : unchangedInstructions)};
            const request = {subject: trial.subject, attemptCid: original.attemptCid, references: original.references};
            const facts = await trial.sink.withEvaluatorEvidence(request, async resolved =>
              checkModelCaptureCorrespondence({subject: trial.subject, evidence},
                checkResolvedEvidence({subject: trial.subject, evidence}, resolved)));
            const entries = sourceEvaluationCases[trial.role === 'selection' ? 'selection' : 'final'];
            const entry = entries.find(entry => entry.key === facts.typedInput.key[0]);
            assert(entry); assert.deepEqual(facts.typedInput.key_contracts, [{type: 'number', nullable: false}]);
            assert.equal(facts.typedInput.inputs.text, entry.text);
            matchOriginalProviderSend(trial.saved.calls, original.modelCallSlotCid, facts);
            items.push({target, key: facts.typedInput.key, evidence});
          }
        }
        return items;
      },
      evaluate: ({trial, item, job}) => trial.sink.withEvaluatorEvidence({subject: trial.subject,
        attemptCid: item.evidence.attemptCid, references: item.evidence.references}, resolvedEvidence =>
        runEvaluatorProcess({job, resolvedEvidence, deadline: job.deadline,
          onProcess(pid) {assert.notEqual(pid, process.pid); evaluatorPids.add(pid);}})),
    });
    assert.equal(result.status, 'scored', JSON.stringify(result));
    assert.equal(result.selectedCandidate, 'B');
    const scores = candidate => result.records.filter(record => record.candidateId === candidate &&
      record.role === 'selection' && record.target === 'first_assessment')
      .sort((a, b) => a.key[0] - b.key[0]).map(record => record.score);
    assert.deepEqual(scores('A'), [0, 1]); assert.deepEqual(scores('B'), [1, 1]);
    assert(result.records.every(record => record.reason.length > 0));
    assert.equal(result.records.filter(record => record.role === 'final_test').length, 4);
    assert(result.records.filter(record => record.role === 'final_test').every(record => record.score === 1));
    assert.equal(result.used.trials, 3); assert.equal(result.used.providerCalls, 12);
    assert.equal(result.used.evaluatorCalls, 12); assert.equal(evaluatorPids.size, 12);
    assert.equal(new Set(trials.map(trial => trial.subject.runDefinitionCid)).size, 3);
    assert.notEqual(trials[0].saved.modelTaskCids[0], trials[1].saved.modelTaskCids[0]);
    assert.equal(trials[0].saved.modelTaskCids[1], trials[1].saved.modelTaskCids[1]);
    assert.equal(trials[0].saved.originalSourcePolicy, trials[1].saved.originalSourcePolicy);
    for (const trial of trials) {
      assert.equal(trial.sink.pendingBytes(), 0); assert.equal(trial.sink.cleanupPending(), false);
      assert.deepEqual(JSON.parse(await readFile(join(trial.trialRoot, 'recovery.json'), 'utf8')), trial.saved);
    }
    if (runtime) await writeFile(join(runtime.evidenceDirectory, `source-comparison-${transport}-sampling-zero.json`),
      JSON.stringify({revision: runtime.revision, transport, root, result, evaluatorPids: [...evaluatorPids],
        runs: trials.map(({saved}) => saved), complete: true}, null, 2) + '\n');
    complete = true;
  });
}
