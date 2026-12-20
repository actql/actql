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
type SourceObservation = ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>;
type SourceBinding = {source_ref: string; source_contract_cid: string; database_file: string};
type ExampleReport = {
  status: 'running' | 'passed' | 'failed';
  entryPoint: string;
  cases: {mode: DocumentedMode; rows: unknown[]; columns: unknown; ref: RunReference;
    submissionRef: SubmissionReference; acceptedRuns: number; sourceInventory: unknown}[];
  commands: {command: string; args: string[]}[];
  provider?: SourceObservation;
  localProvider?: SourceObservation;
};
type LocalOptions = EmbeddedLocalOptions & {
  installation: NonNullable<EmbeddedLocalOptions['installation']> & {directory: string};
};
const report: ExampleReport = {status: 'running', entryPoint: '@actql/node', cases: [], commands: []};
const persist = () => writeFile('two-source-example-report.json', JSON.stringify(report, null, 2) + '\n');
async function run(command: string, args: string[], env = process.env) {
  report.commands.push({command, args});
  await persist();
  const result = await execute(command, args, {env, timeout: 120_000, maxBuffer: 1024 * 1024});
  if (result.stdout) process.stdout.write(result.stdout);
  if (result.stderr) process.stderr.write(result.stderr);
}
function databasePaths(directory: string) {
  return {left: resolve(directory, 'left.duckdb'), right: resolve(directory, 'right.duckdb')};
}

function assertIndependentReads(observation: SourceObservation, directory: string) {
  assert.equal(observation.sourceReadSessions, 2);
  assert.deepEqual([...new Set(observation.sourceReadCommands.map(item => item.database))].sort(),
    Object.values(databasePaths(directory)).sort());
}

function childSourceObservation(directory: string, output: string) {
  const monitor = `
    import {writeFileSync} from 'node:fs';
    import {observeTwoSourceProvider} from ${JSON.stringify(new URL('./two-source-public-query.mjs', import.meta.url).href)};
    if (process.argv[1] === ${JSON.stringify(resolve(example, 'run-example.mjs'))}) {
      const duckdb = await import(${JSON.stringify(import.meta.resolve('@duckdb/node-api'))});
      const observer = observeTwoSourceProvider(duckdb, ${JSON.stringify(databasePaths(directory))});
      process.once('exit', () => writeFileSync(${JSON.stringify(resolve(output))}, JSON.stringify(observer.snapshot())));
    }
  `;
  const preload = 'data:text/javascript;base64,' + Buffer.from(monitor).toString('base64');
  return {...process.env, NODE_OPTIONS: [process.env.NODE_OPTIONS, '--import=' + preload].filter(Boolean).join(' ')};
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
  const databases = Object.values(databasePaths(directory));
  const inventory = readCommittedRunSourceEvidence(directory, ref.runDefinitionCid, databases);
  assert.deepEqual(inventory.map(source => source.source_ref).sort(),
    ['connector://crm/main/r#v', 'connector://crm/right/r#v']);
  const {native: {source}}: {native: {source: SourceBinding & {additional_sources: SourceBinding[]}}} =
    JSON.parse(await readFile(resolve(directory, 'source/source-installation.json'), 'utf8'));
  const bindings = [source, ...source.additional_sources];
  assert.deepEqual(bindings.map(binding => [binding.source_ref, binding.database_file]), [
    ['connector://crm/main/r#v', 'left.duckdb'], ['connector://crm/right/r#v', 'right.duckdb'],
  ]);
  for (const evidence of inventory) {
    const binding = bindings.find(binding => binding.source_ref === evidence.source_ref);
    assert.ok(binding);
    assert.equal(evidence.source_contract_cid, binding.source_contract_cid);
  }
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
  assert.deepEqual(readCommittedRunSourceEvidence(directory, ref.runDefinitionCid, databases), inventory);
  report.cases.push({mode, rows, columns: description.columns, ref, submissionRef,
    acceptedRuns: before.length, sourceInventory: inventory});
  await persist();
  console.log(`Packed two-source documented example passed: ${mode}`);
}
await persist();
try {
  const localDirectory = resolve('two-source-example-data/actql-state');
  const localObservation = 'two-source-local-observation.json';
  await run('bash', ['-eu', '-c', commands[1]], childSourceObservation(localDirectory, localObservation));
  const localOptions: LocalOptions = JSON.parse(await readFile('two-source-example-data/connection.json', 'utf8'));
  assert.equal(localOptions.installation.directory, localDirectory);
  report.localProvider = JSON.parse(await readFile(localObservation, 'utf8')) as SourceObservation;
  assertIndependentReads(report.localProvider, localDirectory);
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
    const coldObservation = 'two-source-local-cold-observation.json';
    await run(process.execPath, ['two-source-example/run-example.mjs'], childSourceObservation(localDirectory, coldObservation));
    const cold = JSON.parse(await readFile(coldObservation, 'utf8')) as SourceObservation;
    assert.deepEqual(cold.sourceProviderOpens, []);
    assert.equal(cold.sourceIo, 0);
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
  assert.deepEqual(account, await readFile(resolve(localDirectory, 'source/account.json')));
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
  const provider = observeTwoSourceProvider(duckdb, databasePaths(directory));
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
    assertIndependentReads(afterExecution, directory);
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
