import {buildSync} from 'esbuild';
import {parse} from 'acorn';
import './typed-results.test.mjs';
import './request-recovery.test.mjs';
import './source-query.test.mjs';
import './delivery-lookup-failure.test.mjs';
import './check-reason-catalog.test.mjs';
import './domain-carrier-presentation.test.mjs';
import './connection-string.test.mjs';
import './connection-string-client.test.mjs';
import './client-close.test.mjs';
import './operation-formats.test.mjs';
import './run-observation-protocol.test.mjs';
import './operation-diagnostic-locales.test.mjs';
import './check-requirement-frontier.test.mjs';
import './check-locations.test.mjs';
import './check-output-formats.test.mjs';
import './check-document-sessions.test.mjs';
import './check-session-presentation.test.mjs';
import './check-presentation.test.mjs';
import './check-protocol-failures.test.mjs';
import './submission-input-admission.test.mjs';
import './resource-protocol-failures.test.mjs';
import './profile-observation.test.mjs';
import './cancellation-lookup-explanation.test.mjs';
import './effect-uncertainty.test.mjs';
import test, {mock} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {createServer} from 'node:http';

import {checkReasonSchemaCid, checkOutcomeSchemaCid} from '@actql/client-wire';
import {connect, ClientError, getCheckInput, getSubmissionInput, getSubmissionOutcome, explainSubmission, explainRunObservationFailure, resolveCheckLocation, explainCheckReason, explainCheckOutcome, getCheckPresentationInfo} from './index.mjs';
import {submissionEpoch, originalSubmission, readySubmissionAttempt, submissionAttempt} from './submission-fixture.mjs';
import type {ConnectionOptions, SubmissionReference} from './index.mjs';

type RequestFixture = {body: string; headers: Record<string, string>};
type RecordedRequest = {operation: string | undefined; body: Record<string, unknown>; headers?: Record<string, string>};

test('completed timeout-backed waits do not retain closed SDK clients', t => {
  const fixture = new URL('../../adapters/workers/sdk-port.fixture.mjs', import.meta.url);
  const output = execFileSync(process.execPath, ['--expose-gc', '--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import {setImmediate as turn} from 'node:timers/promises';
    import {exercise} from ${JSON.stringify(fixture.href)};

    const clients = [];
    const callerSignals = [];
    for (let index = 0; index < 5; index++) {
      const signal = AbortSignal.timeout(60_000);
      callerSignals.push(signal);
      let waitSignal;
      const result = await exercise({
        signal,
        observeClient(client) { clients.push(new WeakRef(client)); },
        observeWaitSignal(pending) {
          assert.equal(pending.aborted, false);
          waitSignal = pending;
        },
      });
      assert.equal(result.waited, 'succeeded');
      assert.deepEqual(result.events.slice(-3), ['seal', 'release', 'close']);
      assert.equal(waitSignal.aborted, true);
      const {name, message, code} = waitSignal.reason;
      assert.deepEqual({name, message, code},
        {name: 'AbortError', message: 'This operation was aborted', code: 20});
    }

    for (let pass = 0; pass < 8; pass++) {
      await turn();
      globalThis.gc();
    }
    assert.ok(callerSignals.every(signal => !signal.aborted));
    console.log(JSON.stringify({node: process.version, closed: clients.length,
      retained: clients.filter(ref => ref.deref() !== undefined).length}));
  `], {encoding: 'utf8', timeout: 20_000});
  const observed = JSON.parse(output);
  t.diagnostic(output.trim());
  assert.deepEqual(observed, {node: process.version, closed: 5, retained: 0});
});

test('check presentation revisions are immutable and separate from schema identity', () => {
  for (const [options, locale] of [[undefined, 'en'], [{locale: 'en'}, 'en'],
    [{locale: 'ja'}, 'ja'], [{locale: 'ja-JP'}, 'ja'], [{locale: 'fr'}, 'en'],
    [{get locale(): never { throw new Error('private locale cause'); }}, 'en']] as const) {
    const info = getCheckPresentationInfo(options);
    assert.deepEqual(info, {locale, translationRevision: `2026-10-25.${locale}.11`});
    assert.equal(Object.isFrozen(info), true);
    assert.equal(Object.hasOwn(info, 'reasonSchemaCid'), false);
    assert.equal(Object.hasOwn(info, 'outcomeSchemaCid'), false);
  }
});

test('check locale lookup cannot replace a copied observation during presentation', () => {
  const invalid = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
  invalid.report.context_ref = 'ctx:locale-original';
  const explanation = explainCheckOutcome(invalid, {get locale() {
    invalid.report.verdict = 'verified';
    invalid.report.scope.kind = 'template';
    invalid.report.context_ref = 'ctx:locale-replacement';
    return 'ja';
  }});
  assert(explanation?.outcome === 'completed');
  assert.equal(explanation.report.verdict, 'invalid', '[check-mutation:check-locale-snapshot]');
  assert.deepEqual(explanation.report, {completeness: 'complete', verdict: 'invalid',
    scope: {kind: 'bound_input'}, contextRef: 'ctx:locale-original'});
  assert.equal(explanation.summary, '検査範囲内の入力違反が確認されました。');
  for (const unavailable of [false, true]) {
    const outcome = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-reporting-failure.json', import.meta.url), 'utf8'));
    outcome.outcome = unavailable ? 'unavailable' : 'failed';
    outcome.problem.code = unavailable ? 'check_unavailable' : 'check_internal';
    if (!unavailable) {
      outcome.partial_report = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8')).report;
      outcome.partial_report.context_ref = 'ctx:locale-original';
    }
    const view = explainCheckOutcome(outcome, {get locale() {
      outcome.correlation_ref = 'corr:locale-replacement';
      outcome.problem.code = 'future_problem';
      if (outcome.partial_report) {
        outcome.partial_report.verdict = 'verified';
        outcome.partial_report.context_ref = 'ctx:locale-replacement';
      }
      return 'ja';
    }});
    assert(view && view.outcome !== 'completed');
    assert.equal(view.correlationRef, 'corr:independent-reporting-failure');
    assert.deepEqual(view.problem, {kind: 'known', code: unavailable ? 'check_unavailable' : 'check_internal'});
    if (!unavailable) {
      assert(view.outcome === 'failed' && view.report);
      assert.equal(view.report.verdict, 'invalid');
      assert.equal(view.report.contextRef, 'ctx:locale-original');
      assert.equal(view.report.completeness, 'partial');
    }
  }
});

test('localized unknown reasons and problems never hide malformed protocol values', () => {
  const fixture = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-reporting-failure.json', import.meta.url), 'utf8'));
  const failure = {...fixture, problem: {code: 'future_reporting_failure'}};
  const explanation = explainCheckOutcome(failure, {locale: 'ja'});
  assert(explanation?.outcome === 'failed');
  assert.deepEqual(explanation.problem, {kind: 'unknown', code: 'future_reporting_failure'});
  assert.equal(explanation.correlationRef, 'corr:independent-reporting-failure');
  assert.equal(explanation.summary,
    '束縛された検査報告全体を作成できませんでした。この問題コードに対応する説明はありません。');
  assert.equal(Object.hasOwn(explanation, 'next'), false);
  assert.deepEqual(explainCheckReason({code: 'future_reason'}, {locale: 'ja'}),
    {kind: 'unknown', summary: 'この理由に対応する説明はありません。'});
  for (const broken of [{...failure, outcome: 'future_outcome'},
    {...failure, correlation_ref: undefined}, {...failure, problem: {code: 42}}]) {
    assert.equal(explainCheckOutcome(broken, {locale: 'ja'}), undefined);
  }
  const known = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
  known.report.reasons[0].facts.actual_type = 42;
  assert.equal(explainCheckOutcome(known, {locale: 'ja'}), undefined,
    'Malformed known facts remain a malformed outcome, not a translated unknown reason');
});

test('localized partial and unavailable fixtures preserve their incomplete boundaries', () => {
  const metadata = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-reporting-failure.json', import.meta.url), 'utf8'));
  const invalid = JSON.parse(readFileSync(new URL('../client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
  const partial = explainCheckOutcome({...metadata, problem: {code: 'check_internal'},
    partial_report: invalid.report}, {locale: 'ja'});
  assert(partial?.outcome === 'failed' && partial.report);
  assert.equal(partial.report.verdict, 'invalid');
  assert.equal(partial.report.completeness, 'partial');
  assert.equal(partial.report.contextRef, invalid.report.context_ref);
  assert.equal(partial.correlationRef, 'corr:independent-reporting-failure');
  assert.equal(partial.summary, '検査内部の失敗により、束縛された検査報告全体を作成できませんでした。');
  const unavailable = explainCheckOutcome({...metadata, outcome: 'unavailable',
    problem: {code: 'check_unavailable'}}, {locale: 'ja'});
  assert(unavailable?.outcome === 'unavailable');
  assert.equal(unavailable.correlationRef, 'corr:independent-reporting-failure');
  assert.equal(unavailable.summary, '安全な公開報告に必要な検査範囲と文脈を利用できません。');
  for (const explanation of [partial, unavailable]) assert.equal(Object.hasOwn(explanation, 'next'), false);
  for (const key of ['report', 'scope', 'contextRef', 'verdict']) {
    assert.equal(Object.hasOwn(unavailable, key), false);
  }
});

test('missing or malformed translation data falls back to the same safe English text', async () => {
  const source = readFileSync(new URL('./check-presentation.mjs', import.meta.url), 'utf8');
  const tree = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const key = 'reason.query_syntax_invalid';
  const catalogs = tree.body.flatMap(node => node.type === 'VariableDeclaration' ? node.declarations : [])
    .filter(node => node.id.type === 'Identifier' && node.id.name === 'japanese');
  assert.equal(catalogs.length, 1);
  const entries: {start: number; end: number}[] = [];
  const pending: unknown[] = [catalogs[0].init];
  while (pending.length) {
    const node = pending.pop();
    if (!node || typeof node !== 'object') continue;
    if ('type' in node && node.type === 'Property' && 'key' in node && node.key !== null &&
        typeof node.key === 'object' && 'value' in node.key && node.key.value === key &&
        'start' in node && typeof node.start === 'number' && 'end' in node && typeof node.end === 'number') {
      entries.push({start: node.start, end: node.end});
    }
    pending.push(...Object.values(node));
  }
  assert.equal(entries.length, 1, 'replace the original emitted Japanese entry');
  const [{start, end}] = entries;
  const english = ['The query syntax is invalid.', 'Correct the query syntax at the reported location when available.'];
  for (const replacement of ["'unrelated': ['missing']", "'reason.query_syntax_invalid': [42]",
    "'reason.query_syntax_invalid': ['', '']"]) {
    const bundled = buildSync({stdin: {contents: source.slice(0, start) + replacement + source.slice(end),
      resolveDir: fileURLToPath(new URL('./', import.meta.url)), sourcefile: 'check-presentation.mjs'},
      bundle: true, platform: 'browser', format: 'esm', target: 'es2022', write: false});
    const module = await import(`data:text/javascript;base64,${Buffer.from(bundled.outputFiles[0].contents).toString('base64')}`);
    assert.deepEqual(module.localizeCheck('reason.query_syntax_invalid', english, {locale: 'ja'}), english);
  }
});

test('check outcome explanations preserve unknown problems and reject malformed reports', () => {
  const metadata = {version: 'actql-check-outcome/0.1', reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid};
  for (const code of ['future_reporting_failure', 'verified', 'check_unavailable', 'constructor']) {
    const explanation = explainCheckOutcome({...metadata, outcome: 'failed', correlation_ref: 'corr:fixture', problem: {code}});
    assert(explanation?.outcome === 'failed');
    assert.deepEqual(explanation.problem, {kind: 'unknown', code});
    assert.equal(explanation.report, undefined);
    assert.equal(Object.hasOwn(explanation, 'next'), false);
  }
  const unavailable = explainCheckOutcome({...metadata, outcome: 'unavailable',
    correlation_ref: 'corr:fixture', problem: {code: 'check_report_unbounded'}});
  assert(unavailable?.outcome === 'unavailable');
  assert.equal(unavailable.problem.kind, 'unknown');
  assert.equal(Object.hasOwn(unavailable, 'report'), false);
  const report = {context_ref: 'ctx:fixture', scope: {kind: 'bound_input'}, verdict: 'undetermined',
    runnable: {verdict: 'no', reasons: [{code: 'implementation_limit'}]},
    inputs: [{document_id: 'source', revision: 'rev:' + '1'.repeat(64), kind: 'text', byte_length: 6}],
    reasons: [], requirements: [], coverage: {limits: [{code: 'implementation_limit'}], unresolved: []}};
  const partial = explainCheckOutcome({...metadata, outcome: 'failed', correlation_ref: 'corr:fixture', problem: {code: 'future'},
    partial_report: report});
  assert(partial?.outcome === 'failed' && partial.report);
  assert.deepEqual(partial.report, {completeness: 'partial', verdict: 'undetermined',
    scope: {kind: 'bound_input'}, contextRef: 'ctx:fixture'});
  report.scope.kind = 'changed-after-explanation';
  assert.equal(partial.report.scope.kind, 'bound_input');
  assert.equal(Object.isFrozen(partial.report.scope), true);
  for (const malformed of [undefined, {}, {...metadata, outcome: 'future'},
    {...metadata, outcome: 'failed', correlation_ref: 'corr:fixture', problem: {code: 'check_internal', message: 'private'}},
    {...metadata, outcome: 'unavailable', correlation_ref: 'corr:fixture',
      problem: {code: 'check_unavailable'}, partial_report: report},
    {...metadata, outcome: 'completed', report: {...report, scope: {kind: 'bound_input'},
      verdict: 'verified', coverage: {limits: [{code: 'implementation_limit'}], unresolved: []}}},
  ]) assert.equal(explainCheckOutcome(malformed), undefined);
});

test('constraint explanations use owned families without choosing a failed numeric bound', () => {
  const hints = {
    numeric: 'Supply a number satisfying the declared integer, minimum and maximum constraints.',
    duration: 'Supply a string in the admitted duration format.',
    array_length: 'Supply an array with the declared exact length.',
    array_size: 'Supply an array within the declared maximum item count.',
  };
  for (const [constraint, hint] of Object.entries(hints)) {
    assert.deepEqual(explainCheckReason({code: 'supplied_value_constraint_violation',
      facts: {parameter: 'private-name', constraint}}),
    {kind: 'known', summary: 'A supplied value violates a declared constraint.', hint});
  }
  assert.equal(explainCheckReason({code: 'future_code', facts: {constraint: 'numeric'}}).kind, 'unknown');
  assert.equal(explainCheckReason({code: 'supplied_value_constraint_violation',
    facts: {constraint: 'private-provider-text'}}).hint,
  'Correct the value to satisfy the declared constraint family.');
});

test('Boolean predicate explanations retain the requirement without exposing input text', () => {
  assert.deepEqual(explainCheckReason({code: 'query_expression_invalid',
    facts: {issue: 'expected_boolean', value: 'private-predicate'}}),
  {kind: 'known', summary: 'A predicate must have Boolean type.',
    hint: 'Use a Boolean condition, such as a comparison, in the predicate.'});
  assert.equal(explainCheckReason({code: 'future_code', facts: {issue: 'expected_boolean'}}).kind, 'unknown');
});

test('default type explanations advise correcting the declaration rather than supplying a value', () => {
  assert.deepEqual(explainCheckReason({code: 'parameter_default_type_mismatch',
    facts: {parameter: 'minimum', expected_type: 'number', actual_type: 'string'}}),
  {kind: 'known', summary: 'A parameter default does not match its declared type.',
    hint: 'Correct the default to match the declared type, then check again.'});
});

test('Graph explanations require a known operation and owned issue', () => {
  assert.deepEqual(explainCheckReason({code: 'graph_operation_invalid',
    facts: {operation: 'components', issue: 'invalid_kind'}}),
  {kind: 'known', summary: 'The components kind is invalid.',
    hint: 'Choose weak or strong for components kind.'});
  assert.deepEqual(explainCheckReason({code: 'graph_operation_invalid',
    facts: {operation: 'components', issue: 'invalid_output_rows'}}),
  {kind: 'known', summary: 'The components output row limit is invalid.',
    hint: 'Supply a positive safe integer for components max_output_rows.'});
  assert.deepEqual(explainCheckReason({code: 'graph_operation_invalid',
    facts: {operation: 'subgraph', issue: 'invalid_node_selector'}}),
  {kind: 'known', summary: 'The Subgraph node selector is invalid.',
    hint: 'Provide one selector: nonempty ids, a named Relation with an id field, or a node where predicate.'});
  for (const facts of [undefined, {}, {issue: 'invalid_kind'},
    {operation: 'future_operation', issue: 'invalid_kind'},
    {operation: 'components', issue: 'private_provider_text'},
    {operation: 'components', issue: 'invalid_node_selector'},
    {operation: 'subgraph', issue: 'invalid_kind'}]) {
    assert.deepEqual(explainCheckReason({code: 'graph_operation_invalid', facts}),
      {kind: 'unknown', summary: 'No supported explanation is available for this reason.'});
  }
});

const ref = Object.freeze({namespaceId: 'namespace-a',
  authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`});
const profile = Object.freeze({version: 'actql-client-host/0.1',
  mode: 'remote', owner: 'remote', durability: 'durable',
  scopeRef: 'scope-a', capabilities: ['aql-document', 'result-jsonl'], submissionEpoch,
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10,
    maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}});
const admission = Object.freeze({ref, durability: 'durable', revision: 4});
const state = Object.freeze({version: 'actql-run-state/0.1',
  run_id: 'run-a', revision: 11, status: 'succeeded',
  updated_at: '2026-09-24T00:00:00.000Z',
  next_action: {kind: 'refresh_availability', results: ['answer']},
  result_available: false,
  result_availability: {answer: {
    state: 'unknown', observed_at: '2026-09-24T00:00:00.000Z',
    reason: 'verification_pending'}}});
const options = {mode: 'remote', endpoint: 'https://host.example/',
  token: () => 'scoped-token'} as const;
const oversizedControl = (cancelled: boolean[]) => new Response(new ReadableStream({
  start(controller) {
    controller.enqueue(new Uint8Array(1024 * 1024));
    controller.enqueue(new Uint8Array([123]));
  },
  cancel() { cancelled.push(true); },
}));

test('check refuses source coercion before serialization or transport', async t => {
  let sent = 0;
  mock.method(globalThis, 'fetch', async (url: URL) => {
    assert.ok(url.pathname.endsWith('/connect'));
    sent++;
    return Response.json(profile);
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  await assert.rejects(client.check({toJSON() { assert.fail('source coercion'); }} as unknown as string,
    {kind: 'text', scope: 'bound_input', format: 'sql'}), {code: 'InvalidCheckRequest'});
  assert.equal(sent, 1);
});

test('check rejects a location inside an original UTF-8 scalar', async t => {
  const revision = 'rev:' + '4'.repeat(64);
  let start = 9;
  mock.method(globalThis, 'fetch', async (url: URL) => url.pathname.endsWith('/connect')
    ? Response.json(profile) : Response.json({version: 'actql-check-outcome/0.1',
      reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'completed', report: {
        context_ref: 'ctx:fixture', scope: {kind: 'bound_input'}, verdict: 'invalid',
        runnable: {verdict: 'no', reasons: [{code: 'supplied_value_type_mismatch'}]},
        inputs: [{document_id: 'source', kind: 'text', revision, byte_length: 18}],
        reasons: [{code: 'query_syntax_invalid', location: {kind: 'text',
          document_id: 'source', revision, start_byte: start, end_byte: 12,
          precision: 'exact'}}], requirements: [], coverage: {limits: [], unresolved: []}}}));
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  await assert.rejects(client.check("SELECT '😀' AS n", {kind: 'text', scope: 'bound_input', format: 'sql'}),
    {code: 'InvalidHostCheckOutcome'});
  start = 8;
  const result = await client.check("SELECT '😀' AS n", {kind: 'text', scope: 'bound_input', format: 'sql'});
  assert(result.outcome === 'completed');
  const location = result.report.reasons[0].location;
  assert(location);
  const resolved = resolveCheckLocation(result, location);
  assert(resolved && 'text' in resolved);
  assert.equal(resolved.text, '😀');
  const missingRevision = {...location, revision: undefined} as unknown as typeof location;
  assert.equal(resolveCheckLocation(result, missingRevision), undefined);
  assert.equal(resolveCheckLocation(result,
    {...location, revision: 'rev:' + '5'.repeat(64)}), undefined);
});

test('review wire budget covers maximum base64 without relaxing body limits',
  async t => {
    const maximum = 1024 * 1024;
    let content = Buffer.alloc(maximum, 97);
    const checkpointCid = `sha256:${'c'.repeat(64)}`;
    mock.method(globalThis, 'fetch', async (url: URL) => {
      if (url.pathname.endsWith('/connect')) return Response.json(profile);
      return Response.json({kind: 'review', checkpointCid,
        artifactCid: `sha256:${createHash('sha256').update(content).digest('hex')}`,
        byteLength: content.length, contentBase64: content.toString('base64')});
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    const result = await client.reviewCheckpoint(checkpointCid,
      {maxBytes: maximum});
    assert.deepEqual(Buffer.from(result.bytes), content);
    assert.ok(content.toString('base64').length > maximum);
    content = Buffer.alloc(maximum + 1, 97);
    await assert.rejects(client.reviewCheckpoint(checkpointCid,
      {maxBytes: maximum}), {code: 'InvalidHostCheckpointReview'});
  });

test('check refuses a Host verdict that contradicts its own evidence',
  async t => {
    const version = 'actql-check-outcome/0.1';
    const report = (verdict: string, reasons: readonly {code: string}[], limits: readonly {code: string}[], unresolved: readonly {reason: string}[]) => ({version, reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid,
      outcome: 'completed', report: {context_ref: 'ctx:a', requirements: [], inputs: [{document_id: 'source', revision: 'rev:' + '1'.repeat(64), kind: 'text', byte_length: 13}],
        scope: {kind: 'bound_input'}, verdict, reasons,
        runnable: verdict === 'verified' ? {verdict: 'yes', reasons: []} :
          {verdict: 'no', reasons: [{code: reasons[0]?.code ?? limits[0]?.code ??
            unresolved[0]?.reason ?? 'fixture_blocked'}]},
        coverage: {limits, unresolved}}});
    const limit = [{code: 'analysis_budget_exhausted'}];
    const open = [{boundary: 'source_resolution',
      reason: 'unresolved_protected'}];
    const violation = [{code: 'supplied_value_invalid'}];
    let reply: unknown;
    mock.method(globalThis, 'fetch', async (url: URL) =>
      url.pathname.endsWith('/connect') ? Response.json(profile)
        : Response.json(reply));
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    const check = () => client.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'});
    for (const inconsistent of [
      report('verified', [], limit, open),
      report('verified', [], limit, []),
      report('verified', [], [], open),
      report('verified', violation, [], []),
      report('invalid', [], limit, []),
      report('undetermined', violation, limit, []),
      report('undetermined', [], [], []),
      {version, reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'failed', correlation_ref: 'corr:fixture', problem: {code: 'check_internal'},
        partial_report: report('invalid', [], [], open).report},
    ]) {
      reply = inconsistent;
      await assert.rejects(check(), {code: 'InvalidHostCheckOutcome'},
        JSON.stringify(inconsistent));
    }
    // Consistent outcomes are admitted, including codes this Client does not
    // know yet.
    for (const consistent of [
      report('verified', [], [], []),
      report('invalid', [{code: 'later_violation'}], limit, open),
      report('undetermined', [], [{code: 'later_limit'}], []),
    ]) {
      reply = consistent;
      assert.deepEqual(await check(), consistent);
    }
  });

test('peek bounds decoded JSON independently of escaped wire size', async t => {
  const maximum = 4 * 1024 * 1024;
  const prefix = JSON.stringify([{value: '\\"日本語'.repeat(120000)}]);
  let rowsJson = prefix.slice(0, -3) +
    'a'.repeat(maximum - Buffer.byteLength(prefix)) + prefix.slice(-3);
  assert.equal(Buffer.byteLength(rowsJson), maximum);
  assert.ok(Buffer.byteLength(JSON.stringify(rowsJson)) > maximum);
  mock.method(globalThis, 'fetch', async (url: URL) =>
    url.pathname.endsWith('/connect') ? Response.json(profile) :
      Response.json({resourceConnection: 'connection', resource: 'resource',
        observationCid: `sha256:${'c'.repeat(64)}`, fields: ['value'],
        rowsJson, limited: false}));
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  assert.deepEqual((await client.peekResource('connection', 'resource',
    {fields: ['value'], maxBytes: maximum})).rows, JSON.parse(rowsJson));
  rowsJson = rowsJson.slice(0, -3) + 'a' + rowsJson.slice(-3);
  await assert.rejects(client.peekResource('connection', 'resource',
    {fields: ['value'], maxBytes: maximum}), {code: 'InvalidHostResourcePeek'});
});

test('review wire cap cancels an oversized stream despite a short length header',
  async t => {
    let cancelled = 0;
    mock.method(globalThis, 'fetch', async (url: URL) => {
      if (url.pathname.endsWith('/connect')) return Response.json(profile);
      return new Response(new ReadableStream({
        start(controller) { controller.enqueue(new Uint8Array(4096)); },
        cancel() { cancelled++; },
      }), {headers: {'content-length': '1'}});
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    await assert.rejects(client.reviewCheckpoint(`sha256:${'c'.repeat(64)}`,
      {maxBytes: 1}), error => error instanceof ClientError && error.code === 'ReviewReadUnknown' &&
        error.cause instanceof Error && error.cause.message === 'HostControlResponseLimit');
    assert.equal(cancelled, 1);
  });

test('control responses admit an exact wire limit and reject a larger declared length before reading',
  async t => {
    const limit = 1024 * 1024;
    const json = new TextEncoder().encode(JSON.stringify(profile));
    let declared = limit;
    let reads = 0;
    let cancellations = 0;
    mock.method(globalThis, 'fetch', async () => {
      const chunks = [json, new Uint8Array(limit - json.length).fill(32)];
      return new Response(new ReadableStream({
        pull(controller) {
          const chunk = chunks.shift();
          if (chunk === undefined) controller.close();
          else {
            reads++;
            controller.enqueue(chunk);
          }
        },
        cancel() { cancellations++; },
      }, {highWaterMark: 0}), {headers: {'content-length': String(declared)}});
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    await client.close();
    assert.equal(reads, 2);
    assert.equal(cancellations, 0);
    declared++;
    await assert.rejects(connect(options), {code: 'InvalidHostProfile'});
    assert.equal(reads, 2);
    assert.equal(cancellations, 1);
  });

test('control responses are bounded and uncertain submit keeps its ID',
  async t => {
    const cancelled: boolean[] = [];
    let reply = oversizedControl(cancelled);
    const requests: (string | undefined)[] = [];
    mock.method(globalThis, 'fetch', async (url: URL) => {
      requests.push(url.pathname.split('/').at(-1));
      return requests.at(-1) === 'connect' && requests.length > 1
        ? Response.json(profile) : reply;
    });
    t.after(() => mock.restoreAll());
    await assert.rejects(connect(options), {code: 'InvalidHostProfile'});
    assert.equal(cancelled.length, 1);
    reply = oversizedControl(cancelled);
    const client = await connect(options);
    await assert.rejects(client.start({version: 'actql/0.1'},
      {submissionRef: originalSubmission('saved-control-id')}), error =>
      error instanceof ClientError && error.code === 'SubmissionUnknown' &&
      error.requestId === 'saved-control-id');
    assert.equal(cancelled.length, 2);
    assert.deepEqual(requests, ['connect', 'connect', 'submit-intent']);
  });

test('HTTP status controls SDK response admission and bounds the public failure code', async t => {
  let status = 299;
  let body: unknown = profile;
  let requests = 0;
  t.mock.method(globalThis, 'fetch', async () => {
    requests++;
    return Response.json(body, {status});
  });
  const client = await connect(options);
  await client.close();

  status = 300;
  body = {code: 'invalid code'};
  await assert.rejects(connect(options), {code: 'HostHTTP300', status});

  status = 403;
  body = {code: 'ClientAuthenticationDenied'};
  await assert.rejects(connect(options), {code: 'ClientAuthenticationDenied', status});
  assert.equal(requests, 3);
});

test('HTTPS submission and read preserve definitive refusal without a durable outcome', async t => {
  const operations: string[] = [];
  let readAttemptId: string | undefined;
  let respond = () => Response.json({code: 'ClientRunStartDenied'}, {status: 403});
  t.mock.method(globalThis, 'fetch', async (url: URL, init?: RequestInit) => {
    const operation = url.pathname.split('/').at(-1)!;
    operations.push(operation);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') readAttemptId = JSON.parse(String(init?.body)).attemptId;
    return respond();
  });
  const client = await connect(options);
  for (const named of [false, true]) {
    for (const [status, body, expected] of [
      [403, '{"code":"ClientRunStartDenied"}', 'ClientRunStartDenied'],
      [403, '{"code":"ClientConnectionDenied"}', 'SubmissionUnknown'],
      [503, '{"code":"ClientRunStartDenied"}', 'SubmissionUnknown'],
      [403, '{"code":"ClientRunStartDenied"', 'SubmissionUnknown'],
    ] as const) {
      respond = () => new Response(body, {status});
      const before = operations.length;
      await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql',
        ...(named ? {requestId: 'named-refusal'} : {submissionRef: originalSubmission('original-refusal')})}),
      error => {
        assert(error instanceof ClientError);
        assert.equal(error.code, expected);
        assert.equal(getSubmissionOutcome(error), undefined);
        return true;
      });
      assert.deepEqual(operations.slice(before), [named ? 'submit-named-intent' : 'submit-intent']);
    }
  }
  const execution = await client.attach(ref);
  for (const [code, expected] of [
    ['ResultAccessDenied', 'ResultAccessDenied'],
    ['ClientAuthenticationDenied', 'ClientAuthenticationDenied'],
    ['ClientConnectionDenied', 'ClientConnectionDenied'],
  ]) {
    respond = () => Response.json({code}, {status: 403});
    const before = operations.length;
    await assert.rejects(execution.result('answer').all(), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, expected);
      assert.ok(readAttemptId);
      assert.equal(error.attemptId, readAttemptId);
      assert.equal(error.rowsYielded, 0);
      return true;
    });
    assert.deepEqual(operations.slice(before), ['read']);
  }
  await client.close();
});

test('bounded control reads cover attach, status and error responses',
  async t => {
    const cancelled: boolean[] = [];
    let operationReply = Response.json(admission);
    mock.method(globalThis, 'fetch', async (url: URL) => {
      const operation = url.pathname.split('/').at(-1);
      return operation === 'connect' ? Response.json(profile) : operationReply;
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    operationReply = oversizedControl(cancelled);
    await assert.rejects(client.attach(ref), {code: 'InvalidHostAdmission'});
    operationReply = Response.json(admission);
    const execution = await client.attach(ref);
    operationReply = oversizedControl(cancelled);
    await assert.rejects(execution.status(), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, 'InvalidHostResponse');
      assert.equal(explainRunObservationFailure(error)?.problem, 'malformed_response');
      assert.deepEqual(explainRunObservationFailure(error)?.next, {operation: 'status', ref});
      return true;
    });
    operationReply = new Response(oversizedControl(cancelled).body,
      {status: 503});
    await assert.rejects(client.start({version: 'actql/0.1'},
      {submissionRef: originalSubmission('saved-error-id')}), error =>
      error instanceof ClientError && error.code === 'SubmissionUnknown' &&
      error.requestId === 'saved-error-id');
    assert.equal(cancelled.length, 3);
  });

test('document submit, attach and reads use one reference without replay', async t => {
  const requests: RecordedRequest[] = [];
  mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
    const operation = url.pathname.split('/').at(-1);
    requests.push({operation, body: JSON.parse(init.body), headers: init.headers});
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'submit-intent') return Response.json(readySubmissionAttempt(JSON.parse(init.body), admission));
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'status') return Response.json(state);
    if (operation === 'read') {
      return new Response('{"n":1}\n{"n":2}\n\x1e',
        {headers: {'content-type': 'application/x-ndjson'}});
    }
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  assert.equal(client.profile.durability, 'durable');
  const execution = await client.startSource('{"version":"actql/0.1"}',
    {format: 'json', submissionRef: originalSubmission('request-a'), attemptId: 'document-invocation'});
  assert.deepEqual(execution.ref, ref);
  assert.deepEqual(await execution.status(), state);
  const result = execution.result('answer');
  const reader = result.rows();
  assert.equal(reader.state(), 'not_started');
  assert.deepEqual(await Array.fromAsync(reader), [{n: 1}, {n: 2}]);
  assert.equal(reader.state(), 'complete');
  assert.deepEqual(await result.all(), [{n: 1}, {n: 2}]);
  const restored = await client.attach(ref);
  assert.deepEqual(await restored.status(), state);
  const reads = requests.filter(value => value.operation === 'read');
  assert.equal(requests.filter(value => value.operation === 'submit-intent').length, 1);
  assert.equal(reads.length, 2);
  assert.notEqual(reads[0].body.attemptId, reads[1].body.attemptId);
  assert.equal(reads[0].headers!.authorization, 'Bearer scoped-token');
  assert.deepEqual(requests.find(value => value.operation === 'submit-intent')!.body,
    {connection: {mode: 'remote', owner: 'remote', consentRefs: [],
      runners: []}, submissionRef: originalSubmission('request-a'),
    attemptRef: {operation:'submit', attemptId:'document-invocation'},
    intentCid: 'sha256:a864f0d32df74b3483b14834268c1d961c44696307ddc5538fb4e5458ffa81b0', kind: 'aql',
    input: {text: '{"version":"actql/0.1"}', format: 'json'},
    parameters: null});
});

test('query declarations travel with source without entering the SDK',
  async t => {
    const requests: RecordedRequest[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      requests.push({operation, body: JSON.parse(init.body)});
      return Response.json(operation === 'connect' ? profile : readySubmissionAttempt(JSON.parse(init.body), admission));
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    await client.startSource('SELECT id FROM records WHERE id = @p', {
      format: 'sql', parameterDeclarations: {p: {type: 'number'}},
      parameters: {p: 1}, submissionRef: originalSubmission('saved-query-id'),
      attemptId: 'declared-query-invocation',
    });
    assert.deepEqual(requests[1].body, {
      connection: {mode: 'remote', owner: 'remote', consentRefs: [],
        runners: []}, submissionRef: originalSubmission('saved-query-id'),
      attemptRef: {operation:'submit', attemptId:'declared-query-invocation'},
      intentCid: 'sha256:39a8b8f7c3f9718e05109363c87ffb67d79a9b96a206fdd178a1a8a85e7b8252', kind: 'aql',
      input: {text: 'SELECT id FROM records WHERE id = @p', format: 'sql',
        parameterDeclarations: {p: {type: 'number'}}},
      parameters: {p: 1},
    });
    await assert.rejects(client.startSource('{}', {format: 'json',
      parameterDeclarations: {p: {type: 'number'}}}),
    {code: 'InvalidAqlDocument'});
    assert.equal(requests.length, 2);
  });

test('a durable query input rejection stays bound to its original HTTP submission', async t => {
  const operations: (string | undefined)[] = [];
  mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
    const operation = url.pathname.split('/').at(-1);
    operations.push(operation);
    const body = JSON.parse(init.body);
    return operation === 'connect' ? Response.json(profile) :
      Response.json(submissionAttempt(body, {kind: 'not_accepted', submissionRef: body.submissionRef,
        intentCid: body.intentCid, problem: {code: 'ClientProgramInvalidInput',
          classification: 'invalid_input'}}));
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  await assert.rejects(client.startSource('SELECT @missing FROM records', {
    format: 'sql', submissionRef: originalSubmission('saved-invalid-query'),
  }), error => {
    assert(error instanceof ClientError);
    assert.equal(error.code, 'SubmissionNotAccepted');
    const outcome = getSubmissionOutcome(error);
    assert(outcome?.kind === 'not_accepted');
    assert.deepEqual(outcome.problem,
      {code: 'ClientProgramInvalidInput', classification: 'invalid_input'});
    assert.deepEqual(getSubmissionInput(error)!.submissionRef,
      originalSubmission('saved-invalid-query'));
    return true;
  });
  assert.deepEqual(operations, ['connect', 'submit-intent']);
});

test('status and wait reject malformed Host state replies', async t => {
  let reply: unknown = state;
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'status' || operation === 'wait') {
      return Response.json(reply);
    }
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const execution = await (await connect(options)).attach(ref);
  assert.deepEqual(await execution.status(), state);
  assert.deepEqual(await execution.wait(), state);
  reply = {...state, status: 'not_an_engine_state'};
  await assert.rejects(execution.status(), {code: 'InvalidHostRunState'});
  await assert.rejects(execution.wait(), {code: 'InvalidHostRunState'});
});

test('Run reconciliation validates state without submitting computation', async t => {
  const requests: (string | undefined)[] = [];
  let reply: Record<string, unknown> = {...state, status: 'needs_reconciliation',
    next_action: {kind: 'reconcile_run', reason: 'execution_unknown'}};
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    requests.push(operation);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'reconcile') return Response.json(reply);
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const execution = await (await connect(options)).attach(ref);
  assert.deepEqual(await execution.reconcile(), reply);
  reply = {...reply, next_action: {kind: 'reconcile_run'}};
  await assert.rejects(execution.reconcile(), {code: 'InvalidHostRunState'});
  reply = {...state, status: 'needs_reconciliation',
    next_action: {kind: 'reconcile', effects: ['write']}};
  assert.deepEqual(await execution.reconcile(), reply);
  assert.deepEqual(requests, ['connect', 'attach', 'reconcile',
    'reconcile', 'reconcile']);
});

test('unknown submit carries one fixed request ID and lookup never submits', async t => {
  const requests: RecordedRequest[] = [];
  mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
    const operation = url.pathname.split('/').at(-1);
    requests.push({operation, body: JSON.parse(init.body)});
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'submit-intent') throw new Error('ACK lost');
    if (operation === 'lookup-submission') {
      return Response.json({kind: 'unresolvable', submissionRef: JSON.parse(init.body).submissionRef,
        problem: {code: 'submission_history_unresolvable'}});
    }
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  let submissionRef: SubmissionReference | undefined;
  await assert.rejects(client.start({version: 'actql/0.1'}), error => {
    assert(error instanceof ClientError);
    assert.equal(error.code, 'SubmissionUnknown');
    assert.ok(error.requestId);
    assert.equal(error.lookupContext!.scopeRef, 'scope-a');
    submissionRef = getSubmissionInput(error)!.submissionRef;
    return true;
  });
  assert.deepEqual(requests[1].body.submissionRef, submissionRef);
  assert.deepEqual(await client.lookupSubmission(submissionRef!),
    {kind: 'unresolvable', submissionRef, problem: {code: 'submission_history_unresolvable'}});
  assert.deepEqual(requests.map(value => value.operation),
    ['connect', 'submit-intent', 'lookup-submission']);
});

test('read limits reject complete collection without cancelling the Run', async t => {
  const requests: (string | undefined)[] = [];
  mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
    const operation = url.pathname.split('/').at(-1);
    requests.push(operation);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response('{"n":1}\n{"n":2}\n\x1e');
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  const result = (await client.attach(ref)).result('answer');
  await assert.rejects(result.all({maxRows: 1}), error =>
    error instanceof ClientError && error.code === 'ResultRetainedLimit' && !!error.attemptId);
  assert.deepEqual(requests, ['connect', 'attach', 'read']);
});

test('stopping a row reader releases only its delivery stream', async t => {
  const requests: (string | undefined)[] = [];
  const cancelled: boolean[] = [];
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    requests.push(operation);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response(new ReadableStream({
      start(controller) { controller.enqueue(
        new TextEncoder().encode('{"n":1}\n')); },
      cancel() { cancelled.push(true); },
    }));
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  const reader = result.rows();
  for await (const row of reader) {
    assert.deepEqual(row, {n: 1});
    break;
  }
  assert.equal(reader.state(), 'prefix');
  assert.deepEqual(cancelled, [true]);
  assert.deepEqual(requests, ['connect', 'attach', 'read']);
});

test('a wire-limit failure releases the unfinished delivery stream', async t => {
  const cancelled: boolean[] = [];
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response(new ReadableStream({
      start(controller) { controller.enqueue(
        new Uint8Array(32).fill(120)); },
      cancel() { cancelled.push(true); },
    }));
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  const reader = result.rows({maxWireBytes: 16});
  await assert.rejects(Array.fromAsync(reader), error =>
    error instanceof ClientError && error.code === 'ResultWireLimit' &&
    error.attemptId === reader.attemptId);
  assert.equal(reader.state(), 'prefix');
  assert.deepEqual(cancelled, [true]);
});

test('a failed stream cancellation does not erase the read failure', async t => {
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response(new ReadableStream({
      start(controller) { controller.enqueue(
        new Uint8Array(32).fill(120)); },
      cancel() { throw new Error('physical cleanup failed'); },
    }));
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  const reader = result.rows({maxWireBytes: 16});
  await assert.rejects(Array.fromAsync(reader), error =>
    error instanceof ClientError && error.code === 'ResultWireLimit' &&
    error.attemptId === reader.attemptId &&
    error.cleanupError instanceof Error && error.cleanupError.message === 'physical cleanup failed');
});

test('row wire and retained-value limits are independent', async t => {
  const requests: (string | undefined)[] = [];
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    requests.push(operation);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response('{"n":1}\n\x1e');
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  await assert.rejects(result.all({maxRowWireBytes: 6}), error =>
    error instanceof ClientError && error.code === 'ResultRowWireLimit' && !!error.attemptId);
  await assert.rejects(result.all({maxRowRetainedValueBytes: 7}), error =>
    error instanceof ClientError && error.code === 'ResultRowRetainedLimit' && !!error.attemptId);
  assert.deepEqual(await result.all({maxRowWireBytes: 7,
    maxRowRetainedValueBytes: 1024}), [{n: 1}]);
  assert.deepEqual(requests, ['connect', 'attach', 'read', 'read', 'read']);
});

test('hybrid options are snapshotted and durable requests cannot downgrade', async t => {
  let sent;
  mock.method(globalThis, 'fetch', async (_url: URL, init: RequestFixture) => {
    sent = JSON.parse(init.body);
    return Response.json({...profile, mode: 'hybrid', owner: 'cloud',
      durability: 'volatile'});
  });
  t.after(() => mock.restoreAll());
  const selected = {mode: 'hybrid' as const, owner: 'cloud' as const,
    endpoint: 'https://host.example/', token: 'token',
    movementPolicyRef: 'policy-a', runners: ['runner-a'],
    consentRefs: ['grant-a'], durability: 'durable' as const};
  await assert.rejects(connect(selected), {code: 'InvalidHostProfile'});
  selected.runners.push('runner-b');
  assert.deepEqual(sent!.connection.runners, ['runner-a']);
  assert.deepEqual(sent!.connection.consentRefs, ['grant-a']);
});

test('local-owned Hybrid identifies Cloud assistance without changing owner',
  async t => {
    const requests: RecordedRequest[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      requests.push({operation: url.pathname.split('/').at(-1),
        body: JSON.parse(init.body)});
      return Response.json({...profile, mode: 'hybrid', owner: 'local'});
    });
    t.after(() => mock.restoreAll());
    const selected = {mode: 'hybrid' as const, owner: 'local' as const,
      endpoint: 'https://local-host.example/', token: 'local-token',
      movementPolicyRef: 'movement-a',
      cloudConnectionRef: 'registered-cloud-a',
      consentRefs: ['grant-a']};
    const client = await connect(selected);
    assert.equal(client.profile.owner, 'local');
    assert.deepEqual(requests[0].body.connection, {
      mode: 'hybrid', owner: 'local', consentRefs: ['grant-a'],
      runners: [], movementPolicyRef: 'movement-a',
      cloudConnectionRef: 'registered-cloud-a',
    });
    await assert.rejects(connect({...selected,
      cloudConnectionRef: undefined} as unknown as ConnectionOptions), {code: 'InvalidHybridConnection'});
    await assert.rejects(connect({...selected, mode: 'remote',
      owner: undefined} as unknown as ConnectionOptions), {code: 'InvalidHybridConnection'});
    await assert.rejects(connect({...selected, owner: 'cloud'} as unknown as ConnectionOptions),
      {code: 'InvalidHybridConnection'});
  });

test('one query and Result path serves each connected ownership profile',
  async t => {
    const requests: RecordedRequest[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      const body = JSON.parse(init.body);
      requests.push({operation, body});
      if (operation === 'connect') return Response.json({...profile,
        mode: body.connection.mode, owner: body.connection.owner});
      if (operation === 'submit-intent') return Response.json(readySubmissionAttempt(body, admission));
      if (operation === 'read') return new Response('{"id":1}\n\x1e');
      throw new Error(`unexpected ${operation}`);
    });
    t.after(() => mock.restoreAll());
    const connected: ConnectionOptions[] = [
      options,
      {mode: 'local', owner: 'local',
        endpoint: 'https://local.example/', token: 'token'},
      {mode: 'hybrid', owner: 'cloud',
        endpoint: 'https://cloud.example/', token: 'token',
        runners: ['runner-a'], movementPolicyRef: 'movement-a'},
      {mode: 'hybrid', owner: 'local',
        endpoint: 'https://local.example/', token: 'token',
        cloudConnectionRef: 'registered-cloud-a',
        movementPolicyRef: 'movement-a'},
    ];
    const query = async (connection: ConnectionOptions) => {
      const client = await connect(connection);
      const execution = await client.startSource('{"version":"actql/0.1"}',
        {format: 'json'});
      const values = await execution.result('answer').all();
      client.close();
      return values;
    };
    for (const connection of connected) {
      assert.deepEqual(await query(connection), [{id: 1}]);
    }
    assert.equal(requests.filter(item => item.operation === 'submit-intent').length,
      connected.length);
    assert.equal(requests.filter(item => item.operation === 'read').length,
      connected.length);
  });

test('invalid refs and unsafe endpoints are rejected before transport', async t => {
  for (const endpoint of ['http://host.example/',
    'https://user:secret@host.example/',
    'https://host.example/?token=secret']) {
    await assert.rejects(connect({...options, endpoint}), ClientError);
  }
  mock.method(globalThis, 'fetch', async () => Response.json(profile));
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  await assert.rejects(client.attach({...ref, authorityScopeCid: 'bad'}),
    {code: 'InvalidRunReference'});
});

test('attach rejects each foreign Run reference before status or read',
  async t => {
    let returned = ref;
    const operations: (string | undefined)[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      operations.push(operation);
      if (operation === 'connect') return Response.json(profile);
      if (operation === 'attach') return Response.json({
        ...admission, ref: returned});
      throw new Error(`unexpected ${operation}`);
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    for (const field of ['namespaceId', 'authorityScopeCid',
      'runDefinitionCid']) {
      returned = {...ref, [field]: field === 'namespaceId' ? 'namespace-b' :
        `sha256:${'c'.repeat(64)}`};
      await assert.rejects(client.attach(ref),
        {code: 'ForeignHostAdmission'});
    }
    returned = ref;
    assert.deepEqual((await client.attach(ref)).ref, ref);
    assert.deepEqual(operations,
      ['connect', 'attach', 'attach', 'attach', 'attach']);
  });

test('attach snapshots the requested reference before async credentials',
  async t => {
    let releaseCredential: ((token: string) => void) | undefined;
    let credentialCalls = 0;
    let sent;
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      if (operation === 'connect') return Response.json(profile);
      if (operation === 'attach') {
        sent = JSON.parse(init.body).ref;
        return Response.json(admission);
      }
      throw new Error(`unexpected ${operation}`);
    });
    t.after(() => mock.restoreAll());
    const client = await connect({...options, token: () => {
      credentialCalls++;
      return credentialCalls === 1 ? 'scoped-token' :
        new Promise<string>(resolve => { releaseCredential = resolve; });
    }});
    const mutable = {...ref};
    const attached = client.attach(mutable);
    mutable.runDefinitionCid = `sha256:${'c'.repeat(64)}`;
    releaseCredential!('scoped-token');
    assert.deepEqual((await attached).ref, ref);
    assert.deepEqual(sent, ref);
  });

test('a complete row prefix without the end marker remains incomplete', async t => {
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response('{"n":1}\n');
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  const reader = result.rows();
  const seen: unknown[] = [];
  await assert.rejects(async () => {
    for await (const row of reader) seen.push(row);
  }, error => error instanceof ClientError && error.code === 'IncompleteResultStream' &&
    error.attemptId === reader.attemptId);
  assert.deepEqual(seen, [{n: 1}]);
  assert.equal(reader.state(), 'prefix');
});

test('a blank JSONL record fails after the delivered prefix', async t => {
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response('{"n":1}\n\n\x1e');
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  const reader = result.rows();
  const seen: unknown[] = [];
  await assert.rejects(async () => {
    for await (const row of reader) seen.push(row);
  }, error => error instanceof ClientError && error.code === 'InvalidResultStream' &&
    error.attemptId === reader.attemptId);
  assert.deepEqual(seen, [{n: 1}]);
  assert.equal(reader.state(), 'prefix');
});

test('one transport chunk can contain many bounded rows', async t => {
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    if (operation === 'attach') return Response.json(admission);
    if (operation === 'read') return new Response(
      `${Array.from({length: 40}, (_, n) => JSON.stringify({n}))
        .join('\n')}\n\x1e`);
    throw new Error(`unexpected ${operation}`);
  });
  t.after(() => mock.restoreAll());
  const result = (await (await connect(options)).attach(ref)).result('answer');
  const reader = result.rows({maxRowWireBytes: 8});
  assert.deepEqual(await Array.fromAsync(reader),
    Array.from({length: 40}, (_, n) => ({n})));
  assert.equal(reader.state(), 'complete');
});

test('malformed acceptance is unknown and preserves the original ID', async t => {
  mock.method(globalThis, 'fetch', async (url: URL) =>
    url.pathname.endsWith('/connect')
      ? Response.json(profile) : Response.json({bad: true}));
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  assert.equal(client.requestedDurability, null);
  await assert.rejects(client.start({version: 'actql/0.1'},
    {submissionRef: originalSubmission('saved-id')}), error =>
    error instanceof ClientError && error.code === 'SubmissionUnknown' && error.requestId === 'saved-id');
});

test('an unserializable Program is rejected before submit', async t => {
  const requests: (string | undefined)[] = [];
  mock.method(globalThis, 'fetch', async (url: URL) => {
    requests.push(url.pathname.split('/').at(-1));
    return Response.json(profile);
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  await assert.rejects(client.start({value: 1n}),
    {code: 'InvalidClientPayload'});
  assert.deepEqual(requests, ['connect']);
});

test('submit fixes Program and parameters before asynchronous token lookup',
  async t => {
    let releaseToken: ((token: string) => void) | undefined;
    const delayedToken = new Promise<string>(resolve => { releaseToken = resolve; });
    let tokenCalls = 0;
    const requests: RecordedRequest[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      requests.push({operation, body: JSON.parse(init.body)});
      return Response.json(operation === 'connect' ? profile : readySubmissionAttempt(JSON.parse(init.body), admission));
    });
    t.after(() => mock.restoreAll());
    const client = await connect({...options,
      token: () => ++tokenCalls === 1 ? 'token' : delayedToken});
    const program = {version: 'actql/0.1', marker: 'original'};
    const parameters = {value: 'original'};
    const submitted = client.start(program, {
      submissionRef: originalSubmission('saved-id'), parameters,
      attemptId: 'captured-before-token',
    });
    program.marker = 'changed';
    parameters.value = 'changed';
    releaseToken!('token');
    const execution = await submitted;
    assert.deepEqual(requests[1].body, {
      connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []},
      submissionRef: originalSubmission('saved-id'),
      attemptRef: {operation:'submit', attemptId:'captured-before-token'},
      intentCid: 'sha256:7f1eb8be5dc842465208f4b5cf5833d4d4662c6c0380bd0aee726b43b07ec957', kind: 'program',
      input: {version: 'actql/0.1', marker: 'original'},
      parameters: {value: 'original'},
    });
    const snapshot = getSubmissionInput(execution);
    assert(snapshot);
    assert.deepEqual(snapshot!.input, {version: 'actql/0.1', marker: 'original'});
    assert.deepEqual(snapshot!.parameters, {value: 'original'});
    assert.equal(Object.isFrozen(snapshot!.input), true);
    assert.equal(Object.isFrozen(snapshot!.parameters), true);
    assert.equal(snapshot!.lookupContext.endpoint, 'https://host.example/');
    assert.equal(snapshot!.lookupContext.scopeRef, 'scope-a');
    assert.equal('token' in snapshot, false);
  });

test('overlapping unknown submits keep their own exact text and declarations', async t => {
  const waiting = new Map();
  let allSent: (() => void) | undefined;
  const sent = new Promise<void>(resolve => {allSent = resolve;});
  mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
    if (url.pathname.endsWith('/connect')) return Response.json(profile);
    const body = JSON.parse(init.body);
    return new Promise(resolve => {
      waiting.set(body.submissionRef.nonce, resolve);
      if (waiting.size === 2) allSent!();
    });
  });
  t.after(() => mock.restoreAll());
  const client = await connect(options);
  const text = 'SELECT "e\u0301"\r\nFROM @x';
  const declarations = {p: {type: 'String'}};
  const parameters = {p: 'original'};
  const first = client.startSource(text, {format: 'sql', submissionRef: originalSubmission('first'),
    parameterDeclarations: declarations, parameters}).catch(error => error);
  const second = client.start({version: 'actql/0.1', marker: 'second'},
    {submissionRef: originalSubmission('second'), parameters: {p: 'second'}}).catch(error => error);
  declarations.p.type = 'Int';
  parameters.p = 'edited';
  await sent;
  waiting.get('second')(Response.json({bad: true}));
  const secondError = await second;
  waiting.get('first')(Response.json({bad: true}));
  const firstError = await first;
  assert.equal(firstError.code, 'SubmissionUnknown');
  assert.equal(secondError.code, 'SubmissionUnknown');
  assert.deepEqual(getSubmissionInput(firstError)!.input,
    {text, format: 'sql', parameterDeclarations: {p: {type: 'String'}}},
    '[check-mutation:submission-input]');
  assert.deepEqual(getSubmissionInput(firstError)!.parameters, {p: 'original'});
  assert.deepEqual(getSubmissionInput(secondError)!.input,
    {version: 'actql/0.1', marker: 'second'});
  assert.equal(getSubmissionInput(firstError)!.requestId, 'first');
  const firstExplanation = explainSubmission(firstError);
  assert.deepEqual(firstExplanation, {
    observation: 'acceptance_unknown',
    summary: 'Submission acceptance is unknown. Work may already have started.',
    next: {operation: 'lookupSubmission', submissionRef: originalSubmission('first'),
      lookupContext: {endpoint: 'https://host.example/', scopeRef: 'scope-a'}},
  });
  const secondExplanation = explainSubmission(secondError);
  assert(secondExplanation?.next?.operation === 'lookupSubmission' && 'submissionRef' in secondExplanation.next);
  assert.deepEqual(secondExplanation.next.submissionRef, originalSubmission('second'));
  firstError.code = 'Accepted';
  firstError.requestId = 'second';
  firstError.message = 'Execution succeeded';
  assert.equal(explainSubmission(firstError), firstExplanation);
  assert.equal(Object.isFrozen(firstExplanation.next.lookupContext), true);
  assert.equal(explainSubmission({...firstError}), undefined);
  assert.equal(explainSubmission(JSON.parse(JSON.stringify(firstError))), undefined);
  assert.equal(getSubmissionInput(secondError)!.requestId, 'second');
  const original = getSubmissionInput(firstError)!.input;
  assert(original && typeof original === 'object' && 'parameterDeclarations' in original);
  const retainedDeclarations = original.parameterDeclarations;
  assert(retainedDeclarations && typeof retainedDeclarations === 'object' && 'p' in retainedDeclarations);
  assert.equal(Object.isFrozen(retainedDeclarations.p), true);
  assert.equal(getSubmissionInput({...firstError}), undefined);
  assert.equal(getSubmissionInput(JSON.parse(JSON.stringify(firstError))), undefined);
});

test('local credential failure retains an unsent original without marking the foreign error as an Owner fact', async t => {
  const foreign = new Error('CredentialUnavailable');
  const operations: (string | undefined)[] = [];
  mock.method(globalThis, 'fetch', async (url: URL) => {
    operations.push(url.pathname.split('/').at(-1));
    return Response.json(profile);
  });
  t.after(() => mock.restoreAll());
  let calls = 0;
  const client = await connect({...options, token: () => {
    if (++calls === 1) return 'token';
    throw foreign;
  }});
  for (const marker of ['first', 'second']) {
    await assert.rejects(client.start({marker}), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, 'SubmissionNotSent');
      assert.deepEqual(getSubmissionInput(error)!.input, {marker});
      assert.equal(getSubmissionOutcome(error), undefined);
      const view = explainSubmission(error);
      assert(view);
      assert.equal(view.observation, 'not_sent');
      assert.deepEqual(view.next, {operation: 'lookupSubmission',
        submissionRef: getSubmissionInput(error)!.submissionRef,
        lookupContext: getSubmissionInput(error)!.lookupContext});
      assert.equal(explainSubmission({...error}), undefined);
      assert.match(view.summary, /not an Owner-issued rejection/);
      return true;
    });
    assert.equal(getSubmissionInput(foreign), undefined);
    assert.equal(explainSubmission(foreign), undefined);
  }
  await assert.rejects(client.start({value: 1n}), error => {
    assert(error instanceof ClientError);
    assert.equal(error.code, 'InvalidClientPayload');
    assert.equal(getSubmissionInput(error), undefined);
    assert.equal(explainSubmission(error), undefined);
    return true;
  });
  for (const value of [undefined, null, 1, 'error', {}, new ClientError('SubmissionUnknown')]) {
    assert.equal(getSubmissionInput(value), undefined);
    assert.equal(explainSubmission(value), undefined);
  }
  assert.deepEqual(operations, ['connect']);
});

test('request lookup distinguishes retained Run, absence and malformed Host reply',
  async t => {
    let reply: unknown = {kind: 'found', requestId: 'saved-id', ref,
      durability: 'durable',
      lookupExpiresAt: '2026-09-24T00:00:00.000Z'};
    const requests: RecordedRequest[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      requests.push({operation, body: JSON.parse(init.body)});
      return Response.json(operation === 'connect' ? profile : reply);
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    assert.deepEqual(await client.lookupRequest('saved-id'), reply);
    reply = {kind: 'not_found'};
    assert.deepEqual(await client.lookupRequest('missing'), reply);
    reply = {kind: 'found', requestId: 'other-id', ref,
      durability: 'durable',
      lookupExpiresAt: '2026-09-24T00:00:00.000Z'};
    await assert.rejects(client.lookupRequest('saved-id'),
      {code: 'InvalidHostRequestLookup'});
    reply = {kind: 'found', ref: {...ref, runDefinitionCid: 'bad'},
      durability: 'durable', lookupExpiresAt: 'tomorrow'};
    await assert.rejects(client.lookupRequest('saved-id'),
      {code: 'InvalidHostRequestLookup'});
    assert.deepEqual(requests.map(item => item.operation),
      ['connect', 'lookup-request', 'lookup-request',
        'lookup-request', 'lookup-request']);
  });

test('delivery attempt lookup binds the existing Host evidence to the request',
  async t => {
    const found = JSON.parse(readFileSync(new URL(
      '../client-wire/fixtures/delivery-attempt.found.json', import.meta.url),
    'utf8'));
    let reply = found;
    const requests: RecordedRequest[] = [];
    mock.method(globalThis, 'fetch', async (url: URL, init: RequestFixture) => {
      const operation = url.pathname.split('/').at(-1);
      requests.push({operation, body: JSON.parse(init.body)});
      if (operation === 'connect') return Response.json(profile);
      if (operation === 'attach') return Response.json(admission);
      return Response.json(reply);
    });
    t.after(() => mock.restoreAll());
    const client = await connect(options);
    const result = (await client.attach(ref)).result('answer');
    assert.deepEqual(await result.deliveryAttempt('read-a'), reply);
    reply = {kind: 'not_found'};
    assert.deepEqual(await result.deliveryAttempt('read-b'), reply);
    for (const update of [
      answer => { answer.attempt.attempt_id = 'OTHER'; },
      answer => { answer.attempt.run_definition_cid =
        `sha256:${'9'.repeat(64)}`; },
      answer => { answer.attempt.result_name = 'foreign'; },
      answer => { Object.assign(answer, {hostReleaseReceipt: {}}); },
      answer => { answer.record.state = 'failed'; },
      answer => { answer.hostReleaseReceipt.serialization_contract_cid =
        `sha256:${'9'.repeat(64)}`; },
    ] satisfies ((answer: typeof found) => void)[]) {
      const changed = structuredClone(found);
      update(changed);
      reply = changed;
      await assert.rejects(result.deliveryAttempt('read-a'),
        {code: 'InvalidHostAttemptLookup'});
    }
    assert.deepEqual(requests.slice(2).map(item => item.body.attemptId),
      ['read-a', 'read-b', ...Array(6).fill('read-a')]);
    assert(requests.slice(2).every(item =>
      item.body.resultName === 'answer'));
    assert(requests.every(item => item.operation !== 'read'));
  });


test('cancel validates the response and exact requested Run', async t => {
  const cancellation = {cancelId: 'original-cancel', expectedRevision: 4, attemptId: 'original-invocation'};
  const cancelRef = {...ref, cancelId: cancellation.cancelId, expectedRevision: cancellation.expectedRevision};
  const accepted = {kind: 'accepted', attemptRef: {operation: 'cancel', attemptId: 'original-invocation'},
    cancellation: {ref, cancelRef, kind: 'accepted', revision: 5}};
  let reply: unknown = accepted;
  t.mock.method(globalThis, 'fetch', async (url: URL) => Response.json(
    String(url).endsWith('/connect') ? profile :
      String(url).endsWith('/attach') ? admission : reply));
  const client = await connect(options);
  t.after(() => client.close());
  const execution = await client.attach(ref);
  assert.deepEqual(await execution.cancel(cancellation), reply);
  for (const invalid of [{}, {...accepted, kind: 'stopped'},
    {...accepted, cancellation: {...accepted.cancellation, revision: -1}},
    ...['namespaceId', 'authorityScopeCid', 'runDefinitionCid'].map(key =>
      ({...accepted, cancellation: {...accepted.cancellation,
        ref: {...ref, [key]: key === 'namespaceId' ? 'foreign' :
          `sha256:${'c'.repeat(64)}`}}}))]) {
    reply = invalid;
    await assert.rejects(execution.cancel(cancellation), error =>
      error instanceof ClientError && error.code === 'CancellationUnknown' && error.cause instanceof ClientError && error.cause.code === 'InvalidHostCancellation');
  }
});


for (const [count, stop] of [[1, 'abort'], [2, 'abort'],
  [1, 'return'], [2, 'return']] as const) {
  test(`${stop} stops real HTTP delivery after the first of ${count} rows`,
    async t => {
      const requests: (string | undefined)[] = [];
      const server = createServer(async (request, response) => {
        for await (const _ of request) { /* Consume the request body. */ }
        assert(request.url);
        const operation = request.url.split('/').at(-1);
        requests.push(operation);
        const localProfile = {...profile, mode: 'local', owner: 'local'};
        response.writeHead(200, {'content-type': operation === 'read'
          ? 'application/x-ndjson' : 'application/json'});
        response.end(operation === 'connect' ? JSON.stringify(localProfile)
          : operation === 'attach' ? JSON.stringify(admission)
            : Array.from({length: count}, (_, n) =>
              JSON.stringify({n: n + 1}) + '\n').join('') + '\x1e');
      });
      await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
      t.after(async () => {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      });
      const address = server.address();
      assert(address && typeof address === 'object');
      const client = await connect({mode: 'local', owner: 'local',
        endpoint: `http://127.0.0.1:${address.port}/`,
        token: 'test-token'});
      t.after(() => client.close());
      const result = (await client.attach(ref)).result('answer');
      const controller = new AbortController();
      const reader = result.rows({signal: controller.signal});
      const iterator = reader[Symbol.asyncIterator]();
      assert.deepEqual(await iterator.next(), {done: false, value: {n: 1}});
      if (stop === 'abort') {
        controller.abort();
        await assert.rejects(iterator.next(), error =>
          error instanceof ClientError && error.code === 'ResultReadUnknown' &&
          error.attemptId === reader.attemptId &&
          error.cause instanceof Error && error.cause.name === 'AbortError');
      } else {
        assert.deepEqual(await iterator.return!(),
          {done: true, value: undefined});
      }
      assert.equal(reader.state(), 'prefix');
      assert.deepEqual(requests, ['connect', 'attach', 'read']);
    });
}

for (const text of ['{"n":1}\n\x1e', '{"n":1}\n{"n":2}\n\x1e']) {
  test(`abort prevents buffered Response completion: ${JSON.stringify(text)}`,
    async t => {
      const requests: (string | undefined)[] = [];
      mock.method(globalThis, 'fetch', async (url: URL) => {
        const operation = url.pathname.split('/').at(-1);
        requests.push(operation);
        if (operation === 'connect') return Response.json(profile);
        if (operation === 'attach') return Response.json(admission);
        if (operation === 'read') return new Response(text);
        throw new Error(`unexpected ${operation}`);
      });
      t.after(() => mock.restoreAll());
      const result = (await (await connect(options)).attach(ref)).result('answer');
      const controller = new AbortController();
      const reader = result.rows({signal: controller.signal});
      const iterator = reader[Symbol.asyncIterator]();
      assert.deepEqual(await iterator.next(), {done: false, value: {n: 1}});
      controller.abort();
      await assert.rejects(iterator.next(), error =>
        error instanceof ClientError && error.code === 'ResultReadUnknown' &&
        error.attemptId === reader.attemptId &&
        error.cause instanceof Error && error.cause.name === 'AbortError');
      assert.equal(reader.state(), 'prefix');
      assert.deepEqual(requests, ['connect', 'attach', 'read']);
    });
}

for (const stop of ['return', 'break']) {
  test(`early ${stop} reports a failed Result stream cleanup`, async t => {
    const requests: (string | undefined)[] = [];
    const cleanupError = new Error('physical cleanup failed');
    let cancellations = 0, body;
    mock.method(globalThis, 'fetch', async (url: URL) => {
      const operation = url.pathname.split('/').at(-1);
      requests.push(operation);
      if (operation === 'connect') return Response.json(profile);
      if (operation === 'attach') return Response.json(admission);
      if (operation === 'read') {
        body = new ReadableStream({
          start(controller) {
            controller.enqueue(new TextEncoder().encode('{"n":1}\n'));
          },
          cancel() { cancellations++; throw cleanupError; },
        });
        return new Response(body);
      }
      throw new Error(`unexpected ${operation}`);
    });
    t.after(() => mock.restoreAll());
    const result = (await (await connect(options)).attach(ref)).result('answer');
    const reader = result.rows();
    await assert.rejects(async () => {
      if (stop === 'return') {
        const iterator = reader[Symbol.asyncIterator]();
        assert.deepEqual(await iterator.next(), {done: false, value: {n: 1}});
        await iterator.return!();
      } else {
        for await (const row of reader) {
          assert.deepEqual(row, {n: 1});
          break;
        }
      }
    }, error => error instanceof ClientError && error.code === 'ResultReadCleanupUnknown' &&
      error.attemptId === reader.attemptId && error.cause === cleanupError);
    assert.equal(reader.state(), 'prefix');
    assert.equal(cancellations, 1);
    assert.equal(body!.locked, false);
    assert.deepEqual(requests, ['connect', 'attach', 'read']);
  });
}


test('check retains detached submitted inputs while credentials are pending', async t => {
  let release: (() => void) | undefined;
  const credential = new Promise<void>(resolve => {release = resolve;});
  let waitForCredentials = false;
  let sent;
  mock.method(globalThis, 'fetch', async (url: URL, request: RequestFixture) => {
    if (url.pathname.endsWith('/connect')) return Response.json(profile);
    sent = JSON.parse(request.body);
    return Response.json({version: 'actql-check-outcome/0.1',
      reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'completed', report: {
        context_ref: 'ctx:fixture', scope: {kind: 'bound_input'}, verdict: 'invalid',
        runnable: {verdict: 'no', reasons: [{code: 'supplied_value_type_mismatch'}]},
        inputs: [
          {document_id: 'source', kind: 'text', revision: 'rev:' + '1'.repeat(64), byte_length: 13},
          {document_id: 'parameter_declarations', kind: 'structured', revision: 'rev:' + '2'.repeat(64), byte_length: 23},
          {document_id: 'parameters', kind: 'structured', revision: 'rev:' + '3'.repeat(64), byte_length: 11},
        ],
        reasons: [{code: 'supplied_value_type_mismatch',
          facts: {parameter: 'x', expected_type: 'number', actual_type: 'string'},
          location: {kind: 'structured', document_id: 'parameters',
            revision: 'rev:' + '3'.repeat(64), pointer: '/x'}}],
        requirements: [], coverage: {limits: [], unresolved: []},
      }});
  });
  t.after(() => mock.restoreAll());
  const client = await connect({...options, token: async () => {
    if (waitForCredentials) await credential;
    return 'scoped-token';
  }});
  waitForCredentials = true;
  const parameterDeclarations = {x: {type: 'number'}};
  const parameters = {x: 'bad'};
  const pending = client.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql', parameterDeclarations, parameters});
  parameterDeclarations.x.type = 'string';
  parameters.x = 'new';
  release!();
  const outcome = await pending;
  assert.deepEqual(sent!.input.parameterDeclarations, {x: {type: 'number'}});
  assert.deepEqual(sent!.parameters, {x: 'bad'});
  const input = getCheckInput(outcome, 'parameters');
  assert(input?.kind === 'structured');
  assert.deepEqual(input.value, {x: 'bad'});
  assert.equal(Object.isFrozen(input.value), true);
  assert(outcome.outcome === 'completed');
  const location = outcome.report.reasons[0].location;
  const original = resolveCheckLocation(outcome, location);
  assert(original?.input.kind === 'structured');
  const value = original.input.value;
  assert(value && typeof value === 'object' && 'x' in value);
  assert.equal(value.x, 'bad');
  assert.equal(resolveCheckLocation(outcome, location, {...input, value: parameters}), undefined);
  assert.equal(explainCheckReason({code: 'future_problem'}).kind, 'unknown');
});

// Compile an independent public consumer, including invalid reference/write uses.
test('typed predicate diagnostics remain accessible through the SDK contract', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL(
    '../../node_modules/typescript/bin/tsc', import.meta.url)),
  '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String', fileURLToPath(new URL(
    './predicate-reason.typecheck.mts', import.meta.url))],
  {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});

test('typed submission explanations preserve reference roles and read-only targets', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL(
    '../../node_modules/typescript/bin/tsc', import.meta.url)),
  '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String', fileURLToPath(new URL(
    './submission-explanation.typecheck.mts', import.meta.url))],
  {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});


test('typed cancellation explanations preserve observation-only targets', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL(
    '../../node_modules/typescript/bin/tsc', import.meta.url)),
  '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String', fileURLToPath(new URL(
    './cancellation-explanation.typecheck.mts', import.meta.url))],
  {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});

test('typed read failure explanations preserve observed progress and lookup-only targets', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL(
    '../../node_modules/typescript/bin/tsc', import.meta.url)),
  '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String', fileURLToPath(new URL(
    './read-failure-explanation.typecheck.mts', import.meta.url))],
  {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});

test('typed Requirement frontier consumers cannot change observations or issue writes', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL(
    '../../node_modules/typescript/bin/tsc', import.meta.url)),
  '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String', fileURLToPath(new URL(
    './check-requirement-frontier.typecheck.mts', import.meta.url))],
  {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});

test('typed check outcome explanations preserve report binding and incomplete branches', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL(
    '../../node_modules/typescript/bin/tsc', import.meta.url)),
  '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String', fileURLToPath(new URL(
    './check-outcome-explanation.typecheck.mts', import.meta.url))],
  {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});


test('unused Parameter explanations distinguish a declaration violation from a missing value', () => {
  assert.deepEqual(explainCheckReason({code: 'parameter_unused', facts: {parameter: 'unused'}}),
  {kind: 'known', summary: 'A declared parameter is not used by the complete Program.',
    hint: 'Remove the unused declaration or reference the parameter in the Program, then check again.'});
  assert.notEqual(explainCheckReason({code: 'parameter_unused'}).hint,
    explainCheckReason({code: 'parameter_value_required'}).hint);
});

test('operation scalar presentation explains the existing closed domains without deciding outcomes', () => {
  const cases = [
    ['positive_safe_integer', 'An operation parameter must be a positive safe integer.', 'Supply an integer from 1 through 9007199254740991.'],
    ['nonnegative_safe_integer', 'An operation parameter must be a nonnegative safe integer.', 'Supply an integer from 0 through 9007199254740991; negative zero is not admitted.'],
    ['unit_fraction', 'An operation parameter must be a finite fraction between 0 and 1.', 'Supply a number from 0 through 1, inclusive; negative zero is not admitted.'],
    ['finite_number', 'An operation parameter must be a finite number.', 'Supply a finite number; negative zero is not admitted.'],
    ['duration', 'An operation parameter must be an admitted duration.', 'Supply positive ASCII digits followed by ms, s, m, h or d, without whitespace; the milliseconds must fit a safe integer.'],
    ['positive_milliseconds', 'An operation parameter must be positive safe milliseconds or an admitted duration.', 'Supply a positive safe integer of milliseconds, or a positive duration string with ms, s, m, h or d.'],
    ['signed_milliseconds', 'An operation parameter must be signed safe milliseconds or an admitted duration.', 'Supply integer milliseconds from -9007199254740991 through 9007199254740991 without negative zero, or a positive duration string.'],
    ['timestamp', 'An operation parameter must be an admitted timestamp value.', 'Supply a non-null timestamp value admitted by the timestamp declaration contract.'],
  ];
  for (const [domain, summary, hint] of cases) {
    const reason = Object.freeze({code: 'operation_parameter_invalid', facts: Object.freeze({parameter: 'p', domain})});
    assert.deepEqual(explainCheckReason(reason), {kind: 'known', summary, hint});
    const japanese = explainCheckReason(reason, {locale: 'ja'});
    assert.equal(japanese.kind, 'known');
    assert.equal(typeof japanese.hint, 'string');
    assert.equal(Object.hasOwn(japanese, 'verdict'), false);
    assert.equal(Object.hasOwn(japanese, 'next'), false);
    assert.equal(Object.hasOwn(japanese, 'apply'), false);
    assert.equal(reason.facts.domain, domain);
  }
});

test('expression required types expose safe localized advice without executable edits', () => {
  for (const type of ['number', 'boolean', 'string']) {
    const reason = {code: 'expression_type_mismatch', facts: {expected_type: type}};
    assert.deepEqual(explainCheckReason(reason), {kind: 'known',
      summary: `An expression argument must have ${type} type.`,
      hint: `Use an expression with ${type} type for the rejected argument.`});
    assert.deepEqual(explainCheckReason(reason, {locale: 'ja'}), {kind: 'known',
      summary: `式の引数には${type}型が必要です。`, hint: `拒否された引数には${type}型の式を使用してください。`});
    assert.equal(Object.hasOwn(explainCheckReason(reason), 'edits'), false);
    assert.equal(Object.hasOwn(explainCheckReason(reason), 'next'), false);
  }
});

test('check refuses lossy numeric serialization before credentials or exchange', async t => {
  let credentials = 0, exchanges = 0;
  mock.method(globalThis, 'fetch', async (url: URL) => {
    if (url.pathname.endsWith('/connect')) return Response.json(profile);
    exchanges++;
    throw new Error('UnexpectedCheckExchange');
  });
  t.after(() => mock.restoreAll());
  const client = await connect({...options, token: async () => {
    credentials++;
    return 'scoped-token';
  }});
  credentials = 0;
  for (const value of [NaN, Infinity, -Infinity, -0, new Number(NaN),
    new Number(-0), {toJSON: () => Infinity}, {toJSON: () => -0},
    Object.assign(new Number(1), {valueOf: () => NaN}),
    Object.assign(new Number(1), {[Symbol.toPrimitive]: () => -0})]) {
    await assert.rejects(client.check('SELECT @x AS n', {kind: 'text', scope: 'bound_input', format: 'sql',
      parameterDeclarations: {x: {type: 'json'}}, parameters: {x: {nested: [value]}}}),
    {code: 'InvalidCheckRequest'});
    assert.equal(credentials, 0, '[check-mutation:numeric-before-credentials]');
    assert.equal(exchanges, 0);
  }
});

test('binding JSON explanations keep parser facts distinct from budgets and unknown reasons', () => {
  for (const document of ['parameters', 'parameter_declarations']) {
    assert.deepEqual(explainCheckReason({code: 'binding_json_invalid', facts: {document, issue: 'invalid_unicode'}}),
      {kind: 'known', summary: 'The binding JSON contains invalid Unicode text.',
        hint: 'Use valid Unicode scalar values in member names and string values.'});
    assert.deepEqual(explainCheckReason({code: 'binding_json_invalid', facts: {document, issue: 'duplicate_key'}}),
      {kind: 'known', summary: 'Two binding JSON member names compare equal under the admitted key rules.',
        hint: 'Choose distinct member names under the input normalization rules.'});
    for (const issue of ['depth_limit', 'future_json_issue', 'private-parser-message']) {
      assert.deepEqual(explainCheckReason({code: 'binding_json_invalid', facts: {document, issue}}),
        {kind: 'unknown', summary: 'No supported explanation is available for this reason.'});
    }
  }
});

test('typed Delivery lookup failures preserve lookup-only targets and omit receipt facts', () => {
  execFileSync(process.execPath, [fileURLToPath(new URL('../../node_modules/typescript/bin/tsc', import.meta.url)),
    '--noEmit', '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext', '--target', 'ES2022', '--lib', 'ES2022,DOM,DOM.Iterable,DOM.AsyncIterable,ES2024.String',
    fileURLToPath(new URL('./delivery-observation.typecheck.mts', import.meta.url))],
    {cwd: fileURLToPath(new URL('../../', import.meta.url)), timeout: 30000});
});
