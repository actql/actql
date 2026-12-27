import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {realpath, readdir, readFile, writeFile} from 'node:fs/promises';
import {ServerResponse} from 'node:http';
import {createServer} from 'node:https';
import {registerHooks, syncBuiltinESMExports} from 'node:module';
import {basename, dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {mock} from 'node:test';
import {pathToFileURL} from 'node:url';
import {inspect, isDeepStrictEqual} from 'node:util';
import {setTimeout as delay} from 'node:timers/promises';
import {ClientError, explainDeliveryAttempt, explainReadFailure, explainRequestLookup, explainRunObservationFailure, formatRunObservationFailure, explainSubmission, getSubmissionAttempt, getSubmissionInput, getSubmissionOutcome, formatDeliveryAttempt, formatReadFailure} from '../../packages/sdk/index.mjs';
import {canonicalJson, type connectInProcess, type InProcessHostPort} from '../../packages/sdk/host-port.mjs';
import {clientHostOperations, validClientBody} from '../../packages/client-wire/index.mjs';
import type {WireClientBodyByOperation, WireRunRef, WireSubmissionRef} from '../../packages/client-wire/index.js';
import type {createClientHttpHandler} from './client-http.mjs';
import {readDeliveryRecords, savedDeliveryRecords, savedReadAdmissions} from './fixtures/read-opening-journal.mjs';
import {holdDeliveryTerminator} from './fixtures/installed-read-observation.mjs';
import type {authorizedLocalResultFrames} from './in-process-result.mjs';

const {directory, entrance, phase, completion, failedReadCommitLoss, readerAndReturnRefused, capacity, terminator, reorder, lookupFailures, deliveryObservation, intentConflictPhase, runObservation, queryLanguage, retainedQueryTime, missingRunRecord, invalidOperationInput, unsupportedWrite, output, ref, attemptId, submissionRef, replayFormats} = JSON.parse(process.argv[2]) as {
  directory: string; entrance: 'local' | 'https'; phase?: 'before-commit' | 'after-commit';
  completion?: 'commit' | 'fail' | 'lost-reply'; failedReadCommitLoss?: true; readerAndReturnRefused?: true; capacity?: 'rows' | 'all'; terminator?: 'rows' | 'all'; reorder?: boolean; lookupFailures?: true;
  deliveryObservation?: 'normal' | 'before-commit' | 'after-commit' | 'revoked';
  intentConflictPhase?: 'ready' | 'not_accepted';
  runObservation?: true; queryLanguage?: 'sql' | 'aql';
  retainedQueryTime?: true;
  missingRunRecord?: true;
  unsupportedWrite?: string;
  replayFormats?: true;
  invalidOperationInput?: {name: string; program: Parameters<Awaited<ReturnType<typeof import('@actql/node').connect>>['start']>[0]; parameters: Record<string, unknown>; validParameters?: Record<string, unknown>};
  output: string; ref?: WireRunRef; attemptId?: string; submissionRef?: WireSubmissionRef;
};
const hostDirectory = join(await realpath(directory), 'host');
const journalPath = join(hostDirectory, 'state/client.sqlite3');
const principalId = 'operator';
const idHash = (id: string) => createHash('sha256').update(id).digest('hex');
const originalExec = DatabaseSync.prototype.exec;
let armed: string | undefined;
let deliveryTransactions: {before: WeakMap<DatabaseSync, ReturnType<typeof readDeliveryRecords>>;
  writes: ReturnType<typeof readDeliveryRecords>[]} | undefined;
let terminalReplyLoss: {id: string; state: 'failed' | 'succeeded'} | undefined;
let refusePayloadRead = false;
let refusedDescriptor: number | undefined;
let returnAttempts = 0;
let httpsAccountAvailable = true, physicalStarts = 0, lost = 0, readers = 0;
let completionRefusals = 0;
let conflictingWrite: DatabaseSync | undefined;
let completionAttempt: string | undefined;
const expected = capacity === undefined ? undefined :
  JSON.parse(await readFile(new URL('./fixtures/read-121.expected.json', import.meta.url), 'utf8')) as Array<{id: number}>;
const interruptionPrefix = expected === undefined ? undefined :
  Buffer.from(expected.slice(0, 120).map(row => JSON.stringify(row) + '\n').join(''));
let interruptionArmed = false, offeredPrefix = 0, interruptions = 0;

function interruptDelivery(bytes: Uint8Array): Uint8Array | undefined {
  if (!interruptionArmed || interruptionPrefix === undefined) return undefined;
  const prefix = bytes.subarray(0, interruptionPrefix.length - offeredPrefix);
  assert.deepEqual(Buffer.from(prefix), interruptionPrefix.subarray(offeredPrefix, offeredPrefix + prefix.length));
  offeredPrefix += prefix.length;
  if (prefix.length === bytes.length) return undefined;
  interruptionArmed = false;
  interruptions++;
  return prefix;
}

if (capacity !== undefined && entrance === 'local') {
  const write = WritableStreamDefaultWriter.prototype.write;
  mock.method(WritableStreamDefaultWriter.prototype, 'write', async function (
    this: WritableStreamDefaultWriter<Uint8Array>, bytes?: Uint8Array,
  ) {
    const prefix = bytes === undefined ? undefined : interruptDelivery(bytes);
    if (prefix === undefined) return write.call(this, bytes);
    if (prefix.length !== 0) await write.call(this, prefix);
    throw new Error('InjectedPhysicalRowInterruption');
  });
} else if (capacity !== undefined) {
  const write = ServerResponse.prototype.write;
  mock.method(ServerResponse.prototype, 'write', function (
    this: ServerResponse, bytes: unknown, acknowledge?: unknown,
  ) {
    if (!(bytes instanceof Uint8Array) || typeof acknowledge !== 'function') {
      return Reflect.apply(write, this, arguments);
    }
    const prefix = interruptDelivery(bytes);
    if (prefix === undefined) return Reflect.apply(write, this, arguments);
    const failure = new Error('InjectedPhysicalRowInterruption');
    if (prefix.length === 0) {
      queueMicrotask(() => acknowledge(failure));
      return true;
    }
    return Reflect.apply(write, this, [prefix, (error?: Error | null) => acknowledge(error ?? failure)]);
  });
}

function holdTerminalWrite() {
  assert.equal(conflictingWrite, undefined);
  conflictingWrite = new DatabaseSync(journalPath, {allowExtension: false});
  conflictingWrite.exec('BEGIN IMMEDIATE');
  assert(conflictingWrite.isTransaction);
}

function releaseTerminalWrite() {
  conflictingWrite?.close();
  conflictingWrite = undefined;
}

function terminalDeliveryRecordStaged(database: DatabaseSync, id: string, state: 'failed' | 'succeeded') {
  return database.prepare(`SELECT 1
    FROM actql_records AS member
    JOIN actql_records AS attempt
      ON attempt.namespace = 'publication_contract' AND attempt.record_key = CAST(member.body AS TEXT)
    JOIN actql_records AS head ON head.namespace = 'delivery_record_head'
      AND head.record_key = json_extract(CAST(attempt.body AS TEXT), '$.delivery_attempt_cid')
    WHERE member.namespace = 'delivery_attempt' AND member.record_key = ?
      AND head.revision = 1 AND json_extract(CAST(head.body AS TEXT), '$.state') = ?`)
    .get(idHash(id), state) !== undefined;
}

// Each fault selects an original delivery and its exact durable boundary.
DatabaseSync.prototype.exec = function (this: DatabaseSync, sql: string) {
  if (deliveryTransactions !== undefined && this.location('main') === journalPath) {
    if (sql === 'BEGIN' || sql === 'BEGIN IMMEDIATE') {
      deliveryTransactions.before.set(this, readDeliveryRecords(this));
    } else if (sql === 'COMMIT') {
      const before = deliveryTransactions.before.get(this);
      assert(before);
      const staged = readDeliveryRecords(this);
      if (!isDeepStrictEqual(staged, before)) deliveryTransactions.writes.push(staged);
      deliveryTransactions.before.delete(this);
    }
  }
  if (armed !== undefined && sql === 'COMMIT' && this.location('main') === journalPath &&
      this.prepare("SELECT 1 FROM actql_records WHERE namespace='delivery_attempt' AND record_key=?")
        .get(idHash(armed)) !== undefined) {
    armed = undefined;
    lost++;
    if (phase === 'after-commit' || deliveryObservation === 'after-commit') Reflect.apply(originalExec, this, [sql]);
    throw new Error('InjectedDeliveryStartReply');
  }
  if (terminalReplyLoss !== undefined && sql === 'COMMIT' && this.location('main') === journalPath &&
      terminalDeliveryRecordStaged(this, terminalReplyLoss.id, terminalReplyLoss.state)) {
    Reflect.apply(originalExec, this, [sql]);
    terminalReplyLoss = undefined;
    lost++;
    throw new Error('InjectedTerminalDeliveryCommitReply');
  }
  if (conflictingWrite !== undefined && this !== conflictingWrite && sql === 'BEGIN IMMEDIATE' &&
      this.location('main') === journalPath) {
    completionRefusals++;
    const timeout = this.prepare('PRAGMA busy_timeout').get()?.timeout;
    assert(typeof timeout === 'number' && Number.isSafeInteger(timeout) && timeout >= 0);
    originalExec.call(this, 'PRAGMA busy_timeout = 0');
    try {return originalExec.call(this, sql);}
    finally {originalExec.call(this, `PRAGMA busy_timeout = ${timeout}`);}
  }
  return Reflect.apply(originalExec, this, [sql]);
};

if (phase !== undefined || completion !== undefined || failedReadCommitLoss || readerAndReturnRefused || capacity !== undefined ||
    terminator !== undefined || lookupFailures || deliveryObservation !== undefined || missingRunRecord ||
    runObservation || queryLanguage || unsupportedWrite !== undefined) {
  const payloads = new Set<number>();
  const {openSync, readSync, closeSync} = fs;
  mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
    const descriptor = openSync(...args);
    const [path, flags] = args;
    if (typeof path === 'string' && dirname(path) === join(hostDirectory, 'results') &&
        basename(path).startsWith('payload-') && typeof flags === 'number' &&
        (flags & (fs.constants.O_WRONLY | fs.constants.O_RDWR)) === 0) {
      readers++;
      payloads.add(descriptor);
      if (completionAttempt !== undefined) assertCommittedDeliveryStart(completionAttempt);
    }
    return descriptor;
  });
  mock.method(fs, 'readSync', function (descriptor: number) {
    if (refusePayloadRead && payloads.has(descriptor)) {
      refusePayloadRead = false;
      if (readerAndReturnRefused) refusedDescriptor = descriptor;
      throw Object.assign(new Error(readerAndReturnRefused
        ? 'fixture-private-payload-read' : 'Injected physical payload reader refusal'), {code: 'EIO'});
    }
    return Reflect.apply(readSync, fs, arguments);
  });
  mock.method(fs, 'closeSync', (descriptor: number) => {
    if (descriptor === refusedDescriptor && payloads.has(descriptor)) {
      returnAttempts++;
      throw Object.assign(new Error('fixture-private-payload-return'), {code: 'EIO'});
    }
    closeSync(descriptor);
    payloads.delete(descriptor);
  });
  syncBuiltinESMExports();
}

let terminatorArmed = false, terminatorLosses = 0, reorderArmed = false;
const lookupFaultNames = ['lost', 'future', 'malformed', 'foreign', 'wire'] as const;
type LookupFault = typeof lookupFaultNames[number];
let lookupFault: LookupFault | undefined;
let operations = 0;
let deniedOperation: string | undefined;
let dropStatus = false;
let performLocal: InProcessHostPort['perform'] | undefined;
const denyObservation = <Input extends {operation: string}, Result>(
  original: (input: Input) => Result,
) => (input: Input): Result | false =>
  deniedOperation === input.operation ? false : original(input);

function changedLookup(original: unknown) {
  assert(original !== null && typeof original === 'object' && 'attempt' in original &&
    original.attempt !== null && typeof original.attempt === 'object');
  switch (lookupFault) {
    case 'future': return {kind: 'private-future-success'};
    case 'malformed': return {...original, hostReleaseReceipt: null};
    case 'foreign': return {...original, attempt: {...original.attempt, attempt_id: 'private-other-attempt'}};
    case 'wire': return 'private-result-secret';
    default: assert.fail('unselected fixture lookup fault');
  }
}

const sdkPortModule = new URL(import.meta.resolve('@actql/sdk/host-port'));
const framesModule = new URL('./in-process-result.mjs', import.meta.url);
const httpModule = new URL('./client-http.mjs', import.meta.url);
// The retained transport modes use the following observer hooks.
const fixtureKey = Symbol.for('actql.test.combined.delivery.opening');
const fixture = globalThis as typeof globalThis & {[fixtureKey]?: object};
fixture[fixtureKey] = {
  connectInProcess(original: typeof connectInProcess): typeof connectInProcess {
    return (options, port) => {
      if (unsupportedWrite !== undefined) performLocal = port.perform;
      return original(options, {...port, async perform(...input: Parameters<InProcessHostPort['perform']>) {
        operations++;
        if (deniedOperation === input[0]) throw new ClientError('ClientConnectionDenied');
        const reply = await port.perform(...input);
        if (dropStatus && input[0] === 'status') throw new Error('InjectedRunObservationLoss');
        return reply;
      }});
    };
  },
  authorizedLocalResultFrames(original: typeof authorizedLocalResultFrames): typeof authorizedLocalResultFrames {
    return (...args) => {
      const reply = original(...args);
      if (!terminatorArmed && !reorderArmed) return reply;
      const dropEnd = terminatorArmed;
      terminatorArmed = false;
      reorderArmed = false;
      return Object.freeze({...reply, frames: {
        async *[Symbol.asyncIterator]() {
          if (dropEnd) {
            // Consume the actual Host completion before withholding it from the SDK.
            yield* reply.frames;
            terminatorLosses++;
            throw new Error('InjectedReadTerminatorLoss');
          }
          const received = await Array.fromAsync(reply.frames);
          assert.equal(received.length, 2, 'the test reverses exactly the two public transport frames');
          yield* received.reverse();
        },
      }});
    };
  },
  createClientHttpHandler(original: typeof createClientHttpHandler): typeof createClientHttpHandler {
    return options => original({...options, authorizeConnection: denyObservation(options.authorizeConnection)});
  },
};
function replacement(module: URL, name: string) {
  const original = JSON.stringify(new URL('?unwrapped', module).href);
  const wrapper = `
    export * from ${original};
    import {${name} as original} from ${original};
    export const ${name} = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(fixtureKey))})].${name}(original);
  `;
  return 'data:text/javascript,' + encodeURIComponent(wrapper);
}
// The Result opening and receipt cases select physical filesystem, SQLite and
// transport boundaries. These mappings serve the other installed observations.
const mapped = new Map<string, string>();
if ((runObservation || queryLanguage || unsupportedWrite) && entrance === 'local') {
  mapped.set(sdkPortModule.href, replacement(sdkPortModule, 'connectInProcess'));
}
if ((terminator !== undefined || reorder) && entrance === 'local') {
  const originalFrames = pathToFileURL(await realpath(framesModule));
  mapped.set(originalFrames.href, replacement(originalFrames, 'authorizedLocalResultFrames'));
}
if ((runObservation || queryLanguage) && entrance === 'https') {
  const originalHttp = pathToFileURL(await realpath(httpModule));
  mapped.set(originalHttp.href, replacement(originalHttp, 'createClientHttpHandler'));
}
const hook = mapped.size === 0 ? undefined : registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const url = mapped.get(resolved.url);
  return url === undefined ? resolved : {url, shortCircuit: true};
}});
const [{connect}, {openInstalledRemoteHttpHost}] = await Promise.all([
  import('@actql/node'),
  import('@actql/local-node/http-host'),
]);
async function withWithdrawnReadAccount<T>(operation: () => Promise<T>): Promise<T> {
  if (entrance === 'https') {
    httpsAccountAvailable = false;
    try {return await operation();}
    finally {httpsAccountAvailable = true;}
  }
  // The installed Local Host rechecks the adopted Account on each lookup.
  const path = join(hostDirectory, 'source/account.json');
  const original = await readFile(path);
  const account = JSON.parse(original.toString()) as {entries: Array<{entry_id: string}>};
  const entries = account.entries.filter(entry => entry.entry_id !== 'result-main-read');
  assert.equal(entries.length, account.entries.length - 1);
  try {
    await writeFile(path, canonicalJson({...account, entries}));
    return await operation();
  } finally {await writeFile(path, original);}
}

const readerFaultPrivateFields = /fixture-private-payload-|cleanupHandle|primaryFailure/u;
const httpReadReplies: string[] = [];
let httpReadRequests = 0;
const observe = (stage: string) => {if (stage === 'physical_start_reserved') physicalStarts++;};
const trust = getCACertificates('default');

const admissions = () => savedReadAdmissions(journalPath);
const deliveryRecords = () => savedDeliveryRecords(journalPath);

function assertCommittedDeliveryStart(attemptId: string) {
  const {rows} = admissions();
  assert.equal(rows.length, 1);
  const [original] = rows;
  assert.equal(original.attempt.attempt_id, attemptId);
  assert.equal(original.grant.max_uses, 1);
  assert.equal(original.usage.use_count, 1);
  const identity = original.attempt.delivery_attempt_cid;
  assert.deepEqual(original.usage.delivery_attempt_cids, [identity]);
  const head = deliveryRecords().get(JSON.stringify(['delivery_record_head', identity]));
  assert(typeof head?.body === 'string');
  assert.equal(head.revision, 0);
  const record = JSON.parse(Buffer.from(head.body, 'hex').toString('utf8'));
  assert.equal(record.state, 'streaming');
  assert.equal(record.sequence, 0);
  assert.equal(record.delivery_attempt_cid, identity);
}

function admissionOriginal(runRef: WireRunRef) {
  const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
  try {
    const stored = database.prepare(`SELECT
        json_extract(CAST(body AS TEXT), '$.run_observation_originals') AS originals
      FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(runRef.runDefinitionCid);
    const originals = stored?.originals;
    assert(typeof originals === 'string');
    const original = JSON.parse(originals);
    for (const wire of [original.authorization, original.prepared, original.plan]) {
      assert.equal(typeof wire, 'string');
      assert.notEqual(wire, '');
    }
    const {host_policy_cid: policy} = JSON.parse(original.prepared);
    assert.match(policy, /^sha256:[a-f0-9]{64}$/u);
    assert.equal(JSON.parse(original.authorization).host_policy_cid, policy);
    const plan = JSON.parse(original.plan);
    for (const wire of [plan.compiled_plan, plan.plan_view]) {
      assert.equal(typeof wire, 'string');
      assert.notEqual(wire, '');
    }
    return originals;
  } finally {database.close();}
}

let client, host, server, endpoint: string | undefined;
const retainedDeliveryRecords = ref === undefined ? undefined : deliveryRecords();
const counts = () => ({readers, physicalStarts, interruptions, admissions: admissions().rows.length});
let lookupTime: number | undefined;
try {
  if (entrance === 'local' && phase !== undefined && ref === undefined) {
    // The installed Local Host captures its clock when the connection opens.
    const now = Date.now;
    mock.method(Date, 'now', () => lookupTime ?? now());
  }
  if (entrance === 'local') client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: hostDirectory, authorization: {observe}}});
  else {
    const [key, cert, ca, account] = await Promise.all([
      readFile(join(directory, 'resource.key')), readFile(join(directory, 'resource.crt')),
      readFile(join(directory, 'ca.crt'), 'utf8'), readFile(join(hostDirectory, 'source/account.json')),
    ]);
    setDefaultCACertificates([...trust, ca]);
    host = await openInstalledRemoteHttpHost({directory: hostDirectory,
      authorization: {principal: principalId, connection: 'cli', realization: 'source-free-values', observe,
        currentAccount: subject => httpsAccountAvailable && subject === principalId ? account : undefined},
      authenticate: token => {
        if (token === 'Bearer fixture-token') return principalId;
        if (token === 'Bearer foreign-principal-token') return principalId + '-foreign';
        return undefined;
      }});
    server = createServer({key, cert}, (request, response) => {
      operations++;
      if (readerAndReturnRefused && request.url?.endsWith('/read')) {
        httpReadRequests++;
        const recordChunk = (chunk: unknown) => {
          if (typeof chunk === 'string') httpReadReplies.push(chunk);
          if (chunk instanceof Uint8Array) httpReadReplies.push(Buffer.from(chunk).toString('utf8'));
        };
        const {write, end} = response;
        response.write = (chunk: unknown, ...args: unknown[]) => {
          recordChunk(chunk);
          return Reflect.apply(write, response, [chunk, ...args]);
        };
        response.end = (chunk?: unknown, ...args: unknown[]) => {
          recordChunk(chunk);
          return Reflect.apply(end, response, [chunk, ...args]);
        };
      }
      if (dropStatus && request.url?.endsWith('/status')) {
        response.end = () => {response.destroy(); return response;};
      }
      if (lookupFault !== undefined && request.url?.endsWith('/delivery-attempt')) {
        const end = response.end.bind(response);
        response.end = (body?: string | Uint8Array | (() => void), ...args: unknown[]) => {
          if (lookupFault === 'lost') {response.destroy(); return response;}
          assert(typeof body === 'string' || body instanceof Uint8Array);
          const answer = changedLookup(JSON.parse(String(body)));
          return Reflect.apply(end, response, [typeof answer === 'string' ? answer : JSON.stringify(answer), ...args]);
        };
      }
      if ((terminatorArmed || reorderArmed) && request.url?.endsWith('/read')) {
        const dropEnd = terminatorArmed;
        terminatorArmed = false;
        reorderArmed = false;
        const chunks: Uint8Array[] = [];
        const write = response.write.bind(response);
        response.write = (chunk: string | Uint8Array, ...args: unknown[]) => {
          assert(typeof chunk !== 'string');
          const end = chunk.byteLength === 1 && chunk[0] === 0x1e;
          if (dropEnd) {
            if (end) terminatorLosses++;
            return Reflect.apply(write, response, [end ? Buffer.alloc(0) : chunk, ...args]);
          }
          if (end) {
            const lines = Buffer.concat(chunks).toString('utf8').split('\n');
            assert.equal(lines.pop(), '');
            assert.equal(lines.length, 2, 'the test reverses exactly the two delivered JSON Lines');
            return Reflect.apply(write, response, [Buffer.from(lines.reverse().join('\n') + '\n\x1e'), ...args]);
          }
          // Only this two-row transport is buffered. The stored payload,
          // physical reader, grant and delivery owner all use the original.
          chunks.push(Buffer.from(chunk));
          const acknowledge = args[0];
          assert(typeof acknowledge === 'function');
          queueMicrotask(() => acknowledge());
          return true;
        };
      }
      void host!.handler(request, response);
    });
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    const address = server.address();
    assert(address !== null && typeof address === 'object');
    endpoint = `https://127.0.0.1:${address.port}/`;
    client = await connect({mode: 'remote', durability: 'durable', token: 'fixture-token', endpoint});
  }
  if (capacity !== undefined) {
    const request = submissionRef ?? client.newSubmission({nonce: 'read-121-run'});
    const run = ref === undefined
      ? await client.start(JSON.parse(await readFile(new URL('./fixtures/read-121.program.json', import.meta.url), 'utf8')),
        {submissionRef: request})
      : await client.attach(ref);
    const status = (await run.wait()).status;
    assert.equal(status, 'succeeded');
    const observedRequest = await client.lookupSubmission(request);
    assert.equal(observedRequest.kind, 'ready');
    assert.deepEqual(observedRequest.admission.ref, run.ref);
    const originalAdmission = admissionOriginal(run.ref);
    const result = run.result('answer');
    const description = await result.describe();
    assert.deepEqual(description.columns, [{name: 'id', contract: {type: 'number', nullable: false}}]);
    if (ref !== undefined) {
      assert(attemptId);
      const first = await result.deliveryAttempt(attemptId);
      const second = await result.deliveryAttempt(attemptId);
      const lookupCounts = counts();
      const reader = result.rows();
      const rows = await Array.fromAsync(reader);
      const readAttempt = await result.deliveryAttempt(reader.attemptId);
      const originalAfterRead = await result.deliveryAttempt(attemptId);
      await writeFile(output, JSON.stringify({pid: process.pid, ref: run.ref, status, request: observedRequest,
        first, second, originalAdmission, lookupCounts, rows, readAttempt, description,
        readState: reader.state(), rowsYielded: reader.rowsYielded(), originalAfterRead, counts: counts(),
        admissions: admissions()}));
    } else {
      assert(expected);
      const reader = capacity === 'rows' ? result.rows() : undefined;
      let failure: unknown, id = reader?.attemptId;
      const seen: unknown[] = [];
      interruptionArmed = true;
      try {
        if (reader === undefined) seen.push(...await result.all());
        else for await (const row of reader) seen.push(row);
      } catch (cause) {
        failure = cause;
        const facts = cause as {attemptId?: string; rowsYielded?: number};
        id ??= facts.attemptId;
        assert.equal(facts.attemptId, id);
        assert.equal(facts.rowsYielded, capacity === 'rows' ? 120 : 0);
      }
      assert(id);
      assert(failure instanceof Error);
      assert.deepEqual(seen, capacity === 'rows' ? expected.slice(0, 120) : []);
      if (reader !== undefined) {
        assert.equal(reader.rowsYielded(), 120);
        assert.equal(reader.state(), 'prefix');
      }
      const observed = await result.deliveryAttempt(id);
      assert.equal(observed.kind, 'found');
      assert.equal(observed.record?.state, 'failed');
      assert.equal(observed.hostReleaseReceipt, null);
      const before = admissions();
      assert.equal(before.rows[0]?.grant.max_uses, 1);
      assert.equal(before.rows[0]?.usage.use_count, 1);
      const beforeExplanation = counts();
      const explanation = explainReadFailure(failure);
      const copiedExplanationAbsent = explainReadFailure({...failure}) === undefined;
      const formats = (['text', 'html', 'json'] as const).map(format =>
        ({format, output: formatReadFailure(failure, {format})}));
      Object.assign(failure, {code: 'Succeeded', rowsYielded: 999, attemptId: 'foreign-read'});
      const editedExplanation = explainReadFailure(failure);
      assert.deepEqual(counts(), beforeExplanation, '[check-mutation:read-121-passive]');
      if (reader !== undefined) await assert.rejects(Array.fromAsync(reader), {code: 'ReadAttemptAlreadyStarted'});
      await withWithdrawnReadAccount(() => assert.rejects(Array.fromAsync(result.rows())));
      assert.deepEqual(counts(), beforeExplanation);
      assert.deepEqual(admissions(), before);
      assert.deepEqual(await result.deliveryAttempt(id), observed);
      assert.equal((await run.status()).status, 'succeeded');
      const diagnostics = {explanation, copiedExplanationAbsent, formats, editedExplanation,
        finalExplanation: explainReadFailure(failure)};
      await writeFile(output, JSON.stringify({pid: process.pid, ref: run.ref, submissionRef: request, attemptId: id,
        observed, originalAdmission, endpoint: endpoint ?? 'actql:embedded', diagnostics, counts: counts(), admissions: before}));
    }
  } else if (missingRunRecord) {
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submission = client.newSubmission({nonce: 'original-request'});
    const run = await client.start(program, {submissionRef: submission});
    const deadline = AbortSignal.timeout(5000);
    await run.wait({signal: deadline});
    let state = await run.status({signal: deadline});
    while (state.control?.physical_stop !== 'confirmed') {
      await delay(10, undefined, {signal: deadline});
      state = await run.status({signal: deadline});
    }
    const readable = await run.result('answer').all({signal: deadline});
    const database = new DatabaseSync(journalPath);
    try {
      const selected = database.prepare(`SELECT record_key AS key, CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace = 'client_runs'`).all();
      assert.equal(selected.length, 1);
      const [record] = selected;
      assert(typeof record?.key === 'string' && typeof record.body === 'string');
      const {request} = JSON.parse(record.body);
      const requestId = JSON.parse(request).caller_request_id;
      assert(typeof requestId === 'string');
      const found = await client.lookupRequest(requestId);
      const submitted = await client.lookupSubmission(submission);
      const retained = database.prepare(`SELECT record_key AS key, revision, hex(body) AS body
        FROM actql_records WHERE namespace IN ('client_submitted_intents', 'public_index', 'delivery_attempt') ORDER BY namespace, record_key`);
      const before = retained.all();
      const beforeCounts = counts();
      assert.equal(database.prepare("DELETE FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?")
        .run(record.key).changes, 1);
      const lookup = await client.lookupRequest(requestId);
      const lookupAdvice = explainRequestLookup(lookup);
      let unavailable;
      try {await run.status();} catch (cause) {unavailable = cause;}
      let readCode;
      try {await run.result('answer').all();} catch (cause) {readCode = (cause as ClientError).code;}
      const afterCounts = counts();
      const unchanged = JSON.stringify(retained.all()) === JSON.stringify(before);
      await writeFile(output, JSON.stringify({ref: run.ref, state, found, submitted, readable, lookup, lookupAdvice, requestId,
        endpoint: endpoint ?? 'actql:embedded', scopeRef: client.profile.scopeRef, statusObservation: explainRunObservationFailure(unavailable), readCode, beforeCounts, afterCounts,
        unchanged, definitions: admissions().definitions}));
    } finally {database.close();}
  } else if (retainedQueryTime) {
    const before = Date.now();
    const selected = ref === undefined
      ? await client.startSource('SELECT CURRENT_TIMESTAMP() AS observed_at', {
        format: 'sql', submissionRef: client.newSubmission({nonce: 'retained-query-time'}),
      })
      : await client.attach(ref);
    const after = Date.now();
    const state = await selected.wait();
    const rows = await selected.result('main').all();
    const database = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const definitions = database.prepare(`SELECT CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace = 'client_runs'`).all();
      assert.equal(definitions.length, 1);
      const body = definitions[0]?.body;
      assert(typeof body === 'string');
      const {run_definition: definition, local_run_policy_originals: policy} = JSON.parse(body);
      await writeFile(output, JSON.stringify({pid: process.pid, ref: selected.ref, state, rows, before, after,
        definition, policy, counts: counts()}));
    } finally {database.close();}
  } else if (unsupportedWrite !== undefined) {
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submissionRef = client.newSubmission({nonce: unsupportedWrite});
    const intent = {kind: 'program', input: program, parameters: null} as const;
    const intentCid = 'sha256:' + createHash('sha256').update(canonicalJson({
      intent, version: 'actql-submitted-intent/0.1'}, {dataKeys: true})).digest('hex');
    const connection = entrance === 'local'
      ? {mode: 'local' as const, owner: 'local' as const, consentRefs: [], runners: []}
      : {mode: 'remote' as const, owner: 'remote' as const, consentRefs: [], runners: []};
    const body: WireClientBodyByOperation['submit-intent'] = {...intent, intentCid, submissionRef, connection,
      attemptRef: {operation: 'submit', attemptId: `unexposed-${unsupportedWrite}`}};
    assert.equal(clientHostOperations.includes(unsupportedWrite as never), false);
    assert.equal(validClientBody('submit-intent', body), true);
    assert.equal(validClientBody(unsupportedWrite as never, body), false);
    let reply, problem;
    if (entrance === 'local') {
      assert(performLocal);
      try {reply = await performLocal(unsupportedWrite as never, body);}
      catch (cause) {problem = (cause as ClientError).code;}
    } else {
      const response = await fetch(new URL(`actql/client/0.1/${unsupportedWrite}`, endpoint), {
        method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer fixture-token'},
        body: JSON.stringify(body), signal: AbortSignal.timeout(10000),
      });
      reply = await response.json();
      problem = reply.code;
    }
    const database = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const count = database.prepare('SELECT COUNT(*) AS n FROM actql_records WHERE namespace = ?');
      const runs = count.get('client_runs')?.n;
      const intents = count.get('client_submitted_intents')?.n;
      const untouched = counts();
      const run = await client.start(program, {submissionRef});
      const terminal = await run.wait();
      const rows = await run.result('answer').all();
      await writeFile(output, JSON.stringify({problem, untouched, runs, intents, terminal, rows, counts: counts(),
        noOutcome: getSubmissionOutcome(reply) === undefined, definitions: admissions().definitions}));
    } finally {database.close();}
  } else if (invalidOperationInput) {
    const {name, program, parameters, validParameters} = invalidOperationInput;
    const submissionRef = client.newSubmission({nonce: `invalid-${name}`});
    let error: unknown;
    try {await client.start(program, {submissionRef, parameters});}
    catch (cause) {error = cause;}
    const outcome = getSubmissionOutcome(error);
    const retained = await client.lookupSubmission(submissionRef);
    const database = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const count = database.prepare('SELECT COUNT(*) AS n FROM actql_records WHERE namespace = ?');
      const before = counts();
      const runs = count.get('client_runs')?.n;
      const valid = validParameters === undefined ? undefined : await client.start(program, {parameters: validParameters});
      const accepted = valid === undefined ? undefined : await valid.wait();
      await writeFile(output, JSON.stringify({clientError: error instanceof ClientError,
        code: (error as ClientError | undefined)?.code, outcome, retained, counts: before,
        runs, accepted, after: counts(), acceptedRuns: count.get('client_runs')?.n}));
    } finally {database.close();}
  } else if (runObservation || queryLanguage) {
    function capture(failure: unknown) {
      const view = explainRunObservationFailure(failure);
      const error = failure as {code?: string; cause?: {code?: string}};
      const code = error?.code;
      const causeCode = error?.cause?.code;
      const presentation = (['text', 'html', 'json'] as const).map(format =>
        ({format, value: formatRunObservationFailure(failure, {format})}));
      const localized = formatRunObservationFailure(failure, {format: 'json', locale: 'ja'});
      const copied = {...failure as object};
      const withoutCustody = explainRunObservationFailure(copied) === undefined &&
        formatRunObservationFailure(copied) === undefined && getSubmissionInput(copied) === undefined;
      const description = inspect({error, view}, {showHidden: true, depth: 8});
      const clientError = failure instanceof ClientError;
      if (failure instanceof Error) Object.assign(failure,
        {message: 'Succeeded', kind: 'success', next: {operation: 'submit'}});
      return {view, code, causeCode, presentation, localized, withoutCustody, clientError, description,
        afterEdit: explainRunObservationFailure(failure)};
    }

    if (queryLanguage) {
      const text = 'SELECT 1 AS id';
      deniedOperation = 'wait';
      const query = client[queryLanguage](text, undefined, {
        submissionRef: client.newSubmission({nonce: `original-query-${queryLanguage}`}),
      });
      let failure;
      try { await query; } catch (cause) {failure = cause;}
      const before = operations;
      const beforeRecovery = counts();
      const input = getSubmissionInput(failure);
      const captured = capture(failure);
      assert(failure instanceof ClientError);
      const execution = (failure as ClientError & {execution: Awaited<ReturnType<typeof client.attach>>}).execution;
      assert(execution);
      await assert.rejects(Promise.resolve(query), cause => cause === failure);
      await assert.rejects(query.all(), cause => cause === failure);
      const after = operations;
      deniedOperation = undefined;
      const terminal = await execution.wait();
      const rows = await execution.result('main').all();
      await writeFile(output, JSON.stringify({ref: execution.ref, requestId: query.requestId, input, captured,
        before, after, beforeRecovery, terminal, rows, counts: counts(), definitions: admissions().definitions,
        afterRecovery: explainRunObservationFailure(failure)}));
    } else {
      const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
      const run = await client.start(program);
      await run.wait();
      const deadline = AbortSignal.timeout(5000);
      let terminal = await run.status({signal: deadline});
      while (terminal.control?.physical_stop !== 'confirmed') {
        await delay(10, undefined, {signal: deadline});
        terminal = await run.status({signal: deadline});
      }
      const before = counts();
      const retained = [];
      for (const [operation, loss] of [['status', true], ['status', false], ['wait', false], ['reconcile', false]] as const) {
        dropStatus = loss;
        deniedOperation = loss ? undefined : operation;
        let failure;
        try {await run[operation]();} catch (cause) {failure = cause;}
        const sent = operations;
        const captured = capture(failure);
        retained.push({operation, loss, failure, captured, sent, formatted: operations, counts: counts()});
      }
      dropStatus = false;
      deniedOperation = undefined;
      const restored = await run.status();
      const rows = await run.result('answer').all();
      await writeFile(output, JSON.stringify({ref: run.ref, terminal, restored, rows, before, counts: counts(),
        definitions: admissions().definitions, observations: retained.map(({failure, ...value}) =>
          ({...value, afterRecovery: explainRunObservationFailure(failure)}))}));
    }
  } else if (intentConflictPhase !== undefined) {
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const original = structuredClone(program);
    if (intentConflictPhase === 'not_accepted') original.stages[0].steps[0].values.rows[0].id = 'wrong';
    const submissionRef = client.newSubmission({nonce: `immutable-${intentConflictPhase}`});
    let accepted, originalFailure;
    try {accepted = await client.start(original, {submissionRef});}
    catch (cause) {originalFailure = cause;}
    const originalInput = getSubmissionInput(accepted ?? originalFailure);
    const originalOutcome = getSubmissionOutcome(accepted ?? originalFailure);
    assert(originalInput);
    assert(originalOutcome);
    let originalState, rows;
    if (accepted !== undefined) {
      await accepted.wait();
      originalState = await accepted.status();
      rows = await accepted.result('answer').all();
    }
    const db = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const read = db.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace = ? ORDER BY record_key`);
      const snapshot = () => ({intents: read.all('client_submitted_intents'), runs: read.all('client_runs')});
      const before = snapshot();
      const changed = structuredClone(program);
      changed.stages[0].steps[0].values.rows[0].id = 20;
      let returned, failure;
      try {returned = await client.start(changed, {submissionRef});}
      catch (cause) {failure = cause;}
      const after = snapshot();
      const restored = await client.lookupSubmission(submissionRef);
      const observation = explainSubmission(failure);
      await writeFile(output, JSON.stringify({original, changed, submissionRef, originalOutcome, originalInput,
        originalState, rows, before, after, afterLookup: snapshot(), restored, returnedRun: returned !== undefined,
        failureCode: (failure as {code?: string} | undefined)?.code,
        failureAttempt: getSubmissionAttempt(failure), failureInput: getSubmissionInput(failure),
        noFailureOutcome: getSubmissionOutcome(failure) === undefined, observation,
        originalInputAfter: getSubmissionInput(accepted ?? originalFailure),
        counts: counts(), definitions: admissions().definitions}));
    } finally {db.close();}
  } else if (ref !== undefined) {
    assert(attemptId);
    const run = await client.attach(ref);
    const result = run.result('answer');
    const before = admissions();
    const first = await result.deliveryAttempt(attemptId);
    const replays = [];
    if (replayFormats) {
      assert(endpoint);
      const read = new URL('actql/client/0.1/read', endpoint);
      for (const format of ['jsonl', 'csv']) {
        const response = await fetch(read, {
          method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer fixture-token'},
          body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
            ref, resultName: 'answer', attemptId, format}),
          signal: AbortSignal.timeout(10000),
        });
        replays.push({format, status: response.status,
          body: response.ok ? await response.text() : await response.json()});
        assert.deepEqual(deliveryRecords(), retainedDeliveryRecords);
      }
    }
    const second = await result.deliveryAttempt(attemptId);
    if (failedReadCommitLoss) {
      const missing = 'unopened-delivery-attempt';
      assert.deepEqual(await result.deliveryAttempt(missing), {kind: 'not_found'});
      if (endpoint !== undefined) {
        const lookup = new URL('actql/client/0.1/delivery-attempt', endpoint);
        for (const selected of [attemptId, missing]) {
          const response: Response = await fetch(lookup, {
            method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer foreign-principal-token'},
            body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
              ref, resultName: 'answer', attemptId: selected}),
            signal: AbortSignal.timeout(10000),
          });
          assert.deepEqual({status: response.status, body: await response.json()},
            {status: 403, body: {code: 'ClientConnectionDenied'}});
        }
      }
    }
    const status = (await run.status()).status;
    assert.deepEqual(admissions(), before);
    const records = deliveryRecords();
    assert.deepEqual(records, retainedDeliveryRecords);
    await writeFile(output, JSON.stringify({ref: run.ref, status,
      first, second, ...(replayFormats ? {replays} : {}),
      admissions: before, records: [...records.values()], counters: {lost, readers, physicalStarts}}));
  } else {
    assert(phase !== undefined || completion !== undefined || failedReadCommitLoss || readerAndReturnRefused ||
      terminator !== undefined || lookupFailures || deliveryObservation);
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submission = client.newSubmission({nonce: 'delivery-opening-original'});
    const run = await client.start(program, {submissionRef: submission});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    if (lookupFailures) {
      const reader = result.rows();
      assert.deepEqual(await Array.fromAsync(reader), [{id: 1}, {id: 2}]);
      const original = await result.deliveryAttempt(reader.attemptId);
      const admitted = explainDeliveryAttempt(original);
      async function observeLookupFailure(name: LookupFault | 'denied', lookup: () => Promise<unknown>) {
        let failure: unknown;
        try {await lookup();}
        catch (cause) {failure = cause;}
        const description = inspect(failure, {showHidden: true, depth: 8});
        const before = {operations, ...counts()};
        const originalExplanation = explainDeliveryAttempt(failure);
        const clientFailure = failure instanceof ClientError ? failure : undefined;
        const code = clientFailure?.code;
        if (failure instanceof Error) Object.assign(failure, {code: 'Succeeded', message: 'Run failed', attemptId: 'edited'});
        const formats = (['text', 'html', 'json'] as const).map(format =>
          ({format, output: formatDeliveryAttempt(failure, {format})}));
        const copiedExplanationAbsent = explainDeliveryAttempt({...failure as object}) === undefined;
        const noOperations = isDeepStrictEqual(before, {operations, ...counts()});
        return {name, error: clientFailure !== undefined, code, description, originalExplanation, formats, copiedExplanationAbsent,
          afterFormatting: explainDeliveryAttempt(failure), originalAfterObservation: explainDeliveryAttempt(original),
          noOperations, state: reader.state(), status: (await run.status()).status, counts: counts(), failure};
      }
      const lookup = () => result.deliveryAttempt(reader.attemptId);
      const observed = [await observeLookupFailure('denied', () => withWithdrawnReadAccount(lookup))];
      if (entrance === 'https') {
        try {
          for (const name of lookupFaultNames) {
            lookupFault = name;
            observed.push(await observeLookupFailure(name, lookup));
          }
        } finally {lookupFault = undefined;}
      }
      const restored = await lookup();
      await writeFile(output, JSON.stringify({ref: run.ref, endpoint: endpoint ?? 'actql:embedded',
        attemptId: reader.attemptId, admitted, original, restored,
        faults: observed.map(({failure, ...value}) => ({...value, afterRecovery: explainDeliveryAttempt(failure)})),
        counts: counts(), finalStatus: (await run.status()).status}));
    } else if (deliveryObservation !== undefined) {
      const reader = result.rows();
      const rows: unknown[] = [];
      const normal = deliveryObservation === 'normal' || deliveryObservation === 'revoked';
      if (!normal) armed = reader.attemptId;
      let failure: unknown;
      try {for await (const row of reader) rows.push(row);}
      catch (cause) {failure = cause;}
      const observed = await result.deliveryAttempt(reader.attemptId);
      const missing = 'unopened-delivery-attempt';
      assert.deepEqual(await result.deliveryAttempt(missing), {kind: 'not_found'});
      const before = {operations, ...counts()};
      const opening = explainReadFailure(failure);
      const originalFailureAttempt = (failure as {attemptId?: string} | undefined)?.attemptId;
      if (failure instanceof Error) Object.assign(failure, {code: 'Succeeded', message: 'success'});
      const openingAfterEdit = explainReadFailure(failure);
      const copiedOpeningAbsent = explainReadFailure({...failure as object}) === undefined;
      const explainExport = typeof explainDeliveryAttempt;
      const explanation = explainDeliveryAttempt(observed);
      const originalRefFrozen = explanation === undefined || Object.isFrozen(explanation.next.ref);
      const copyAbsent = explainDeliveryAttempt(structuredClone(observed)) === undefined;
      const inventedErrorAbsent = explainDeliveryAttempt(new ClientError('Succeeded')) === undefined;
      const formattedCopyAbsent = formatDeliveryAttempt({...observed}) === undefined;
      const ignoredAccessor = explainDeliveryAttempt(observed, {get locale(): never {
        throw new Error('private-locale');
      }}) === explanation;
      const formats = (['en', 'ja'] as const).flatMap(locale =>
        (['text', 'html', 'json'] as const).map(format =>
          ({locale, format, value: formatDeliveryAttempt(observed, {format, locale})})));
      const after = {operations, ...counts()};
      const refusals: Array<string | undefined> = [];
      await withWithdrawnReadAccount(async () => {
        for (const attempt of [reader.attemptId, missing]) {
          try {await result.deliveryAttempt(attempt);}
          catch (cause) {refusals.push((cause as {code?: string}).code);}
        }
      });
      const restored = await result.deliveryAttempt(reader.attemptId);
      const state = reader.state(), status = (await run.status()).status;
      await writeFile(output, JSON.stringify({ref: run.ref, endpoint: endpoint ?? 'actql:embedded',
        attemptId: reader.attemptId, observed, restored, rows, state, status, originalFailureAttempt, opening,
        openingAfterEdit, copiedOpeningAbsent, explainExport, explanation, originalRefFrozen, copyAbsent,
        inventedErrorAbsent, formattedCopyAbsent, ignoredAccessor, formats, before, after, refusals,
        counts: counts(), definitions: admissions().definitions, lost}));
    } else if (terminator !== undefined) {
      const reader = terminator === 'rows' ? result.rows() : undefined;
      const seen: unknown[] = [];
      let failure: unknown;
      terminatorArmed = true;
      try {
        if (reader === undefined) seen.push(...await result.all());
        else for await (const row of reader) seen.push(row);
      } catch (cause) {failure = cause;}
      assert.equal(terminatorLosses, 1);
      const isClientFailure = failure instanceof ClientError;
      const facts = failure as {attemptId?: string; rowsYielded?: number} | undefined;
      const id = facts?.attemptId ?? reader?.attemptId ?? admissions().rows[0]?.attempt.attempt_id;
      assert(typeof id === 'string');
      const original = await result.deliveryAttempt(id);
      assert.equal(original.kind, 'found');
      const before = counts();
      const diagnostics = explainReadFailure(failure);
      const copiedExplanationAbsent = explainReadFailure({...facts}) === undefined;
      const formats = (['text', 'html', 'json'] as const).map(format =>
        ({format, output: formatReadFailure(failure, {format})}));
      const afterExplanation = counts();
      const delivery = explainDeliveryAttempt(original);
      const originalAfterObservation = explainReadFailure(failure);
      const previousReader = reader === undefined ? undefined :
        {state: reader.state(), rowsYielded: reader.rowsYielded(), attemptId: reader.attemptId};
      const admission = await client.lookupSubmission(submission);
      reorderArmed = reorder === true;
      const fresh = result.rows();
      const freshRows = await Array.fromAsync(fresh);
      const freshAttempt = await result.deliveryAttempt(fresh.attemptId);
      const retainedAfterRead = await result.deliveryAttempt(id);
      await writeFile(output, JSON.stringify({ref: run.ref, submission, endpoint: endpoint ?? 'actql:embedded',
        attemptId: id, rowsYielded: facts?.rowsYielded, seen, isClientFailure, diagnostics,
        copiedExplanationAbsent, formats, before, afterExplanation, delivery, originalAfterObservation,
        previousReader, original, retainedAfterRead, freshAttempt, freshRows, freshState: fresh.state(), freshYielded: fresh.rowsYielded(),
        finalExplanation: explainReadFailure(failure), after: counts(), admissions: admissions(),
        admission, finalStatus: (await run.status()).status}));
    } else if (readerAndReturnRefused) {
      const reader = result.rows();
      let readCode: string | undefined;
      refusePayloadRead = true;
      await assert.rejects(Array.fromAsync(reader), failure => {
        assert(failure instanceof ClientError);
        assert.equal(failure.attemptId, reader.attemptId);
        assert.equal(failure.rowsYielded, 0);
        readCode = failure.code;
        const diagnostic = inspect({failure, explanation: explainReadFailure(failure)},
          {showHidden: true, depth: 8});
        assert.doesNotMatch(diagnostic, readerFaultPrivateFields);
        return true;
      });
      assert.notEqual(refusedDescriptor, undefined);
      assert.equal(returnAttempts, 1);
      const saved = admissions();
      assert.equal(saved.definitions, 1);
      assert.equal(saved.rows.length, 1);
      const [selected] = saved.rows;
      assert(selected);
      assert.equal(selected.attempt.attempt_id, reader.attemptId);
      assert.equal(selected.usage.use_count, 1);

      if (entrance === 'local') {
        await assert.rejects(client.close(), failure => {
          assert(failure instanceof ClientError);
          assert.equal(failure.code, 'ClientCleanupPending');
          assert.doesNotMatch(inspect(failure, {showHidden: true, depth: 8}), readerFaultPrivateFields);
          return true;
        });
      } else {
        assert.equal(httpReadRequests, 1);
        assert.doesNotMatch(httpReadReplies.join(''), readerFaultPrivateFields);
        await client.close();
        assert(host);
        await assert.rejects(host.close(), {code: 'ClientCleanupPending'});
      }
      assert.equal(returnAttempts, 1);
      assert.equal(readers, 1);
      assert.equal(physicalStarts, 1);
      await writeFile(output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId,
        admissions: saved, records: [...deliveryRecords().values()], readCode,
        counters: {lost, readers, physicalStarts}}));
      // A failed close of a raw descriptor has no retry witness. Let the
      // process return its OS resources, then re-read the original Run cold.
      process.exit(0);
    } else if (failedReadCommitLoss) {
      const reader = result.rows();
      const rows: unknown[] = [];
      terminalReplyLoss = {id: reader.attemptId, state: 'failed'};
      refusePayloadRead = true;
      await assert.rejects(async () => {
        for await (const row of reader) rows.push(row);
      }, {attemptId: reader.attemptId, rowsYielded: 0});
      assert.deepEqual(rows, []);
      const observed = await result.deliveryAttempt(reader.attemptId);
      assert.equal(observed.kind, 'found');
      assert.equal(observed.record?.state, 'failed');
      assert.equal(observed.record.sequence, 1);
      assert.equal(observed.hostReleaseReceipt, null);
      const saved = admissions();
      assert.equal(saved.definitions, 1);
      assert.equal(saved.rows.length, 1);
      assert.deepEqual(saved.rows[0].attempt, observed.attempt);
      assert.equal(saved.rows[0].grant.max_uses, 1);
      assert.equal(saved.rows[0].usage.use_count, 1);
      assert.deepEqual(saved.rows[0].usage.delivery_attempt_cids, [observed.attempt.delivery_attempt_cid]);
      assert.equal((await run.status()).status, 'succeeded');
      const records = deliveryRecords();
      const prior = records.get(JSON.stringify(['publication_contract', observed.record.prior_record_cid]));
      assert(typeof prior?.body === 'string');
      const streamed = JSON.parse(Buffer.from(prior.body, 'hex').toString('utf8'));
      assert.equal(prior.revision, 0);
      assert.equal(streamed.state, 'streaming');
      assert.equal(streamed.sequence, 0);
      assert.equal(streamed.delivery_attempt_cid, observed.attempt.delivery_attempt_cid);
      await writeFile(output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId, observed,
        admissions: saved, records: [...records.values()], counters: {lost, readers, physicalStarts}}));
    } else if (completion !== undefined) {
      const reader = result.rows();
      completionAttempt = reader.attemptId;
      const terminal = holdDeliveryTerminator(entrance);
      const iterator = reader[Symbol.asyncIterator]();
      try {
        assert.deepEqual(await iterator.next(), {done: false, value: {id: 1}});
        assert.deepEqual(await iterator.next(), {done: false, value: {id: 2}});
        await terminal.reached;
        const pending = await result.deliveryAttempt(reader.attemptId);
        assert.equal(pending.kind, 'found');
        assert.equal(pending.record?.state, 'streaming');
        assert.equal(pending.hostReleaseReceipt, null);
        assert.equal(reader.state(), 'prefix');
        const before = admissions();
        assert.equal(before.rows.length, 1);
        assert.equal(before.definitions, 1);
        assert.equal(before.rows[0].grant.max_uses, 1);
        assert.equal(before.rows[0].usage.use_count, 1);
        const beforeTerminal = completion === 'lost-reply' ? deliveryRecords() : undefined;
        const publication = join(hostDirectory, 'results');
        const filesBefore = beforeTerminal === undefined ? undefined : (await readdir(publication, {recursive: true})).sort();
        const transactions: NonNullable<typeof deliveryTransactions> = {before: new WeakMap(), writes: []};
        if (beforeTerminal !== undefined) {
          terminalReplyLoss = {id: reader.attemptId, state: 'succeeded'};
          deliveryTransactions = transactions;
        }
        if (completion === 'fail') {
          holdTerminalWrite();
        }
        const final = iterator.next();
        terminal.release();
        if (completion !== 'fail') {
          assert.deepEqual(await final, {done: true, value: undefined});
          assert.equal(reader.state(), 'complete');
        } else {
          await assert.rejects(final, (failure: {attemptId?: string; rowsYielded?: number}) =>
            failure.attemptId === reader.attemptId && failure.rowsYielded === 2);
          assert.equal(reader.state(), 'prefix');
          assert(completionRefusals > 0);
          // Return the competing writer before the independent observations.
          // The original delivery still owns its pending terminal write.
          releaseTerminalWrite();
        }
        deliveryTransactions = undefined;
        const initial = await result.deliveryAttempt(reader.attemptId);
        assert.equal(initial.kind, 'found');
        assert.deepEqual(initial.attempt, pending.attempt);
        assert.equal(initial.record?.state, completion === 'fail' ? 'streaming' : 'succeeded');
        assert.equal(initial.hostReleaseReceipt === null, completion === 'fail');
        if (beforeTerminal !== undefined) {
          const kept = deliveryRecords();
          assert.equal(transactions.writes.length, 1, 'one COMMIT writes the terminal record and receipt');
          assert.deepEqual(kept, transactions.writes[0]);
          assert.deepEqual((await readdir(publication, {recursive: true})).sort(), filesBefore);
          assert.equal(initial.record?.sequence, 1);
          const receipt = initial.hostReleaseReceipt;
          const delivered = '{"id":1}\n{"id":2}\n';
          assert.ok(receipt);
          assert.equal(receipt.delivered_byte_count, Buffer.byteLength(delivered));
          assert.equal(receipt.delivered_sha256, idHash(delivered));
          assert.equal(initial.record.result_delivery_receipt_cid, receipt.result_delivery_receipt_cid);
          const head = JSON.stringify(['delivery_record_head', initial.attempt.delivery_attempt_cid]);
          const record = JSON.stringify(['publication_contract', initial.record.delivery_record_cid]);
          const receiptKey = JSON.stringify(['publication_contract', receipt.result_delivery_receipt_cid]);
          const streamed = JSON.stringify(['publication_contract', pending.record.delivery_record_cid]);
          assert.equal(beforeTerminal.get(streamed)?.revision, 0);
          assert.deepEqual([...kept.keys()].filter(key => !beforeTerminal.has(key)).sort(), [record, receiptKey].sort());
          assert.deepEqual([...beforeTerminal.keys()].filter(key =>
            !isDeepStrictEqual(beforeTerminal.get(key), kept.get(key))), [head]);
          assert.equal(beforeTerminal.get(head)?.revision, 0);
          assert.equal(kept.get(head)?.revision, 1);
          assert.equal(kept.get(head)?.body, kept.get(record)?.body);
          const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
          try {
            const receipts = database.prepare(`SELECT record_key, revision, body FROM actql_records
              WHERE namespace = 'publication_contract'
                AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-result-delivery-receipt/0.1'`).all();
            assert.equal(receipts.length, 1);
            assert.equal(receipts[0].record_key, receipt.result_delivery_receipt_cid);
            assert.equal(receipts[0].revision, 0);
            assert.deepEqual(JSON.parse(Buffer.from(receipts[0].body as Uint8Array).toString()), receipt);
          } finally {database.close();}
        }
        assert.deepEqual(await result.deliveryAttempt(reader.attemptId), initial);
        assert.deepEqual(admissions(), before);
        assert.equal((await run.status()).status, 'succeeded');
        const expectCloseRetry = completion === 'fail' && entrance === 'local';
        if (expectCloseRetry) {
          holdTerminalWrite();
          const refusalsBeforeClose = completionRefusals;
          await assert.rejects(client.close(), (failure: {code?: string; cleanupPending?: boolean; cleanupHandle?: unknown}) =>
            failure.code === 'ClientCleanupPending' && failure.cleanupPending === true &&
            failure.cleanupHandle === undefined);
          assert(completionRefusals > refusalsBeforeClose);
          assert.equal(reader.state(), 'prefix');
          assert.deepEqual(admissions(), before);
          releaseTerminalWrite();
          await client.close();
          client = undefined;
          assert.equal(reader.state(), 'prefix');
          assert.deepEqual(admissions(), before);
        }
        await writeFile(output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId, observed: initial,
          admissions: before, counters: {lost, readers, physicalStarts}, expectCloseRetry}));
        if (completion === 'fail' && entrance === 'https') {
          // Keep the refusal in effect until the original process is gone.
          // A graceful Host close can retry the retained completion write.
          holdTerminalWrite();
          process.exit(0);
        }
      } finally {
        deliveryTransactions = undefined;
        terminal.restore();
        releaseTerminalWrite();
        await iterator.return?.();
      }
    } else {
      const baseline = result.rows();
      assert.deepEqual(await Array.fromAsync(baseline), [{id: 1}, {id: 2}]);
      const complete = await result.deliveryAttempt(baseline.attemptId);
      assert.equal(complete.kind, 'found');
      assert.equal(complete.record?.state, 'succeeded');
      assert.notEqual(complete.hostReleaseReceipt, null);
      assert.equal(admissions().rows.length, 1, '[check-mutation:read-opening-no-retry]');
      const beforeOpening = deliveryRecords();
      const publicationDirectory = join(hostDirectory, 'results');
      const filesBeforeOpening = (await readdir(publicationDirectory, {recursive: true})).sort();
      const reader = result.rows();
      armed = reader.attemptId;
      const rows: unknown[] = [];
      let failure: unknown;
      const transactions: NonNullable<typeof deliveryTransactions> = {before: new WeakMap(), writes: []};
      deliveryTransactions = transactions;
      try {for await (const row of reader) rows.push(row);}
      catch (cause) {failure = cause;}
      finally {deliveryTransactions = undefined;}
      const original = failure as {attemptId?: string; rowsYielded?: number} | undefined;
      assert.equal(original?.attemptId, reader.attemptId);
      assert.equal(original?.rowsYielded, 0);
      assert.deepEqual(rows, []);
      assert.equal(reader.state(), 'open_unknown');
      assert.equal(reader.rowsYielded(), 0);
      await assert.rejects(Array.fromAsync(reader), {code: 'ReadAttemptAlreadyStarted'});
      const openingCommitAttempts = transactions.writes.length;
      if (openingCommitAttempts !== 1) {
        // Return the count to the parent so its mutation assertion can report the retry.
        await writeFile(output, JSON.stringify({openingCommitAttempts}));
      } else {
        const saved = admissions();
        const committed = phase === 'after-commit';
        const afterOpening = deliveryRecords();
        const staged = transactions.writes[0];
        assert(staged);
        for (const [key, row] of beforeOpening) assert.deepEqual(staged.get(key), row);
        assert.equal(saved.definitions, 1);
        const observed = await result.deliveryAttempt(reader.attemptId);
        if (committed) {
          assert.equal(observed.kind, 'found');
          assert.equal(observed.attempt.run_definition_cid, run.ref.runDefinitionCid);
          assert.equal(observed.attempt.result_name, 'answer');
          assert.equal(observed.record?.state, 'streaming');
          assert.equal(observed.record?.sequence, 0);
          assert.equal(observed.record?.delivery_attempt_cid, observed.attempt.delivery_attempt_cid);
          assert.equal(observed.hostReleaseReceipt, null);
          const record = saved.rows.find(row => row.attempt.attempt_id === reader.attemptId);
          assert(record);
          assert.deepEqual(observed.attempt, record.attempt);
          assert.equal(record.grant.max_uses, 1);
          assert.equal(record.usage.use_count, 1);
          assert.deepEqual(record.usage.delivery_attempt_cids, [observed.attempt.delivery_attempt_cid]);
          assert.deepEqual(afterOpening, staged);
        } else {
          assert.deepEqual(observed, {kind: 'not_found'});
          assert.deepEqual(afterOpening, beforeOpening);
        }
        assert.deepEqual(await result.deliveryAttempt('different-original-attempt'), {kind: 'not_found'});
        // A refused START left no grant. The completed sibling carries the Local Run deadline.
        const grantAttempt = committed ? reader.attemptId : baseline.attemptId;
        const grant = saved.rows.find(row => row.attempt.attempt_id === grantAttempt)?.grant;
        assert(grant);
        const expires = Date.parse(grant.expires_at);
        assert(Number.isFinite(expires) && expires > Date.now());
        if (entrance === 'local') {
          lookupTime = expires;
          try {await assert.rejects(result.deliveryAttempt(reader.attemptId), {code: 'ResultUnavailable'});}
          finally {lookupTime = undefined;}
        } else {
          await withWithdrawnReadAccount(() =>
            assert.rejects(result.deliveryAttempt(reader.attemptId), {code: 'ResultAccessDenied'}));
        }
        assert.deepEqual(await result.deliveryAttempt(reader.attemptId), observed);
        assert.deepEqual(admissions(), saved);
        assert.deepEqual(deliveryRecords(), afterOpening);
        assert.deepEqual((await readdir(publicationDirectory, {recursive: true})).sort(), filesBeforeOpening,
          'Opening and observing the delivery must not leave duplicate contract files');
        assert.equal((await run.status()).status, 'succeeded');
        await writeFile(output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId, observed, baseline: complete,
          admissions: saved, openingCommitAttempts,
          counters: {lost, readers, physicalStarts}}));
      }
    }
  }
} finally {
  try {
    await client?.close();
    if (server !== undefined) {
      server.closeAllConnections();
      await new Promise<void>(resolve => server!.close(() => resolve()));
    }
    await host?.close();
  } finally {
    hook?.deregister();
    delete fixture[fixtureKey];
    mock.restoreAll();
    syncBuiltinESMExports();
    DatabaseSync.prototype.exec = originalExec;
    setDefaultCACertificates(trust);
  }
}
