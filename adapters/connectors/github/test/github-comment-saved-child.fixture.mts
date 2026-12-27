import assert from 'node:assert/strict';
import {once} from 'node:events';
import {DatabaseSync} from 'node:sqlite';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {AddressInfo} from 'node:net';
import type {ResultDescription, RunReference, SignedCheckpointAnswer} from '@actql/sdk';
import {resolveGithubClientPackage} from './github-comment-exchange.fixture.mjs';
import {program as modelProgram} from '../../../../scripts/fixtures/installed-infer-fixture.mjs';
import {stopAfterCommittedModelSettlement} from '../../../../scripts/fixtures/committed-model-settlement.fixture.mjs';
import {stopAfterCommittedEffectApproval, stopAfterCommittedEffectReceipt} from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';

const {connect}: typeof import('@actql/sdk') = await import(resolveGithubClientPackage('@actql/sdk'));
const {connect: connectLocal}: typeof import('@actql/node') = await import(resolveGithubClientPackage('@actql/node'));
const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
  await import(resolveGithubClientPackage('@actql/local-node/http-host'));

const observer = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {observeCombinedRunJournal, registerSqliteOpenRecorder} = await import(observer.href);
const sqliteRecorder = registerSqliteOpenRecorder();

type Client = Awaited<ReturnType<typeof connect>>;
type Execution = Awaited<ReturnType<Client['attach']>>;
type RunState = Awaited<ReturnType<Execution['status']>>;
type Rows = Awaited<ReturnType<ReturnType<Execution['result']>['all']>>;
type Observations = Awaited<ReturnType<Execution['observeOwners']>>;
export type ColdSavedInput = Readonly<{
  directory: string;
  key: string; cert: string; ref: RunReference; readResult: boolean;
  submissionRef?: ReturnType<Client['newSubmission']>;
  expectedResult?: ResultDescription;
  observeOwners?: boolean;
  stopAtApproval?: boolean;
  modelApproval?: SignedCheckpointAnswer;
  receiptLeaseMark?: string;
  expectedState?: RunState;
  adopted: Readonly<{principal: string; connection: string; realization: string; accountPath: string;
    transport: 'local' | 'https'}>;
}>;
export type ColdSavedReceipt = Readonly<{
  pid: number; runId: RunState['run_id']; status: RunState['status']; rows: Rows | undefined;
  resultAvailable: RunState['result_available'];
  nextAction: RunState['next_action'];
  observations?: Readonly<{first: Observations; next: Observations; changed: Observations}>;
  firstClose: true;
  journal?: Readonly<{combined: number; legacy: number}>;
}>;

export type ModelSettlementCommitFault = Readonly<{
  loseModelSettlementCommit: true;
  directory: string;
  cert: string;
  submissionRef: ReturnType<Client['newSubmission']>;
}>;
export type ModelSettlementCommitReceipt = Readonly<{
  pid: number; attemptCid: string; slot: number; runDefinitionCid: string; runId: string;
}>;

const [input] = await once(process, 'message') as [ColdSavedInput | ModelSettlementCommitFault];
if ('loseModelSettlementCommit' in input) {
  setDefaultCACertificates([...getCACertificates('default'), input.cert]);
  const failing = await connectLocal({mode: 'local', durability: 'durable', installation: {directory: input.directory}});
  const execute = DatabaseSync.prototype.exec;
  let commitment: ModelSettlementCommitReceipt | undefined;
  stopAfterCommittedModelSettlement({execute, slot: 0, stop(boundary, detail, runId) {
    assert.equal(boundary, 'infer_model_settlement_committed');
    assert.equal(commitment, undefined);
    commitment = {pid: process.pid, ...detail, runId};
    throw new Error('The provider settlement COMMIT reply was lost');
  }});
  try {
    await assert.rejects(failing.start(modelProgram, {submissionRef: input.submissionRef,
      signal: AbortSignal.timeout(45_000)}), {code: 'SubmissionUnknown'});
  } finally {
    DatabaseSync.prototype.exec = execute;
  }
  assert.ok(commitment);
  await assert.rejects(failing.close(), {code: 'ClientCleanupPending'});
  await new Promise<void>((resolve, reject) => process.send!(commitment,
    error => error ? reject(error) : resolve()));
  // This process owns the unacknowledged return. The next process opens the original Store.
  process.exit(0);
}
const {directory, key, cert, ref, readResult} = input;
const observeJournal = input.observeOwners ? observeCombinedRunJournal(directory) : undefined;
setDefaultCACertificates([...getCACertificates('default'), cert]);
const resolveSecret = async () => 'test-only-token';
const {principal, connection, realization, accountPath, transport} = input.adopted;
const authenticate = (header: string | undefined) => header === 'Bearer owner-token' ? principal : undefined;
async function openHost() {
  const account = await readFile(accountPath);
  return openInstalledRemoteHttpHost({directory, resolveSourceSecret: resolveSecret,
    authenticate, authorization: {principal, connection, realization,
      currentAccount: subject => subject === principal ? account : undefined}});
}
const host = transport === 'local' ? undefined : await openHost();
const server = host === undefined ? undefined : createServer({key, cert}, host.handler);
let client: Client | undefined;
let outcome: Omit<ColdSavedReceipt, 'firstClose' | 'journal'> | undefined;
let primary: unknown;
try {
  if (input.stopAtApproval || input.receiptLeaseMark !== undefined) {
    assert.ok(server);
    if (input.receiptLeaseMark !== undefined) {
      stopAfterCommittedEffectReceipt(directory, ref.runDefinitionCid, input.receiptLeaseMark);
    } else {
      stopAfterCommittedEffectApproval(directory, ref.runDefinitionCid);
    }
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    process.send!({endpoint: `https://127.0.0.1:${address.port}/`});
    await once(process, 'disconnect');
    throw new Error('The Host child did not stop at the selected Effect COMMIT');
  }
  if (server === undefined) {
    client = await connectLocal({mode: 'local', durability: 'durable',
      installation: {directory, resolveEffectSecret: resolveSecret}});
  } else {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'owner-token', durability: 'durable'});
  }
  if (input.submissionRef !== undefined) {
    const retained = await client.lookupSubmission(input.submissionRef);
    assert.equal(retained.kind, 'ready');
    assert.deepEqual(retained.submissionRef, input.submissionRef);
    assert.deepEqual(retained.admission.ref, ref);
  }
  const original = await client.attach(ref);
  assert.deepEqual(original.ref, ref);
  if (input.modelApproval !== undefined) {
    stopAfterCommittedEffectApproval(directory, ref.runDefinitionCid);
    await client.resolveCheckpoints([input.modelApproval]);
    assert.fail('The Host returned before stopping after the selected Model approval COMMIT');
  }
  const state = await original.status();
  if (input.expectedState !== undefined) {
    const expected = input.expectedState;
    if (readResult && expected.status === 'succeeded') {
      // Status samples Result availability again on the cold connection.
      // Compare every stored fact and require its new observation to be current.
      assert.ok(Date.parse(state.updated_at) >= Date.parse(expected.updated_at));
      const availability = Object.fromEntries(
        Object.entries(expected.result_availability ?? {}).map(([name, result]) => {
          assert.equal(result.observed_at, expected.updated_at);
          return [name, {...result, observed_at: state.updated_at}];
        }),
      );
      assert.deepEqual(state, {...expected, updated_at: state.updated_at, result_availability: availability});
    } else {
      assert.deepEqual(state, expected);
    }
    if (!readResult) {
      await assert.rejects(original.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    }
  }
  if (input.expectedResult !== undefined) {
    assert.deepEqual(await original.result('answer').describe(), input.expectedResult);
  }
  const rows = readResult ? await original.result('answer').all() : undefined;
  let observations: ColdSavedReceipt['observations'];
  if (input.observeOwners) {
    // The retained audit requires the public owner-history operation on this
    // adopted Host, including its original signed continuation cursor.
    const first = await original.observeOwners({maxEntries: 1});
    const cursors = first.owners.flatMap(view =>
      view.owner === 'effect' && view.kind === 'observed' && view.history.kind === 'page' && view.history.cursor
        ? [view.history.cursor] : []);
    assert.equal(cursors.length, 1, 'one Effect history cursor');
    const cursor = cursors[0]!;
    const next = await original.observeOwners({cursors, maxEntries: 2});
    const changed = await original.observeOwners({cursors: [{...cursor, value: cursor.value + 'x'}]});
    observations = {first, next, changed};
  }
  outcome = {pid: process.pid, runId: state.run_id, status: state.status,
    resultAvailable: state.result_available, nextAction: state.next_action, rows, observations};
} catch (error) {
  primary = error;
} finally {
  for (const close of [
    () => client?.close(),
    () => {
      server?.closeAllConnections();
      if (server?.listening) {
        return new Promise<void>((resolve, reject) => server.close(error =>
          error ? reject(error) : resolve()));
      }
    },
    () => host?.close(),
  ]) {
    try { await close(); } catch (error) { primary ??= error; }
  }
}
if (primary) throw primary;
const journal = observeJournal?.();
sqliteRecorder.deregister();
await new Promise<void>((resolve, reject) => process.send!({...outcome, firstClose: true, journal},
  error => error ? reject(error) : resolve()));
process.disconnect!();
