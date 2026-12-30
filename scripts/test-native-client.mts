import {submissionEpoch, originalSubmission, readySubmissionAttempt, heldSubmissionAttempt, submissionAttempt} from '../packages/sdk/submission-fixture.mjs';
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {createServer} from 'node:https';
import {chmod, copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {validHeldRequest} from '../packages/client-wire/index.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import type {AddressInfo} from 'node:net';

type JsonObject = Record<string, unknown>;
type RequestBody = JsonObject & {connection: {durability?: string}; requestId?: string;
  submissionRef?: {nonce: string}; attemptRef?: JsonObject; attemptId?: string;
  input?: {format?: string; text: string}};
type CapturedRequest = {operation?: string; body: RequestBody; authorization?: string};
type CommandResult = {code: number | null; stdout: string; stderr: string; pid?: number};
type ResolutionResponse = {lose?: boolean; status?: number; raw?: string | Buffer; reply?: unknown};

const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-native-client-', label: 'Native Client transport fixture'});
const root = scratch.path;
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

const connection = {mode: 'remote', owner: 'remote',
  consentRefs: [], runners: []};
const ref = {namespaceId: 'namespace-a',
  authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
const deliveryTemplate: {attempt: JsonObject; hostReleaseReceipt: JsonObject; record: JsonObject} = JSON.parse(await readFile(new URL(
  '../packages/client-wire/fixtures/delivery-attempt.found.json',
  import.meta.url), 'utf8'));
const canonical = (value: unknown): string => Array.isArray(value)
  ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${canonical((value as JsonObject)[key])}`).join(',')}}`
    : JSON.stringify(value);
const seal = <Body extends JsonObject, Key extends string>(body: Body, identityField: Key) => ({...body,
  [identityField]: `sha256:${createHash('sha256')
    .update(canonical(body)).digest('hex')}`} as Body & Record<Key, string>);
function deliveryReply(attemptId: string, {runDefinitionCid = ref.runDefinitionCid,
  resultName = 'answer', state = 'succeeded'} = {}) {
  const {delivery_attempt_cid: _attemptCid, ...attemptBody} =
    deliveryTemplate.attempt;
  const attempt = seal({...attemptBody, attempt_id: attemptId,
    run_definition_cid: runDefinitionCid, result_name: resultName},
  'delivery_attempt_cid');
  const {result_delivery_receipt_cid: _receiptCid, ...receiptBody} =
    deliveryTemplate.hostReleaseReceipt;
  const hostReleaseReceipt = seal({...receiptBody,
    run_definition_cid: runDefinitionCid, result_name: resultName},
  'result_delivery_receipt_cid');
  const {delivery_record_cid: _recordCid, ...recordBody} =
    deliveryTemplate.record;
  const record = seal({...recordBody,
    delivery_attempt_cid: attempt.delivery_attempt_cid,
    result_delivery_receipt_cid:
      hostReleaseReceipt.result_delivery_receipt_cid,
    state}, 'delivery_record_cid');
  return {kind: 'found', attempt, record, hostReleaseReceipt};
}
const foundDelivery = deliveryReply('found-attempt');
const deliveryReplies: Record<string, unknown> = {
  'found-attempt': foundDelivery,
  'pending-attempt': (() => {
    const {attempt} = deliveryReply('pending-attempt');
    return {kind: 'found', attempt, record: null, hostReleaseReceipt: null};
  })(),
  'wrong-attempt': foundDelivery,
  'foreign-run': deliveryReply('foreign-run',
    {runDefinitionCid: `sha256:${'c'.repeat(64)}`}),
  'foreign-result': deliveryReply('foreign-result',
    {resultName: 'foreign'}),
  'empty-receipt': {...deliveryReply('empty-receipt'),
    hostReleaseReceipt: {}},
  'empty-record': {...deliveryReply('empty-record'), record: {}},
  'failed-with-receipt': deliveryReply('failed-with-receipt',
    {state: 'failed'}),
};
const profile = {submissionEpoch, version: 'actql-client-host/0.1',
  mode: 'remote', owner: 'remote', durability: 'durable',
  scopeRef: 'principal-a', capabilities: ['aql-document', 'result-jsonl'],
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
    maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}};
await writeFile(join(root, 'connection.json'), JSON.stringify(connection));
await writeFile(join(root, 'connection-durable.json'),
  JSON.stringify({...connection, durability: 'durable'}));
await writeFile(join(root, 'ref.json'), JSON.stringify(ref));
await writeFile(join(root, 'token.txt'), 'scoped-token\n');
await writeFile(join(root, 'parameters.json'), '{"minimum":1}');
await writeFile(join(root, 'query.sql'),
  'SELECT id FROM records WHERE id = @minimum');
await writeFile(join(root, 'parameter-declarations.json'),
  '{"minimum":{"type":"number"}}');
await writeFile(join(root, 'program.json'), await readFile(new URL(
  '../packages/sdk/fixtures/values.json', import.meta.url)));

const requests: CapturedRequest[] = [];
const preparationCodes: readonly string[] = JSON.parse(await readFile(new URL(
  '../spec/contracts/actql-client-host.json', import.meta.url), 'utf8'))
  .schemas.submit_preparation_error.properties.code.enum;
const heldBase = {kind: 'held', requestId: 'held-waiting',
  prepareAttemptId: 'prepare-a', state: 'waiting_checkpoint',
  durability: 'durable', lookupExpiresAt: '2026-10-01T00:00:00Z',
  checkpoint: {checkpointId: 'checkpoint-a',
    checkpointCid: `sha256:${'d'.repeat(64)}`, kind: 'run_scope',
    expiresAt: '2026-10-01T00:00:00Z'}};
const heldReplies: Record<string, unknown> = {
  'held-waiting': heldBase,
  'held-resuming': {...heldBase, requestId: 'held-resuming',
    state: 'resuming', checkpoint: undefined},
  'held-ended': {...heldBase, requestId: 'held-ended',
    state: 'ended', endReason: 'cancelled'},
  'held-foreign': heldBase,
  'held-no-checkpoint': {...heldBase, requestId: 'held-no-checkpoint',
    checkpoint: undefined},
  'held-contradictory': {...heldBase, requestId: 'held-contradictory',
    endReason: 'cancelled'},
  'held-volatile': {...heldBase, requestId: 'held-volatile',
    durability: 'volatile'},
  'held-fabricated-run': {...heldBase, requestId: 'held-fabricated-run', ref},
};
let attachReplyRef = ref;
let runStateReply: JsonObject | undefined;
let namedRunReply: JsonObject | undefined;
const cancelRef = {...ref, cancelId: 'original-cancel', expectedRevision: 6};
const originalCancellation = {ref, cancelRef, kind: 'accepted', revision: 7};
let cancelReply = originalCancellation;
let cancelAttemptReply: unknown;
let loseCancelReply = false;
let cancellationLookupReply: unknown = {kind: 'found', cancellation: originalCancellation};
const modelWire: {expected_resolution_wire: string; expected_approval_evidence_wire: string} = JSON.parse(await readFile(new URL(
  '../portability/corpus/model-invocation-scope.json', import.meta.url), 'utf8'));
const signedResolution: {checkpoint_cid: string; decision: string; resolution_cid: string} = JSON.parse(modelWire.expected_resolution_wire);
const signedAnswer = {
  checkpointCid: signedResolution.checkpoint_cid,
  resolutionWire: modelWire.expected_resolution_wire,
  approvalEvidenceWire: modelWire.expected_approval_evidence_wire,
};
const committedResolution = {results: [{
  checkpointCid: signedAnswer.checkpointCid, status: 'committed',
  decision: signedResolution.decision, resolutionCid: signedResolution.resolution_cid,
}]};
let resolveMock: ResolutionResponse = {reply: committedResolution};
const server = createServer({key: await readFile(join(root, 'server.key')),
  cert: await readFile(join(root, 'server.crt')),
  ca: await readFile(join(root, 'ca.crt')),
  requestCert: true, rejectUnauthorized: true}, async (request, response) => {
  const operation = request.url?.split('/').at(-1);
  let raw = '';
  for await (const chunk of request) raw += chunk;
  const body: RequestBody = JSON.parse(raw);
  const requestId = (body.submissionRef?.nonce ?? body.requestId)!;
  requests.push({operation, body, authorization: request.headers.authorization});
  assert.equal(request.headers.authorization, 'Bearer scoped-token');
  assert.equal(request.method, 'POST');
  assert.deepEqual(body.connection, body.connection.durability === 'durable'
    ? {...connection, durability: 'durable'} : connection);
  if (operation === 'resolve') {
    assert.deepEqual(body.items, [signedAnswer]);
    if (resolveMock.lose) {
      response.destroy();
    } else {
      response.writeHead(resolveMock.status ?? 200, {'content-type': 'application/json'});
      response.end(resolveMock.raw ?? JSON.stringify(resolveMock.reply));
    }
    return;
  }
  if ((operation === 'submit-intent' || operation === 'submit-named-intent') &&
      requestId?.startsWith('https-refusal-')) {
    const status = requestId.endsWith('-server') ? 503 : 403;
    const code = requestId.endsWith('-other') ? 'ClientConnectionDenied' : 'ClientRunStartDenied';
    response.writeHead(status, {'content-type': 'application/json'});
    response.end(requestId.endsWith('-malformed') ? '{"code":"ClientRunStartDenied"' : JSON.stringify({code}));
    return;
  }
  if ((operation === 'submit-intent' || operation === 'lookup-request') &&
      heldReplies[requestId]) {
    response.writeHead(200, {'content-type': 'application/json'});
    response.end(JSON.stringify(operation === 'submit-intent' ? heldSubmissionAttempt(body, heldReplies[requestId]) : heldReplies[requestId]));
    return;
  }
  if (operation === 'submit-intent' && requestId.startsWith('input-refusal-')) {
    const code = requestId.slice('input-refusal-'.length);
    response.writeHead(preparationCodes.includes(code) ? 200 : 400, {'content-type': 'application/json'});
    response.end(JSON.stringify(preparationCodes.includes(code)
      ? submissionAttempt(body, {kind: 'not_accepted', submissionRef: body.submissionRef, intentCid: body.intentCid, problem: {code, classification: 'invalid_input'}}) : {code}));
    return;
  }
  if (operation === 'submit-intent' && requestId.startsWith('typed-attempt-')) {
    const reply = requestId === 'typed-attempt-authorization'
      ? {kind: 'refused', attemptRef: body.attemptRef, reason: 'authorization',
        guarantee: 'attempt_uncommitted_unconsumed'}
      : {kind: 'conflict', attemptRef: body.attemptRef, reason: 'intent',
        submissionRef: body.submissionRef, intentCid: body.intentCid};
    if (requestId === 'typed-attempt-foreign-invocation') {
      reply.attemptRef = {...body.attemptRef, attemptId: 'another-invocation'};
    }
    response.writeHead(200, {'content-type': 'application/json'});
    response.end(JSON.stringify(reply));
    return;
  }
  if (operation === 'submit-named-intent') {
    const {attemptRef, requestName, intentCid, submissionRef} = body;
    const original = {attemptRef, requestName, intentCid};
    switch (requestName) {
      case 'run-refused':
        namedRunReply = {...original, kind: 'refused', reason: 'authorization',
          guarantee: 'attempt_uncommitted_unconsumed'};
        break;
      case 'run-conflict':
        namedRunReply = {...original, kind: 'conflict', reason: 'intent'};
        break;
      case 'run-not-accepted':
        namedRunReply = {...original, kind: 'observed', outcome: {kind: 'not_accepted', submissionRef, intentCid,
          problem: {code: 'ACTQL_E_PARAMETER_INVALID', classification: 'invalid_input'}}};
        break;
      case 'run-preparation-failed':
        namedRunReply = {...original, kind: 'observed', outcome: {kind: 'preparation_failed', submissionRef, intentCid,
          problem: {code: 'OriginalPreparationFailure', classification: 'operation_failed'}}};
        break;
      case 'named-program':
        namedRunReply = {...original, kind: 'observed',
          outcome: {kind: 'ready', submissionRef, intentCid, admission: {ref, durability: 'durable', revision: 1}}};
        break;
      case 'run-held':
        namedRunReply = {...original, kind: 'observed',
          outcome: {kind: 'held', submissionRef, intentCid, held: {...heldBase, requestId}}};
        break;
      default:
        assert.fail('Unexpected named Run request');
    }
    response.writeHead(200, {'content-type': 'application/json'});
    response.end(JSON.stringify(namedRunReply));
    return;
  }
  if (operation === 'submit-intent' && ['lost-ack', 'run-lost-ack'].includes(requestId)) {
    response.destroy();
    return;
  }
  if (operation === 'submit-intent' && requestId === 'invalid-utf8-ack') {
    response.writeHead(200, {'content-type': 'application/json'});
    response.end(Buffer.from([0xff]));
    return;
  }
  if (operation === 'submit-intent' && requestId === 'malformed-ack') {
    response.writeHead(200, {'content-type': 'application/json'});
    response.end('{"bad":true}');
    return;
  }
  if (operation === 'submit-intent' && ['redirect-ack', 'run-redirect-ack'].includes(requestId)) {
    response.writeHead(307, {location: `https://127.0.0.1:` +
      `${(server.address() as AddressInfo).port}/actql/client/0.1/submit-redirect-target`});
    response.end();
    return;
  }
  if (operation === 'read' && body.attemptId === 'run-result-unavailable') {
    response.writeHead(503, {'content-type': 'application/json'});
    response.end('{}');
    return;
  }
  if (operation === 'read' && body.attemptId?.startsWith('https-refusal-')) {
    const kind = body.attemptId.slice('https-refusal-'.length);
    if (kind === 'disconnected') {
      response.destroy();
      return;
    }
    response.writeHead(kind === 'unavailable' ? 503 : 403, {'content-type': 'application/json'});
    response.end(kind === 'truncated' ? '{"code":"ClientConnectionDenied"' :
      JSON.stringify({code: kind === 'unavailable' ? 'ClientConnectionDenied' : kind}));
    return;
  }
  response.writeHead(200, {'content-type': operation === 'read'
    ? 'application/x-ndjson' : 'application/json'});
  if (operation === 'connect') response.end(JSON.stringify(
    body.connection.durability === 'durable'
      ? {...profile, durability: 'volatile'} : profile));
  else if (operation === 'submit-intent' || operation === 'attach') {
    response.end(JSON.stringify(operation === 'attach' ? {ref: attachReplyRef, durability: 'durable', revision: 1}
      : readySubmissionAttempt(body, {ref, durability: 'durable', revision: 1})));
  } else if (operation === 'lookup-request') {
    response.end(JSON.stringify(requestId === 'bad-lookup'
      ? {kind: 'found', ref: {...ref, runDefinitionCid: 'bad'},
        durability: 'durable', lookupExpiresAt: 'tomorrow'}
      : requestId === 'found-request'
        ? {kind: 'found', requestId: requestId, ref,
          durability: 'durable',
          lookupExpiresAt: '2026-09-24T00:00:00Z'}
        : requestId === 'foreign-request'
          ? {kind: 'found', requestId: 'OTHER', ref,
            durability: 'durable',
            lookupExpiresAt: '2026-09-24T00:00:00Z'}
        : {kind: 'unknown', reason: 'query_failed'}));
  } else if (operation === 'cancel' || operation === 'lookup-cancellation') {
    assert.deepEqual(body.ref, ref);
    assert.equal(body.cancelId, 'original-cancel');
    assert.equal(body.expectedRevision, 6);
    if (operation === 'cancel' && loseCancelReply) {
      response.destroy();
      return;
    }
    if (operation === 'cancel') {
      assert.deepEqual(body.attemptRef, {operation: 'cancel', attemptId: 'native-invocation'});
    }
    response.end(JSON.stringify(operation === 'cancel'
      ? cancelAttemptReply ?? {kind: 'accepted', attemptRef: body.attemptRef, cancellation: cancelReply}
      : cancellationLookupReply));
  } else if (operation === 'status' || operation === 'wait') {
    if (runStateReply) assert.deepEqual(body.ref, ref);
    response.end(JSON.stringify(runStateReply ?? {status: 'succeeded'}));
  } else if (operation === 'delivery-attempt') {
    response.end(JSON.stringify(body.attemptId === 'bad-attempt'
      ? {kind: 'found', attempt: null, record: null,
        hostReleaseReceipt: null}
      : deliveryReplies[body.attemptId!] ?? {kind: 'not_found'}));
  } else if (operation === 'read') {
    response.end(body.attemptId === 'prefix' ? '{"value":7}\n'
      : '{"value":7}\n\x1e');
  } else {
    response.end('{}');
  }
});
const builtExecutable = process.env.ACTQL_TEST_NATIVE_CLIENT_BINARY ?? new URL(
  '../_build/native/release/build/actql/actql/cmd/native_client/native_client.exe',
  import.meta.url).pathname;
const executable = join(root, 'actql-native-client');
await copyFile(builtExecutable, executable);
await chmod(executable, 0o755);
const emptyPath = join(root, 'empty-path');
await mkdir(emptyPath);
const binaryDigest = createHash('sha256')
  .update(await readFile(executable)).digest('hex');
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
    const launcher = command === executable ? process.env.ACTQL_TEST_NATIVE_CLIENT_LAUNCHER : undefined;
    const child = spawn(launcher ? process.execPath : command,
      launcher ? [launcher, ...commandArgs] : commandArgs, {cwd: root,
      env: {...process.env, PATH: emptyPath}});
    let stdout = '', stderr = '';
    child.stdout.setEncoding('utf8').on('data', data => { stdout += data; });
    child.stderr.setEncoding('utf8').on('data', data => { stderr += data; });
    child.once('error', reject);
    child.once('close', code => resolve({code, stdout, stderr, pid: child.pid}));
  });
}
const runWith = async (commonArgs: string[], ...args: string[]) => {
  if (args[0] === 'run') {
    const nonce = args[args.indexOf('--request-id') + 1];
    const filename = `submission-${nonce}.json`;
    await writeFile(join(root, filename), JSON.stringify(originalSubmission(nonce)));
    args.push('--submission-ref-file', filename, '--operation-attempt-id', `native-submit-${nonce}`);
  }
  return runProcess(executable, [...commonArgs, ...args]);
};
const run = (...args: string[]) => runWith(common, ...args);

try {
  const connected = await run('connect');
  assert.equal(connected.code, 0, connected.stderr);
  assert.deepEqual(JSON.parse(connected.stdout), profile);
  if (process.platform === 'darwin' &&
      process.env.ACTQL_MEASURE_NATIVE_CLIENT === '1') {
    const timed = await runProcess('/usr/bin/time',
      ['-l', executable, ...common, 'connect']);
    assert.equal(timed.code, 0, timed.stderr);
    assert.deepEqual(JSON.parse(timed.stdout), profile);
    assert.match(timed.stderr, /maximum resident set size/);
    console.log(timed.stderr.trim());
  }
  await writeFile(join(root, 'signed-answer.json'), JSON.stringify(signedAnswer));
  const sendResolution = () => run('resolve', '--signed-answer-file', 'signed-answer.json');
  const committed = await sendResolution();
  assert.equal(committed.code, 0, committed.stderr);
  assert.deepEqual(JSON.parse(committed.stdout), committedResolution);
  resolveMock = {reply: {results: [{...committedResolution.results[0], status: 'duplicate'}]}};
  const duplicate = await sendResolution();
  assert.equal(duplicate.code, 0, duplicate.stderr);
  assert.equal(JSON.parse(duplicate.stdout).results[0].status, 'duplicate');
  resolveMock = {reply: {results: [{checkpointCid: signedAnswer.checkpointCid,
    status: 'invalid', reason: 'authorization'}]}};
  const refusal = await sendResolution();
  assert.equal(refusal.code, 0, refusal.stderr);
  assert.deepEqual(JSON.parse(refusal.stdout), resolveMock.reply);
  for (const outcome of [
    {lose: true},
    {status: 503, reply: {}},
    {raw: Buffer.from([0xff])},
    {raw: '{"results":[],"results":[]}'},
    {reply: {results: []}},
    {reply: {results: [{...committedResolution.results[0], decision: 'rejected'}]}},
    {reply: {results: [{...committedResolution.results[0], checkpointCid: ref.runDefinitionCid}]}},
    {reply: {results: [{...committedResolution.results[0], resolutionCid: ref.runDefinitionCid}]}},
  ]) {
    resolveMock = outcome;
    const before = requests.filter(item => item.operation === 'resolve').length;
    const failure = await sendResolution();
    assert.notEqual(failure.code, 0);
    assert.match(failure.stderr, /ResolutionUnknown/u);
    assert.equal(failure.stdout, '');
    assert.equal(requests.filter(item => item.operation === 'resolve').length, before + 1);
  }
  resolveMock = {status: 403, reply: {}};
  const deniedResolution = await sendResolution();
  assert.notEqual(deniedResolution.code, 0);
  assert.match(deniedResolution.stderr, /ClientHostHTTP403/u);
  await writeFile(join(root, 'foreign-answer.json'), JSON.stringify({
    ...signedAnswer, checkpointCid: ref.runDefinitionCid,
  }));
  const beforeInvalidResolution = requests.length;
  const foreign = await run('resolve', '--signed-answer-file', 'foreign-answer.json');
  assert.notEqual(foreign.code, 0);
  assert.match(foreign.stderr, /InvalidCheckpointAnswer/u);
  const bareApprove = await run('approve', 'checkpoint-id');
  assert.notEqual(bareApprove.code, 0);
  assert.match(bareApprove.stderr, /RemoteCheckpointSignerUnavailable/u);
  assert.equal(requests.length, beforeInvalidResolution);
  const durableArgs = [...common];
  durableArgs[durableArgs.indexOf('--connection-file') + 1] =
    'connection-durable.json';
  const downgraded = await runWith(durableArgs, 'connect');
  assert.notEqual(downgraded.code, 0);
  assert.match(downgraded.stderr, /requested durable profile is unavailable/);
  const completedRun = {version: 'actql-run-state/0.1', run_id: 'saved-run',
    revision: 4, status: 'succeeded', updated_at: '2026-10-01T00:00:00.000Z',
    result_available: false, result_availability: {}, next_action: {kind: 'none'},
    control: {revision: 6, cancellation_requested: false, physical_stop: 'confirmed'}};
  runStateReply = completedRun;
  const submitted = await run('run', '--json', '--program-file', 'program.json',
    '--parameters-file', 'parameters.json', '--format', 'json',
    '--request-id', 'saved-id');
  assert.equal(submitted.code, 0, submitted.stderr);
  assert.deepEqual(JSON.parse(submitted.stdout),
    {ref, state: completedRun});
  const sent = requests.find(item => item.operation === 'submit-intent');
  assert.equal(sent!.body.submissionRef!.nonce, 'saved-id');
  assert.equal(sent!.body.kind, 'aql');
  assert.equal(sent!.body.input!.format, 'json');
  assert.deepEqual(sent!.body.parameters, {minimum: 1});
  assert.deepEqual(JSON.parse(sent!.body.input!.text),
    JSON.parse(await readFile(join(root, 'program.json'), 'utf8')));
  const sqlQuery = 'SELECT id FROM records WHERE id = @minimum';
  const pipeQuery = 'FROM records |> WHERE id = @minimum |> SELECT id';
  await writeFile(join(root, 'query.aql'), pipeQuery);
  for (const [format, file, text] of [
    ['sql', 'query.sql', sqlQuery], ['aql', 'query.aql', pipeQuery], ['aql-text', 'query.aql', pipeQuery],
  ] as const) {
    const requestId = `saved-query-${format}`;
    const begin = requests.length;
    for (const input of [['--program-file', file], ['--source', text]]) {
      const query = await run('run', ...input, '--json',
        '--parameter-declarations-file', 'parameter-declarations.json',
        '--parameters-file', 'parameters.json', '--format', format, '--request-id', requestId);
      assert.equal(query.code, 0, query.stderr);
      assert.deepEqual(JSON.parse(query.stdout), {ref, state: completedRun});
    }
    assert.deepEqual(requests.slice(begin).map(item => item.operation),
      ['connect', 'submit-intent', 'wait', 'connect', 'submit-intent', 'wait']);
    const body = requests[begin + 1]!.body;
    assert.deepEqual(body, requests[begin + 4]!.body);
    assert.deepEqual(body.input, {text, format, parameterDeclarations: {minimum: {type: 'number'}}});
    assert.deepEqual(body.parameters, {minimum: 1});
  }
  runStateReply = undefined;
  await writeFile(join(root, 'budget-numbers.json'),
    JSON.stringify({numbers: Array(8192).fill(1)}));
  await writeFile(join(root, 'budget-depth.json'),
    '{"nested":' + '['.repeat(32) + '1' + ']'.repeat(32) + '}');
  const budgetRefusals = [];
  for (const [nonce, parameters] of [
    ['parameter-node-limit', 'budget-numbers.json'],
    ['parameter-depth-limit', 'budget-depth.json'],
  ]) {
    const before = requests.length;
    const rejected = await run('run', '--json', '--program-file', 'query.sql', '--format', 'sql',
      '--request-id', nonce, '--parameters-file', parameters);
    assert.notEqual(rejected.code, 0, nonce);
    assert.equal(requests.length, before, `${nonce}: no connection or submission before refusal`);
    budgetRefusals.push({nonce, stderr: rejected.stderr});
  }
  console.log('NATIVE_SUBMISSION_BUDGET_EVIDENCE', JSON.stringify(budgetRefusals));
  for (const {nonce, stderr} of budgetRefusals) {
    assert.match(stderr, /JSON file exceeds configured bounds/u, nonce);
  }
  const beforeInvalid = requests.filter(item =>
    item.operation === 'submit-intent').length;
  const invalid = await run('run', '--json', '--program-file', 'program.json',
    '--parameter-declarations-file', 'parameter-declarations.json',
    '--format', 'json', '--request-id', 'invalid-query-id');
  assert.notEqual(invalid.code, 0);
  assert.match(invalid.stderr, /external declarations require/);
  assert.equal(requests.filter(item =>
    item.operation === 'submit-intent').length, beforeInvalid);
  for (const code of [...preparationCodes, 'UnregisteredInputFailure']) {
    const requestId = 'input-refusal-' + code;
    const rejected = await run('run', '--json', '--program-file', 'query.sql',
      '--format', 'sql', '--request-id', requestId);
    assert.notEqual(rejected.code, 0);
    if (preparationCodes.includes(code)) {
      assert.ok(rejected.stderr.includes(code), rejected.stderr);
      assert.doesNotMatch(rejected.stderr, /SubmissionUnknown/);
    } else {
      assert.ok(rejected.stderr.includes(
        'SubmissionUnknown submission-ref-file=submission-' + requestId), rejected.stderr);
    }
  }
  for (const [requestId, kind] of [
    ['typed-attempt-authorization', 'refused'],
    ['typed-attempt-conflict', 'conflict'],
    ['typed-attempt-foreign-invocation', undefined],
  ] as const) {
    const result = await run('run', '--json', '--program-file', 'query.sql',
      '--format', 'sql', '--request-id', requestId);
    if (kind === undefined) {
      assert.notEqual(result.code, 0);
      assert.match(result.stderr, /SubmissionUnknown/);
    } else {
      assert.equal(result.code, 1, result.stderr);
      const fact = JSON.parse(result.stdout);
      assert.equal(fact.kind, kind);
      assert.deepEqual(fact.attemptRef,
        {operation: 'submit', attemptId: `native-submit-${requestId}`});
      assert.equal(fact.guarantee, kind === 'refused' ? 'attempt_uncommitted_unconsumed' : undefined);
      assert.equal(fact.outcome, undefined);
    }
    assert.equal(requests.filter(item => item.operation === 'submit-intent' &&
      item.body.submissionRef!.nonce === requestId).length, 1);
  }
  for (const [requestId, reply] of Object.entries(heldReplies)) {
    const accepted = ['held-waiting', 'held-resuming', 'held-ended']
      .includes(requestId);
    // Compare native transport validation with the shared wire contract.
    assert.equal(validHeldRequest(JSON.parse(JSON.stringify(reply)),
      requestId), accepted, requestId);
    for (const operation of ['run', 'lookup-request']) {
      const result = await run(operation, '--request-id', requestId,
        ...(operation === 'run'
          ? ['--program-file', 'query.sql', '--format', 'sql'] : []));
      if (accepted) {
        assert.equal(result.code, 0, result.stderr);
        assert.deepEqual(JSON.parse(result.stdout),
          JSON.parse(JSON.stringify(reply)));
        assert.equal(JSON.parse(result.stdout).ref, undefined);
      } else {
        assert.notEqual(result.code, 0);
        assert.ok(result.stderr.includes(operation === 'run'
          ? 'SubmissionUnknown submission-ref-file=submission-' + requestId
          : 'InvalidHostRequestLookup'), result.stderr);
      }
    }
    assert.equal(requests.filter(item => item.operation === 'submit-intent' &&
      item.body.submissionRef!.nonce === requestId).length, 1);
  }
  const status = await run('status', '--ref-file', 'ref.json');
  assert.equal(status.code, 0, status.stderr);
  assert.deepEqual(JSON.parse(status.stdout), {status: 'succeeded'});
  const runQuery = (nonce: string, ...args: string[]) =>
    run('run', '--program-file', 'query.sql', '--format', 'sql', '--request-id', nonce, ...args);
  for (const named of [false, true]) {
    for (const [suffix, refusal] of [
      ['matching', 'ClientRunStartDenied'],
      ['other', 'SubmissionUnknown'],
      ['malformed', 'SubmissionUnknown'],
      ['server', 'SubmissionUnknown'],
    ] as const) {
      const nonce = `https-refusal-${named ? 'named' : 'original'}-${suffix}`;
      const before = requests.length;
      const submitted = await runQuery(nonce, ...(named ? ['--request-name', nonce] : []));
      assert.equal(submitted.code, 1, submitted.stderr);
      assert.equal(submitted.stdout, '');
      assert.match(submitted.stderr, new RegExp(`\\b${refusal}\\b`, 'u'));
      assert.deepEqual(requests.slice(before).map(item => item.operation),
        ['connect', named ? 'submit-named-intent' : 'submit-intent']);
    }
  }
  for (const [name, code] of [
    ['run-refused', 1], ['run-conflict', 1], ['run-not-accepted', 1], ['run-preparation-failed', 1], ['run-held', 0],
  ] as const) {
    const start = requests.length;
    const submitted = await runQuery(name, '--request-name', name, '--json');
    assert.equal(submitted.code, code, submitted.stderr);
    assert.equal(submitted.stderr, '');
    assert.deepEqual(JSON.parse(submitted.stdout), namedRunReply);
    assert.deepEqual(requests.slice(start).map(item => item.operation), ['connect', 'submit-named-intent']);
  }
  const waitState = {version: 'actql-run-state/0.1', run_id: 'saved-run', revision: 4,
    updated_at: '2026-10-01T00:00:00.000Z', result_available: false, result_availability: {},
    next_action: {kind: 'none'}, control: {revision: 6, cancellation_requested: false, physical_stop: 'confirmed'}};
  const {control, ...withoutControl} = waitState;
  const failedState = {...withoutControl, status: 'failed', terminal_error: {
    code: 'ACTQL_E_INT64_SUM_OUT_OF_RANGE', message: 'SUM(INT64) exceeds the signed 64-bit range.',
  }};
  for (const [state, code] of [
    [{...waitState, status: 'succeeded'}, 0],
    [{...waitState, status: 'waiting_checkpoint',
      checkpoint: {checkpoint_id: 'checkpoint-a', checkpoint_cid: 'sha256:' + 'd'.repeat(64), kind: 'run_scope'},
      next_action: {kind: 'resolve_checkpoint', checkpoint_id: 'checkpoint-a'}}, 0],
    [{...waitState, status: 'needs_reconciliation',
      next_action: {kind: 'reconcile_run', reason: 'execution_unknown'}}, 0],
    [failedState, 1],
    [{...failedState, control: {...control, physical_stop: 'unknown'}}, 1],
    [{...waitState, status: 'failed', terminal_error: {
      code: 'ACTQL_E_INT64_SUM_OUT_OF_RANGE', message: 'SUM(INT64) exceeds the signed 64-bit range.',
    }}, 1],
    [{...waitState, status: 'failed', terminal_error: {
      code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'Run ended before publication: cause=scalar.arithmetic_failure.',
    }}, 1],
    [{...waitState, status: 'failed', terminal_error: {
      code: 'ACTQL_E_SOURCE_INVALID_RESPONSE', message: 'The CSV response did not match its declaration (DuplicateLocalCsvKey)',
    }}, 1],
  ] as const) {
    runStateReply = state;
    const start = requests.length;
    const submitted = await runQuery('run-state-' + start, '--json');
    assert.equal(submitted.code, code, state.status + ': ' + submitted.stderr);
    assert.equal(submitted.stderr, '');
    assert.deepEqual(JSON.parse(submitted.stdout), {ref, state});
    const cold = await run('status', '--ref-file', 'ref.json', '--json');
    assert.equal(cold.code, 0, cold.stderr);
    assert.ok(submitted.pid && cold.pid);
    assert.notEqual(cold.pid, submitted.pid);
    assert.deepEqual(JSON.parse(cold.stdout), state);
    assert.deepEqual(requests.slice(start).map(item => item.operation),
      ['connect', 'submit-intent', 'wait', 'connect', 'status']);
  }
  const humanRun = await runQuery('run-human-failed');
  assert.equal(humanRun.code, 1, humanRun.stderr);
  assert.match(humanRun.stdout, /ACTQL_E_SOURCE_INVALID_RESPONSE/u);
  assert.doesNotMatch(humanRun.stdout, /^\{/u);
  const resultArgs = ['--json', '--result-name', 'answer', '--read-attempt-id', 'run-result-unavailable'];
  const beforeFailedResult = requests.length;
  const failedResult = await runQuery('run-failed-result', ...resultArgs);
  assert.equal(failedResult.code, 1, failedResult.stderr);
  assert.equal(failedResult.stderr, '');
  assert.deepEqual(JSON.parse(failedResult.stdout), {ref, state: runStateReply});
  assert.deepEqual(requests.slice(beforeFailedResult).map(item => item.operation),
    ['connect', 'submit-intent', 'wait']);
  runStateReply = {...waitState, status: 'succeeded'};
  const beforeUnavailableResult = requests.length;
  const unavailableResult = await runQuery('run-success-read-error', ...resultArgs);
  assert.equal(unavailableResult.code, 1);
  assert.equal(unavailableResult.stdout, '');
  assert.match(unavailableResult.stderr, /ResultReadUnknown/u);
  assert.deepEqual(requests.slice(beforeUnavailableResult).map(item => item.operation),
    ['connect', 'submit-intent', 'wait', 'read']);
  runStateReply = undefined;
  for (const requestId of ['run-lost-ack', 'run-redirect-ack']) {
    const rejectedRun = await runQuery(requestId, '--json');
    assert.equal(rejectedRun.code, 1);
    assert.equal(rejectedRun.stdout, '');
    assert.match(rejectedRun.stderr, /SubmissionUnknown submission-ref-file=/u);
  }
  const attached = await run('attach', '--ref-file', 'ref.json');
  assert.equal(attached.code, 0, attached.stderr);
  assert.deepEqual(JSON.parse(attached.stdout),
    {ref, durability: 'durable', revision: 1});
  for (const field of ['namespaceId', 'authorityScopeCid',
    'runDefinitionCid']) {
    attachReplyRef = {...ref, [field]: field === 'namespaceId' ? 'namespace-b' :
      `sha256:${'c'.repeat(64)}`};
    const foreign = await run('attach', '--ref-file', 'ref.json');
    assert.notEqual(foreign.code, 0);
    assert.match(foreign.stderr, /ForeignHostAdmission/);
  }
  attachReplyRef = ref;
  const beforeInvalidRevision = requests.length;
  for (const invalidRevision of ['-1', '2147483648', 'invalid']) {
    const invalid = await run('lookup-cancellation', '--ref-file', 'ref.json', '--cancel-id', 'original-cancel',
      '--expected-revision', invalidRevision);
    assert.notEqual(invalid.code, 0);
    assert.match(invalid.stderr, /invalid integer option --expected-revision/u);
  }
  const missingRevision = await run('lookup-cancellation', '--ref-file', 'ref.json', '--cancel-id', 'original-cancel',
    '--expected-revision', '--submission-ref-file', 'submission-ref.json');
  assert.notEqual(missingRevision.code, 0);
  assert.match(missingRevision.stderr, /a value is required for '--expected-revision' but none was supplied/u);
  assert.equal(requests.length, beforeInvalidRevision);
  const cancelArgs = ['--ref-file', 'ref.json', '--cancel-id', 'original-cancel',
    '--expected-revision', '6'];
  const invocationArgs = ['--operation-attempt-id', 'native-invocation'];
  const cancelled = await run('cancel', ...cancelArgs, ...invocationArgs);
  assert.equal(cancelled.code, 0, cancelled.stderr);
  assert.deepEqual(JSON.parse(cancelled.stdout), {kind: 'accepted',
    attemptRef: {operation: 'cancel', attemptId: 'native-invocation'},
    cancellation: originalCancellation});
  const attemptRef = {operation: 'cancel', attemptId: 'native-invocation'};
  for (const outcome of [
    {kind: 'refused', attemptRef, reason: 'authorization', guarantee: 'attempt_uncommitted_unconsumed'},
    {kind: 'conflict', attemptRef, reason: 'control_revision', cancelRef},
    {kind: 'already_satisfied', attemptRef, cancellation: {...originalCancellation, kind: 'already_requested'}},
  ]) {
    cancelAttemptReply = outcome;
    const observed = await run('cancel', ...cancelArgs, ...invocationArgs);
    assert.equal(observed.code, 0, observed.stderr);
    assert.deepEqual(JSON.parse(observed.stdout), outcome);
  }
  for (const outcome of [
    {kind: 'refused', attemptRef: {...attemptRef, attemptId: 'another-invocation'},
      reason: 'authorization', guarantee: 'attempt_uncommitted_unconsumed'},
    {kind: 'refused', attemptRef, reason: 'authorization', guarantee: 'operation_never_executed'},
    {kind: 'already_satisfied', attemptRef, cancellation: originalCancellation},
  ]) {
    cancelAttemptReply = outcome;
    const rejected = await run('cancel', ...cancelArgs, ...invocationArgs);
    assert.notEqual(rejected.code, 0);
    assert.match(rejected.stderr, /InvalidHostCancellation/);
  }
  cancelAttemptReply = undefined;
  const cancellation = await run('lookup-cancellation', ...cancelArgs);
  assert.equal(cancellation.code, 0, cancellation.stderr);
  assert.deepEqual(JSON.parse(cancellation.stdout), {kind: 'found', cancellation: originalCancellation});
  for (const bad of [
    {...originalCancellation, cancelRef: {...cancelRef, cancelId: 'foreign-cancel'}},
    {...originalCancellation, cancelRef: {...cancelRef, expectedRevision: 7}},
    {...originalCancellation, ref: {...ref, runDefinitionCid: `sha256:${'f'.repeat(64)}`}},
    {...originalCancellation, revision: 6},
  ]) {
    cancelReply = bad;
    cancellationLookupReply = {kind: 'found', cancellation: bad};
    for (const operation of ['cancel', 'lookup-cancellation']) {
      const rejected = await run(operation, ...cancelArgs,
        ...(operation === 'cancel' ? invocationArgs : []));
      assert.notEqual(rejected.code, 0);
      assert.match(rejected.stderr, /InvalidHostCancellation/);
    }
  }
  cancelReply = originalCancellation;
  cancellationLookupReply = {kind: 'unknown', cancelRef};
  const unknownCancellation = await run('lookup-cancellation', ...cancelArgs);
  assert.equal(unknownCancellation.code, 0, unknownCancellation.stderr);
  assert.deepEqual(JSON.parse(unknownCancellation.stdout), {kind: 'unknown', cancelRef});
  for (const bad of [{kind: 'unknown', cancelRef: {...cancelRef, cancelId: 'foreign-cancel'}},
    {kind: 'unknown', cancelRef: {...cancelRef, expectedRevision: 7}},
    {kind: 'unknown'}, {kind: 'found', cancellation: {}}]) {
    cancellationLookupReply = bad;
    const rejected = await run('lookup-cancellation', ...cancelArgs);
    assert.notEqual(rejected.code, 0);
    assert.match(rejected.stderr, /InvalidHostCancellation/);
  }
  loseCancelReply = true;
  const lostCancellation = await run('cancel', ...cancelArgs, ...invocationArgs);
  loseCancelReply = false;
  assert.notEqual(lostCancellation.code, 0);
  assert.match(lostCancellation.stderr, /CancellationUnknown/);
  const retained = lostCancellation.stderr.match(/cancel-ref=(\{[^\n]+\}) lookup=lookup-cancellation/);
  assert.ok(retained, 'the failed command retains its complete original operation reference');
  assert.deepEqual(JSON.parse(retained[1]), cancelRef);
  cancellationLookupReply = {kind: 'found', cancellation: originalCancellation};
  const recovered = await run('lookup-cancellation', ...cancelArgs);
  assert.equal(recovered.code, 0, recovered.stderr);
  assert.deepEqual(JSON.parse(recovered.stdout), {kind: 'found', cancellation: originalCancellation});
  const writesBeforeLookup = requests.filter(item => item.operation === 'cancel').length;
  await run('lookup-cancellation', ...cancelArgs);
  assert.equal(requests.filter(item => item.operation === 'cancel').length, writesBeforeLookup);
  for (const revision of ['-1', '2147483648']) {
    const invalid = await run('cancel', '--ref-file', 'ref.json', '--cancel-id', 'original-cancel',
      '--expected-revision', revision, ...invocationArgs);
    assert.notEqual(invalid.code, 0);
    assert.equal(requests.filter(item => item.operation === 'cancel').length, writesBeforeLookup);
  }
  const read = await run('read', '--ref-file', 'ref.json',
    '--result-name', 'answer', '--attempt-id', 'attempt-a');
  assert.equal(read.code, 0, read.stderr);
  assert.equal(read.stdout, '{"value":7}\n');
  const attempt = await run('delivery-attempt', '--ref-file', 'ref.json',
    '--result-name', 'answer', '--attempt-id', 'attempt-a');
  assert.equal(attempt.code, 0, attempt.stderr);
  assert.deepEqual(JSON.parse(attempt.stdout), {kind: 'not_found'});
  const foundAttempt = await run('delivery-attempt', '--ref-file', 'ref.json',
    '--result-name', 'answer', '--attempt-id', 'found-attempt');
  assert.equal(foundAttempt.code, 0, foundAttempt.stderr);
  assert.deepEqual(JSON.parse(foundAttempt.stdout), foundDelivery);
  const pendingAttempt = await run('delivery-attempt',
    '--ref-file', 'ref.json', '--result-name', 'answer',
    '--attempt-id', 'pending-attempt');
  assert.equal(pendingAttempt.code, 0, pendingAttempt.stderr);
  assert.deepEqual(JSON.parse(pendingAttempt.stdout),
    deliveryReplies['pending-attempt']);
  for (const attemptId of ['wrong-attempt', 'foreign-run',
    'foreign-result', 'empty-receipt', 'empty-record',
    'failed-with-receipt']) {
    const rejected = await run('delivery-attempt', '--ref-file', 'ref.json',
      '--result-name', 'answer', '--attempt-id', attemptId);
    assert.notEqual(rejected.code, 0);
    assert.match(rejected.stderr, /InvalidHostAttemptLookup/);
  }
  const badAttempt = await run('delivery-attempt', '--ref-file', 'ref.json',
    '--result-name', 'answer', '--attempt-id', 'bad-attempt');
  assert.notEqual(badAttempt.code, 0);
  assert.match(badAttempt.stderr, /InvalidHostAttemptLookup/);
  const prefix = await run('read', '--ref-file', 'ref.json',
    '--result-name', 'answer', '--attempt-id', 'prefix');
  assert.notEqual(prefix.code, 0);
  assert.match(prefix.stderr, /IncompleteResultStream attempt-id=prefix/);
  assert.doesNotMatch(prefix.stdout, /"value"/);
  for (const [kind, expected] of [
    ['ResultAccessDenied', 'ResultAccessDenied'],
    ['ClientAuthenticationDenied', 'ClientAuthenticationDenied'],
    ['ClientConnectionDenied', 'ClientConnectionDenied'],
    ['OtherDenied', 'ResultReadUnknown'],
    ['truncated', 'ResultReadUnknown'],
    ['disconnected', 'ResultReadUnknown'],
    ['unavailable', 'ResultReadUnknown'],
  ] as const) {
    const before = requests.length;
    const attempt = `https-refusal-${kind}`;
    const denied = await run('read', '--ref-file', 'ref.json',
      '--result-name', 'answer', '--attempt-id', attempt);
    assert.equal(denied.code, 1, denied.stderr);
    assert.equal(denied.stdout, '');
    const suffix = expected === 'ClientConnectionDenied' || expected === 'ResultReadUnknown'
      ? ` attempt-id=${attempt}` : '';
    assert.equal(denied.stderr.trim(), `actql-native-client: ${expected}${suffix}`);
    assert.deepEqual(requests.slice(before).map(item => item.operation), ['connect', 'read']);
    assert.equal(requests[before + 1]!.body.attemptId, attempt);
  }
  const storedProgram = await readFile(join(root, 'program.json'), 'utf8');
  runStateReply = completedRun;
  const begin = requests.length;
  const submittedProgram = await run('run', '--json', '--source', storedProgram, '--format', 'json',
    '--request-id', 'program-id');
  assert.equal(submittedProgram.code, 0, submittedProgram.stderr);
  assert.deepEqual(JSON.parse(submittedProgram.stdout), {ref, state: completedRun});
  const fileReplay = await run('run', '--json', '--program-file', 'program.json', '--format', 'json',
    '--request-id', 'program-id');
  assert.equal(fileReplay.code, 0, fileReplay.stderr);
  assert.deepEqual(JSON.parse(fileReplay.stdout), {ref, state: completedRun});
  assert.deepEqual(requests.slice(begin).map(item => item.operation),
    ['connect', 'submit-intent', 'wait', 'connect', 'submit-intent', 'wait']);
  const submissions = [requests[begin + 1]!.body, requests[begin + 4]!.body];
  assert.deepEqual(submissions[0], submissions[1]);
  assert.equal(submissions[0]!.kind, 'aql');
  assert.deepEqual(submissions[0]!.input, {text: storedProgram, format: 'json'});
  assert.deepEqual(submissions[0]!.submissionRef, originalSubmission('program-id'));
  assert.deepEqual(submissions[0]!.attemptRef,
    {operation: 'submit', attemptId: 'native-submit-program-id'});
  const namedStart = requests.length;
  const namedProgram = await run('run', '--program-file', 'program.json', '--format', 'json',
    '--request-id', 'named-program-nonce', '--request-name', 'named-program', '--stop-before', 'commit', '--json');
  assert.equal(namedProgram.code, 0, namedProgram.stderr);
  assert.deepEqual(JSON.parse(namedProgram.stdout), {ref, state: completedRun});
  assert.deepEqual(requests.slice(namedStart).map(item => item.operation), ['connect', 'submit-named-intent', 'wait']);
  assert.deepEqual(requests[namedStart + 1]!.body.input, {text: storedProgram, format: 'json'});
  assert.equal(requests[namedStart + 1]!.body.stopBefore, 'commit');
  assert.equal(requests[namedStart + 1]!.body.requestName, 'named-program');
  assert.deepEqual(requests[namedStart + 1]!.body.submissionRef, originalSubmission('named-program-nonce'));
  assert.deepEqual(requests[namedStart + 1]!.body.attemptRef,
    {operation: 'submit', attemptId: 'native-submit-named-program-nonce'});
  runStateReply = undefined;
  const malformed = await run('run', '--json', '--program-file', 'program.json',
    '--format', 'json', '--request-id', 'malformed-ack');
  assert.notEqual(malformed.code, 0);
  assert.match(malformed.stderr,
    /SubmissionUnknown submission-ref-file=submission-malformed-ack/);
  const invalidUtf8 = await run('run', '--json', '--program-file', 'query.sql',
    '--format', 'sql', '--request-id', 'invalid-utf8-ack');
  assert.notEqual(invalidUtf8.code, 0);
  assert.match(invalidUtf8.stderr,
    /SubmissionUnknown submission-ref-file=submission-invalid-utf8-ack/);
  assert.equal(requests.filter(item => item.operation === 'submit-intent' &&
    item.body.submissionRef!.nonce === 'invalid-utf8-ack').length, 1);
  const uncertain = await run('run', '--json', '--program-file', 'program.json',
    '--format', 'json', '--request-id', 'lost-ack');
  assert.notEqual(uncertain.code, 0);
  assert.match(uncertain.stderr, /SubmissionUnknown submission-ref-file=submission-lost-ack/);
  const redirected = await run('run', '--json', '--program-file', 'program.json', '--format', 'json',
    '--request-id', 'redirect-ack');
  assert.notEqual(redirected.code, 0);
  assert.match(redirected.stderr,
    /SubmissionUnknown submission-ref-file=submission-redirect-ack/);
  assert.equal(requests.filter(item =>
    item.operation === 'submit-redirect-target').length, 0);
  const lookedUp = await run('lookup-request', '--request-id', 'lost-ack');
  assert.equal(lookedUp.code, 0, lookedUp.stderr);
  assert.deepEqual(JSON.parse(lookedUp.stdout),
    {kind: 'unknown', reason: 'query_failed'});
  const foundRequest = await run('lookup-request',
    '--request-id', 'found-request');
  assert.equal(foundRequest.code, 0, foundRequest.stderr);
  assert.deepEqual(JSON.parse(foundRequest.stdout), {
    kind: 'found', requestId: 'found-request', ref, durability: 'durable',
    lookupExpiresAt: '2026-09-24T00:00:00Z',
  });
  const foreignRequest = await run('lookup-request',
    '--request-id', 'foreign-request');
  assert.notEqual(foreignRequest.code, 0);
  assert.match(foreignRequest.stderr, /InvalidHostRequestLookup/);
  const badLookup = await run('lookup-request', '--request-id', 'bad-lookup');
  assert.notEqual(badLookup.code, 0);
  assert.match(badLookup.stderr, /InvalidHostRequestLookup/);
  assert.equal(requests.filter(item => item.operation === 'submit-intent' &&
    item.body.submissionRef!.nonce === 'lost-ack').length, 1);
  for (const [index, item] of requests.entries()) {
    if (item.operation === 'read' && item.body.attemptId === 'run-result-unavailable') {
      assert.equal(requests[index - 1]?.operation, 'wait');
    } else if (item.operation === 'wait') {
      const expectedSubmit = index === namedStart + 2 ? 'submit-named-intent' : 'submit-intent';
      assert.equal(requests[index - 1]?.operation, expectedSubmit);
      assert.deepEqual(item.body.ref, ref);
      assert.equal(item.body.until, null);
      assert.equal(item.body.since, null);
    } else if (item.operation !== 'connect') {
      assert.equal(requests[index - 1]?.operation, 'connect');
    }
  }
  console.log('native Client mTLS tests passed; binary sha256=' + binaryDigest);
} finally {
  await new Promise<Error | undefined>(resolve => server.close(resolve));
}

// Keep the independent shared-contract corpus on the normal Native CI entry.
await import('./test-native-client-wire.test.mjs');
// Local ingress runs in the mandatory installed Local consumer, which owns
// an actual packaged runtime. This transport artifact has no Local provider.
scratch.passed();
