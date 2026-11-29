// Execute the checked-in public example in the existing external installation.
// This is a small example check, not another source/restart/fault matrix.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {createServer} from 'node:https';
import type {Server} from 'node:https';
import {userInfo} from 'node:os';
import {connect} from '@actql/node';
import type {Client, DynamicRow, HostCapacityPolicy, NodeConnectionOptions, Result, RunReference,
  SourceProfilePaths} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import * as duckdb from '@duckdb/node-api';
import {canonical, observeTwoSourceProvider, readTwoSourceJournal} from './two-source-public-query.mjs';

type Mode = 'local' | 'https';
type SubmissionRef = ReturnType<Client['newSubmission']>;
type LocalConnection = Extract<NodeConnectionOptions, {mode: 'local'}> & {installation: {
  directory: string; sourceProfilePaths: SourceProfilePaths; hostCapacityPolicy: HostCapacityPolicy;
}};
type Description = Awaited<ReturnType<Result['describe']>>;
type SourceInventory = {acquisitions: {checkedSource: {sourceRef: string};
  physicalBinding: {database: string}}[]};
type ExampleRecord = {mode: Mode; rows: DynamicRow[]; columns: Description['columns']; ref: RunReference;
  submissionRef: SubmissionRef; acceptedRuns: number; sourceInventory: SourceInventory};
type ExampleReport = {status: 'running' | 'passed' | 'failed'; entryPoint: string; cases: ExampleRecord[];
  commands: {command: string; args: string[]}[];
  provider?: ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>};

const execute = promisify(execFile);
const example = resolve('two-source-example');
const expected: Pick<ExampleRecord, 'rows' | 'columns'> = JSON.parse(await readFile(resolve(example, 'two-source-join.expected.json'), 'utf8'));
const readme = await readFile(resolve(example, 'README.md'), 'utf8');
const commands = [...readme.matchAll(/```bash\n([\s\S]*?)\n```/gu)].map(match => match[1]);
assert.equal(commands.length, 2);
assert.equal(commands[1], 'node two-source-example/setup-example.mjs\nnode two-source-example/run-example.mjs\ncat joined.jsonl');
const report: ExampleReport = {status: 'running', entryPoint: '@actql/node', cases: [], commands: []};
const persist = () => writeFile('two-source-example-report.json', JSON.stringify(report, null, 2) + '\n');
async function run(command: string, args: string[]) {
  report.commands.push({command, args});
  await persist();
  const result = await execute(command, args, {timeout: 120_000, maxBuffer: 1024 * 1024});
  if (result.stdout) process.stdout.write(result.stdout);
  if (result.stderr) process.stderr.write(result.stderr);
}
async function verify(mode: Mode, options: NodeConnectionOptions, directory: string, submissionPath: string) {
  const rows: DynamicRow[] = (await readFile('joined.jsonl', 'utf8')).trimEnd().split('\n')
    .map(line => JSON.parse(line));
  const description: Description = JSON.parse(await readFile('joined.schema.json', 'utf8'));
  const ref: RunReference = JSON.parse(await readFile('joined.run.json', 'utf8'));
  const submission: {submissionRef: SubmissionRef} = JSON.parse(await readFile(submissionPath, 'utf8'));
  const {submissionRef} = submission;
  assert.deepEqual(rows, expected.rows);
  assert.deepEqual(description.columns, expected.columns);
  const before = readTwoSourceJournal(directory);
  assert.equal(before.length, 1);
  assert.equal(before[0].physical_start_reserved, 1);
  const admission = before[0].run_admission_evidence_json;
  assert(typeof admission === 'string');
  const {sourceInventory}: {sourceInventory: string} = JSON.parse(admission);
  const inventory: SourceInventory = JSON.parse(sourceInventory);
  assert.equal(inventory.acquisitions.length, 2);
  assert.notEqual(inventory.acquisitions[0].checkedSource.sourceRef,
    inventory.acquisitions[1].checkedSource.sourceRef);
  assert.notEqual(inventory.acquisitions[0].physicalBinding.database,
    inventory.acquisitions[1].physicalBinding.database);
  const client = await connect(options);
  try {
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.deepEqual(lookup.admission.ref, ref);
    const execution = await client.attach(ref);
    assert.equal((await execution.status()).status, 'succeeded');
    assert.deepEqual(await execution.result('joined').all(), expected.rows);
    const reader = execution.result('joined').rows();
    assert.deepEqual(await Array.fromAsync(reader), expected.rows);
    assert.equal(reader.state(), 'complete');
    const repeated = await client.startSource(await readFile(resolve(example, 'two-source-join.program.json'), 'utf8'),
      {format: 'json', submissionRef});
    assert.deepEqual(repeated.ref, ref);
  } finally { client.close(); }
  assert.deepEqual(readTwoSourceJournal(directory), before);
  report.cases.push({mode, rows, columns: description.columns, ref, submissionRef,
    acceptedRuns: before.length, sourceInventory: inventory});
  await persist();
  console.log(`Packed two-source documented example passed: ${mode}`);
}
await persist();
try {
  await run('bash', ['-eu', '-c', commands[1]]);
  const localOptions: LocalConnection = JSON.parse(await readFile('two-source-example-data/connection.json', 'utf8'));
  const firstRef = JSON.parse(await readFile('joined.run.json', 'utf8'));
  const localSubmissionPath = 'two-source-example-data/connection.json.submission.json';
  const originalSubmission = await readFile(localSubmissionPath, 'utf8');
  // Reexecute the exact public script without running setup twice.
  await run(process.execPath, ['two-source-example/run-example.mjs']);
  assert.deepEqual((await readFile('joined.jsonl', 'utf8')).trimEnd().split('\n').map(line => JSON.parse(line)), expected.rows);
  assert.deepEqual(JSON.parse(await readFile('joined.run.json', 'utf8')), firstRef);
  assert.equal(await readFile(localSubmissionPath, 'utf8'), originalSubmission);
  await verify('local', localOptions, localOptions.installation.directory, localSubmissionPath);
  const directory = resolve('two-source-example-http-state');
  const provider = observeTwoSourceProvider(duckdb, {
    left: resolve('two-source-example-data/left.duckdb'),
    right: resolve('two-source-example-data/right.duckdb'),
  });
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: Server | undefined;
  try {
    host = await openInstalledRemoteHttpHost({directory,
      sourceProfilePaths: localOptions.installation.sourceProfilePaths,
      hostCapacityPolicy: localOptions.installation.hostCapacityPolicy,
      authorization: {accountConfiguration: canonical({
        version: 'actql-execution-account-config/0.1', account_id: 'packed-query-http',
        entries: [{entry_id: 'read-original', outcome: 'allow',
          principal: {any_of: [userInfo().username]}, connection: {any_of: ['actql-remote-host']},
          resource: {any_of: ['result/joined', 'run']}, operation: {any_of: ['read']}, exclusions: []},
        {entry_id: 'request-original', outcome: 'allow',
          principal: {any_of: [userInfo().username]}, connection: {any_of: ['actql-remote-host']},
          resource: {any_of: ['duckdb-acquired']}, operation: {any_of: ['write']}, exclusions: []}],
      })},
      authenticate: header => header === 'Bearer example-fixture' ? userInfo().username : undefined});
    server = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    const listener = server;
    await new Promise<void>(resolve => listener.listen(0, '127.0.0.1', resolve));
    const address = server.address();
    assert(address && typeof address === 'object');
    const options = {mode: 'remote', durability: 'durable', token: 'example-fixture',
      endpoint: `https://127.0.0.1:${address.port}/`} as const satisfies NodeConnectionOptions;
    await writeFile('example-http-connection.json', JSON.stringify(options) + '\n');
    await run(process.execPath, ['two-source-example/run-example.mjs', 'example-http-connection.json']);
    const afterExecution = provider.snapshot();
    assert.equal(afterExecution.sourceReadSessions, 2);
    assert.deepEqual([...new Set(afterExecution.sourceReadCommands.map(item => item.database))].sort(),
      [resolve('two-source-example-data/left.duckdb'), resolve('two-source-example-data/right.duckdb')].sort());
    const remoteSubmissionPath = 'example-http-connection.json.submission.json';
    const remoteSubmission = JSON.parse(await readFile(remoteSubmissionPath, 'utf8'));
    assert.notDeepEqual(remoteSubmission.submissionRef, JSON.parse(originalSubmission).submissionRef);
    assert.equal(remoteSubmission.connectionContext.endpoint, options.endpoint);
    assert.equal(JSON.stringify(remoteSubmission).includes(options.token), false);
    await verify('https', options, directory, remoteSubmissionPath);
    assert.deepEqual(provider.snapshot(), afterExecution, 'retained access and resubmission do not reopen sources');
    report.provider = afterExecution;
  } finally {
    if (server) {
      const listener = server;
      listener.closeAllConnections();
      await new Promise(resolve => listener.close(resolve));
    }
    await host?.close();
    provider.restore();
  }
  report.status = 'passed';
} catch (error) { report.status = 'failed'; throw error; }
finally { await persist(); }
