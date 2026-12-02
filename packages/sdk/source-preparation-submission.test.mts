import assert from 'node:assert/strict';
import test from 'node:test';
import {connectInProcess, getSubmissionInput, getSubmissionOutcome,
  type Client, type ClientError} from './index.mjs';
import type {InProcessHostPort, InProcessHostRequest} from './host-port.mjs';
import type {ClientHostOperation} from '@actql/client-wire';
import {sourcePreparationPort, type captureSourcePreparation} from './internal/private-source-preparation.mjs';

type Protocol = NonNullable<ReturnType<typeof captureSourcePreparation>>;
type Receiver = {-readonly [Key in keyof Protocol]?: (...args: Parameters<Protocol[Key]>) => unknown};
type PrivatePort = InProcessHostPort & {[sourcePreparationPort]: Receiver};
type Perform = (operation: ClientHostOperation, packet: InProcessHostRequest) => unknown;
type SourceOptions = Parameters<Client['startSource']>[1];
type RawStartSource = (text: string) => ReturnType<Client['startSource']>;
type CapturedInput = {rows: {values: unknown[]}[]};
type CapturedParameters = {n: number; options: {labels: string[]}};
type CapturedBody = {input: unknown; parameters: CapturedParameters};

function required<T>(value: T | undefined): T {
  assert.notEqual(value, undefined);
  return value!;
}

function rawBody(value: unknown): CapturedBody {
  assert.ok(value !== null && typeof value === 'object');
  return value as CapturedBody;
}
import {freezeInput} from './internal/data.mjs';
import {submissionEpoch, originalSubmission, readySubmissionAttempt} from './submission-fixture.mjs';

// Explicit Source receiver/Host doubles; these tests do not issue operational
// capacity. The real installed owner must authenticate every original receipt.
const cid = (value: string) => 'sha256:' + value.repeat(64);
const admission = {ref: {namespaceId: 'source-receiver', authorityScopeCid: cid('a'),
  runDefinitionCid: cid('b')}, durability: 'volatile', revision: 0};
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'volatile', scopeRef: 'source-receiver', capabilities: ['aql-document'],
  submissionEpoch, limits: {maxReadWireBytes: 256, maxRowWireBytes: 128,
    maxRowRetainedValueBytes: 512, maxRetainedValueBytes: 1024,
    maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 1024}};

async function fixture(receiver: Receiver, perform: Perform) {
  // Explicit metadata-only Source double; no canonical-identity proof or
  // operational supplier is inferred from this synthetic response.
  const port: PrivatePort = {[sourcePreparationPort]: receiver, async perform(operation, packet) {
    if (operation === 'connect') return profile;
    return perform(operation, packet);
  }};
  const client = await connectInProcess({mode: 'local', owner: 'local'}, port);
  return {client, port};
}

test('selected Local Source rejects incomplete required methods before connect or caller access', async () => {
  for (const method of ['captureSourceSnapshot', 'assertSourceSnapshotCurrent', 'publishSourceSnapshot']) {
    for (const form of ['missing', 'inherited', 'accessor', 'undefined', 'nonfunction']) {
      let reads = 0, connects = 0, entries = 0;
      const receiver: Record<string, unknown> = {
        beforeSourceSnapshot() {entries++; return {};},
        captureSourceSnapshot(_receipt: unknown, value: unknown,
          snapshot: Parameters<Protocol['captureSourceSnapshot']>[2]) {entries++; return snapshot(value);},
        assertSourceSnapshotCurrent() {entries++;},
        bindSourceSnapshot() {entries++;}, publishSourceSnapshot() {entries++;},
        bindSourceRequest() {entries++;}, finishSourceProducer() {entries++;},
        intentCid() {entries++; return cid('d');},
      };
      if (form === 'missing' || form === 'inherited') delete receiver[method];
      if (form === 'inherited') Object.setPrototypeOf(receiver, {[method]() {entries++;}});
      if (form === 'accessor') Object.defineProperty(receiver, method,
        {get() {reads++; assert.fail('RequiredMethodGetterMustNotRun');}});
      if (form === 'undefined') receiver[method] = undefined;
      if (form === 'nonfunction') receiver[method] = {};
      const port = {
        [sourcePreparationPort]: receiver,
        async perform(operation: ClientHostOperation) {assert.equal(operation, 'connect'); connects++; return profile;},
      };
      const observed = await connectInProcess({mode: 'local', owner: 'local'}, port)
        .then(client => ({client}), (error: ClientError) => ({error}));
      if ('client' in observed) await observed.client.close();
      assert.equal('error' in observed ? observed.error.code : undefined, 'NodeSourceManagedAdmissionUnavailable', `${method}:${form}`);
      assert.equal(connects, 0); assert.equal(reads, 0); assert.equal(entries, 0);
    }
  }
});

test('closed selected Source queries reject locally without touching the retired Host receiver', async () => {
  let hostCalls = 0, sends = 0;
  const retired = () => {
    hostCalls++;
    throw Object.assign(new Error('ClientHostClosing'), {code: 'ClientHostClosing'});
  };
  const {client} = await fixture({
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot: retired,
    beforeSourceQuery: retired, bindSourceSnapshot: retired,
    bindSourceRequest: retired, finishSourceProducer: retired,
    intentCid: retired, beforeResultRead: retired, assertResultReadCurrent: retired},
  () => {sends++; assert.fail('ClosedClientMustNotSend');});
  await client.close();
  const notSent = (error: unknown) => {
    assert.ok(error instanceof Error && 'code' in error);
    assert.equal(error.code, 'SubmissionNotSent');
    const cause = error.cause;
    assert.ok(cause !== null && typeof cause === 'object' && 'code' in cause);
    assert.equal(cause.code, 'ClientClosed');
    return true;
  };
  await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql'}), notSent);
  for (const format of ['sql', 'aql'] as const) {
    for (const collection of [undefined, 'all', 'one', 'scalar'] as const) {
      const query = client[format]('SELECT 1 AS n');
      await assert.rejects(collection === undefined ? query : query[collection](), notSent);
    }
  }
  assert.equal(hostCalls, 0);
  assert.equal(sends, 0);
});

test('Source refusal precedes every original option access and sends nothing', async t => {
  let reads = 0, sends = 0;
  const original = Object.assign(new Error('Unavailable'), {code: 'NodeSourceManagedAdmissionUnavailable'});
  const options = new Proxy({}, {get() {reads++; throw new Error('ReadBeforeAdmission');},
    ownKeys() {reads++; throw new Error('EnumeratedBeforeAdmission');}});
  const {client} = await fixture({
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot(kind, input, supplied) {
    assert.equal(kind, 'aql'); assert.equal(input, 'original'); assert.equal(supplied, options);
    throw original;
  }, bindSourceSnapshot() {assert.fail('NoSnapshot');},
  bindSourceRequest() {assert.fail('NoPacket');}, finishSourceProducer() {assert.fail('NoReceipt');}},
  () => {sends++;});
  t.after(() => client.close());
  await assert.rejects(client.startSource('original', options as SourceOptions), error => error === original);
  assert.equal(reads, 0); assert.equal(sends, 0);
});

test('selected Source observes omitted options before the SDK creates its default', async t => {
  const original = Object.freeze(new Error('OriginalAdmissionRefusal'));
  const observed: {kind: unknown; input: unknown; options: unknown}[] = [];
  let sends = 0;
  const {client} = await fixture({
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot(kind, input, options) {
    observed.push({kind, input, options}); throw original;
  }, bindSourceSnapshot() {assert.fail('NoSnapshot');},
  bindSourceRequest() {assert.fail('NoPacket');}, finishSourceProducer() {assert.fail('NoReceipt');}},
  () => {sends++;});
  t.after(() => client.close());
  const program = Object.freeze({version: 'actql/0.1'});
  await assert.rejects((client.startSource as RawStartSource)('original'), error => error === original);
  await assert.rejects(client.start(program), error => error === original);
  assert.deepEqual(observed, [{kind: 'aql', input: 'original', options: undefined},
    {kind: 'program', input: program, options: undefined}]);
  assert.equal(sends, 0);
});

test('unselected omitted options retain the existing document refusals', async t => {
  let sends = 0;
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {
    async perform(operation) {
      if (operation === 'connect') return profile;
      sends++; assert.fail('NoInvalidDocumentSend');
    },
  });
  t.after(() => client.close());
  await assert.rejects((client.startSource as RawStartSource)('original'), {code: 'InvalidAqlDocument'});
  await assert.rejects(client.start(null as unknown as Record<string, unknown>), {code: 'InvalidProgramDocument'});
  assert.equal(sends, 0);
});

test('one original receipt binds the synchronous frozen snapshot and exact transport packet', async t => {
  const receipt = {}, parameters = {n: 1}, order: unknown[] = [];
  const options = {format: 'sql' as const, parameters, submissionRef: originalSubmission('source-original')};
  let body: CapturedBody | undefined, packet: CapturedBody | undefined;
  const receiver: Receiver = {
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot(kind, text, originalOptions) {
      order.push('before'); assert.equal(kind, 'aql'); assert.equal(text, 'SELECT @n AS n');
      assert.equal(originalOptions, options); return receipt;
    },
    bindSourceSnapshot(original, value) {
      order.push('snapshot'); assert.equal(original, receipt); body = rawBody(value);
      assert.equal(Object.isFrozen(body), true); assert.equal(Object.isFrozen(body.parameters), true);
      assert.equal(body.parameters.n, 1);
    },
    bindSourceRequest(original, snapshot, value) {
      order.push('packet'); assert.equal(original, receipt); assert.equal(snapshot, body);
      packet = rawBody(value); assert.equal(packet.parameters.n, 1);
    },
    finishSourceProducer(original, terminal) {
      order.push('finish'); assert.equal(original, receipt); assert.equal(terminal, 'returned');
    },
  };
  const {client, port} = await fixture(receiver, (operation, value) => {
    order.push('perform'); assert.equal(operation, 'submit-intent'); assert.equal(value, packet);
    return readySubmissionAttempt(value, admission);
  });
  t.after(() => client.close());
  const pending = client.startSource('SELECT @n AS n', options);
  assert.deepEqual(order, ['before', 'snapshot']);
  parameters.n = 2;
  port[sourcePreparationPort] = {};
  const execution = await pending;
  assert.deepEqual(order, ['before', 'snapshot', 'packet', 'perform', 'finish']);
  assert.equal((required(getSubmissionInput(pending)).parameters as CapturedParameters).n, 1);
  assert.equal(getSubmissionOutcome(execution)?.kind, 'ready');
  assert.deepEqual(execution.ref, admission.ref);
  assert.equal(Object.getOwnPropertySymbols(required(packet)).length, 0);
  assert.equal(Object.hasOwn(required(packet), 'sourceProducer'), false);
});

test('submission wrapper shares SDK frozen input without a second deep traversal', async t => {
  const receipt = {}, visits = new Map<object, number>();
  const input = Object.freeze({rows: Array.from({length: 1000}, (_, id) =>
    ({id, values: [null, 'e\u0301', id]}))});
  const parameters = {options: {labels: ['\r\n', 'é']}};
  const consentRefs = ['original-consent'];
  let body: CapturedBody | undefined, sends = 0;
  const remember = (value: unknown): void => {
    if (value === null || typeof value !== 'object') return;
    visits.set(value, 0);
    for (const key of Object.keys(value)) remember((value as Record<string, unknown>)[key]);
  };
  const receiver: Receiver = {
    beforeSourceSnapshot() {return receipt;},
    assertSourceSnapshotCurrent(original) {assert.strictEqual(original, receipt);},
    captureSourceSnapshot(original, value, snapshot) {
      assert.strictEqual(original, receipt);
      const captured = snapshot(value);
      const capturedBody = rawBody(captured);
      remember(capturedBody.input); remember(capturedBody.parameters);
      return captured;
    },
    bindSourceSnapshot(original, value) {assert.strictEqual(original, receipt); body = rawBody(value);},
    publishSourceSnapshot() {}, bindSourceRequest() {}, finishSourceProducer() {},
    intentCid() {return cid('d');},
  };
  const port: PrivatePort = {
    [sourcePreparationPort]: receiver,
    async perform(operation, packet) {
      if (operation === 'connect') return profile;
      assert.equal(operation, 'submit-intent'); sends++;
      return readySubmissionAttempt(packet, admission);
    },
  };
  const client = await connectInProcess({mode: 'local', owner: 'local', consentRefs}, port);
  t.after(() => client.close());
  const values = Object.values;
  let pending, settled;
  try {
    Object.values = (value: object) => {
      const count = visits.get(value);
      if (count !== undefined) visits.set(value, count + 1);
      return values(value);
    };
    pending = client.start(input, {parameters,
      submissionRef: originalSubmission('single-body-freeze')});
    settled = pending.then(value => ({value}), error => ({error}));
    const publicInput = required(getSubmissionInput(pending));
    assert.strictEqual(publicInput.input, required(body).input);
    assert.strictEqual(publicInput.parameters, required(body).parameters);
    assert.notStrictEqual(publicInput.input, input);
    assert.equal(Object.isFrozen(publicInput), true);
    assert.equal(Object.isFrozen(publicInput.lookupContext), true);
    assert.equal(Object.isFrozen(publicInput.connection), true);
    assert.equal(Object.isFrozen(publicInput.connection.consentRefs), true);
    assert.equal(Object.isFrozen(publicInput.connection.runners), true);
    assert.equal(visits.size, 2005);
    for (const [value, count] of visits) {
      assert.equal(Object.isFrozen(value), true);
      assert.equal(count, 1, 'SDK-owned body descendants must not be recursively frozen twice');
    }
    input.rows[0].values[1] = 'caller mutation';
    parameters.options.labels[0] = 'caller mutation';
    consentRefs.push('later-consent');
    assert.equal((publicInput.input as CapturedInput).rows[0].values[1], 'e\u0301');
    assert.equal((publicInput.parameters as CapturedParameters).options.labels[0], '\r\n');
    assert.deepEqual(publicInput.connection.consentRefs, ['original-consent']);
  } finally {Object.values = values;}
  const result = await settled;
  assert.ok('value' in result);
  assert.strictEqual(getSubmissionInput(result.value), getSubmissionInput(pending));
  assert.equal(sends, 1);
});

test('external shallow freeze cannot skip deep protection of mutable descendants', () => {
  const child = {values: [null, {text: 'e\u0301'}]};
  const external = Object.freeze({child});
  assert.equal(Object.isFrozen(child), false);
  assert.strictEqual(freezeInput(external), external);
  assert.equal(Object.isFrozen(child), true);
  assert.equal(Object.isFrozen(child.values), true);
  assert.equal(Object.isFrozen(child.values[1]), true);
  assert.throws(() => {required(child.values[1] ?? undefined).text = 'changed';}, TypeError);
});

test('failed producer cleanup retains original Unknown and retries only alias retirement on close', async () => {
  let sends = 0, finishes = 0;
  const receipt = {}, cleanup = new Error('OriginalAliasPending');
  const {client} = await fixture({
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {return receipt;},
    bindSourceSnapshot() {}, bindSourceRequest() {},
    finishSourceProducer(original, terminal) {
      assert.equal(original, receipt); assert.equal(terminal, 'failed');
      if (++finishes === 1) throw cleanup;
    }}, () => {sends++; throw new Error('OriginalReplyLost');});
  let original: ClientError | undefined;
  await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql',
    submissionRef: originalSubmission('source-unknown')}), error => {
    if (!(error instanceof Error) || !('code' in error)) return false;
    original = error as ClientError; return original.code === 'SubmissionUnknown';
  });
  assert.equal(required(original).requestId, 'source-unknown');
  assert.equal(sends, 1); assert.equal(finishes, 1);
  await client.close();
  assert.equal(sends, 1); assert.equal(finishes, 2);
});

test('successful producer cleanup failure retains the original returned Run without resubmission', async () => {
  let sends = 0, finishes = 0;
  const {client} = await fixture({
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {return {};},
    bindSourceSnapshot() {}, bindSourceRequest() {}, finishSourceProducer() {
      if (++finishes === 1) throw new Error('OriginalAliasPending');
    }}, (_operation, packet) => {sends++; return readySubmissionAttempt(packet, admission);});
  let failure: ClientError | undefined;
  await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql',
    submissionRef: originalSubmission('source-cleanup')}), error => {
    if (!(error instanceof Error) || !('code' in error)) return false;
    failure = error as ClientError; return failure.code === 'ClientCleanupPending';
  });
  assert.deepEqual(required(failure).execution?.ref, admission.ref);
  assert.equal(Object.getOwnPropertyDescriptor(required(failure), 'execution')?.enumerable, false);
  assert.equal(getSubmissionOutcome(failure)?.kind, 'ready');
  await client.close();
  assert.equal(sends, 1); assert.equal(finishes, 2);
});

test('packet binding refusal remains NotSent and never reaches the Host', async t => {
  let sends = 0, finishes = 0;
  const {client} = await fixture({
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {return {};}, bindSourceSnapshot() {},
    bindSourceRequest() {throw new Error('ForeignOriginalPacket');},
    finishSourceProducer(_original, terminal) {assert.equal(terminal, 'failed'); finishes++;}},
  () => {sends++;});
  t.after(() => client.close());
  await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql',
    submissionRef: originalSubmission('source-no-send')}), {code: 'SubmissionNotSent'});
  assert.equal(sends, 0); assert.equal(finishes, 1);
});

test('selected Source uses its original same-body intent identity without starting WebCrypto', async t => {
  let digests = 0, hashes = 0, sends = 0, body: unknown;
  const originalDigest = Object.getOwnPropertyDescriptor(crypto.subtle, 'digest');
  Object.defineProperty(crypto.subtle, 'digest', {configurable: true,
    value() {digests++; throw new Error('UnfundedNativeDigest');}});
  t.after(() => {
    if (originalDigest === undefined) Reflect.deleteProperty(crypto.subtle, 'digest');
    else Object.defineProperty(crypto.subtle, 'digest', originalDigest);
  });
  const receipt = {};
  const {client} = await fixture({
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {return receipt;},
    bindSourceSnapshot(original, value) {assert.equal(original, receipt); body = rawBody(value);},
    intentCid(original, value) {
      assert.equal(original, receipt); assert.equal(value, body); hashes++;
      return cid('e'); // Explicit port metadata, not a canonical-identity oracle.
    }, bindSourceRequest() {}, finishSourceProducer() {}}, (_operation, request) => {
    assert.ok('intentCid' in request);
    assert.equal(request.intentCid, cid('e')); sends++;
    return readySubmissionAttempt(request, admission);
  });
  await client.startSource('SELECT 1 AS n', {format: 'sql',
    submissionRef: originalSubmission('source-owned-intent'), attemptId: 'original-attempt'});
  await client.close();
  assert.equal(digests, 0); assert.equal(hashes, 1); assert.equal(sends, 1);
});


test('native snapshot fence stops original retired producer before clone freeze and retains primary cleanup carrier', async t => {
  const receipt = {}, order: unknown[] = [], cleanupHandle = {};
  const primary = Object.assign(new Error('OriginalSnapshotCurrentLost'), {cleanupHandle});
  let retired = false, sends = 0, freezes = 0;
  const receiver: Receiver = {
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {order.push('before');return receipt;},
    assertSourceSnapshotCurrent(actual) {assert.equal(actual, receipt);order.push('current');if (retired) throw primary;},
    bindSourceSnapshot() {order.push('bind');throw primary;}, bindSourceRequest() {assert.fail('NoPacket');},
    finishSourceProducer(actual, terminal) {assert.equal(actual, receipt);order.push(terminal);}};
  const {client} = await fixture(receiver, () => {sends++;assert.fail('NoDispatch');});
  t.after(() => client.close());
  const values = Object.values;
  Object.values = (value: object) => {if (Object.hasOwn(value, 'snapshotFenceTarget')) freezes++;return values(value);};
  t.after(() => {Object.values = values;});
  const parameters = {value: {toJSON() {order.push('toJSON');retired = true;return {snapshotFenceTarget: true};}}};
  await assert.rejects(client.startSource('SELECT @value AS value', {format: 'sql', parameters,
    submissionRef: originalSubmission('snapshot-current')}), error => error === primary && (error as typeof primary).cleanupHandle === cleanupHandle);
  assert.equal(freezes, 0);assert.equal(sends, 0);
  assert.deepEqual(order, ['before', 'current', 'toJSON', 'current', 'failed']);
});

test('native snapshot fence preserves thrown undefined while same producer cleanup remains retryable', async () => {
  const receipt = {};let visits = 0, finishes = 0, rejected = false, failure: unknown = 'not-rejected';
  const {client} = await fixture({
    intentCid() {return cid('d');},
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {return receipt;},
    assertSourceSnapshotCurrent(actual) {assert.equal(actual, receipt);throw undefined;},
    bindSourceSnapshot() {assert.fail('NoSnapshot');}, bindSourceRequest() {assert.fail('NoPacket');},
    finishSourceProducer(actual, terminal) {assert.equal(actual, receipt);assert.equal(terminal, 'failed');
      if (++finishes === 1) throw new Error('SameProducerCleanupPending');}}, () => assert.fail('NoDispatch'));
  const parameters = {get value() {visits++;throw new Error('NoNativeSnapshot');}};
  try {await client.startSource('SELECT @value AS value', {format: 'sql', parameters,
    submissionRef: originalSubmission('snapshot-undefined')});} catch (error) {rejected = true;failure = error;}
  assert.equal(rejected, true);assert.equal(failure, undefined);assert.equal(visits, 0);assert.equal(finishes, 1);
  await client.close();assert.equal(finishes, 2);assert.equal(visits, 0);
});


test('selected snapshot uses the captured original serializer receiver once before binding', async t => {
  const receipt = {}, events: string[] = [];let gets = 0, body: CapturedBody | undefined, originalWire: string | undefined;
  const parameters = {get n() {gets++; return 7;}};
  const receiver: Receiver = {
    intentCid() {return cid('d');},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot() {events.push('before');return receipt;},
    captureSourceSnapshot(original, value, snapshot) {
      assert.equal(this, receiver);assert.equal(original, receipt);assert.equal(gets, 0);
      events.push('capture');
      return snapshot(value, (_units, wire) => {if (wire !== undefined) originalWire = wire;});
    },
    bindSourceSnapshot(original, value) {
      assert.equal(original, receipt);assert.equal(gets, 1);body = rawBody(value);events.push('bind');
      assert.deepEqual(JSON.parse(required(originalWire)), value);
    },
    bindSourceRequest() {},finishSourceProducer() {events.push('finish');},
  };
  const {client} = await fixture(receiver, (_operation, packet) => readySubmissionAttempt(packet, admission));
  t.after(() => client.close());
  receiver.captureSourceSnapshot = () => assert.fail('ReplacedSnapshotMethod');
  const execution = await client.startSource('SELECT @n AS n', {format: 'sql', parameters,
    submissionRef: originalSubmission('source-funded-snapshot')});
  assert.equal(required(body).parameters.n, 7);assert.equal(gets, 1);
  assert.deepEqual(events, ['before', 'capture', 'bind', 'finish']);
  assert.equal(getSubmissionOutcome(execution)?.kind, 'ready');
});

test('snapshot preserves only the original observer failure and maps caller errors independently', async () => {
  for (const resourceFailure of [true, false]) {
    const receipt = {}, original = Object.assign(new Error('SameSpelling'), {code: 'PreparationCapacityExceeded'});
    let sends = 0, finishes = 0;
    const receiver: Receiver = {
      intentCid() {return cid('d');},
      assertSourceSnapshotCurrent() {},
      publishSourceSnapshot() {},
      beforeSourceSnapshot() {return receipt;},
      captureSourceSnapshot(actual, value, snapshot) {
        assert.equal(actual, receipt);
        return snapshot(value, resourceFailure ? () => {throw original;} : undefined);
      },
      bindSourceSnapshot() {assert.fail('FailedSnapshotMustNotBind');},bindSourceRequest() {},
      finishSourceProducer(actual, terminal) {assert.equal(actual, receipt);assert.equal(terminal, 'failed');finishes++;},
    };
    const {client} = await fixture(receiver, () => {sends++;assert.fail('NoFailedSnapshotSend');});
    try {
      const parameters = resourceFailure ? {n: 7} : {get n() {throw original;}};
      await assert.rejects(client.startSource('SELECT @n AS n', {format: 'sql', parameters,
        submissionRef: originalSubmission('source-snapshot-failure')}), cause =>
        resourceFailure ? cause === original : cause instanceof Error && 'code' in cause && cause.code === 'InvalidClientPayload' && cause !== original);
      assert.equal(sends, 0);assert.equal(finishes, 1);
    } finally {await client.close();}
  }
});


test('selected capture cannot replace or repeat the SDK original native snapshot', async () => {
  for (const selected of ['skip', 'copy', 'repeat', 'foreign']) {
    let finishes = 0, sends = 0;
    const {client} = await fixture({
      intentCid() {return cid('d');},
      assertSourceSnapshotCurrent() {},
      publishSourceSnapshot() {},
      beforeSourceSnapshot() {return {};},
      captureSourceSnapshot(_receipt, value, snapshot) {
        if (selected === 'skip') return value;
        if (selected === 'foreign') return snapshot({...rawBody(value)});
        const original = snapshot(value);
        if (selected === 'copy') return {...rawBody(original)};
        return snapshot(value);
      },
      bindSourceSnapshot() {assert.fail('NoSubstitutedSnapshotBind');},bindSourceRequest() {},
      finishSourceProducer(_receipt, terminal) {assert.equal(terminal, 'failed');finishes++;},
    }, () => {sends++;assert.fail('NoSubstitutedSnapshotSend');});
    try {
      await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql',
        submissionRef: originalSubmission('source-snapshot-original')}), {code: 'InvalidHostSourceSnapshot'});
      assert.equal(finishes, 1);assert.equal(sends, 0);
    } finally {await client.close();}
  }
});

for (const units of [65535, 65536, 65537]) {
  test(`text Program ${units} UTF-16 units keeps one observed original snapshot`, async () => {
    const {validClientBody} = await import('../client-wire/index.mjs');
    // Receiver double establishes the actual SDK's ordering/identity, not a
    // Resource grant. Installed owner capacity is tested by the normal caller.
    const receipt = {}, events: string[] = [];let reads = 0, serializations = 0, sends = 0, finishes = 0;
    const text = '日😀\\\n'.repeat(Math.floor(units / 5)) + 'x'.repeat(units % 5);
    assert.equal(text.length, units);
    const parameters = {toJSON() {serializations++; return {get n() {reads++;return 7;}};}};
    let wire: string | undefined, body: unknown, observedUnits = 0, observedValues = 0;
    const {client} = await fixture({
      beforeSourceSnapshot(kind) {assert.equal(kind, 'aql');events.push('before');return receipt;},
      assertSourceSnapshotCurrent(actual) {assert.equal(actual, receipt);},
      captureSourceSnapshot(actual, original, snapshot) {
        assert.equal(actual, receipt);assert.equal(reads, 0);assert.equal(serializations, 0);
        events.push('snapshot');
        return snapshot(original, (units, document, values) => {
          assert(units >= observedUnits && values >= observedValues);
          observedUnits = units;observedValues = values;
          if (document !== undefined) wire = document;
        });
      },
      bindSourceSnapshot(actual, original) {
        assert.equal(actual, receipt);body = original;
        assert.equal((rawBody(original).input as {text: string}).text, text);assert.equal(rawBody(original).parameters.n, 7);
        assert.equal(reads, 1);assert.equal(serializations, 1);
        assert.deepEqual(JSON.parse(required(wire)), original);assert(observedUnits >= text.length);
        events.push('bind');
      },
      publishSourceSnapshot() {}, bindSourceRequest(actual, original, packet) {
        assert.equal(actual, receipt);assert.equal(original, body);
        assert.equal((rawBody(packet).input as {text: string}).text, text);
      },
      intentCid(actual, original) {assert.equal(actual, receipt);assert.equal(original, body);return cid('d');},
      finishSourceProducer(actual, terminal) {
        assert.equal(actual, receipt);assert.equal(terminal, 'returned');finishes++;
      },
    }, (operation, packet) => {
      assert.equal(operation, 'submit-intent');assert(validClientBody(operation, packet));
      sends++;return readySubmissionAttempt(packet, admission);
    });
    try {
      const result = await client.startSource(text, {format: 'sql', parameters,
        submissionRef: originalSubmission(`text-observed-${units}`)});
      assert.equal(getSubmissionOutcome(result)?.kind, 'ready');
      assert.deepEqual(events, ['before', 'snapshot', 'bind']);
      assert.equal(sends, 1);assert.equal(finishes, 1);
      assert.equal(reads, 1);assert.equal(serializations, 1);
      assert(new TextEncoder().encode(text).length > text.length);
    } finally {await client.close();}
  });
}

test('large text snapshot keeps the same selected owner refusal before send', async () => {
  const policy = Object.assign(new Error('PreparationCapacityExceeded'), {code: 'PreparationCapacityExceeded'});
  let sends = 0, finishes = 0;
  const {client} = await fixture({
    beforeSourceSnapshot() {return {};}, assertSourceSnapshotCurrent() {},
    captureSourceSnapshot(_receipt, original, snapshot) {
      return snapshot(original, units => {if (units > 65536) throw policy;});
    },
    bindSourceSnapshot() {assert.fail('RefusedSnapshotMustNotBind');},
    publishSourceSnapshot() {}, bindSourceRequest() {assert.fail('RefusedSnapshotMustNotSend');},
    intentCid() {assert.fail('RefusedSnapshotMustNotHash');},
    finishSourceProducer(_receipt, terminal) {assert.equal(terminal, 'failed');finishes++;},
  }, () => {sends++;assert.fail('RefusedSnapshotMustNotSend');});
  try {
    await assert.rejects(client.startSource('x'.repeat(65537), {format: 'sql',
      submissionRef: originalSubmission('text-selected-refusal')}), cause => cause === policy);
    assert.equal(sends, 0);assert.equal(finishes, 1);
  } finally {await client.close();}
});
