// One step of the public Read→Compute→Effect acceptance, in its own process.
// Local and trusted HTTPS use the same installed owner; consecutive steps
// begin after the original child exits. Arguments: step, then installation path.
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {appendFileSync, readFileSync, realpathSync, writeFileSync, writeSync} from 'node:fs';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {EmbeddedInput} from './read-compute-effect.fixture.mjs';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {mock} from 'node:test';
import {failFirstCombinedJournalClose} from '../../../site-node/combined-journal-close.fixture.mjs';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import * as sdk from '../../../../packages/sdk/index.mjs';
import {installEffectComputationProbe} from '../../../../scripts/fixtures/effect-computation-probe.mjs';
import {effectBoundaryFailureData, effectCheckpointTerminalData} from
  '../../../../scripts/fixtures/packed-infer-preparation-diagnostic.mjs';

type HostModule = typeof import('../../../host-node/embedded-local.mjs');
type Host = Awaited<ReturnType<HostModule['openInstalledRemoteHttpHost']>>;
type HostClose = Awaited<ReturnType<Host['close']>>;
type ErrorCode = Error & {code?: string; errcode?: number};
type CleanupHandle = {status(): {pending: readonly string[]}; retry(): Promise<HostClose>};
type CloseError = Error & {
  cleanupPending?: boolean;
  cleanupErrors?: readonly {error: unknown}[];
  cleanupHandle: CleanupHandle;
};
type Client = Awaited<ReturnType<typeof sdk.connect>>;
type ObservedOwners = Awaited<ReturnType<Awaited<ReturnType<Client['attach']>>['observeOwners']>>;
type WithHistory = Extract<ObservedOwners['owners'][number], {history?: unknown}>;
type CursorHistory = Extract<NonNullable<WithHistory['history']>, {cursor?: unknown}>;
type CursorView = {history?: CursorHistory};

const [step, installationPath] = process.argv.slice(2);
const installation: EmbeddedInput = JSON.parse(readFileSync(installationPath, 'utf8'));
const stopsAtCaptureCommit = step === 'before-capture-commit' || step === 'after-capture-commit';
if (stopsAtCaptureCommit || step === 'recover-interrupted-capture') {
  await installEffectComputationProbe(new URL('../../../host-node/entry.mjs', import.meta.url).href,
    () => appendFileSync(`${installationPath}.capture-compute.jsonl`, JSON.stringify(step) + '\n'));
}
if (stopsAtCaptureCommit) {
  const publicationUrl = new URL('../../../host-common/completed-run-publication.mjs', import.meta.url).href;
  const publication = await import(publicationUrl) as typeof import('../../../host-common/completed-run-publication.mjs');
  mock.module(publicationUrl, {namedExports: {...publication,
    prepareEffectCaptureRecordHolding(...args: Parameters<typeof publication.prepareEffectCaptureRecordHolding>) {
      const [store, ...originals] = args;
      return publication.prepareEffectCaptureRecordHolding({...store,
        async commitPhysicalHolding(...holding: Parameters<typeof store.commitPhysicalHolding>) {
          assert.equal(holding[0].namespace, 'publication-private');
          const stop = () => {
            writeSync(2, `Stopped at ${step}\n`);
            process.exit(77);
          };
          if (step === 'before-capture-commit') stop();
          await store.commitPhysicalHolding(...holding);
          stop();
        }}, ...originals);
    },
  }});
}
const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await import('../../../host-node/embedded-local.mjs');
// The Journal can cache its statements when opening. Arm the fault only
// after attach, for one acquisition of the Effect owner's saved entries.
let inventoryArmed = false, injected = false;
if (step === 'partial-owners') {
  const get = StatementSync.prototype.get;
  mock.method(StatementSync.prototype, 'get', function (this: StatementSync, ...args: unknown[]) {
    const params = args[0];
    const bindings = params && typeof params === 'object' ? Object.values(params) : args;
    if (inventoryArmed && !injected && bindings.includes('client_effect_ledger_entries')) {
      injected = true;
      throw new Error('PRIVATE_INVENTORY_FAILURE');
    }
    return Reflect.apply(get, this, args);
  });
}
const lostFencedCloseReply = step === 'answer-fenced-lost-close';
const fenceApproval = step === 'answer-fenced' || lostFencedCloseReply;
const approvalFault = fenceApproval ? faultOriginalApproval() : undefined;
const journalCloseFault = process.env.ACTQL_EMBEDDED_FAIL_COMBINED_CLOSE === '1'
  ? failFirstCombinedJournalClose(installation.directory, mock) : undefined;
const secret = async () => 'test-only-secret';
const diagnostics: {name: string; code?: string}[] = [];
let firstEffectFailure: ReturnType<typeof effectBoundaryFailureData>;
const installed = {
  directory: installation.directory,
  sourceProfilePath: installation.sourceProfilePath,
  resolveSourceSecret: secret,
  effectProfilePath: installation.effectProfilePath,
  resolveEffectSecret: secret,
  authorization: {...installation.authorization,
    observe: (name: string, detail: {code?: string} | undefined) => {
      const failure = effectBoundaryFailureData(name, detail);
      if (failure !== undefined && firstEffectFailure === undefined) {
        firstEffectFailure = failure;
        console.error(JSON.stringify(failure));
      }
      const event = {pid: process.pid, name, code: detail?.code};
      diagnostics.push({name, code: detail?.code});
      // Test observations are separate from the Owner's durable receipts.
      appendFileSync(`${installationPath}.owner-observations.jsonl`,
        JSON.stringify(event) + '\n', {mode: 0o600});
    }},
};
let client: Client, host: Host | undefined, server: ReturnType<typeof createServer> | undefined;
let httpsRequests = 0;
if (installation.transport === 'https') {
  const cert = readFileSync(installation.hostTls.certificatePath);
  setDefaultCACertificates([...getCACertificates('default'), cert.toString('utf8')]);
  host = await openInstalledRemoteHttpHost({...installed,
    authenticate: header => header === 'Bearer owner-token' ? userInfo().username : undefined});
  server = createServer({key: readFileSync(installation.hostTls.keyPath), cert}, (request, response) => {
    httpsRequests++;
    host!.handler(request, response);
  });
  await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
  client = await sdk.connect({mode: 'remote', durability: 'durable', token: 'owner-token',
    endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`});
} else {
  client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
    durability: 'durable', installation: installed});
}
async function waitFor<T>(check: () => T | PromiseLike<T>) {
  for (let attempt = 0; attempt < 400; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 25));
  }
  throw new Error('EmbeddedStepTimeout');
}
const refPath = `${installationPath}.ref.json`;
const submissionPath = `${installationPath}.submission-ref.json`;

function faultOriginalApproval() {
  const path = realpathSync(join(installation.directory, 'state', 'client.sqlite3'));
  const prototype = DatabaseSync.prototype;
  const {exec, prepare, close} = prototype;
  const lostReply = new Error('OriginalFencedJournalCloseReplyLost');
  const rollbackFailure = new Error('OriginalApprovalRollbackRefused');
  const selectRun = "SELECT record_key, revision FROM actql_records WHERE namespace = 'client_runs'";
  let run: {key: string; revision: number} | undefined;
  let writer: DatabaseSync | undefined, primary: ErrorCode | undefined;
  let rollbacks = 0, begins = 0, closes = 0;
  prototype.exec = function (sql) {
    if (this === writer && sql === 'BEGIN IMMEDIATE') begins++;
    if (this === writer && sql === 'ROLLBACK') {
      rollbacks++;
      assert.equal(this.isTransaction, true);
      throw rollbackFailure;
    }
    if (run === undefined || writer !== undefined || sql !== 'COMMIT' || this.location() !== path) {
      return exec.call(this, sql);
    }
    const current = prepare.call(this, selectRun + ' AND record_key = ?').get(run.key);
    if (current?.revision === run.revision) return exec.call(this, sql);
    assert.equal(current?.revision, run.revision + 1);
    assert.equal(this.isTransaction, true);
    writer = this;
    exec.call(this, `CREATE TEMP TABLE approval_parent(id INTEGER PRIMARY KEY);
      CREATE TEMP TABLE approval_child(id INTEGER REFERENCES approval_parent(id)
        DEFERRABLE INITIALLY DEFERRED);
      INSERT INTO approval_child VALUES(99);`);
    try { return exec.call(this, sql); }
    catch (error) { primary = error as ErrorCode; throw error; }
  };
  prototype.close = function () {
    if (this !== writer) return close.call(this);
    closes++;
    const result = close.call(this);
    assert.equal(this.isOpen, false);
    if (lostFencedCloseReply && closes === 1) throw lostReply;
    return result;
  };
  return {
    arm() {
      const original = new DatabaseSync(path, {readOnly: true});
      try {
        const rows = original.prepare(selectRun).all();
        assert.equal(rows.length, 1);
        const {record_key: key, revision} = rows[0];
        assert.equal(typeof key, 'string');
        assert.equal(typeof revision, 'number');
        run = {key: key as string, revision: revision as number};
      } finally { original.close(); }
    },
    async closeHost() {
      try {
        assert.equal(primary?.code, 'ERR_SQLITE_ERROR');
        assert.equal(primary.errcode, 787);
        assert.ok(writer);
        assert.equal(writer.isTransaction, true);
        let result;
        if (lostFencedCloseReply) {
          let cleanup!: CleanupHandle;
          await assert.rejects(host!.close(), error => {
            const failure = error as CloseError;
            assert.equal(failure.cleanupPending, true);
            assert.ok(failure.cleanupErrors?.some(item => item.error === lostReply));
            cleanup = failure.cleanupHandle;
            assert.ok(cleanup.status().pending.length > 0);
            assert.equal(writer!.isOpen, false);
            return true;
          });
          result = await cleanup.retry();
          assert.deepEqual(cleanup.status().pending, []);
        } else {
          result = await host!.close();
        }
        assert.equal(result.storeCleanupPending, false);
        await host!.close();
        assert.equal(writer.isOpen, false);
        assert.deepEqual({rollbacks, begins, closes}, {rollbacks: 1, begins: 0, closes: 1});
        return {sqlite: primary.errcode, physicalCloses: closes, lostCloseReply: lostFencedCloseReply};
      } finally {
        Object.assign(prototype, {exec, close});
      }
    },
  };
}

let closeFencedApproval: typeof approvalFault;

try {
  if (step === 'submit' || stopsAtCaptureCommit) {
    const submissionRef = client.newSubmission({nonce: installation.requestId});
    writeFileSync(submissionPath, JSON.stringify(submissionRef) + '\n',
      {flag: 'wx', mode: 0o600});
    let execution;
    try {
      execution = await client.startSource(installation.program, {format: 'json',
        submissionRef});
    } catch (error) {
      if ((error as ErrorCode | undefined)?.code === 'ClientProgramUnsupported') {
        console.log(JSON.stringify({notConnected: true}));
        process.exit(0);
      }
      throw error;
    }
    if (stopsAtCaptureCommit) {
      await execution.wait({signal: AbortSignal.timeout(15_000)});
      assert.fail(`Did not stop at ${step}`);
    }
    await waitFor(async () => {
      const state = await execution.status();
      const terminal = effectCheckpointTerminalData(state);
      if (terminal !== undefined) {
        const report = {...terminal, firstEffectFailure};
        const failure = new Error('EmbeddedCheckpointTerminal: ' + JSON.stringify(report));
        try {console.error('embedded Effect capture terminal ' + JSON.stringify(report));} catch {}
        throw failure;
      }
      return state.status === 'waiting_checkpoint';
    });
    writeFileSync(refPath, JSON.stringify(execution.ref), {flag: 'wx', mode: 0o600});
    console.log(JSON.stringify({held: true}));
  } else if (step === 'recover-interrupted-capture') {
    const submissionRef = JSON.parse(readFileSync(submissionPath, 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    const {ref} = lookup.admission;
    const run = await client.attach(ref);
    const state = await waitFor(async () => {
      const current = await run.status();
      return current.status === 'needs_reconciliation' ? current : undefined;
    });
    assert.deepEqual(state.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
    assert.deepEqual((await client.checkpoints()).items, []);
    const duplicate = await client.startSource(installation.program, {format: 'json', submissionRef});
    assert.deepEqual(duplicate.ref, ref);
    assert.equal((await duplicate.status()).status, 'needs_reconciliation');
    console.log(JSON.stringify({ref, status: state.status}));
  } else if (step === 'answer' || fenceApproval) {
    const ref = JSON.parse(readFileSync(refPath, 'utf8'));
    const [checkpoint] = (await client.checkpoints()).items;
    assert.equal(checkpoint.kind, 'effect_set');
    const key = createPrivateKey(installation.reviewerPrivateKey);
    const resolveApproval = () => client.resolveCheckpoints([
      {checkpoint, decision: 'approved'}], {signer: {keyId: 'reviewer-key',
      reviewerId: 'reviewer', authorityScopeCid: ref.authorityScopeCid,
      sign: bytes => sign(null, bytes, key)}});
    if (approvalFault !== undefined) {
      approvalFault.arm();
      closeFencedApproval = approvalFault;
      await assert.rejects(resolveApproval, {code: 'ResolutionUnknown'});
      await assert.rejects(client.checkpoints(), {code: 'ClientHostFailure'});
      await assert.rejects(resolveApproval, {code: 'ResolutionUnknown'});
    } else {
      const answer = await resolveApproval();
      console.log(JSON.stringify({answered: answer.results.map(item => item.status)}));
    }
  } else if (step === 'observe-waiting') {
    const ref = JSON.parse(readFileSync(refPath, 'utf8'));
    const submissionRef = JSON.parse(readFileSync(submissionPath, 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.deepEqual(lookup.admission.ref, ref);
    const state = await (await client.attach(ref)).status();
    const ids = (await client.checkpoints()).items.map(item => item.checkpointCid);
    console.log(JSON.stringify({ref, ids, status: state.status}));
  } else if (step === 'resume') {
    const ref = JSON.parse(readFileSync(refPath, 'utf8'));
    const submissionRef = JSON.parse(readFileSync(submissionPath, 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.deepEqual(lookup.admission.ref, ref);
    const execution = await client.attach(ref);
    const state = await waitFor(async () => {
      const current = await execution.status();
      return ['succeeded', 'failed', 'needs_reconciliation', 'cancelled']
        .includes(current.status) ? current : undefined;
    });
    const rows = state.status === 'succeeded'
      ? await execution.result(installation.resultName ?? 'updates').all()
      : undefined;
    // Wait for the Run's physical work and cleanup to be confirmed stopped.
    await waitFor(async () => (await execution.status()).control
      ?.physical_stop === 'confirmed');
    if (journalCloseFault !== undefined) {
      journalCloseFault.arm();
      await assert.rejects(client.close(), {code: 'ClientCleanupPending'});
      journalCloseFault.assertPending();
      await client.close();
      journalCloseFault.assertClosed();
      mock.restoreAll();
    }
    console.log(JSON.stringify({status: state.status, rows,
      ...(journalCloseFault === undefined ? {} : {retriedSameJournalClose: true})}));
  } else if (['observe-owners','replay-owners','cursor-cases','partial-owners'].includes(step)) {
    const ref=JSON.parse(readFileSync(refPath,'utf8'));
    const submissionRef=JSON.parse(readFileSync(submissionPath,'utf8'));
    const lookup=await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind,'ready');assert.deepEqual(lookup.admission.ref,ref);
    const execution=await client.attach(lookup.admission.ref);
    const savedPath=refPath+'.owner-cursors.json';
    const cursors=step==='observe-owners' || step==='partial-owners' ? [] : JSON.parse(readFileSync(savedPath,'utf8'));
    const options={cursors,maxEntries:1,maxWireBytes:65536};
    if(step==='cursor-cases'){
      const [cursor]=cursors;
      const claim=JSON.parse(Buffer.from(cursor.value.split('.')[0],'base64url').toString('utf8'));
      const signed=(modified: unknown)=>{
        const bytes=Buffer.from(JSON.stringify(modified),'utf8');
        return {owner:cursor.owner,value:`${bytes.toString('base64url')}.${sign(null,bytes,
          createPrivateKey(installation.authorization.hostKey.privateKey)).toString('base64url')}`};
      };
      const expired=await execution.observeOwners({...options,cursors:[signed({...claim,expiresAt:1})]});
      const foreign=await execution.observeOwners({...options,cursors:[signed({...claim,
        ref:{...ref,runDefinitionCid:`sha256:${'0'.repeat(64)}`}})]});
      const changed=await execution.observeOwners({...options,cursors:[{...cursor,value:cursor.value+'x'}]});
      const unbound=await execution.observeOwners({...options,cursors:[{...cursor,
        owner:{...cursor.owner,streamCid:`sha256:${'0'.repeat(64)}`}}]});
      console.log(JSON.stringify({pid:process.pid,ref,expired,foreign,changed,unbound,
        explanations:[expired,foreign,changed,unbound].map(value=>sdk.explainOwnerObservations(value)),
        state:await execution.status()}));
    }else{
    inventoryArmed = step === 'partial-owners';
    let views;
    try { views = await execution.observeOwners(options); }
    finally { if (step === 'partial-owners') mock.restoreAll(); }
    if (step === 'partial-owners') assert.equal(injected, true);
    if(step==='observe-owners')writeFileSync(savedPath,JSON.stringify(views.owners
      .filter(view=>(view as CursorView).history?.cursor!==undefined).map(view=>(view as CursorView).history!.cursor)),{mode:0o600,flag:'wx'});
    console.log(JSON.stringify({pid:process.pid,transport:server?'https':'local',httpsRequests,ref,views,
      explanation:sdk.explainOwnerObservations(views),
      copiedExplanation:sdk.explainOwnerObservations(structuredClone(views)),
      formats:(['text','html','json'] as const).map(format=>sdk.formatOwnerObservations(views,{format})),
      state:await execution.status()}));
    }
  } else if (step === 'observe-effect') {
    const ref = JSON.parse(readFileSync(refPath, 'utf8'));
    const submissionRef = JSON.parse(readFileSync(submissionPath, 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.deepEqual(lookup.admission.ref, ref);
    const execution = await client.attach(lookup.admission.ref);
    const state = await waitFor(async () => {
      const current = await execution.status();
      return current.status === 'needs_reconciliation' && current.control?.physical_stop === 'confirmed'
        ? current : undefined;
    });
    let reconciled, reconcileError;
    try { reconciled = await execution.reconcile(); }
    catch (error) { reconcileError = (error as ErrorCode).code; }
    console.log(JSON.stringify({pid: process.pid, transport: server ? 'https' : 'local', httpsRequests,
      ref, state, reconcileError, reconciled, diagnostics,
      reconciledExplanation: sdk.explainEffectUncertainty?.(reconciled),
      explanation: sdk.explainEffectUncertainty?.(state),
      japaneseExplanation: sdk.explainEffectUncertainty?.(state, {locale: 'ja'}),
      copiedExplanation: sdk.explainEffectUncertainty?.({...state}),
      formats: (['text', 'html', 'json'] as const).map(format => sdk.formatEffectUncertainty(state, {format}))}));
  } else {
    throw new Error('InvalidEmbeddedStep');
  }
} finally {
  await client.close();
  if (server) {
    server.closeAllConnections();
    await new Promise(resolve => server!.close(resolve));
  }
  if (closeFencedApproval === undefined) await host?.close();
  else console.log(JSON.stringify(await closeFencedApproval.closeHost()));
}
// The Host and execution owner live in this child; the parent waits for its exit.
process.exit(0);
