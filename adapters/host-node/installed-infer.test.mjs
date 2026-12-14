import assert from 'node:assert/strict';
import {readCombinedModelEvidence, readCombinedModelEvidenceFile} from '../../scripts/fixtures/model-custody-fixture.mjs';
import {providerBindingOriginals} from '../../scripts/fixtures/model-provider-binding-fixture.mjs';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm} from 'node:fs/promises';
import {existsSync} from 'node:fs';
import {createServer} from 'node:https';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test from 'node:test';
import {inspect} from 'node:util';
import {connect, getSubmissionInput, getSubmissionOutcome} from '../../packages/sdk/index.mjs';
import {canonicalJson, contentCid} from './local-account-config.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {observeCombinedRunJournal, registerSqliteOpenRecorder} from './fixtures/sqlite-open-record.fixture.mjs';

// Publish Model declarations under the SAME explicit operator policy as the
// Host. The ordinary Local default now selects its own nominal row ceiling;
// these fixtures retain their original spec policy and business assertions.
const fixtureHostCapacityPolicy = Object.freeze(JSON.parse(await readFile(new URL(
  '../../spec/local-check-environment.json', import.meta.url), 'utf8')).host_policy_profile.capacity);

function retainModelFixtureOriginals(installation) {
  // Freeze the same authored entries after each case finishes its mutations.
  // An absent optional inventory stays empty, never a fabricated contract.
  installation.executionContracts ??= [];
  installation.dependencyBodies ??= [];
  for (const entries of [installation.executionContracts, installation.dependencyBodies]) {
    for (const entry of entries) Object.freeze(entry);
    Object.freeze(entries);
  }
  return Object.freeze(installation);
}

const oneRowInfer = (objectProjection = false, keep = false) => {
  const program = {version: 'actql/0.1', id: 'installed-infer',
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {id: {type: 'string', nullable: false},
      text: {type: 'string', nullable: true}},
      rows: [{id: 'a', text: 'hello'}]}, as: 'input'},
    {assert_rows: {unique_by: ['id']}, as: 'unique'},
    {infer: {contract: 'model-task:risk-score.v1', key: 'id',
      input: {text: {field: 'text'}}}, as: 'captured'},
  ], results: {captured: {from: 'captured',
    fields: ['id', 'outcome', 'value']}}}],
  results: {answer: {from: {stage: 'main', result: 'captured'}}}};
  if (keep) {
    program.stages[0].steps.push(
      {join: {with: 'unique', kind: 'inner', cardinality: 'one_to_one',
        on: [{left: 'id', right: 'id'}], select: {
          id: 'right.id', note: 'right.text', key: 'left.id',
          outcome: 'left.outcome', value: 'left.value',
        }}},
      {derive: {assessment: {object: {
        input_key: {object: {id: {field: 'key'}}},
        outcome: {field: 'outcome'}, value: {field: 'value'},
      }}}},
      {select: ['id', 'note', 'assessment']},
      {filter: {eq: [{property: {value: {field: 'assessment'}, name: 'outcome'}},
        {literal: 'ok'}]}},
      {derive: {risk: {property: {value: {property: {
        value: {field: 'assessment'}, name: 'value'}}, name: 'risk'}}}},
      {select: ['id', 'note', 'risk'], as: 'kept'},
    );
    program.stages[0].results.captured = {from: 'kept', fields: ['id', 'note', 'risk']};
  } else if (objectProjection) {
    program.stages[0].steps.push(
      {derive: {assessment: {object: {
        input_key: {object: {id: {field: 'id'}}},
        outcome: {field: 'outcome'}, value: {field: 'value'},
      }}}},
      {select: ['assessment'], as: 'wrapped'},
    );
    program.stages[0].results.captured = {from: 'wrapped', fields: ['assessment']};
  }
  return program;
};

// VALUES must not author opaque-reference contracts, even with NULL/no rows.
// Positive Content inputs must come from an installed Source or SERIALIZE.
function authoredMediaValues(empty = false) {
  const program = oneRowInfer();
  const steps = program.stages[0].steps;
  steps[0].values.schema = {id: {type: 'string', nullable: false},
    document: {type: 'content_ref', nullable: true, media_type: 'application/pdf'}};
  steps[0].values.rows = empty ? [] : [{id: 'a', document: null}];
  steps[2].infer.input = {document: {field: 'document'}};
  return program;
}

async function modelConfiguration() {
  const base = JSON.parse(await readFile(new URL(
    '../../spec/local-check-environment.json', import.meta.url), 'utf8'));
  const taskSource = await readFile(new URL(
    '../../src/stage_results/infer_program_test.mbt', import.meta.url), 'utf8');
  const task = JSON.parse(taskSource.match(/let body =\n\s+#\|(.+)/u)[1]);
  const {evidence_bundle_cid: ignored, ...body} = base;
  void ignored;
  body.model_task_contracts = [task];
  return {task, installation: {environmentWire: canonicalJson({...body,
    evidence_bundle_cid: contentCid(body)})}};
}

function diagnosticAuthorization(observe) {
  const keys = generateKeyPairSync('ed25519');
  return {observe,
    hostKey: {keyId: 'fixture-host', privateKey: keys.privateKey.export({
      type: 'pkcs8', format: 'pem'})},
    reviewers: [{keyId: 'fixture-reviewer', reviewerId: 'fixture-reviewer',
      principalId: userInfo().username,
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}]};
}

function assertNoAcceptedRun(root, physicalStarts) {
  assert.equal(physicalStarts(), 0);
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const hostRoot = join(root, 'state');
  assert.equal(existsSync(join(hostRoot, 'requests', 'client-requests.sqlite3')), false);
  const path = join(hostRoot, stateDirectory, journalDatabaseFile);
  if (!existsSync(path)) return;
  const journal = new DatabaseSync(path, {readOnly: true});
  try {
    assert.equal(journal.prepare('PRAGMA application_id').get().application_id,
      localSqliteCombinedFormat.applicationId);
    assert.equal(journal.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_runs'")
      .get().count, 0);
  } finally { journal.close(); }
}

function assertPreparationRefusal(error, kind, code) {
  assert.equal(error.code, kind === 'not_accepted'
    ? 'SubmissionNotAccepted' : 'SubmissionPreparationFailed');
  const outcome = getSubmissionOutcome(error);
  assert.equal(outcome.kind, kind);
  assert.equal(outcome.problem.code, code);
  assert.equal(Object.hasOwn(outcome, 'admission'), false);
  return true;
}

const inferFixtureAccount = canonicalJson({
  version: 'actql-execution-account-config/0.1', account_id: 'installed-infer-fixture',
  entries: [{entry_id: 'submit-run', outcome: 'allow',
    principal: {any_of: [userInfo().username]}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['run']}, operation: {any_of: ['write']}, exclusions: []}],
});

async function installedHost(t, options = {}) {
  const {initializeRoot, authorization, ...hostOptions} = options;
  if (hostOptions.modelInstallation !== undefined) retainModelFixtureOriginals(hostOptions.modelInstallation);
  const root = await mkdtemp(join(tmpdir(), 'actql-installed-infer-'));
  const priorCertificates = getCACertificates('default');
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
    '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {cwd: root, stdio: 'ignore'});
  let host, server;
  t.after(async () => {
    try {
      if (server !== undefined) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
      await host?.close();
    } finally {
      setDefaultCACertificates(priorCertificates);
      if (process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
        await rm(root, {recursive: true, force: true});
      }
    }
  });
  const certificate = await readFile(join(root, 'host.crt'));
  setDefaultCACertificates([...priorCertificates, certificate.toString()]);
  let physicalStarts = 0;
  try {
    await initializeRoot?.(join(root, 'state'));
    const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
    host = await openInstalledRemoteHttpHost({directory: join(root, 'state'),
      authenticate: () => userInfo().username,
      hostCapacityPolicy: fixtureHostCapacityPolicy,
      beforeDispatch: () => { physicalStarts++; }, ...hostOptions,
      authorization: {accountConfiguration: inferFixtureAccount, ...authorization}});
  } catch (cause) {
    t.diagnostic(inspect(cause, {depth: 4}));
    throw cause;
  }
  server = createServer({key: await readFile(join(root, 'host.key')),
    cert: certificate}, host.handler);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const client = await connect({mode: 'remote',
    endpoint: `https://127.0.0.1:${server.address().port}/`,
    token: 'fixture-owner', durability: 'durable'});
  return {client, root, physicalStarts: () => physicalStarts,
    async closeHost() {
      const result = await host?.close();
      host = undefined;
      return result;
    }};
}

test('ordinary public INFER refuses a missing installed ModelTask before Run admission',
  async t => {
    const environmentWire = (await readFile(new URL(
      '../../spec/local-check-environment.json', import.meta.url), 'utf8')).trimEnd();
    const recorder = registerSqliteOpenRecorder();
    t.after(() => recorder.deregister());
    let assertJournalOpens;
    const {client, root, closeHost, physicalStarts} = await installedHost(t, {
      modelInstallation: {environmentWire}, authorization: diagnosticAuthorization(),
      async initializeRoot(directory) {
        await mkdir(directory);
        assertJournalOpens = observeCombinedRunJournal(directory, {requireCombined: false});
      },
    });
    const submissionRef = client.newSubmission({nonce: 'infer-missing'});
    await assert.rejects(client.start(oneRowInfer(), {submissionRef}), error => {
      t.diagnostic(`Public preparation refusal: ${error.code}`);
      // The standard Host admits an explicit empty ModelTask registry. The
      // authored selector is unknown there; no partial context request exists.
      assertPreparationRefusal(error, 'not_accepted', 'ClientProgramInvalidInput');
      const outcome = getSubmissionOutcome(error);
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.deepEqual(outcome.problem,
        {code: 'ClientProgramInvalidInput', classification: 'invalid_input'});
      return true;
    });
    await closeHost();
    assertJournalOpens();
    assertNoAcceptedRun(root, physicalStarts);
  });

test('a Model installation still requires the Account write grant for a prepared Run',
  async t => {
    const {installation} = await modelConfiguration();
    const {client, root, physicalStarts} = await installedHost(t, {
      modelInstallation: installation, authorization: diagnosticAuthorization(),
    });
    const program = JSON.parse(await readFile(new URL(
      '../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submissionRef = client.newSubmission({nonce: 'model-host-write-denied'});
    await assert.rejects(client.start(program, {submissionRef}), error =>
      assertPreparationRefusal(error, 'preparation_failed', 'ACTQL_E_ACCOUNT_NO_MATCH'));
    assertNoAcceptedRun(root, physicalStarts);
  });

test('installed ModelTask reaches normal public preparation but cannot bypass missing dispatch admission',
  async t => {
    const {installation} = await modelConfiguration();
    const observations = [];
    const {client, root, physicalStarts} = await installedHost(t,
      {modelInstallation: installation,
        authorization: diagnosticAuthorization((name, detail) => {
          if (name === 'infer_preparation_rejected') observations.push(detail);
        })});
    await assert.rejects(client.start(oneRowInfer(),
      {submissionRef: client.newSubmission({nonce: 'infer-installed'})}),
      // The original empty execution inventory refuses before the Journal
      // retains a preparing intent; the existing service law is not_accepted.
      error => assertPreparationRefusal(error, 'not_accepted', 'ClientProgramUnsupported'));
    assert.equal(observations.length, 1);
    assert.equal(observations[0].boundary, 'model_execution');
    assert.equal(observations[0].code,
      'InstalledInferModelExecutionUnavailable');
    assertNoAcceptedRun(root, physicalStarts);
  });

for (const variant of ['valid', 'wrong-self-cid', 'foreign-task']) {
  test(`public submit admits the exact installed execution before dependencies: ${variant}`,
    async t => {
      const {task, installation} = await modelConfiguration();
      // Independent contract input: neither capacities nor identities come
      // from successful execution. Symbolic dependency references deliberately
      // remain unadmitted and cannot permit physical dispatch.
      const body = {version: 'actql-model-execution-contract/0.1',
        model_task_contract_cid: variant === 'foreign-task' ?
          `sha256:${'f'.repeat(64)}` : task.contract_cid,
        retry_classification_contract_cid: `sha256:${'a'.repeat(64)}`,
        backoff_contract_cid: `sha256:${'a'.repeat(64)}`,
        max_attempts_per_slot: 1, max_total_attempts: 1,
        max_total_cost_units: 0, max_total_duration_ms: 500,
        max_total_wire_bytes: 66536, max_total_token_reservation: 33,
        media_input_contracts: {}, default_publication: 'outcomes'};
      const executionCid = contentCid(body);
      installation.executionContracts = [{modelTaskCid: task.contract_cid,
        cid: executionCid, bodyWire: canonicalJson({...body,
          self_cid: variant === 'wrong-self-cid' ?
            `sha256:${'b'.repeat(64)}` : executionCid})}];
      const observations = [];
      const {client, root, physicalStarts, closeHost} = await installedHost(t,
        {modelInstallation: installation,
          authorization: diagnosticAuthorization((name, detail) => {
            if (name === 'infer_preparation_rejected') observations.push(detail);
          })});
      await assert.rejects(client.start(oneRowInfer(),
        {submissionRef: client.newSubmission({nonce: `infer-${variant}`})}),
        error => assertPreparationRefusal(error, 'not_accepted', 'ClientProgramUnsupported'));
      assert.equal(observations.length, 1);
      const observed = observations[0];
      if (variant === 'valid') {
        assert.equal(observed.boundary, 'model_dependencies');
        assert.equal(observed.code, 'MoonBitHostFailure');
        assert.equal(observed.typedCause, 'missing_body');
      } else {
        assert.equal(observed.boundary, 'model_execution');
        assert.equal(observed.code, 'MoonBitHostFailure');
        assert.notEqual(observed.cause, undefined);
        assert.equal(observed.typedCause, variant === 'wrong-self-cid' ?
          'identity_mismatch' : 'reference_mismatch');
      }
      assertNoAcceptedRun(root, physicalStarts);
      const closed = await closeHost();
      assert.equal(closed.storeCleanupPending, false);
      assert.equal(closed.authorizationCleanupPending, false);
      assert.deepEqual(closed.pendingRetention, []);
      assert.equal(closed.diagnosticDeliveryPending, false);
    });
}

async function installedDependencyConfiguration(variant) {
  const {task, installation} = await modelConfiguration();
  const prompt = {version: 'actql-model-prompt/0.1',
    payload: variant === 'unsupported-payload' ? null :
      {format: 'fixture-risk/0.1', instructions: 'Classify the text.'}};
  if (variant === 'unknown-field') prompt.extra = true;
  if (variant === 'unknown-version') prompt.version = 'actql-model-prompt/invalid';
  const retry = {version: 'actql-model-retry-policy/0.1',
    retryable_failures: variant === 'nonempty-retry' ? ['timeout'] :
      variant === 'duplicate-retry' ? ['timeout', 'timeout'] :
        variant === 'reordered-retry' ? ['timeout', 'rate_limit'] : []};
  const backoff = {version: 'actql-model-backoff/0.1',
    delays_ms: variant === 'nonempty-backoff' ? [0] :
      variant === 'invalid-number' ? [-1] : []};
  const bodies = [prompt, retry, backoff].map(body => ({
    cid: contentCid(body), bodyWire: canonicalJson({...body,
      self_cid: contentCid(body)})}));
  if (variant === 'substituted-body') {
    bodies[0].bodyWire = bodies[0].bodyWire.replace('Classify', 'Ignore');
  }
  if (variant === 'wrong-self-cid') {
    bodies[0].bodyWire = canonicalJson({...prompt,
      self_cid: `sha256:${'f'.repeat(64)}`});
  }
  const {contract_cid: ignoredTask, ...taskBody} = task;
  void ignoredTask;
  taskBody.prompt_template_cid = bodies[0].cid;
  if (variant.startsWith('media-typed-')) {
    taskBody.input_contract = {type: 'object', nullable: false,
      additional_properties: false, fields: {document: {
        type: 'content_ref', nullable: true, media_type: 'application/pdf',
      }}};
    taskBody.input_schema_cid = contentCid(taskBody.input_contract);
  }
  const taskCid = contentCid(taskBody);
  const {evidence_bundle_cid: ignoredEnvironment, ...environment} =
    JSON.parse(installation.environmentWire);
  void ignoredEnvironment;
  environment.model_task_contracts = [{...taskBody, contract_cid: taskCid}];
  installation.environmentWire = canonicalJson({...environment,
    evidence_bundle_cid: contentCid(environment)});
  const execution = {version: 'actql-model-execution-contract/0.1',
    model_task_contract_cid: taskCid,
    retry_classification_contract_cid: bodies[1].cid,
    backoff_contract_cid: bodies[2].cid,
    max_attempts_per_slot: 1, max_total_attempts: 1,
    max_total_cost_units: 0, max_total_duration_ms: 500,
    max_total_wire_bytes: 66536, max_total_token_reservation: 33,
    media_input_contracts: {}, default_publication: 'outcomes'};
  if (variant.startsWith('media-')) {
    // An independently authored installed body, not an issued attachment or
    // evidence of byte availability. The task declares only text: attaching
    // this valid body must still fail common role/type admission before any
    // provider is asked to validate or prepare a physical request.
    const media = {version: 'actql-model-media-input/0.1', payload: {
      media_type: 'application/pdf',
      max_bytes: 4096, max_pages: 4,
      max_frames: null, complete: true, transfer_method: 'inline_bytes',
      classifications: ['internal'], regions: ['fixture-region'],
      egress_scope_cid: `sha256:${'a'.repeat(64)}`,
    }};
    if (variant === 'media-invalid') delete media.payload.max_frames;
    const mediaCid = contentCid(media);
    execution.media_input_contracts[variant === 'media-scalar-role' ? 'text' : 'document'] = mediaCid;
    if (variant !== 'media-missing') {
      const saved = variant === 'media-substituted'
        ? {...media, payload: {...media.payload, max_bytes: 8192}} : media;
      bodies.push({cid: mediaCid,
        bodyWire: canonicalJson({...saved, self_cid: contentCid(saved)})});
    }
  }
  installation.executionContracts = [{modelTaskCid: taskCid,
    cid: contentCid(execution), bodyWire: canonicalJson({...execution,
      self_cid: contentCid(execution)})}];
  installation.dependencyBodies = bodies;
  return {installation, taskCid};
}

function modelRunHolding(role, run, store) {
  return contentCid({role, slot: -1, run_definition_cid: run, store_authority_cid: store,
    version: 'actql-model-private-holding/0.1'});
}

// Match the exact evidence INSERT on the real SQLite loan, using the admitted
// Entry's identity rather than a TypeScript callback name or write count.
function observeCombinedEvidenceWrites(failRole) {
  const prepare = DatabaseSync.prototype.prepare;
  const exec = DatabaseSync.prototype.exec;
  const run = StatementSync.prototype.run;
  const writers = new WeakMap();
  const pending = new WeakMap();
  const completion = [];
  let failedRole;
  const scoped = (role, entry, store) => {
    const attempt = JSON.parse(entry.attempt);
    return contentCid({version: 'actql-model-scoped-private-holding/0.1',
      run_definition_cid: entry.run_definition_cid, store_authority_cid: store,
      scope_cid: JSON.parse(entry.authority).model_invocation_scope_cid,
      slot_cid: attempt.slot_cid, attempt_cid: attempt.self_cid,
      attempt: 1, phase: 'settled', role});
  };
  DatabaseSync.prototype.prepare = function (sql) {
    const statement = prepare.call(this, sql);
    if (/^INSERT INTO main\.actql_records\(/u.test(sql)) writers.set(statement, this);
    return statement;
  };
  DatabaseSync.prototype.exec = function (sql) {
    const result = exec.call(this, sql);
    if (sql === 'COMMIT') {
      const roles = pending.get(this);
      if (roles !== undefined) completion.push(roles);
    }
    if (sql === 'COMMIT' || sql === 'ROLLBACK') pending.delete(this);
    return result;
  };
  StatementSync.prototype.run = function (...args) {
    const [bindings] = args;
    const namespace = bindings?.['?1'], key = bindings?.['?2'];
    const db = writers.get(this);
    if (db !== undefined && namespace === 'model_evidence_custody' && key.startsWith('sha256:')) {
      const entryRow = prepare.call(db, "SELECT body FROM actql_records WHERE namespace = 'client_model_call_originals'").get();
      if (entryRow !== undefined) {
        const entry = JSON.parse(Buffer.from(entryRow.body).toString('utf8'));
        const runRow = prepare.call(db, "SELECT body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?")
          .get(entry.request_scope_cid);
        const saved = JSON.parse(Buffer.from(runRow.body).toString('utf8'));
        const store = JSON.parse(saved.publication_binding)[1];
        const roles = ['observation_set', 'run_invocation'];
        const aggregate = roles.find(role => key === modelRunHolding(role, entry.run_definition_cid, store));
        if (failedRole === undefined && failRole !== undefined &&
            (aggregate === failRole || key === scoped(failRole, entry, store))) {
          assert.equal(db.isTransaction, true);
          failedRole = failRole;
          throw new Error('InjectedPrivateCaptureWriteFailure');
        }
        if (aggregate !== undefined) {
          const touched = pending.get(db) ?? [];
          touched.push(aggregate);
          pending.set(db, touched);
        }
      }
    }
    return run.apply(this, args);
  };
  return {completion, failure: () => failedRole, restore() {
    DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.exec = exec;
    StatementSync.prototype.run = run;
  }};
}

for (const boundary of ['success', 'object-projection', 'keep-projection', 'private-write-failure',
  'usage-overflow', 'usage-overflow-write-failure', 'cancel-after-dispatch',
  'observation-step-failure', 'observation-complete-failure',
  'cancel-before-publication', 'restart-after-capture',
  'restart-after-capture-object-projection', 'restart-after-capture-keep-projection',
  'restart-before-capture']) {
test(`ordinary public INFER dispatch and capture custody: ${boundary}`,
  {timeout: 60000}, async t => {
    const {installation, taskCid} = await installedDependencyConfiguration('valid');
    const failRole = new Map([
      ['private-write-failure', 'model_slot_capture'],
      ['usage-overflow-write-failure', 'model_attempt_accounting'],
      ['observation-step-failure', 'observation_set'],
      ['observation-complete-failure', 'run_invocation'],
    ]).get(boundary);
    const writes = observeCombinedEvidenceWrites(failRole);
    t.after(writes.restore);
    let calls = 0;
    let cancelledDuringExecution = false;
    const injectedFailure = boundary.endsWith('-failure');
    const restarting = boundary.startsWith('restart-');
    const objectProjection = boundary.includes('object-projection');
    const keepProjection = boundary.includes('keep-projection');
    const cancelledBeforeCapture = boundary === 'cancel-after-dispatch';
    const failedBeforeCapture = boundary.startsWith('usage-overflow') ||
      cancelledBeforeCapture;
    let run;
    let started;
    const startedRun = new Promise(resolve => { started = resolve; });
    const observations = [];
    const authorization = {...diagnosticAuthorization((name, detail) => {
      observations.push({name, detail});
    }), accountConfiguration: canonicalJson({
      version: 'actql-execution-account-config/0.1', account_id: 'infer-owner',
      entries: [{entry_id: 'installed-allow', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {all: true}, exclusions: []}],
    })};
    authorization.faultInjection = async name => {
      if (cancelledBeforeCapture && !cancelledDuringExecution && calls === 1 &&
          name === 'infer_execution_advanced') {
        cancelledDuringExecution = true;
        await startedRun;
        await run.cancel();
      }
      if (boundary === 'cancel-before-publication' &&
          name === 'infer_capture_committed') {
        await startedRun;
        await run.cancel();
      }
    };
    const modelTransport = moon => [{providerId: 'models/fixture',
          bindingOriginals: providerBindingOriginals('models/fixture', {selector: 'fixture-risk-model'}),
        invoke() { throw new Error('UnpreparedProviderCall'); },
        validatePrompt(actualTask, selector, wire) {
          return actualTask === taskCid && selector === 'fixture-risk-model' &&
            JSON.parse(wire).format === 'fixture-risk/0.1';
        },
        quantityCapacity: {
          limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
          perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n},
        },
        observeEgress: () => ({_0: 'public', _1: 'fixture-region',
          _2: false, _3: false}),
        physicalPreflight: request => moon.clientProgramModelRequestPreflight(
          () => ({_0: true, _1: checked(moon.clientProgramModelPhysicalRequestPlan(
            request, 1000n, 33n, 0n, 500n, () => {
              calls++;
              assert.equal(moon.clientProgramModelRequestInput(request, 'text'),
                '"hello"');
              return moon.clientProgramModelResponse(request,
                '{"reason":null,"risk":"high"}', 'fixture-risk-model',
                'installed-request', 1n,
                boundary.startsWith('usage-overflow') ? 1000n : 2n,
                new Date().toISOString());
            }))}), () => true),
      }];
    const {client, root, physicalStarts, closeHost} = await installedHost(t, {
      modelInstallation: installation, authorization, llm: {transport: modelTransport},
      initializeRoot: !restarting ? undefined : directory => {
        // A separate process uses the real public HTTPS entry, then exits
        // after durable capture and before Result publication or cleanup.
        const source = `
          import assert from 'node:assert/strict';
          import {readFileSync} from 'node:fs';
          import {writeFileSync} from 'node:fs';
          import {createServer} from 'node:https';
          import {dirname, join} from 'node:path';
          import {userInfo} from 'node:os';
          import {DatabaseSync} from 'node:sqlite';
          import {setDefaultCACertificates} from 'node:tls';
          import {connect} from ${JSON.stringify(new URL('../../packages/sdk/index.mjs', import.meta.url).href)};
          import {openInstalledRemoteHttpHost} from ${JSON.stringify(new URL('./embedded-local.mjs', import.meta.url).href)};
          const input = JSON.parse(readFileSync(0, 'utf8'));
          const {directory, installation, taskCid, authorization, boundary} = input;
          const retainModelFixtureOriginals = ${retainModelFixtureOriginals.toString()};
          retainModelFixtureOriginals(installation);
          const {providerBindingOriginals} = await import(${JSON.stringify(new URL('../../scripts/fixtures/model-provider-binding-fixture.mjs', import.meta.url).href)});
          const {checked} = await import(${JSON.stringify(new URL('../host-common/runtime-result.mjs', import.meta.url).href)});
          const oneRowInfer = ${oneRowInfer.toString()};
          let calls = 0;
          const modelTransport = ${modelTransport.toString()};
          if (boundary === 'restart-before-capture') {
            const exec = DatabaseSync.prototype.exec;
            DatabaseSync.prototype.exec = function (sql) {
              if (sql === 'COMMIT' &&
                  this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() &&
                  this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_model_call_settlements'").get()) {
                assert.equal(calls, 1);
                assert.equal(this.isTransaction, true);
                writeFileSync(1, 'capture-stop before-settlement-commit\\n');
                process.exit(0);
              }
              return exec.call(this, sql);
            };
          }
          authorization.faultInjection = name => {
            if (boundary.startsWith('restart-after-capture') && name === 'infer_capture_committed') {
              assert.equal(calls, 1);
              process.stdout.write('capture-stop\\n', () => process.exit(0));
              return new Promise(() => {});
            }
          };
          const host = await openInstalledRemoteHttpHost({directory,
            authenticate: () => userInfo().username, authorization,
            hostCapacityPolicy: ${JSON.stringify(fixtureHostCapacityPolicy)},
            modelInstallation: installation, llm: {transport: modelTransport}});
          const certificate = readFileSync(join(dirname(directory), 'host.crt'));
          setDefaultCACertificates([certificate.toString()]);
          const server = createServer({cert: certificate,
            key: readFileSync(join(dirname(directory), 'host.key'))}, host.handler);
          await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
          const client = await connect({mode: 'remote',
            endpoint: 'https://127.0.0.1:' + server.address().port + '/',
            token: 'fixture-owner', durability: 'durable'});
          const submissionRef = client.newSubmission({nonce: 'public-infer'});
          writeFileSync(join(dirname(directory), 'original-submission.json'),
            JSON.stringify(submissionRef));
          const run = await client.start(oneRowInfer(boundary.includes('object-projection'),
            boundary.includes('keep-projection')),
            {submissionRef});
          await run.wait();
          throw new Error('CaptureStopNotReached');
        `;
        const output = execFileSync(process.execPath,
          ['--input-type=module', '-e', source], {encoding: 'utf8', timeout: 30000,
            input: JSON.stringify({directory, installation, taskCid, authorization,
              boundary})});
        assert.match(output, /capture-stop/);
      },
    });
    try {
      const submissionRef = restarting
        ? JSON.parse(await readFile(join(root, 'original-submission.json'), 'utf8'))
        : client.newSubmission({nonce: 'public-infer'});
      run = await client.start(oneRowInfer(objectProjection, keepProjection), {submissionRef});
      const original = await client.lookupSubmission(submissionRef);
      assert.equal(original.kind, 'ready');
      assert.deepEqual(original.submissionRef, submissionRef);
      assert.deepEqual(original.admission.ref, run.ref);
      started();
      let terminal = await run.wait();
      if (boundary === 'restart-before-capture') {
        assert.equal(terminal.status, 'needs_reconciliation');
        await assert.rejects(run.result('answer').all());
        assert.equal(calls, 0, 'unknown response custody cannot redispatch');
        assert.deepEqual(writes.completion, []);
        const db = new DatabaseSync(join(root, 'state/state/client.sqlite3'), {readOnly: true});
        try {
          const count = db.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?');
          assert.equal(count.get('client_model_call_originals').n, 1);
          assert.equal(count.get('client_model_call_settlements').n, 0);
        } finally { db.close(); }
        t.diagnostic(JSON.stringify({status: terminal.status, calls, stoppedBeforeSettlementCommit: true}));
        return;
      }
      // A failed private write can be observed before retained cleanup has
      // confirmed physical close. Do not confuse that honest unknown state
      // with a stopped failure; wait for the actual owner observation.
      for (let poll = 0; injectedFailure &&
        terminal.status === 'needs_reconciliation' && poll < 100; poll++) {
        await new Promise(resolve => setImmediate(resolve));
        terminal = await run.wait();
      }
      const successful = boundary === 'success' ||
        boundary.startsWith('restart-after-capture') || objectProjection || keepProjection;
      t.diagnostic(JSON.stringify({status: terminal.status, calls,
        failedRole: writes.failure(), completion: writes.completion}));
      assert.equal(terminal.status, successful
        ? 'succeeded' : cancelledBeforeCapture ? 'cancelled' :
          injectedFailure || failedBeforeCapture ? 'failed' : 'cancelled');
      assert.equal(cancelledDuringExecution, cancelledBeforeCapture);
      assert.equal(writes.failure(), failRole);
      // Observation and Invocation are committed by the same SQLite Write.
      const failedBeforeAggregate = failedBeforeCapture || boundary === 'private-write-failure';
      if (!restarting) assert.deepEqual(writes.completion, failedBeforeAggregate ? [] :
        [['observation_set', 'run_invocation']]);
      if (successful) {
        const result = run.result('answer');
        assert.deepEqual(await result.all(),
          keepProjection
            ? [{id: 'a', note: 'hello', risk: 'high'}]
            : objectProjection
            ? [{assessment: {input_key: {id: 'a'}, outcome: 'ok',
              value: {reason: null, risk: 'high'}}}]
            : [{id: 'a', outcome: 'ok', value: {reason: null, risk: 'high'}}]);
        if (boundary === 'success' || boundary === 'restart-after-capture') {
          const description = await result.describe();
          assert.deepEqual(description.ref, run.ref);
          assert.equal(description.resultName, 'answer');
          assert.deepEqual(description.columns.map(({name}) => name), ['id', 'outcome', 'value']);
          assert.equal(description.resultDefinitionCid, contentCid({
            version: 'actql-result-definition/0.1',
            program_definition_cid: description.programDefinitionCid,
            result_name: 'answer',
          }));
          const reopened = await client.attach(run.ref);
          assert.deepEqual(await reopened.result('answer').describe(), description);
        }
      } else {
        await assert.rejects(run.result('answer').all());
      }
      assert.equal(calls, restarting ? 0 : 1);
      assert.equal(physicalStarts(), 1);
      // Independent custody preimages: no product holding helper is used to
      // discover the expected cells. Successful response and all slot proofs
      // remain retained even when publication is cancelled or a write retries.
      const storeCid = `sha256:${createHash('sha256').update(JSON.stringify({
        version: 'actql-local-store-owner/0.1', root: join(root, 'state', 'source', 'results'),
        principalId: userInfo().username})).digest('hex')}`;
      const evidence = readCombinedModelEvidence(join(root, 'state'), run.ref.runDefinitionCid, storeCid, [
        ...(!failedBeforeCapture ? ['model_capture_bundle', 'model_slot_capture'] : []),
        'model_call_attempt', 'model_attempt_accounting', 'model_attempt_outcome', 'model_dispatch_authority',
      ]);
      const db = new DatabaseSync(join(root, 'state/state/client.sqlite3'), {readOnly: true});
      try {
        const row = db.prepare("SELECT body FROM actql_records WHERE namespace = 'model_evidence_custody' AND record_key = ?");
        for (const role of ['observation_set', 'run_invocation']) {
          const key = modelRunHolding(role, run.ref.runDefinitionCid, storeCid);
          const original = row.get(key);
          if (failedBeforeAggregate) {
            assert.equal(original, undefined);
            assert.equal(existsSync(join(root, 'state/results/.model-evidence', `leaf-${key.slice(7)}`)), false);
          } else {
            const envelope = readCombinedModelEvidenceFile(join(root, 'state'), key, original.body);
            assert.equal(JSON.parse(envelope.toString('utf8')).version, 'actql-private-publication-evidence/0.1');
          }
        }
      } finally { db.close(); }
      if (failedBeforeCapture) {
        await closeHost();
        const accounting = evidence.get('model_attempt_accounting');
        assert.equal(accounting.input_tokens, 1);
        assert.equal(accounting.output_tokens, cancelledBeforeCapture ? 2 : 1000);
        assert.equal(accounting.cost_units, null);
        assert.equal(accounting.duration_ms, null);
        assert.ok(accounting.cumulative_work > 0);
        const outcome = evidence.get('model_attempt_outcome');
        assert.equal(outcome.category, cancelledBeforeCapture ? 'ok' : 'contract_violation');
        assert.equal(outcome.failure, cancelledBeforeCapture ? null : 'budget_exceeded');
        assert.equal(calls, 1, 'failed custody retries must not invoke the model');
      }
    } catch (error) {
      t.diagnostic(inspect(observations, {depth: 6}));
      throw error;
    }
  });
}

for (const [variant, boundary, typedCause] of [
  ['valid', 'model_dispatch', undefined],
  ['unknown-field', 'model_dependencies', 'invalid_body'],
  ['unknown-version', 'model_dependencies', 'invalid_body'],
  ['invalid-number', 'model_dependencies', 'invalid_body'],
  ['duplicate-retry', 'model_dependencies', 'invalid_body'],
  ['reordered-retry', 'model_dependencies', 'invalid_body'],
  ['wrong-self-cid', 'model_dependencies', 'identity_mismatch'],
  ['substituted-body', 'model_dependencies', 'identity_mismatch'],
  ['nonempty-retry', 'model_dependencies', 'unsupported_policy'],
  ['nonempty-backoff', 'model_dependencies', 'unsupported_policy'],
  ['media-valid', 'model_dependencies', 'media_role_mismatch'],
  ['media-scalar-role', 'model_dependencies', 'media_role_mismatch'],
  ['media-missing', 'model_dependencies', 'missing_body'],
  ['media-invalid', 'model_dependencies', 'invalid_body'],
  ['media-substituted', 'model_dependencies', 'identity_mismatch'],
  ['unsupported-payload', 'model_provider', 'unsupported_prompt'],
  ['validator-throw', 'model_provider', undefined],
]) {
  test(`public INFER checks dependency bodies and selected provider before accepting a Run: ${variant}`,
    async t => {
      const {installation, taskCid} = await installedDependencyConfiguration(variant);
      const observations = [];
      const validatorFailure = Object.assign(new Error('Original prompt validator failure'),
        {code: 'FixtureValidatorFailure'});
      const externalValidation = boundary !== 'model_dependencies';
      const authorization = diagnosticAuthorization((name, detail) => {
        if (name === 'infer_preparation_rejected') observations.push(detail);
      });
      if (externalValidation) {
        // This distinct fixture also observes the original uncertain submission;
        // explicitly authorize its read instead of relying on write permission.
        const entry = (entry_id, operation) => ({entry_id, outcome: 'allow',
          principal: {any_of: [userInfo().username]}, connection: {all: true},
          resource: {any_of: ['run']}, operation: {any_of: [operation]}, exclusions: []});
        authorization.accountConfiguration = canonicalJson({
          version: 'actql-execution-account-config/0.1', account_id: 'model-validation',
          entries: [entry('read-original', 'read'), entry('run', 'write')],
        });
      }
      let validations = 0, calls = 0;
      const {client, root, physicalStarts} = await installedHost(t, {
        modelInstallation: installation,
        llm: {transport: () => [{providerId: 'models/fixture',
          bindingOriginals: providerBindingOriginals('models/fixture', {selector: 'fixture-risk-model'}),
          invoke() { calls++; throw new Error('UnexpectedProviderDispatch'); },
          validatePrompt(actualTask, selector, wire) {
            validations++;
            assert.equal(actualTask, taskCid);
            assert.equal(selector, 'fixture-risk-model');
            if (variant === 'validator-throw') throw validatorFailure;
            const payload = JSON.parse(wire);
            return payload !== null &&
              Object.keys(payload).sort().join(',') === 'format,instructions' &&
              payload.format === 'fixture-risk/0.1' &&
              payload.instructions === 'Classify the text.';
          }}]},
        authorization,
      });
      const submissionRef = client.newSubmission({nonce: `dependencies-${variant}`});
      await assert.rejects(client.start(oneRowInfer(), {submissionRef}), error => {
        if (!externalValidation) {
          return assertPreparationRefusal(error, 'not_accepted', 'ClientProgramUnsupported');
        }
        // Once this external callback has run, its return or throw cannot
        // attest that no work occurred. Keep the public uncertainty distinct
        // from the exact private typed rejection and this fixture's counters.
        assert.equal(error.code, 'SubmissionUnknown');
        assert.equal(getSubmissionOutcome(error), undefined);
        assert.deepEqual(getSubmissionInput(error).submissionRef, submissionRef);
        return true;
      });
      if (externalValidation) {
        const original = await client.lookupSubmission(submissionRef);
        assert.equal(original.kind, 'unresolvable');
        assert.deepEqual(original.submissionRef, submissionRef);
        assert.equal(original.problem.code, 'submission_history_unresolvable');
      }
      assert.equal(observations.length, 1);
      assert.equal(observations[0].boundary, boundary);
      assert.equal(observations[0].typedCause, typedCause);
      if (variant === 'valid') {
        assert.equal(observations[0].code, 'InstalledInferDispatchNotConnected');
      }
      if (variant === 'validator-throw') {
        assert.equal(observations[0].code, validatorFailure.code);
        assert.strictEqual(observations[0].cause, validatorFailure);
      }
      assert.equal(validations,
        externalValidation ? 1 : 0);
      assert.equal(calls, 0);
      assertNoAcceptedRun(root, physicalStarts);
    });
}

for (const empty of [false, true]) {
  test(`public INFER refuses authored Content VALUES before media preparation: ${empty ? 'empty' : 'NULL'}`,
    async t => {
      const {installation} = await installedDependencyConfiguration('media-typed-null');
      const observations = [];
      const {client, root, physicalStarts} = await installedHost(t, {
        modelInstallation: installation,
        authorization: diagnosticAuthorization((name, detail) => {
          if (name === 'infer_preparation_rejected') observations.push(detail);
        }),
      });
      const program = authoredMediaValues(empty);
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(checked.outcome, 'completed');
      assert.equal(checked.report.verdict, 'invalid');
      assert.deepEqual(checked.report.reasons.map(reason => ({code: reason.code,
        pointer: reason.location.pointer})), [{code: 'program_invalid',
        pointer: '/stages/0/steps/0/values/schema/document'}]);
      await assert.rejects(client.start(program,
        {submissionRef: client.newSubmission({nonce: `authored-media-${empty}`})}),
        error => assertPreparationRefusal(error, 'not_accepted', 'ClientProgramInvalidInput'));
      assert.equal(observations.length, 0, 'VALUES cannot bypass the reference issuer');
      assertNoAcceptedRun(root, physicalStarts);
    });
}

for (const reason of ['timeout', 'abort']) {
  test(`installed INFER retains its real Model authorization callback after ${reason}`,
    {timeout: 60000}, async t => {
      const {installation, taskCid} = await installedDependencyConfiguration('valid');
      let settle, entered, decisionSignal, decisionCalls = 0, modelCalls = 0;
      const pending = new Promise(resolve => { settle = resolve; });
      const started = new Promise(resolve => { entered = resolve; });
      // Register before the Host teardown: even a failed assertion must settle
      // this same physical callback before journals and Store can be closed.
      t.after(async () => { settle({decision: 'unavailable'}); await new Promise(setImmediate); });
      const observations = [];
      const entry = (entry_id, operation, outcome) => ({entry_id, outcome,
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: [operation]}, exclusions: []});
      const authorization = {...diagnosticAuthorization((name, detail) => {
        observations.push({name, detail});
      }), decisionTimeoutMs: reason === 'timeout' ? 25 : 30000,
      accountConfiguration: canonicalJson({version: 'actql-execution-account-config/0.1',
        account_id: 'model-cleanup', entries: [entry('model', 'infer', 'delegate'),
          {entry_id: 'read-original-run', outcome: 'allow',
            principal: {any_of: [userInfo().username]}, connection: {all: true},
            resource: {any_of: ['run']}, operation: {any_of: ['read']}, exclusions: []},
          entry('run', 'write', 'allow')]}),
      decide(view, {signal}) {
        assert.equal(view.tuple.operation, 'infer');
        decisionCalls++; decisionSignal = signal; entered(); return pending;
      }};
      const modelTransport = moon => [{providerId: 'models/fixture',
        bindingOriginals: providerBindingOriginals('models/fixture', {selector: 'fixture-risk-model'}),
        invoke() { assert.fail('unprepared Model call'); },
        validatePrompt(actualTask, selector, wire) {
          return actualTask === taskCid && selector === 'fixture-risk-model' &&
            JSON.parse(wire).format === 'fixture-risk/0.1';
        },
        quantityCapacity: {
          limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
          perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n},
        },
        observeEgress: () => ({_0: 'public', _1: 'fixture-region', _2: false, _3: false}),
        physicalPreflight: request => moon.clientProgramModelRequestPreflight(
          () => ({_0: true, _1: checked(moon.clientProgramModelPhysicalRequestPlan(
            request, 1000n, 33n, 0n, 500n, () => {
              modelCalls++;
              assert.fail('authorization cleanup must never invoke the Model');
            }))}), () => true),
      }];
      const {client, root, physicalStarts, closeHost} = await installedHost(t, {
        modelInstallation: installation, authorization, llm: {transport: modelTransport},
      });
      const nonce = `model-gate-${reason}`;
      const run = await client.start(oneRowInfer(), {submissionRef: client.newSubmission({nonce})});
      await started;
      if (reason === 'abort') await run.cancel();
      for (let poll = 0; poll < 1000 &&
        !observations.some(value => value.name === 'dispatch_failed'); poll++) {
        await new Promise(resolve => setTimeout(resolve, 2));
      }
      const failure = observations.find(value => value.name === 'dispatch_failed');
      assert.ok(failure, 'the actual authorization wait must end');
      assert.equal(failure.detail.code, 'ExecutionAuthorizationDecisionFailed');
      assert.equal(decisionSignal.aborted, true);
      const observedPhysicalStop = () => {
        const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
        const database = new DatabaseSync(join(root, 'state', stateDirectory, journalDatabaseFile),
          {readOnly: true});
        try {
          const submissions = database.prepare(
            'SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = ?')
            .all('client_submitted_intents');
          const submission = submissions.map(row => JSON.parse(row.body))
            .find(row => JSON.parse(row.reference).nonce === nonce);
          assert.equal(submission?.phase, 'ready');
          if (submission.run_state_original === undefined) return 'unknown';
          const {state} = JSON.parse(submission.run_state_original);
          return JSON.parse(state).control.physical_stop;
        } finally {
          database.close();
        }
      };
      assert.equal(observedPhysicalStop(), 'unknown',
        'the INFER parent must retain the original callback through dispatch cleanup');
      await assert.rejects(closeHost(), error => {
        assert.equal(error.code, 'ClientDispatchCleanupPending');
        assert.equal(error.failures[0].primary.code, 'ExecutionAuthorizationDecisionFailed');
        return true;
      });
      assert.equal(observedPhysicalStop(), 'unknown');
      assert.equal(decisionCalls, 1);
      assert.equal(modelCalls, 0);
      assert.ok(observations.filter(value => value.name === 'model_input_custody_changed')
        .at(-1).detail.retainedInputs >= 1, 'input outlives the pending callback');
      settle({decision: 'unavailable'});
      await new Promise(setImmediate);
      await closeHost();
      assert.equal(observedPhysicalStop(), 'confirmed');
      await new Promise(setImmediate);
      assert.equal(observations.filter(value => value.name === 'model_input_custody_changed')
        .at(-1).detail.retainedInputs, 0);
      assert.equal(physicalStarts(), 1);
      assert.equal(decisionCalls, 1, 'cleanup retries the original gate, not authorization');
      assert.equal(modelCalls, 0);
      assert.deepEqual(observations.filter(value => value.name === 'dispatch_failed')
        .map(value => value.detail.code), ['ExecutionAuthorizationDecisionFailed']);
    });
}

test('one installed Host releases Model input leases across distinct completed Runs',
  {timeout: 60000}, async t => {
    const {installation, taskCid} = await installedDependencyConfiguration('valid');
    const usage = [];
    let calls = 0;
    const authorization = {...diagnosticAuthorization((name, detail) => {
      if (name === 'model_input_custody_changed') usage.push(detail);
    }), accountConfiguration: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: 'model-retention', entries: [{entry_id: 'allow', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {all: true}, exclusions: []}]})};
    const modelTransport = moon => [{providerId: 'models/fixture',
      bindingOriginals: providerBindingOriginals('models/fixture', {selector: 'fixture-risk-model'}),
      invoke() { assert.fail('unprepared Model call'); },
      validatePrompt: (actual, selector, wire) => actual === taskCid &&
        selector === 'fixture-risk-model' && JSON.parse(wire).format === 'fixture-risk/0.1',
      quantityCapacity: {limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
        perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
      observeEgress: () => ({_0: 'public', _1: 'fixture-region', _2: false, _3: false}),
      physicalPreflight: request => moon.clientProgramModelRequestPreflight(
        () => ({_0: true, _1: checked(moon.clientProgramModelPhysicalRequestPlan(
          request, 1000n, 33n, 0n, 500n, () => {
            calls++;
            return moon.clientProgramModelResponse(request, '{"reason":null,"risk":"high"}',
              'fixture-risk-model', `retention-${calls}`, 1n, 2n, new Date().toISOString());
          }))}), () => true),
    }];
    const {client, physicalStarts, closeHost} = await installedHost(t, {
      modelInstallation: installation, authorization, llm: {transport: modelTransport},
    });
    for (let index = 0; index < 8; index++) {
      const start = usage.length;
      const run = await client.start(oneRowInfer(),
        {submissionRef: client.newSubmission({nonce: `retention-${index}`})});
      assert.equal((await run.wait()).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), [
        {id: 'a', outcome: 'ok', value: {reason: null, risk: 'high'}},
      ]);
      for (let poll = 0; poll < 1000 &&
        (usage.length === start || usage.at(-1).retainedInputs !== 0 || usage.at(-1).retainedInventoryScopes !== 0); poll++) {
        await new Promise(resolve => setTimeout(resolve, 2));
      }
      assert.ok(usage.slice(start).some(value => value.retainedInputBytes > 0));
      assert.deepEqual(usage.at(-1), {retainedInputScopes: 0, retainedInputs: 0, retainedInputBytes: 0, retainedInventoryScopes: 0});
      assert.equal(calls, index + 1);
    }
    await closeHost();
    assert.equal(physicalStarts(), 8);
  });
