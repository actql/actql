import assert from 'node:assert/strict';
import test from 'node:test';
import {createHostObservationConnection, installHostObservation} from '../host-common/observation.mjs';
import {workflowWorkObservation, workflowObservationComplete} from './fixtures/work-observation.fixture.mjs';
import {mockProjectWorkflowChecks} from './fixtures/mock-project-effect-protocol.fixture.mjs';
import {multipleTargetMockProjectFiles, multipleTargetMockExpectedBytes, multipleTargetMockWriteCount} from './fixtures/mock-multiple-targets.fixture.mjs';
import {terminalMockScenario, checkTerminalMockRows, checkTerminalMockSavedRows, assertTerminalMockObservation,
  runTerminalMockWorkflow, terminalMockFailureDiagnostic} from './fixtures/mock-project-terminal-public.mjs';
import {createDiagnosticObserver} from '../host-common/diagnostic-observer.mjs';
import * as terminalFs from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';

const terminalRiskRows = [
  {id: '001Acme', risk: {input_key: {id: '001Acme'}, outcome: 'ok', value: {level: 'high', reason: 'falling usage and a competitor evaluation'}}},
  {id: '001Globex', risk: {input_key: {id: '001Globex'}, outcome: 'ok', value: {level: 'high', reason: 'support tickets about pricing'}}},
];

test('terminal Mock declarations and independent rows cannot substitute an Effect or another output', () => {
  const infer = terminalMockScenario('terminal-infer');
  assert.equal(infer.format, 'aql');assert.match(infer.source, /RESULT updates;/u);
  assert(!infer.source.includes('EFFECT'));assert.deepEqual([infer.sourceStarts, infer.modelStarts], [2, 2]);
  const program = JSON.parse(terminalMockScenario('terminal-content').source), stage = program.stages[0];
  assert.deepEqual(stage.inputs, {});assert.equal(stage.effects, undefined);
  assert.deepEqual(stage.steps[0].values.rows, [{id: 1}, {id: 2}]);
  assert.deepEqual(stage.steps[1].serialize, {format: 'jsonl', fields: ['id'], name: 'two.jsonl',
    preserve_order: true, bounds: {max_rows: 2, max_bytes: 64}});
  checkTerminalMockRows('terminal-infer', terminalRiskRows);
  assert.throws(() => checkTerminalMockRows('terminal-infer', terminalRiskRows.slice(1)));
  const foreign = structuredClone(terminalRiskRows);foreign[1].risk.value.reason = 'other original';
  assert.throws(() => checkTerminalMockRows('terminal-infer', foreign));
  const wrongKey = structuredClone(terminalRiskRows);wrongKey[0].risk.input_key.id = '001Globex';
  assert.throws(() => checkTerminalMockRows('terminal-infer', wrongKey));
  const missingKey = structuredClone(terminalRiskRows);delete missingKey[0].risk.input_key;
  assert.throws(() => checkTerminalMockRows('terminal-infer', missingKey));
  assert.throws(() => terminalMockScenario('unknown'));
});

test('terminal Content oracle checks byte-derived metadata and full original Saved equality separately', () => {
  // A synthetic response DTO for checking the oracle, NOT an issued reference,
  // permission, Store fixture or real product completion.
  const contentCid = 'sha256:' + createHash('sha256').update('{"id":1}\n{"id":2}\n').digest('hex');
  const row = {name: 'two.jsonl', media_type: 'application/x-ndjson', size_bytes: 18, row_count: 2,
    content: {$actql_ref: 'content', version: 'actql-content-ref/0.1', content_ref_cid: 'sha256:' + 'a'.repeat(64),
      media_type: 'application/x-ndjson', metadata: {content_cid: contentCid, size_bytes: 18,
        media_type: 'application/x-ndjson', truncated: false,
        issuer_evidence: {version: 'actql-content-issuer-evidence/0.1', issuer_kind: 'content_derivation', content_cid: contentCid}}}};
  checkTerminalMockRows('terminal-content', [row]);
  checkTerminalMockSavedRows('terminal-content', [structuredClone(row)], [row]);
  const otherEnvelope = structuredClone(row);otherEnvelope.content.content_ref_cid = 'sha256:' + 'b'.repeat(64);
  checkTerminalMockRows('terminal-content', [otherEnvelope]);
  assert.throws(() => checkTerminalMockSavedRows('terminal-content', [otherEnvelope], [row]));
  for (const mutate of [r => {r.size_bytes++;}, r => {r.row_count++;},
    r => {r.content.metadata.content_cid = 'sha256:' + 'b'.repeat(64);},
    r => {r.content.metadata.truncated = true;}, r => {delete r.content.content_ref_cid;}]) {
    const changed = structuredClone(row);mutate(changed);
    assert.throws(() => checkTerminalMockRows('terminal-content', [changed]));
  }
});

test('terminal original observation refuses repeats, unknown, same process and incomplete close', () => {
  const actual = {phase: 'recover', variant: 'terminal-infer', pid: 202,
    status: 'passed', complete: true, submits: 0, resultReads: 1, lookupOriginal: true,
    savedFirst: true, originalRefBeforeWait: false, originalInputsAbsent: true,
    firstClose: {attempted: true, returned: true, calls: 1}, aliveScopedFD: {before: 0, after: 0, pid: 202},
    workObservation: {complete: true, sourceAcquisitionStarts: 0, modelCallStarts: 0, effectReplacementReturns: 0}};
  const expected = {phase: 'recover', variant: 'terminal-infer', pid: 202, capturedPid: 101};
  assertTerminalMockObservation(actual, expected);
  const started = {...actual, recoveryOrigin: 'started', originalRowsCompared: false, normalCaptureComplete: false};
  assertTerminalMockObservation(started, {...expected, fromStarted: true});
  assert.throws(() => assertTerminalMockObservation(started, expected));
  assert.throws(() => assertTerminalMockObservation(actual, {...expected, capturedPid: 202}));
  for (const mutate of [v => {v.savedFirst = false;}, v => {v.submits++;}, v => {v.status = 'needs_reconciliation';},
    v => {v.workObservation.sourceAcquisitionStarts++;}, v => {v.workObservation.modelCallStarts++;},
    v => {v.workObservation.complete = false;}, v => {v.firstClose.returned = false;},
    v => {v.firstClose.calls++;}, v => {v.aliveScopedFD.after++;}]) {
    const changed = structuredClone(actual);mutate(changed);
    assert.throws(() => assertTerminalMockObservation(changed, expected));
  }
});

async function terminalScratch(t) {
  const root = await terminalFs.mkdtemp(join(tmpdir(), 'actql-terminal-consumer-component-'));
  // Only authored files and explicit public-port observations, no product DB,
  // key, runtime, pending business state or installed normal software is made.
  t.after(() => terminalFs.rm(root, {recursive: true, force: true}));
  await terminalFs.mkdir(join(root, 'mock'));
  return root;
}

test('terminal explicit operator Content selects only its authored finite Account and unchanged Program', async t => {
  const root = await terminalScratch(t), primary = new Error('Stop before product initialization');
  const program = terminalMockScenario('terminal-content');
  await terminalFs.writeFile(join(root,program.path),program.source);
  let connections = 0;
  const connect = async ({mode,profile,installation}) => {
    connections++;assert.equal(mode,'local');assert.equal(profile,'mock');
    assert.equal(installation.authorization.siteKey,'local-mock');
    assert.deepEqual(Object.keys(installation.authorization).sort(),['accountConfiguration','observe','siteKey']);
    assert.equal(typeof installation.authorization.observe,'function');
    const configuration = JSON.parse(installation.authorization.accountConfiguration);
    assert.deepEqual(Object.keys(configuration).sort(),['account_id','entries','version']);
    assert.equal(configuration.version,'actql-execution-account-config/0.1');
    assert.equal(configuration.account_id,'terminal-content-explicit-operator');
    assert.deepEqual(configuration.entries.map(entry => entry.entry_id),
      ['operator-request','operator-result-file','operator-run']);
    assert.deepEqual(configuration.entries.map(entry => [entry.resource.any_of,entry.operation.any_of]),[
      [['installed-multi-acquired'],['write']],[['result/file'],['read']],
      [['run'],['cancel','publish','read','resolve','submit']],
    ]);
    for (const entry of configuration.entries) {
      assert.deepEqual(Object.keys(entry).sort(),
        ['connection','entry_id','exclusions','operation','outcome','principal','resource']);
      assert.equal(entry.outcome,'allow');assert.deepEqual(entry.principal,{any_of:[userInfo().username]});
      assert.deepEqual(entry.connection,{any_of:['local-mock']});assert.deepEqual(entry.exclusions,[]);
      assert.equal(JSON.stringify(entry).includes('"all"'),false);
    }
    assert.equal(await terminalFs.readFile(join(root,program.path),'utf8'),program.source);
    throw primary;
  };
  const options = {phase:'capture',variant:'terminal-content',accountScenario:'explicit-operator-content',
    handoffPath:join(root,'handoff.json'),directory:root,connect,
    observeDescriptors:async () => ({pid:process.pid,openPaths:[]}),
    createWorkObservation:() => ({connection:{},snapshot:() => ({complete:true,
      sourceAcquisitionStarts:0,modelCallStarts:0,effectReplacementReturns:0})})};
  await assert.rejects(runTerminalMockWorkflow(options),error => error.cause === primary &&
    error.observation.accountScenario === 'explicit-operator-content');
  await assert.rejects(runTerminalMockWorkflow({...options,variant:'terminal-infer'}),{code:'ERR_ASSERTION'});
  await assert.rejects(runTerminalMockWorkflow({...options,accountScenario:'unsupported'}),{code:'ERR_ASSERTION'});
  assert.equal(connections,1);
  const {accountScenario, ...omitted} = options;
  assert.equal(accountScenario,'explicit-operator-content');
  await assert.rejects(runTerminalMockWorkflow({...omitted,directory:await terminalScratch(t),
    async connect({mode,profile,installation}) {
      connections++;assert.equal(mode,'local');assert.equal(profile,'mock');
      assert.deepEqual(Object.keys(installation.authorization),['observe']);
      assert.equal(typeof installation.authorization.observe,'function');throw primary;
    }}),error => error.cause === primary && !Object.hasOwn(error.observation,'accountScenario'));
  assert.equal(connections,2);
});

test('terminal preparation failure projection accepts only closed source locations and original capacity scalars', () => {
  const sites = 'adapters/host-common/runtime-result.mjs:8:25\nadapters/host-node/installed-host-cleanup.mjs:31:9';
  const capacity = {phase: 'request_snapshot', dimension: 'execution', requiredRetentionBytes: '7',
    requiredExecutionBytes: '19', availableRetentionBytes: '8', availableExecutionBytes: '18'};
  let touched = 0;
  const detail = {boundary: 'request_admission', available: true,
    primaryDiagnostic: {phase: 'dispatch', kind: 'code_site', message: sites}, capacity};
  Object.defineProperty(detail, 'cause', {get() {touched++;throw Error('Do not inspect causes');}});
  assert.deepEqual(terminalMockFailureDiagnostic('preparation_failed', detail), {
    event: 'preparation_failed', available: true, boundary: 'request_admission',
    primary: {phase: 'dispatch', kind: 'code_site'}, sites, capacity});
  for (const message of ['private prompt/key', '/private/state/request:1:2', 'adapters/../private.mjs:1:2', sites.repeat(200)]) {
    const result = terminalMockFailureDiagnostic('preparation_failed', {
      ...detail, primaryDiagnostic: {kind: 'code_site', message}});
    assert.equal(Object.hasOwn(result, 'sites'), false);
  }
  assert.equal(touched, 0);
  assert.deepEqual(terminalMockFailureDiagnostic('preparation_failed', {boundary: 'request_admission', available: false}),
    {event: 'preparation_failed', available: false, boundary: 'request_admission'});
});

test('terminal Content existing authorization callback retains only bounded original failure scalars before first close', async t => {
  const root = await terminalScratch(t), path = join(root, 'handoff.json');
  await terminalFs.writeFile(join(root, 'terminal.program.json'), terminalMockScenario('terminal-content').source);
  const primary = Object.assign(Error('private public error text'), {code: 'SubmissionUnknown'});
  let getterCalls = 0, delivery, starts = 0, closes = 0;
  const cause = {$tag: 7, _0: {$tag: 3}};
  Object.defineProperty(cause, 'message', {get() {getterCalls++;throw Error('Private getter');}});
  const detail = {code: 'MoonBitHostFailure', boundary: 'task_compilation', cause,
    primaryDiagnostic: {phase: 'dispatch', kind: 'code_site', message: 'private prompt and key'},
    reference: 'private-original', body: 'private-input'};
  const expected = {event: 'content_preparation_rejected', code: 'MoonBitHostFailure', boundary: 'task_compilation',
    primary: {phase: 'dispatch', kind: 'code_site'}, issueTag: 7, nestedIssueTag: 3};
  assert.deepEqual(terminalMockFailureDiagnostic('content_preparation_rejected', detail), expected);
  assert.equal(terminalMockFailureDiagnostic('authorization_allowed', detail), undefined);
  const ports = {phase: 'capture', variant: 'terminal-content', directory: root, handoffPath: path,
    observeDescriptors: async () => ({pid: process.pid, openPaths: []}),
    createWorkObservation: () => ({connection: {}, snapshot: () => ({complete: true,
      sourceAcquisitionStarts: 0, modelCallStarts: 0, effectReplacementReturns: 0})}),
    async connect({installation}) {
      delivery = createDiagnosticObserver(installation.authorization.observe);
      return {newSubmission: () => ({request: 'original-before-start'}),
        async startSource() {starts++;delivery('content_preparation_rejected', detail);throw primary;},
        async close() {
          closes++;
          const original = JSON.parse(await terminalFs.readFile(join(root, 'capture.primary.json'), 'utf8'));
          assert.deepEqual(original, {publicCode: 'SubmissionUnknown', thrownUndefined: false, originalDiagnostics: [expected]});
          delivery.close();
        }};
    }};
  await assert.rejects(runTerminalMockWorkflow(ports), error => error.cause === primary);
  assert.equal(starts, 1); assert.equal(closes, 1); assert.equal(getterCalls, 0);
  const original = JSON.parse(await terminalFs.readFile(join(root, 'capture.pending.json'), 'utf8'));
  assert.deepEqual(original.originalDiagnostics, [expected]);
  assert.deepEqual(original.firstClose, {attempted: true, returned: true, calls: 1});
  await assert.rejects(terminalFs.access(path + '.started'), {code: 'ENOENT'});
});

test('terminal imported consumer preserves ref before wait, Saved first and thrown undefined at first close', async t => {
  for (const phase of ['capture', 'recover', 'from-started', 'unknown-start', 'failure']) {
    const root = await terminalScratch(t), path = join(root, 'handoff.json'), events = [];
    const ref = {runDefinitionCid: 'sha256:' + 'a'.repeat(64)}, submissionRef = {request: 'authored-port'};
    const recovering = phase === 'recover' || phase === 'from-started';
    if (!recovering) await terminalFs.writeFile(join(root, 'terminal.aql'), terminalMockScenario('terminal-infer').source);
    else await terminalFs.writeFile(path + (phase === 'from-started' ? '.started' : ''), JSON.stringify({variant: 'terminal-infer', ref, submissionRef,
      ...(phase === 'recover' ? {rows: terminalRiskRows} : {}), pid: process.pid + 1}));
    const run = {ref, async wait() {
      events.push('wait');const saved = JSON.parse(await terminalFs.readFile(path + '.started', 'utf8'));
      assert.deepEqual(saved.ref, ref);
      if (phase === 'failure') throw undefined;
      return {status: 'succeeded'};
    }, result() {events.push('result');return {all: async () => terminalRiskRows};},
    async status() {events.push('status');return {status: 'succeeded'};}};
    let closes = 0;
    const ports = {phase: recovering ? 'recover' : 'capture', fromStarted: phase === 'from-started',
      variant: 'terminal-infer', directory: root, handoffPath: path,
      observeDescriptors: async () => ({pid: process.pid, openPaths: []}),
      createWorkObservation: () => ({connection: {}, snapshot: () => ({complete: true,
        sourceAcquisitionStarts: recovering ? 0 : 2, modelCallStarts: recovering ? 0 : 2, effectReplacementReturns: 0})}),
      connect: async () => ({newSubmission() {events.push('new');return submissionRef;},
        async startSource() {
          events.push('start');assert.equal(recovering, false);
          const submitted = JSON.parse(await terminalFs.readFile(path + '.submission', 'utf8'));
          assert.deepEqual(submitted.submissionRef, submissionRef);
          if (phase === 'unknown-start') throw Object.assign(Error('OriginalUnknown'), {code: 'SubmissionUnknown'});
          return run;
        },
        async attach(actual) {events.push('attach');assert.deepEqual(actual, ref);return run;},
        async lookupSubmission(actual) {events.push('lookup');assert.deepEqual(actual, submissionRef);return {kind: 'ready', admission: {ref}};},
        async close() {closes++;events.push('close');if (phase === 'failure') throw Error('LaterCloseFailure');}})};
    if (phase === 'unknown-start') {
      await assert.rejects(runTerminalMockWorkflow(ports), error => error.cause.code === 'SubmissionUnknown');
      assert.deepEqual(events, ['new', 'start', 'close']);
      await assert.rejects(terminalFs.access(path + '.started'), {code: 'ENOENT'});
      assert.deepEqual(JSON.parse(await terminalFs.readFile(path + '.submission', 'utf8')).submissionRef, submissionRef);
    } else if (phase === 'failure') {
      await assert.rejects(runTerminalMockWorkflow(ports), error => error.cause === undefined &&
        error.observation.status === 'failed' && error.observation.firstClose.returned === false);
      assert.deepEqual(events, ['new', 'start', 'wait', 'close']);
    } else {
      const observation = await runTerminalMockWorkflow(ports);assert.equal(observation.complete, true);
      assert.deepEqual(events, phase === 'capture' ? ['new', 'start', 'wait', 'result', 'lookup', 'close']
        : ['attach', 'result', 'status', 'lookup', 'close']);
      if (phase === 'from-started') {
        assert.equal(observation.recoveryOrigin, 'started');assert.equal(observation.originalRowsCompared, false);
        assert.equal(observation.normalCaptureComplete, false);
        await assert.rejects(terminalFs.access(path), {code: 'ENOENT'});
      }
    }
    assert.equal(closes, 1);
  }
});

test('plural Mock fixture authors one document and two exact same-Run UPDATE members without a Model',()=>{
  const files=multipleTargetMockProjectFiles(),config=JSON.parse(files['actql.config.json']);
  assert.equal(config.mock.data,'./mock/data.json');
  assert.deepEqual(JSON.parse(files['model-tasks.json']).tasks,{});
  const source=JSON.parse(files['mock/catalog.json']).connections.salesforce;
  assert.deepEqual(source.data.map(value=>value.items_path),[
    ['salesforce','Account','rows'],['salesforce','Contact','rows']]);
  assert.deepEqual(source.writes.map(value=>value.resource),['Account','Contact']);
  assert.deepEqual(source.writes.map(value=>[value.permission,value.observe_permission]),[
    ['salesforce:record:update','salesforce:record:observe'],
    ['salesforce:contact:update','salesforce:contact:observe']]);
  const program=JSON.parse(files['multiple-targets.program.json']);
  assert.equal(program.stages.length,1);const stage=program.stages[0];
  assert.deepEqual(stage.inputs,{accounts:{connector:'salesforce',resource:'Account'},
    contacts:{connector:'salesforce',resource:'Contact'}});
  assert.deepEqual(stage.effects,{
    account:{update:{target:'connector://salesforce/Account',mapping:'mapping:salesforce/Account/update-cd4d1d065cc201b7.v1',
      from:{result:'rows'},id:'account_id',set:{value:{field:'account_next'}}}},
    contact:{update:{target:'connector://salesforce/Contact',mapping:'mapping:salesforce/Contact/update-bfab525c7c063542.v1',
      from:{result:'rows'},id:'contact_id',set:{value:{field:'contact_next'}}}},
  });
  assert.equal(multipleTargetMockWriteCount,2);
});

test('plural Mock fixture byte oracle preserves both control rows and rejects a changed starting document',()=>{
  const before=multipleTargetMockProjectFiles()['mock/data.json'];
  const expected=multipleTargetMockExpectedBytes(before),parsed=JSON.parse(expected);
  assert.deepEqual(parsed.salesforce.Account.rows,[{id:'a1',group:'selected',value:'A-new'},
    {id:'a-control',group:'account-control',value:'keep-account'}]);
  assert.deepEqual(parsed.salesforce.Contact.rows,[{id:'c1',group:'selected',value:'C-new'},
    {id:'c-control',group:'contact-control',value:'keep-contact'}]);
  assert.deepEqual(parsed.control,{unchanged:'keep-physical-document'});
  assert.equal(expected.replace('A-new','A-old').replace('C-new','C-old'),before);
  assert.throws(()=>multipleTargetMockExpectedBytes(before.replace('keep-contact','foreign-change')));
});

test('plural Mock fixture oracles require both exact logical targets rather than one successful member',async()=>{
  // Public projection DATA only: these oracles issue no actual Review, Run,
  // checkpoint, authorization, claim, version or physical cleanup receipt.
  const checks=await mockProjectWorkflowChecks({template:'churn-risk-mock',variant:'multiple-targets'});
  const rows=[{account_id:'a1',contact_id:'c1',account_before:'A-old',contact_before:'C-old',
    account_next:'A-new',contact_next:'C-new'}];
  checks.checkRows(rows);assert.throws(()=>checks.checkRows([]));
  const cid=letter=>'sha256:'+letter.repeat(64);
  const summary={reviewProjectionCid:cid('a'),requiredArtifact:{cid:cid('b')},requirements:[]};
  const ref={authorityScopeCid:cid('c')};
  const review={version:'actql-review-projection/0.1',review_projection_cid:cid('a'),
    effect_preview_cid:cid('b'),authority_scope_cid:cid('c'),approval_claims:[],
    authoring_context_cid:cid('d'),redaction_policy_cid:cid('e'),sensitivity:'restricted',
    retention_class:'approval-evidence',encryption_required:true,displayed_authoring_context:{},
    displayed_permissions:[],displayed_scope:{effects:[
    {kind:'update',target:'connector://salesforce/Contact',count:1},
    {kind:'update',target:'connector://salesforce/Account',count:1}]},displayed_rows:[
    ['a1','A-old','A-new'],['c1','C-old','C-new']].map(([id,prior,next])=>({target_row_identity:id,
      row_preview_cid:'sha256:'+'a'.repeat(64),preview_strength:'full_diff',
      target_guard:{state:'version',version_cid:'sha256:'+'b'.repeat(64)},
      before:{state:'present',value:{group:'selected',id,value:prior}},
      intended_changes:{state:'present',value:{value:next}},after:{state:'present',value:{value:next}}}))};
  checks.checkReview(review,summary,ref);
  const missing=structuredClone(review);missing.displayed_scope.effects.pop();
  assert.throws(()=>checks.checkReview(missing,summary,ref));
  const foreign=structuredClone(review);foreign.displayed_rows[1].before.value.id='a1';
  assert.throws(()=>checks.checkReview(foreign,summary,ref));
});

test('workflow completeness allows suppressed Owner facts but refuses actual loss or unfinished cleanup', () => {
  const complete = workflowObservationComplete;
  const status = () => ({closed: true, cleanupPending: false, repeated: 31, dropped: 0,
    budgetUnavailable: 0, queueOverflow: 0, deliveryFailed: 0, limited: 0,
    queued: 0, active: 0, activeSegments: 0, loss: {}});
  for (const repeated of [0, 1, 31, Number.MAX_SAFE_INTEGER]) assert.equal(complete({...status(), repeated}), true);
  for (const repeated of [undefined, -1, NaN, Infinity, 0.5, Number.MAX_SAFE_INTEGER + 1]) {
    assert.equal(complete({...status(), repeated}), false);
  }
  for (const name of ['dropped', 'budgetUnavailable', 'queueOverflow', 'deliveryFailed',
    'limited', 'queued', 'active', 'activeSegments']) {
    assert.equal(complete({...status(), [name]: 1}), false, name);
    const missing = status(); delete missing[name]; assert.equal(complete(missing), false, name);
  }
  for (const changed of [undefined, null, {...status(), closed: false}, {...status(), cleanupPending: true},
    {...status(), loss: {delivery_failed: 1}}, {...status(), loss: undefined}, {...status(), loss: null}]) {
    assert.equal(complete(changed), false);
  }
});

test('work collector selects needed facts without requesting Run rows or repeated Owner facts', async () => {
  const make = options => workflowWorkObservation({...options, createObservation: createHostObservationConnection});
  const work = make(), seen = new Set(), ref = {namespaceId: 'fixture',
    authorityScopeCid: `sha256:${'a'.repeat(64)}`, runDefinitionCid: `sha256:${'b'.repeat(64)}`};
  const observer = installHostObservation(work.connection, {journal: {observationStorage: () => ({consume(value) {
    if (value.ownerFactKey === undefined) return {accepted: true};
    if (seen.has(value.ownerFactKey)) return {accepted: false, repeated: true};
    seen.add(value.ownerFactKey); return {accepted: true};
  }})}});
  observer.diagnostic('selected_rows_observed', Object.defineProperty({}, 'rowOwner', {
    get() {assert.fail('Unselected row DATA must not be read');},
  }));
  for (let i = 0; i < 2; i++) {
    observer.diagnostic('acquisition_started', {}); observer.diagnostic('model_call_entered', {});
    observer.emit('run', 'owner_observed', {ref, outcome: 'succeeded'}, {ownerFactKey: 'same-original'});
  }
  await observer.close();
  const actual = work.snapshot();
  assert.equal(actual.sourceAcquisitionStarts, 2); assert.equal(actual.modelCallStarts, 2);
  assert.equal(actual.status.repeated, 0); assert.equal(actual.status.dropped, 0);
  assert.deepEqual(actual.status.loss, {}); assert.equal(actual.complete, true);
});

test('workflow primary failure stays with its actual original Run instead of another verification Run', async () => {
  const make = options => workflowWorkObservation({...options, createObservation: createHostObservationConnection});
  const ref = value => ({namespaceId: 'fixture', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
    runDefinitionCid: `sha256:${value.repeat(64)}`});
  const original = ref('1'), verification = ref('2'), work = make({trackOriginal: true});
  const observer = installHostObservation(work.connection, {runId: () => 'same-host-fixture',
    journal: {observationStorage: () => ({consume: () => ({accepted: true})})}});
  const failure = {code: 'MoonBitHostFailure', phase: 'original_model_acquired_effect_evidence',
    kind: 'invocation.foreign_captured_input', task: 4, unit: 2, step: 5};
  observer.diagnostic('dispatch_failed', {ref: verification, primaryDiagnostic: {...failure, kind: 'dependency'}});
  observer.diagnostic('dispatch_failed', {ref: original, primaryDiagnostic: failure});
  observer.diagnostic('dispatch_failed', {ref: original, primaryDiagnostic: {...failure, kind: 'relation'}});
  await observer.close();
  assert.deepEqual(work.forOriginal(original).primaryFailure, {available: true,
    code: failure.code, phase: failure.phase, kind: failure.kind, occurrence: {task: 4, unit: 2, step: 5}});
  assert.equal(work.forOriginal(verification).primaryFailure.kind, 'dependency');
  assert.deepEqual(work.forOriginal(ref('3')).primaryFailure, {available: false});
  assert.deepEqual(work.forOriginal(undefined).primaryFailure, {available: false});
  assert.equal(work.forOriginal(original).complete, true);
  assert.equal(JSON.stringify(work.forOriginal(original)).includes('sha256:'), false);
});

test('workflow missing or lost primary delivery remains unavailable instead of becoming a fabricated cause', async () => {
  const make = createObservation => options => workflowWorkObservation({...options, createObservation});
  for (const lose of [false, true]) {
    const work = make(options => createHostObservationConnection({...options,
      ...(lose ? {limits: {queueRecords: 1}} : {})}))();
    const observer = installHostObservation(work.connection);
    if (lose) observer.diagnostic('model_call_entered', {});
    observer.diagnostic('dispatch_failed', lose ? {primaryDiagnostic: {
      code: 'MoonBitHostFailure', phase: 'original_model_acquired_effect_evidence',
      kind: 'relation', task: 4, unit: 2, step: 5}} : {});
    await observer.close();
    assert.deepEqual(work.snapshot().primaryFailure, {available: false});
    if (lose) {assert.equal(work.snapshot().complete, false); assert(work.snapshot().status.dropped > 0);}
  }
});

test('original Run work separates fresh verification reads and refuses unbound or over-limit scope', async () => {
  const make = options => workflowWorkObservation({...options, createObservation: createHostObservationConnection});
  const ref = value => ({namespaceId: 'fixture', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
    runDefinitionCid: `sha256:${value.repeat(64)}`});
  const original = ref('1'), verification = ref('2');
  const install = work => installHostObservation(work.connection, {runId: () => 'same-host-fixture',
    journal: {observationStorage: () => ({consume: () => ({accepted: true})})}});
  for (const phase of ['approve', 'saved']) {
    const work = make({trackOriginal: true}), observer = install(work);
    if (phase === 'approve') {
      observer.diagnostic('effect_write_observed', {ref: original});
      observer.diagnostic('acquisition_started', {ref: verification});
    }
    await observer.close();
    const actual = work.forOriginal(original);
    assert.equal(actual.complete, true); assert.equal(actual.sourceAcquisitionStarts, 0);
    assert.equal(actual.modelCallStarts, 0);
    assert.equal(actual.effectReplacementReturns, phase === 'approve' ? 1 : 0);
    assert.equal(actual.totals.sourceAcquisitionStarts, phase === 'approve' ? 1 : 0);
    assert.equal(JSON.stringify(actual).includes('sha256:'), false);
    assert.equal(work.forOriginal(undefined).complete, false);
  }
  for (const event of ['acquisition_started', 'model_call_entered', 'effect_write_observed']) {
    const work = make({trackOriginal: true}), observer = install(work);
    observer.diagnostic(event, {}); await observer.close();
    assert.equal(work.forOriginal(original).complete, false, 'Unbound work cannot become original zero');
  }
  const ambient = make({trackOriginal: true}), selected = install(ambient);
  await selected.run('resolve', undefined, () => {
    selected.accepted({ref: original, inserted: false}, 'fixture-request');
    selected.diagnostic('effect_write_observed', {ref: {}});
  });
  await selected.close();
  assert.equal(ambient.forOriginal(original).complete, false, 'Unknown physical original cannot borrow caller correlation');
  assert.equal(ambient.forOriginal(original).totals.effectReplacementReturns, 1);
  const work = make({trackOriginal: true}), observer = install(work);
  for (let n = 1; n <= 9; n++) observer.diagnostic('acquisition_started', {ref: ref(String(n))});
  await observer.close(); assert.equal(work.forOriginal(original).complete, false);
});

test('work collector binds typed preflight failure only to the same original Run and never invents its cause', async () => {
  const make = options => workflowWorkObservation({...options, createObservation: createHostObservationConnection});
  const work = make({trackOriginal: true});
  const projection = installHostObservation(work.connection, {
    journal: {observationStorage: () => ({consume: () => ({accepted: true})})}, runId: () => 'unit-original'});
  const ref = {namespaceId: 'local', authorityScopeCid: 'sha256:' + 'a'.repeat(64), runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
  const foreign = {...ref, runDefinitionCid: 'sha256:' + 'c'.repeat(64)};
  const failure = {code: 'EffectTargetVersionMismatch', kind: 'target_version_mismatch', phase: 'effect_apply_preflight'};
  projection.emit('effect', 'dispatch_failed', {ref: foreign, primaryDiagnostic: failure});
  projection.emit('effect', 'dispatch_failed', {ref, primaryDiagnostic: {...failure, kind: 'unknown'}});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(work.forOriginal(ref).effectPreflightFailure, undefined);
  projection.emit('effect', 'dispatch_failed', {ref, primaryDiagnostic: failure});
  await projection.close();
  const observed = work.forOriginal(ref);
  assert.equal(observed.complete, true);
  assert.deepEqual(observed.effectPreflightFailure, {available: true, ...failure});
  assert.deepEqual(observed.totals, {sourceAcquisitionStarts: 0, modelCallStarts: 0, effectReplacementReturns: 0});
  assert.equal(work.forOriginal({...ref, runDefinitionCid: 'sha256:' + 'd'.repeat(64)}).effectPreflightFailure, undefined);
});

test('workflow observes pre-Model Source Unit export failure without reporting Model work or private payload', async () => {
  const make = createObservation => options => workflowWorkObservation({...options, createObservation});
  const work = make(createHostObservationConnection)();
  const observer = installHostObservation(work.connection);
  observer.diagnostic('dispatch_failed', {primaryDiagnostic: {
    code: 'MoonBitHostFailure', phase: 'original_effect_source_unit_result_export',
    kind: 'export.completed.unavailable', task: 4, unit: 2, step: 5},
    message: 'private message', body: 'private body'});
  await observer.close();
  const actual = work.snapshot();
  assert.equal(actual.complete, true);
  assert.equal(actual.modelCallStarts, 0);
  assert.deepEqual(actual.primaryFailure, {available: true, code: 'MoonBitHostFailure',
    phase: 'original_effect_source_unit_result_export', kind: 'export.completed.unavailable',
    occurrence: {task: 4, unit: 2, step: 5}});
  assert.equal(JSON.stringify(actual).includes('private'), false);
});

test('workflow observes pre-Model Source Unit artifact failure without reporting Model work or private payload', async () => {
  const make = createObservation => options => workflowWorkObservation({...options, createObservation});
  const work = make(createHostObservationConnection)();
  const observer = installHostObservation(work.connection);
  observer.diagnostic('dispatch_failed', {primaryDiagnostic: {
    code: 'MoonBitHostFailure', phase: 'original_effect_source_unit_artifact',
    kind: 'run.foreign_original', task: 4, unit: 2, step: 5},
    message: 'private message', body: 'private body'});
  await observer.close();
  const actual = work.snapshot();
  assert.equal(actual.complete, true);
  assert.equal(actual.modelCallStarts, 0);
  assert.deepEqual(actual.primaryFailure, {available: true, code: 'MoonBitHostFailure',
    phase: 'original_effect_source_unit_artifact', kind: 'run.foreign_original',
    occurrence: {task: 4, unit: 2, step: 5}});
  assert.equal(JSON.stringify(actual).includes('private'), false);
});

test('workflow observes actual Model component call-scope failure without reporting Model work or private payload', async () => {
  const make = createObservation => options => workflowWorkObservation({...options, createObservation});
  const work = make(createHostObservationConnection)();
  const observer = installHostObservation(work.connection);
  observer.diagnostic('dispatch_failed', {primaryDiagnostic: {
    code: 'MoonBitHostFailure', phase: 'original_infer_component',
    kind: 'call_scope.foreign_input', task: 4, unit: 2, step: 5},
    message: 'private message', body: 'private body'});
  await observer.close();
  const actual = work.snapshot();
  assert.equal(actual.complete, true);
  assert.equal(actual.modelCallStarts, 0);
  assert.deepEqual(actual.primaryFailure, {available: true, code: 'MoonBitHostFailure',
    phase: 'original_infer_component', kind: 'call_scope.foreign_input',
    occurrence: {task: 4, unit: 2, step: 5}});
  assert.equal(JSON.stringify(actual).includes('private'), false);
});
