// Execute the checked-in public example in the existing external installation.
// This is a small example check, not another source/restart/fault matrix.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import {connect, type EmbeddedLocalOptions, type NodeConnectionOptions, type RunReference} from '@actql/node';
import type {SubmissionReference} from '@actql/sdk';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import * as duckdb from '@duckdb/node-api';
import {observeTwoSourceProvider, readCommittedRunSourceEvidence, readTwoSourceJournal} from './two-source-public-query.mjs';

const execute = promisify(execFile);
const example = resolve('two-source-example');
const expected = JSON.parse(await readFile(resolve(example, 'two-source-join.expected.json'), 'utf8'));
const environment = JSON.parse(await readFile(resolve(example, 'two-source.environment.json'), 'utf8'));
const readme = await readFile(resolve(example, 'README.md'), 'utf8');
const commands = [...readme.matchAll(/```bash\n([\s\S]*?)\n```/gu)].map(match => match[1]);
assert.equal(commands.length, 2);
assert.equal(commands[1], 'node two-source-example/setup-example.mjs\nnode two-source-example/run-example.mjs\ncat joined.jsonl');
type DocumentedMode = 'local' | 'https';
type ExampleReport = {
  status: 'running' | 'passed' | 'failed';
  entryPoint: string;
  cases: {mode: DocumentedMode; rows: unknown[]; columns: unknown; ref: RunReference;
    submissionRef: SubmissionReference; acceptedRuns: number; sourceInventory: unknown}[];
  commands: {command: string; args: string[]}[];
  provider?: ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>;
};
type LocalOptions = EmbeddedLocalOptions & {
  installation: NonNullable<EmbeddedLocalOptions['installation']> & {directory: string};
};
const report: ExampleReport = {status: 'running', entryPoint: '@actql/node', cases: [], commands: []};
const persist = () => writeFile('two-source-example-report.json', JSON.stringify(report, null, 2) + '\n');
async function run(command: string, args: string[]) {
  report.commands.push({command, args});
  await persist();
  const result = await execute(command, args, {timeout: 120_000, maxBuffer: 1024 * 1024});
  if (result.stdout) process.stdout.write(result.stdout);
  if (result.stderr) process.stderr.write(result.stderr);
}
async function verify(mode: DocumentedMode, options: NodeConnectionOptions, directory: string, submissionPath: string) {
  const installed = JSON.parse(await readFile(resolve(directory, 'source/environment.json'), 'utf8'));
  assert.deepEqual(installed.host_policy_profile.capacity, environment.host_policy_profile.capacity);
  const rows = (await readFile('joined.jsonl', 'utf8')).trimEnd().split('\n').map(line => JSON.parse(line));
  const description = JSON.parse(await readFile('joined.schema.json', 'utf8'));
  const ref = JSON.parse(await readFile('joined.run.json', 'utf8'));
  const submission = JSON.parse(await readFile(submissionPath, 'utf8'));
  const {submissionRef} = submission;
  assert.deepEqual(rows, expected.rows);
  assert.deepEqual(description.columns, expected.columns);
  const before = readTwoSourceJournal(directory);
  assert.equal(before.length, 1);
  assert.equal(before[0].physical_start_reserved, 1);
  const inventory = readCommittedRunSourceEvidence(directory, ref.runDefinitionCid);
  assert.deepEqual(inventory.map(source => source.source_ref).sort(),
    ['connector://crm/main/r#v', 'connector://crm/right/r#v']);
  assert.notEqual(inventory[0].source_evidence_cid, inventory[1].source_evidence_cid);
  for (const evidence of inventory) assert.match(evidence.snapshot_ref, /^sha256:[0-9a-f]{64}$/u);
  assert.notEqual(inventory[0].snapshot_ref, inventory[1].snapshot_ref);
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
  } finally { await client.close(); }
  assert.deepEqual(readTwoSourceJournal(directory), before);
  assert.deepEqual(readCommittedRunSourceEvidence(directory, ref.runDefinitionCid), inventory);
  report.cases.push({mode, rows, columns: description.columns, ref, submissionRef,
    acceptedRuns: before.length, sourceInventory: inventory});
  await persist();
  console.log(`Packed two-source documented example passed: ${mode}`);
}
await persist();
try {
  await run('bash', ['-eu', '-c', commands[1]]);
  const localOptions: LocalOptions = JSON.parse(await readFile('two-source-example-data/connection.json', 'utf8'));
  const firstRef = JSON.parse(await readFile('joined.run.json', 'utf8'));
  const localSubmissionPath = 'two-source-example-data/connection.json.submission.json';
  const originalSubmission = await readFile(localSubmissionPath, 'utf8');
  // A fresh Client process can read the published Run with neither Source
  // database available to acquire again.
  const unavailable: string[] = [];
  try {
    for (const name of ['left.duckdb', 'right.duckdb']) {
      const path = resolve(localOptions.installation.directory, name);
      await rename(path, path + '.retained');
      unavailable.push(path);
    }
    await run(process.execPath, ['two-source-example/run-example.mjs']);
    assert.deepEqual((await readFile('joined.jsonl', 'utf8')).trimEnd().split('\n').map(line => JSON.parse(line)), expected.rows);
    assert.deepEqual(JSON.parse(await readFile('joined.run.json', 'utf8')), firstRef);
    assert.equal(await readFile(localSubmissionPath, 'utf8'), originalSubmission);
    await verify('local', localOptions, localOptions.installation.directory, localSubmissionPath);
  } finally {
    for (const path of unavailable) await rename(path + '.retained', path);
  }
  await run(process.execPath, ['two-source-example/setup-example.mjs', '--https']);
  const directory = resolve('two-source-example-data/https-state');
  const account = await readFile(resolve(directory, 'source/account.json'));
  const permissions = JSON.parse(account.toString('utf8')).entries;
  assert.deepEqual(permissions.filter((entry: {entry_id: string}) =>
    ['read-result', 'read-run'].includes(entry.entry_id)), [
    {entry_id: 'read-result', outcome: 'allow', exclusions: [],
      principal: {any_of: ['operator']}, connection: {any_of: ['cli']},
      resource: {any_of: ['result/joined']}, operation: {any_of: ['read']}},
    {entry_id: 'read-run', outcome: 'allow', exclusions: [],
      principal: {any_of: ['operator']}, connection: {any_of: ['cli']},
      resource: {any_of: ['run']}, operation: {any_of: ['read']}},
  ]);
  const databases = {left: resolve(directory, 'left.duckdb'), right: resolve(directory, 'right.duckdb')};
  const provider = observeTwoSourceProvider(duckdb, databases);
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined,
    server: Server | undefined;
  try {
    host = await openInstalledRemoteHttpHost({directory,
      authorization: {principal: 'operator', connection: 'cli',
        realization: 'duckdb-acquired', currentAccount: () => account},
      authenticate: header => header === 'Bearer example-fixture' ? 'operator' : undefined});
    server = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    const options = {mode: 'remote', durability: 'durable', token: 'example-fixture',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`} satisfies NodeConnectionOptions;
    await writeFile('example-http-connection.json', JSON.stringify(options) + '\n');
    await run(process.execPath, ['two-source-example/run-example.mjs', 'example-http-connection.json']);
    const afterExecution = provider.snapshot();
    assert.equal(afterExecution.sourceReadSessions, 2);
    assert.deepEqual([...new Set(afterExecution.sourceReadCommands.map(item => item.database))].sort(),
      Object.values(databases).sort());
    const remoteSubmissionPath = 'example-http-connection.json.submission.json';
    const remoteSubmission = JSON.parse(await readFile(remoteSubmissionPath, 'utf8'));
    assert.notDeepEqual(remoteSubmission.submissionRef, JSON.parse(originalSubmission).submissionRef);
    assert.equal(remoteSubmission.connectionContext.endpoint, options.endpoint);
    assert.equal(JSON.stringify(remoteSubmission).includes(options.token), false);
    await verify('https', options, directory, remoteSubmissionPath);
    assert.deepEqual(provider.snapshot(), afterExecution, 'retained access and resubmission do not reopen sources');
    report.provider = afterExecution;
  } finally {
    if (server) { server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve)); }
    await host?.close();
    provider.restore();
  }
  report.status = 'passed';
} catch (error) { report.status = 'failed'; throw error; }
finally { await persist(); }
