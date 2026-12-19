import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';
import {startInstalledRowRun} from './installed-row-run.mjs';
import {createInstalledRowSourceAcquisition} from './installed-row-source-acquisition.mjs';
import {createInstalledRowSourcePreparation} from './installed-row-source-preparation.mjs';

const ok = value => ({$tag: 1, _0: value});

const rowSource = readFileSync(new URL('./installed-row-source.mjs', import.meta.url), 'utf8');
const rowSourceProgram = parse(rowSource, {ecmaVersion: 'latest', sourceType: 'module'});
const rowSourceConstructor = rowSourceProgram.body.map(node => node.declaration ?? node)
  .find(node => node.type === 'FunctionDeclaration' && node.id.name === 'createInstalledRowSource');
assert(rowSourceConstructor);
const sourceBodyDeclaration = rowSourceConstructor.body.body.find(node =>
  node.type === 'VariableDeclaration' && node.declarations.some(value => value.id.name === 'sourceBody'));
const sourceBody = sourceBodyDeclaration?.declarations.find(value => value.id.name === 'sourceBody').init;
const closeMethod = sourceBody?.properties.find(value => value.type === 'Property' && value.key.name === 'close');
assert(sourceBody?.type === 'ObjectExpression' && closeMethod?.method);

test('whole input consumes the same Run/reader/evidence originals without Query or output transfer', async () => {
  const acquisition = {}, originalRead = {}, ledger = {}, provider = {}, capacity = {};
  const run = {}, attempt = {}, borrow = {}, capture = {}, source = {}, identity = {}, logical = {}, evidence = {}, originalInput = {};
  const checkedOwner = {}, dag = {}, calls = [];
  let settled, observeStop, stopped = false, retired = false;
  const moon = {
    clientProgramInstalledSourceReadCheckLedger(read, actual) {
      assert.equal(read, originalRead); assert.equal(actual, ledger); return ok();
    },
    clientProgramInstalledWholeSourceReadStartRows(read, actual, nonce, verify, transfer, scratch) {
      assert.equal(read, originalRead); assert.equal(actual, acquisition); assert.equal(nonce, 'original');
      assert.equal(transfer, 1024n); assert.equal(scratch, 512n); settled = verify;
      assert.equal(verify(attempt), false); calls.push('start'); return ok(run);
    },
    clientProgramWholeSourceBorrowResponses(actual, selected) {
      assert.equal(actual, run); assert.equal(selected, acquisition); calls.push('borrow'); return ok(borrow);
    },
    clientProgramWholeSourceIsListing(selected) {assert.strictEqual(selected, acquisition); return false;},
    clientProgramRowSourceRetireResponseWorkspace(actual) {
      assert.strictEqual(actual, borrow); assert.equal(observeStop(), true);
      calls.push('retire-workspace'); return ok();
    },
    clientProgramRowSourceBindResponseCleanup(actual, observe) {
      assert.equal(actual, borrow); observeStop = observe; return ok();
    },
    clientProgramRowSourceFinish(actual) {assert.equal(actual, run); assert.equal(settled(attempt), false); return ok();},
    clientProgramRowSourceAttempt: () => attempt,
    clientProgramRowSourceCaptureBegin() {assert.equal(settled(attempt), true); return ok();},
    clientProgramRowSourceCaptureAdvance: () => ok({_0: true, _1: 1n}),
    clientProgramRowSourceCapture: () => ok(capture),
    clientProgramRowSourceCaptureSource(actual) {assert.equal(actual, capture); return ok(source);},
    clientProgramWholeSourceCaptureInput(actual) {
      assert.equal(actual, capture); return ok(originalInput);
    },
    clientProgramCapturedTaskSourceMatches(prepared, actual, task) {
      assert.equal(prepared, checkedOwner); assert.equal(actual, source); assert.equal(task, 0); return true;
    },
    clientProgramIdentifyRowCaptureSourceRelation(actual, original) {
      assert.strictEqual(actual, source); assert.strictEqual(original, capture); return ok(identity);
    },
    clientProgramIssueWholeSourceInputLogical(prepared, actual, measured, selected) {
      assert.equal(prepared, checkedOwner); assert.equal(actual, source);
      assert.equal(measured, identity); assert.equal(selected, capacity); calls.push('logical'); return ok(logical);
    },
    clientProgramWholeSourceCheckComputeBinding(actual, owner, task) {
      assert.equal(actual, capture); assert.equal(owner, dag); assert.equal(task, 0); calls.push('binding'); return ok();
    },
    clientProgramWholeSourceIssueSourceEvidenceOriginal(selected, actual, measured, input, scope, policy) {
      assert.equal(selected, acquisition); assert.equal(actual, capture); assert.equal(measured, identity);
      assert.equal(input, logical); assert.equal(scope, 'scope'); assert.equal(policy, 'policy');
      calls.push('evidence'); return ok(evidence);
    },
    clientProgramRowSourceCloseAccounted() {
      if (!observeStop()) return {$tag: 0, _0: 'physical-stop-pending'};
      calls.push('close'); return ok();
    },
    clientProgramRowSourceCaptureCleanup: () => ok(true),
    clientProgramRowSourceCaptureCleanupAdvance: () => ok(true),
    clientProgramInstalledSourceReadRetire(read) {assert.equal(read, originalRead); retired = true; return ok();},
  };
  const reader = {
    async read() {assert.equal(this, reader); calls.push('read');},
    requestStop() {assert.equal(this, reader); calls.push('stop'); stopped = true;},
    retry() {assert.equal(this, reader); calls.push('retry');},
    observe() {assert.equal(this, reader); return {cleanupConfirmed: stopped};},
  };
  const receiver = {prepare(options) {assert.equal(this, receiver); assert.equal(options, input); return reader;}};
  const currentRead = async () => {calls.push('current');};
  const input = {verifyRead: currentRead};
  const session = startInstalledRowRun({moon, acquisition, originalRead, ledger, wholeInput: true,
    nonce: 'original', capacity: {provider, transferBytes: 1024n, executionBytes: 512n}});
  await session.readProvider({receiver, prepare: receiver.prepare, options: input});
  const result = await session.complete({owner: {checkedOwner, wholeInput: true,
    providerCaptureCapacity: capacity, occurrence: {stage: 0, input: 0, task: 0}},
  prepared: {checkedSource: {}}, currentRead});
  assert.equal(result.logicalInput, logical);
  assert.deepEqual(calls.filter(value => ['stop', 'retire-workspace'].includes(value)),
    ['stop', 'retire-workspace']);
  assert.equal(result.inputKind, 'whole-input');
  assert.strictEqual(result.wholeCapacity, capacity);
  assert.equal(Object.hasOwn(result, 'requirement'), false);
  assert.equal(result.capture.originalCapture(), capture);
  assert.strictEqual(result.capture.originalCapturedInput(), originalInput);
  const copied = {...result.capture};
  assert.throws(() => copied.originalCapture(), {code: 'ForeignInstalledSourceCapture'});
  assert.throws(() => copied.originalCapturedInput(), {code: 'ForeignInstalledSourceCapture'});
  result.capture.retainTask(dag, 0);
  await result.prepareSourceEvidenceOriginal({authorityScopeCid: 'scope', effectiveDataPolicyCid: 'policy'});
  assert.equal(result.capture.takeSourceEvidenceOriginal(), evidence);
  stopped = false;
  assert.throws(() => session.close(), error => error.cause === 'physical-stop-pending');
  assert.equal(retired, false);
  stopped = true;
  assert.equal(await session.cleanup(), true);
  assert.equal(retired, true);
  assert.throws(() => result.capture.originalCapture(), {code: 'ForeignInstalledSourceCapture'});
  assert.throws(() => result.capture.originalCapturedInput(), {code: 'ForeignInstalledSourceCapture'});
  assert.equal(calls.filter(value => value === 'start').length, 1);
  assert.equal(calls.filter(value => value === 'read').length, 1);
  assert.equal(calls.filter(value => value === 'logical').length, 1);
  assert.equal(calls.filter(value => value === 'evidence').length, 1);
});

test('whole Host-backed read starts on its checked original without a managed provider reader', () => {
  const originalRead = {}, acquisition = {}, ledger = {}, run = {};
  let checkedLedger = false, starts = 0, retirements = 0, stopped = false;
  const moon = {
    clientProgramInstalledSourceReadCheckLedger(read, selectedLedger) {
      assert.strictEqual(read, originalRead); assert.strictEqual(selectedLedger, ledger);
      checkedLedger = true; return ok();
    },
    clientProgramInstalledWholeSourceReadStartRows(read, selected, nonce, verify, transfer, scratch) {
      assert.equal(checkedLedger, true); assert.strictEqual(read, originalRead);
      assert.strictEqual(selected, acquisition); assert.equal(nonce, 'host-backed');
      assert.equal(verify({}), false); assert.equal(transfer, 1024n); assert.equal(scratch, 512n);
      starts++; return ok(run);
    },
    clientProgramRowSourceCloseAccounted(selected) {
      assert.strictEqual(selected, run);
      return stopped ? ok() : {$tag: 0, _0: 'physical-stop-pending'};
    },
    clientProgramRowSourceCaptureCleanup: () => ok(true),
    clientProgramInstalledSourceReadRetire(read) {
      assert.strictEqual(read, originalRead); retirements++; return ok();
    },
  };
  const session = startInstalledRowRun({moon, acquisition, originalRead, ledger, wholeInput: true,
    nonce: 'host-backed', capacity: {transferBytes: 1024n, executionBytes: 512n}});
  assert.strictEqual(session.run, run); assert.equal(starts, 1);
  assert.throws(() => session.close(), error => error.cause === 'physical-stop-pending');
  assert.equal(retirements, 0);
  stopped = true; session.close();
  assert.equal(retirements, 1); assert.equal(starts, 1);
});

test('whole input cannot select a bare, keyed or listing RowRun', () => {
  const base = {moon: {}, acquisition: {}, nonce: 'original', wholeInput: true, ledger: {},
    originalRead: {}, capacity: {provider: {}, transferBytes: 1n, executionBytes: 1n}};
  for (const patch of [{originalRead: undefined}, {ledger: undefined}, {keyed: true},
    {capacity: {provider: {}, listingReport: {}}}]) {
    assert.throws(() => startInstalledRowRun({...base, ...patch}), {code: 'InstalledWholeSourceReadUnavailable'});
  }
});

async function failedPreparationFixture({pendingRetirement = false, validFacts = false, identity, authorization, effectful = false} = {}) {
  const {checked} = await import('../host-common/runtime-result.mjs');
  const read = {}, managedRun = {}, preparedProgram = {}, declaration = {};
  let retireCalls = 0, siteCloses = 0;
  const metadataCalls = {wholeCensus: 0, slot: 0, current: 0};
  const moon = {
    clientProgramDirectSourceCoordinates() {
      metadataCalls.wholeCensus++;assert.fail('A retained Pure Plan must not be enumerated at read preparation');
    },
    clientProgramEffectDirectSourceCoordinates() {
      metadataCalls.wholeCensus++;assert.fail('A retained Effect Plan must not be enumerated at read preparation');
    },
    clientProgramInstalledEffectManagedSourceOccurrence(actual, owner, request, slot) {
      assert.equal(actual, managedRun);assert.equal(owner, preparedProgram);assert.equal(slot, 1);
      metadataCalls.slot++;return ok({_0: 0, _1: 1, _2: 0});
    },
    clientProgramInstalledEffectManagedRunCheck(actual, owner) {
      assert.equal(actual, managedRun);assert.equal(owner, preparedProgram);metadataCalls.current++;return ok();
    },
    clientProgramInstalledEffectManagedSourceInputKind(actual, owner, request, slot) {
      assert.equal(actual, managedRun);assert.equal(owner, preparedProgram);assert.equal(slot, 1);return ok('whole-input');
    },
    clientProgramInstalledEffectManagedSourceRead() {assert.fail('whole Effect input cannot borrow a Query acquisition');},
    clientProgramInstalledEffectManagedWholeSourceRead(actual, owner, request, declared, slot) {
      assert.equal(actual, managedRun);assert.equal(owner, preparedProgram);assert.equal(declared, declaration);assert.equal(slot, 1);
      return ok({_0: read, _1: {}, _2: {}, _3: {}});
    },
    clientProgramInstalledOriginalSourceRead(actual, owner, request, declared, slot, stage, input, task) {
      assert.equal(actual, managedRun); assert.equal(owner, preparedProgram); assert.equal(declared, declaration);
      assert.deepEqual([slot, stage, input, task], [0, 0, 0, 0]);
      metadataCalls.slot++;
      return ok({$tag: 1, _0: read, _1: {}, _2: {}, _3: {}});
    },
    // This deliberately malformed DATA observation fails AFTER the same
    // original read has been opened, before any provider/RowRun/send exists.
    clientProgramWholeSourceFacts: () => validFacts ? ['source', 'contract', 'carrier', 'policy', 'class', 'view'] : [],
    clientProgramWholeSourceTarget: () => ['resource', 'field'],
    clientProgramWholeSourceInputIdentity() {assert.equal(effectful, false); return identity;},
    clientProgramEffectWholeSourceInputIdentity() {assert.equal(effectful, true); return identity;},
    clientProgramInstalledSourceReadBindProgram(actual, owner) {
      assert.equal(actual, read); assert.equal(owner, preparedProgram); return ok();
    },
    clientProgramInstalledSourceReadBindEffectProgram(actual, owner) {
      assert.equal(actual, read); assert.equal(owner, preparedProgram); return ok();
    },
    clientProgramInstalledSourceReadRetire(actual) {
      assert.equal(actual, read); retireCalls++;
      if (pendingRetirement) return {$tag: 0, _0: 'original-read-still-pending'};
      return ok();
    },
  };
  const site = {close() {siteCloses++;}};
  const preparingSourceReads = new Set();
  const preparations = new WeakMap(), sourceAccess = {};
  const originalReader = {retire: () => true, receiver: {}};
  const {prepare} = createInstalledRowSourcePreparation({
    moon, declaration, sourceAccess, originalReader, site, preparingSourceReads,
    sourceRefs: new Set(['source']), preparations,
    cidPattern: /^sha256:[0-9a-f]{64}$/u,
    physicalTarget: (resource, fields) => ({resource, fields}), valueCid: value => JSON.stringify(value),
    decideRead: async () => authorization === undefined ? {action: 'dispatch'} : await authorization,
    ordinaryRecoveryBinding() {},
  });
  // Keep the existing close fixture for the enclosing Row Source. Preparation
  // and close share the original Set of pending runtime reads.
  const closePorts = {moon, checked, originalReader, preparingSourceReads, site,
    sourceInitialization: undefined, physicalTargetGeneration: undefined,
    fail(code) {throw Object.assign(new Error(code), {code});}};
  const close = new Function(...Object.keys(closePorts),
    'return ({' + rowSource.slice(closeMethod.start, closeMethod.end) + '}).close;')(...Object.values(closePorts));
  const fixture = {prepare, close};
  return {fixture, originalRead: read, pendingReads: preparingSourceReads, preparations, sourceAccess, moon, input: effectful
    ? {preparedEffect: preparedProgram, managedRun, occurrence: {stage: 0, input: 1, task: 1, computeTask: 0}}
    : {preparedProgram, managedRun},
    retireCalls: () => retireCalls, siteCloses: () => siteCloses, metadataCalls,
    allowRetirement() {pendingRetirement = false;}, retireOriginal() {checked(moon.clientProgramInstalledSourceReadRetire(read));}};
}

test('whole Effect preparation retains its second Source read on the first Compute task before a fallible observation', async () => {
  const f = await failedPreparationFixture({effectful: true, pendingRetirement: true});
  await assert.rejects(f.fixture.prepare(f.input), {code: 'InstalledSourceEvidenceFactsUnavailable'});
  assert.deepEqual(f.metadataCalls, {wholeCensus: 0, slot: 1, current: 1});
  assert.equal(f.retireCalls(), 1);
  assert(f.pendingReads.has(f.originalRead));
  assert.throws(() => f.fixture.close(), error => error.cause === 'original-read-still-pending');
  f.allowRetirement();
  f.fixture.close();
  assert(!f.pendingReads.has(f.originalRead));
});

test('whole Effect preparation refuses a substituted Compute task before retaining a read', async () => {
  const f = await failedPreparationFixture({effectful: true});
  await assert.rejects(f.fixture.prepare({...f.input, occurrence: {...f.input.occurrence, computeTask: 1}}),
    {code: 'InstalledSourcePreparationMismatch'});
  assert.equal(f.retireCalls(), 0);
  assert.equal(f.pendingReads.size, 0);
});

test('whole Source failed preparation retires the same unopened read before parent cleanup', async () => {
  const f = await failedPreparationFixture();
  await assert.rejects(f.fixture.prepare(f.input), {code: 'InstalledSourceEvidenceFactsUnavailable'});
  assert.equal(f.retireCalls(), 1);
  f.fixture.close();
  assert.equal(f.retireCalls(), 1);
  assert.equal(f.siteCloses(), 1);
});

test('whole Source failed read retirement remains with the same Source close retry', async () => {
  const f = await failedPreparationFixture({pendingRetirement: true});
  await assert.rejects(f.fixture.prepare(f.input), {code: 'InstalledSourceEvidenceFactsUnavailable'});
  assert.equal(f.retireCalls(), 1);
  assert.throws(() => f.fixture.close(), error => error.cause === 'original-read-still-pending');
  assert.equal(f.siteCloses(), 0);
  f.allowRetirement();
  f.fixture.close();
  assert.equal(f.retireCalls(), 3);
  assert.equal(f.siteCloses(), 1);
});


test('whole Source and Effect identity accept an original CID pair and refuse absence or malformed data', async () => {
  const pair = ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)];
  for (const effectful of [false, true]) {
    const f = await failedPreparationFixture({validFacts: true, identity: pair, effectful});
    const prepared = await f.fixture.prepare(f.input);
    assert.deepEqual(prepared.checkedSource.sourceInput, pair);
    assert(Object.isFrozen(prepared.checkedSource.sourceInput));
    f.fixture.close();
    assert.equal(f.retireCalls(), 1);
    for (const identity of [undefined, {$tag: 0}, {$tag: 1, _0: pair}, [pair[0]],
      [pair[0], 'foreign'], Array(2)]) {
      const refused = await failedPreparationFixture({validFacts: true, identity, effectful});
      await assert.rejects(refused.fixture.prepare(refused.input), {code: 'InstalledSourceProgramMismatch'});
      assert.equal(refused.retireCalls(), 1);
      refused.fixture.close();
    }
  }
});


test('whole Source close cannot return a constructor read retired during authorization await', async () => {
  let resume;
  const authorization = new Promise(resolve => {resume = resolve;});
  const pair = ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)];
  const f = await failedPreparationFixture({validFacts: true, identity: pair, authorization});
  const preparing = f.fixture.prepare(f.input);
  f.fixture.close();
  assert.equal(f.retireCalls(), 1);
  resume({action: 'dispatch'});
  await assert.rejects(preparing, {code: 'InstalledSourceReadUnavailable'});
});


test('whole Source keeps its unstarted read when the actual managed wrapper rejects after prepare', async () => {
  const {bindInstalledManagedSources} = await import('./installed-managed-source.mjs');
  const pair = ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)];
  const f = await failedPreparationFixture({validFacts: true, identity: pair});
  const parent = f.input.managedRun, currentLoss = new Error('OriginalParentNoLongerCurrent');
  const source = {prepare: f.fixture.prepare, close: f.fixture.close,
    managedCaptureCapacity() {}, ledgerCapacity() {assert.fail('No association after lost current');}};
  let observations = 0;
  const view = bindInstalledManagedSources(source, checked => {
    assert.equal(checked, f.input.preparedProgram);
    if (++observations === 2) throw currentLoss;
    return parent;
  });
  await assert.rejects(view.prepare({preparedProgram: f.input.preparedProgram}), error => error === currentLoss);
  assert.throws(() => view.ledgerCapacity({}), /ForeignInstalledManagedSource/);
  view.close();
  assert.equal(f.retireCalls(), 1);
  assert.equal(f.siteCloses(), 1);
});

test('whole Source closes an original prepared read which was never given to a RowRun', async () => {
  const pair = ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)];
  const f = await failedPreparationFixture({validFacts: true, identity: pair});
  const prepared = await f.fixture.prepare(f.input);
  assert.deepEqual(prepared.checkedSource.sourceInput, pair);
  assert.equal(f.retireCalls(), 0);
  f.fixture.close();
  assert.equal(f.retireCalls(), 1);
  assert.equal(f.siteCloses(), 1);
});


test('whole Source transfers its original reference only after the RowRun constructor returns', async () => {
  const pair = ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)];
  for (const fails of [true, false]) {
    const f = await failedPreparationFixture({validFacts: true, identity: pair});
    const preparedSource = await f.fixture.prepare(f.input);
    assert(f.pendingReads.has(f.originalRead));
    const originalFailure = new Error('OriginalRowConstructorFailure');
    const result = {};
    const session = {run: {}, close: () => f.retireOriginal(), async complete({owner}) {
      assert.strictEqual(owner.originalRead, f.originalRead);
      assert.equal(f.pendingReads.has(f.originalRead), false);
      return result;
    }};
    const start = options => {
      assert.equal(options.originalRead, f.originalRead);
      assert(f.pendingReads.has(f.originalRead));
      if (fails) throw originalFailure;
      return session;
    };
    const {open} = createInstalledRowSourceAcquisition({
      prepare: f.fixture.prepare, preparations: f.preparations, sourceAccess: f.sourceAccess,
      currentRead: async () => ({action: 'dispatch'}),
      site: {issueReadGrant() {assert.fail('Original local read cannot issue a credential');}},
      moon: {...f.moon, clientProgramWholeSourceRequestWire: () => ok('{}'),
        clientProgramRowSourceBegin: () => ok(), clientProgramWholeSourceIsListing: () => false},
      cid: () => pair[0],
      resourceTransport: () => ({transferBytes: 1024n, executionBytes: 1024n}),
      limits: {maxPages: 2, maxPageBytes: 512, maxPageRows: 2, maxCaptureRows: 2},
      startInstalledRowRun: start, preparingSourceReads: f.pendingReads, operationBindings: new Map(),
      async readPages({rowRun}) {assert.strictEqual(rowRun.originalRead, f.originalRead);},
    });
    const enter = () => open({...f.input, preparedSource});
    if (fails) {
      await assert.rejects(enter, error => error.cause === originalFailure && error.outcome === 'not_started');
      assert(f.pendingReads.has(f.originalRead));
      f.fixture.close();
      assert.equal(f.retireCalls(), 1);
    } else {
      assert.strictEqual(await enter(), result);
      assert.equal(f.pendingReads.has(f.originalRead), false);
      f.fixture.close();
      assert.equal(f.retireCalls(), 0, 'Source close cannot retire a read already handed to its RowRun');
      session.close();
      assert.equal(f.retireCalls(), 1);
    }
  }
});

test('the scheduled Whole slot returns the physical capture and its original read', async () => {
  const pair = ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)];
  const f = await failedPreparationFixture({validFacts: true, identity: pair});
  const prepared = await f.fixture.prepare(f.input);
  const capture = {};
  let selected = 0;
  let authorized = 0;
  let captured = 0;
  const {openPhysicalCapture} = createInstalledRowSourceAcquisition({
    prepare() {assert.fail('a scheduled slot cannot prepare another query');},
    async prepareOriginal(options) {
      assert.strictEqual(options.managedRun, f.input.managedRun);
      assert.strictEqual(options.preparedProgram, f.input.preparedProgram);
      selected++;
      return prepared;
    },
    preparations: f.preparations,
    sourceAccess: f.sourceAccess,
    currentRead: async () => ({action: 'dispatch'}),
    site: {issueReadGrant() {assert.fail('this original local read cannot issue a credential');}},
    moon: {...f.moon, clientProgramWholeSourceRequestWire: () => ok('{}'),
      clientProgramRowSourceBegin: () => ok(), clientProgramWholeSourceIsListing: () => false},
    cid: () => pair[0],
    resourceTransport: () => ({transferBytes: 1024n, executionBytes: 1024n}),
    limits: {maxPages: 2, maxPageBytes: 512, maxPageRows: 2, maxCaptureRows: 2},
    startInstalledRowRun({originalRead}) {
      assert.strictEqual(originalRead, f.originalRead);
      return {
        run: {},
        close: () => f.retireOriginal(),
        complete() {assert.fail('the scheduled Work owns logical completion');},
        async finishCapture({owner}) {
          assert.strictEqual(owner.originalRead, f.originalRead);
          assert.equal(f.pendingReads.has(originalRead), false);
          captured++;
          return capture;
        },
      };
    },
    preparingSourceReads: f.pendingReads,
    operationBindings: new Map(),
    async readPages({rowRun, verifyRead}) {
      assert.strictEqual(rowRun.originalRead, f.originalRead);
      await verifyRead();
    },
  });
  const opened = await openPhysicalCapture({...f.input, current() {authorized++; return true;}});
  assert.strictEqual(opened.capture, capture);
  assert.equal(selected, 1);
  assert.equal(authorized, 2);
  assert.equal(captured, 1);
  assert.equal(f.retireCalls(), 0);
  opened.close();
  assert.equal(f.retireCalls(), 1);
});
