// Copied into a repository-external installation of only @actql/node.
import assert from 'node:assert/strict';
import {isDeepStrictEqual} from 'node:util';
import {spawn} from 'node:child_process';
import {createServer} from 'node:https';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {chmodSync, lstatSync} from 'node:fs';
import {isAbsolute, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';

import type {IncomingMessage, ServerResponse} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {Client, RunReference} from '@actql/node';
import type {ConfiguredHttpsAbi} from '../../adapters/host-node/configured-https-host.mjs';

type Command = {args: readonly string[]; pid: number | null; startedAt: string; endedAt: string;
  code: number | null; signal: NodeJS.Signals | null; terminationReason: string | null;
  stdout: string; stderr: string};
type Submission = ReturnType<Client['newSubmission']>;
type Ready = Extract<Awaited<ReturnType<Client['lookupSubmission']>>, {kind: 'ready'}>;
type NamedAnswer = {kind: string; requestName: string; attemptRef: unknown; intentCid: string;
  outcome: Ready; reason?: string};
type NamedInput = {programFile: string; requestName: string; submissionFile: string;
  requestId: string; attemptId: string};
type NamedAttempt = {answer?: NamedAnswer; unknownPid?: number | null};
type RunReply = {ref: RunReference; state: {status: string; run_id: string}};
const namedHostReplies = new Map<string, NamedAnswer>();
type Actor = NamedInput & {name: string; sql: string; rows: {id: number}[]; refFile: string;
  submission?: Submission; outcome?: Ready; admission?: Ready['admission']; unknownPid?: number | null};
type OriginalHostReceipt = {ownerPid: number; actors: Actor[]};

const executable = process.argv[2]; assert(executable);
const sharedClients = process.argv[3] === '--shared-clients';
const sharedSavedRestart = process.argv[3] === '--shared-saved-restart';
const pythonSdk = process.argv[3] === '--python-sdk';
const largeResultFresh = process.argv[3] === '--large-result-fresh';
const largeResultCold = process.argv[3] === '--large-result-cold';
assert(process.argv.length === 3 || (process.argv.length === 4 &&
  (sharedClients || sharedSavedRestart || largeResultFresh || largeResultCold)) ||
  (pythonSdk && process.argv.length === 6 && isAbsolute(process.argv[4])),
  'Unknown Remote Host fixture selection');
const root = process.cwd(), records: Command[] = [];
// Only the standalone acceptance harness selects this environment. The Host
// driver is separate; its Native children have no Node/npm/tool search path.
const standaloneHome = process.env.ACTQL_TEST_NATIVE_STANDALONE_HOME;
const standaloneRuntime = process.env.ACTQL_TEST_NATIVE_STANDALONE_RUNTIME;
const childEnvironment = standaloneHome === undefined ? undefined : {
  PATH: '', HOME: standaloneHome, TMPDIR: join(standaloneHome, 'tmp'), LANG: 'C',
  ...(standaloneRuntime === undefined ? {} : {ACTQL_NATIVE_LOCAL_RUNTIME: standaloneRuntime}),
};
const principal = 'operator', connection = 'cli';
const hostName = largeResultFresh || largeResultCold ? 'large-result-host-state' : 'host-state';
const hostDirectory = join(root, hostName);
const installedHost = (path: string) => new URL(path, import.meta.resolve('@actql/local-node/http-host')).href;

type BootstrapAbi = Pick<ConfiguredHttpsAbi,
  'clientInitializeInstalledConfiguredHttps' | 'clientCloseInstalledLocalRuntime'> &
  Parameters<typeof import('../../packages/local-node/shared-local-host.mjs').admitInstalledNodeOptions>[0];

async function initializeInstalledHost() {
  const shared: typeof import('../../packages/local-node/shared-local-host.mjs') =
    await import(installedHost('./shared-local-host.mjs'));
  const cleanup: typeof import('../../adapters/host-node/installed-host-cleanup.mjs') =
    await import(installedHost('./adapters/host-node/installed-host-cleanup.mjs'));
  const [{host: abi}, {runtime, artifact, io, filesystem}] = await Promise.all([
    shared.loadInstalledNodeHostAbi<BootstrapAbi>(), shared.loadInstalledNodeRuntimeOriginals(),
  ]);
  const selected = shared.admitInstalledNodeOptions(abi, {mode: 'local', owner: 'local'});
  assert.equal(selected.$tag, 1, 'Installed Host defaults must admit configured HTTPS startup');
  const permission = (entry_id: string, resource: string, ...operations: string[]) => ({
    connection: {any_of: [connection]}, entry_id, exclusions: [], operation: {any_of: operations},
    outcome: 'allow', principal: {any_of: [principal]}, resource: {any_of: [resource]},
  });
  const account = Buffer.from(JSON.stringify({
    account_id: principal, entries: [
      permission('cancel', 'run', 'cancel'),
      permission('compute-write', 'source-free-values', 'write'),
      permission('publish', 'run', 'publish', 'submit'),
      permission('result-main-read', 'result/main', 'read'),
      permission('run-read', 'run', 'read'),
    ], version: 'actql-execution-account-config/0.1',
  }));
  const opened = abi.clientInitializeInstalledConfiguredHttps(runtime, artifact, root, hostName, {
    principal, connection, account_wire: account, ttl_ms: 604800000, max_records: 100000,
    max_snapshot_bytes: 67108864n, max_retained_intent_bytes: 67108864n,
  }, selected._0, filesystem, io.nodeLocalCrypto(), io.openNodeConfiguredHttpsJournal, Date.now());
  const initialized = await cleanup.retainInstalledRuntimeOpening(opened,
    original => abi.clientCloseInstalledLocalRuntime(original), (code, cause) => new Error(code, {cause}));
  await initialized.close();
}

// The release parent has already installed the selected SDK. Its configured
// genesis owns the fresh Journal for the configured HTTPS Host.
// A cold reopen must use the directory left by the first original owner.
if (largeResultFresh) assert.equal(lstatSync(hostDirectory, {throwIfNoEntry: false}), undefined);
if (!sharedSavedRestart && !largeResultCold && lstatSync(hostDirectory, {throwIfNoEntry: false}) === undefined) {
  // The installed SDK's configuration owner requires a private parent.
  chmodSync(root, 0o700);
  await initializeInstalledHost();
}

let computes = 0;
const sharedDispatches: RunReference[] = [];
function readOverlap(first: RunReference, second: RunReference) {
  const db = new DatabaseSync(join(hostDirectory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    return db.prepare(`WITH originals AS (
      SELECT json_extract(CAST(body AS TEXT), '$.run_state_original') AS original
      FROM actql_records WHERE namespace = 'client_submitted_intents'
    ), states AS (
      SELECT json_extract(original, '$.run_definition_cid') AS runDefinitionCid,
        json_extract(original, '$.state') AS state FROM originals
    )
    SELECT DISTINCT runDefinitionCid, json_extract(state, '$.status') AS status,
      json_extract(state, '$.control.physical_stop') AS physicalStop
    FROM states WHERE runDefinitionCid IN (?, ?) ORDER BY runDefinitionCid`)
      .all(first.runDefinitionCid, second.runDefinitionCid).map(row => ({...row}));
  } finally {db.close();}
}
let overlap: ReturnType<typeof readOverlap> | undefined;
let overlapFailure: unknown;
const operatorAccount = await readFile(join(hostDirectory, 'source', 'account.json'));
let accountAvailable = true;
const host = await openInstalledRemoteHttpHost({
  directory: hostDirectory,
  authenticate: header => header === 'Bearer fixture-token' ? principal : undefined,
  authorization: {
    principal, connection, realization: 'source-free-values',
    currentAccount: subject => subject === principal && accountAvailable ? operatorAccount : undefined,
    observe(event, {ref}) {
      if (event !== 'physical_start_reserved') return;
      computes++;
      if (sharedClients) sharedDispatches.push(ref);
      // The adopted observer cannot block dispatch. Preserve the requirement
      // that both originals are in flight when the second claims physical start.
      if (sharedClients && sharedDispatches.length === 2) {
        try {overlap = readOverlap(sharedDispatches[0], ref);}
        catch (error) {overlapFailure = error;}
      }
    },
  },
});
const certificate = await readFile('remote.crt');
let loseNamedReply = false, lostNamedStatus: number | undefined, lostNamedReplies = 0, namedSubmissions = 0;
function observeNamedReply(request: IncomingMessage, response: ServerResponse) {
  if (request.url === '/actql/client/0.1/submit-named-intent') {
    namedSubmissions++;
    if (loseNamedReply) {
      loseNamedReply = false;
      // Drop only this actual Host reply, after its original operation reaches
      // response completion. There is no replacement reply or automatic resend.
      response.end = () => {
        lostNamedStatus = response.statusCode;
        lostNamedReplies++;
        response.destroy();
        return response;
      };
    } else {
      const end = response.end.bind(response);
      response.end = ((chunk: string | Buffer, ...args: unknown[]) => {
        const reply: NamedAnswer = JSON.parse(chunk.toString());
        assert(reply.attemptRef && typeof reply.attemptRef === 'object' && 'attemptId' in reply.attemptRef);
        assert.equal(typeof reply.attemptRef.attemptId, 'string');
        namedHostReplies.set(reply.attemptRef.attemptId as string, reply);
        return Reflect.apply(end, response, [chunk, ...args]);
      }) as typeof response.end;
    }
  }
  host.handler(request, response);
}
const server = createServer({key: await readFile('remote.key'), cert: certificate,
  ca: certificate, requestCert: true, rejectUnauthorized: true}, sharedClients ? observeNamedReply : host.handler);
await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
// The independent SDK client uses its standard server-authenticated HTTPS
// transport against the same Host owner.
const schemaServer = createServer({key: await readFile('remote.key'), cert: certificate},
  host.handler);
await new Promise<void>(resolve => schemaServer.listen(0, '127.0.0.1', resolve));
await writeFile('connection.json', JSON.stringify({mode: 'remote', owner: 'remote', durability: 'durable', consentRefs: [], runners: []}));
await writeFile('token.txt', 'fixture-token\n', {mode: 0o600});
await writeFile('query.sql', 'SELECT 1 AS id UNION ALL SELECT 2 AS id ORDER BY id');
const selectedHttpLibrary = process.env.ACTQL_TEST_NATIVE_HTTP_LIBRARY;
if (selectedHttpLibrary !== undefined) assert(isAbsolute(selectedHttpLibrary), 'Use the admitted installed HTTP member');
if (pythonSdk) assert(selectedHttpLibrary, 'Python and Native acceptance requires the verified Remote HTTPS component');
const compatibilityHttpLibrary = process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4';
function remoteArguments(connectionDirectory: string, selectedEndpoint = endpoint) {
  return ['--endpoint', selectedEndpoint, '--connection-root', connectionDirectory, '--connection-file', 'connection.json',
    '--token-root', root, '--token-file', 'token.txt', '--http-library',
    pythonSdk ? selectedHttpLibrary! : selectedHttpLibrary ?? compatibilityHttpLibrary,
    '--ca', join(root, 'remote.crt'), '--cert', join(root, 'remote.crt'), '--key', join(root, 'remote.key')];
}
const common = remoteArguments(root);
let commandWrites = Promise.resolve();
async function capture(command: string, argv: readonly string[], args: readonly string[], cwd = root) {
  const startedAt = new Date().toISOString();
  const record = await new Promise<Command>((resolve, reject) => {
    const child = spawn(command, argv, {cwd, env: childEnvironment, stdio: ['ignore', 'pipe', 'pipe']});
    let stdout = '', stderr = '', bytes = 0, terminationReason: string | null = null;
    const timer = setTimeout(() => {terminationReason = 'original-child-timeout'; child.kill('SIGTERM');}, 30_000);
    const append = (chunk: Buffer, error: boolean) => {
      bytes += chunk.length;
      if (bytes > 8 * 1024 * 1024) {terminationReason = 'output-limit'; child.kill('SIGTERM');}
      else if (error) stderr += chunk; else stdout += chunk;
    };
    child.stdout.on('data', chunk => append(chunk, false)); child.stderr.on('data', chunk => append(chunk, true));
    child.once('error', error => {clearTimeout(timer); reject(error);});
    child.once('close', (code, signal) => {clearTimeout(timer); resolve({args, pid: child.pid ?? null, startedAt, endedAt: new Date().toISOString(), code, signal, terminationReason, stdout, stderr});});
  });
  records.push(record);
  // Serialize only evidence-file replacement, never the actual Native calls.
  const complete = JSON.stringify(records, null, 2);
  commandWrites = commandWrites.then(() => writeFile(sharedSavedRestart ? 'native-restart-commands.json' : 'native-commands.json', complete));
  await commandWrites;
  assert.equal(record.signal, null);
  assert.equal(record.terminationReason, null);
  return record;
}
async function runCaptured(command: string, argv: readonly string[], args = argv, cwd = root) {
  const record = await capture(command, argv, args, cwd);
  assert.equal(record.code, 0, `${args[0]}: ${record.stderr}`);
  return record.stdout;
}
function run(...args: string[]) {return runCaptured(executable!, [...common, ...args], args);}
// Concurrent actors finish under their original child bounds even when a peer
// fails. Preserve the first actual failure instead of closing their shared Host
// while another original command is still running.
async function parallel<Value>(commands: (() => Promise<Value>)[]) {
  let firstFailure;
  const results = await Promise.allSettled(commands.map(command => command().catch(error => {
    firstFailure ??= error; throw error;
  })));
  if (firstFailure !== undefined) throw firstFailure;
  return results.map(result => (result as PromiseFulfilledResult<Value>).value);
}
const sharedQueries = [
  {name: 'first', sql: 'SELECT 7 AS id', rows: [{id: 7}]},
  {name: 'second', sql: 'SELECT 19 AS id UNION ALL SELECT 23 AS id ORDER BY id', rows: [{id: 19}, {id: 23}]},
];

const namedReceipt = 'native-shared-host-acceptance.json';
const restartReceipt = 'native-shared-host-restart-acceptance.json';

async function submitSharedNamed({programFile, requestName, submissionFile, requestId, attemptId}: NamedInput, mayLoseReply = false): Promise<NamedAttempt> {
  const args = ['run', '--json', '--program-file', programFile, '--format', 'sql',
    '--request-name', requestName, '--submission-ref-file', submissionFile, '--request-id', requestId,
    '--operation-attempt-id', attemptId];
  const record = await capture(executable!, [...common, ...args], args);
  if (mayLoseReply && record.code === 1) {
    assert.equal(record.stdout, '');
    assert(record.stderr.includes(`SubmissionUnknown submission-ref-file=${submissionFile}`), record.stderr);
    assert.doesNotMatch(record.stderr, /CleanupPending/u);
    return {unknownPid: record.pid};
  }
  const answer = namedHostReplies.get(attemptId);
  assert(answer, `${args[0]}: ${record.stderr}`);
  namedHostReplies.delete(attemptId);
  const output: RunReply | NamedAnswer = JSON.parse(record.stdout);
  if (answer.kind === 'observed' && answer.outcome.kind === 'ready') {
    assert.equal(record.code, 0, record.stderr);
    assert('state' in output);
    assert.deepEqual(output.ref, answer.outcome.admission.ref);
    assert.equal(output.state.status, 'succeeded');
  } else {
    assert.equal(record.code, answer.kind === 'conflict' ? 1 : 0, record.stderr);
    assert.deepEqual(output, answer);
  }
  assert.equal(answer.requestName, requestName);
  assert.deepEqual(answer.attemptRef, {operation: 'submit', attemptId});
  return {answer};
}

async function namedSubmissionCase() {
  const actors: Actor[] = sharedQueries.map(query => ({...query,
    programFile: `query-${query.name}.sql`, requestId: `native-shared-${query.name}`,
    requestName: `native-shared-name-${query.name}`, attemptId: `native-shared-submit-${query.name}`,
    submissionFile: `submission-${query.name}.json`, refFile: `run-${query.name}.json`}));
  await parallel(actors.map(actor => async () => {
    actor.submission = JSON.parse(await run('new-submission', '--request-id', actor.requestId));
    await writeFile(actor.submissionFile, JSON.stringify(actor.submission), {mode: 0o600});
  }));
  loseNamedReply = true;
  await parallel(actors.map(actor => async () => {
    await writeFile(actor.programFile, actor.sql, {flag: 'wx'});
    const {answer, unknownPid} = await submitSharedNamed(actor, true);
    if (answer === undefined) {
      // This separate child reads the submitted original reference. It sends
      // no new name, attempt or intent after the uncertain acceptance.
      actor.unknownPid = unknownPid;
      actor.outcome = JSON.parse(await run('lookup-submission', '--submission-ref-file', actor.submissionFile));
    } else {
      assert.equal(answer.kind, 'observed');
      actor.outcome = answer.outcome;
    }
    assert.equal(actor.outcome!.kind, 'ready');
    assert.deepEqual(actor.outcome!.submissionRef, actor.submission);
    actor.admission = actor.outcome!.admission;
    assert(actor.admission!.ref);
    // Preserve each actual original reference before its first wait.
    await writeFile(actor.refFile, JSON.stringify(actor.admission!.ref), {mode: 0o600});
  }));
  const lost = actors.filter(actor => actor.unknownPid !== undefined);
  assert.equal(lost.length, 1);
  const originalLookup = records.find(({args}) =>
    args[0] === 'lookup-submission' && args[2] === lost[0].submissionFile);
  assert(originalLookup?.pid! > 0);
  assert.notEqual(originalLookup!.pid, lost[0].unknownPid);
  assert.equal(lostNamedReplies, 1);
  assert.equal(lostNamedStatus, 200);
  assert.equal(namedSubmissions, actors.length, 'Original lookup must not resend the uncertain submission');
  assert.notDeepEqual(actors[0].admission!.ref, actors[1].admission!.ref);
  await parallel(actors.map(actor => async () => {
    assert.equal(JSON.parse(await run('wait', '--ref-file', actor.refFile)).status, 'succeeded');
    const rows = (await run('read', '--ref-file', actor.refFile, '--result-name', 'main',
      '--attempt-id', `native-shared-first-read-${actor.name}`)).trimEnd().split('\n').map(JSON.parse as (text: string) => unknown);
    assert.deepEqual(rows, actor.rows);
  }));
  assert.equal(sharedDispatches.length, actors.length, 'Only the original submissions dispatch');
  const detached = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(schemaServer.address() as AddressInfo).port}/`,
    token: 'fixture-token', durability: 'durable'});
  try {
    const attached = await detached.attach(actors[0].admission!.ref);
    assert.deepEqual((await attached.result('main').describe()).columns,
      [{name: 'id', contract: {type: 'number', nullable: false}}]);
  } finally {await detached.close();}
  // A detached SDK client and exited Native commands do not close the Owner.
  // These are separate NEW Native processes reading SAME original references.
  await parallel(actors.map(actor => async () => {
    const attached = JSON.parse(await run('attach', '--ref-file', actor.refFile));
    assert.deepEqual(attached.ref, actor.admission!.ref);
    const lookup = JSON.parse(await run('lookup-submission', '--submission-ref-file', actor.submissionFile));
    assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.admission!.ref, actor.admission!.ref);
    const rows = (await run('read', '--ref-file', actor.refFile, '--result-name', 'main',
      '--attempt-id', `native-shared-saved-read-${actor.name}`)).trimEnd().split('\n').map(JSON.parse as (text: string) => unknown);
    assert.deepEqual(rows, actor.rows);
  }));
  const [original, other] = actors;
  const proposals = [['duplicate', original.programFile], ['conflict', other.programFile]];
  const propose = ([kind, programFile]: string[]) => async () => {
    const requestId = `native-shared-${kind}`, submissionFile = `submission-${kind}.json`;
    const candidate = JSON.parse(await run('new-submission', '--request-id', requestId));
    assert.notDeepEqual(candidate, original.submission);
    await writeFile(submissionFile, JSON.stringify(candidate), {mode: 0o600, flag: 'wx'});
    const {answer} = await submitSharedNamed({programFile, requestId, submissionFile,
      requestName: original.requestName, attemptId: `native-shared-attempt-${kind}`});
    return answer;
  };
  const [duplicate, conflict] = await parallel(proposals.map(propose));
  assert.equal(duplicate!.kind, 'observed');
  assert.equal(duplicate!.intentCid, original.outcome!.intentCid);
  assert.equal(duplicate!.outcome.kind, 'ready');
  assert.deepEqual(duplicate!.outcome.submissionRef, original.submission);
  assert.deepEqual(duplicate!.outcome.admission!.ref, original.admission!.ref);
  assert.equal(conflict!.kind, 'conflict');
  assert.equal(conflict!.reason, 'intent');
  assert.equal(conflict!.intentCid, other.outcome!.intentCid);
  assert.notEqual(conflict!.intentCid, original.outcome!.intentCid);
  assert.equal(namedSubmissions, actors.length + 2);

  const lostAlias = {programFile: original.programFile, requestName: original.requestName,
    submissionFile: 'submission-lost-alias.json', requestId: 'native-shared-lost-alias',
    attemptId: 'native-shared-attempt-lost-alias'};
  const candidate = JSON.parse(await run('new-submission', '--request-id', lostAlias.requestId));
  assert.notDeepEqual(candidate, original.submission);
  await writeFile(lostAlias.submissionFile, JSON.stringify(candidate), {mode: 0o600, flag: 'wx'});
  loseNamedReply = true;
  const {answer: aliasAnswer, unknownPid: aliasPid} = await submitSharedNamed(lostAlias, true);
  assert.equal(aliasAnswer, undefined);
  assert(aliasPid! > 0);
  assert.equal(lostNamedReplies, 2);
  assert.equal(lostNamedStatus, 200);
  const unresolvedAlias = JSON.parse(await run('lookup-submission', '--submission-ref-file', lostAlias.submissionFile));
  assert.deepEqual(unresolvedAlias, {kind: 'unresolvable', submissionRef: candidate,
    problem: {code: 'submission_history_unresolvable'}});
  const aliasLookup = records.at(-1);
  assert(aliasLookup!.pid! > 0);
  assert.notEqual(aliasLookup!.pid!, aliasPid);
  const retainedOriginal = JSON.parse(await run('lookup-submission', '--submission-ref-file', original.submissionFile));
  assert.equal(retainedOriginal.kind, 'ready');
  assert.deepEqual(retainedOriginal.submissionRef, original.submission);
  assert.equal(retainedOriginal.intentCid, original.outcome!.intentCid);
  assert.deepEqual(retainedOriginal.admission!.ref, original.admission!.ref);
  assert.equal(namedSubmissions, actors.length + 3, 'Lookups must never resend either lost reply');
  assert.equal(computes, actors.length, 'Named duplicate, conflict and Saved reads must not dispatch again');
  assert.equal(sharedDispatches.length, actors.length);
  for (const actor of actors) {
    assert(sharedDispatches.some(ref => isDeepStrictEqual(ref, actor.admission!.ref)),
      'The dispatch must belong to the original Run');
  }
  await writeFile(namedReceipt, JSON.stringify({
    version: 'actql-native-shared-host-acceptance/0.1',
    scope: 'parallel-named-lost-reply-recovery-and-saved-client-detach', ownerPid: process.pid, actors, computes,
    named: {duplicate, conflict, namedSubmissions, lostNamedReplies, lostNamedStatus,
      lostAcceptedCandidate: {unknownPid: lost[0].unknownPid, lookupPid: originalLookup!.pid},
      lostAlias: {unknownPid: aliasPid, lookupPid: aliasLookup!.pid!, unresolvedAlias, retainedOriginal}},
    sharedDispatches, ...(sharedClients ? {physicalOverlapAtSecondStart: overlap ?? null} : {}),
    sdkClientCloseReturned: true, operations: records,
    unexecuted: ['active-cancel-isolation', 'client-crash', 'owner-restart'],
  }, null, 2));
}
// A new explicit owner opens the original successful state only after the
// first owner has actually exited. No submission or execution is reconstructed.
async function sharedSavedRestartCase() {
  const original: OriginalHostReceipt = JSON.parse(await readFile(namedReceipt, 'utf8'));
  assert.notEqual(process.pid, original.ownerPid);
  assert.equal(original.actors.length, sharedQueries.length);
  for (const {name, rows: expected} of sharedQueries) {
    const actor = original.actors.find(actor => actor.name === name);
    assert(actor);
    const ref = JSON.parse(await readFile(actor.refFile, 'utf8'));
    assert.deepEqual(ref, actor.admission!.ref);
    const attached = JSON.parse(await run('attach', '--ref-file', actor.refFile));
    assert.deepEqual(attached.ref, ref);
    const lookup = JSON.parse(await run('lookup-submission', '--submission-ref-file', actor.submissionFile));
    assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.admission!.ref, ref);
    assert.equal(JSON.parse(await run('status', '--ref-file', actor.refFile)).status, 'succeeded');
    const rows = (await run('read', '--ref-file', actor.refFile, '--result-name', 'main',
      '--attempt-id', `native-shared-restarted-read-${actor.name}`)).trimEnd().split('\n').map(JSON.parse as (text: string) => unknown);
    assert.deepEqual(rows, expected);
  }
  assert.equal(computes, 0, 'Owner restart and Saved reads must not dispatch another Compute');
  await writeFile(restartReceipt, JSON.stringify({
    version: 'actql-native-shared-host-restart-acceptance/0.1',
    scope: 'explicit-owner-restart-after-graceful-exit', originalOwnerPid: original.ownerPid,
    ownerPid: process.pid, originalActors: original.actors.map(actor => actor.name), computes,
    operations: records,
    unexecuted: ['owner-crash-recovery', 'active-cancel-isolation', 'client-crash'],
  }, null, 2), {flag: 'wx'});
}
let client: Client | undefined;
async function pythonSdkCase() {
  const [python, version] = process.argv.slice(4);
  const nativeDirectory = join(root, 'native-client'), pythonDirectory = join(root, 'python-client');
  await mkdir(nativeDirectory); await mkdir(pythonDirectory);
  // Native argument files must be single members of their admitted root.
  await writeFile(join(nativeDirectory, 'connection.json'), await readFile(join(root, 'connection.json')), {flag: 'wx'});
  const nativeRemote = remoteArguments(nativeDirectory);
  const native = (...args: string[]) => runCaptured(executable!, [...nativeRemote, ...args], args, nativeDirectory);
  const sdk = (operation: string, ...args: string[]) => runCaptured(python,
    ['-I', '-B', join(root, 'python-sdk-native-acceptance.py'), operation, version, endpoint,
      join(root, 'remote.crt'), join(root, 'remote.key'), join(root, 'token.txt'), ...args], [operation], pythonDirectory);
  const save = async (name: string, value: unknown) =>
    writeFile(join(nativeDirectory, name), JSON.stringify(value), {mode: 0o600, flag: 'wx'});
  client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(schemaServer.address() as AddressInfo).port}/`,
    token: 'fixture-token', durability: 'durable'});
  const verifySchema = async (ref: RunReference) => {
    const execution = await client!.attach(ref);
    assert.deepEqual((await execution.result('main').describe()).columns,
      [{name: 'id', contract: {type: 'number', nullable: false}}]);
  };

  const pythonRef = JSON.parse(await sdk('submit')) as RunReference;
  assert.equal(computes, 1, 'The Python submission must complete one original Compute');
  await save('python-run.json', pythonRef);
  assert.deepEqual(JSON.parse(await native('attach', '--ref-file', 'python-run.json')).ref, pythonRef);
  assert.equal(JSON.parse(await native('status', '--ref-file', 'python-run.json')).status, 'succeeded');
  const pythonRows = (await native('read', '--ref-file', 'python-run.json', '--result-name', 'main',
    '--attempt-id', 'python-native-read-python')).trimEnd().split('\n').map(JSON.parse as (text: string) => unknown);
  assert.deepEqual(pythonRows, [{id: 41}, {id: 42}]);
  await verifySchema(pythonRef);
  assert.equal(computes, 1, 'Native reopening the Python Run must not dispatch Compute');

  const submission = JSON.parse(await native('new-submission', '--request-id', 'python-native-native-submit'));
  await save('native-submission.json', submission);
  await writeFile(join(nativeDirectory, 'native-query.sql'), 'SELECT 17 AS id UNION ALL SELECT 29 AS id ORDER BY id', {flag: 'wx'});
  const accepted = JSON.parse(await native('run', '--json', '--program-file', 'native-query.sql', '--format', 'sql',
    '--submission-ref-file', 'native-submission.json', '--request-id', 'python-native-native-submit',
    '--operation-attempt-id', 'python-native-native-original'));
  assert(accepted.ref);
  assert.equal(accepted.state.status, 'succeeded');
  assert.notDeepEqual(accepted.ref, pythonRef);
  await save('native-run.json', accepted.ref);
  assert.equal(JSON.parse(await native('wait', '--ref-file', 'native-run.json')).status, 'succeeded');
  assert.equal(computes, 2, 'The Native submission must complete one original Compute');
  assert.deepEqual(JSON.parse(await sdk('observe', join(nativeDirectory, 'native-run.json'))), [{id: 17}, {id: 29}]);
  await verifySchema(accepted.ref);
  assert.equal(computes, 2, 'Python reopening the Native Run must not dispatch Compute');
  console.log('Installed Client and AsyncClient / Native CLI: same original Runs, status, Result schema and rows, no redispatch');
}

async function verifyMissingAccount(source: readonly string[]) {
  assert(operatorAccount);
  const originalComputes = computes;
  accountAvailable = false;
  const paths: (string | undefined)[] = [];
  const missingServer = createServer({key: await readFile('remote.key'), cert: certificate,
    ca: certificate, requestCert: true, rejectUnauthorized: true}, (request, response) => {
    paths.push(request.url);
    return host.handler(request, response);
  });
  try {
    await new Promise<void>(resolve => missingServer.listen(0, '127.0.0.1', resolve));
    const missingEndpoint = `https://127.0.0.1:${(missingServer.address() as AddressInfo).port}/`;
    const authorizationArgs = remoteArguments(root, missingEndpoint);
    for (const args of [
      ['new-submission', '--request-id', 'native-release-missing-account'],
      ['run', '--json', '--program-file', 'query.sql', '--format', 'sql',
        '--submission-ref-file', 'submission.json', '--request-id', 'native-release-query',
        '--operation-attempt-id', 'native-release-missing-account'],
    ]) {
      const refused = await capture(executable!, [...authorizationArgs, ...args], args);
      assert.equal(refused.code, 1);
      assert.equal(refused.stdout, '');
      assert.equal(refused.stderr.trim(), 'actql-native-client: SubmissionEpochUnavailable');
    }
    const explain = ['explain', ...source];
    const refused = await capture(executable!, [...authorizationArgs, ...explain], explain);
    assert.equal(refused.code, 1);
    assert.equal(refused.stdout, '');
    assert.equal(refused.stderr.trim(), 'actql-native-client: RunObservationAccessDenied');
    assert.deepEqual(paths, ['/actql/client/0.1/connect', '/actql/client/0.1/connect',
      '/actql/client/0.1/connect', '/actql/client/0.1/static-explanation']);
  } finally {
    accountAvailable = true;
    missingServer.closeAllConnections();
    await new Promise<void>(resolve => missingServer.close(() => resolve()));
  }
  assert.equal(computes, originalComputes, 'A Host without its current Account must not dispatch');
}

async function singleClientCase() {
  assert.equal(JSON.parse(await run('connect')).mode, 'remote');
  client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(schemaServer.address() as AddressInfo).port}/`,
    token: 'fixture-token', durability: 'durable'});
  const program = await readFile('query.sql', 'utf8');
  const source = ['--program-file', 'query.sql', '--format', 'sql', '--json'];
  assert.deepEqual(JSON.parse(await run('check', ...source)),
    await client.check(program, {kind: 'text', format: 'sql', scope: 'bound_input'}));
  assert.deepEqual(JSON.parse(await run('explain', ...source)), await client.explain(program, {format: 'sql'}));
  assert.deepEqual(JSON.parse(await run('checkpoint', 'list')), await client.checkpoints());
  assert.equal(computes, 0);
  const original = JSON.parse(await run('new-submission', '--request-id', 'native-release-query'));
  await writeFile('submission.json', JSON.stringify(original), {mode: 0o600});
  const accepted = JSON.parse(await run('run', ...source,
    '--submission-ref-file', 'submission.json', '--request-id', 'native-release-query',
    '--operation-attempt-id', 'native-release-submit-invocation'));
  assert(accepted.ref);
  await writeFile('run.json', JSON.stringify(accepted.ref), {mode: 0o600});
  assert.equal(JSON.parse(await run('wait', '--ref-file', 'run.json')).status, 'succeeded');
  assert.equal(JSON.parse(await run('status', '--ref-file', 'run.json')).status, 'succeeded');
  const attached = JSON.parse(await run('attach', '--ref-file', 'run.json')); assert.deepEqual(attached.ref, accepted.ref);
  const lookup = JSON.parse(await run('lookup-submission', '--submission-ref-file', 'submission.json'));
  assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.admission!.ref, accepted.ref);
  const selection = ['--ref-file', 'run.json'];
  const rows = (await run('result', ...selection, '--result', 'main', '--attempt-id', 'native-release-read'))
    .trimEnd().split('\n').map(JSON.parse as (text: string) => unknown);
  assert.deepEqual(rows, [{id: 1}, {id: 2}]);
  const delivery = JSON.parse(await run('delivery-attempt', '--ref-file', 'run.json',
    '--result-name', 'main', '--attempt-id', 'native-release-read'));
  assert.equal(delivery.kind, 'found');
  assert.equal(delivery.attempt.attempt_id, 'native-release-read');
  assert.equal(delivery.record.state, 'succeeded');
  assert(delivery.hostReleaseReceipt, 'The real Host must retain its Result release evidence');
  const execution = await client.attach(accepted.ref);
  const status = await execution.status();
  assert.equal(accepted.state.run_id, status.run_id);
  assert.equal(accepted.state.status, 'succeeded');
  const watched = JSON.parse(await run('status', ...selection, '--watch', '--until', 'final', '--json'));
  // Separate reads timestamp the same availability fact independently.
  function terminalFacts({updated_at, result_availability, ...facts}: typeof status) {
    assert(Number.isFinite(Date.parse(updated_at)));
    assert.deepEqual(result_availability, {
      main: {state: 'available', reason: 'confirmed_present', observed_at: updated_at},
    });
    return facts;
  }
  assert.deepEqual(terminalFacts(watched), terminalFacts(status));
  assert.deepEqual(JSON.parse(await run('inspect', ...selection)), await execution.inspect());
  assert.deepEqual(JSON.parse(await run('explain', ...selection, '--json')), await execution.explain());
  assert.deepEqual(rows, await execution.result('main').all());
  const relevant = records.filter(record => ['run', 'result', 'inspect'].includes(record.args[0]));
  assert.equal(relevant.length, 3);
  assert.equal(new Set([process.pid, ...relevant.map(record => record.pid)]).size, 4);
  assert.deepEqual((await execution.result('main').describe()).columns,
    [{name: 'id', contract: {type: 'number', nullable: false}}]);
  const cancellation = JSON.parse(await run('cancel', '--ref-file', 'run.json', '--cancel-id', 'native-release-terminal-cancel',
    '--expected-revision', String(attached.revision),
    '--operation-attempt-id', 'native-release-terminal-invocation'));
  assert.equal(cancellation.kind, 'already_satisfied');
  assert.deepEqual(cancellation.attemptRef, {operation: 'cancel', attemptId: 'native-release-terminal-invocation'});
  assert.equal(cancellation.cancellation.kind, 'already_terminal');
  const cancelled = JSON.parse(await run('lookup-cancellation', '--ref-file', 'run.json', '--cancel-id', 'native-release-terminal-cancel',
    '--expected-revision', String(attached.revision)));
  assert.equal(cancelled.kind, 'found'); assert.deepEqual(cancelled.cancellation, cancellation.cancellation);
  assert.equal(computes, 1, 'Lookup, reads and terminal cancel must not start another Compute');
  await verifyMissingAccount(source);
  await writeFile('native-host-acceptance.json', JSON.stringify({version: 'actql-native-release-host-acceptance/0.1',
    rows, computes, operations: records}, null, 2));
  console.log('Installed Native Remote CLI: real Host connect, submit, wait, lookup, Result/schema, terminal cancel and cleanup passed');
}
async function largeDefaultResultCase() {
  const {assertLargeDefaultResult, largeDefaultResultProgram} = await import('./large-default-result.mjs');
  client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(schemaServer.address() as AddressInfo).port}/`,
    token: 'fixture-token', durability: 'durable'});
  const savedFile = 'large-result-host-run.json';
  const signal = AbortSignal.timeout(30_000);
  let run;
  if (largeResultFresh) {
    run = await client.run(JSON.stringify(largeDefaultResultProgram), {format: 'json'});
    const state = await run.wait({signal});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
  } else {
    const saved: {ref: RunReference; ownerPid: number} = JSON.parse(await readFile(savedFile, 'utf8'));
    assert.notEqual(process.pid, saved.ownerPid);
    run = await client.attach(saved.ref);
    assert.deepEqual(run.ref, saved.ref);
    assert.equal((await run.status()).status, 'succeeded');
  }
  const result = assertLargeDefaultResult(await run.result('main').all({signal}));
  assert.equal(computes, largeResultFresh ? 1 : 0);
  if (largeResultFresh) {
    await writeFile(savedFile, JSON.stringify({ref: run.ref, ownerPid: process.pid}), {flag: 'wx'});
  }
  console.log(JSON.stringify({fixture: 'configured-https-large-default-result', fresh: largeResultFresh, ref: run.ref, ...result}));
}

try {
  if (largeResultFresh || largeResultCold) {
    await largeDefaultResultCase();
  } else if (sharedSavedRestart) {
    await sharedSavedRestartCase();
    console.log('Installed Native shared Host: explicit owner restart and SAME original Saved reads passed');
  } else if (sharedClients) {
    await namedSubmissionCase();
  } else if (pythonSdk) {
    await pythonSdkCase();
  } else {
    await singleClientCase();
  }
} finally {
  await client?.close();
  await new Promise<Error | undefined>(resolve => schemaServer.close(resolve));
  await new Promise<Error | undefined>(resolve => server.close(resolve));
  await host.close();
}
if (standaloneHome !== undefined || sharedClients || sharedSavedRestart) {
  // All original explicit close calls above returned before this observation.
  // The parent observes this SAME still-live Host process, then acknowledges.
  console.log(JSON.stringify({stage: 'closed', pid: process.pid, clientCloseReturned: true, hostCloseReturned: true}));
  const acknowledgement = await new Promise(resolve => {
    let input = ''; process.stdin.setEncoding('utf8');
    process.stdin.on('data', chunk => {input += chunk; if (input.includes('\n')) resolve(input);});
    process.stdin.once('end', () => resolve(input));
  });
  assert.equal(acknowledgement, 'observed\n');
  console.log(JSON.stringify({stage: 'close-observation-ack', pid: process.pid}));
}
if (sharedClients) {
  if (overlapFailure !== undefined) throw new Error('Unable to read both original Runs at the second physical start',
    {cause: overlapFailure});
  const evidence = `Original Runs at the second physical start: ${JSON.stringify(overlap ?? null)}`;
  assert.ok(overlap, evidence);
  assert.deepEqual(overlap.map(state => state.runDefinitionCid), sharedDispatches.map(ref => ref.runDefinitionCid).sort(),
    evidence);
  assert.ok(overlap.every(({status, physicalStop}) =>
    (status === 'preparing' || status === 'running') && physicalStop === 'unknown'), evidence);
  console.log('Installed Native shared Host: parallel named queries, conflict, original Saved and detached-client independence passed');
}
