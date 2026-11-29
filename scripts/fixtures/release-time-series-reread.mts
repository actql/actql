// A new OS process reopens the same installed product and exact saved references.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {createServer, type Server} from 'node:https';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import type {Client, DynamicRow, Result, RunReference} from '@actql/node';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {sourcefreeFixtureAuthorization} from './release-sourcefree-authorization.mjs';
import {selectInstalledSourcefreeQuerySuite, sourcefreeSuiteRequiresReread}
  from '../release-sourcefree-query-cases.mjs';
import {guardReleaseSourcefreeIo} from './release-sourcefree-io.mjs';
const mode = process.argv[2];
assert.ok(mode === 'local' || mode === 'https');
const suite = process.argv[3] ?? 'time-series';
assert.equal(sourcefreeSuiteRequiresReread(suite), true);
type Original = {name: string; ref: RunReference; submissionRef: ReturnType<Client['newSubmission']>};
type SavedEvidence = {suite: string; complete: boolean; successNames: string[]; refusalNames: string[]; completed: Original[]};
type ObservedResult = {rows: DynamicRow[]; columns: Awaited<ReturnType<Result['describe']>>['columns']};
type Reread = Original & {observedResults: Record<string, ObservedResult>; beforeAcceptedRuns: number; afterAcceptedRuns: number};

const saved: SavedEvidence = JSON.parse(await readFile(`sourcefree-${mode}.json`, 'utf8'));
const cases = selectInstalledSourcefreeQuerySuite(suite);
const calendarArtifact = 'calendarArtifact' in cases ? cases.calendarArtifact : undefined;
assert.equal(saved.suite, suite); assert.equal(saved.complete, true);
assert.deepEqual(saved.successNames, cases.successes.map(item => item.name));
assert.deepEqual(saved.refusalNames, cases.refusals.map(item => item.name));
const authorization = await sourcefreeFixtureAuthorization(mode, suite, {reopen: true});
const directory = resolve(`sourcefree-${mode}`), io = guardReleaseSourcefreeIo();
const completed: Reread[] = [];
let primary: unknown, client: Client | undefined, server: Server | undefined;
let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
const count = () => {
  io.assertQuiet();
  const journal = new DatabaseSync(resolve(directory, 'requests/client-requests.sqlite3'), {readOnly: true});
  try {
    const count = journal.prepare('SELECT COUNT(*) AS count FROM client_requests').get()?.count;
    assert(typeof count === 'number');
    return count;
  }
  finally {journal.close();}
};
try {
  const {open} = await import('@actql/node');
  const {connect} = await import('@actql/sdk');
  if (mode === 'local') {
    client = await open({stateDir: directory, durability: 'durable', installation: {
      authorization, resolveSourceSecret: io.resolveSourceSecret,
      ...(calendarArtifact === undefined ? {} : {calendarArtifact})}});
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    host = await openInstalledRemoteHttpHost({directory, authorization,
      resolveSourceSecret: io.resolveSourceSecret,
      ...(calendarArtifact === undefined ? {} : {calendarArtifact}),
      authenticate: header => header === 'Bearer sourcefree-test' ? userInfo().username : undefined});
    const listening = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    server = listening;
    await new Promise<void>((resolve, reject) => {listening.once('error', reject); listening.listen(0, '127.0.0.1', resolve);});
    const address = listening.address();
    assert(address && typeof address === 'object');
    const endpoint = `https://127.0.0.1:${address.port}/`;
    io.allowTransportOrigin(new URL(endpoint).origin);
    client = await connect({mode: 'remote', endpoint, token: 'sourcefree-test'});
  }
  const before = count(); assert.equal(before, cases.successes.length);
  for (const [index, fixture] of cases.successes.entries()) {
    const original = saved.completed[index]; assert.equal(original.name, fixture.name);
    const execution = await client.attach(original.ref), observedResults: Record<string, ObservedResult> = {};
    assert('results' in fixture && fixture.results);
    for (const [name, expected] of Object.entries(fixture.results)) {
      const result = execution.result(name);
      const rows = await result.all(), columns = (await result.describe()).columns;
      assert.deepEqual(rows, expected.rows); assert.deepEqual(columns, expected.columns);
      observedResults[name] = {rows, columns};
    }
    const lookup = await client.lookupSubmission(original.submissionRef);
    assert(lookup.kind === 'ready'); assert.deepEqual(lookup.submissionRef, original.submissionRef);
    assert.deepEqual(lookup.admission.ref, original.ref);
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
  try {if (server) {const listening = server; listening.closeAllConnections(); await new Promise(resolve => listening.close(resolve));}}
  catch (error) {primary ??= error;}
  try {await host?.close();} catch (error) {primary ??= error;}
  const providerObservation = io.snapshot(); io.close();
  await writeFile(`sourcefree-reread-${mode}.json`, JSON.stringify({mode, suite,
    phase: 'fresh-process-reread', complete: primary === undefined, completed, providerObservation}, null, 2) + '\n',
  {flag: 'wx'});
}
if (primary !== undefined) throw primary;
