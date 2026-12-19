import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledRowSource} from './installed-row-source.mjs';
import {AcquisitionOpenError} from '../host-common/acquisition-outcome.mjs';
import {runtimeTupleFromFields} from '../host-common/compiler-binding.generated.mjs';

// Explicit Core/physical ports exercise the actual installed adapter. They do
// not supply a nominal Common admission or qualify an installed filesystem Run.
const ok = value => ({$tag: 1, _0: value});
async function fixture({failCurrent = false, failReader = false, transport, effect = false, generic = false, failGenericFinish = false, failPlan = false, selectedRows, capacityObserved, publicationBounds, identityResponse = false, mutateResponse, afterEncoded, failRaw = false,
  inputCoordinates = () => [0, 0, 0, 1]} = {}) {
  const preparedProgram = effect ? undefined : {}, preparedEffect = effect ? {} : undefined;
  const keyedAcquisition = {}, request = {}, declaration = {}, ledger = {}, managedRun = {};
  const duplicate = {}, originalRequests = [request, duplicate], lookup = {};
  let planned = 0, planReady = false, responseRetained = false, accepted = 0, physicalRequest = request;
  const planFailure = new Error('original-request-plan');
  const original = {}, acquisition = {}, run = {}, capture = {}, calls = [], authorizedSubjects = [];
  const expectedTransfer = Object.getOwnPropertyDescriptor(transport ?? {}, 'transferBytes')?.value ?? 2048n;
  const expectedExecution = Object.getOwnPropertyDescriptor(transport ?? {}, 'executionBytes')?.value ?? 1024n;
  const currentFailure = new Error('original-current'), readerFailure = new Error('original-reader');
  const activation = {}, activationRecord = {}, rawOriginal = {};
  let responsePending = false, rawReleased = !failRaw, observedBody, decodedBody;
  const responseRows = [{content: 'original'}];
  let pendingTicket, cleanupConfirmed, physicalAcknowledged = !failReader, finished = false;
  const physicalRecovery = Object.freeze({close() {calls.push('physical-stop');},
    cleanup() {calls.push('physical-cleanup'); return physicalAcknowledged;},
    cleanupPending: () => !physicalAcknowledged});
  const facts = ['local:contents', 'source', 'schema', 'policy', 'classification', 'view'];
  const moon = {
    clientProgramMatchesRequestIdentity: () => true,
    clientProgramEffectRequestScope: () => ({}),
    clientProgramKeyedAcquisitionMatchesEffectProgram: () => true,
    clientProgramKeyedAcquisitionMatchesProgram: () => true,
    clientProgramRowContentReferenceIssuer: (_resource, content) => content,
    clientProgramKeyedRowPrepareCapacity: (...args) => {
      capacityObserved?.(args.at(-1)); return ok({});
    },
    clientProgramKeyedAcquisitionSourceEvidenceFacts: () => ok(facts),
    clientProgramKeyedAcquisitionInputCoordinates: inputCoordinates,
    clientProgramKeyedAcquisitionCoordinates: () => [0, 0, 1],
    clientProgramKeyedRowCapacityTarget: () => ok(['contents', 'content']),
    clientRequestProgramCid: () => 'sha256:' + 'a'.repeat(64),
    clientRequestParametersCid: () => 'sha256:' + 'b'.repeat(64),
    clientProgramInstalledKeyedSourceReadCheckCurrent(value) {
      assert.strictEqual(value, original); calls.push('current');
      return failCurrent ? {$tag: 0, _0: currentFailure} : ok(undefined);
    },
    clientProgramInstalledKeyedSourceReadAcquisition(value) {assert.strictEqual(value, original); return ok(acquisition);},
    clientProgramInstalledKeyedSourceReadCheckLedger(value, actual) {
      assert.strictEqual(value, original); assert.strictEqual(actual, ledger); return ok(undefined);
    },
    clientProgramInstalledKeyedSourceReadStartRows(value, selected, nonce, stopped, transfer, execution, confirmed) {
      assert.strictEqual(value, original); assert.strictEqual(selected, acquisition);
      assert.equal(transfer, expectedTransfer);
      assert.equal(execution, expectedExecution);
      cleanupConfirmed = confirmed; calls.push('start'); return ok(run);
    },
    clientProgramInstalledKeyedSourceReadRetire(value) {assert.strictEqual(value, original); calls.push('retire'); return ok(undefined);},
    clientProgramKeyedRowTarget: () => ok(['contents', 'content']),
    clientProgramKeyedRequestWire: () => ok('{}'),
    clientProgramKeyedSourceResponseEncoding: () => identityResponse ? 'typed_json_row_array' : undefined,
    clientProgramKeyedRowBegin: () => ok(undefined),
    clientProgramKeyedRequestObserveAttempt: () => ok(undefined),
    clientProgramKeyedRequestRemainingMs: () => ok(10000n),
    clientProgramRowSourceChargePage(value, bytes) {
      assert.strictEqual(value, run); assert.ok(bytes instanceof Uint8Array);
      assert.equal(pendingTicket, undefined, 'consume the prior actual byte ticket before another charge');
      pendingTicket = {}; calls.push('charge'); return ok(pendingTicket);
    },
    clientProgramRowSourceConsumeObservationCharge(value, ticket) {
      assert.strictEqual(value, run); assert.strictEqual(ticket, pendingTicket);
      pendingTicket = undefined; calls.push('consume-original-bytes'); return ok(undefined);
    },
    clientProgramKeyedResponseObserve: () => ok(undefined),
    clientProgramKeyedRowBeginChargedPage(value, ticket, bytes) {
      assert.strictEqual(value, run); assert.strictEqual(ticket, pendingTicket);
      decodedBody = bytes; afterEncoded?.(bytes);
      pendingTicket = undefined; return ok(undefined);
    },
    clientProgramKeyedRowAdvancePage: () => ok([1, 1]),
    clientProgramRowSourceFinish() {finished = true; return ok(undefined);},
    clientProgramRowSourceAttempt: () => 'attempt',
    clientProgramKeyedRowRetain: () => ok(capture),
    clientProgramKeyedRequestFinishIO: () => ok(undefined),
    clientProgramKeyedRequestFailIO() {calls.push('fail-io');},
    clientProgramKeyedLeftReadRows: () => 2,
    clientProgramKeyedLeftMatchesAcquisition: () => true,
    clientProgramKeyedLookupStart: () => ok(lookup),
    clientProgramKeyedLookupNextRead(value, _quantum, _bytes, nodes) {
      assert.strictEqual(value, lookup);
      const turn = (code, original, index = -1) => ok(runtimeTupleFromFields([code, original, index, undefined]));
      if (effect && !generic) {
        if (planned < 2) {
          calls.push(`prepare-request-${planned++}`, 'plan-retain');
          return turn(2);
        }
        if (!planReady) {
          publicationBounds?.(nodes);
          calls.push('plan-finish');
          if (failPlan) throw planFailure;
          planReady = true;
        }
      }
      if (accepted === 2) return turn(0);
      const row = selectedRows?.[accepted] ?? accepted;
      if (planReady) calls.push(`next-original-row-${row}`, `borrow-request-${row}`);
      else calls.push(`prepare-request-${row}`);
      const original = originalRequests[row];
      const index = selectedRows === undefined && original === duplicate && responseRetained ? 0 : -1;
      return turn(3, original, index);
    },
    clientProgramKeyedLookupAcceptCapture(value, selected, original, actual) {
      assert.strictEqual(value, lookup); assert.strictEqual(original, physicalRequest);
      assert.strictEqual(actual, capture); responseRetained = true; accepted++; return ok(undefined);
    },
    clientProgramKeyedLookupAdvance: () => ok(true),
    clientProgramKeyedLookupReuse(value, original, index) {
      assert.strictEqual(value, lookup); assert.strictEqual(original, duplicate); assert.equal(index, 0);
      calls.push('reuse-original-response'); accepted++; return ok(undefined);
    },
    clientProgramKeyedLookupPublicationInput(value) {
      assert.strictEqual(value, lookup); assert.equal(responseRetained, true);
      calls.push('retain-original-right-body'); return ok({});
    },
    clientProgramKeyedLookupStop() {calls.push('lookup-stop');},
    clientProgramKeyedLookupCleanup() {calls.push('lookup-cleanup'); return ok(true);},

    clientProgramRowSourceCloseAccounted() {
      if (!cleanupConfirmed()) return {$tag: 0, _0: new Error('physical-pending')};
      calls.push('row-close'); return ok(undefined);
    },
    clientProgramRowSourceCaptureCleanup: () => ok(true),
    clientProgramRowSourceCaptureCleanupAdvance: () => ok(true),
  };
  const adapter = await createInstalledRowSource({moon, declaration,
    declared: {views: [{source_ref: facts[0], resource: 'contents'}]},
    environmentWire: '{}', connectorId: 'local', connectorRegistration: 'local', connectorRevision: 'local/0.1',
    bindingCid: 'sha256:' + 'c'.repeat(64), readOperation: 'read',
    site: {connection: 'local', issueReadGrant() {
      if (effect && !generic) assert.equal(planReady, true, 'All Native original requests precede the first grant');
      calls.push('grant'); return {};}, close() {}},
    authorization: {authorize: async (_kind, _scope, {subjectCid}) => {
      authorizedSubjects.push(subjectCid);
      if (responsePending) { responsePending = false; mutateResponse?.(responseRows); }
      return {action: 'dispatch'};
    }, context: {contextCid: 'context'}},
    physicalTarget: () => ({root: 'original'}),
    limits: {maxPages: 2, maxPageBytes: 1024, maxPageRows: 4, maxCaptureRows: 4},
    originalKeyedTransport: transport,
    prepareKeyedSourceRead(args) {
      assert.strictEqual(args.checkedOwner, preparedEffect ?? preparedProgram); assert.strictEqual(args.keyedAcquisition, keyedAcquisition);
      if (selectedRows === undefined) assert.strictEqual(args.request, request);
      else assert(originalRequests.includes(args.request));
      physicalRequest = args.request;
      assert.strictEqual(args.declaration, declaration);
      calls.push('prepare-original'); return original;
    },
    async closeKeyedSourceRead(value) {
      assert.strictEqual(value, original); calls.push('close-original');
      return {pending: !physicalAcknowledged};
    },
    async readPages(options) {
      assert.strictEqual(options.rowRun.originalKeyedRead, original);
      assert.strictEqual(options.rowRun.run, run);
      await options.beginRequest(new Uint8Array([1]));
      if (failReader) throw new AcquisitionOpenError(readerFailure, 'unknown', physicalRecovery);
      const rawBytes = new Uint8Array([2, 3]);
      await options.captureContent?.({bytes: rawBytes, mediaType: 'text/plain', contentCid: 'content'});
      const rawCharge = options.chargePage(rawBytes);
      if (!identityResponse) await options.retainRawResponse?.(rawBytes);
      calls.push('decode-page');
      options.consumeObservation(rawCharge);
      responsePending = true;
      try { await options.consumePage(responseRows); }
      catch (cause) { if (identityResponse) throw new AcquisitionOpenError(cause, 'stopped'); throw cause; }
    }});
  const selected = await adapter.prepareKeyed({preparedProgram, preparedEffect, keyedAcquisition, requestIdentity: {}});
  const publication = {
    ...(generic ? {protocol: 'generic-source'} : {}),
    initialize(value) {assert.strictEqual(value, lookup); calls.push('plan-start');},
    activate(value, selected) {
      assert.strictEqual(value, lookup); assert.strictEqual(selected, physicalRequest);
      assert.equal(generic, false, 'Generic content_ref has no Native activation');
      calls.push('journal-activation'); return {activation, record:activationRecord};
    },
    responseBackingReleased() { return rawReleased; },
    async retainRawResponse(value, selected, attempt, bytes) {
      assert.strictEqual(value, lookup); assert.strictEqual(selected, physicalRequest);
      assert.strictEqual(attempt.activation, activation); assert.strictEqual(attempt.record, activationRecord);
      if (identityResponse) {
        assert(bytes instanceof Uint8Array); observedBody = bytes;
        assert.equal(bytes.buffer.byteLength, bytes.byteLength, 'exact response backing survives pending raw custody');
        if (failRaw) throw new Error('original-raw-commit');
      } else assert.deepEqual(bytes, new Uint8Array([2,3]));
      calls.push('raw-store'); return rawOriginal;
    },
    adopt(value, selected, attempt, actualCapture, raw) {
      assert.strictEqual(value, lookup); assert.strictEqual(selected, physicalRequest);
      assert.strictEqual(attempt.activation, activation); assert.strictEqual(actualCapture, capture);
      assert.strictEqual(raw, rawOriginal); calls.push('journal-page');
    },
    finishInput(value) {
      assert.strictEqual(value, lookup); assert.equal(responseRetained, true);
      calls.push('retain-original-right-body');
      if (failGenericFinish) throw planFailure;
      return {};
    },
  };
  return {calls, publication, capture, facts, keyedAcquisition, authorizedSubjects,
    get rawBody() {return observedBody;}, get decodedBody() {return decodedBody;},
    backingStopped: () => cleanupConfirmed(), releaseRaw() { observedBody = undefined; rawReleased = true; },
    currentFailure, readerFailure, planFailure, get finished() {return finished;},
    acknowledgePhysical() {physicalAcknowledged = true;},
    capacity: options => adapter.keyedLedgerCapacity(keyedAcquisition, options),
    openFixed: async (originalSite, keyedContent) => {
      const {prepared: preparedKeyed} = await adapter.prepareKeyed({preparedProgram, keyedAcquisition,
        requestIdentity: {}, sourceFacts: originalSite.sourceFacts});
      return adapter.openKeyed({preparedProgram, keyedAcquisition, request, ledger,
        preparedKeyed, originalSite, keyedContent});
    },
    open: (originalSite, keyedContent) => adapter.openKeyed({preparedProgram, keyedAcquisition, request, ledger,
      preparedKeyed: selected.prepared, originalSite, keyedContent}),
    openLookup: (limits = {}) => adapter.openKeyedLookup({preparedEffect, managedRun, publication, keyedAcquisition, left: {}, ledger,
      preparedKeyed: selected.prepared, ...limits})};
}

test('installed keyed native transport keeps its full captured workspace beside page limits', async () => {
  const transport = {transferBytes: 65536n, executionBytes: 131072n};
  const f = await fixture({transport});
  assert.equal(f.capacity().transferBytes, 65536n);
  assert.equal(f.capacity().executionBytes, 131072n);
  transport.transferBytes = 1n; transport.executionBytes = 1n;
  const acquired = await f.open(); await acquired.close();
  assert.equal(f.capacity().executionBytes, 131072n);
});

test('installed keyed transport rejects accessor or out-of-range limits before acquisition', async () => {
  let getters = 0;
  await assert.rejects(fixture({transport: {get transferBytes() {getters++; return 1n;}, executionBytes: 1n}}),
    {code: 'InvalidInstalledKeyedTransportLimits'});
  await assert.rejects(fixture({transport: {transferBytes: 1n, executionBytes: 9223372036854775808n}}),
    {code: 'InvalidInstalledKeyedTransportLimits'});
  assert.equal(getters, 0);
});

test('installed keyed original drives its same RowRun and consumes native bytes before encoded rows', async () => {
  const f = await fixture(), acquired = await f.open();
  assert.equal(f.finished, true);
  assert.ok(f.calls.indexOf('consume-original-bytes') < f.calls.lastIndexOf('charge'));
  await acquired.close(); await acquired.close();
  assert.equal(f.calls.filter(name => name === 'prepare-original').length, 1);
  assert.equal(f.calls.filter(name => name === 'close-original').length, 1);
});

test('fixed Site borrows the original keyed request and stops reuse after the Run loses authority', async () => {
  const f = await fixture();
  let current = true;
  const originalSite = {
    source: f.facts[0],
    current: () => current,
    sourceFacts(acquisition) {
      assert.strictEqual(acquisition, f.keyedAcquisition);
      return ok(f.facts);
    },
  };
  let captureAuthority;
  const acquired = await f.openFixed(originalSite, {
    referenceIssuer: {},
    capture({bytes, keyedAcquisition, readSubjectCid}) {
      assert.deepEqual(bytes, new Uint8Array([2, 3]));
      assert.strictEqual(keyedAcquisition, f.keyedAcquisition);
      captureAuthority = readSubjectCid;
    },
  });
  assert.strictEqual(acquired.originalCapture, f.capture);
  assert.match(captureAuthority, /^sha256:[a-f0-9]{64}$/u);
  assert.equal(f.authorizedSubjects.at(-1), captureAuthority);
  assert.equal(f.calls.filter(name => name === 'grant').length, 1);
  current = false;
  await assert.rejects(acquired.verifyRead(), {code: 'InstalledSourceAuthorityChanged'});
  await acquired.close();
  assert.equal(f.calls.filter(name => name === 'close-original').length, 1);

  await assert.rejects(f.open({...originalSite, current: () => true, source: 'local:other'}),
    error => error.outcome === 'not_started' && error.cause?.code === 'InstalledSourceEvidenceFactsUnavailable');
  assert.equal(f.calls.filter(name => name === 'grant').length, 1);
});

test('installed keyed preparation refuses absent or invalid acquisition coordinates', async () => {
  for (const value of [undefined, ok([0, 0, 0, 1]), [0, 0, 0], [0, 0, 0, 1, 2],
    [0, 0, , 1], [0, 0, -1, 1], [0, 0, 0.5, 1], [0, 0, Number.MAX_SAFE_INTEGER + 1, 1],
    [0, 0, '0', 1]]) {
    await assert.rejects(fixture({inputCoordinates: () => value}), {code: 'InvalidAcquisitionOccurrence'});
  }
});

test('installed keyed current refusal closes its original before any grant or physical start', async () => {
  const f = await fixture({failCurrent: true});
  await assert.rejects(f.open(), error => error.cause?.cause === f.currentFailure && error.outcome === 'not_started');
  assert.equal(f.calls.includes('grant'), false);
  assert.equal(f.calls.includes('start'), false);
  assert.equal(f.calls.filter(name => name === 'close-original').length, 1);
});

test('installed keyed failure retains the same physical recovery before Core and parent retirement', async () => {
  const f = await fixture({failReader: true});
  let originalFailure;
  try {await f.open();} catch (error) {originalFailure = error;}
  assert.strictEqual(originalFailure.cause.cause, f.readerFailure);
  assert.equal(originalFailure.outcome, 'unknown');
  assert.equal(originalFailure.recovery.cleanupPending(), true);
  assert.equal(f.calls.includes('close-original'), false);
  assert.equal(await originalFailure.recovery.cleanup(), false);
  f.acknowledgePhysical();
  assert.equal(await originalFailure.recovery.cleanup(), true);
  assert.equal(originalFailure.recovery.cleanupPending(), false);
  assert.equal(f.calls.filter(name => name === 'prepare-original').length, 1);
  assert.ok(f.calls.indexOf('physical-cleanup') < f.calls.indexOf('retire'));
  assert.ok(f.calls.indexOf('retire') < f.calls.indexOf('close-original'));
});


// These explicit Core/physical ports establish caller ordering and original
// forwarding only. They are not complete protocol or normal Model admission.
test('canonical Effect lookup retains every original request before the first physical grant', async () => {
  const f = await fixture({effect: true}), acquired = await f.openLookup();
  assert.equal(f.calls.filter(name => name.startsWith('prepare-request-')).length, 2);
  assert.equal(f.calls.filter(name => name === 'plan-retain').length, 2);
  assert.ok(f.calls.indexOf('plan-finish') < f.calls.indexOf('grant'));
  assert.ok(f.calls.indexOf('journal-activation') < f.calls.indexOf('raw-store'));
  assert.ok(f.calls.indexOf('raw-store') < f.calls.indexOf('decode-page'));
  assert.ok(f.calls.indexOf('decode-page') < f.calls.indexOf('journal-page'));
  assert.ok(f.calls.indexOf('journal-page') < f.calls.indexOf('retain-original-right-body'));
  assert.equal(f.calls.filter(name => name === 'grant').length, 1);
  assert.equal(f.calls.filter(name => name === 'reuse-original-response').length, 1);
  assert.equal(f.calls.filter(name => name === 'retain-original-right-body').length, 1);
  await acquired.close();
  assert.equal(f.calls.filter(name => name === 'lookup-cleanup').length, 1);
  assert.equal(f.calls.filter(name => name === 'close-original').length, 1);
});

test('canonical Effect request metadata failure retains its primary and dispatches no read', async () => {
  const f = await fixture({effect: true, failPlan: true});
  await assert.rejects(f.openLookup(), error => error.cause === f.planFailure && error.outcome === 'not_started');
  assert.equal(f.calls.includes('grant'), false);
  assert.equal(f.calls.includes('start'), false);
  assert.equal(f.calls.filter(name => name === 'lookup-cleanup').length, 1);
});


test('canonical Effect lookup borrows the original row selected by Core rather than loop position', async () => {
  // Explicit scheduling/Core/physical ports exercise only the real adapter's
  // forwarding. This does not issue a genuine canonical Common schedule.
  const f = await fixture({effect: true, selectedRows: [1, 0]});
  const acquired = await f.openLookup();
  assert.deepEqual(f.calls.filter(name => name.startsWith('borrow-request-')),
    ['borrow-request-1', 'borrow-request-0']);
  assert.deepEqual(f.calls.filter(name => name.startsWith('prepare-request-')),
    ['prepare-request-0', 'prepare-request-1']);
  assert.equal(f.calls.filter(name => name === 'grant').length, 2);
  assert.equal(f.calls.filter(name => name === 'journal-activation').length, 2);
  assert.equal(f.calls.filter(name => name === 'reuse-original-response').length, 0);
  await acquired.close();
});


test('generic Effect keyed capture retains the actual right body without Native transport history', async () => {
  const f = await fixture({effect: true, generic: true});
  const lookup = await f.openLookup();
  assert.equal(f.calls.filter(value => value === 'grant').length, 1);
  assert.equal(f.calls.filter(value => value === 'reuse-original-response').length, 1);
  assert.equal(f.calls.filter(value => value === 'retain-original-right-body').length, 1);
  for (const name of ['plan-retain', 'plan-finish', 'journal-activation', 'raw-store', 'journal-page']) {
    assert.equal(f.calls.includes(name), false, name);
  }
  assert.equal(lookup.cleanupPending(), true);
  await lookup.close();
  assert.equal(lookup.cleanupPending(), false);
});

test('generic Effect keyed completion failure keeps its original error and closes actual children', async () => {
  const f = await fixture({effect: true, generic: true, failGenericFinish: true});
  await assert.rejects(f.openLookup, error => error.cause === f.planFailure || error === f.planFailure);
  assert.equal(f.calls.filter(value => value === 'grant').length, 1);
  assert.equal(f.calls.filter(value => value === 'retain-original-right-body').length, 1);
  assert(f.calls.includes('row-close'));
  assert(f.calls.includes('lookup-cleanup'));
  assert.equal(f.calls.includes('journal-activation'), false);
});


test('Source work selector preserves standalone and explicit tighter work and node limits', async () => {
  const observed = [], nodes = [], f = await fixture({effect: true,
    capacityObserved: value => observed.push(value), publicationBounds: value => nodes.push(value)});
  for (const [options, work, nodes] of [
    [undefined, 1000000, 1000000],
    [{originalWork: 2718281}, 2718281, 1000000],
    [{originalWork: 2718281, maxWork: 7}, 7, 7],
    [{originalWork: 19, maxWork: 23}, 19, 23],
  ]) {
    const capacity = f.capacity(options);
    assert.equal(capacity.maxWork, work); assert.equal(capacity.maxNodes, nodes);
    assert.equal(observed.at(-1), work);
  }
  const count = observed.length;
  for (const value of [0, -1, 1.5, 2147483648, NaN]) {
    assert.throws(() => f.capacity({originalWork: value}), {code: 'InstalledKeyedLookupLimits'});
    assert.throws(() => f.capacity({maxWork: value}), {code: 'InstalledKeyedLookupLimits'});
  }
  assert.equal(observed.length, count);
  const lookup = await f.openLookup({maxWork: 2718281, maxNodes: 7});
  assert.deepEqual(nodes, [7]);
  await lookup.close();
});


test('installed identity response encodes after awaited mutation and passes the same exact raw bytes to decode', async () => {
  const f = await fixture({effect: true, identityResponse: true,
    mutateResponse(rows) {rows[0].content = 'mutated😀';}});
  const acquired = await f.openLookup();
  assert.deepEqual(JSON.parse(f.rawBody), [{content: 'mutated😀'}]);
  assert.strictEqual(f.rawBody, f.decodedBody);
  await acquired.close();
});

test('installed identity response refuses an accessor introduced by awaited current checking without invoking it', async () => {
  let called = 0;
  const f = await fixture({effect: true, identityResponse: true,
    mutateResponse(rows) {Object.defineProperty(rows[0], 'content', {enumerable: true, get() {called++;return 'wrong';}});}});
  await assert.rejects(f.openLookup());
  assert.equal(called, 0); assert.equal(f.calls.includes('raw-store'), false);
  assert.equal(f.calls.includes('journal-page'), false);
});

test('installed identity response retains original RowRun credit through failed raw commit until byte-holder release', async () => {
  const f = await fixture({effect: true, identityResponse: true, failRaw: true});
  let failed;
  await assert.rejects(f.openLookup(), error => {failed = error;return true;});
  assert.equal(f.backingStopped(), false);
  assert.equal(f.calls.includes('row-close'), false);
  assert.equal(f.calls.includes('journal-page'), false);
  assert(failed.recovery);
  f.releaseRaw();
  assert.equal(await failed.recovery.cleanup(), true);
  assert.equal(f.backingStopped(), true);
});
