import {originalSubmission, readySubmission, heldSubmission, submissionAttempt, submissionEpoch} from '../packages/sdk/submission-fixture.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {clientWireCorpus, connection, profile, ref}
  from './fixtures/client-wire-contract-corpus.mjs';
import {submissionCheckWireCorpus, submissionProgramCheckWireCorpus} from './fixtures/submission-check-wire-corpus.mjs';
import {validClientProfile, validClientAdmission, validRunRef,
  validClientConnection, validHeldRequest, validRequestLookup, validSubmitReply, validSubmissionRef,
  validSubmissionLookup, validSubmissionOutcome}
  from '../packages/client-wire/index.mjs';
import {execFileSync, spawn} from 'node:child_process';
import {createServer} from 'node:https';
import {createHash} from 'node:crypto';
import {chmod, copyFile, mkdir, mkdtemp, readFile, rm, writeFile}
  from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {isAbsolute, join} from 'node:path';
import type {AddressInfo} from 'node:net';

type CorpusCase = (typeof clientWireCorpus)[number] & {
  source?: string; declarations?: unknown; program?: unknown;
};
type WireConnection = Parameters<typeof validClientProfile>[1];
type SubmissionResponse = {kind: string; admission?: unknown; unresolvedHistory?: unknown;
  intentCid?: string; problem: {code: string}};
type RequestBody = Record<string, unknown> & {submissionRef?: {nonce?: string}};
type CapturedRequest = {url?: string; method?: string; authorization?: string; body: RequestBody};
type CommandResult = {code: number | null; signal: NodeJS.Signals | null; stdout: string; stderr: string};

// An optional, independently authored JSON array can add authority-evolution
// probes without rewriting this harness or deriving expectations from a product.
// Select named probes with the ordinary --test-name-pattern and nonzero wrapper.
const corpus: CorpusCase[] = [...clientWireCorpus, ...[...submissionCheckWireCorpus, ...submissionProgramCheckWireCorpus].map(entry =>
  ({...entry, requestId: 'independent-check'}))];
const extraCorpusFile = process.env.ACTQL_TEST_CLIENT_WIRE_EXTRA_CORPUS;
if (extraCorpusFile) {
  assert.ok(isAbsolute(extraCorpusFile), 'extra corpus path must be absolute');
  const extra = JSON.parse(await readFile(extraCorpusFile, 'utf8'));
  assert.ok(Array.isArray(extra) && extra.length > 0,
    'extra corpus must be a nonempty JSON array');
  corpus.push(...extra);
}
assert.ok(corpus.length > 0, 'the contract corpus must not be empty');
assert.equal(new Set(corpus.map(entry => entry.name)).size, corpus.length,
  'contract case names must be unique');
for (const entry of corpus) {
  assert.equal(typeof entry.name, 'string');
  assert.equal(typeof entry.expected, 'boolean');
  assert.ok(['profile', 'admission', 'run_ref', 'connection', 'lookup', 'held', 'submission']
    .includes(entry.kind), `unknown corpus kind: ${entry.kind}`);
  if (entry.kind === 'lookup' || entry.kind === 'held') {
    assert.equal(typeof entry.requestId, 'string');
    assert.ok(!entry.requestId!.includes('\0'),
      'NUL belongs in response JSON, never a process argument');
    assert.ok(['lookup-request', 'run'].includes(entry.operation!));
    assert.equal(entry.failureCode, entry.operation === 'run'
      ? 'SubmissionUnknown' : 'InvalidHostRequestLookup');
  }
}

const root = await mkdtemp(join(tmpdir(), 'actql-native-client-'));
const openssl = (...args: string[]) => execFileSync('openssl', args,
  {cwd: root, stdio: 'ignore'});
openssl('genrsa', '-out', 'ca.key', '2048');
openssl('req', '-x509', '-new', '-key', 'ca.key', '-out', 'ca.crt',
  '-subj', '/CN=ActQL Client Test CA', '-days', '1');
await writeFile(join(root, 'server.ext'),
  'subjectAltName=DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth\n');
await writeFile(join(root, 'client.ext'), 'extendedKeyUsage=clientAuth\n');
for (const [name, extension] of [['server', 'server.ext'],
  ['client', 'client.ext']]) {
  openssl('genrsa', '-out', `${name}.key`, '2048');
  openssl('req', '-new', '-key', `${name}.key`, '-out', `${name}.csr`,
    '-subj', `/CN=${name}`);
  openssl('x509', '-req', '-in', `${name}.csr`, '-CA', 'ca.crt',
    '-CAkey', 'ca.key', '-CAcreateserial', '-out', `${name}.crt`,
    '-days', '1', '-extfile', extension);
}

await writeFile(join(root, 'connection.json'), JSON.stringify(connection));
await writeFile(join(root, 'token.txt'), 'scoped-token');
let reply: unknown = profile;
let active: CorpusCase;
let reviewReply: unknown;
const completedState = {version: 'actql-run-state/0.1', run_id: 'wire-corpus-run',
  revision: 4, status: 'succeeded', updated_at: '2026-10-01T00:00:00.000Z',
  result_available: false, result_availability: {}, next_action: {kind: 'none'},
  control: {revision: 4, cancellation_requested: false, physical_stop: 'confirmed'}};
const requests: CapturedRequest[] = [];
function responseValue(entry: CorpusCase, body: RequestBody) {
  const submitted = entry.value as SubmissionResponse;
  if (entry.kind === 'submission' && entry.operation === 'run' &&
      ['not_accepted', 'preparation_failed'].includes(submitted.kind)) return {...submitted,
    submissionRef: body.submissionRef, intentCid: body.intentCid};
  if (entry.kind === 'submission' && entry.operation === 'run') return {
    ...readySubmission(body, submitted.admission), unresolvedHistory: submitted.unresolvedHistory};
  if (entry.kind === 'admission') return readySubmission(body, entry.value);
  if (entry.operation === 'run' && entry.kind === 'held') return heldSubmission(body, entry.value);
  return entry.kind === 'run_ref'
    ? {kind: 'found', requestId: 'fixed-request', ref: entry.value,
      durability: 'durable', lookupExpiresAt: '2026-10-04T10:00:00Z'}
    : entry.value;
}
const server = createServer({
  key: await readFile(join(root, 'server.key')),
  cert: await readFile(join(root, 'server.crt')),
  ca: await readFile(join(root, 'ca.crt')),
  requestCert: true, rejectUnauthorized: true,
}, async (request, response) => {
  let raw = '';
  for await (const chunk of request) raw += chunk;
  requests.push({url: request.url, method: request.method,
    authorization: request.headers.authorization, body: JSON.parse(raw)});
  response.writeHead(200, {'content-type': 'application/json'});
  const body = JSON.parse(raw);
  const original = request.url!.endsWith('/connect') ? reply
    : request.url!.endsWith('/checkpoint-review') ? reviewReply
      : request.url!.endsWith('/wait') ? completedState : responseValue(active, body);
  response.end(JSON.stringify(request.url!.endsWith('/submit-intent')
    ? submissionAttempt(body, original) : original));
});
const builtExecutable = process.env.ACTQL_TEST_NATIVE_CLIENT_BINARY ?? new URL(
  '../_build/native/release/build/actql/actql/cmd/native_client/native_client.exe',
  import.meta.url).pathname;
assert.ok(isAbsolute(builtExecutable), 'Native test binary path must be absolute');
const executable = join(root, 'actql-native-client');
await copyFile(builtExecutable, executable);
await chmod(executable, 0o755);
const emptyPath = join(root, 'empty-path');
await mkdir(emptyPath);
await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
const library = process.env.ACTQL_TEST_NATIVE_HTTP_LIBRARY ??
  (process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4');
const common = ['--endpoint', endpoint,
  '--connection-root', root, '--connection-file', 'connection.json',
  '--token-root', root, '--token-file', 'token.txt',
  '--http-library', library, '--ca', join(root, 'ca.crt'),
  '--cert', join(root, 'client.crt'), '--key', join(root, 'client.key')];

function runProcess(command: string, commandArgs: string[]) {
  return new Promise<CommandResult>((resolve, reject) => {
    // The installed binary must not rely on a repository cwd or find Node,
    // MoonBit, curl's CLI, or another build tool through PATH.
    const child = spawn(command, commandArgs, {cwd: root,
      env: {...process.env, PATH: emptyPath}});
    let stdout = '', stderr = '';
    child.stdout.setEncoding('utf8').on('data', data => { stdout += data; });
    child.stderr.setEncoding('utf8').on('data', data => { stderr += data; });
    child.once('error', reject);
    child.once('close', (code, signal) => resolve({code, signal, stdout, stderr}));
  });
}
const run = async (...args: string[]) => {
  if (args[0] === 'run') {
    const nonce = args[args.indexOf('--request-id') + 1];
    await writeFile(join(root, 'submission.json'), JSON.stringify(originalSubmission(nonce)));
    args.push('--submission-ref-file', 'submission.json', '--operation-attempt-id', 'wire-corpus-invocation');
  }
  return runProcess(executable, [...common, ...args]);
};

function jsOutcomes(entry: CorpusCase, selected: WireConnection): [string, boolean][] {
  const {value, requestId} = entry;
  switch (entry.kind) {
    case 'submission': return [[entry.operation === 'lookup-submission'
      ? 'validSubmissionLookup' : 'validSubmissionOutcome', entry.operation === 'lookup-submission'
      ? validSubmissionLookup(value, selected, originalSubmission(requestId!))
      : validSubmissionOutcome(value, selected, originalSubmission(requestId!),
        entry.source !== undefined ? (value as SubmissionResponse).intentCid : undefined, undefined)]];
    case 'profile': return [['validClientProfile',
      validClientProfile(value, selected)]];
    case 'admission': return [['validClientAdmission',
      validClientAdmission(value, selected)]];
    case 'run_ref': return [['validRunRef', validRunRef(value)]];
    case 'connection': return [['validClientConnection',
      validClientConnection(value)]];
    case 'lookup': return [['validRequestLookup',
      validRequestLookup(value, requestId!)]];
    case 'held': return [
      ['validHeldRequest', validHeldRequest(value, requestId!)],
      entry.operation === 'run'
        ? ['validSubmitReply', validSubmitReply(value, selected, requestId!)]
        : ['validRequestLookup', validRequestLookup(value, requestId!)],
    ];
    default: throw new Error(`unknown corpus kind: ${entry.kind}`);
  }
}
function commandArgs(entry: CorpusCase) {
  const requestId = entry.requestId ?? 'fixed-request';
  if (entry.operation === 'lookup-submission') return ['lookup-submission', '--submission-ref-file', 'submission.json'];
  if (entry.source !== undefined) return ['run', '--json', '--program-file', 'source.sql', '--format', 'sql',
    '--request-id', requestId, ...(entry.declarations ? ['--parameter-declarations-file', 'declarations.json'] : [])];
  if (entry.operation === 'attach') return ['attach', '--ref-file', 'ref.json'];
  if (entry.operation === 'run' || entry.kind === 'admission') {
    return ['run', '--json', '--program-file', 'program.json', '--format', 'json', '--request-id', requestId];
  }
  if (entry.operation === 'lookup-request' || entry.kind === 'run_ref') {
    return ['lookup-request', '--request-id', requestId];
  }
  return ['connect'];
}
function assertResponseBoundary(entry: CorpusCase, selected: WireConnection, actual: CommandResult) {
  const route = entry.operation === 'run' ? 'submit-intent'
    : entry.kind === 'admission' ? 'submit-intent'
      : entry.operation === 'lookup-submission' ? 'lookup-submission' : 'lookup-request';
  const waits = entry.expected && route === 'submit-intent' &&
    (entry.kind === 'admission' ||
      (entry.kind === 'submission' && (entry.value as SubmissionResponse).kind === 'ready'));
  assert.equal(actual.signal, null, 'Native must finish normally');
  assert.deepEqual(requests.map(request => request.url),
    ['/actql/client/0.1/connect', `/actql/client/0.1/${route}`,
      ...(waits ? ['/actql/client/0.1/wait'] : [])],
    'the exact response endpoint must be reached after valid negotiation');
  for (const request of requests) {
    assert.equal(request.method, 'POST');
    assert.equal(request.authorization, 'Bearer scoped-token');
    assert.deepEqual(request.body.connection, selected);
  }
  assert.equal(route === 'submit-intent' || route === 'lookup-submission'
    ? requests[1].body.submissionRef!.nonce : requests[1].body.requestId, entry.requestId ?? 'fixed-request',
    'the requested identity must reach the response endpoint unchanged');
  if (route === 'submit-intent') {
    assert.equal(requests[1].body.kind, 'aql');
    assert.equal((requests[1].body.input as {format: string}).format,
      entry.source !== undefined ? 'sql' : 'json');
    assert.deepEqual(requests[1].body.attemptRef,
      {operation:'submit', attemptId:'wire-corpus-invocation'});
  }
  if (entry.expected) {
    const submitted = entry.value as SubmissionResponse;
    if (entry.kind === 'submission' && ['not_accepted', 'preparation_failed'].includes(submitted.kind)) {
      assert.equal(actual.code, 1);
      assert.equal(actual.stderr, `actql-native-client: ${submitted.problem.code}\n`,
        'A valid negative submission must retain its original Owner problem, not transport uncertainty');
      assert.equal(actual.stdout, '');
      return;
    }
    assert.equal(actual.code, 0,
      `Native must accept the independent positive control: ${actual.stderr}`);
    assert.equal(actual.stderr, '');
    if (waits) {
      const admission = (entry.kind === 'admission' ? entry.value : submitted.admission) as {ref: unknown};
      assert.deepEqual(requests[2].body, {connection: selected, ref: admission.ref, until: null, since: null});
      assert.deepEqual(JSON.parse(actual.stdout), {ref: admission.ref, state: completedState});
    } else {
      assert.deepEqual(JSON.parse(actual.stdout), entry.kind === 'submission'
        ? responseValue(entry, requests[1].body) : entry.value,
        'Native must return the retained non-waiting response unchanged');
    }
  } else {
    assert.equal(actual.code, 1,
      `[check-mutation:submission-semantic-native] Native must reject at response validation: ${actual.stderr}`);
    const diagnostic = ['SubmissionUnknown', 'InvalidHostSubmissionLookup'].includes(entry.failureCode!)
      ? `${entry.failureCode} submission-ref-file=submission.json` : entry.failureCode;
    assert.equal(actual.stderr, `actql-native-client: ${diagnostic}\n`,
      '[check-mutation:submission-semantic-refusal] Argument, profile, transport, and spawn failures are not rejections');
    assert.equal(actual.stdout, '', 'a rejected response must not escape');
  }
}

try {
  await test('native HTTPS reads the exact Checkpoint review artifact', async () => {
    const checkpointCid = 'sha256:' + '8'.repeat(64);
    const content = Buffer.from('Independent checkpoint review\n');
    const artifactCid = 'sha256:' + createHash('sha256').update(content).digest('hex');
    reply = profile;
    const expected = {kind: 'review', checkpointCid, artifactCid, contentBase64: content.toString('base64'), byteLength: content.length};
    reviewReply = expected;
    requests.length = 0;
    const accepted = await run('checkpoint', 'review', checkpointCid, '--max-bytes', '64');
    assert.equal(accepted.code, 0, accepted.stderr);
    assert.deepEqual(JSON.parse(accepted.stdout), expected);
    assert.deepEqual(requests[1].body, {connection, checkpointCid, maxBytes: 64});
    reviewReply = {...expected, artifactCid: 'sha256:' + '9'.repeat(64)};
    const refused = await run('checkpoint', 'review', checkpointCid);
    assert.equal(refused.code, 1);
    assert.match(refused.stderr, /ReviewIntegrityFailed/u);
    assert.equal(refused.stdout, '');
  });
  await writeFile(join(root, 'program.json'), '{}');
  for (const entry of corpus) await test(entry.name, async () => {
    active = entry;
    requests.length = 0;
    const selected = (entry.kind === 'connection'
      ? entry.value : entry.selected ?? connection) as WireConnection;
    const command = commandArgs(entry);
    const submits = command[0] === 'run';
    reply = entry.kind === 'profile' ? entry.value
      : {...profile, mode: selected?.mode, owner: selected?.owner,
        ...(submits ? {submissionEpoch} : {})};
    await writeFile(join(root, 'connection.json'), JSON.stringify(selected));
    await writeFile(join(root, 'ref.json'),
      JSON.stringify(entry.kind === 'run_ref' ? entry.value : ref));
    if (entry.program) await writeFile(join(root, 'program.json'), JSON.stringify(entry.program));
    if (entry.source !== undefined) {
      await writeFile(join(root, 'source.sql'), entry.source!);
      if (entry.declarations) await writeFile(join(root, 'declarations.json'), JSON.stringify(entry.declarations));
    }
    if (entry.operation === 'lookup-submission') await writeFile(join(root, 'submission.json'),
      JSON.stringify(originalSubmission(entry.requestId)));
    const actual = await run(...command);
    const received = entry.kind === 'submission' ? {...entry,
      value: responseValue(entry, requests[1]?.body ?? {})} : entry;
    const outcomes = jsOutcomes(received, selected);
    for (const [validator, accepted] of outcomes) {
      assert.equal(accepted, entry.expected,
        `${validator} matches the independent expected outcome`);
    }
    if (entry.operation === 'run' && !validSubmissionRef(originalSubmission(entry.requestId))) {
      assert.equal(actual.code, 1, actual.stderr);
      assert.match(actual.stderr, /InvalidSubmissionRef/);
      assert.equal(requests.length, 0, 'the new nonce contract rejects before I/O; historical held observation remains on lookup-request');
    } else if (entry.kind === 'lookup' || entry.kind === 'held' || entry.kind === 'submission' ||
        (entry.kind === 'admission' && entry.expected)) {
      assertResponseBoundary(entry, selected, actual);
    } else {
      assert.equal(actual.code === 0, entry.expected,
        `Native matches independent expected outcome: ${actual.stderr}`);
      if (entry.kind === 'admission' && submits) {
        assert.deepEqual(requests.map(request => request.url),
          ['/actql/client/0.1/connect', '/actql/client/0.1/submit-intent']);
      }
    }
    if (entry.kind === 'profile' && !entry.expected) {
      requests.length = 0;
      const subsequent = await run('run', '--json', '--program-file', 'program.json', '--format', 'json',
        '--request-id', 'blocked-request');
      assert.notEqual(subsequent.code, 0);
      assert.deepEqual(requests.map(request => request.url),
        ['/actql/client/0.1/connect'], 'malformed profile stops before submit');
    }
    if (entry.kind === 'connection' && !entry.expected) {
      assert.equal(requests.length, 0, 'invalid connection stops before network');
    }
  });
} finally {
  await new Promise<Error | undefined>(resolve => server.close(resolve));
  await rm(root, {recursive: true, force: true});
}
