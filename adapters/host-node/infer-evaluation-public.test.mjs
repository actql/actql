import assert from 'node:assert/strict';
import test, {after} from 'node:test';
import {mkdtemp, readFile, rm, unlink, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {createRequire, registerHooks} from 'node:module';
import {DatabaseSync as ObservedDatabaseSync, sqliteOpens} from './fixtures/sqlite-open-record.fixture.mjs';
import {createServer as httpServer} from 'node:http';
import {createServer as httpsServer} from 'node:https';
import {execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {generateKeyPairSync, sign} from 'node:crypto';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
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
const {connect} = runtime === undefined
  ? await (await import('./fixtures/source-node-client.mjs')).prepareSourceNodeClient({assemble: true, includeOtel: true, duckdb: false})
  : await import(runtime.client);
const {openInstalledRemoteHttpHost} = await import(runtime?.httpHost ?? '../../packages/local-node/http-host.mjs');
const {createNodeHostObservability} = await import(runtime?.observation ?? '../../packages/otel-node/index.mjs');
const {program, expected, configuration, canonical, cid} = await import(runtime?.inferFixture ?? '../../scripts/fixtures/installed-infer-fixture.mjs');
const {providerBindingOriginals} = await import(runtime?.providerFixture ?? '../../scripts/fixtures/model-provider-binding-fixture.mjs');
const base = JSON.parse(await readFile(runtime?.environment ?? new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8'));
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
    throw new Error(`Synthetic Host initialization: ${cause.code ?? cause.message}`, {cause});
  }
};
const checked = result => {assert.equal(result.$tag, 1); return result._0;};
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
    : deferred === 'multi' ? `public ${transport === 'https' ? 'HTTPS' : 'Local'} resumes two fixed Model calls from one Checkpoint without re-observing egress between calls`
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
    const owner = userInfo().username;
    const keys = generateKeyPairSync('ed25519');
    const privateKey = keys.privateKey.export({type: 'pkcs8', format: 'pem'});
    const publicKey = keys.publicKey.export({type: 'spki', format: 'pem'});
    let physicalCalls = 0;
    let egressAfterFirstCall = 0;
    const callCount = deferred === 'multi' ? 2 : 1;
    const interruptedSettlement = deferred === 'settlement' ? Promise.withResolvers() : undefined;
    let settlementResponseLost = false;
    let certificate;
    if (!deferred || transport === 'https') {
      execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'host.key',
        '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
        '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
      certificate = await readFile(join(root, 'host.crt'));
      setDefaultCACertificates([...initialCertificates, certificate.toString()]);
    }
    if (observationMode === 'sampling-zero') {
      collector = httpServer((request, response) => {
        otlpRequests++; request.resume(); response.end();
      }).listen(0, '127.0.0.1');
      await once(collector, 'listening');
    }
    const ordinaryGrants = {entry_id: 'allow', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {all: true}, exclusions: []};
    const model = {principal: {all: true}, connection: {any_of: ['models/packed']},
      resource: {all: true}, operation: {any_of: ['infer']}};
    const grants = deferred ? [{entry_id: 'a-review-model', outcome: 'delegate', ...model, exclusions: []},
      {...ordinaryGrants, exclusions: [model]}] : [ordinaryGrants];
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
      if (deferred) {
        installed = configuration(base, {instructions: candidate.instructions, callCount});
      } else {
        const tls = {key: await readFile(join(root, 'host.key')), cert: certificate};
        const peer = packedInferHttpPeer(tls, text => {
          physicalCalls++;
          const urgent = candidate.id === 'A' ? text === 'urgent' : text.toLowerCase() === 'urgent';
          return {id: 'independent-fixture-request', risk: urgent ? 'high' : 'low'};
        }, {instructions: candidate.instructions});
        peers.push(peer);
        peer.server.listen(0, '127.0.0.1');
        await once(peer.server, 'listening');
        const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER ??
          fileURLToPath(new URL('../../scripts/fixtures/native-source-infer-adoption.mjs', import.meta.url));
        execFileSync(process.execPath, [adopter, directory,
          `https://localhost:${peer.server.address().port}/v1/chat/completions`,
          transport === 'https' ? 'remote' : 'local', join(root, 'host.crt'),
          '--base-environment=' + (runtime?.environment ?? fileURLToPath(new URL('../../spec/local-check-environment.json', import.meta.url))),
          '--instructions=' + candidate.instructions, '--result-answer', '--retained-model-runs=2'],
          {timeout: 30000, stdio: 'inherit'});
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
            capture: sink.capture,
            async record(receipt) {
              reports.push(receipt.subject);
              return sink.record(receipt);
            },
          }},
        ...(deferred ? {
        hostCapacityPolicy: base.host_policy_profile.capacity,
        authorization: {...(checkpointServices ? {
          ...(deferred === 'settlement' ? {leaseMs: 1000} : deferred ? {leaseMs: 15000} : {}),
          ...(interruptedSettlement ? {faultInjection(step) {
            if (step !== 'infer_model_settlement_committed' || settlementResponseLost) return;
            settlementResponseLost = true;
            interruptedSettlement.resolve();
            throw new Error('ModelSettlementResponseLost');
          }} : {}),
          reviewReaders: [owner],
          hostKey: {keyId: 'evidence-fixture-host', privateKey},
          reviewers: [{keyId: 'evidence-fixture-reviewer', reviewerId: 'evidence-fixture-reviewer',
            principalId: owner, publicKey}]} : {}), accountConfiguration: canonical({
          version: 'actql-execution-account-config/0.1', account_id: 'evidence-fixture-owner',
          entries: grants,
        })}, modelInstallation: installed.installation,
        llm: {transport: moon => [{providerId: 'models/packed',
          bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
          invoke() {assert.fail('unprepared call');},
          validatePrompt(taskCid, selector, wire) {
            return taskCid === installed.taskCid && selector === 'packed-risk-model' &&
              JSON.parse(wire).instructions === candidate.instructions;
          },
          quantityCapacity: {limits: {tokens: 33n * BigInt(callCount), costUnits: 0n, durationMs: 500n * BigInt(callCount)},
            perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
          observeEgress: () => {
            const afterFirst = deferred === 'multi' && physicalCalls > 0;
            if (afterFirst) egressAfterFirstCall++;
            return {_0: 'public', _1: afterFirst ? 'outside-approved-region' : 'fixture-region', _2: false, _3: false};
          },
          physicalPreflight: request => {
            const text = JSON.parse(moon.clientProgramModelRequestInput(request, 'text'));
            const renderedInput = canonical({instructions: candidate.instructions, text});
            const contextManifest = canonical({promptTemplateCid: JSON.parse(installed.installation.environmentWire)
              .model_task_contracts[0].prompt_template_cid, selectedFields: ['text'],
              retrievalPolicy: 'none', knownExternalContext: [], providerHiddenContext: 'unknown'});
            return moon.clientProgramModelRequestPreflight(() => ({_0: true,
              _1: checked(moon.clientProgramModelPhysicalEvidencePlan(request, 1000n, 33n, 0n, 500n,
                renderedInput, contextManifest, () => {
                  physicalCalls++;
                  const payload = JSON.parse(renderedInput);
                  assert.deepEqual(Object.keys(payload), ['instructions', 'text']);
                  const urgent = candidate.id === 'A' ? payload.text === 'urgent' : payload.text.toLowerCase() === 'urgent';
                  return moon.clientProgramModelResponse(request, canonical({risk: urgent ? 'high' : 'low', reason: null}),
                    'packed-risk-model', 'independent-fixture-request', 1n, 2n, new Date().toISOString());
                }))}), () => true);
          },
        }]}} : {})};
      async function openCandidate(options = installation) {
        let host, server, client;
        if (transport === 'https') {
          host = await initialized(() => openInstalledRemoteHttpHost({...options,
            ...(deferred ? {} : {authorization: {
              principal: 'operator', connection: 'cli', realization: 'source-free-values',
              currentAccount: subject => subject === 'operator' ? account : undefined,
            }}),
            authenticate: header => header === 'Bearer synthetic-evaluator-fixture' ? (deferred ? owner : 'operator') : undefined}));
          server = httpsServer({key: await readFile(join(root, 'host.key')), cert: certificate}, host.handler).listen(0, '127.0.0.1');
          await once(server, 'listening');
          client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${server.address().port}/`,
            token: 'synthetic-evaluator-fixture', durability: 'durable'});
        } else client = await initialized(() => connect({mode: 'local', owner: 'local', durability: 'durable', installation: options}));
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
      const {openCandidate} = contexts.values().next().value;
      let resource = resources.values().next().value;
      const {client, installation} = resource;
      async function reopen(options) {
        await closeConnection(resource);
        resource = await openCandidate(options);
        return resource.client;
      }
      function readModelResume() {
        const journal = new DatabaseSync(join(installation.directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const stored = journal.prepare("SELECT count(*) AS rows FROM actql_records WHERE namespace = 'client_model_call_settlements'").get();
          const row = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
          const run = JSON.parse(Buffer.from(row.body).toString('utf8'));
          const checkpoint = JSON.parse(run.checkpoint);
          return {settlements: stored.rows, intent: JSON.parse(checkpoint.resume_intent)};
        } finally {journal.close();}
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
      let reopened = await reopen(deferred === 'retry' ? {
        ...installation, authorization: {...installation.authorization, resumeAfterAnswer: false},
      } : installation);
      let attached = await reopened.attach(run.ref);
      const waiting = await attached.status();
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert.deepEqual((await reopened.checkpoints()).items, items);
      assert.deepEqual(await reopened.reviewCheckpoint(checkpoint, {maxBytes: 65536}), review);
      assert.equal(physicalCalls, 0);

      const signer = {keyId: 'evidence-fixture-reviewer', reviewerId: 'evidence-fixture-reviewer',
        sign: bytes => sign(null, bytes, keys.privateKey)};
      if (deferred === 'resume') {
        const [modelStage] = program.stages;
        const values = {...program, id: 'mixed-model-checkpoint-values', stages: [{
          ...modelStage, steps: [modelStage.steps[0]], results: {answer: {from: 'input', fields: ['id', 'text']}},
        }]};
        const nonModel = await reopened.start(values, {submissionRef: reopened.newSubmission({nonce: 'non-model'})});
        assert.equal((await nonModel.wait()).status, 'succeeded');
        assert.deepEqual(await nonModel.result('answer').all(), [{id: 'a', text: 'urgent'}]);
        assert.notEqual(nonModel.ref.runDefinitionCid, run.ref.runDefinitionCid);
        assert.equal((await attached.status()).status, 'waiting_checkpoint');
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
        assert.equal((await attached.status()).status, 'waiting_checkpoint');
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
      const {result: receipt, writes: acceptedWrites} = await countAnswerWrites(() =>
        reopened.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}));
      assert.equal(receipt.results[0].status, 'committed');
      assert.ok(acceptedWrites > 0);
      let detachedLease;
      if (deferred === 'retry') {
        assert.equal((await attached.status()).status, 'resuming');
        assert.equal(physicalCalls, 0);
        reopened = await reopen();
        attached = await reopened.attach(run.ref);
      }
      if (interruptedSettlement) {
        await interruptedSettlement.promise;
        assert.equal(physicalCalls, 1);
        assert.equal((await attached.status()).status, 'resuming');
        await closeConnection(resource);
        const {settlements, intent} = readModelResume();
        assert.equal(settlements, 1);
        assert.equal(intent.state, 'claimed');
        detachedLease = intent;
        resource = await openCandidate();
        reopened = resource.client;
        attached = await reopened.attach(run.ref);
      }
      const deadline = Date.now() + 10000;
      let terminal = await attached.status();
      while (['resuming', 'running'].includes(terminal.status) && Date.now() < deadline) {
        await new Promise(resolve => setTimeout(resolve, 20));
        terminal = await attached.status();
      }
      assert.equal(terminal.status, 'succeeded');
      assert.ok(terminal.revision > waiting.revision);
      assert.deepEqual(await attached.result('answer').all(), resultRows);
      assert.equal(physicalCalls, callCount);
      if (detachedLease !== undefined) {
        const {settlements, intent} = readModelResume();
        assert.equal(settlements, 1);
        assert.equal(intent.state, 'completed');
        assert.notEqual(intent.claimant, detachedLease.claimant);
        assert.equal(BigInt(intent.generation), BigInt(detachedLease.generation) + 1n);
        assert.ok(BigInt(intent.lease_expires_ms) >= BigInt(detachedLease.lease_expires_ms) + BigInt(installation.authorization.leaseMs));
      }

      const duplicate = await reopened.resolveCheckpoints(receipt.signed);
      assert.equal(duplicate.results[0].status, 'duplicate');
      const retained = await reopen();
      const restored = await retained.attach(run.ref);
      assert.equal((await restored.status()).revision, terminal.revision);
      assert.deepEqual(await restored.result('answer').all(), resultRows);
      assert.equal(physicalCalls, callCount);
      assert.equal(egressAfterFirstCall, 0);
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
  const {privateKey: signingKey} = generateKeyPairSync('ed25519');
  const {publicKey: reviewerKey} = generateKeyPairSync('ed25519');
  const principals = new Map([['Bearer owner', userInfo().username],
    ['Bearer reader', 'checkpoint-reader'], ['Bearer reviewer', 'checkpoint-reviewer']]);
  const installation = {
    directory: join(directory, 'host'), hostCapacityPolicy: base.host_policy_profile.capacity,
    authenticate: header => principals.get(header),
    authorization: {
      accountConfiguration: canonical({version: 'actql-execution-account-config/0.1', account_id: 'signed-https-owner',
        entries: [{entry_id: 'owner', outcome: 'allow', principal: {all: true}, connection: {all: true},
          resource: {all: true}, operation: {all: true}, exclusions: []}]}),
      hostKey: {keyId: 'host', privateKey: signingKey.export({type: 'pkcs8', format: 'pem'})},
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: 'checkpoint-reviewer',
        publicKey: reviewerKey.export({type: 'spki', format: 'pem'})}],
      reviewReaders: ['checkpoint-reader'],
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
  const retained = await (await reopened.as('owner')).attach(run.ref);
  assert.equal((await retained.status()).status, 'succeeded');
  assert.deepEqual(await retained.result('answer').all(), [{id: 17}]);
  for (const role of ['reader', 'reviewer']) {
    const participant = await reopened.as(role);
    assert.deepEqual((await participant.checkpoints()).items, []);
    assert.throws(() => participant.newSubmission({nonce: role}), {code: 'SubmissionEpochUnavailable'});
  }
  assertCombinedStoreOpens(t, firstOpen);
});

test('public Local installs a Raw Model provider on the combined Store', async () => {
  const firstOpen = sqliteOpens.length;
  const directory = await mkdtemp(join(tmpdir(), 'actql-raw-model-store-'));
  let client;
  let registrations = 0;
  try {
    const installed = configuration(base);
    client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, hostCapacityPolicy: base.host_policy_profile.capacity,
        authorization: {accountConfiguration: canonical({
          version: 'actql-execution-account-config/0.1', account_id: 'raw-model-store',
          entries: [{entry_id: 'allow', outcome: 'allow', principal: {all: true},
            connection: {all: true}, resource: {all: true}, operation: {all: true}, exclusions: []}],
        })},
        modelInstallation: installed.installation,
        llm: {transport() {
          registrations++;
          return [{providerId: 'models/packed', entryPersistence: 'async',
            bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
            validatePrompt: () => true, physicalPreflight: () => assert.fail('Installation cannot send'),
            quantityCapacity: {limits: {tokens: 1n, costUnits: 0n, durationMs: 1n},
              perAttempt: {tokens: 1n, costUnits: 0n, durationMs: 1n}},
            rawCaptureSelection: {profile: {}, installation: {sdk: null}, probability: undefined,
              retention: {}, metadata: {}, clock: {}, data: {}, selectedAt: 'selected',
              availableUntil: 'available', deleteBy: 'delete', extensionCeilingAt: 'ceiling',
              metadataDeleteBy: 'metadata', selectionAvailable: () => true}}];
        }},
      }});
    assert.equal(registrations, 1);
    const opens = sqliteOpens.slice(firstOpen);
    assert.ok(opens.some(path => path.endsWith('/state/client.sqlite3')));
    assert.deepEqual(opens.filter(path => legacyDatabase.test(path)), []);
  } finally {
    await client?.close();
    await rm(directory, {recursive: true, force: true});
  }
});
