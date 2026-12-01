// A new OS process reopens the same installed product and exact saved references.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import type {Client, NodeConnectionOptions, OpenOptions} from '@actql/node';
import type {FixtureRefusal, PublicQuerySuccess} from './public-query-input.mjs';
import {DatabaseSync} from 'node:sqlite';
import {sourcefreeFixtureAuthorization} from './release-sourcefree-authorization.mjs';
import {selectInstalledSourcefreeQuerySuite, sourcefreeSuiteRequiresReread}
  from '../release-sourcefree-query-cases.mjs';
import {guardReleaseSourcefreeIo} from './release-sourcefree-io.mjs';
type RemoteOptions = Extract<NodeConnectionOptions, {mode: 'remote'}>;
type InstallOptions = OpenOptions | RemoteOptions;
// Each factory and its options move together in the transport selection.
type ConnectClient = (options: InstallOptions) => Promise<Client>;
type InstalledHost = Awaited<ReturnType<typeof import('@actql/local-node/http-host')['openInstalledRemoteHttpHost']>>;
type SelectedCases = {calendarArtifact?: NonNullable<Parameters<typeof import('@actql/local-node/http-host')['openInstalledRemoteHttpHost']>[0]['calendarArtifact']>;
  successes: readonly PublicQuerySuccess[]; refusals: readonly FixtureRefusal[]};
const mode = process.argv[2];
assert.ok(['local', 'https'].includes(mode));
const suite = process.argv[3] ?? 'time-series';
assert.equal(sourcefreeSuiteRequiresReread(suite), true);
const saved: {suite:string;complete:boolean;successNames:string[];refusalNames:string[];
  completed: {name:string;ref:Parameters<Client['attach']>[0];submissionRef:ReturnType<Client['newSubmission']>}[]} = JSON.parse(await readFile(`sourcefree-${mode}.json`, 'utf8'));
const cases = selectInstalledSourcefreeQuerySuite(suite) as SelectedCases;
assert.equal(saved.suite, suite); assert.equal(saved.complete, true);
assert.deepEqual(saved.successNames, cases.successes.map(item => item.name));
assert.deepEqual(saved.refusalNames, cases.refusals.map(item => item.name));
const authorization = await sourcefreeFixtureAuthorization(mode, suite, {reopen: true});
const directory = resolve(`sourcefree-${mode}`), completed = [], io = guardReleaseSourcefreeIo();
let primary: unknown, host: InstalledHost | undefined, server: Server | undefined, client: Client | undefined;
const count = () => {
  io.assertQuiet();
  const journal = new DatabaseSync(resolve(directory, 'requests/client-requests.sqlite3'), {readOnly: true});
  try {return (journal.prepare('SELECT COUNT(*) AS count FROM client_requests').get() as {count: number}).count;}
  finally {journal.close();}
};
try {
  const {open} = await import('@actql/node');
  const {connect} = await import('@actql/sdk');
  let factory: typeof open | typeof connect = open, options: InstallOptions = {stateDir: directory, durability: 'durable', installation: {
    authorization, resolveSourceSecret: io.resolveSourceSecret,
    ...(cases.calendarArtifact === undefined ? {} : {calendarArtifact: cases.calendarArtifact})}};
  if (mode === 'https') {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    host = await openInstalledRemoteHttpHost({directory, authorization,
      resolveSourceSecret: io.resolveSourceSecret,
      ...(cases.calendarArtifact === undefined ? {} : {calendarArtifact: cases.calendarArtifact}),
      authenticate: header => header === 'Bearer sourcefree-test' ? userInfo().username : undefined});
    server = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    await new Promise<void>((resolve, reject) => {server!.once('error', reject); server!.listen(0, '127.0.0.1', resolve);});
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    io.allowTransportOrigin(new URL(endpoint).origin);
    factory = connect; options = {mode: 'remote', endpoint, token: 'sourcefree-test'};
  }
  client = await (factory as ConnectClient)(options);
  const before = count(); assert.equal(before, cases.successes.length);
  for (const [index, fixture] of cases.successes.entries()) {
    const original = saved.completed[index]; assert.equal(original.name, fixture.name);
    const execution = await client.attach(original.ref), observedResults: Record<string, {rows: unknown; columns: unknown}> = {};
    for (const [name, expected] of Object.entries(fixture.results!)) {
      const result = execution.result(name);
      const rows = await result.all(), columns = (await result.describe()).columns;
      assert.deepEqual(rows, expected.rows); assert.deepEqual(columns, expected.columns);
      observedResults[name] = {rows, columns};
    }
    const lookup = await client.lookupSubmission(original.submissionRef);
    assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.submissionRef, original.submissionRef);
    assert.deepEqual(lookup.admission!.ref, original.ref);
    const {name, text, results, sourceReadCount, sourceReadSessionCount, ...input} = fixture;
    const resent = await client.startSource(text, {...input, submissionRef: original.submissionRef});
    assert.deepEqual(resent.ref, original.ref); assert.equal((await resent.wait()).status, 'succeeded');
    assert.equal(count(), before); io.assertQuiet();
    completed.push({name, ref: original.ref, submissionRef: original.submissionRef,
      observedResults, beforeAcceptedRuns: before, afterAcceptedRuns: count()});
  }
} catch (error) {primary = error;}
finally {
  try {await client?.close();} catch (error) {primary ??= error;}
  try {if (server) {server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve));}}
  catch (error) {primary ??= error;}
  try {await host?.close();} catch (error) {primary ??= error;}
  const providerObservation = io.snapshot(); io.close();
  await writeFile(`sourcefree-reread-${mode}.json`, JSON.stringify({mode, suite,
    phase: 'fresh-process-reread', complete: primary === undefined, completed, providerObservation}, null, 2) + '\n',
  {flag: 'wx'});
}
if (primary !== undefined) throw primary;
