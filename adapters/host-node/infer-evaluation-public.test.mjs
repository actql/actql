import assert from 'node:assert/strict';
import test, {after} from 'node:test';
import {mkdtemp, readFile, rm, unlink, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {createRequire, registerHooks} from 'node:module';
import {DatabaseSync as ObservedDatabaseSync, sqliteOpens} from './fixtures/sqlite-open-record.fixture.mjs';
import {createServer as httpServer} from 'node:http';
import {createServer as httpsServer} from 'node:https';
import {execFileSync, spawn} from 'node:child_process';
import {once} from 'node:events';
import {generateKeyPairSync, sign} from 'node:crypto';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {readCommittedModelRunState, readOriginalModelCalls} from '../../scripts/fixtures/committed-model-settlement.fixture.mjs';
import {packedInferHttpPeer} from '../../scripts/fixtures/packed-infer-http-peer.mjs';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {createCaptureSink} from '../../examples/infer-evaluation/capture-sink.mjs';
import {compareInstructions, evaluationValueCid} from '../../examples/infer-evaluation/evaluate.mjs';
import {runEvaluatorProcess} from '../../examples/infer-evaluation/evaluator-process.mjs';
import {checkResolvedEvidence, checkModelCaptureCorrespondence, evidenceParts} from '../../examples/infer-evaluation/evidence-reference.mjs';

const sqliteFixture = new URL('./fixtures/sqlite-open-record.fixture.mjs', import.meta.url).href;
const sqliteHook = registerHooks({
  resolve(specifier, context, next) {
    // ESM bindings come from the fixture, while require and getBuiltinModule
    // share the built-in exports object patched below.
    if (specifier === 'node:sqlite' && context.parentURL !== sqliteFixture &&
        context.conditions.includes('import')) return {url: sqliteFixture, shortCircuit: true};
    return next(specifier, context);
  },
});
const sqliteBuiltin = process.getBuiltinModule('node:sqlite');
const sqliteBuiltinDatabase = sqliteBuiltin.DatabaseSync;
sqliteBuiltin.DatabaseSync = ObservedDatabaseSync;
let sqliteWriteStarts = 0;
const sqliteExec = DatabaseSync.prototype.exec;
DatabaseSync.prototype.exec = function (sql) {
  if (/^BEGIN\s+IMMEDIATE\b/iu.test(sql)) sqliteWriteStarts++;
  return sqliteExec.call(this, sql);
};
after(() => {
  DatabaseSync.prototype.exec = sqliteExec;
  sqliteBuiltin.DatabaseSync = sqliteBuiltinDatabase;
  sqliteHook.deregister();
});

const runtime = process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS === undefined ? undefined :
  JSON.parse(await readFile(process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS, 'utf8'));
const {connect, signCheckpointAnswer} = runtime === undefined
  ? await (await import('./fixtures/source-node-client.mjs')).prepareSourceNodeClient({assemble: true, includeOtel: true, duckdb: false})
  : await import(runtime.client);
const {openInstalledRemoteHttpHost} = await import(runtime?.httpHost ?? '../../packages/local-node/http-host.mjs');
const {createNodeHostObservability} = await import(runtime?.observation ?? '../../packages/otel-node/index.mjs');
const {program, expected, canonical, cid} = await import(runtime?.inferFixture ?? '../../scripts/fixtures/installed-infer-fixture.mjs');
function adopt(directory, endpoint, mode, certificate, ...options) {
  const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER ??
    fileURLToPath(new URL('../../scripts/fixtures/native-source-infer-adoption.mjs', import.meta.url));
  const environment = runtime?.environment ?? fileURLToPath(new URL('../../spec/local-check-environment.json', import.meta.url));
  execFileSync(process.execPath, [adopter, directory, endpoint, mode, certificate,
    '--base-environment=' + environment, '--result-answer', ...options], {timeout: 30000, stdio: 'inherit'});
}
const target = 'captured';
const candidates = [{id: 'A', target, instructions: 'Classify exact lowercase urgent.'},
  {id: 'B', target, instructions: 'Classify urgency without case sensitivity.'}];
const selectionCases = [{id: 'selection-upper', input: {id: 'a', text: 'URGENT'}, expected: 'high'}];
const finalCases = [{id: 'final-other', input: {id: 'a', text: 'ordinary'}, expected: 'low'}];
const limits = {trials: 3, providerCalls: 3, evaluatorCalls: 3, retainedBytes: 131072,
  deadlineMs: 120000, finalTrials: 1, finalProviderCalls: 1, finalEvaluatorCalls: 1, finalRetainedBytes: 32768};
const initialized = async action => {
  try {return await action();} catch (error) {
    const cause = error.primaryFailure ?? error.cause ?? error;
    throw new Error(`Synthetic Host initialization: ${cause.code ?? cause.message ?? error.code ?? error.message}`, {cause});
  }
};
const legacyDatabase = /(?:^|\/)(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u;

async function countAnswerWrites(answer) {
  const before = sqliteWriteStarts;
  const result = await answer();
  return {result, writes: sqliteWriteStarts - before};
}

function assertCombinedStoreOpens(t, firstOpen) {
  const opens = sqliteOpens.slice(firstOpen);
  const combined = opens.filter(path => path.endsWith('/state/client.sqlite3'));
  const legacy = opens.filter(path => legacyDatabase.test(path));
  t.diagnostic(`SQLite open/create attempts through cold read: combined ${combined.length}, legacy ${legacy.length}`);
  assert.ok(combined.length > 0);
  assert.deepEqual(legacy, []);
}

for (const [transport, observationMode, checkpointServices, deferred] of [
  ['local', 'disabled', false], ['local', 'disabled', true],
  ['https', 'disabled', false], ['https', 'disabled', true],
  ['local', 'sampling-zero', true], ['https', 'sampling-zero', true],
  ['local', 'disabled', true, 'resume'], ['local', 'disabled', true, 'retry'],
  ['local', 'disabled', true, 'settlement'], ['https', 'disabled', true, 'resume'],
  ['local', 'disabled', true, 'multi'], ['https', 'disabled', true, 'multi'],
]) {
  const configuredCheckpoints = checkpointServices && observationMode === 'disabled';
  const title = deferred === 'settlement' ? 'public Local reclaims an expired Model lease and recovers its settlement without another send'
    : deferred === 'retry' ? 'public Local retries a stored Model approval before the first dispatch'
    : deferred === 'resume' ? `public ${transport === 'https' ? 'HTTPS' : 'Local'} restores a Model Checkpoint after restart and publishes the same Run once`
    : deferred === 'multi' ? `public ${transport === 'https' ? 'HTTPS' : 'Local'} resumes two fixed Model calls from one Checkpoint and rejects a changed installation`
      : `public ${transport} named INFER hands complete Evidence to an independent evaluator with OTel ${observationMode}${configuredCheckpoints ? ' and configured Checkpoints' : ''}`;
  test(title, {timeout: 120000}, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-o3-public-'));
    const firstOpen = sqliteOpens.length;
    let complete = false;
    const resources = new Set();
    async function closeConnection(resource, {reopening = false} = {}) {
      await resource.client.close();
      if (resource.server) {
        resource.server.closeAllConnections();
        await new Promise(resolve => resource.server.close(resolve));
      }
      await resource.host?.close();
      if (!reopening) await resource.telemetry?.close();
      resources.delete(resource);
    }
    const peers = [];
    let collector, otlpRequests = 0;
    const initialCertificates = getCACertificates('default');
    t.after(async () => {
      try {
        for (const resource of resources) await closeConnection(resource);
        for (const {server} of peers) {
          server.closeAllConnections();
          await new Promise(resolve => server.close(resolve));
        }
        for (const peer of peers) peer.assertHealthy();
        if (collector) await new Promise(resolve => collector.close(resolve));
        if (complete && !runtime?.preserveArtifacts) await rm(root, {recursive: true, force: true});
        else console.error(JSON.stringify({retainedSyntheticEvidence: root}));
      } finally {setDefaultCACertificates(initialCertificates);}
    });
    const contexts = new Map(), runs = new Map(), pids = [];
    let physicalCalls = 0;
    let observeCapture, captureStatus, captureFailure, inspectDispatch;
    const callCount = deferred === 'multi' ? 2 : 1;
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'host.key',
      '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
    const certificate = await readFile(join(root, 'host.crt'));
    setDefaultCACertificates([...initialCertificates, certificate.toString()]);
    if (observationMode === 'sampling-zero') {
      collector = httpServer((request, response) => {
        otlpRequests++; request.resume(); response.end();
      }).listen(0, '127.0.0.1');
      await once(collector, 'listening');
    }
    for (const candidate of deferred ? [candidates[0]]
      : [...candidates, {id: 'limited', target, instructions: candidates[0].instructions}]) {
      const directory = join(root, candidate.id, 'host');
      let readAllowed = true, sendAllowed = true, at = Date.now();
      const sink = await createCaptureSink({directory: join(root, candidate.id, 'evidence'),
        destination: 'local:independent-evaluator', maxBytes: 65536,
        maxPendingBytes: 1048576, retentionMs: 300000, now: () => at,
        authorize: facts => readAllowed && facts.destination === 'local:independent-evaluator' &&
          (facts.purpose !== 'external_evaluation' || sendAllowed)});
      const captureScopes = [], reports = [];
      let installed, account;
      {
        const tls = {key: await readFile(join(root, 'host.key')), cert: certificate};
        const peer = packedInferHttpPeer(tls, async text => {
          physicalCalls++;
          inspectDispatch?.(physicalCalls);
          const urgent = candidate.id === 'A' ? text === 'urgent' : text.toLowerCase() === 'urgent';
          return {id: 'independent-fixture-request', risk: urgent ? 'high' : 'low'};
        }, {instructions: candidate.instructions});
        peers.push(peer);
        peer.server.listen(0, '127.0.0.1');
        await once(peer.server, 'listening');
        adopt(directory, `https://localhost:${peer.server.address().port}/v1/chat/completions`,
          transport === 'https' ? 'remote' : 'local', join(root, 'host.crt'),
          '--instructions=' + candidate.instructions, '--retained-model-runs=2',
          ...(deferred ? ['--delegate-model'] : []), ...(callCount > 1 ? ['--model-items=' + callCount] : []));
        const environment = JSON.parse(await readFile(join(directory, 'source/environment.json'), 'utf8'));
        const [task] = environment.model_task_contracts;
        installed = {taskCid: task.contract_cid, promptTemplateCid: task.prompt_template_cid};
        if (transport === 'https') account = await readFile(join(directory, 'source/account.json'));
      }
      const telemetry = collector === undefined ? undefined : createNodeHostObservability({environment: false,
        traces: {endpoint: `http://127.0.0.1:${collector.address().port}/v1/traces`, sampleRate: 0}});
      if (telemetry) {
        assert.equal(telemetry.configuration().signals.traces.enabled, true);
        assert.equal(telemetry.configuration().signals.traces.sampleRate, 0);
      }
      const installation = {...(telemetry === undefined ? {} : {observation: telemetry.connection}), directory,
        inferEvidence: {target, destination: 'local:independent-evaluator', maxBytes: candidate.id === 'limited' ? 1 : 65536,
          authorizeCapture(scope) {
            captureScopes.push(scope);
            return readAllowed && scope.policy.kind === 'data_policy' &&
              JSON.parse(scope.policy.wire).unknown_provenance === true;
          }, sink: {
            async capture(item) {
              if (observeCapture) {
                const observe = observeCapture;
                observeCapture = undefined;
                try {captureStatus = await observe();}
                catch (error) {captureFailure = error;}
              }
              return sink.capture(item);
            },
            async record(receipt) {
              await sink.record(receipt);
              reports.push(receipt.subject);
            },
          }},
      };
      async function openCandidate() {
        let host, server, client;
        if (transport === 'https') {
          host = await initialized(() => openInstalledRemoteHttpHost({...installation,
            authorization: {
              principal: 'operator', connection: 'cli', realization: 'source-free-values',
              currentAccount: subject => subject === 'operator' ? account : undefined,
            },
            authenticate: header => header === 'Bearer synthetic-evaluator-fixture' ? 'operator' : undefined}));
          server = httpsServer({key: await readFile(join(root, 'host.key')), cert: certificate}, host.handler).listen(0, '127.0.0.1');
          await once(server, 'listening');
          client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${server.address().port}/`,
            token: 'synthetic-evaluator-fixture', durability: 'durable'});
        } else client = await initialized(() => connect({mode: 'local', owner: 'local', durability: 'durable', installation}));
        const resource = {client, server, host, telemetry, installation};
        resources.add(resource);
        return resource;
      }
      const connection = await openCandidate();
      if (!deferred && checkpointServices) assert.deepEqual((await connection.client.checkpoints()).items, []);
      console.log(JSON.stringify({transport, candidate: candidate.id, boundary: 'connected'}));
      contexts.set(candidate.id, {client: connection.client, connection, openCandidate, sink, installed, reports,
        captureScopes, telemetry, hostDirectory: installation.directory,
        denyRead() {readAllowed = false;}, allowRead() {readAllowed = true;},
        denySend() {sendAllowed = false;}, allowSend() {sendAllowed = true;}, expire() {at += 300000;}});
    }
    if (deferred) {
      const {openCandidate, reports} = contexts.values().next().value;
      let resource = resources.values().next().value;
      const {client, installation} = resource;
      async function reopen() {
        await closeConnection(resource);
        resource = await openCandidate();
        return resource.client;
      }
      function readModelResume(authoredRun) {
        const journal = new DatabaseSync(join(installation.directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          journal.exec('BEGIN');
          const stored = journal.prepare("SELECT count(*) AS rows FROM actql_records WHERE namespace = 'client_model_call_settlements'").get();
          const row = journal.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_runs'
            AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
            .get(authoredRun.ref.runDefinitionCid);
          const run = JSON.parse(Buffer.from(row.body).toString('utf8'));
          const checkpoint = JSON.parse(run.checkpoint);
          assert.equal(JSON.parse(run.run_definition).run_definition_cid, authoredRun.ref.runDefinitionCid);
          return {settlements: stored.rows, resolution: checkpoint.resolution_cid, intent: JSON.parse(checkpoint.resume_intent)};
        } finally {journal.close();}
      }
      function assertPublishedRevision(status) {
        const saved = readCommittedModelRunState(join(installation.directory, 'state', 'client.sqlite3'),
          run.ref.runDefinitionCid);
        assert.equal(saved.run_id, status.run_id);
        assert.equal(saved.status, status.status);
        assert.equal(status.revision, saved.revision);
      }
      const authored = structuredClone(program);
      const resultRows = structuredClone(expected);
      if (deferred === 'multi') {
        const stage = authored.stages[0];
        stage.steps[0].values.rows.push({id: 'b', text: 'urgent'});
        stage.steps = stage.steps.filter(step => !Object.hasOwn(step, 'filter'));
        resultRows.push({assessment: {...expected[0].assessment, input_key: {id: 'b'}}});
      }
      const run = await client.start(authored, {submissionRef: client.newSubmission({nonce: 'deferred-model'})});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'waiting_checkpoint');
      const {items} = await client.checkpoints();
      assert.equal(items.length, 1);
      const [checkpoint] = items;
      assert.equal(checkpoint.kind, 'model_invocation');
      const review = await client.reviewCheckpoint(checkpoint, {maxBytes: 65536});
      assert.equal(review.checkpointCid, checkpoint.checkpointCid);
      assert.ok(review.bytes.byteLength > 0);
      assert.equal(checkpoint.subject.runDefinitionCid, run.ref.runDefinitionCid);
      const {displayed_scope: scope} = JSON.parse(new TextDecoder().decode(review.bytes));
      assert.equal(scope.model_invocation_scope_cid, checkpoint.requiredArtifact.cid);
      assert.equal(scope.model_call_slot_cids.length, callCount);
      assert.equal(new Set(scope.model_call_slot_cids).size, callCount);
      const originalCalls = () => readOriginalModelCalls(join(installation.directory, 'state', 'client.sqlite3'),
        run.ref.runDefinitionCid, callCount);
      if (deferred === 'multi') {
        // Both sends must use the original signed scope. Inspect each durable
        // entry before the peer replies, including settlement of its predecessor.
        inspectDispatch = ordinal => {
          const saved = originalCalls();
          assert.equal(saved.runId, checkpoint.subject.runId);
          assert.deepEqual(saved.calls.map(call => call.kind),
            ordinal === 1 ? ['unknown', 'unsent'] : ['saved', 'unknown']);
        };
      }
      let reopened = await reopen();
      let attached = await reopened.attach(run.ref);
      assert.deepEqual(attached.ref, run.ref);
      async function observeStatus(handle, phase) {
        try {
          return await handle.status();
        } catch (error) {
          // Preserve the public failure. Report only the position of the original
          // claim and its physical sends, never the approval or Model material.
          const facts = {transport, deferred, phase, physicalCalls};
          try {
            const {settlements, intent} = readModelResume(run);
            Object.assign(facts, {settlements, state: intent.state, generation: intent.generation});
          } catch {facts.snapshotUnavailable = true;}
          t.diagnostic(JSON.stringify(facts));
          throw error;
        }
      }
      const waiting = await observeStatus(attached, 'waiting');
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert.deepEqual((await reopened.checkpoints()).items, items);
      assert.deepEqual(await reopened.reviewCheckpoint(checkpoint, {maxBytes: 65536}), review);
      assert.equal(physicalCalls, 0);

      const source = join(installation.directory, 'source');
      const {native: {model_reviewer: {key_id: keyId, reviewer_id: reviewerId}}} =
        JSON.parse(await readFile(join(source, 'model-reviewer.json'), 'utf8'));
      const privateKey = await readFile(join(source, keyId + '.pem'));
      const signer = {keyId, reviewerId, sign: bytes => sign(null, bytes, privateKey)};
      if (deferred === 'resume') {
        const [modelStage] = program.stages;
        const values = {...program, id: 'mixed-model-checkpoint-values', stages: [{
          ...modelStage, steps: [modelStage.steps[0]], results: {answer: {from: 'input', fields: ['id', 'text']}},
        }]};
        const nonModel = await reopened.start(values, {submissionRef: reopened.newSubmission({nonce: 'non-model'})});
        assert.equal((await nonModel.wait()).status, 'succeeded');
        assert.deepEqual(await nonModel.result('answer').all(), [{id: 'a', text: 'urgent'}]);
        assert.notEqual(nonModel.ref.runDefinitionCid, run.ref.runDefinitionCid);
        assert.equal((await observeStatus(attached, 'after-values')).status, 'waiting_checkpoint');
        assert.deepEqual((await reopened.checkpoints()).items, items);

        const wrongActor = {...signer, reviewerId: 'foreign-reviewer'};
        const missing = {...checkpoint, checkpointId: 'missing-model-invocation', checkpointCid: cid('missing-model-invocation')};
        const {result: missingAnswer, writes: missingWrites} = await countAnswerWrites(() => reopened.resolveCheckpoints(
          [{checkpoint: missing, decision: 'approved'}], {signer: wrongActor},
        ));
        assert.deepEqual(missingAnswer.results, [{checkpointCid: missing.checkpointCid,
          status: 'invalid', reason: 'AnswerPrincipalMismatch'}]);
        assert.equal(missingWrites, 0);
        assert.equal(physicalCalls, 0);

        const {result: wrongReviewer, writes} = await countAnswerWrites(() => reopened.resolveCheckpoints(
          [{checkpoint, decision: 'approved'}], {signer: wrongActor},
        ));
        assert.deepEqual(wrongReviewer.results, [{checkpointCid: checkpoint.checkpointCid,
          status: 'invalid', reason: 'AnswerPrincipalMismatch'}]);
        assert.equal(writes, 0);
        assert.equal(physicalCalls, 0);
        assert.equal((await observeStatus(attached, 'after-refusal')).status, 'waiting_checkpoint');
        t.diagnostic(`Wrong reviewer rejected with ${writes} SQLite Writes and ${physicalCalls} provider sends`);

        const foreignKey = generateKeyPairSync('ed25519').privateKey;
        const rejected = await reopened.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
          signer: {...signer, sign: bytes => sign(null, bytes, foreignKey)},
        });
        assert.equal(rejected.results[0].status, 'invalid');
        assert.equal(physicalCalls, 0);
        assert.deepEqual((await reopened.checkpoints()).items, items);
        assert.deepEqual(await reopened.reviewCheckpoint(checkpoint, {maxBytes: 65536}), review);
      }
      let signed, detachedLease;
      if (deferred === 'retry' || deferred === 'settlement') {
        const answer = await signCheckpointAnswer(checkpoint, 'approved', signer);
        signed = [answer];
        await writeFile(join(root, 'answer.json'), JSON.stringify({signed: answer, ref: run.ref,
          directory: installation.directory}), {mode: 0o600});
        await closeConnection(resource);
        const child = spawn(process.execPath, [fileURLToPath(new URL('./fixtures/infer-checkpoint-exit.fixture.mjs',
          import.meta.url)), root, deferred], {stdio: 'inherit', signal: t.signal});
        const [code, signal] = await once(child, 'exit');
        assert.equal(signal, null);
        assert.equal(code, deferred === 'retry' ? 72 : 73);
        const {settlements, resolution, intent} = readModelResume(run);
        assert.equal(resolution, JSON.parse(answer.resolutionWire).resolution_cid);
        assert.equal(settlements, deferred === 'retry' ? 0 : 1);
        assert.equal(physicalCalls, settlements);
        assert.equal(intent.state, deferred === 'retry' ? 'pending' : 'claimed');
        resource = await openCandidate();
        reopened = resource.client;
        attached = await reopened.attach(run.ref);
        assert.deepEqual(attached.ref, run.ref);
        assert.equal((await observeStatus(attached, 'after-interruption')).status, 'resuming');
        assert.equal(physicalCalls, settlements);
        if (deferred === 'settlement') {
          detachedLease = intent;
          assert.ok(Date.now() < Number(intent.lease_expires_ms));
          const busy = await attached.reconcile({signal: AbortSignal.timeout(10000)});
          assert.equal(busy.run_id, waiting.run_id);
          assert.equal(busy.status, 'resuming');
          assert.deepEqual(readModelResume(run), {settlements, resolution, intent});
          assert.equal(physicalCalls, 1);
          await new Promise(resolve => setTimeout(resolve, Math.max(0, Number(intent.lease_expires_ms) - Date.now())));
        }
      } else {
        // Force a status Read inside the first capture even on a fast filesystem.
        observeCapture = async () => {
          const status = await observeStatus(attached, 'during-capture');
          // Publication is committed here, but the original Work is still borrowed.
          assertPublishedRevision(status);
          assert.notEqual(status.control?.physical_stop, 'confirmed');
          assert.equal(readModelResume(run).intent.state, 'completed');
          return status;
        };
        const {result: receipt, writes: acceptedWrites} = await countAnswerWrites(() =>
          reopened.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}));
        assert.equal(receipt.results[0].status, 'committed');
        assert.ok(acceptedWrites > 0);
        signed = receipt.signed;
      }
      const deadline = Date.now() + 10000;
      // Reconciliation drives the detached claim. Compare status projections
      // on both sides of Result access, replay and the final cold open.
      if (deferred === 'retry' || deferred === 'settlement') {
        const recovered = await attached.reconcile({signal: AbortSignal.timeout(10000)});
        assert.equal(recovered.run_id, waiting.run_id);
      }
      let terminal = await observeStatus(attached, 'after-approval');
      const liveApproval = deferred === 'resume' || deferred === 'multi';
      while (Date.now() < deadline && (['resuming', 'running'].includes(terminal.status) ||
          (liveApproval && terminal.status === 'succeeded' &&
            (reports.length === 0 || terminal.control?.physical_stop !== 'confirmed')))) {
        await new Promise(resolve => setTimeout(resolve, 20));
        terminal = await observeStatus(attached, 'in-progress');
      }
      if (captureFailure) throw captureFailure;
      if (liveApproval) {
        assert.equal(captureStatus?.run_id, waiting.run_id);
        assert.equal(captureStatus.status, 'succeeded');
        // Returning Work saves a second observation. Compare each public
        // revision with its own committed original, including the final stop.
        assert.equal(terminal.control.physical_stop, 'confirmed');
        assertPublishedRevision(terminal);
        assert.ok(terminal.revision > captureStatus.revision);
        assert.equal(reports.length, 1);
        assert.equal(reports[0].runDefinitionCid, run.ref.runDefinitionCid);
      }
      assert.equal(terminal.status, 'succeeded');
      assert.ok(terminal.revision > waiting.revision);
      assert.deepEqual(await attached.result('answer').all(), resultRows);
      assert.equal(physicalCalls, callCount);
      if (detachedLease !== undefined) {
        const {settlements, intent} = readModelResume(run);
        assert.equal(settlements, 1);
        assert.equal(intent.state, 'completed');
        assert.notEqual(intent.claimant, detachedLease.claimant);
        assert.equal(BigInt(intent.generation), BigInt(detachedLease.generation) + 1n);
        // claim_original_model_work uses the installed lease, including on recovery.
        const leaseMs = 60000n;
        assert.ok(BigInt(intent.lease_expires_ms) >= BigInt(detachedLease.lease_expires_ms) + leaseMs);
      }

      const saved = originalCalls();
      assert.equal(saved.runId, checkpoint.subject.runId);
      assert.deepEqual(saved.calls.map(call => call.kind), scope.model_call_slot_cids.map(() => 'saved'));
      const duplicate = await reopened.resolveCheckpoints(signed);
      assert.equal(duplicate.results[0].status, 'duplicate');
      assert.equal((await observeStatus(attached, 'after-replay')).revision, terminal.revision);
      const retained = await reopen();
      const restored = await retained.attach(run.ref);
      assert.equal((await observeStatus(restored, 'cold')).revision, terminal.revision);
      assert.deepEqual(await restored.result('answer').all(), resultRows);
      assert.equal(physicalCalls, callCount);
      assert.deepEqual(restored.ref, run.ref);
      assert.deepEqual(originalCalls(), saved);
      if (liveApproval) assert.equal(reports.length, 1);
      if (deferred === 'multi') {
        // The installation file is a current Host original. Changing it
        // invalidates even a status Read. Egress callback drift during a call
        // set is exercised at the shared entry gate, without breaking custody.
        const file = join(installation.directory, 'source/model-policy.json');
        const policy = JSON.parse(await readFile(file, 'utf8'));
        assert.equal(policy.provider_region, 'explicit-fixture-region');
        await writeFile(file, canonical({...policy, provider_region: 'outside-approved-region'}));
        await assert.rejects(restored.status(), {
          code: 'RunStateObservationUnavailable', status: 503,
        });
        assert.deepEqual(originalCalls(), saved);
        assert.equal(physicalCalls, callCount);
      }
      assertCombinedStoreOpens(t, firstOpen);
      complete = true;
      return;
    }
    const experiment = {target, candidates, selectionCases, finalCases, limits,
      async executeTrial(trial) {
        const began = Date.now();
        console.log(JSON.stringify({transport, candidate: trial.candidate.id, caseId: trial.case.id, boundary: 'submit'}));
        const context = contexts.get(trial.candidate.id);
        const source = structuredClone(program);
        source.stages[0].steps[0].values.rows = [trial.case.input];
        const submissionRef = context.client.newSubmission({nonce: trial.trialId});
        const run = await context.client.start(source, {submissionRef});
        assert.equal((await run.wait()).status, 'succeeded');
        t.diagnostic(`${transport} ${trial.candidate.id}/${trial.case.id}: succeeded after ${Date.now() - began}ms`);
        const rows = await run.result('answer').all();
        t.diagnostic(`${transport} ${trial.candidate.id}/${trial.case.id}: Result read after ${Date.now() - began}ms`);
        const risk = trial.candidate.id === 'A' && trial.case.input.text === 'URGENT' ? 'low' :
          trial.case.input.text.toLowerCase() === 'urgent' ? 'high' : 'low';
        assert.deepEqual(rows, [{assessment: {input_key: {id: 'a'}, outcome: 'ok', value: {reason: null, risk}}}]);
        assert.equal((await run.status()).status, 'succeeded');
        const subject = {runDefinitionCid: run.ref.runDefinitionCid, authorityScopeCid: run.ref.authorityScopeCid};
        runs.set(subject.runDefinitionCid, {context, run, trial, subject});
        return subject;
      },
      async readEvidence({subject}) {
        const {context, trial} = runs.get(subject.runDefinitionCid);
        const deadline = Date.now() + 10000;
        let receipt;
        for (;;) {
          try {receipt = await context.sink.lookup(subject, target); break;}
          catch (error) {if (error.code !== 'EvidenceOriginalMissing' || Date.now() >= deadline) throw error;}
          await new Promise(resolve => setTimeout(resolve, 10));
        }
        t.diagnostic(`${transport} ${trial.candidate.id}/${trial.case.id}: ${receipt.manifest.status} ${receipt.manifest.reason ?? ''}`);
        assert.equal(receipt.manifest.status, 'complete');
        assert.equal(receipt.manifest.modelTaskCid, context.installed.taskCid);
        assert.equal(receipt.manifest.items.length, 1);
        assert.deepEqual(Object.keys(receipt.manifest.items[0].references).sort(), [...evidenceParts].sort());
        assert.deepEqual(context.reports.filter(report => report.runDefinitionCid === subject.runDefinitionCid), [subject]);
        const scopes = context.captureScopes.filter(scope => scope.subject.runDefinitionCid === subject.runDefinitionCid);
        assert.equal(scopes.length, 1);
        assert.deepEqual(scopes[0].calls.map(call => call.modelCallSlotCid),
          receipt.manifest.items.map(item => item.modelCallSlotCid));
        return {...receipt.manifest, ...receipt.manifest.items[0], caseId: trial.case.id, instructionCid: trial.candidate.instructionCid,
          inputCid: evaluationValueCid(trial.case.input)};
      },
      async evaluate(job) {
        const {context, trial} = runs.get(job.subject.runDefinitionCid);
        return context.sink.withEvaluatorEvidence({subject: job.subject, attemptCid: job.evidence.attemptCid,
          references: job.evidence.references}, resolvedEvidence => {
          const originals = checkModelCaptureCorrespondence(job, checkResolvedEvidence(job, resolvedEvidence));
          assert.deepEqual(originals.typedInput.input_contract, {additional_properties: false,
            fields: {text: {nullable: true, type: 'string'}}, nullable: false, type: 'object'});
          assert.deepEqual(originals.typedInput.output_contract, {additional_properties: false,
            fields: {reason: {nullable: true, type: 'string'}, risk: {nullable: false, type: 'string'}},
            nullable: false, type: 'object'});
          assert.deepEqual(originals.typedInput.key, ['a']);
          assert.deepEqual(originals.typedInput.key_contracts, [{nullable: false, type: 'string'}]);
          assert.deepEqual(originals.typedInput.inputs, {text: trial.case.input.text});
          assert.deepEqual(originals.renderedInput, {instructions: trial.candidate.instructions, text: trial.case.input.text});
          assert.deepEqual(originals.contextManifest, {promptTemplateCid: context.installed.promptTemplateCid, selectedFields: ['text'], retrievalPolicy: 'none',
            knownExternalContext: [], providerHiddenContext: 'unknown'});
          return runEvaluatorProcess({job, resolvedEvidence,
            deadline: job.deadline, onProcess(pid) {pids.push(pid); assert.notEqual(pid, process.pid);}});
        });
      },
    };
    const result = await compareInstructions(experiment);
    assert.equal(result.status, 'scored', JSON.stringify(result));
    assert.equal(result.selectedCandidate, 'B');
    assert.deepEqual(result.records.map(record => record.score), [0, 1, 1]);
    assert.equal(physicalCalls, 3);
    assert.equal(new Set(pids).size, 3);
    await assert.rejects(compareInstructions({...experiment, candidates: [{...candidates[0], authority: 'forbidden'}, candidates[1]]}),
      {code: 'ForbiddenEvaluationEdit'});
    assert.equal(physicalCalls, 3);
    const exhausted = await compareInstructions({...experiment, limits: {...limits, trials: 1}});
    assert.equal(exhausted.status, 'incomplete');
    assert.equal(exhausted.reason, 'EvaluationBudgetExceeded');
    assert.equal(physicalCalls, 3);
    // A separately declared one-trial counterexample exercises optional
    // capture exhaustion through the same normal public Program, not a retry.
    const limited = contexts.get('limited');
    const limitedRun = await limited.client.start(program, {submissionRef: limited.client.newSubmission({nonce: 'optional-capture-limit'})});
    assert.equal((await limitedRun.wait()).status, 'succeeded');
    assert.deepEqual(await limitedRun.result('answer').all(), [{assessment: {input_key: {id: 'a'}, outcome: 'ok', value: {reason: null, risk: 'high'}}}]);
    const limitedSubject = {runDefinitionCid: limitedRun.ref.runDefinitionCid, authorityScopeCid: limitedRun.ref.authorityScopeCid};
    const limitDeadline = Date.now() + 10000;
    let limitReceipt;
    for (;;) {
      try {limitReceipt = await limited.sink.lookup(limitedSubject, target); break;}
      catch (error) {if (error.code !== 'EvidenceOriginalMissing' || Date.now() >= limitDeadline) throw error;}
      await new Promise(resolve => setTimeout(resolve, 10));
    }
    assert.equal(limitReceipt.manifest.status, 'incomplete');
    assert.equal(limitReceipt.manifest.reason, 'EvaluationBudgetExceeded');
    assert.equal(physicalCalls, 4);
    let settlements = 0, publications = 0;
    for (const {hostDirectory} of contexts.values()) {
      const journal = new DatabaseSync(join(hostDirectory, 'state', 'client.sqlite3'), {readOnly: true});
      try {
        const count = journal.prepare('SELECT count(*) AS rows FROM actql_records WHERE namespace = ?');
        settlements += count.get('client_model_call_settlements').rows;
        publications += count.get('public_index').rows;
      } finally {journal.close();}
    }
    assert.equal(settlements, physicalCalls);
    assert.equal(publications, physicalCalls);
    let observedRecords = 0;
    for (const context of contexts.values()) {
      if (context.telemetry === undefined) continue;
      const database = new DatabaseSync(join(context.hostDirectory, 'state', 'client.sqlite3'), {readOnly: true});
      try {observedRecords += database.prepare('SELECT COALESCE(SUM(records), 0) AS n FROM client_observation_runs').get().n;}
      finally {database.close();}
      const drainDeadline = Date.now() + 5000;
      while (context.telemetry.status().projection.queued || context.telemetry.status().projection.active) {
        assert(Date.now() < drainDeadline, 'The configured observation adapter must settle');
        await new Promise(resolve => setTimeout(resolve, 5));
      }
      assert.equal(context.telemetry.status().signals.traces.sent, 0);
    }
    if (observationMode === 'sampling-zero') assert(observedRecords > 0, 'The actual Host observation connection must be active');
    assert.equal(otlpRequests, 0);
    const item = runs.values().next().value;
    const receipt = await item.context.sink.lookup(item.subject, target);
    const request = {subject: item.subject, attemptCid: receipt.manifest.items[0].attemptCid, references: receipt.manifest.items[0].references};
    for (const [change, reset, code] of [
      [() => item.context.denyRead(), () => item.context.allowRead(), 'EvidenceReadDenied'],
      [() => item.context.denySend(), () => item.context.allowSend(), 'EvidenceExternalSendDenied'],
      [() => {}, () => {}, 'EvidenceSubjectMismatch'],
    ]) {
      change();
      const submittedRequest = code === 'EvidenceSubjectMismatch' ? {...request, attemptCid: cid('other-attempt')} : request;
      await assert.rejects(item.context.sink.withEvaluatorEvidence(submittedRequest,
        () => assert.fail('refusal must precede external handoff')), {code});
      reset();
      assert.equal((await item.run.status()).status, 'succeeded');
      assert.equal(physicalCalls, 4);
    }
    await assert.rejects(item.context.sink.withEvaluatorEvidence({...request,
      subject: {...request.subject, runDefinitionCid: cid('other-run')}},
      () => assert.fail('other Run cannot retrieve original content')), {code: 'EvidenceSubjectMismatch'});
    const limitedReader = await createCaptureSink({directory: join(root, 'A', 'evidence'),
      destination: 'local:independent-evaluator', maxBytes: 65536,
      maxPendingBytes: 32768, maxRetainedBytes: 1048576, retentionMs: 300000,
      authorize: () => true});
    await assert.rejects(limitedReader.withEvaluatorEvidence(request,
      () => assert.fail('the read budget refusal must precede evaluator handoff')),
    {code: 'EvaluationBudgetExceeded'});
    assert.equal(limitedReader.pendingBytes(), 0);
    assert.equal(limitedReader.cleanupPending(), false);
    assert.equal(physicalCalls, 4);
    let malformedEvaluatorStarts = 0;
    await assert.rejects(item.context.sink.withEvaluatorEvidence(request, resolvedEvidence =>
      runEvaluatorProcess({job: {subject: item.subject, evidence: {...receipt.manifest, ...receipt.manifest.items[0]},
        caseId: 'invalid-rubric-input', role: 'selection', expected: 'not-a-label'}, resolvedEvidence,
        deadline: Date.now() + 10000, onProcess() {malformedEvaluatorStarts++;}})),
    {code: 'EvaluatorInfrastructureFailure'});
    assert.equal(malformedEvaluatorStarts, 1);
    assert.equal((await item.run.status()).status, 'succeeded');
    assert.equal(physicalCalls, 4);
    await unlink(join(root, 'A', 'evidence', receipt.manifest.items[0].references.typedInput.evidenceRefCid.slice(7)));
    await assert.rejects(item.context.sink.withEvaluatorEvidence(request,
      () => assert.fail('missing original cannot be sent')), {code: 'EvidenceOriginalMissing'});
    assert.equal((await item.run.status()).status, 'succeeded');
    assert.equal(physicalCalls, 4);
    item.context.expire();
    await assert.rejects(item.context.sink.withEvaluatorEvidence(request,
      () => assert.fail('expired capture cannot be sent')), {code: 'EvidenceExpired'});
    assert.equal((await item.run.status()).status, 'succeeded');
    assert.equal(physicalCalls, 4);
    const originalReports = [...item.context.reports];
    const originalRef = item.run.ref;
    const originalState = await item.run.status();
    const originalRows = await item.run.result('answer').all();
    await closeConnection(item.context.connection, {reopening: true});
    const reopened = await item.context.openCandidate();
    const retained = await reopened.client.attach(originalRef);
    assert.deepEqual(retained.ref, originalRef);
    const observed = await retained.status();
    assert.equal(originalState.updated_at, originalState.result_availability.answer.observed_at);
    assert.equal(observed.updated_at, observed.result_availability.answer.observed_at);
    assert.ok(Date.parse(observed.updated_at) >= Date.parse(originalState.updated_at));
    assert.deepEqual(observed, {...originalState, updated_at: observed.updated_at,
      result_availability: {...originalState.result_availability,
        answer: {...originalState.result_availability.answer, observed_at: observed.updated_at}}});
    assert.deepEqual(await retained.result('answer').all(), originalRows);
    await closeConnection(reopened);
    assert.deepEqual(item.context.reports, originalReports);
    assert.equal(physicalCalls, 4);

    assertCombinedStoreOpens(t, firstOpen);
    if (runtime?.evidenceDirectory) await writeFile(join(runtime.evidenceDirectory, `evaluation-${transport}-${observationMode}${configuredCheckpoints ? '-checkpoints' : ''}.json`),
      JSON.stringify({revision: runtime.revision, transport, observationMode, result, physicalCalls,
        evaluatorProcessIds: pids, observationRecords: observedRecords, otlpRequests,
        referencesRefused: ['read_revoked', 'external_send_denied', 'other_run', 'other_attempt', 'missing_original', 'expired'],
        programs: [...runs.values()].map(({trial, subject}) => ({subject, caseId: trial.case.id, candidateId: trial.candidate.id})),
        syntheticCustodyDirectory: root}, null, 2) + '\n');
    complete = true;
  });
}

test('public HTTPS with configured signing and no Model reopens the same Run without any legacy database', async t => {
  const sqliteImports = [await import('node:sqlite'), createRequire(import.meta.url)('node:sqlite'),
    process.getBuiltinModule('node:sqlite')];
  for (const [index, sqlite] of sqliteImports.entries()) {
    const before = sqliteOpens.length;
    new sqlite.DatabaseSync(':memory:').close();
    assert.deepEqual(sqliteOpens.slice(before), [':memory:'], `SQLite open probe ${index + 1}`);
  }
  const directory = await mkdtemp(join(tmpdir(), 'actql-signed-checkpoint-host-'));
  const originalCertificates = getCACertificates('default');
  const resources = new Set();
  async function close({host, server, clients}) {
    for (const client of clients) await client.close();
    if (server !== undefined) {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    }
    await host.close();
  }
  t.after(async () => {
    try {
      for (const resource of resources) await close(resource);
    } finally {
      setDefaultCACertificates(originalCertificates);
      await rm(directory, {recursive: true, force: true});
    }
  });
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'host.key',
    '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: directory, stdio: 'ignore'});
  const key = await readFile(join(directory, 'host.key'));
  const cert = await readFile(join(directory, 'host.crt'));
  setDefaultCACertificates([...originalCertificates, cert.toString()]);
  const hostDirectory = join(directory, 'host');
  adopt(hostDirectory, '', 'remote', join(directory, 'host.crt'), '--signing-only');
  const account = await readFile(join(hostDirectory, 'source/account.json'));
  const principals = new Map([['Bearer owner', 'operator'],
    ['Bearer reader', 'checkpoint-reader'], ['Bearer reviewer', 'checkpoint-reviewer']]);
  const installation = {
    directory: hostDirectory,
    authenticate: header => principals.get(header),
    authorization: {
      principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: subject => [...principals.values()].includes(subject) ? account : undefined,
    },
  };
  async function open() {
    const host = await openInstalledRemoteHttpHost(installation);
    const resource = {host, server: undefined, clients: []};
    resources.add(resource);
    const server = httpsServer({key, cert}, host.handler).listen(0, '127.0.0.1');
    resource.server = server;
    await once(server, 'listening');
    return {resource, async as(token) {
      const client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${server.address().port}/`,
        token, durability: 'durable'});
      resource.clients.push(client);
      return client;
    }};
  }
  const firstOpen = sqliteOpens.length;
  const original = await open();
  const client = await original.as('owner');
  const run = await client.startSource('SELECT 17 AS id |> RESULT answer;', {format: 'aql'});
  assert.equal((await run.wait()).status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), [{id: 17}]);
  await close(original.resource);
  resources.delete(original.resource);

  const reopened = await open();
  const owner = await reopened.as('owner');
  const retained = await owner.attach(run.ref);
  assert.deepEqual(retained.ref, run.ref);
  assert.deepEqual((await owner.checkpoints()).items, []);
  assert.equal((await retained.status()).status, 'succeeded');
  assert.deepEqual(await retained.result('answer').all(), [{id: 17}]);
  for (const role of ['reader', 'reviewer']) {
    const participant = await reopened.as(role);
    // A peer has exact Checkpoint lookup but cannot enumerate the owner's index.
    await assert.rejects(participant.checkpoints(), {code: 'ClientConnectionDenied', status: 403});
    assert.deepEqual((await participant.checkpoints({checkpointId: 'missing-checkpoint'})).items, []);
    assert.throws(() => participant.newSubmission({nonce: role}), {code: 'SubmissionEpochUnavailable'});
  }
  assertCombinedStoreOpens(t, firstOpen);
});

test('public Local installs a Raw Model provider on the combined Store', async t => {
  const firstOpen = sqliteOpens.length;
  const directory = await mkdtemp(join(tmpdir(), 'actql-raw-model-store-'));
  let client;
  let requests = 0;
  const server = httpServer();
  try {
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'host.key',
      '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost'], {cwd: directory, stdio: 'ignore'});
    server.on('connection', () => { requests++; });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const host = join(directory, 'host');
    adopt(host, `https://localhost:${server.address().port}/v1/chat/completions`, 'local', join(directory, 'host.crt'));
    const {native: {local}} = JSON.parse(await readFile(join(host, 'source/config.json'), 'utf8'));
    assert.equal(local.model_http_installations.length, 1);
    const [registration] = local.model_http_installations;
    assert.equal(registration.provider_id, 'models/packed');
    const {entries} = JSON.parse(await readFile(join(host, 'source/account.json'), 'utf8'));
    assert.equal(entries.filter(entry => entry.outcome === 'allow' &&
      entry.operation.any_of?.includes('model_raw_capture')).length, 1);
    client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory: host}});
    assertCombinedStoreOpens(t, firstOpen);
    await client.close();
    client = undefined;
    assert.equal(requests, 0);
  } finally {
    await client?.close();
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    await rm(directory, {recursive: true, force: true});
  }
});
