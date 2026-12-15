import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {writeFileSync} from 'node:fs';
import {realpath, readdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {inspect, isDeepStrictEqual} from 'node:util';
import {setTimeout as delay} from 'node:timers/promises';
import {ClientError, connect, explainDeliveryAttempt, explainReadFailure, explainRequestLookup, explainRunObservationFailure, formatRunObservationFailure, explainSubmission, getSubmissionAttempt, getSubmissionInput, getSubmissionOutcome, formatDeliveryAttempt, formatReadFailure} from '../../packages/sdk/index.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {clientHostOperations, validClientBody} from '../../packages/client-wire/index.mjs';
import type {WireRunRef, WireSubmissionRef} from '../../packages/client-wire/index.js';
import type {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';
import type {createClientHttpHandler} from './client-http.mjs';
import type {createNodeInProcessClientHost} from './in-process-client.mjs';

const {directory, entrance, phase, exitAfterStartCommit, completion, failedReadCommitLoss, capacity, terminator, reorder, lookupFailures, deliveryObservation, intentConflictPhase, runObservation, queryLanguage, retainedQueryTime, missingRunRecord, invalidOperationInput, unsupportedWrite, output, ref, attemptId, damagedAttemptId, missingGrant, submissionRef, replayFormats} = JSON.parse(process.argv[2]) as {
  directory: string; entrance: 'local' | 'https'; phase?: 'before-commit' | 'after-commit';
  exitAfterStartCommit?: true;
  completion?: 'commit' | 'fail' | 'lost-reply'; failedReadCommitLoss?: true; capacity?: 'rows' | 'all'; terminator?: 'rows' | 'all'; reorder?: boolean; lookupFailures?: true;
  deliveryObservation?: 'normal' | 'before-commit' | 'after-commit' | 'revoked';
  intentConflictPhase?: 'ready' | 'not_accepted';
  runObservation?: true; queryLanguage?: 'sql' | 'aql';
  retainedQueryTime?: true;
  missingRunRecord?: true;
  unsupportedWrite?: string;
  replayFormats?: true;
  missingGrant?: true;
  invalidOperationInput?: {name: string; program: Parameters<Awaited<ReturnType<typeof connect>>['start']>[0]; parameters: Record<string, unknown>; validParameters?: Record<string, unknown>};
  output: string; ref?: WireRunRef; attemptId?: string; damagedAttemptId?: string; submissionRef?: WireSubmissionRef;
};
const hostDirectory = join(await realpath(directory), 'host');
const journalPath = join(hostDirectory, 'state/client.sqlite3');
const principalId = userInfo().username;
const idHash = (id: string) => createHash('sha256').update(id).digest('hex');
const keys = generateKeyPairSync('ed25519');
const originalExec = DatabaseSync.prototype.exec;
let armed: string | undefined;
let beforeStartExit: Readonly<{ref: WireRunRef; attemptId: string}> | undefined;
let deliveryTransactions: {before: WeakMap<DatabaseSync, ReturnType<typeof readDeliveryRecords>>;
  writes: ReturnType<typeof readDeliveryRecords>[]} | undefined;
let terminalReplyLoss: {id: string; state: 'failed' | 'succeeded'} | undefined;
let refusePayloadRead = false;
let allow = true, physicalStarts = 0, lost = 0, readers = 0;
const returningReader = Promise.withResolvers<void>();
const releaseReader = Promise.withResolvers<void>();
let payloadReturned = false, completionRefusals = 0, refuseCompletion = completion === 'fail';
let completionAttempt: string | undefined;
const expected = capacity === undefined ? undefined :
  JSON.parse(await readFile(new URL('./fixtures/read-121.expected.json', import.meta.url), 'utf8')) as Array<{id: number}>;
const interruptionPrefix = expected === undefined ? undefined :
  Buffer.from(JSON.stringify(expected.slice(0, 120)).slice(0, -1));
let interruptionArmed = false, interruptions = 0;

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
    const exiting = beforeStartExit;
    if (exiting !== undefined) {
      assert.equal(phase, 'after-commit');
      const entries = admissions();
      const selected = entries.rows.find(entry => entry.attempt.attempt_id === exiting.attemptId);
      assert(selected);
      const records = deliveryRecords();
      const record = records.get(JSON.stringify(['delivery_record_head', selected.attempt.delivery_attempt_cid]));
      assert(typeof record?.body === 'string');
      assert.equal(record.revision, 0);
      writeFileSync(output, JSON.stringify({...exiting, admissions: entries, records: [...records.values()],
        originalRecord: JSON.parse(Buffer.from(record.body, 'hex').toString('utf8')),
        counters: {lost, readers, physicalStarts}}));
      process.exit(19);
    }
    throw new Error('InjectedDeliveryStartReply');
  }
  if (terminalReplyLoss !== undefined && sql === 'COMMIT' && this.location('main') === journalPath &&
      terminalDeliveryRecordStaged(this, terminalReplyLoss.id, terminalReplyLoss.state)) {
    Reflect.apply(originalExec, this, [sql]);
    terminalReplyLoss = undefined;
    lost++;
    throw new Error('InjectedTerminalDeliveryCommitReply');
  }
  if (refuseCompletion && payloadReturned && sql === 'BEGIN IMMEDIATE' &&
      this.location('main') === journalPath) {
    completionRefusals++;
    throw new Error('InjectedDeliveryCompletionWriteRefusal');
  }
  return Reflect.apply(originalExec, this, [sql]);
};

let terminatorArmed = false, terminatorLosses = 0, reorderArmed = false;
const lookupFaultNames = ['lost', 'future', 'malformed', 'foreign', 'wire'] as const;
type LookupFault = typeof lookupFaultNames[number];
let lookupFault: LookupFault | undefined;
let operations = 0;
let deniedOperation: string | undefined;
let dropStatus = false;
let performLocal: ReturnType<typeof createNodeInProcessClientHost>['perform'] | undefined;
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

const ingressModule = new URL('./in-process-client.mjs', import.meta.url);
const httpModule = new URL('./client-http.mjs', import.meta.url);
const readerModule = new URL('../connectors/local/site/root-payload-reader.mjs', import.meta.url);
const accessModule = new URL('./local-result-authorization.mjs', import.meta.url);
// Observe the real reader and refuse the same original authorization when
// asked by the test. Neither hook supplies a grant, payload, or lookup result.
const fixtureKey = Symbol.for('actql.test.combined.delivery.opening');
const fixture = globalThis as typeof globalThis & {[fixtureKey]?: object};
fixture[fixtureKey] = {
  createNodeInProcessClientHost(original: typeof createNodeInProcessClientHost): typeof createNodeInProcessClientHost {
    return (...args) => {
      const [options, ...dependencies] = args;
      const installed = original({...options, authorizeConnection: denyObservation(options.authorizeConnection)}, ...dependencies);
      if (unsupportedWrite !== undefined) performLocal = installed.perform;
      return Object.freeze({async perform(...input: Parameters<typeof installed.perform>) {
        operations++;
        const reply = await installed.perform(...input);
        if (dropStatus && input[0] === 'status') throw new Error('InjectedRunObservationLoss');
        if (lookupFault !== undefined && input[0] === 'delivery-attempt') {
          if (lookupFault === 'lost') throw new Error('InjectedDeliveryLookupLoss');
          return changedLookup(reply) as typeof reply;
        }
        if ((!terminatorArmed && !reorderArmed) || input[0] !== 'read' || reply === null || typeof reply !== 'object' ||
            !('frames' in reply) || !('kind' in reply) || reply.kind !== 'rows') return reply;
        const dropEnd = terminatorArmed;
        terminatorArmed = false;
        reorderArmed = false;
        const frames = reply.frames as AsyncIterable<unknown>;
        return Object.freeze({...reply, frames: {
          async *[Symbol.asyncIterator]() {
            if (dropEnd) {
              yield* frames;
              terminatorLosses++;
              throw new Error('InjectedReadTerminatorLoss');
            }
            const received = await Array.fromAsync(frames);
            assert.equal(received.length, 2, 'the test reverses exactly the two public transport frames');
            yield* received.reverse();
          },
        }}) as typeof reply;
      }});
    };
  },
  createClientHttpHandler(original: typeof createClientHttpHandler): typeof createClientHttpHandler {
    return options => original({...options, authorizeConnection: denyObservation(options.authorizeConnection)});
  },
  prepareLocalPayloadReader(original: typeof prepareLocalPayloadReader): typeof prepareLocalPayloadReader {
    return (...args) => {
      const reader = original(...args);
      let selected = false;
      return Object.freeze({...reader, start(...input: Parameters<typeof reader.start>) {
        readers++;
        if (refusePayloadRead) {
          refusePayloadRead = false;
          throw Object.assign(new Error('Injected physical payload reader refusal'), {code: 'LocalPayloadReadRejected'});
        }
        selected = completionAttempt !== undefined;
        if (completionAttempt !== undefined) assertCommittedDeliveryStart(completionAttempt);
        const [file, limits, offer, signal] = input;
        if (!interruptionArmed || interruptionPrefix === undefined || offer === undefined) return reader.start(...input);
        interruptionArmed = false;
        let offered = 0;
        return reader.start(file, limits, async chunk => {
          const remaining = interruptionPrefix.length - offered;
          const prefix = chunk.subarray(0, remaining);
          assert.deepEqual(prefix, interruptionPrefix.subarray(offered, offered + prefix.length));
          offered += prefix.length;
          if (prefix.length !== 0) await offer(prefix);
          if (offered === interruptionPrefix.length) {
            interruptions++;
            throw new Error('InjectedPhysicalRowInterruption');
          }
        }, signal);
      }, async close() {
        if (selected) {
          returningReader.resolve();
          await releaseReader.promise;
        }
        const closed = await reader.close();
        if (selected) payloadReturned = true;
        return closed;
      }});
    };
  },
  createLocalReadAuthorizations(original: typeof createLocalReadAuthorizations): typeof createLocalReadAuthorizations {
    return (...args) => {
      const selected = original(...args);
      return Object.freeze({...selected, result: async (...input: Parameters<typeof selected.result>) =>
        allow ? selected.result(...input) : false});
    };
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
const mapped = new Map([[readerModule.href, replacement(readerModule, 'prepareLocalPayloadReader')],
  [accessModule.href, replacement(accessModule, 'createLocalReadAuthorizations')]]);
if ((terminator !== undefined || lookupFailures || deliveryObservation !== undefined || runObservation || queryLanguage || unsupportedWrite) && entrance === 'local') {
  mapped.set(ingressModule.href, replacement(ingressModule, 'createNodeInProcessClientHost'));
}
if ((runObservation || queryLanguage) && entrance === 'https') {
  mapped.set(httpModule.href, replacement(httpModule, 'createClientHttpHandler'));
}
const hook = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const url = mapped.get(resolved.url);
  return url === undefined ? resolved : {url, shortCircuit: true};
}});
const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
hook.deregister();
delete fixture[fixtureKey];

const authorization = {
  accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'delivery-commit', entries: [{entry_id: 'author', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []}]}),
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId,
    publicKey: keys.publicKey.export({type: 'spki' as const, format: 'pem' as const})}],
  hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8' as const, format: 'pem' as const})},
  faultInjection(stage: string) { if (stage === 'physical_start_reserved') physicalStarts++; },
};
const installation = {directory: hostDirectory, authorization,
  ...(capacity !== undefined && ref === undefined ? {valuesMaxRows: 121} : {})};
const trust = getCACertificates('default');

function admissions() {
  const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
  try {
    const rows = database.prepare(`SELECT CAST(attempt.body AS TEXT) AS attempt, CAST(grant_row.body AS TEXT) AS grant,
        CAST(usage_row.body AS TEXT) AS usage
      FROM actql_records AS member JOIN actql_records AS attempt
        ON attempt.namespace = 'publication_contract' AND attempt.record_key = CAST(member.body AS TEXT)
      LEFT JOIN actql_records AS grant_row ON grant_row.namespace = 'publication_contract'
        AND grant_row.record_key = json_extract(CAST(attempt.body AS TEXT), '$.result_read_grant_cid')
      JOIN actql_records AS usage_row ON usage_row.namespace = 'result_read_grant_usage'
        AND usage_row.record_key = json_extract(CAST(attempt.body AS TEXT), '$.result_read_grant_cid')
      WHERE member.namespace = 'delivery_attempt' ORDER BY member.record_key`).all();
    const count = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'delivery_attempt'").get()?.n;
    assert.equal(rows.length, count);
    const definitions = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get()?.n;
    const saved = rows.map(row => ({attempt: JSON.parse(String(row.attempt)),
      grant: row.grant === null ? null : JSON.parse(String(row.grant)), usage: JSON.parse(String(row.usage))}));
    assert.deepEqual(saved.filter(row => row.grant === null).map(row => row.attempt.attempt_id),
      missingGrant ? [damagedAttemptId] : []);
    return {rows: saved, definitions};
  } finally {database.close();}
}

function readDeliveryRecords(database: DatabaseSync) {
  const rows = database.prepare(`SELECT namespace, record_key, revision, hex(body) AS body
    FROM actql_records
    WHERE namespace IN ('client_local_read_evidence', 'publication_contract',
      'delivery_attempt', 'result_read_grant_usage', 'delivery_record_head')
    ORDER BY namespace, record_key`).all();
  return new Map(rows.map(row => [JSON.stringify([row.namespace, row.record_key]), row]));
}

function deliveryRecords() {
  const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
  try {
    return readDeliveryRecords(database);
  } finally {database.close();}
}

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
    const expectedPolicy = 'sha256:' + idHash(
      '{"version":"actql-installed-local-policy/0.1","name":"source-free-values"}');
    assert.equal(policy, expectedPolicy);
    assert.equal(JSON.parse(original.authorization).host_policy_cid, expectedPolicy);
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
try {
  if (entrance === 'local') client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
  else {
    const [key, cert] = await Promise.all(['host.key', 'host.crt'].map(name => readFile(join(directory, name))));
    setDefaultCACertificates([...trust, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({...installation,
      authenticate: token => token === 'Bearer foreign-principal-token' ? `${principalId}-foreign` : principalId});
    server = createServer({key, cert}, (request, response) => {
      operations++;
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
    client = await connect({mode: 'remote', token: 'fixture-token', endpoint});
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
      allow = false;
      try { await assert.rejects(Array.fromAsync(result.rows())); }
      finally { allow = true; }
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
      const {run_definition: definition} = JSON.parse(body);
      await writeFile(output, JSON.stringify({ref: selected.ref, state, rows, before, after, definition, counts: counts()}));
    } finally {database.close();}
  } else if (unsupportedWrite !== undefined) {
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submissionRef = client.newSubmission({nonce: unsupportedWrite});
    const intent = {kind: 'program', input: program, parameters: null} as const;
    const intentCid = 'sha256:' + createHash('sha256').update(canonicalJson({
      intent, version: 'actql-submitted-intent/0.1'}, {dataKeys: true})).digest('hex');
    const mode = entrance === 'local' ? 'local' : 'remote';
    const body = {...intent, intentCid, submissionRef, connection: {mode, owner: mode, consentRefs: [], runners: []},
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
    let refused;
    if (damagedAttemptId !== undefined) {
      assert.notEqual(damagedAttemptId, attemptId);
      await assert.rejects(result.deliveryAttempt(damagedAttemptId), error => {
        if (!(error instanceof ClientError)) return false;
        refused = error.code;
        return error.code === 'ClientHostFailure';
      });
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
      first, second, refused, ...(replayFormats ? {replays} : {}),
      admissions: before, records: [...records.values()], counters: {lost, readers, physicalStarts}}));
  } else {
    assert(phase !== undefined || completion !== undefined || failedReadCommitLoss ||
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
      const observed = [];
      for (const name of entrance === 'https' ? lookupFaultNames : lookupFaultNames.slice(0, -1)) {
        lookupFault = name;
        let failure: unknown;
        try { await result.deliveryAttempt(reader.attemptId); }
        catch (cause) { failure = cause; }
        const description = inspect(failure, {showHidden: true, depth: 8});
        const before = operations;
        const originalExplanation = explainDeliveryAttempt(failure);
        const error = failure instanceof ClientError;
        if (failure instanceof Error) Object.assign(failure, {code: 'Succeeded', message: 'Run failed', attemptId: 'edited'});
        const formats = (['text', 'html', 'json'] as const).map(format =>
          ({format, output: formatDeliveryAttempt(failure, {format})}));
        const copiedExplanationAbsent = explainDeliveryAttempt({...failure as object}) === undefined;
        const noOperations = before === operations;
        observed.push({name, error, description, originalExplanation, formats, copiedExplanationAbsent,
          afterFormatting: explainDeliveryAttempt(failure), originalAfterObservation: explainDeliveryAttempt(original),
          noOperations, state: reader.state(), status: (await run.status()).status, counts: counts(), failure});
      }
      lookupFault = undefined;
      allow = false;
      let denied: unknown;
      try {await result.deliveryAttempt(reader.attemptId);}
      catch (cause) {denied = cause;}
      allow = true;
      const denial = explainDeliveryAttempt(denied);
      const restored = await result.deliveryAttempt(reader.attemptId);
      await writeFile(output, JSON.stringify({ref: run.ref, endpoint: endpoint ?? 'actql:embedded',
        attemptId: reader.attemptId, admitted, original, restored, denial,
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
      const before = operations;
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
      const after = operations;
      const refusals = [];
      allow = false;
      try {
        for (const attempt of [reader.attemptId, missing]) {
          try {await result.deliveryAttempt(attempt);}
          catch (cause) {refusals.push((cause as {code?: string}).code);}
        }
      } finally {allow = true;}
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
      const iterator = reader[Symbol.asyncIterator]();
      try {
        assert.deepEqual(await iterator.next(), {done: false, value: {id: 1}});
        assert.deepEqual(await iterator.next(), {done: false, value: {id: 2}});
        await returningReader.promise;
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
        const publication = join(hostDirectory, 'publication');
        const filesBefore = beforeTerminal === undefined ? undefined : (await readdir(publication, {recursive: true})).sort();
        const transactions: NonNullable<typeof deliveryTransactions> = {before: new WeakMap(), writes: []};
        if (beforeTerminal !== undefined) {
          terminalReplyLoss = {id: reader.attemptId, state: 'succeeded'};
          deliveryTransactions = transactions;
        }
        const final = iterator.next();
        releaseReader.resolve();
        if (completion !== 'fail') {
          assert.deepEqual(await final, {done: true, value: undefined});
          assert.equal(reader.state(), 'complete');
        } else {
          await assert.rejects(final, (failure: {attemptId?: string; rowsYielded?: number}) =>
            failure.attemptId === reader.attemptId && failure.rowsYielded === 2);
          assert.equal(reader.state(), 'prefix');
          assert(completionRefusals > 0);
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
          const refusalsBeforeClose = completionRefusals;
          await assert.rejects(client.close(), (failure: {code?: string; cleanupPending?: boolean; cleanupHandle?: unknown}) =>
            failure.code === 'ClientCleanupPending' && failure.cleanupPending === true &&
            failure.cleanupHandle === undefined);
          assert(completionRefusals > refusalsBeforeClose);
          assert.equal(reader.state(), 'prefix');
          assert.deepEqual(admissions(), before);
          refuseCompletion = false;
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
          process.exit(0);
        }
      } finally {
        deliveryTransactions = undefined;
        releaseReader.resolve();
        await iterator.return?.();
        refuseCompletion = false;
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
      const publicationDirectory = join(hostDirectory, 'publication');
      const filesBeforeOpening = (await readdir(publicationDirectory, {recursive: true})).sort();
      const reader = result.rows();
      if (exitAfterStartCommit) beforeStartExit = {ref: run.ref, attemptId: reader.attemptId};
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
        assert.equal(staged.size - beforeOpening.size, 7);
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
          const attemptKey = idHash(reader.attemptId);
          const attemptCid = observed.attempt.delivery_attempt_cid;
          const grantCid = observed.attempt.result_read_grant_cid;
          const expected = [
            ['client_local_read_evidence', attemptKey],
            ['publication_contract', attemptCid],
            ['publication_contract', grantCid],
            ['publication_contract', observed.record.delivery_record_cid],
            ['delivery_attempt', attemptKey],
            ['result_read_grant_usage', grantCid],
            ['delivery_record_head', attemptCid],
          ].map(key => JSON.stringify(key)).sort();
          assert.deepEqual([...afterOpening.keys()].filter(key => !beforeOpening.has(key)).sort(), expected);
          assert.deepEqual(afterOpening, staged);
        } else {
          assert.deepEqual(observed, {kind: 'not_found'});
          assert.deepEqual(afterOpening, beforeOpening);
        }
        assert.deepEqual(await result.deliveryAttempt('different-original-attempt'), {kind: 'not_found'});
        allow = false;
        try {await assert.rejects(result.deliveryAttempt(reader.attemptId));}
        finally {allow = true;}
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
    DatabaseSync.prototype.exec = originalExec;
    setDefaultCACertificates(trust);
  }
}
