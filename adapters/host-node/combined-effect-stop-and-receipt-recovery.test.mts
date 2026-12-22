import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test from 'node:test';
import type {RunReference} from '../../packages/sdk/index.mjs';
import {observeLegacyModelDatabaseOpens} from '../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {localSqliteCombinedFormat, localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';

const cleanup = new URL('./client-dispatch-cleanup.mjs', import.meta.url).href;
let observeReceipt: ((receipt: object) => void) | undefined;
const receiver = import.meta.url + '?stop-receipt-probe';
const commonRuntime = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href;
const reconciliationReceiver = import.meta.url + '?recorded-effect-reconciliation-probe';
let reconciliationProbe: Readonly<{selected(): void; beforeReconcile(): Promise<void>}> | undefined;
// Observe the original receipt at the proof boundary; the real check and the
// real Journal write still run in the installed Host.
const hooks = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  if (resolved.url === cleanup && context.parentURL !== receiver) {
    return {...resolved, url: receiver, shortCircuit: true};
  }
  if (resolved.url === commonRuntime && context.parentURL !== reconciliationReceiver) {
    return {...resolved, url: reconciliationReceiver, shortCircuit: true};
  }
  return resolved;
}, load(url, context, next) {
  if (url === reconciliationReceiver) return {format: 'module', shortCircuit: true, source: `
    import {clientRunNodeEffectReconciliation as reconcile} from ${JSON.stringify(commonRuntime)};
    export * from ${JSON.stringify(commonRuntime)};
    export function clientRunNodeEffectReconciliation(owner, key, readOnly, installed, ports) {
      return reconcile(owner, key, readOnly, installed, {...ports, prepare() {
        const read = ports.prepare();
        return {...read, read_saved(select) {
          const selection = read.read_saved(select);
          probe.selected();
          return selection;
        }, reconcile(target) {
          const pending = probe.beforeReconcile();
          return pending === undefined ? read.reconcile(target) : pending.then(() => read.reconcile(target));
        }};
      }});
    }
    export const probe = {selected() {}, beforeReconcile() {}};
  `};
  if (url !== receiver) return next(url, context);
  return {format: 'module', shortCircuit: true, source: `
    import {matchesSettledDispatchExecution as original} from ${JSON.stringify(cleanup)};
    export * from ${JSON.stringify(cleanup)};
    export function matchesSettledDispatchExecution(receipt, execution) {
      const matches = original(receipt, execution);
      if (matches) exportsToTest.observe(receipt);
      return matches;
    }
    export const exportsToTest = {observe() {}};
  `};
}});
const {exportsToTest} = await import(receiver) as {exportsToTest: {observe(receipt: object): void}};
exportsToTest.observe = receipt => observeReceipt?.(receipt);
const {probe} = await import(reconciliationReceiver) as
  {probe: {selected(): void; beforeReconcile(): Promise<void> | undefined}};
probe.selected = () => reconciliationProbe?.selected();
probe.beforeReconcile = () => reconciliationProbe?.beforeReconcile();
const {approveHeldSet, readComputeEffectInstallation, waitFor} =
  await import('../connectors/salesforce/test/read-compute-effect.fixture.mjs');
const {effectProgram} = await import('../connectors/salesforce/test/installed-salesforce-provider.fixture.mjs');
test.after(() => hooks.deregister());

test('Effect publication keeps Store exceptions and issues no receipt while waiting', async () => {
  const {clientCompleteEffectRunPublication: complete} =
    await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const waiting = Object.freeze({status: 'waiting', dispatched: 0});
  const progress = Object.freeze({status: 'interrupted', dispatched: 0});
  const receipt = Object.freeze({receipt: 'original'});
  const issue = async () => receipt;
  assert.deepEqual(await complete(waiting,
    () => assert.fail('Issued a receipt before the Effect finished'),
    () => assert.fail('Published before the Effect finished')), {status: 'waiting', progress: waiting});
  for (const code of ['EffectfulRunNeedsReconciliation', 'EffectfulRunFailed', 'StoreFailure']) {
    const failure = Object.assign(new Error(code), {code});
    await assert.rejects(complete(progress, issue, async issued => {
      assert.equal(issued, receipt);
      throw failure;
    }), (cause: unknown) => cause === failure);
    await assert.rejects(complete(progress, async () => { throw failure; },
      () => assert.fail('Published after receipt issuance failed')),
    (cause: unknown) => cause === failure);
  }

  const otherFailure = new Error('Original publication failure');
  await assert.rejects(complete(progress, issue, () => { throw otherFailure; }),
    (cause: unknown) => cause === otherFailure);
});

type Setup = Awaited<ReturnType<typeof readComputeEffectInstallation>>;
const firstId = 'a00000000000001';
const secondId = 'a00000000000002';
const deadline = () => AbortSignal.timeout(10_000);
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const journalPath = (setup: Setup) => join(setup.root, 'state', stateDirectory, journalDatabaseFile);
function binding(values: unknown[], position: number): unknown {
  const first = values[0];
  return typeof first === 'object' && first !== null
    ? Reflect.get(first, `?${position}`) : values[position - 1];
}

function retainedEffectEvidence(setup: Setup) {
  const journal = new DatabaseSync(journalPath(setup), {readOnly: true});
  try {
    return journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_effect_ledger_entries', 'client_effect_custody',
        'client_effect_response_meta', 'client_effect_response_bytes', 'client_effect_row_receipt')
      ORDER BY namespace, record_key`).all();
  } finally {journal.close();}
}

function effectPublicationIndex(journal: DatabaseSync, ref: RunReference) {
  return journal.prepare(`SELECT revision, body FROM actql_records WHERE namespace = 'public_index'
    AND json_extract(CAST(body AS TEXT), '$[1][1]') = ?
    AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`)
    .all(ref.authorityScopeCid, ref.runDefinitionCid);
}

function publishedEffectEvidence(setup: Setup, ref: RunReference) {
  const journal = new DatabaseSync(journalPath(setup), {readOnly: true});
  try {
    const rows = effectPublicationIndex(journal, ref);
    assert.equal(rows.length, 1);
    const [, [, , , indexCid], receiptCid] = JSON.parse(Buffer.from(rows[0]!.body as Uint8Array).toString('utf8'));
    const contract = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?");
    const load = (cid: string) => {
      const row = contract.get(cid);
      assert.ok(row?.body instanceof Uint8Array, `missing published contract ${cid}`);
      return JSON.parse(Buffer.from(row.body).toString('utf8'));
    };
    const index = load(indexCid), receipt = load(receiptCid);
    assert.equal(index.run_definition_cid, ref.runDefinitionCid);
    assert.equal(index.run_receipt_cid, receiptCid);
    assert.match(receipt.effect_set_apply_receipt_cid, /^sha256:[0-9a-f]{64}$/u);
    const outcomes = journal.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_effect_row_receipt'
      AND json_extract(CAST(body AS TEXT), '$.effect_preview_cid') = ?`).all(receipt.effect_preview_cid)
      .map(row => JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')));
    assert.deepEqual(outcomes.map(outcome => outcome.typed_outcome.state), ['applied']);
    return {rows, receipt, outcomes};
  } finally {journal.close();}
}

async function prepareApprovedEffect(setup: Setup, nonce: string, ids = [firstId]): Promise<RunReference> {
  const program = JSON.stringify(effectProgram({save: {update: {
    target: 'connector://crm-main/Test_Record__c', mapping: setup.mappingRef,
    from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}},
  }}}, ids.map(id => ({id}))));
  const first = await setup.openHost();
  const client = await first.as('owner-token');
  const run = await client.startSource(program, {
    format: 'json', submissionRef: client.newSubmission({nonce}), signal: deadline(),
  });
  await waitFor(async () => (await run.status({signal: deadline()})).status === 'waiting_checkpoint');
  await approveHeldSet(first, run);
  assert.equal(setup.writes().length, 0);
  await first.close();
  return run.ref;
}

test('a failed Effect stop write retries the original receipt without sending the Effect again', async t => {
  const setup = await readComputeEffectInstallation(t);
  t.after(observeLegacyModelDatabaseOpens(journalPath(setup)));
  const ref = await prepareApprovedEffect(setup, 'effect-stop-receipt');
  const proofs: object[] = [];
  observeReceipt = receipt => proofs.push(receipt);
  t.after(() => { observeReceipt = undefined; });
  const failure = new Error('Effect stop observation write failed');
  const write = StatementSync.prototype.run;
  const rejected: object[] = [];
  let block = true;
  t.mock.method(StatementSync.prototype, 'run', function(this: StatementSync, ...args: unknown[]) {
    const namespace = binding(args, 1);
    if (block && this.sourceSQL === localSqliteFormat.replaceRecord &&
        namespace === 'client_submitted_intents' && proofs.length > 0) {
      rejected.push(proofs.at(-1)!);
      throw failure;
    }
    return Reflect.apply(write, this, args);
  });
  type CleanupHandle = {retry(): Promise<unknown>; status(): {pending: readonly string[]}};
  let cleanupHandle: CleanupHandle | undefined;
  let before: number;
  try {
    const host = await setup.openHost();
    await waitFor(() => rejected.length > 0);
    assert.equal(setup.writes().length, 1);
    before = setup.org.seen.length;
    await assert.rejects(host.close(), error => {
      const pending = error as {code?: string; cleanupHandle?: CleanupHandle;
        cleanupPending?: boolean; pendingRefs?: readonly RunReference[]};
      assert.equal(pending.code, 'ClientDispatchCleanupPending');
      assert.equal(pending.cleanupPending, true);
      assert.deepEqual(pending.pendingRefs, [ref]);
      assert.ok(pending.cleanupHandle);
      cleanupHandle = pending.cleanupHandle;
      return true;
    });
  } finally {block = false;}
  const prior = proofs.length;
  await cleanupHandle!.retry();
  assert.deepEqual(cleanupHandle!.status().pending, []);
  assert.ok(proofs.length > prior, 'retry returned the retained proof to the stop observer');
  const original = rejected[0];
  assert.ok(proofs.every(proof => proof === original), 'all attempts use the same physical stop receipt');
  assert.equal(setup.org.seen.length, before, 'cleanup does not reacquire or send provider work');
  const publication = publishedEffectEvidence(setup, ref);
  const reopened = await setup.openHost();
  const run = await (await reopened.as('owner-token')).attach(ref);
  assert.deepEqual(run.ref, ref);
  const done = await run.wait({signal: deadline()});
  assert.equal(done.status, 'succeeded');
  assert.equal(done.control?.physical_stop, 'confirmed');
  assert.deepEqual(await run.result('answer').all(), [{id: firstId}]);
  assert.deepEqual(publishedEffectEvidence(setup, ref), publication,
    'reopening returns the same committed index and Effect Set receipt');
  assert.equal(setup.writes().length, 1);
  await reopened.close();
});

test('failed and concurrent Effect reconciliation retain the original uncertainty without another send', async t => {
  const setup = await readComputeEffectInstallation(t, {org: {loseReplyAfterApply: [2]}});
  t.after(observeLegacyModelDatabaseOpens(journalPath(setup)));
  const ref = await prepareApprovedEffect(setup, 'effect-receipt-read-retry', [firstId, secondId]);
  const firstHost = await setup.openHost();
  const run = await (await firstHost.as('owner-token')).attach(ref);
  const uncertain = await run.wait({signal: deadline()});
  assert.equal(uncertain.status, 'needs_reconciliation');
  assert.deepEqual(setup.org.records()!.slice(0, 2).map(record => record.Name), [firstId, secondId],
    'the provider applied the second request before losing its reply');
  assert.equal(setup.writes().length, 2);
  await firstHost.close();
  const custody = await setup.heldObjects();
  assert.ok(custody['effect-input'].length > 0);
  const evidence = retainedEffectEvidence(setup);
  assert.ok(evidence.some(record => record.namespace === 'client_effect_row_receipt'),
    'the earlier applied row still has its receipt');
  const reads: string[] = [];
  const read = StatementSync.prototype.get;
  let failNext = false;
  t.mock.method(StatementSync.prototype, 'get', function(this: StatementSync, ...args: unknown[]) {
    // A reply lost on the wire has no saved body. The evidence reader must
    // first look up that dispatch's response metadata before it can know this.
    if (failNext && this.sourceSQL === localSqliteFormat.observeRecord &&
        binding(args, 1) === 'client_effect_response_meta') {
      failNext = false;
      const key = binding(args, 2);
      assert.ok(typeof key === 'string');
      reads.push(key);
      throw new Error('Effect response evidence read failed');
    }
    return Reflect.apply(read, this, args);
  });
  const reopened = await setup.openHost();
  const attached = await (await reopened.as('owner-token')).attach(ref);
  assert.deepEqual(attached.ref, ref);
  const original = await attached.status({signal: deadline()});
  assert.equal(original.status, uncertain.status);
  assert.equal(original.result_available, false);
  const assertRetained = async () => {
    assert.deepEqual(await setup.heldObjects(), custody);
    assert.deepEqual(retainedEffectEvidence(setup), evidence);
    const journal = new DatabaseSync(journalPath(setup), {readOnly: true});
    try {assert.deepEqual(effectPublicationIndex(journal, ref), []);}
    finally {journal.close();}
    assert.equal(setup.writes().length, 2);
  };
  for (let attempt = 1; attempt <= 2; attempt++) {
    failNext = true;
    await assert.rejects(attached.reconcile({signal: deadline()}), {code: 'ClientHostFailure'});
    assert.equal(reads.length, attempt, 'the physical evidence read reached the injected fault');
    assert.deepEqual(await attached.status({signal: deadline()}), original);
    await assertRetained();
  }
  assert.deepEqual(reads, [reads[0], reads[0]], 'both retries read the original evidence');
  assert.ok(!evidence.some(record => record.namespace === 'client_effect_response_meta' && record.record_key === reads[0]),
    'the failed lookup names the dispatch whose provider reply was lost');
  let releaseReconciliation!: () => void;
  const holdReconciliation = new Promise<void>(resolve => {releaseReconciliation = resolve;});
  let reachedReconciliation!: () => void, reachedSecondSelection!: () => void;
  const firstReconciliation = new Promise<void>(resolve => {reachedReconciliation = resolve;});
  const secondSelection = new Promise<void>(resolve => {reachedSecondSelection = resolve;});
  let selections = 0, reconciliationsStarted = 0;
  const bound = deadline();
  const timedOut = new Promise<never>((_, reject) => {
    bound.addEventListener('abort', () => reject(bound.reason), {once: true});
  });
  reconciliationProbe = {
    selected() {if (++selections === 2) reachedSecondSelection();},
    async beforeReconcile() {reconciliationsStarted++;reachedReconciliation();await holdReconciliation;},
  };
  const first = attached.reconcile({signal: deadline()});
  void first.catch(() => {});
  let second: typeof first | undefined;
  try {
    await Promise.race([firstReconciliation, timedOut]);
    second = attached.reconcile({signal: deadline()});
    void second.catch(() => {});
    await Promise.race([secondSelection, timedOut]);
    assert.equal(reconciliationsStarted, 1);
  } finally {
    releaseReconciliation();
    reconciliationProbe = undefined;
  }
  assert.deepEqual(await Promise.all([first, second]), [original, original]);
  assert.equal(selections, 2);
  assert.equal(reconciliationsStarted, 1);
  await reopened.close();
  const final = await setup.openHost();
  const retained = await (await final.as('owner-token')).attach(ref);
  assert.deepEqual(retained.ref, ref);
  assert.deepEqual(await retained.status({signal: deadline()}), original);
  await assertRetained();
  await final.close();
});
