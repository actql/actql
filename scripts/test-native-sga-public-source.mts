import assert from 'node:assert/strict';
import {openNativeGraphSourceHost} from './fixtures/native-graph-source-host.mjs';
import {execFile} from 'node:child_process';
import {createHash, randomUUID} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {localSqliteCombinedFormat} from '../adapters/store-local/local-sqlite-format.generated.mjs';
import {pathToFileURL} from 'node:url';
import type {AddressInfo} from 'node:net';
import type {Client} from '@actql/node';
import type {openInstalledRemoteHttpHost as OpenInstalledRemote} from '@actql/local-node/http-host';

type NativeStatement = {stream(...args: unknown[]): unknown};
type ExpectedResult = {rows: readonly unknown[]; columns: readonly unknown[]; unordered?: boolean};
type AcceptedCase = {name: string; format: string; text: string;
  results: Partial<Record<string, ExpectedResult>>};
type RefusedCase = {name: string; format: string; text: string; expectedCode?: string};
type CommandObservation = {args: string[]; code: number | string; stdout: string; stderr: string};

const installation = process.argv[2];
const executable = process.argv[3];
const evidenceDirectory = process.argv[4] ?? installation;
if (!installation || !executable) {
  throw new Error('Usage: node test-native-sga-public-source.mjs ' +
    '<packed-installation> <native-client-executable>');
}
const requireInstalled = createRequire(join(installation, 'package.json'));
const {graphSourceSuccesses, graphSourceRefusals}: {
  graphSourceSuccesses: readonly AcceptedCase[]; graphSourceRefusals: readonly RefusedCase[];
} =
  await import(pathToFileURL(join(installation, 'graph-source-input.mjs')).href) as
  typeof import('./fixtures/graph-source-input.mjs');
const {connect} = await import(pathToFileURL(requireInstalled.resolve('@actql/node')).href) as
  typeof import('@actql/node');
const controls = process.argv.slice(5);
const sourceOnly = controls.includes('--authored-source-only');
const binaryControl = controls.find(argument => argument.startsWith('--installed-binary='));
const installedBinary = binaryControl?.slice('--installed-binary='.length);
assert(binaryControl === undefined || installedBinary, 'Installed Native binary path is required');
// Reuse independently authored public sources/expectations, without converting
// them to machine Programs before submission. Keep the JSON control separate.
const cases: readonly AcceptedCase[] = sourceOnly ? graphSourceSuccesses
  : [{name: 'graph-parallel', format: 'json',
    text: await readFile(join(installation, 'fixtures/graph-parallel.program.json'), 'utf8'),
    results: {answer: {rows: [{key: 10}, {key: 11}], columns: [
      {name: 'key', contract: {type: 'number', nullable: false}},
    ]}}}, ...graphSourceSuccesses];
const coldGraphName = 'keyed-static-label';
assert(cases.some(({name}) => name === coldGraphName), 'The authored Graph recovery case is required');
let providerIo = 0, dispatches = 0;
const {DuckDBPreparedStatement}: {DuckDBPreparedStatement: {prototype: NativeStatement}} = createRequire(
  requireInstalled.resolve('@actql/local-node'))('@duckdb/node-api');
const stream = DuckDBPreparedStatement.prototype.stream;
DuckDBPreparedStatement.prototype.stream = function(this: NativeStatement, ...args: unknown[]) {
  providerIo++;
  return Reflect.apply(stream, this, args);
};
const {openInstalledRemoteHttpHost} = await import(pathToFileURL(
  requireInstalled.resolve('@actql/local-node/http-host')).href) as
  {openInstalledRemoteHttpHost: typeof OpenInstalledRemote};
const adoptOriginal = (name: string) => openNativeGraphSourceHost({
  sourceOnly, installation, cases, stateDirectory: join(installation, `sga-native-state-${name}`),
  observeDispatch(operation) {
    if (operation === 'physical_start_reserved') dispatches++;
  },
}, async options => {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  return {openHost: () => openInstalledRemoteHttpHost(options),
    journalPath: join(options.directory, stateDirectory, journalDatabaseFile)};
});
type AdoptedOriginal = Awaited<ReturnType<typeof adoptOriginal>>;
let original: AdoptedOriginal | undefined;
let host: Awaited<ReturnType<AdoptedOriginal['openHost']>> | undefined;
let lostSubmit: {status: number; body: string | undefined} | undefined;
let loseSubmitReply = false;
const server = createServer({
  key: await readFile(join(installation, 'remote.key')),
  cert: await readFile(join(installation, 'remote.crt')),
}, (request, response) => {
  assert(host);
  if (loseSubmitReply && request.url === '/actql/client/0.1/submit-intent') {
    loseSubmitReply = false;
    response.end = function (body?: unknown) {
      lostSubmit = {status: this.statusCode, body: typeof body === 'string' ? body : undefined};
      return this.destroy();
    };
  }
  return host.handler(request, response);
});
await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
let client: Client | undefined;
const closeHost = async () => {
  if (!host) return;
  server.closeAllConnections();
  await host.close();
  host = undefined;
};
const reopenHost = async () => {
  assert(original);
  await closeHost();
  host = await original.openHost();
};
const selectOriginal = async (name: string) => {
  client?.close();
  client = undefined;
  await closeHost();
  // Earlier Results must not spend the object quota of an independent case.
  original = await adoptOriginal(name);
  host = await original.openHost();
  const connected = await connect({mode: 'remote', endpoint, token: 'fixture-token', durability: 'durable'});
  client = connected;
  return connected;
};
const observe = () => {
  // The fixed-fork Host owns the product connection. Observe only committed
  // rows from the adopted Journal after each public operation returns.
  assert(original);
  const journal = new DatabaseSync(original.journalPath, {readOnly: true});
  try {
    journal.exec('BEGIN');
    assert.equal(journal.prepare('PRAGMA application_id').get()?.application_id,
      localSqliteCombinedFormat.applicationId);
    const acceptedRuns = journal.prepare(
      "SELECT COUNT(*) AS runs FROM actql_records WHERE namespace = 'client_runs'").get()?.runs;
    assert(typeof acceptedRuns === 'number');
    return {providerIo, dispatches, acceptedRuns};
  } finally {
    journal.close();
  }
};
const executableCid = 'sha256:' + createHash('sha256')
  .update(await readFile(executable)).digest('hex');
const binaryCid = installedBinary === undefined ? executableCid
  : 'sha256:' + createHash('sha256').update(await readFile(installedBinary)).digest('hex');
await writeFile(join(installation, 'native-connection.json'),
  JSON.stringify({mode: 'remote', owner: 'remote', consentRefs: [], runners: []}));
await writeFile(join(installation, 'native-token.txt'), 'fixture-token\n', {mode: 0o600});
const common = ['--endpoint', endpoint,
  '--connection-root', installation, '--connection-file', 'native-connection.json',
  '--token-root', installation, '--token-file', 'native-token.txt',
  '--http-library', process.platform === 'darwin'
    ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4',
  '--ca', join(installation, 'remote.crt'),
  '--cert', join(installation, 'remote.crt'),
  '--key', join(installation, 'remote.key')];
const log: CommandObservation[] = [];
const submissions = new Map<string, {filename: string; attemptId: string}>();
const run = async (...args: string[]) => {
  if (['aql', 'start', 'lookup-submission'].includes(args[0])) {
    const nonce = args[args.indexOf('--request-id') + 1];
    if (!submissions.has(nonce)) {
      assert.notEqual(args[0], 'lookup-submission', 'lookup requires saved original');
      const filename = `submission-${nonce}.json`;
      await writeFile(join(installation, filename),
        JSON.stringify(client!.newSubmission({nonce})), {mode: 0o600});
      submissions.set(nonce, {filename, attemptId: `native-submit-${randomUUID()}`});
    }
    const original = submissions.get(nonce)!;
    args.push('--submission-ref-file', original.filename);
    if (args[0] === 'lookup-submission') args.splice(args.indexOf('--request-id'), 2);
    else args.push('--operation-attempt-id', original.attemptId);
  }
  return new Promise<string>((resolve, reject) => {
  execFile(executable, [...common, ...args], {cwd: installation,
    timeout: 60000, maxBuffer: 1024 * 1024}, (error, stdout, stderr) => {
    log.push({args, code: error?.code ?? 0, stdout, stderr});
    if (error) reject(new Error(`${args[0]}: ${stderr}`, {cause: error}));
    else resolve(stdout);
  });
});
};
try {
  await selectOriginal('lost-reply');
  const profile = JSON.parse(await run('connect'));
  assert.equal(profile.mode, 'remote');
  const retained = graphSourceSuccesses.find(item => item.name === 'data-retained-results');
  assert(retained, 'The original two-Result Values control is required');
  const retainedFile = 'lost-reply.native-source';
  await writeFile(join(installation, retainedFile), retained.text);
  const retainedRequest = `sga-native-lost-reply-${randomUUID()}`;
  const beforeLoss = observe();
  assert.equal(beforeLoss.acceptedRuns, 0);
  loseSubmitReply = true;
  await assert.rejects(run('aql', '--program-file', retainedFile,
    '--format', retained.format, '--request-id', retainedRequest), /SubmissionUnknown/u);
  assert.equal(lostSubmit?.status, 200, 'Only the completed Host reply is lost');
  assert(lostSubmit.body);
  const recorded = JSON.parse(lostSubmit.body);
  assert.equal(recorded.kind, 'recorded');
  assert.equal(recorded.outcome.kind, 'ready');
  assert.ok(recorded.outcome.admission.ref);
  const afterLoss = observe();
  assert.deepEqual(afterLoss, {...beforeLoss,
    dispatches: beforeLoss.dispatches + 1, acceptedRuns: beforeLoss.acceptedRuns + 1});

  // Reopen the same adopted Journal while retaining the original submission
  // reference. Every lookup and result read runs in a new Native process.
  await reopenHost();
  const recovered = JSON.parse(await run('lookup-submission', '--request-id', retainedRequest));
  assert.equal(recovered.kind, 'ready');
  assert.deepEqual(recovered.admission.ref, recorded.outcome.admission.ref);
  const recoveredFile = 'lost-reply.native-ref.json';
  await writeFile(join(installation, recoveredFile), JSON.stringify(recovered.admission.ref));
  assert.equal(JSON.parse(await run('wait', '--ref-file', recoveredFile)).status, 'succeeded');
  for (const [resultName, result] of Object.entries(retained.results)) {
    assert(result);
    const payload = (await run('read', '--ref-file', recoveredFile, '--result-name', resultName,
      '--attempt-id', `sga-native-recover-${randomUUID()}`)).trimEnd();
    const rows = payload === '' ? [] : payload.split('\n').map(line => JSON.parse(line));
    assert.deepEqual(rows, result.rows, resultName);
  }
  assert.deepEqual(observe(), afterLoss, 'Cold lookup/read must preserve the accepted Run without another start');
  console.log('native lost submit response retains both Named Results across Host reopen');
  for (const {name, text, format, results} of cases) {
    const active = await selectOriginal(name);
    const sourceFile = `${name}.native-source`;
    await writeFile(join(installation, sourceFile), text);
    const requestId = `sga-native-${name}-${randomUUID()}`;
    const beforeSubmit = observe();
    assert.equal(beforeSubmit.acceptedRuns, 0, name);
    const accepted = JSON.parse(await run('aql', '--program-file',
      sourceFile, '--format', format, '--request-id', requestId));
    assert.ok(accepted.ref, name);
    const refFile = `${name}.native-ref.json`;
    await writeFile(join(installation, refFile), JSON.stringify(accepted.ref));
    const state = JSON.parse(await run('wait', '--ref-file', refFile));
    assert.equal(state.status, 'succeeded', name);
    const beforeRead = observe();
    assert.equal(beforeRead.acceptedRuns - beforeSubmit.acceptedRuns, 1, name);
    assert.equal(beforeRead.dispatches - beforeSubmit.dispatches, 1, name);
    assert.equal(beforeRead.providerIo - beforeSubmit.providerIo, 0, name);
    if (name === coldGraphName) {
      await reopenHost();
      const recovered = JSON.parse(await run('lookup-submission', '--request-id', requestId));
      assert.equal(recovered.kind, 'ready', name);
      assert.deepEqual(recovered.admission.ref, accepted.ref, name);
    }
    const attached = await active.attach(accepted.ref);
    for (const [resultName, result] of Object.entries(results as Record<string, ExpectedResult>)) {
      const payload = (await run('read', '--ref-file', refFile,
        '--result-name', resultName,
        '--attempt-id', `sga-native-read-${randomUUID()}`)).trimEnd();
      const rows = payload === '' ? []
        : payload.split('\n').map(line => JSON.parse(line));
      const canonical = (value: unknown): unknown => Array.isArray(value) ? value.map(canonical)
        : value !== null && typeof value === 'object'
          ? Object.fromEntries(Object.keys(value).sort().map(key => [key, canonical((value as Record<string, unknown>)[key])])) : value;
      if (result.unordered) assert.deepEqual(rows.map(row => JSON.stringify(canonical(row))).sort(),
        result.rows.map(row => JSON.stringify(canonical(row))).sort(), `${name}.${resultName}`);
      else assert.deepEqual(rows, result.rows, `${name}.${resultName}`);
      assert.deepEqual((await attached.result(resultName).describe()).columns,
        result.columns, `${name}.${resultName} declared columns/types/nullability`);
    }
    assert.deepEqual(JSON.parse(await run('aql', '--program-file', sourceFile,
      '--format', format, '--request-id', requestId)).ref, accepted.ref);
    assert.deepEqual(JSON.parse(await run('lookup-submission', '--request-id', requestId)).admission.ref, accepted.ref);
    assert.deepEqual(observe(), beforeRead, 'read/describe/identical resubmit must not start execution again');
    const recovery = name === coldGraphName ? ' after Host reopen' : '';
    console.log(`native ${name} ${format === 'json' ? 'machine Program' : 'authored source'} and Named Results passed${recovery}`);
  }
  const inputCodes = new Set<string | undefined>(['ClientProgramInvalidInput', 'ClientParametersInvalid',
    'ClientParametersTooLarge', 'ClientProgramUnsupported', 'ClientProgramNeedsInputs', 'ClientProgramRejected']);
  for (const {name, text, format, expectedCode} of graphSourceRefusals) {
    await selectOriginal(name);
    const sourceFile = `${name}.native-source`;
    await writeFile(join(installation, sourceFile), text);
    const requestId = `sga-native-refuse-${name}-${randomUUID()}`;
    const before = observe();
    assert.equal(before.acceptedRuns, 0, name);
    await assert.rejects(run('aql', '--program-file', sourceFile, '--format', format,
      '--request-id', requestId), error => {
      const code = /^aql: actql-native-client: (\w+)\s*$/u.exec(String((error as Error).message))?.[1];
      assert.ok(expectedCode === undefined ? inputCodes.has(code) : code === expectedCode,
        `confirmed typed preparation refusal: ${code}`);
      return true;
    });
    const refused = JSON.parse(await run('lookup-submission', '--request-id', requestId));
    assert.equal(refused.kind, 'not_accepted');
    assert.equal(Object.hasOwn(refused, 'admission'), false);
    assert.deepEqual(observe(), before, 'refused source must not admit a Run, dispatch or perform provider I/O');
    console.log(`native ${name} typed pre-admission refusal passed`);
  }
} finally {
  await writeFile(join(evidenceDirectory, 'native-sga.log'),
    JSON.stringify({binaryCid, ...(installedBinary === undefined ? {} : {launcherCid: executableCid}),
      cases: cases.map(({name, format}) => ({name, format})),
      refusals: graphSourceRefusals.map(({name, format}) => ({name, format})), log}, null, 2));
  client?.close();
  server.closeAllConnections();
  await new Promise<Error | undefined>(resolve => server.close(resolve));
  await host?.close();
  DuckDBPreparedStatement.prototype.stream = stream;
}
