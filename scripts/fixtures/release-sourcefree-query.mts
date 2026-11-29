import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {resolve} from 'node:path';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import type {Client, OpenOptions} from '@actql/node';
import type {ConnectionOptions} from '@actql/sdk';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {selectInstalledSourcefreeQuerySuite} from '../release-sourcefree-query-cases.mjs';
import {exercisePublicQueryInput} from './public-query-input.mjs';
import {guardReleaseSourcefreeIo} from './release-sourcefree-io.mjs';
import {sourcefreeFixtureAuthorization} from './release-sourcefree-authorization.mjs';

const mode = process.argv[2];
assert.ok(mode === 'local' || mode === 'https', 'Select one installed transport');
const suite = process.argv[3] ?? 'in-unnest';
const directory = resolve(`sourcefree-${mode}`);
const authorization = await sourcefreeFixtureAuthorization(mode, suite);
type Capture = Parameters<typeof exercisePublicQueryInput>[2];
type Captured = Omit<Parameters<NonNullable<Capture['completedCase']>>[0], 'execution' | 'expected' | 'columns'>;
type Refused = Parameters<NonNullable<Capture['completedRefusal']>>[0];
type CheckReport = Extract<Awaited<ReturnType<Client['check']>>, {outcome: 'completed'}>['report'];
type SessionOptions = {transport: 'local'; value: OpenOptions} | {transport: 'https'; value: ConnectionOptions};
const cases = selectInstalledSourcefreeQuerySuite(suite);
const calendarArtifact = 'calendarArtifact' in cases ? cases.calendarArtifact : undefined;
const completed: Captured[] = [], completedRefusals: Refused[] = [];
const checkObservations: Pick<CheckReport, 'verdict' | 'reasons'>[] = [];
let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
let server: Server | undefined;
let primary: unknown;
const io = guardReleaseSourcefreeIo();
try {
  // No Source/Effect/Model installation or external Provider is added. These
  // public factories and their bundled Owners are the execution implementation.
  const {open} = await import('@actql/node');
  const {connect} = await import('@actql/sdk');
  const connectClient = (options: SessionOptions) =>
    options.transport === 'local' ? open(options.value) : connect(options.value);
  let options: SessionOptions;
  if (mode === 'local') {
    options = {transport: 'local', value: {stateDir: directory, durability: 'durable', installation: {
      authorization, resolveSourceSecret: io.resolveSourceSecret,
      ...(calendarArtifact === undefined ? {} : {calendarArtifact})}}};
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    host = await openInstalledRemoteHttpHost({directory, authorization,
      ...(calendarArtifact === undefined ? {} : {calendarArtifact}),
      resolveSourceSecret() {return io.resolveSourceSecret();},
      authenticate: header => header === 'Bearer sourcefree-test' ? userInfo().username : undefined});
    const listening = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    server = listening;
    await new Promise<void>((resolve, reject) => {listening.once('error', reject); listening.listen(0, '127.0.0.1', resolve);});
    const address = listening.address();
    assert(address && typeof address === 'object');
    const endpoint = `https://127.0.0.1:${address.port}/`;
    io.allowTransportOrigin(new URL(endpoint).origin);
    options = {transport: 'https', value: {mode: 'remote', endpoint, token: 'sourcefree-test'}};
  }
  const observe = () => {
    io.assertQuiet();
    const journal = new DatabaseSync(resolve(directory, 'requests/client-requests.sqlite3'), {readOnly: true});
    try {
      // Same durable admission fact as the existing public query harness.
      // Row/session zero is scoped to no installed Source readers and quiet
      // process/fetch/secret guards, not arbitrary filesystem I/O or Providers.
      const acceptedRuns = journal.prepare('SELECT COUNT(*) AS count FROM client_requests').get()?.count;
      assert(typeof acceptedRuns === 'number');
      return {acceptedRuns,
        sourceIo: io.attemptedProviderIo(), sourceReads: 0, sourceReadSessions: 0};
    } finally {journal.close();}
  };
  if (suite === 'aql-format') {
    const checking = await connectClient(options);
    try {
      const {getCheckInput, resolveCheckLocation} = await import('@actql/sdk');
      const verified = await checking.check('SELECT @p AS id', {kind: 'text', scope: 'bound_input',
        format: 'aql', parameterDeclarations: {p: {type: 'number', nullable: false}}, parameters: {p: 1}});
      assert.equal(verified.outcome, 'completed');
      assert.equal(verified.report.verdict, 'verified');
      assert.deepEqual(verified.report.reasons, []);
      const checkedSource = getCheckInput(verified, 'source');
      assert(checkedSource && 'text' in checkedSource);
      assert.equal(checkedSource.text, 'SELECT @p AS id');
      const invalid = await checking.check('SELECT ', {kind: 'text', scope: 'bound_input', format: 'aql'});
      assert.equal(invalid.outcome, 'completed');
      assert.equal(invalid.report.verdict, 'invalid');
      const reason = invalid.report.reasons.find(value => value.code === 'query_syntax_invalid');
      assert.ok(reason?.location);
      const refusedSource = getCheckInput(invalid, 'source');
      assert(refusedSource && 'text' in refusedSource);
      assert.equal(resolveCheckLocation(invalid, reason.location)?.input, refusedSource);
      assert.equal(refusedSource.text, 'SELECT ');
      checkObservations.push({verdict: verified.report.verdict, reasons: verified.report.reasons},
        {verdict: invalid.report.verdict, reasons: invalid.report.reasons});
      assert.equal(observe().acceptedRuns, 0, 'Checking cannot accept a Run');
    } finally {await checking.close();}
  }
  await exercisePublicQueryInput(connectClient, options, {
    requestPrefix: suite === 'in-unnest' ? `release-${mode}` : `release-${suite}-${mode}`,
    observe, ...cases,
    completedCase({name, ref, submissionRef, observedResults, beforeSubmit, beforeRead, afterReplay}) {
      completed.push({name, ref, submissionRef, observedResults, beforeSubmit, beforeRead, afterReplay});
    },
    completedRefusal({name, submissionRef, outcome, beforeSubmit, afterRefusal}) {
      completedRefusals.push({name, submissionRef, outcome, beforeSubmit, afterRefusal});
    },
  });
  assert.deepEqual(completed.map(value => value.name), cases.successes.map(value => value.name));
  assert.deepEqual(completedRefusals.map(value => value.name), cases.refusals.map(value => value.name));
  assert.equal(observe().acceptedRuns, cases.successes.length);
  io.assertQuiet();
} catch (error) {
  primary = error;
} finally {
  try {if (server) {const listening = server; await new Promise(resolve => listening.close(resolve));}}
  catch (error) {primary ??= error;}
  try {await host?.close();}
  catch (error) {primary ??= error;}
  const providerObservation = io.snapshot();
  io.close();
  // Keep actual completed cases and refusals even when later cases never run.
  await writeFile(`sourcefree-${mode}.json`, JSON.stringify({mode, suite,
    complete: primary === undefined,
    actualNormal: completed.length, actualRefusal: completedRefusals.length,
    expectedSuccessNames: cases.successes.map(value => value.name),
    expectedRefusalNames: cases.refusals.map(value => value.name),
    successNames: completed.map(value => value.name), refusalNames: completedRefusals.map(value => value.name),
    completed, completedRefusals, checkObservations, providerObservation,
    observationScope: 'Empty Source inventory; process/fetch/secret guards and read-only durable Run admission. Store filesystem I/O is not Source I/O.'}, null, 2) + '\n', {flag: 'wx'});
}
if (primary !== undefined) throw primary;
