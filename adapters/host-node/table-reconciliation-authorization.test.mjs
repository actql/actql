import assert from 'node:assert/strict';
import {generateKeyPairSync, sign} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, mkdtemp, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {after} from 'node:test';
import {setTimeout} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect} from '../../packages/sdk/index.mjs';
import {assertNoLegacyModelDatabases} from '../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {tableCatalogFixture} from './fixtures/table-catalog-public.fixture.mjs';
import {expectedLogicalTableReceipt} from './fixtures/table-logical-receipt.mjs';

// Inject a denial at the installed Table's existing authorization port.
// Every permission still comes from the real gate; this probe can only refuse.
// The recovery probe uses materials admitted by the real Journal.
const tableModule = new URL('./installed-table-effect.mjs', import.meta.url).href;
const recoveryModule = new URL('./table-capture-recovery.mjs', import.meta.url).href;
const receiver = import.meta.url + '?table-evidence-authorization';
const recoveryProbe = import.meta.url + '?table-recovery-probe';
const hooks = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  if (resolved.url === tableModule && context.parentURL !== receiver) {
    return {...resolved, url: receiver, shortCircuit: true};
  }
  if (resolved.url === recoveryModule && context.parentURL !== recoveryProbe) {
    return {...resolved, url: recoveryProbe, shortCircuit: true};
  }
  return resolved;
}, load(url, context, next) {
  if (url === recoveryProbe) {
    return {format: 'module', shortCircuit: true, source: `
      import * as original from ${JSON.stringify(recoveryModule)};
      export * from ${JSON.stringify(recoveryModule)};
      export const recovery = {prepare: undefined};
      export function prepareRecoveredTableInput(options) {
        return recovery.prepare === undefined
          ? original.prepareRecoveredTableInput(options) : recovery.prepare(options, original);
      }
    `};
  }
  if (url !== receiver) return next(url, context);
  return {format: 'module', shortCircuit: true, source: `
    import {createInstalledTableEffect as original} from ${JSON.stringify(tableModule)};
    export * from ${JSON.stringify(tableModule)};
    export const evidence = {refuse: undefined};
    export function createInstalledTableEffect(options) {
      const gate = options.authorization;
      return original({...options, authorization: Object.freeze({...gate,
        authorize(boundary, tuple, details) {
          if (boundary === 'acquisition' && tuple.operation === 'read' &&
              evidence.refuse?.(tuple, details.subjectCid)) return undefined;
          return gate.authorize(boundary, tuple, details);
        },
      })});
    }
  `};
}});
const {evidence: evidenceFault} = await import(receiver);
const {recovery: tableRecovery} = await import(recoveryProbe);
const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
hooks.deregister();

const prefix = fileURLToPath(new URL('../../_build/table-reconciliation-', import.meta.url));
await mkdir(fileURLToPath(new URL('../../_build/', import.meta.url)), {recursive: true});
const scratch = await mkdtemp(prefix);
const {ca, cert, key} = await fixtureCertificates(scratch);
const trust = getCACertificates('default');
setDefaultCACertificates([...trust, ca.toString('utf8')]);
after(async () => {
  setDefaultCACertificates(trust);
  await rm(scratch, {recursive: true, force: true});
});

const owner = userInfo().username;
const reviewer = 'table-reviewer';
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const pem = (key, type) => key.export({type, format: 'pem'});
const timeout = () => AbortSignal.timeout(10_000);

function journalEvidence(root) {
  const journal = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_effect_response_meta', 'client_effect_response_bytes', 'client_effect_row_receipt')
      ORDER BY namespace, record_key`).all();
  } finally {journal.close();}
}

async function waitForState(run, status) {
  const signal = timeout();
  let state;
  try {
    for (;;) {
      state = await run.status({signal});
      if (state.status === status) return state;
      assert.ok(!['failed', 'cancelled'].includes(state.status), JSON.stringify(state));
      await setTimeout(15, undefined, {signal});
    }
  } catch (cause) {
    throw new Error(`Expected ${status}, last observed ${JSON.stringify(state)}`, {cause});
  }
}

async function recordedTable(options = {}) {
  const directory = await mkdtemp(join(scratch, 'catalog-'));
  const root = join(directory, 'state');
  const fixture = await tableCatalogFixture(directory, owner, 'succeeded', options);
  const hostKey = generateKeyPairSync('ed25519');
  const reviewerKey = generateKeyPairSync('ed25519');
  const signer = {keyId: 'reviewer-key', reviewerId: reviewer,
    sign: bytes => sign(null, bytes, reviewerKey.privateKey)};
  const tokens = new Map([['owner-token', owner], ['reviewer-token', reviewer]]);
  const diagnostics = [];
  const withHost = async ({resumeAfterAnswer = false, install = true} = {}, action) => {
    const host = await openInstalledRemoteHttpHost({directory: root,
      authenticate: header => tokens.get(header?.replace(/^Bearer /u, '')),
      authorization: {accountConfiguration: fixture.accountConfiguration,
        hostKey: {keyId: 'host-key', privateKey: pem(hostKey.privateKey, 'pkcs8')},
        reviewers: [{keyId: signer.keyId, reviewerId: reviewer, principalId: reviewer,
          publicKey: pem(reviewerKey.publicKey, 'spki')}],
        reviewReaders: [reviewer], resumeAfterAnswer,
        observe(name, {code, primaryCode, issueTag, failureStage} = {}) {
          if (name.endsWith('_failed')) diagnostics.push({name, code, primaryCode, issueTag, failureStage});
        }},
      ...(install ? {connectorTable: fixture.connectorTable, effectProfilePath: fixture.effectProfilePath} : {})});
    const server = createServer({cert, key}, host.handler);
    const clients = [];
    try {
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
      const as = async token => {
        const client = await connect({mode: 'remote',
          endpoint: `https://127.0.0.1:${server.address().port}/`, token, durability: 'durable'});
        clients.push(client);
        return client;
      };
      return await action(as);
    } finally {
      try {await Promise.all(clients.map(client => client.close()));}
      finally {
        server.closeAllConnections();
        try {await new Promise(resolve => server.close(resolve));}
        finally {await host.close();}
      }
    }
  };
  const waitForReconciliation = async run => {
    await waitForState(run, 'needs_reconciliation').catch(cause => {
      throw new Error(`${cause.message}; diagnostics ${JSON.stringify(diagnostics)}`, {cause});
    });
  };
  await withHost({install: false}, as => as('owner-token'));
  const ref = await withHost({resumeAfterAnswer: !options.coldApproval}, async as => {
    const client = await as('owner-token');
    const run = await client.startSource(fixture.document, {format: 'json', signal: timeout(),
      submissionRef: client.newSubmission({nonce: 'table-reconciliation'})});
    await waitForState(run, 'waiting_checkpoint').catch(cause => {
      throw new Error('Table approval did not become available', {cause});
    });
    const review = await as('reviewer-token');
    const [checkpoint] = (await review.checkpoints()).items;
    assert.equal(checkpoint.kind, 'effect_set');
    await assert.rejects(fixture.sentRequests(), {code: 'ENOENT'});
    const answer = await review.resolveCheckpoints([{checkpoint, decision: 'approved'}],
      {signer: {...signer, authorityScopeCid: run.ref.authorityScopeCid}});
    assert.deepEqual(answer.results.map(result => result.status), ['committed']);
    if (options.coldApproval) await assert.rejects(fixture.sentRequests(), {code: 'ENOENT'});
    else await waitForReconciliation(run);
    return run.ref;
  });
  const withRun = action => withHost({}, async as => {
    const run = await (await as('owner-token')).attach(ref);
    assert.deepEqual(run.ref, ref);
    return action(run);
  });
  if (options.coldApproval) await withRun(waitForReconciliation);
  const sent = await fixture.catalogReceipt();
  assert.deepEqual(await fixture.sentRequests(), [sent.result.request_cid]);
  await assertNoLegacyModelDatabases(root);
  return {...fixture, withRun, sent,
    evidence: () => journalEvidence(root),
    async assertOriginalSend() {assert.deepEqual(await fixture.sentRequests(), [sent.result.request_cid]);}};
}

function controlEvidenceReads(t, requestCid, allowed) {
  const decisions = [];
  evidenceFault.refuse = (tuple, subjectCid) => {
    assert.deepEqual(tuple, {connection: 'table', resource: 'catalog', operation: 'read'});
    assert.equal(subjectCid, requestCid);
    const permit = allowed();
    decisions.push(permit);
    return !permit;
  };
  t.after(() => { evidenceFault.refuse = undefined; });
  return decisions;
}

test('Table retains an empty sparse private input after reopening an approved Run', async () => {
  const table = await recordedTable({empty: true, sparse: true, coldApproval: true});
  assert.equal(table.sent.result.row_count, 0);
  assert.equal(table.sent.result.snapshot_id, null);
  for (let reopen = 0; reopen < 2; reopen++) {
    await table.withRun(async run => {
      assert.equal((await run.reconcile({signal: timeout()})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), []);
    });
  }
  assert.deepEqual(table.lookups, [table.sent.result.request_cid]);
  await table.assertOriginalSend();
});

test('Table reconciliation refuses access before the Catalog lookup', async t => {
  const table = await recordedTable();
  const decisions = controlEvidenceReads(t, table.sent.result.request_cid, () => false);
  await table.withRun(async run => {
    const original = await run.status({signal: timeout()});
    await assert.rejects(run.reconcile({signal: timeout()}), {code: 'ClientHostFailure'});
    assert.deepEqual(await run.status({signal: timeout()}), original);
  });
  assert.deepEqual(decisions, [false]);
  assert.deepEqual(table.lookups, []);
  assert.deepEqual(table.evidence(), []);
  await table.assertOriginalSend();
});

test('Table reconciliation saves no evidence when access is revoked during the Catalog lookup', async t => {
  let permitted = true;
  const table = await recordedTable({afterLookup() {permitted = false;}});
  const decisions = controlEvidenceReads(t, table.sent.result.request_cid, () => permitted);
  await table.withRun(async run => {
    const original = await run.status({signal: timeout()});
    await assert.rejects(run.reconcile({signal: timeout()}), {code: 'ClientHostFailure'});
    assert.deepEqual(await run.status({signal: timeout()}), original);
  });
  assert.deepEqual(decisions, [true, false]);
  assert.deepEqual(table.lookups, [table.sent.result.request_cid]);
  assert.deepEqual(table.evidence(), []);
  await table.assertOriginalSend();
});

test('Table reconciliation preserves a corrupt saved reply without another Catalog lookup', async () => {
  const corrupt = '{"accepted":true}';
  const table = await recordedTable({savedResponse: corrupt});
  const evidence = table.evidence();
  assert.deepEqual(evidence.filter(row => row.namespace === 'client_effect_response_bytes')
    .map(row => Buffer.from(row.body).toString()), [corrupt]);
  assert.ok(!evidence.some(row => row.namespace === 'client_effect_row_receipt'));
  await table.withRun(async run => {
    const original = await run.status({signal: timeout()});
    assert.equal(original.status, 'needs_reconciliation');
    await assert.rejects(run.reconcile({signal: timeout()}), {code: 'ClientHostFailure'});
    assert.deepEqual(await run.status({signal: timeout()}), original);
  });
  assert.deepEqual(table.lookups, []);
  assert.deepEqual(table.evidence(), evidence);
  await table.assertOriginalSend();
});

test('Table reconciliation recovers an empty Table without another write', async () => {
  const table = await recordedTable({empty: true, coldApproval: true});
  await table.withRun(async run => {
    assert.equal((await run.reconcile({signal: timeout()})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), []);
  });
  const saved = table.evidence();
  const responses = saved.filter(row => row.namespace === 'client_effect_response_bytes');
  assert.deepEqual(responses.map(row => JSON.parse(Buffer.from(row.body))), [table.sent]);
  const receipts = saved.filter(row => row.namespace === 'client_effect_row_receipt');
  assert.deepEqual(receipts.map(row => JSON.parse(Buffer.from(row.body)).typed_outcome.result),
    [expectedLogicalTableReceipt(table.sent.result)]);
  assert.equal(table.sent.result.row_count, 0);
  assert.equal(table.sent.result.snapshot_id, null);
  await table.withRun(async run => {
    assert.equal((await run.reconcile({signal: timeout()})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), []);
  });
  assert.deepEqual(table.lookups, [table.sent.result.request_cid]);
  await table.assertOriginalSend();
});

test('Table restores a sparse private input after reopening an approved Run', async () => {
  const table = await recordedTable({sparse: true, coldApproval: true});
  const expected = [{k: 1}, {k: 2}, {k: 3}];
  assert.equal(table.sent.result.row_count, expected.length);
  for (let reopen = 0; reopen < 2; reopen++) {
    await table.withRun(async run => {
      assert.equal((await run.reconcile({signal: timeout()})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), expected);
    });
  }
  assert.deepEqual(table.lookups, [table.sent.result.request_cid]);
  await table.assertOriginalSend();
});


test('Table cold recovery checks the saved member and its current owner before reading rows', async t => {
  const projections = [];
  let originalReads = 0;
  tableRecovery.prepare = async (options, original) => {
    // Use the actual saved member and the admitted recovery owner.
    assert.ok(options.journal);
    const {journal, memberIndex, recovered} = options;
    const {prepareRecoveredTableInput: prepare, readRecoveredTableInput: read} = original;
    const record = recovered.connectorRecovery.find(value => value.memberIndex === memberIndex);
    assert.equal(record?.kind, 'table_commit');
    const material = JSON.parse(record.wire);
    const prepareMaterial = wire => prepare({...options, recovered: {...recovered,
      connectorRecovery: [{...record, wire: JSON.stringify(wire)}]}});
    await assert.rejects(prepare({...options, bridge: undefined}),
      {code: 'MissingTableMappingValidator'});
    await assert.rejects(prepare({...options,
      bridge: {admitStorageMapping: values => ({wire: values.mappingWire + ' '})}}),
    {code: 'ForeignTableRecoveryMapping'});
    await assert.rejects(prepare({...options, memberIndex: memberIndex + 1}),
      {code: 'MissingTableRecoveryMaterial'});
    const {schema_wire: schemaWire, ...withoutSchema} = material;
    await assert.rejects(prepareMaterial(withoutSchema), {code: 'InvalidTableRecoveryMaterial'});
    await assert.rejects(prepareMaterial({...material, schema_wire: schemaWire + ' '}),
      {code: 'MoonBitHostFailure'});
    const mapping = JSON.parse(material.mapping_wire);
    await assert.rejects(prepareMaterial({...material,
      mapping_wire: JSON.stringify({...mapping, schema_cid: 'sha256:' + '9'.repeat(64)})}),
    {code: 'MoonBitHostFailure'});
    const operation = JSON.parse(material.operation_wire);
    const differentOperation = {...operation, table_name: 'foreign'};
    await assert.rejects(prepareMaterial({...material, operation_wire: JSON.stringify(differentOperation)}),
      {code: 'ForeignTableRecoveryOperation'});

    const ownerReturned = new Error('FixtureRecoveryOwnerReturned');
    let checkCount;
    const prepared = await prepare({...options, journal: {...journal,
      current() {
        journal.current();
        if (checkCount !== undefined && ++checkCount === 2) throw ownerReturned;
      },
      readSavedSource(...args) {
        originalReads++;
        return journal.readSavedSource(...args);
      },
    }});
    assert.deepEqual([prepared.schemaWire, prepared.mappingWire, prepared.operationWire],
      [schemaWire, material.mapping_wire, material.operation_wire]);
    assert.deepEqual(JSON.parse(prepared.schemaWire), {
      k: {nullable: false, type: 'number'},
      p: {contract: {nullable: true, type: 'number'}, presence: 'conditional'},
    });
    const readOptions = {prepared, maxBytes: 100_000};
    await assert.rejects(read({...readOptions, prepared: {...prepared}}),
      {code: 'ForeignRecoveredTableInput'});
    checkCount = 0;
    await assert.rejects(read(readOptions), error => error === ownerReturned);
    assert.equal(originalReads, 0);
    checkCount = undefined;
    projections.push(operation.request_cid);
    // Only the first preparation is the startup dispatch. Reconciliation may
    // obtain its own owner on the next open.
    tableRecovery.prepare = undefined;
    return prepared;
  };
  t.after(() => {tableRecovery.prepare = undefined;});

  const table = await recordedTable({sparse: true, coldApproval: true});
  assert.deepEqual(projections, [table.sent.result.request_cid]);
  assert.equal(originalReads, 1);
  await table.withRun(async run => {
    assert.equal((await run.reconcile({signal: timeout()})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), [{k: 1}, {k: 2}, {k: 3}]);
  });
  assert.deepEqual(table.lookups, [table.sent.result.request_cid]);
  await table.assertOriginalSend();
});
