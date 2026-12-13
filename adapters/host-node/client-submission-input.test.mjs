// Actual preparation, checked Run issuance and SQLite acceptance, without
// physical dispatch. Reply loss never supplies evidence of nonacceptance.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {AsyncLocalStorage} from 'node:async_hooks';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {createRequire, registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test, {after} from 'node:test';
import * as sdk from '../../packages/sdk/index.mjs';
import * as moon from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {clientCheckSourceEnvironment} from './fixtures/client-check-source-environment.mjs';
import {selectInstalledHostEnvironment} from './installed-host-policy.mjs';
import {observeCombinedSubmissionMaintenance} from './fixtures/combined-submission-retirement.fixture.mjs';

const scratch = new URL('../../_build/client-submission-input-tests/', import.meta.url).pathname;
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'remote.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'remote.crt'));
setDefaultCACertificates([...getCACertificates('default'), tlsCertificate.toString('utf8')]);
after(() => rm(tlsRoot, {recursive: true, force: true}));
const document = await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
// Assemble the documented preimages independently of the product's identity
// helpers; the Host supplies the authenticated epoch fields, not this digest.
const submissionRequestId = ({epoch, nonce}) => {
  const digest = value => 'sha256:' + createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const epochCid = digest({authority_scope_cid: epoch.authorityScopeCid,
    epoch_nonce: epoch.epochNonce, expires_at: epoch.expiresAt,
    not_before: epoch.notBefore, version: 'actql-submission-epoch/0.1'});
  return digest({caller_nonce: nonce, epoch_cid: epochCid,
    version: 'actql-submission-identity/0.1'});
};
const notAccepted = code => error => {
  assert.equal(error.code, 'SubmissionNotAccepted');
  const outcome = sdk.getSubmissionOutcome(error);
  assert.equal(outcome.kind, 'not_accepted');
  assert.equal(outcome.problem.code, code);
  assert.deepEqual(outcome.submissionRef, sdk.getSubmissionInput(error).submissionRef);
  return true;
};
// These are retained input refusals, not semantic checking results. Assert
// the independently expected closed issue/limit and the SDK's ORIGINAL input
// association; never invoke another checker to obtain an observation.
function assertOriginalInputReport(error, program, expected) {
  const checked = sdk.getSubmissionCheckObservation(error);
  if (expected === undefined) {
    assert.equal(checked, undefined, '[check-mutation:program-presemantic-observation]');
    assert.equal(sdk.getCheckInput(checked, 'program'), undefined);
    assert.equal(sdk.getCheckFixes(checked), undefined);
    return;
  }
  assert.equal(checked?.outcome, 'completed', '[check-mutation:program-preparation-observation]');
  const {report} = checked;
  assert.deepEqual(report.scope, {kind: 'bound_input'});
  const original = sdk.getCheckInput(checked, 'program');
  assert.equal(original.kind, 'structured');
  assert.equal(original.documentId, 'program');
  assert.match(original.revision, /^rev:[0-9a-f]{64}$/u);
  assert.deepEqual(original.value, program);
  assert.notStrictEqual(original.value, program);
  assert.equal(Object.isFrozen(original), true);
  assert.equal(Object.isFrozen(original.value), true);
  assert.deepEqual(report.inputs, [{kind: 'structured', document_id: 'program',
    revision: original.revision, byte_length: Buffer.byteLength(JSON.stringify(program))}]);
  const location = {kind: 'structured', document_id: 'program',
    revision: original.revision, pointer: ''};
  assert.equal(report.verdict, expected.limit ? 'undetermined' : 'invalid');
  assert.deepEqual(report.reasons, expected.limit ? [] : [{
    code: 'program_structure_invalid', facts: {issue: expected.issue}, location}]);
  assert.deepEqual(report.requirements, []);
  assert.deepEqual(report.coverage, {limits: expected.limit
    ? [{code: 'analysis_budget_exhausted', location}] : [], unresolved: []});
  assert.deepEqual(report.runnable, {verdict: 'no', reasons: [{
    code: expected.limit ? 'analysis_budget_exhausted' : 'program_structure_invalid'}]});
  assert.deepEqual(sdk.getCheckFixes(checked), []);
  assert.strictEqual(sdk.resolveCheckLocation(checked, location).input, original);
  assert.equal(sdk.resolveCheckLocation(checked, location,
    {...original, value: {...program, changed: true}}), undefined);
  assert.equal(sdk.getCheckInput(structuredClone(checked), 'program'), undefined);
  assert.equal(sdk.getCheckFixes(structuredClone(checked)), undefined);
  assert.equal(sdk.getCheckInput({...checked}, 'program'), undefined);
  assert.strictEqual(sdk.getSubmissionCheckObservation(error), checked);
}
function assertOriginalPreparationRefusal(fixture, error, program, expected) {
  assert.equal(error?.code, 'SubmissionNotAccepted');
  const outcome = sdk.getSubmissionOutcome(error), input = sdk.getSubmissionInput(error);
  assert.equal(outcome?.kind, 'not_accepted');
  assert.equal(input.kind, 'program');
  assert.deepEqual(input.input, program);
  assert.deepEqual(Object.keys(input.input), Object.keys(program));
  assert.notStrictEqual(input.input, program);
  assert.equal(Object.isFrozen(input), true); assert.equal(Object.isFrozen(input.input), true);
  assert.deepEqual(outcome.submissionRef, input.submissionRef);
  const before = [...fixture.operations];
  assertOriginalInputReport(error, program, expected);
  assert.equal(sdk.getSubmissionCheckObservation(structuredClone(error)), undefined);
  assert.equal(sdk.getSubmissionInput({...error}), undefined);
  assert.equal(sdk.getSubmissionOutcome({...error}), undefined);
  assert.strictEqual(sdk.getSubmissionInput(error), input);
  assert.deepEqual(fixture.operations, before, '[check-mutation:program-presemantic-passive]');
  assert.deepEqual(fixture.stored(), []);
  assert.deepEqual(fixture.counts(), {submits:0, issues:0});
}
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'durable', scopeRef: 'principal-a', capabilities: ['aql-document'],
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
    maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 2048}};

const principal = userInfo().username;
const signer = generateKeyPairSync('ed25519');
const testAuthorization = {
  accountConfiguration: canonicalText({version: 'actql-execution-account-config/0.1',
    account_id: 'original-submission-input', entries: [{
      entry_id: 'original-submission-owner', outcome: 'allow',
      principal: {any_of: [principal]}, connection: {all: true}, resource: {all: true},
      operation: {any_of: ['read', 'write']}, exclusions: [],
    }]}),
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
    publicKey: signer.publicKey.export({type: 'spki', format: 'pem'})}],
  hostKey: {keyId: 'host', privateKey: signer.privateKey.export({type: 'pkcs8', format: 'pem'})},
};
const fixtureKey = Symbol.for('actql.test.installed.submission.input');
const opening = new AsyncLocalStorage();
const combined = observeCombinedSubmissionMaintenance();
after(() => combined.close());
const wrapped = new Map();
for (const [file, name] of [
  ['in-process-client.mjs', 'createNodeInProcessClientHost'],
  ['client-http.mjs', 'createClientHttpHandler'],
  ['client-check.mjs', 'installNodeClientCheck'],
  ['client-submission.mjs', 'installNodeClientSubmission'],
]) {
  const url = new URL(file, import.meta.url);
  const delegate = JSON.stringify(new URL('?submission-input-original', url).href);
  const source = `export * from ${delegate};
    import {${name} as original} from ${delegate};
    export const ${name} = (...args) => globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(fixtureKey))})](${JSON.stringify(name)}, original, args);`;
  wrapped.set(url.href, 'data:text/javascript,' + encodeURIComponent(source));
}
globalThis[fixtureKey] = (name, original, [options, ...rest]) => {
  const selected = opening.getStore();
  if (selected === undefined) return original(options, ...rest);
  if (name === 'installNodeClientCheck') {
    const {sourceAccesses, ...settings} = options;
    const wrappedAccesses = selected.beforeRead === undefined ? sourceAccesses : sourceAccesses?.map(
      access => ({...access, authorization: {...access.authorization, async authorize(...input) {
        await selected.beforeRead();
        return access.authorization.authorize(...input);
      }}}));
    const checker = original({...settings, sourceAccesses: wrappedAccesses}, ...rest);
    if (selected.mapOriginalReport === undefined) return checker;
    return Object.assign((...input) => checker(...input), {...checker,
      projectOriginal(input, project) {
        return checker.projectOriginal(input, original => selected.mapOriginalReport(project(original)));
      },
    });
  }
  if (name === 'installNodeClientSubmission') {
    const prepareSubmit = Object.assign(request => {
      selected.prepared();
      return options.prepareSubmit(request);
    }, options.prepareSubmit);
    return original({...options, prepareSubmit}, ...rest);
  }
  const ingress = name === 'createClientHttpHandler' ? {
    submitIntent(request) {
      selected.track('submit-intent', request);
      return options.submitIntent(request);
    },
    check: Object.assign(request => {
      selected.track('check', request);
      return options.check(request);
    }, {unavailable: options.check.unavailable}),
  } : {};
  const port = original({...options, ...ingress,
    async authenticate(...args) {
      selected.authenticated();
      if (name === 'createNodeInProcessClientHost') await selected.beforeBoundary();
      return options.authenticate(...args);
    },
    authorizeConnection(input) {
      return selected.authorized() && options.authorizeConnection(input);
    },
  }, ...rest);
  return name === 'createNodeInProcessClientHost' ? {...port,
    perform: (operation, body, signal) => selected.perform(operation, body,
      exact => port.perform(operation, exact, signal))} : port;
};
const hook = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const url = wrapped.get(resolved.url);
  return url === undefined ? resolved : {url, shortCircuit: true};
}});
const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
hook.deregister();

async function sourceProfile(directory, {readOutcome, publishAlias}) {
  const {DuckDBInstance} = createRequire(new URL('../connectors/duckdb/node/package.json', import.meta.url))('@duckdb/node-api');
  const database = join(directory, 'records.duckdb');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');}
  finally {connection.closeSync(); instance.closeSync();}
  const authored = JSON.parse(await readFile(new URL('./fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
  const hostWire = selectInstalledHostEnvironment(moon,
    (await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8')).trimEnd());
  const environment = clientCheckSourceEnvironment(authored, hostWire);
  const sourceRef = environment.schema_snapshots[0].source_ref;
  const [view] = environment.source_views;
  const path = join(directory, 'source-profile.json');
  await writeFile(path, JSON.stringify({version: 'actql-installed-duckdb-source/0.1',
    database, schema: 'main', table: 'records', sourceRef,
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    queryAliases: publishAlias ? [{name: 'records', sourceRef,
      sourceViewContractCid: view.contract_cid, schemaContractCid: view.output.schema.cid}] : [],
    checkEnvironmentWire: canonicalText(environment),
    accountConfigurationWire: canonicalText({version: 'actql-execution-account-config/0.1',
      account_id: 'submission-source', entries: [{entry_id: 'source-access', outcome: readOutcome,
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['read']}, exclusions: []}]}),
  }));
  return path;
}

async function fixture(t, entrance, loss, {
  source, beforeRead, mapOriginalReport, alterIntent,
} = {}) {
  const directory = await mkdtemp(join(scratch, 'request-'));
  const stateRoot = join(directory, 'host');
  const releaseDispatch = Promise.withResolvers();
  let client, host, server, authorized = true, endpoint = 'actql:embedded';
  let credentials = 0, authentications = 0, preparations = 0, pause;
  const operations = [], received = [];
  const beforeBoundary = async () => {
    const pending = pause;
    pause = undefined;
    if (pending) await pending;
  };
  let pendingLoss = loss;
  const phaseFor = operation => {
    operations.push(operation);
    if (operation !== 'submit-intent') return;
    const phase = pendingLoss;
    pendingLoss = undefined;
    return phase;
  };
  const track = (operation, body) => {
    if (operation === 'check' || operation === 'submit-intent') {
      received.push(structuredClone({input: body.input, parameters: body.parameters}));
    }
  };
  t.after(async () => {
    releaseDispatch.resolve();
    await client?.close();
    if (server) {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    }
    await host?.close();
    await rm(directory, {recursive: true, force: true});
  });
  const installation = {directory: stateRoot,
    ...(source === undefined ? {} : {sourceProfilePath: await sourceProfile(directory, source)}),
    authorization: {...testAuthorization, async faultInjection(step) {
    if (step === 'dispatch_reserved') await releaseDispatch.promise;
  }}};
  const boundary = {
    beforeRead, mapOriginalReport, prepared: () => {preparations++;},
    authorized: () => authorized, authenticated() {authentications++;}, beforeBoundary, track,
    async perform(operation, body, run) {
      const phase = phaseFor(operation);
      if (phase === 'before-dispatch') throw new Error('private-submission-cause');
      track(operation, body);
      const selected = operation === 'submit-intent' && alterIntent !== undefined ? alterIntent(body) : body;
      const answer = await opening.run(boundary, () => run(selected));
      if (phase === 'after-commit') throw new Error('private-submission-cause');
      return answer;
    },
  };
  await opening.run(boundary, async () => {
    if (entrance === 'local') {
      client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
    } else {
      host = await openInstalledRemoteHttpHost({...installation, authenticate: () => principal});
      server = createServer({key: tlsKey, cert: tlsCertificate}, (request, response) => {
        const operation = request.url.split('/').at(-1);
        const phase = phaseFor(operation);
        if (phase === 'before-dispatch') {
          request.resume();
          response.destroy();
          return;
        }
        if (phase === 'after-commit') response.end = () => {response.destroy(); return response;};
        void opening.run(boundary, () => host.handler(request, response));
      });
      await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
      endpoint = `https://127.0.0.1:${server.address().port}/`;
      client = await sdk.connect({mode: 'remote', endpoint, token: async () => {
        credentials++;
        await beforeBoundary();
        return 'private-token';
      }});
    }
  });
  const stored = () => {
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const observer = new DatabaseSync(join(stateRoot, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      return observer.prepare(`SELECT CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace='client_runs' ORDER BY record_key`).all().map(({body}) => {
        const row = JSON.parse(body);
        const request = JSON.parse(row.request);
        return {caller_request_id: request.caller_request_id, authority_scope_cid: request.authority_scope_cid,
          program_definition_cid: request.program_definition_cid,
          run_definition_cid: JSON.parse(row.run_definition).run_definition_cid,
          physical_start_reserved: row.physical_start_claimed ? 1 : 0};
      });
    } finally {observer.close();}
  };
  return {client, endpoint, scopeRef: client.profile.scopeRef, operations, received, stored,
    retainPreparingProgram: (input, reference) =>
      combined.prepareOriginal(stateRoot, {input, reference, now: Date.now(), actorId: principal}),
    activity: () => ({credentials, authentications, preparations}),
    pauseNext: () => {
      let release;
      pause = new Promise(resolve => { release = resolve; });
      return release;
    },
    revoke: () => { authorized = false; },
    counts: () => {const runs = stored().length; return {submits: runs, issues: runs};},
  };
}

test('an incorrect intent digest cannot prepare or admit a Run through Local ingress', async t => {
  let altered = 0;
  const f = await fixture(t, 'local', undefined, {alterIntent(body) {
    altered++;
    assert.notEqual(body.intentCid, `sha256:${'0'.repeat(64)}`);
    return {...body, intentCid: `sha256:${'0'.repeat(64)}`};
  }});
  const submissionRef = f.client.newSubmission({nonce: 'incorrect-intent'});
  await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef}), {
    code: 'SubmissionUnknown',
  });
  assert.equal(altered, 1);
  assert.equal(f.activity().preparations, 0);
  assert.deepEqual(f.counts(), {issues: 0, submits: 0});
  assert.equal((await f.client.lookupSubmission(submissionRef)).kind, 'unresolvable');
});

test('local: original submission disclosure waits for the current Source read decision', async t => {
  const started = Promise.withResolvers(), release = Promise.withResolvers();
  let projected = 0;
  const f = await fixture(t, 'local', undefined, {
    source: {readOutcome: 'allow', publishAlias: true},
    beforeRead() {
      started.resolve();
      return release.promise;
    },
    mapOriginalReport(wire) {projected++; return wire;},
  });
  const rejected = assert.rejects(f.client.startSource('SELECT (', {format: 'sql'}), error => {
    assert.equal(error.code, 'SubmissionNotAccepted');
    assert.equal(sdk.getSubmissionCheckObservation(error)?.report.verdict, 'invalid');
    return true;
  });
  try {
    await Promise.race([started.promise, rejected.then(() => assert.fail('Submission completed before the read decision'))]);
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(projected, 0, 'Do not project the original report while the read decision is pending');
  } finally {
    release.resolve();
    await rejected;
  }
  assert.ok(projected > 0);
  assert.deepEqual(f.counts(), {submits: 0, issues: 0});
});

test('local: a stale context cannot disclose a genuine original submission report', async t => {
  let earlier, inject = false, substituted = 0;
  const f = await fixture(t, 'local', undefined, {mapOriginalReport(wire) {
    if (wire === undefined) return wire;
    const actual = JSON.parse(wire);
    if (!inject) {
      earlier = actual.report.context_ref;
      return wire;
    }
    assert.notEqual(actual.report.context_ref, earlier);
    substituted++;
    // Keep the current report's verdict and exact document bindings.
    // Substitute only a context that the real owner issued earlier.
    actual.report.context_ref = earlier;
    return JSON.stringify(actual);
  }});
  await assert.rejects(f.client.startSource('SELECT', {format: 'sql'}), error => {
    assert.equal(error.code, 'SubmissionNotAccepted');
    assert.equal(sdk.getSubmissionCheckObservation(error)?.report.context_ref, earlier);
    assert.match(earlier, /^ctx:[0-9a-f]{64}$/u);
    return true;
  });
  inject = true;
  await assert.rejects(f.client.startSource('SELECT (', {format: 'sql'}), error => {
    assert.equal(error.code, 'SubmissionNotAccepted');
    assert.equal(sdk.getSubmissionCheckObservation(error), undefined);
    return true;
  });
  assert.ok(substituted > 0, 'Exercise a real original report with the stale context');
  assert.deepEqual(f.counts(), {submits: 0, issues: 0});
});

for (const entrance of ['local', 'https']) {
  for (const kind of ['program', 'aql-json']) {
    for (const loss of ['before-dispatch', 'after-commit', undefined]) {
      test(`${entrance}: ${kind} submission inputs survive ${loss ?? 'acceptance'}`, async t => {
        const f = await fixture(t, entrance, loss);
        const program = JSON.parse(document), parameters = {};
        const options = {submissionRef: f.client.newSubmission({nonce: 'saved-request'}), parameters};
        const operation = kind === 'program' ? f.client.start(program, options)
          : f.client.startSource(document, {...options, format: 'json'});
        program.stages[0].steps[0].values.rows[0].id = 9999;
        parameters.changed = 'private-edit';
        let result;
        try { result = await operation; }
        catch (cause) {
          assert.equal(cause.code, 'SubmissionUnknown');
          assert.equal(cause.requestId, 'saved-request');
          result = cause;
        }
        assert.equal(result instanceof sdk.ClientError, loss !== undefined);
        assert.equal(result.code, loss ? 'SubmissionUnknown' : undefined);
        const committed = loss !== 'before-dispatch';
        const stored = f.stored();
        assert.equal(stored.length, committed ? 1 : 0);
        assert.deepEqual(f.counts(), {submits: committed ? 1 : 0, issues: committed ? 1 : 0});
        if (committed) {
          assert.equal(stored[0].caller_request_id, submissionRequestId(options.submissionRef));
          // Independently assembled current Values Program semantics and
          // Definition preimages include the current expression contract closure.
          assert.equal(stored[0].program_definition_cid,
            'sha256:df7cd69afb575ed9b04e2fdeae1488114efb9cd1a39a77545c47415c5b247103');
          assert.equal(stored[0].physical_start_reserved, 0);
        }
        assert.deepEqual(f.operations, ['connect', 'submit-intent']);
        const snapshot = sdk.getSubmissionInput?.(result);
        assert.deepEqual(snapshot?.input, kind === 'program' ? JSON.parse(document)
          : {text: document, format: 'json'}, '[check-mutation:submission-input]');
        assert.deepEqual(snapshot.parameters, {}, '[check-mutation:submission-input]');
        assert.equal(snapshot.requestId, 'saved-request');
        assert.deepEqual(snapshot.submissionRef, options.submissionRef);
        assert.equal(snapshot.lookupContext.scopeRef, f.scopeRef);
        assert.equal(snapshot.lookupContext.endpoint, f.endpoint);
        assert.equal(Object.isFrozen(snapshot), true);
        assert.equal(Object.isFrozen(snapshot.parameters), true);
        assert.ok(!JSON.stringify(snapshot).includes('private-token'));
        assert.ok(!JSON.stringify(result).includes('client-values'));
        assert.equal(sdk.getSubmissionInput({...result}), undefined);
        const explanation = sdk.explainSubmission?.(result);
        const expectedExplanation = loss ? {
          observation: 'acceptance_unknown',
          summary: 'Submission acceptance is unknown. Work may already have started.',
          next: {operation: 'lookupSubmission', submissionRef: options.submissionRef,
            lookupContext: {endpoint: f.endpoint, scopeRef: f.scopeRef}},
        } : {
          observation: 'run_reference_received',
          summary: 'The Host returned a validated Run reference. Check the current Run state for execution progress.',
          next: {operation: 'status', ref: {...result.ref}},
        };
        assert.deepEqual(explanation, expectedExplanation,
          '[check-mutation:submission-explanation]');
        const callsBeforeLocale = [...f.operations];
        for (const format of ['text', 'html', 'json']) {
          const output = sdk.formatSubmission(result, {format});
          assert.ok(output);
          assert.doesNotMatch(output, /private-token|private-submission-cause|client-values/);
          if (format === 'json') assert.deepEqual(JSON.parse(output).explanation, expectedExplanation,
            '[check-mutation:operation-submit-public-format]');
        }
        const japanese = {...expectedExplanation, summary: loss
          ? '送信の受理を確認できません。処理は既に始まっている可能性があります。'
          : 'Hostは検証済みのRun参照を返しました。実行の進行はRunの現在状態で確認してください。'};
        assert.deepEqual(sdk.explainSubmission(result, {locale: 'ja-JP'}), japanese,
          '[check-mutation:operation-submit-public-locale]');
        assert.equal(sdk.explainSubmission(result, {get locale() {throw new Error('private-locale');}}), explanation);
        assert.equal(sdk.explainSubmission({...result}, {locale: 'ja'}), undefined);
        assert.deepEqual(f.operations, callsBeforeLocale, '[check-mutation:operation-submit-public-passive]');
        assert.equal(Object.isFrozen(explanation), true);
        assert.equal(Object.isFrozen(explanation.next), true);
        for (const privateText of ['private-token', 'private-submission-cause', 'client-values']) {
          assert.equal(JSON.stringify(explanation).includes(privateText), false);
        }
        assert.equal(sdk.explainSubmission({...result}), undefined);
        if (loss) {
          result.code = 'Accepted';
          result.message = 'Work completed successfully';
          result.requestId = 'edited-request';
          assert.deepEqual(sdk.explainSubmission(result), expectedExplanation);
        }
        const recovery = f.client.recoverRequest(result);
        assert.deepEqual(recovery.target.submissionRef, options.submissionRef);
        assert.deepEqual(f.operations, callsBeforeLocale);
        const found = await recovery.lookup();
        assert.equal(found.kind, committed ? 'ready' : 'unresolvable',
          '[check-mutation:request-public-observation]');
        assert.deepEqual(found.submissionRef, snapshot.submissionRef);
        if (committed) {
          assert.equal(found.admission.ref.runDefinitionCid, stored[0].run_definition_cid);
          if (loss === undefined) assert.deepEqual(found, sdk.getSubmissionOutcome(result));
          else assert.equal(sdk.getSubmissionOutcome(result), undefined);
        } else assert.deepEqual(found.problem, {code: 'submission_history_unresolvable'});
        if (!committed) {
          // The canonical Submission lookup above is not the separate existing
          // Request lookup. Exercise that original absence projection too;
          // neither read grants a Run reference or a permission to resubmit.
          const absent = await f.client.lookupRequest(submissionRequestId(snapshot.submissionRef));
          assert.deepEqual(absent, {kind: 'not_found'});
          assert.equal(sdk.explainRequestLookup(absent).observation, 'lookup_unresolved',
            '[check-mutation:request-public-observation]');
        }
        assert.equal(sdk.getSubmissionInput(found), undefined);
        assert.deepEqual(f.stored(), stored);
        f.revoke();
        await assert.rejects(f.client.lookupSubmission(snapshot.submissionRef), {code: 'ClientConnectionDenied'});
        assert.deepEqual(f.stored(), stored);
        assert.equal(f.operations.filter(value => value === 'submit-intent').length, 1);
        assert.equal(sdk.getSubmissionInput(result), snapshot);
        assert.deepEqual(sdk.explainSubmission(result), expectedExplanation);
      });
    }
  }
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: structured Program admission refusal retains input without a semantic observation`, async t => {
    const f = await fixture(t, entrance);
    const program = {version: 'actql/0.1', id: 'missing-stages'};
    let rejected;
    try {await f.client.start(program);}
    catch (error) {rejected = error;}
    assert.equal(rejected?.code, 'SubmissionNotAccepted');
    const outcome = sdk.getSubmissionOutcome(rejected);
    assert.equal(outcome?.kind, 'not_accepted', '[check-mutation:program-original-phase]');
    const input = sdk.getSubmissionInput(rejected);
    const before = [...f.operations];
    assert.equal(input.kind, 'program');
    assert.deepEqual(input.input, program);
    assert.notStrictEqual(input.input, program);
    assert.equal(Object.isFrozen(input), true);
    assert.equal(Object.isFrozen(input.input), true);
    assert.deepEqual(outcome.submissionRef, input.submissionRef);
    // The Request retains its original closed input refusal, not a semantic
    // outcome or a report obtained from a second check.
    assertOriginalInputReport(rejected, program, {issue: 'missing_field'});
    assert.equal(sdk.getSubmissionCheckObservation(structuredClone(rejected)), undefined);
    assert.equal(sdk.getSubmissionInput({...rejected}), undefined);
    assert.equal(sdk.getSubmissionOutcome({...rejected}), undefined);
    assert.strictEqual(sdk.getSubmissionInput(rejected), input);
    assert.equal(sdk.explainSubmission(rejected).observation, 'not_accepted');
    assert.deepEqual(f.operations, before, '[check-mutation:program-passive]');
    assert.deepEqual(f.stored(), []);
    assert.deepEqual(f.counts(), {submits: 0, issues: 0});
  });

  test(`${entrance}: structured Program accepted preparation failure retains phase without a semantic observation`, async t => {
    const f = await fixture(t, entrance);
    const program = {version: 'actql/0.1', id: 'original'};
    const submissionRef = f.client.newSubmission({nonce: 'preparing-program'});
    // The existing journal Owner supplies a durable preparing intent, as after
    // restart before preflight. No response or execution outcome is fabricated.
    assert.equal((await f.retainPreparingProgram(program, submissionRef)).kind, 'inserted');
    assert.equal((await f.client.lookupSubmission(submissionRef)).kind, 'preparing');
    let rejected;
    try {await f.client.start(program, {submissionRef});} catch (error) {rejected = error;}
    assert.equal(rejected?.code, 'SubmissionPreparationFailed');
    const outcome = sdk.getSubmissionOutcome(rejected);
    assert.equal(outcome?.kind, 'preparation_failed', '[check-mutation:program-original-phase]');
    const original = sdk.getSubmissionInput(rejected);
    assert.deepEqual(outcome.submissionRef, submissionRef);
    assert.deepEqual(original.submissionRef, submissionRef);
    assert.deepEqual(original.input, program);
    assert.equal(Object.isFrozen(original.input), true);
    const before = [...f.operations];
    assertOriginalInputReport(rejected, program, {issue: 'missing_field'});
    assert.equal(sdk.getSubmissionInput({...rejected}), undefined);
    assert.strictEqual(sdk.getSubmissionInput(rejected), original);
    assert.equal(sdk.explainSubmission(rejected).observation, 'preparation_failed');
    assert.deepEqual(f.operations, before, '[check-mutation:program-passive]');
    const retained = await f.client.lookupSubmission(submissionRef);
    assert.deepEqual(retained, outcome);
    assert.equal(Object.hasOwn(retained, 'checkObservation'), false);
    assert.equal(sdk.getSubmissionCheckObservation(retained), undefined);
    assert.deepEqual(f.stored(), []);
    assert.deepEqual(f.counts(), {submits: 0, issues: 0});
  });

  test(`${entrance}: structured Program refusals retain missing null and wrong-type inputs`, async t => {
    const f = await fixture(t, entrance);
    for (const [value, issue] of [[{version: 'actql/0.1', id: 'missing'}, 'missing_field'],
      [{version: 'actql/0.1', id: 'null', stages: null}, 'unexpected_null'],
      [{version: 'actql/0.1', id: 'wrong', stages: {}}, 'wrong_type']]) {
      let rejected;
      try {await f.client.start(value);} catch (error) {rejected = error;}
      assert.equal(rejected?.code, 'SubmissionNotAccepted');
      const outcome = sdk.getSubmissionOutcome(rejected);
      assert.equal(outcome?.kind, 'not_accepted', '[check-mutation:program-original-phase]');
      const before = [...f.operations];
      const original = sdk.getSubmissionInput(rejected);
      assert.deepEqual(original.input, value, '[check-mutation:program-structural-input]');
      assert.notStrictEqual(original.input, value);
      assert.equal(Object.hasOwn(original.input, 'stages'), Object.hasOwn(value, 'stages'));
      assert.equal(Object.isFrozen(original.input), true);
      if (value.stages !== null && typeof value.stages === 'object') {
        assert.equal(Object.isFrozen(original.input.stages), true);
      }
      assert.deepEqual(outcome.submissionRef, original.submissionRef);
      assertOriginalInputReport(rejected, value, {issue});
      assert.equal(sdk.getSubmissionInput({...rejected}), undefined);
      assert.strictEqual(sdk.getSubmissionInput(rejected), original);
      assert.equal(sdk.explainSubmission(rejected).observation, 'not_accepted');
      assert.deepEqual(f.operations, before, '[check-mutation:program-passive]');
      assert.deepEqual(f.stored(), []);
      assert.deepEqual(f.counts(), {submits: 0, issues: 0});
    }
  });

  test(`${entrance}: structured Program supplied violations coexist with missing declarations`, async t => {
    const f = await fixture(t, entrance);
    const program = JSON.parse(document);
    program.params = {missing: {type: 'number'}, wrong: {type: 'number'}};
    program.stages[0].steps.push({derive: {n: '$missing + $wrong'}});
    for (const wrong of ['private-value', null]) {
      let rejected;
      try {await f.client.start(program, {parameters: {wrong}});} catch (error) {rejected = error;}
      const checked = sdk.getSubmissionCheckObservation(rejected);
      assert.equal(checked?.report.verdict, 'invalid', '[check-mutation:program-mixed-verdict]');
      const programInput = sdk.getCheckInput(checked, 'program');
      const parametersInput = sdk.getCheckInput(checked, 'parameters');
      assert.deepEqual(checked.report.reasons.map(({location, ...reason}) => reason),
        [{code: 'supplied_value_type_mismatch', facts: {
          parameter: 'wrong', expected_type: 'number', actual_type: wrong === null ? 'null' : 'string'}}],
      '[check-mutation:program-mixed-facts]');
      // The retained native binder proves the type facts, but may not retain
      // authored Parameters coordinates. Any emitted location still owns them.
      const location = checked.report.reasons[0].location;
      if (location !== undefined) {
        assert.deepEqual(location, {kind: 'structured', document_id: 'parameters',
          revision: parametersInput.revision, pointer: '/wrong'});
        assert.equal(sdk.resolveCheckLocation(checked, location).input, parametersInput);
      }
      const requirement = checked.report.requirements[0];
      assert.equal(requirement.code, 'parameter_value_required');
      assert.equal(requirement.facts.parameter, 'missing');
      assert.deepEqual(requirement.location, {kind: 'structured', document_id: 'program',
        revision: programInput.revision, pointer: '/params/missing'});
      assert.equal(sdk.resolveCheckLocation(checked, requirement.location).input, programInput);
      assert.equal(JSON.stringify(checked).includes('private-value'), false);
      const before = [...f.operations];
      sdk.getCheckParameterAdmission(checked, 'missing');
      sdk.getCheckFixes(checked); sdk.explainCheckReason(requirement);
      assert.deepEqual(f.operations, before, '[check-mutation:program-passive]');
      assert.deepEqual(f.counts(), {submits: 0, issues: 0});
    }
  });

  test(`${entrance}: structured Program preparation refusals retain input without a semantic observation`, async t => {
    const f = await fixture(t, entrance);
    const unsupported = JSON.parse(document);
    unsupported.bindings = {opaque: {type: 'string'}};
    const missingStage = JSON.parse(document);
    missingStage.stages = Array.from({length: 33}, (_, index) => ({...missingStage.stages[0], id: `stage-${index}`}));
    // Default input-derived bounds reach the original structural refusal:
    // the unchanged global Result still names the now-absent "source" Stage.
    // This is invalid_structure, not the removed implicit Stage32 budget.
    for (const [program, expected] of [[unsupported, undefined], [missingStage, {issue: 'invalid_structure'}]]) {
      let rejected;
      try {await f.client.start(program);} catch (error) {rejected = error;}
      assertOriginalPreparationRefusal(f, rejected, program, expected);
    }
  });

  test(`${entrance}: structured Program Unicode and declaration refusals retain exact preparation input`, async t => {
    const f = await fixture(t, entrance);
    const unicode = {...JSON.parse(document), 'e\u0301/😀~': null};
    const defaultType = {...JSON.parse(document), params: {n: {type: 'number', default: 'private-default'}}};
    for (const [program, expected] of [[unicode, {issue: 'invalid_structure'}], [defaultType, undefined]]) {
      let rejected;
      try {await f.client.start(program);} catch (error) {rejected = error;}
      assertOriginalPreparationRefusal(f, rejected, program, expected);
      assert.equal(JSON.stringify(sdk.getSubmissionOutcome(rejected)).includes('private-default'), false);
    }
  });

  test(`${entrance}: structured Program protected Sources retain only independent public obligations`, async t => {
    const peers = [await fixture(t, entrance),
      await fixture(t, entrance, undefined, {source: {readOutcome: 'deny', publishAlias: false}}),
      await fixture(t, entrance, undefined, {source: {readOutcome: 'deny', publishAlias: true}})];
    const program = {version: 'actql/0.1', id: 'protected',
      params: {missing: {type: 'number'}, wrong: {type: 'number'}},
      stages: [{id: 'main', inputs: {rows: {connector: 'crm/main', resource: 'r', view: 'v'}},
        steps: [{select: ['private_field'], as: 'selected'}],
        results: {out: {from: 'selected', fields: ['private_field']}}}],
      results: {out: {from: {stage: 'main', result: 'out'}}}};
    const observations = [];
    for (const f of peers) {
      let rejected;
      try {await f.client.start(program, {parameters: {wrong: 'private-supplied'}});} catch (error) {rejected = error;}
      const checked = sdk.getSubmissionCheckObservation(rejected);
      assert.ok(sdk.getSubmissionOutcome(rejected), `Expected a retained rejection, received ${rejected?.code}: ${rejected?.cause?.code ?? rejected?.cause?.message}`);
      assert.deepEqual(sdk.getSubmissionOutcome(rejected).problem, {code: 'ClientProgramRejected', classification: 'operation_failed'}, '[check-mutation:program-protected-problem]');
      assert.equal(checked?.report?.verdict, 'invalid', '[check-mutation:program-protected-verdict]');
      assert.deepEqual(checked.report.coverage.unresolved, [{boundary: 'source_resolution', reason: 'unresolved_protected'}],
        '[check-mutation:program-protected-coverage]');
      assert.equal(checked.report.reasons.length, 1);
      assert.equal(checked.report.reasons[0].code, 'supplied_value_type_mismatch');
      assert.equal(checked.report.reasons[0].location.pointer, '/wrong');
      assert.equal(checked.report.requirements[0].location.pointer, '/params/missing');
      assert.equal(JSON.stringify(checked).includes('private_field'), false, '[check-mutation:program-protected-disclosure]');
      assert.equal(JSON.stringify(checked).includes('private-supplied'), false);
      assert.deepEqual(f.counts(), {submits: 0, issues: 0});
      observations.push(checked);
    }
    // Host-keyed references differ between fixtures; disclosable facts do not.
    const facts = value => ({verdict: value.report.verdict, coverage: value.report.coverage,
      reasons: value.report.reasons.map(({location, ...reason}) => ({...reason, pointer: location.pointer})),
      requirements: value.report.requirements.map(({location, ...reason}) => ({...reason, pointer: location.pointer}))});
    for (const observation of observations.slice(1)) assert.deepEqual(facts(observations[0]), facts(observation), '[check-mutation:program-protected-equivalence]');
  });

  test(`${entrance}: bound count input refusal precedes Run acceptance`, async t => {
    const f = await fixture(t, entrance);
    const program = {version: 'actql/0.1', id: 'bound-count',
      params: {n: {type: 'number', nullable: true}}, stages: [{id: 'main', inputs: {},
        steps: [{values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 1}]}, as: 'rows'},
          {take: {$param: 'n'}, as: 'selected'}],
        results: {out: {from: 'selected', fields: ['id']}}}],
      results: {out: {from: {stage: 'main', result: 'out'}}}};
    for (const [index, n] of [0, -1, 1.5, 9007199254740992, null].entries()) {
      for (const kind of ['program', 'aql-json']) {
        const options = {submissionRef: f.client.newSubmission({nonce: `${kind}-${index}`}), parameters: {n}};
        await assert.rejects(kind === 'program' ? f.client.start(program, options)
          : f.client.startSource(JSON.stringify(program), {...options, format: 'json'}),
        error => {
          assert.equal(error.code, 'SubmissionNotAccepted');
          assert.equal(sdk.getSubmissionOutcome(error).problem.code, 'ClientProgramInvalidInput',
            '[check-mutation:bound-count-category]');
          return true;
        });
        assert.deepEqual(f.counts(), {submits: 0, issues: 0});
        assert.deepEqual(f.stored(), []);
      }
    }
    const submissionRef = f.client.newSubmission({nonce: 'missing-count'});
    let rejected;
    await assert.rejects(f.client.start(program, {submissionRef}), error => {
      notAccepted('ClientProgramNeedsInputs')(error);
      rejected = sdk.getSubmissionOutcome(error);
      return true;
    });
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), rejected);
    const beforeReplay = f.activity();
    await assert.rejects(f.client.start(program, {submissionRef}), error => {
      notAccepted('ClientProgramNeedsInputs')(error);
      assert.deepEqual(sdk.getSubmissionOutcome(error), rejected);
      return true;
    });
    assert.equal(f.activity().preparations, beforeReplay.preparations);
    await assert.rejects(f.client.start(program, {submissionRef, parameters: {n: 1}}),
      error => {
        assert.equal(error.code, 'SubmissionConflict');
        assert.equal(sdk.getSubmissionAttempt(error)?.reason, 'intent');
        assert.deepEqual(sdk.getSubmissionAttempt(error).submissionRef, submissionRef);
        assert.equal(sdk.getSubmissionOutcome(error), undefined);
        return true;
      });
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), rejected);
    assert.deepEqual(f.counts(), {submits: 0, issues: 0});
    assert.deepEqual(f.stored(), []);
  });
}


for (const entrance of ['local', 'https']) {
  test(`${entrance}: temporal input refusal precedes Run acceptance`, async t => {
    const f = await fixture(t, entrance);
    for (const field of ['size', 'step', 'offset']) {
      const program = {version: 'actql/0.1', id: 'temporal-input',
        params: {n: {type: 'number'}}, stages: [{id: 'main', inputs: {},
          steps: [{values: {schema: {id: {type: 'number', nullable: false}},
            rows: [{id: 1}]}, as: 'rows'},
          {row_window: {time: 'id', kind: 'sliding', size: 1, step: 1,
            [field]: {$param: 'n'}}, as: 'selected'}],
          results: {out: {from: 'selected', fields: ['id']}}}],
        results: {out: {from: {stage: 'main', result: 'out'}}}};
      const invalid = field === 'offset' ? [1.5, 9007199254740992]
        : [0, -1, 1.5, 9007199254740992];
      for (const [index, n] of invalid.entries()) {
        for (const kind of ['program', 'aql-json']) {
          const options = {submissionRef: f.client.newSubmission({nonce: `${field}-${kind}-${index}`}), parameters: {n}};
          await assert.rejects(kind === 'program' ? f.client.start(program, options)
            : f.client.startSource(JSON.stringify(program), {...options, format: 'json'}),
          error => {
            assert.equal(error.code, 'SubmissionNotAccepted');
            assert.equal(sdk.getSubmissionOutcome(error).problem.code, 'ClientProgramInvalidInput',
              '[check-mutation:temporal-input-category]');
            return true;
          });
          assert.deepEqual(f.counts(), {submits: 0, issues: 0});
          assert.deepEqual(f.stored(), []);
        }
      }
      for (const kind of ['program', 'aql-json']) {
        const options = {submissionRef: f.client.newSubmission({nonce: `${field}-${kind}-missing`}), parameters: {}};
        await assert.rejects(kind === 'program' ? f.client.start(program, options)
          : f.client.startSource(JSON.stringify(program), {...options, format: 'json'}),
        notAccepted('ClientProgramNeedsInputs'));
        await assert.rejects(kind === 'program'
          ? f.client.start(program, {...options, submissionRef: f.client.newSubmission({nonce: `${field}-${kind}-null`}), parameters: {n: null}})
          : f.client.startSource(JSON.stringify(program), {...options, submissionRef: f.client.newSubmission({nonce: `${field}-${kind}-null`}), parameters: {n: null}, format: 'json'}),
        notAccepted('ClientProgramInvalidInput'));
      }
      assert.deepEqual(f.counts(), {submits: 0, issues: 0});
      assert.deepEqual(f.stored(), []);
    }
  });
}


for (const entrance of ['local', 'https']) {
  test(`${entrance}: valid signed temporal offsets preserve Run acceptance`, async t => {
    const f = await fixture(t, entrance);
    for (const [index, n] of [-1, 0, 1].entries()) {
      const program = {version: 'actql/0.1', id: 'signed-temporal-input',
        params: {n: {type: 'number'}}, stages: [{id: 'main', inputs: {},
          steps: [{values: {schema: {id: {type: 'number', nullable: false}},
            rows: [{id: 1}]}, as: 'rows'},
          {row_window: {time: 'id', kind: 'sliding', size: 1, step: 1,
            offset: {$param: 'n'}}, as: 'selected'}],
          results: {out: {from: 'selected', fields: ['id']}}}],
        results: {out: {from: {stage: 'main', result: 'out'}}}};
      for (const kind of ['program', 'aql-json']) {
        const options = {submissionRef: f.client.newSubmission({nonce: `signed-${kind}-${index}`}), parameters: {n}};
        const result = await (kind === 'program' ? f.client.start(program, options)
          : f.client.startSource(JSON.stringify(program), {...options, format: 'json'}));
        assert.equal(typeof result.ref.runDefinitionCid, 'string');
        assert.equal(sdk.explainSubmission(result).observation, 'run_reference_received');
      }
      assert.deepEqual(f.counts(), {submits: (index + 1) * 2, issues: (index + 1) * 2});
      assert.equal(f.stored().length, (index + 1) * 2);
    }
  });
}


// Independently authored public inputs. The real preparation, checker, Run
// issuer and SQLite journal above observe only the SDK's one detached request.
const nestedDeclaration = () => ({type: 'object', fields: {nested:
  {type: 'array', items: {type: 'number', nullable: true}}}});
const nestedParameterProgram = declaration => {
  const program = JSON.parse(document);
  program.params = {x: declaration};
  program.stages[0].steps.push({from: 'selected',
    derive: {value: {$param: 'x'}}, as: 'bound'});
  program.stages[0].results.rows = {from: 'bound', fields: ['value']};
  return program;
};
const scalarProgram = value => {
  const program = JSON.parse(document);
  program.stages[0].steps[0].values.schema.id.nullable = true;
  program.stages[0].steps[0].values.rows = [{id: value}];
  return program;
};
const numericInputCases = value => {
  const nested = {nested: [value]};
  const declaration = nestedDeclaration();
  const defaultDeclaration = {...nestedDeclaration(), default: nested};
  return [
    ['start parameters', 'submit-intent', client => client.start(nestedParameterProgram(declaration),
      {submissionRef: client.newSubmission({nonce: 'numeric-start-parameters'}), parameters: {x: nested}})],
    ['start Program values', 'submit-intent', client => client.start(scalarProgram(value),
      {submissionRef: client.newSubmission({nonce: 'numeric-start-values'})})],
    ['start default', 'submit-intent', client => client.start(nestedParameterProgram(defaultDeclaration),
      {submissionRef: client.newSubmission({nonce: 'numeric-start-default'}), parameters: {}})],
    ['aql parameters', 'submit-intent', client => client.startSource('SELECT @x AS n',
      {format: 'sql', submissionRef: client.newSubmission({nonce: 'numeric-aql-parameters'}),
        parameterDeclarations: {x: declaration}, parameters: {x: nested}})],
    ['aql default', 'submit-intent', client => client.startSource('SELECT @x AS n',
      {format: 'sql', submissionRef: client.newSubmission({nonce: 'numeric-aql-default'}),
        parameterDeclarations: {x: defaultDeclaration}, parameters: {}})],
    ['check parameters', 'check', client => client.check('SELECT @x AS n',
      {kind: 'text', scope: 'bound_input', format: 'sql', parameterDeclarations: {x: declaration}, parameters: {x: nested}})],
    ['check default', 'check', client => client.check('SELECT @x AS n',
      {kind: 'text', scope: 'bound_input', format: 'sql', parameterDeclarations: {x: defaultDeclaration}, parameters: {}})],
  ];
};

for (const entrance of ['local', 'https']) {
  test(`${entrance}: all SDK input paths refuse lossy numbers before credentials and Host admission`, async t => {
    const f = await fixture(t, entrance), before = f.activity();
    for (const value of [NaN, Infinity, -Infinity, -0,
      ...[NaN, Infinity, -Infinity, -0].map(value => new Number(value)),
      {toJSON: () => Infinity}, {toJSON: () => -0},
      Object.assign(new Number(1), {valueOf: () => NaN}),
      Object.assign(new Number(1), {[Symbol.toPrimitive]: () => -0})]) {
      for (const [name, operation, invoke] of numericInputCases(value)) {
        await assert.rejects(invoke(f.client), error => {
          assert.equal(error.code, operation === 'check' ? 'InvalidCheckRequest' : 'InvalidClientPayload',
            `[request-snapshot:local-refusal] ${name}`);
          assert.equal(sdk.getSubmissionInput(error), undefined);
          assert.equal(sdk.explainSubmission(error), undefined);
          return true;
        });
        assert.deepEqual(f.activity(), before, '[request-snapshot:before-credentials]');
        assert.deepEqual(f.operations, ['connect'], '[request-snapshot:zero-exchange]');
        assert.deepEqual(f.counts(), {submits: 0, issues: 0}, '[request-snapshot:zero-admission]');
        assert.deepEqual(f.stored(), []);
        assert.deepEqual(f.received, []);
      }
    }
  });

  test(`${entrance}: finite and null SDK inputs retain real check and Run acceptance`, async t => {
    // Each independently authored value gets a fresh request journal so the
    // fixed request IDs exercise input admission, not request-ID collisions.
    for (const value of [null, 0, 1.25, -2, Number.MAX_VALUE, Number.MIN_VALUE, new Number(3.5)]) {
      const f = await fixture(t, entrance);
      let submits = 0, checks = 0;
      for (const [name, operation, invoke] of numericInputCases(value)) {
        const result = await invoke(f.client);
        if (operation === 'check') {
          checks++;
          assert.equal(result.outcome, 'completed', name);
          assert.equal(result.report.verdict, 'verified', name);
        } else {
          submits++;
          assert.equal(sdk.explainSubmission(result).observation, 'run_reference_received', name);
          const snapshot = sdk.getSubmissionInput(result);
          assert.deepEqual(f.received.at(-1), {input: snapshot.input, parameters: snapshot.parameters},
            '[request-snapshot:received-value]');
          assert.ok(Object.isFrozen(snapshot.input));
          assert.ok(snapshot.parameters === null || Object.isFrozen(snapshot.parameters));
        }
      }
      assert.equal(checks, 2);
      assert.deepEqual(f.counts(), {submits: 5, issues: 5});
      assert.equal(f.stored().length, 5);
      assert.equal(f.operations.filter(operation => operation === 'submit-intent').length, submits);
    }
  });

  test(`${entrance}: SDK snapshots serialize caller values once before the first await`, async t => {
    for (const operation of ['start', 'startSource', 'check']) {
      const f = await fixture(t, entrance);
      let conversions = 0, serializations = 0;
      const boxed = Object.assign(new Number(1), {valueOf: () => { conversions++; return 3.5; }});
      const parameters = {x: {toJSON() { serializations++; return {nested: [boxed, null]}; }}};
      const declarations = {x: nestedDeclaration()};
      const program = nestedParameterProgram(declarations.x);
      const expectedInput = operation === 'start' ? structuredClone(program) :
        {text: 'SELECT @x AS n', format: 'sql', parameterDeclarations: structuredClone(declarations)};
      const release = f.pauseNext();
      const pending = operation === 'start'
        ? f.client.start(program, {submissionRef: f.client.newSubmission({nonce: 'one-snapshot'}), parameters})
        : f.client[operation]('SELECT @x AS n', {format: 'sql',
          ...(operation === 'check' ? {kind: 'text', scope: 'bound_input'} :
            {submissionRef: f.client.newSubmission({nonce: 'one-snapshot'})}),
          parameterDeclarations: declarations, parameters});
      assert.equal(conversions, 1);
      assert.equal(serializations, 1);
      // Mutation during the real Local authentication / HTTPS credential wait
      // cannot change the already-owned request or introduce a second snapshot.
      parameters.x = {nested: [Infinity]};
      declarations.x.type = 'number';
      program.stages[0].steps[0].values.rows[0].id = -0;
      release();
      const result = await pending;
      assert.equal(conversions, 1, '[request-snapshot:one-conversion]');
      assert.equal(serializations, 1, '[request-snapshot:one-serialization]');
      assert.deepEqual(f.received, [{input: expectedInput,
        parameters: {x: {nested: [3.5, null]}}}], '[request-snapshot:pre-await-custody]');
      if (operation === 'check') {
        assert.equal(result.report.verdict, 'verified');
        assert.deepEqual(sdk.getCheckInput(result, 'parameters').value, {x: {nested: [3.5, null]}});
        assert.deepEqual(f.counts(), {submits: 0, issues: 0});
      } else {
        const snapshot = sdk.getSubmissionInput(result);
        assert.deepEqual(snapshot.input, expectedInput);
        assert.deepEqual(snapshot.parameters, {x: {nested: [3.5, null]}});
        assert.ok(Object.isFrozen(snapshot.parameters.x.nested));
        assert.deepEqual(f.counts(), {submits: 1, issues: 1});
      }
    }
  });
}
