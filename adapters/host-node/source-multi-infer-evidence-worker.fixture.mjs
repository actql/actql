import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {appendFileSync, existsSync, readFileSync, writeFileSync} from 'node:fs';
import {generateKeyPairSync, sign} from 'node:crypto';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {inspect} from 'node:util';
import {prepareTextSourceInput} from '../connectors/duckdb/test/text-source-input.fixture.mjs';
import {packedInferHttpPeer} from '../../scripts/fixtures/packed-infer-http-peer.mjs';
import {stopAfterCommittedModelSettlement} from '../../scripts/fixtures/committed-model-settlement.fixture.mjs';
import {createCaptureSink} from '../../examples/infer-evaluation/capture-sink.mjs';

import {createServer as httpsServer} from 'node:https';
import {createServer as httpServer} from 'node:http';
import {execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';

// Run completion does not wait for its optional Evidence projection. Observe
// this fixture's actual sink write before reading that same original receipt.
// A later process can read an already committed receipt without waiting for a
// new projection; lookup still refuses a missing original receipt.
function captureSinkWithCompletion(original, targets, observeRecord, observeCapture) {
  const writes = new Map(targets.map(target => {
    const completion = Promise.withResolvers();
    // record may fail before lookup starts. Keep that exact rejection for the
    // later lookup without creating an unrelated unhandled rejection.
    void completion.promise.catch(() => {});
    return [target, {...completion, started: false}];
  }));
  return Object.freeze({...original,
    capture(value) {
      observeCapture();
      return original.capture(value);
    },
    pendingBytes: original.pendingBytes.bind(original),
    cleanupPending: original.cleanupPending.bind(original),
    async record(receipt) {
      const completion = writes.get(receipt.target);
      if (completion) completion.started = true;
      try {
        const result = await original.record(receipt);
        observeRecord(receipt.target);
        completion?.resolve(receipt.subject);
        return result;
      } catch (cause) {
        completion?.reject(cause);
        throw cause;
      }
    },
    async lookup(subject, target) {
      const completion = writes.get(target);
      assert.ok(completion, 'Only the two declared Evidence targets are observed');
      let committed;
      try {committed = await original.lookup(subject, target);}
      catch (cause) {if (cause?.code !== 'EvidenceOriginalMissing') throw cause;}
      if (committed !== undefined && !completion.started) return committed;
      assert.deepEqual(await completion.promise, subject);
      return original.lookup(subject, target);
    }});
}

// Stop before the original journal Write. A separate process will only see
// the committed scope, Entry and settlement records from before this Write.
function stopBeforeModelWrite(namespace, calls, sent, stop) {
  const prepare = DatabaseSync.prototype.prepare;
  DatabaseSync.prototype.prepare = function(sql) {
    const statement = prepare.call(this, sql);
    if (!sql.startsWith('INSERT INTO actql_records(')) return statement;
    const run = statement.run;
    statement.run = (...args) => {
      const table = typeof args[0] === 'object' && args[0] !== null ? args[0]['?1'] : args[0];
      if (table === namespace && calls.length === sent) {
        const [original] = prepare.call(this, "SELECT body FROM actql_records WHERE namespace = 'client_runs'").all();
        assert.ok(original);
        stop(JSON.parse(JSON.parse(Buffer.from(original.body).toString('utf8')).run_definition));
      }
      return Reflect.apply(run, statement, args);
    };
    return statement;
  };
}

const runtime = process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS === undefined ? undefined :
  JSON.parse(await readFile(process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS, 'utf8'));
const {connect} = runtime === undefined
  ? await (await import('./fixtures/source-node-client.mjs')).prepareSourceNodeClient({assemble: false})
  : await import(runtime.client);
const {openInstalledRemoteHttpHost} = await import(runtime?.httpHost ?? '../../packages/local-node/http-host.mjs');
const {providerBindingOriginals} = await import(runtime?.providerFixture ?? '../../scripts/fixtures/model-provider-binding-fixture.mjs');
const {canonical} = await import(runtime?.inferFixture ?? '../../scripts/fixtures/installed-infer-fixture.mjs');
const {program: originalProgram, modelConfiguration, sourceEnvironment, scenarios, instructionsA, expectedColumns} =
  await import(runtime?.sourceInferFixture ?? '../../scripts/fixtures/source-multi-infer-evidence.mjs');
const checked = result => {assert.equal(result.$tag, 1); return result._0;};
const [root, transport, scenarioName = 'unicode', observationMode = 'disabled', phase = 'complete', inputShape] = process.argv.slice(2);
assert(root && ['local', 'https'].includes(transport) && scenarios[scenarioName]);
const scenario = scenarios[scenarioName];
const emptyFirst = inputShape === 'empty-first';
const emptyMiddle = inputShape === 'empty-middle';
const emptyScope = emptyFirst || emptyMiddle;
const firstEvidenceCap = inputShape === 'first-evidence-cap';
const firstEvidenceOnly = inputShape === 'first-evidence-only' || firstEvidenceCap;
const changesEvidenceKind = inputShape === 'successor-entry-capture';
const evaluationTargets = changesEvidenceKind ? ['second_assessment'] :
  firstEvidenceOnly ? ['first_assessment'] : ['first_assessment', 'second_assessment'];
const recordedTargets = [];
let sinkCaptureCalls = 0;
const readingEmptyScope = emptyScope && phase === 'read-empty-first-adopted';
const program = emptyScope ? structuredClone(originalProgram) : originalProgram;
if (emptyFirst) {
  program.id = 'source-multi-infer-empty-first';
  assert.equal(program.stages[1].id, 'first');
  program.stages[1].steps.unshift({filter: 'id < 0'});
  const combine = program.stages.at(-1);
  assert.equal(combine.id, 'combine');
  const join = combine.steps[0];
  join.from = 'second';
  join.join.with = 'first';
  join.join.kind = 'left';
  join.join.select = {
    id: 'left.id', first_outcome: 'right.outcome', first: 'right.value',
    second_outcome: 'left.outcome', second: 'left.value',
  };
}
if (emptyMiddle) {
  program.id = 'source-multi-infer-empty-middle';
  const first = program.stages[1];
  const middle = program.stages[2];
  middle.steps.unshift({filter: 'id < 0'});
  const last = structuredClone(first);
  last.id = 'last';
  last.steps.at(-1).as = 'last_assessment';
  last.results.rows.from = 'last_assessment';
  const combine = program.stages.at(-1);
  combine.inputs.middle = {result: {stage: 'second', result: 'rows'}};
  combine.inputs.second.result.stage = 'last';
  const pair = combine.steps[0];
  pair.as = 'paired';
  combine.steps.splice(1, 0, {from: 'paired', join: {with: 'middle', kind: 'left',
    cardinality: 'one_to_one', max_output_rows: 2, on: [{left: 'id', right: 'id'}],
    select: {...Object.fromEntries(Object.keys(pair.join.select).map(field => [field, 'left.' + field])),
      middle_outcome: 'right.outcome', middle: 'right.value'}}});
  combine.results.rows.fields.push('middle_outcome', 'middle');
  program.stages.splice(3, 0, last);
}
const waitingAdoptedApproval = phase === 'stop-second-adopted';
const approvingBeforeEmptyMiddle = emptyMiddle && phase === 'approve-before-empty-middle-adopted';
const restoringAdoptedApproval = phase === 'approve-second-adopted' || approvingBeforeEmptyMiddle;
const stoppingAdoptedFirstSaved = phase === 'stop-first-saved-adopted';
const restoringAdoptedFirstSaved = phase === 'resume-first-saved-adopted';
const readingAdoptedFirstSaved = phase === 'read-first-saved-adopted';
const stoppingPreflight = phase === 'stop-preflight-adopted';
const recoveringPreflight = phase === 'recover-preflight-adopted';
const stoppingCancellation = phase === 'stop-preflight-cancellation';
const readingCancellation = phase === 'read-preflight-cancellation';
const preflight = /^(entry|settlement|successor|successor-entry|cancellation)-(capture|plain)$/u.exec(inputShape ?? '');
if (stoppingPreflight || recoveringPreflight || stoppingCancellation || readingCancellation) assert.ok(preflight);
const reopeningAdopted = restoringAdoptedApproval || restoringAdoptedFirstSaved ||
  readingAdoptedFirstSaved || readingEmptyScope || recoveringPreflight || readingCancellation;
const approvesSecond = restoringAdoptedApproval || phase === 'approve-second';
const adoptedComparison = scenarioName !== 'unicode' && observationMode === 'sampling-zero' && phase === 'complete';
const adopted = runtime !== undefined && (adoptedComparison || (scenarioName === 'unicode' &&
  observationMode === 'disabled' &&
  (phase === 'complete' || waitingAdoptedApproval || stoppingAdoptedFirstSaved ||
    stoppingPreflight || stoppingCancellation || reopeningAdopted)));
if (emptyScope || stoppingAdoptedFirstSaved || restoringAdoptedFirstSaved ||
    readingAdoptedFirstSaved || stoppingPreflight || recoveringPreflight || stoppingCancellation || readingCancellation) {
  assert(adopted, 'The first-saved fixture uses the adopted installation');
}
const isUrgent = (first, instructions, text) => first && scenarioName !== 'unicode' &&
  (instructions === instructionsA ? text === 'urgent' : text.toLowerCase() === 'urgent');
const modelPeers = [];
const pendingResponse = stoppingCancellation ? Promise.withResolvers() : undefined;
function serialInferProgram() {
  const serial = structuredClone(program);
  serial.id = 'unsupported-serial-infer-evidence';
  serial.stages[2].inputs.items.result.stage = 'first';
  serial.stages[2].steps[1].infer.input = {text: {literal: 'downstream'}};
  return serial;
}
const approval =
  ['stop-second-waiting', 'approve-second'].includes(phase);
let client, host, server, collector, telemetry, sourceProbe, otlpRequests = 0;
try {
  const environment = runtime?.environment ?? new URL('../../spec/local-check-environment.json', import.meta.url);
  const base = JSON.parse(await readFile(environment, 'utf8'));
  const sourceInput = runtime?.sourceEnvironment ?? new URL('./fixtures/query-amount-environment.json', import.meta.url);
  const source = sourceEnvironment(JSON.parse(await readFile(sourceInput, 'utf8')), base.host_policy_profile);
  const sourceFixture = await prepareTextSourceInput(root, scenario.rows, runtime?.duckdbRequire, reopeningAdopted);
  const {database} = sourceFixture;
  let installed = modelConfiguration(base, scenario);
  const accountConfiguration = canonical({version: 'actql-execution-account-config/0.1', account_id: 'source-evidence-fixture',
    entries: approval ? [
      {entry_id: 'first-infer', outcome: 'allow', principal: {all: true}, connection: {all: true},
        resource: {any_of: [installed.tasks[0].contract_cid]}, operation: {any_of: ['infer']}, exclusions: []},
      {entry_id: 'second-infer', outcome: 'delegate', principal: {all: true}, connection: {all: true},
        resource: {any_of: [installed.tasks[1].contract_cid]}, operation: {any_of: ['infer']}, exclusions: []},
      {entry_id: 'source', outcome: 'allow', principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []},
    ] : [{entry_id: 'allow', outcome: 'allow', principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {all: true}, exclusions: []}]});
  const sourceProfilePath = join(root, 'source-profile.json');
  let keys;
  if (!adopted) {
    await writeFile(sourceProfilePath, canonical({version: 'actql-installed-duckdb-source/0.1', database,
      schema: 'main', table: 'records', sourceRef: 'connector://crm/main/r#v',
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
      checkEnvironmentWire: canonical(source), accountConfigurationWire: accountConfiguration}));
    const keyPath = join(root, 'host-keys.json');
    if (!existsSync(keyPath)) {
      const keys = generateKeyPairSync('ed25519');
      await writeFile(keyPath, JSON.stringify({privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'}),
        publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}), {mode: 0o600});
    }
    keys = JSON.parse(await readFile(keyPath, 'utf8'));
  }
  const callPath = join(root, 'provider-calls.jsonl');
  const sourcePath = join(root, 'source-calls.jsonl');
  const readLines = path => existsSync(path) ? readFileSync(path, 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse) : [];
  const priorSourceReads = reopeningAdopted
    ? JSON.parse(await readFile(join(root, readingEmptyScope ? inputShape + '-result.json' : 'stop.json'), 'utf8')).sourceCalls : 0;
  const sourceReads = () => adopted ? priorSourceReads + sourceProbe.snapshot().sourceReads : readLines(sourcePath).length;
  const observed = [], calls = readLines(callPath);
  const destination = 'local:source-multi-infer-evaluator';
  const sink = captureSinkWithCompletion(await createCaptureSink({directory: join(root, 'evidence'), destination,
    maxBytes: 131072, maxPendingBytes: 1048576, retentionMs: 300000,
    authorize: facts => facts.destination === destination}), evaluationTargets,
  target => recordedTargets.push(target), () => {sinkCaptureCalls++;});
  if (observationMode === 'sampling-zero') {
    const {createNodeHostObservability} = await import(runtime?.observation ?? '../../packages/otel-node/index.mjs');
    collector = httpServer((request, response) => {otlpRequests++; request.resume(); response.end();}).listen(0, '127.0.0.1');
    await once(collector, 'listening');
    telemetry = createNodeHostObservability({environment: false,
      traces: {endpoint: `http://127.0.0.1:${collector.address().port}/v1/traces`, sampleRate: 0}});
    assert.equal(telemetry.configuration().signals.traces.enabled, true);
    assert.equal(telemetry.configuration().signals.traces.sampleRate, 0);
  } else assert.equal(observationMode, 'disabled');
  const captureScopes = [];
  const inferEvidence = {target: evaluationTargets, destination,
    ...(changesEvidenceKind && restoringAdoptedFirstSaved ? {kind: 'typed-input'} : {}),
    maxBytes: firstEvidenceCap && stoppingAdoptedFirstSaved ? 4096 : 262144, sink, authorizeCapture(scope) {
      captureScopes.push(scope);
      return (!changesEvidenceKind || scope.kind === 'full') &&
        JSON.parse(scope.policy.wire).unknown_provenance === true;
    }};
  function observe(name, detail) {
    observed.push({name, detail});
    if (name === 'acquisition_started') appendFileSync(sourcePath, JSON.stringify({pid: process.pid, detail}) + '\n');
  }
  let adoptedInstallation;
  if (adopted && !readingAdoptedFirstSaved && !readingEmptyScope) {
    const certificate = join(root, 'host.crt');
    const endpointFile = join(root, 'adopted-model-endpoints.json');
    const originalEndpoints = reopeningAdopted
      ? JSON.parse(await readFile(endpointFile, 'utf8')) : undefined;
    if (!reopeningAdopted) {
      execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', join(root, 'host.key'),
        '-out', certificate, '-days', '1', '-subj', '/CN=localhost',
        '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {stdio: 'ignore'});
    }
    const tls = {key: await readFile(join(root, 'host.key')), cert: await readFile(certificate)};
    const endpoints = [];
    for (const [index, instructions] of [scenario.firstInstructions, scenario.secondInstructions].entries()) {
      const peer = packedInferHttpPeer(tls, text => {
        const row = scenario.rows.find(row => row.amount === text);
        assert(row);
        const identity = `source-evidence-${index}-${row.id}`;
        const providerRequestId = emptyMiddle
          ? `${identity}-${calls.filter(call => call.providerRequestId.startsWith(identity + '-')).length}`
          : identity;
        assert(!calls.some(call => call.providerRequestId === providerRequestId));
        calls.push({providerRequestId, taskCid: installed.tasks[index].contract_cid,
          key: [row.id], instructions, text});
        appendFileSync(callPath, JSON.stringify(calls.at(-1)) + '\n');
        if (pendingResponse) {
          pendingResponse.resolve();
          return new Promise(() => {});
        }
        return {id: providerRequestId, risk: isUrgent(index === 0, instructions, text) ? 'high' : 'low', reason: text};
      }, {instructions});
      modelPeers.push(peer);
      const port = originalEndpoints === undefined ? 0 : Number(new URL(originalEndpoints[index]).port);
      peer.server.listen(port, '127.0.0.1');
      await once(peer.server, 'listening');
      endpoints.push(`https://localhost:${peer.server.address().port}/v1/chat/completions`);
    }
    if (reopeningAdopted) assert.deepEqual(endpoints, originalEndpoints);
    else {
      const adopter = process.env.ACTQL_TEST_MULTI_INFER_SOURCE_ADOPTER ??
        fileURLToPath(new URL('../../scripts/fixtures/native-source-multi-infer-adoption.mjs', import.meta.url));
      execFileSync(process.execPath, [adopter, root, transport, database, certificate,
        typeof environment === 'string' ? environment : fileURLToPath(environment),
        typeof sourceInput === 'string' ? sourceInput : fileURLToPath(sourceInput), ...endpoints, scenarioName,
        ...(waitingAdoptedApproval ? [emptyMiddle ? '--delegate-first-model' : '--delegate-second-model'] :
          stoppingCancellation ? ['--allow-cancellation'] : [])],
      {timeout: 30000, stdio: 'inherit'});
      if (waitingAdoptedApproval || stoppingAdoptedFirstSaved || stoppingPreflight || stoppingCancellation) {
        await writeFile(endpointFile, JSON.stringify(endpoints));
      }
    }
  }
  if (adopted) {
    const directory = join(root, 'host');
    const model = JSON.parse(await readFile(join(directory, 'source/environment.json'), 'utf8'));
    installed = {tasks: installed.tasks.map(task => {
      const adoptedTask = model.model_task_contracts.find(candidate => candidate.task_id === task.task_id);
      assert(adoptedTask);
      return adoptedTask;
    })};
    sourceProbe = sourceFixture.observe(directory);
    adoptedInstallation = {directory, ...(preflight?.[2] === 'plain' ? {} : {inferEvidence}),
      ...(telemetry === undefined ? {} : {observation: telemetry.connection})};
    if (stoppingPreflight) {
      const boundary = preflight[1];
      const entry = boundary === 'entry' || boundary === 'successor-entry';
      const sent = {entry: 0, settlement: 1, successor: 3, 'successor-entry': 2}[boundary];
      stopBeforeModelWrite(entry ? 'client_model_call_originals' : 'client_model_call_settlements', calls, sent, definition => {
        assert.equal(sourceReads(), 1);
        writeFileSync(join(root, 'stop.json'), JSON.stringify({pid: process.pid,
          runId: definition.run_id, detail: {runDefinitionCid: definition.run_definition_cid},
          ...(changesEvidenceKind ? {captureScopes: captureScopes.map(({kind, target, maxCalls, calls}) =>
            ({kind, target, maxCalls, slots: calls.map(call => call.modelCallSlotCid)}))} : {}),
          calls, sourceCalls: sourceReads()}));
        process.exit(77);
      });
    }
    if (stoppingAdoptedFirstSaved) {
      stopAfterCommittedModelSettlement({slot: 1, stop(boundary, detail, runId) {
        assert.equal(calls.length, 2);
        assert(calls.every(call => call.taskCid === installed.tasks[0].contract_cid));
        assert.equal(sourceReads(), 1);
        writeFileSync(join(root, 'stop.json'), JSON.stringify({pid: process.pid,
          boundary, detail, runId, calls, sourceCalls: sourceReads(),
          ...(firstEvidenceCap ? {
            captureLimits: captureScopes.map(({target, maxBytes}) => ({target, maxBytes})),
          } : {})}));
        process.exit(77);
      }});
    }
  }
  const installation = adoptedInstallation ?? {
    ...(telemetry === undefined ? {} : {observation: telemetry.connection}),
    directory: join(root, 'host'), sourceProfilePath, modelInstallation: installed.installation,
    // Both publications retain the same finite Host policy across processes.
    hostCapacityPolicy: base.host_policy_profile.capacity,
    inferEvidence,
    authorization: {accountConfiguration,
      hostKey: {keyId: 'fixture-host', privateKey: keys.privateKey},
      reviewers: [{keyId: 'fixture-reviewer', reviewerId: 'fixture-reviewer', principalId: userInfo().username,
        publicKey: keys.publicKey}],
      reviewReaders: [userInfo().username],
      observe,
      async faultInjection(name, detail) {
        if (phase === 'stop-second-waiting' && name === 'infer_waiting_checkpoint') {
          const page = await client.checkpoints();
          const summary = page.items.find(item => item.checkpointCid === detail.checkpointCid);
          assert(summary);
          const review = JSON.parse(new TextDecoder().decode((await client.reviewCheckpoint(summary)).bytes));
          assert.equal(calls.length, 2);
          writeFileSync(join(root, 'stop.json'), JSON.stringify({pid: process.pid, boundary: name, detail,
            calls, sourceCalls: readLines(sourcePath).length, summary, review}));
          process.exit(77);
        }
      }},
    llm: {transport: moon => [{providerId: 'models/packed',
      bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
      invoke() {assert.fail('unprepared Model dispatch');},
      validatePrompt(taskCid, selector, wire) {
        return installed.tasks.some(task => task.contract_cid === taskCid) && selector === 'packed-risk-model' &&
          JSON.parse(wire).format === 'packed-risk/0.1';
      },
      // Two admitted two-call contracts each retain 1000ms. The shared Run
      // covers both complete 66-token/1000ms envelopes without refunding either.
      quantityCapacity: {limits: {tokens: 132n, costUnits: 0n, durationMs: 2000n},
        perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
      observeEgress: () => ({_0: 'public', _1: 'fixture-region', _2: false, _3: false}),
      physicalPreflight: request => {
        const text = JSON.parse(moon.clientProgramModelRequestInput(request, 'text'));
        const input = JSON.parse(moon.clientProgramModelRequestInputFrame(request));
        const task = installed.tasks.find(value => value.contract_cid === input.model_task_contract_cid);
        assert(task);
        const first = task.task_id === 'model-task:first-assessment.v1';
        const instructions = first ? scenario.firstInstructions : scenario.secondInstructions;
        const renderedInput = canonical({instructions, text});
        const contextManifest = canonical({promptTemplateCid: task.prompt_template_cid,
          selectedFields: ['text'], retrievalPolicy: 'none', knownExternalContext: [], providerHiddenContext: 'unknown'});
        return moon.clientProgramModelRequestPreflight(() => ({_0: true,
          _1: checked(moon.clientProgramModelPhysicalEvidencePlan(request, 1000n, 33n, 0n, 500n,
            renderedInput, contextManifest, () => {
            calls.push({slotCid: input.model_call_slot_cid,
              semanticRequestCid: input.semantic_request_cid,
              taskCid: task.contract_cid, key: input.key, instructions, text});
            appendFileSync(callPath, JSON.stringify(calls.at(-1)) + '\n');
            const urgent = isUrgent(first, instructions, text);
            return moon.clientProgramModelResponse(request, canonical({risk: urgent ? 'high' : 'low', reason: text}),
              'packed-risk-model', `source-evidence-${calls.length}`, 1n, 2n, new Date().toISOString());
          }))}), () => true);
      },
    }]},
  };
  if (transport === 'https') {
    if (!existsSync(join(root, 'host.crt'))) execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
    const certificate = await readFile(join(root, 'host.crt'));
    setDefaultCACertificates([...getCACertificates('default'), certificate.toString()]);
    const account = adopted ? await readFile(join(installation.directory, 'source/account.json')) : undefined;
    const principal = adopted ? 'operator' : userInfo().username;
    host = await openInstalledRemoteHttpHost({...installation,
      ...(adopted ? {authorization: {principal, connection: 'cli', realization: 'duckdb-acquired',
        currentAccount: subject => subject === principal ? account : undefined, observe}} : {}),
      authenticate: header => header === 'Bearer synthetic-evidence' ? principal : undefined});
    server = httpsServer({key: await readFile(join(root, 'host.key')), cert: certificate}, host.handler).listen(0, '127.0.0.1');
    await once(server, 'listening');
    client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${server.address().port}/`, token: 'synthetic-evidence', durability: 'durable'});
  } else client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: adopted ? {...installation, authorization: {observe}} : installation});
  let run;
  if (restoringAdoptedFirstSaved || readingAdoptedFirstSaved || recoveringPreflight || readingCancellation) {
    const submissionRef = JSON.parse(await readFile(join(root, 'submission-ref.json'), 'utf8'));
    const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    const found = await client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready', inspect(found));
    assert.deepEqual(found.submissionRef, submissionRef);
    assert.equal(found.admission.ref.runDefinitionCid, stopped.detail.runDefinitionCid);
    run = restoringAdoptedFirstSaved || recoveringPreflight
      ? await client.run(program, {submissionRef})
      : await client.attach(found.admission.ref);
    assert.deepEqual(run.ref, found.admission.ref);
  } else if (approvesSecond || readingEmptyScope || phase === 'resume') {
    const submissionRef = JSON.parse(await readFile(join(root, 'submission-ref.json'), 'utf8'));
    const found = await client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready', inspect(found));
    run = await client.attach(found.admission.ref);
    assert.deepEqual(run.ref, JSON.parse(await readFile(join(root, 'run-ref.json'), 'utf8')));
    if (approvesSecond) {
      const saved = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
      const page = await client.checkpoints();
      const summary = page.items.find(item => item.checkpointCid === saved.summary.checkpointCid);
      assert.deepEqual(summary, saved.summary);
      const review = JSON.parse(new TextDecoder().decode((await client.reviewCheckpoint(summary)).bytes));
      assert.deepEqual(review, saved.review);
      const precedingCalls = emptyFirst || approvingBeforeEmptyMiddle ? 0 : 2;
      assert.equal(calls.length, precedingCalls, 'the waiting INFER must remain unsent before approval');
      assert.equal((await run.status()).status, 'waiting_checkpoint');
      let signer = {keyId: 'fixture-reviewer', reviewerId: 'fixture-reviewer',
        sign: bytes => sign(null, bytes, keys.privateKey)};
      if (restoringAdoptedApproval) {
        const configuration = join(installation.directory, 'source');
        const {native: {model_reviewer: reviewer}} = JSON.parse(await readFile(join(configuration, 'model-reviewer.json'), 'utf8'));
        const privateKey = await readFile(join(configuration, reviewer.key_id + '.pem'), 'utf8');
        signer = {keyId: reviewer.key_id, reviewerId: reviewer.reviewer_id, sign: bytes => sign(null, bytes, privateKey)};
      }
      const resolution = await client.resolveCheckpoints([{checkpoint: summary, decision: 'approved'}], {signer});
      assert.equal(resolution.results[0].status, 'committed');
    }
  } else {
    const submissionRef = client.newSubmission({nonce: 'source-two-infers'});
    await writeFile(join(root, 'submission-ref.json'), JSON.stringify(submissionRef));
    const submitted = client.run(program, {submissionRef}).catch(error => {
      console.error(inspect({error, observed, calls}, {depth: 12})); throw error;
    });
    if (stoppingCancellation) {
      // The original submit can remain active while the provider is held.
      // Use the already admitted Run to send cancellation on the public path.
      await Promise.race([pendingResponse.promise, submitted.then(() => {
        assert.fail('The provider must enter during the original submission');
      })]);
      const admitted = await client.lookupSubmission(submissionRef);
      assert.equal(admitted.kind, 'ready', inspect(admitted));
      assert.deepEqual(admitted.submissionRef, submissionRef);
      run = await client.attach(admitted.admission.ref);
      assert.deepEqual(run.ref, admitted.admission.ref);
    } else {
      run = await submitted;
    }
    await writeFile(join(root, 'run-ref.json'), JSON.stringify(run.ref));
  }
  if (stoppingCancellation) {
    const before = await run.status();
    assert.equal(before.status, 'running');
    assert.equal(before.result_available, false);
    assert.equal(before.control?.cancellation_requested, false);
    assert.equal(before.control?.physical_stop, 'unknown');
    const execute = DatabaseSync.prototype.exec;
    DatabaseSync.prototype.exec = function(sql) {
      const outcome = execute.call(this, sql);
      if (sql !== 'COMMIT' ||
          this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() === undefined) return outcome;
      const stored = this.prepare(`SELECT revision, body FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
        .get(run.ref.runDefinitionCid);
      if (!stored) return outcome;
      const {cancellation_head: head} = JSON.parse(Buffer.from(stored.body).toString('utf8'));
      if (!head) return outcome;
      const accepted = this.prepare(`SELECT 1 FROM actql_records WHERE namespace = 'client_cancellations'
        AND record_key = ? AND json_extract(CAST(body AS TEXT), '$.action') = 'accepted'`).get(head.record_key);
      if (!accepted) return outcome;
      assert.equal(calls.length, 1);
      assert.equal(sourceReads(), 1);
      writeFileSync(join(root, 'stop.json'), JSON.stringify({pid: process.pid, runId: before.run_id,
        detail: {runDefinitionCid: run.ref.runDefinitionCid}, revision: stored.revision,
        calls, sourceCalls: sourceReads()}));
      process.exit(77);
    };
    await run.cancel({cancelId: 'preflight-pending-model', expectedRevision: before.control.revision});
    assert.fail('Expected the original accepted cancellation Write');
  }
  // A public wait may expose durable Waiting before the driver's stop hook.
  // Only the confirmed hook above ends this child; the parent bounds failure.
  if (phase === 'stop-second-waiting') {
    process.once('beforeExit', () => console.error(inspect({observed, calls}, {depth: 8})));
    await new Promise(() => {});
  }
  let terminal = readingAdoptedFirstSaved || readingEmptyScope || recoveringPreflight || readingCancellation
    ? await run.status() : await run.wait();
  // Resolving a Checkpoint publishes Resuming before its background owner
  // returns. Observe that transition through the SDK; it is not completion.
  while (approvesSecond &&
      ['resuming', 'running'].includes(terminal.status)) {
    await new Promise(resolve => setTimeout(resolve, 20));
    terminal = await run.wait();
  }
  if (waitingAdoptedApproval || approvingBeforeEmptyMiddle) {
    assert.equal(terminal.status, 'waiting_checkpoint');
    const page = await client.checkpoints();
    const summary = page.items.find(item => item.checkpointCid === terminal.checkpoint.checkpoint_cid);
    assert(summary);
    assert.equal(summary.kind, 'model_invocation');
    const review = JSON.parse(new TextDecoder().decode((await client.reviewCheckpoint(summary)).bytes));
    assert.equal(sourceReads(), 1);
    assert.equal(calls.length, (emptyScope && waitingAdoptedApproval) ? 0 : 2);
    assert(calls.every(call => call.taskCid === installed.tasks[0].contract_cid));
    writeFileSync(join(root, 'stop.json'), JSON.stringify({pid: process.pid,
      boundary: 'infer_waiting_checkpoint', calls, sourceCalls: sourceReads(), summary, review}));
    process.exit(77);
  }
  if (readingCancellation) {
    const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    assert.equal(terminal.run_id, stopped.runId);
    assert.equal(terminal.control?.cancellation_requested, true);
    assert.equal(terminal.control?.physical_stop, 'unknown');
    assert.equal(terminal.result_available, false);
    assert.deepEqual(readLines(callPath), stopped.calls);
    assert.equal(sourceReads(), stopped.sourceCalls);
    await writeFile(join(root, 'preflight-recovery.json'), JSON.stringify({pid: process.pid, ref: run.ref, terminal}));
  } else if (recoveringPreflight) {
    assert.equal(terminal.status, 'needs_reconciliation');
    assert.equal(terminal.result_available, false);
    const stopped = JSON.parse(await readFile(join(root, 'stop.json'), 'utf8'));
    assert.equal(terminal.run_id, stopped.runId);
    assert.deepEqual(calls, stopped.calls);
    assert.equal(sourceReads(), stopped.sourceCalls);
    await writeFile(join(root, 'preflight-recovery.json'), JSON.stringify({pid: process.pid,
      status: terminal.status, physicalStop: terminal.control?.physical_stop}));
  } else if (emptyScope) {
    assert.equal(terminal.status, 'succeeded');
    assert.equal(calls.length, emptyFirst ? 2 : 4);
    const expectedTask = installed.tasks[emptyFirst ? 1 : 0];
    assert(calls.every(call => call.taskCid === expectedTask.contract_cid));
    assert.equal(sourceReads(), 1);
    if (readingEmptyScope) {
      assert.deepEqual(await run.result('answer').all(),
        scenario.expected.map(row => emptyFirst
          ? {...row, first_outcome: null, first: null}
          : {...row, middle_outcome: null, middle: null}));
      const physical = sourceProbe.snapshot();
      assert.equal(physical.sourceReadSessions, 0);
      assert.equal(physical.sourceProviderOpens.length, 0);
      assert.equal(captureScopes.length, 0);
      assert.deepEqual(readLines(callPath), calls);
    }
    const observation = readingEmptyScope ? 'cold' : 'result';
    await writeFile(join(root, `${inputShape}-${observation}.json`), JSON.stringify({
      pid: process.pid, ref: run.ref, calls, sourceCalls: sourceReads(), physicalStop: terminal.control?.physical_stop,
    }));
  } else if (readingAdoptedFirstSaved) {
    assert.equal(terminal.status, 'succeeded');
    assert.equal(terminal.result_available, true);
    const result = run.result('answer');
    const description = await result.describe();
    assert.deepEqual(description.columns, expectedColumns);
    const rows = await result.all();
    assert.deepEqual(rows, scenario.expected);
    const physical = sourceProbe.snapshot();
    assert.equal(physical.sourceReadSessions, 0);
    assert.equal(physical.sourceProviderOpens.length, 0);
    assert.equal(captureScopes.length, 0);
    assert.deepEqual(readLines(callPath), calls);
    await writeFile(join(root, 'first-saved-cold.json'), JSON.stringify({
      pid: process.pid, ref: run.ref, terminal, description, rows, calls, sourceCalls: sourceReads(),
    }));
  } else {
  if (terminal.status !== 'succeeded') {
    await writeFile(join(root, 'failed-recovery.json'), JSON.stringify({pid: process.pid,
      phase, ref: run.ref, terminal, observed, calls, sourceCalls: sourceReads()}));
    console.error(inspect({terminal, observed, calls}, {depth: 8}));
  }
  assert.equal(terminal.status, 'succeeded');
  for (const peer of modelPeers) peer.assertHealthy();
  const result = run.result('answer');
  const description = await result.describe();
  assert.deepEqual(description.columns, expectedColumns);
  assert.deepEqual(await result.all(), scenario.expected);
  assert.equal(calls.length, 4);
  assert.equal(sourceReads(), 1);
  if (adopted) {
    const physical = sourceProbe.snapshot();
    const adoptedDatabase = sourceFixture.adoptedDatabase(installation.directory);
    const requiredReads = reopeningAdopted ? [] : [adoptedDatabase];
    assert.equal(physical.sourceReadSessions, requiredReads.length);
    assert.deepEqual(physical.sourceReadCommands.map(command => command.database), requiredReads);
    assert.deepEqual(physical.sourceProviderOpens, requiredReads);
  }
  if (!adopted && scenarioName === 'unicode' && phase === 'complete') {
    // The original bound Check discloses this Host's downstream Model-input
    // implementation limit. This is not a complete language-validity verdict.
    await assert.rejects(client.run(serialInferProgram(),
      {submissionRef: client.newSubmission({nonce: 'serial-infer-negative'})}),
      error => error.code === 'SubmissionPreparationFailed' &&
        error.outcome?.problem?.code === 'ClientProgramUnsupported' &&
        error.outcome.problem.classification === 'implementation_limit');
    assert.equal(calls.length, 4, 'the refused downstream INFER must not send');
    assert.equal(observed.filter(item => item.name === 'acquisition_started').length, 1);
  }
  const subject = {runDefinitionCid: run.ref.runDefinitionCid, authorityScopeCid: run.ref.authorityScopeCid};

  const manifests = [];
  for (const target of evaluationTargets) {
    const receipt = await sink.lookup(subject, target);
    if (!adopted) {
      assert.equal(receipt.manifest.status, 'complete');
      assert.equal(receipt.manifest.items.length, 2);
      const scopes = captureScopes.filter(scope => scope.target === target && scope.subject.runDefinitionCid === subject.runDefinitionCid);
      assert.equal(scopes.length, 1);
      assert.equal(scopes[0].maxCalls, 2);
      assert.deepEqual(scopes[0].calls.map(call => call.modelCallSlotCid),
        receipt.manifest.items.map(item => item.modelCallSlotCid));
    }
    manifests.push(receipt);
  }
  assert.equal(sink.pendingBytes(), 0);
  assert.equal(sink.cleanupPending(), false);
  await telemetry?.close(); telemetry = undefined;
  assert.equal(otlpRequests, 0);
  const originalSourcePolicy = source.contract_registry.find(value => value.kind === 'data_policy').cid;
  await writeFile(join(root, 'recovery.json'), JSON.stringify({subject, manifests, pid: process.pid,
    scenario: scenarioName, observationMode, otlpRequests, originalSourcePolicy,
    modelTaskCids: installed.tasks.map(task => task.contract_cid),
    ...(adopted ? {transport, captureScopes: captureScopes.filter(scope => scope.subject.runDefinitionCid === subject.runDefinitionCid)
      .map(({kind, target, maxCalls, calls}) => ({...(changesEvidenceKind ? {kind} : {}),
        target, maxCalls, slots: calls.map(call => call.modelCallSlotCid)}))} : {}),
    ...(firstEvidenceOnly || changesEvidenceKind ? {sinkCaptureCalls} : {}),
    calls, sourceCalls: sourceReads(), terminal, description, ref: run.ref, revision: runtime?.revision}));
  if (adopted && scenarioName === 'unicode' && phase === 'complete') {
    // Persist the positive original inventory independently from the negative
    // submission so the new process can grade the two contracts separately.
    const serial = serialInferProgram();
    const checks = {};
    for (const scope of ['template_only', 'bound_input']) {
      checks[scope] = await client.check(serial, {kind: 'program', scope});
    }
    const submissionRef = client.newSubmission({nonce: 'serial-infer-negative'});
    const refusal = await client.run(serial, {submissionRef}).then(
      () => assert.fail('the downstream INFER must be refused'),
      error => ({code: error.code, problem: error.outcome?.problem?.code,
        classification: error.outcome?.problem?.classification}));
    assert.equal(calls.length, 4, 'the refused downstream INFER must not send');
    assert.equal(sourceReads(), 1);
    await writeFile(join(root, 'serial-infer-refusal.json'), JSON.stringify({checks, refusal,
      sourceCalls: sourceReads(), providerCalls: calls.length}));
  }
  }
} finally {
  await client?.close();
  for (const {server: modelServer} of modelPeers) {
    modelServer.closeAllConnections();
    if (modelServer.listening) await new Promise(resolve => modelServer.close(resolve));
  }
  if (server) {server.closeAllConnections(); await new Promise(resolve => server.close(resolve));}
  await host?.close();
  sourceProbe?.restore();
  await telemetry?.close();
  if (collector) await new Promise(resolve => collector.close(resolve));
}
if (firstEvidenceOnly || changesEvidenceKind) {
  assert.deepEqual(recordedTargets, readingAdoptedFirstSaved ? [] : evaluationTargets);
  if (firstEvidenceCap || changesEvidenceKind || readingAdoptedFirstSaved) assert.equal(sinkCaptureCalls, 0);
}
