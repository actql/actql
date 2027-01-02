import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {setTimeout as wait} from 'node:timers/promises';
import {createHash} from 'node:crypto';
import {mkdir, readdir, readFile, rename, stat, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {RunReference, RunState, SubmissionReference} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {
  residentSourceFixturePermission as permission, writeFiniteValuesOperatorFixture, type FixtureRequestMemory,
} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest, nativeSourceResultStore, readNativeProductStoreDefaults}
  from './native-local-adoption.mjs';
import {
  projectCsvStoreInitialRefusal, projectFileStoreInventoryAcceptance, projectFileStoreListedRows, projectFileStoreMember1, projectFileStoreMembers2,
  projectFileStoreLookupBeforeSourceReview, projectFileStoreOrdinaryCases, projectFileStorePriorResult, projectFileStoreReviewBoundary, projectFileStoreRows101,
  projectFileStoreLargeCsv, projectFileStoreThreeCsvCases,
  projectFileStoreWideEnvironmentCases,
} from './project-file-store-inventory-cases.mjs';
import {
  assertCombinedProjectFileStore, assertProjectFileStoreNotAccepted,
  observeProjectFileStoreAttempts, observeProjectFileStoreClaim, observeProjectFileStoreGeneratedContent,
  observeProjectFileStoreLedger,
  observeProjectFileStoreSealedPayloadBytes, projectFileStoreAttemptDelta,
} from './project-file-store-ledger-observation.mjs';
import {projectFileStorePermissions, projectFileStoreReviewer, writeProjectFileStoreReviewer}
  from './project-file-store-reviewer.mjs';
import {assertProjectCsvSourcesHaveNoBodies, readRunSourceCustody} from './committed-model-settlement.fixture.mjs';
import {readCommittedRunSourceEvidence} from './two-source-public-query.mjs';
import {writeDeclaredQuerySource} from './native-file-query-adoption.mjs';
import {adoptedSourcePolicy} from './native-file-model-effect-policy.mjs';

const httpsStoreReview = {
  principal: 'file-store-approver', owner: 'operator', connection: 'cli', realization: 'file-store',
};

const sdkStorePhase = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {realpathSync, writeSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {createServer} from 'node:https';
import {connect, signCheckpointAnswer} from '@actql/node';

const [phase, directory, input, handoff, key, timeout, format, expectedWrites, httpsWire] = process.argv.slice(1);
const https = httpsWire === undefined ? undefined : JSON.parse(httpsWire);
let starts = 0;
let cutRef;
const receiptCut = phase === 'approve-receipt-cut';
const approveCut = receiptCut || phase === 'approve-claim-cut';
if (approveCut) {
  const originalDb = realpathSync(join(directory, 'state', 'client.sqlite3'));
  const exec = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const returned = exec.call(this, sql);
    if (sql !== 'COMMIT' || !cutRef ||
        this.location('main') !== originalDb) {
      return returned;
    }
    const row = this.prepare("SELECT revision, body FROM actql_records WHERE namespace='client_runs' " +
      "AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid')=?").get(cutRef.runDefinitionCid);
    if (!row) return returned;
    const run = JSON.parse(Buffer.from(row.body).toString('utf8'));
    const checkpoint = run.checkpoint && JSON.parse(run.checkpoint);
    const lease = checkpoint?.resume_intent && JSON.parse(checkpoint.resume_intent);
    if (lease?.state !== 'claimed') return returned;
    const entered = this.prepare("SELECT count(*) AS count FROM actql_records " +
      "WHERE namespace='client_effect_ledger_entries' " +
      "AND json_extract(CAST(body AS TEXT), '$.state') != 'prepared'").get().count;
    const receipts = this.prepare("SELECT count(*) AS count FROM actql_records " +
      "WHERE namespace IN ('client_effect_response_meta','client_effect_row_receipt')").get().count;
    if (receiptCut) {
      const count = Number(expectedWrites);
      const applied = this.prepare("SELECT count(*) AS count FROM actql_records " +
        "WHERE namespace='client_effect_ledger_entries' " +
        "AND json_extract(CAST(body AS TEXT), '$.state')='applied'").get().count;
      if (applied !== count) return returned;
      assert.equal(entered, 2 * count);
      assert.equal(receipts, 2 * count);
      const index = this.prepare("SELECT count(*) AS count FROM actql_records " +
        "WHERE namespace IN ('public_index','committed_result')").get().count;
      assert.equal(index, 0, 'The receipt slot must precede Run Result publication');
    } else {
      assert.equal(entered, 0);
      assert.equal(receipts, 0);
    }
    assert.equal(starts, 0);
    assert(Number(lease.lease_expires_ms) > Date.now());
    writeSync(1, JSON.stringify({runId: JSON.parse(run.run_definition).run_id,
      ref: cutRef, generation: Number(lease.generation), revision: Number(row.revision),
      expires: Number(lease.lease_expires_ms), entered, receipts, starts}) + '\n');
    process.exit(0);
  };
}
const observe = event => { if (event === 'physical_start_reserved') starts++; };
let host, server, client, reviewer;
let answer;
let primary;
try {
  if (https) {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const selection = ${JSON.stringify(httpsStoreReview)};
    const [account, key, cert] = await Promise.all([
      readFile(join(directory, 'source', 'account.json')), readFile(https.key), readFile(https.certificate),
    ]);
    host = await openInstalledRemoteHttpHost({directory,
      authenticate: header => header === 'Bearer store-owner' ? selection.owner
        : header === 'Bearer store-reviewer' ? selection.principal : undefined,
      authorization: {principal: selection.owner, connection: selection.connection, realization: selection.realization,
        currentAccount: principal => principal === selection.owner || principal === selection.principal ? account : undefined,
        observe},
    });
    server = createServer({key, cert}, host.handler);
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const open = token => connect({mode: 'remote', durability: 'durable',
      endpoint: 'https://127.0.0.1:' + server.address().port + '/', token});
    client = await open('store-owner');
    if (phase === 'approve-source' || phase === 'approve') reviewer = await open('store-reviewer');
  } else {
    client = await connect({mode: 'local', durability: 'durable', installation: {directory, authorization: {observe}}});
  }
  const refusal = {code: 'ClientProgramUnsupported', classification: 'implementation_limit'};
  if (phase === 'submit' || phase === 'refuse') {
    const text = await readFile(input, 'utf8');
    const program = format === 'sql' ? undefined : JSON.parse(text);
    const checked = format === 'sql'
      ? await client.check(text, {kind: 'text', scope: 'bound_input', format: 'sql'})
      : await client.check(program, {kind: 'program', scope: 'bound_input'});
    assert.equal(checked.outcome, 'completed');
    const submissionRef = client.newSubmission({nonce: 'project-file-store'});
    if (phase === 'refuse') {
      assert.equal(checked.report.verdict, 'undetermined');
      assert.deepEqual(checked.report.coverage, {limits: [{code: 'implementation_limit'}],
        unresolved: [{boundary: 'source_resolution', reason: 'unresolved_protected'}]});
      assert.deepEqual(checked.report.runnable, {verdict: 'no', reasons: [
        {code: 'implementation_limit'}, {code: 'unresolved_protected'},
      ]});
      assert.deepEqual(checked.report.reasons, []);
      assert.deepEqual(checked.report.requirements, []);
      let refused;
      await assert.rejects(client.run(program, {submissionRef}), error => {
        assert.equal(error.code, 'SubmissionNotAccepted');
        assert.deepEqual(error.submissionRef, submissionRef);
        assert.equal(error.outcome.kind, 'not_accepted');
        assert.deepEqual(error.outcome.problem, refusal);
        assert.equal(error.outcome.admission, undefined);
        refused = error.outcome;
        return true;
      });
      assert.deepEqual(await client.lookupSubmission(submissionRef), refused);
      await writeFile(handoff, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      assert.equal(starts, 0);
      answer = {kind: refused.kind, problem: refused.problem, starts};
    } else {
      assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked));
      const run = format === 'sql'
        ? await client.run(text, {format: 'sql', submissionRef})
        : await client.run(program, {submissionRef});
      const state = await run.wait({signal: AbortSignal.timeout(Number(timeout))});
      answer = {ref: run.ref, state, starts, submissionRef};
    }
  } else if (phase === 'refuse-lookup') {
    const ref = JSON.parse(await readFile(handoff, 'utf8'));
    const saved = await client.lookupSubmission(ref);
    assert.deepEqual(saved.submissionRef, ref);
    assert.equal(saved.admission, undefined);
    assert.equal(saved.kind, 'not_accepted');
    assert.deepEqual(saved.problem, refusal);
    assert.equal(starts, 0);
    answer = {kind: saved.kind, problem: saved.problem, starts};
  } else {
    await assert.rejects(readFile(input), {code: 'ENOENT'});
    const {ref, runId, checkpoint, checkpointCid, checkpointKind, conflict, capacityRefusal, submissionRef,
      readDecision = 'approved', nextReadCheckpoint = 'effect_set'} =
      JSON.parse(await readFile(handoff, 'utf8'));
    if (submissionRef) {
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual(lookup.admission.ref, ref);
    }
    const run = await client.attach(ref);
    const current = await run.status();
    assert.equal(current.run_id, runId);
    if (checkpointKind !== undefined) {
      assert.deepEqual(run.ref, ref);
      assert.equal(current.status, 'waiting_checkpoint');
      assert.equal(current.control?.physical_stop, 'confirmed');
      assert.deepEqual([current.checkpoint?.checkpoint_id, current.checkpoint?.checkpoint_cid, current.checkpoint?.kind],
        [checkpoint, checkpointCid, checkpointKind]);
    }
    if (phase === 'waiting-review') {
      const {checkpointLimits} = await import('@actql/client-wire');
      assert.equal(current.status, 'waiting_checkpoint');
      assert.equal(current.checkpoint?.checkpoint_id, checkpoint);
      const {items} = await client.checkpoints({checkpointId: checkpoint});
      assert.equal(items.length, 1);
      assert.equal(items[0].checkpointCid, current.checkpoint.checkpoint_cid);
      const review = await client.reviewCheckpoint(items[0], {maxBytes: checkpointLimits.maxReviewBytes});
      assert.equal(review.artifactCid, items[0].reviewProjectionCid);
      const body = JSON.parse(new TextDecoder().decode(review.bytes));
      assert.equal(body.effect_preview_cid, items[0].requiredArtifact.cid);
      assert.equal(body.displayed_rows.length, Number(expectedWrites));
      answer = {ref: run.ref, state: current, starts, reviewBytes: review.bytes.length,
        reviewCid: review.artifactCid, reviewRows: body.displayed_rows.length};
    } else {
      const approveSource = phase === 'approve-source';
      if (phase === 'approve' || approveSource || approveCut) {
        const answerer = reviewer ?? client;
        const {items} = await answerer.checkpoints({checkpointId: checkpoint});
        assert.equal(items.length, 1);
        if (checkpointKind !== undefined) {
          assert.equal(checkpointKind, approveSource ? 'read_access' : 'effect_set');
          assert.deepEqual([items[0].checkpointId, items[0].checkpointCid, items[0].kind],
            [checkpoint, checkpointCid, checkpointKind]);
        }
        const signingKey = createPrivateKey(await readFile(key));
        const decision = approveSource ? readDecision : 'approved';
        const signed = await signCheckpointAnswer(items[0], decision, {
          keyId: ${JSON.stringify(projectFileStoreReviewer.keyId)}, reviewerId: ${JSON.stringify(projectFileStoreReviewer.id)},
          authorityScopeCid: ref.authorityScopeCid, sign: bytes => sign(null, bytes, signingKey),
        });
        if (approveCut) cutRef = ref;
        const response = await answerer.resolveCheckpoints([signed]);
        assert(!approveCut, 'Expected the original COMMIT before approval returns');
        assert.deepEqual(response.results.map(result => [result.status, result.decision]), [['committed', decision]]);
        if (checkpointKind !== undefined) {
          assert.equal(response.results[0].checkpointCid, checkpointCid);
          assert.deepEqual(response.signed, [signed]);
        }
      }
      const signal = AbortSignal.timeout(Number(timeout));
      const observeAvailability = phase === 'reconciled-status';
      const state = observeAvailability || submissionRef ? current
        : phase === 'reconcile' ? await run.reconcile({signal}) : await run.wait({signal});
      const coldSourceRefusal = phase === 'cold-source-refusal';
      const expectedStatus = capacityRefusal ? 'failed'
        : approveSource || coldSourceRefusal
          ? readDecision === 'rejected' ? 'cancelled' : 'waiting_checkpoint'
          : conflict ? 'failed' : 'succeeded';
      assert.equal(state.status, expectedStatus, JSON.stringify(state));
      assert.equal(state.run_id, runId);
      if (approveSource) {
        assert.equal(state.control?.physical_stop, 'confirmed');
        if (readDecision === 'approved' && !capacityRefusal) {
          assert.equal(state.checkpoint?.kind, nextReadCheckpoint);
          assert.notEqual(state.checkpoint.checkpoint_cid, checkpointCid);
        }
      }
      const rows = approveSource || coldSourceRefusal || observeAvailability || conflict || capacityRefusal
        ? undefined : (await run.result('answer').all()).map(row => {
        const contentCid = row.content.metadata.content_cid;
        const size_bytes = Number(row.size_bytes);
        return 'path' in row
          ? {path: row.path, contentCid, size_bytes}
          : {name: row.name, contentCid, size_bytes, row_count: Number(row.row_count)};
      });
      if (rows?.length > 1) rows.sort((left, right) => left.path.localeCompare(right.path));
      answer = {ref: run.ref, state, rows, starts};
    }
  }
} catch (issue) {
  primary = issue;
  throw issue;
} finally {
  const closed = await Promise.allSettled([reviewer?.close(), client?.close()]);
  const failures = closed.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
  if (server?.listening) {
    server.closeAllConnections();
    await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()))
      .catch(error => failures.push(error));
  }
  await host?.close().catch(error => failures.push(error));
  if (failures.length > 0) {
    throw new AggregateError(primary === undefined ? failures : [primary, ...failures], 'STORE execution and close');
  }
}
console.log(JSON.stringify(answer));
`;

type StorePhase = {
  ref: RunReference;
  state: RunState;
  submissionRef?: SubmissionReference;
  starts?: number;
  rows?: ({contentCid: string; size_bytes: number} &
    ({path: string} | {name: string; row_count: number}))[];
};

function compareSavedStoreState(saved: RunState, original: RunState) {
  assert.equal(saved.run_id, original.run_id);
  assert.equal(saved.revision, original.revision);
  assert.equal(saved.status, original.status);
  assert.deepEqual(saved.control, original.control);
  assert.deepEqual(saved.next_action, original.next_action);
  assert.deepEqual(saved.terminal_error, original.terminal_error);
  assert.equal(saved.result_available, original.result_available);
  assert.equal(saved.result_availability?.answer?.state, original.result_availability?.answer?.state);
  assert.equal(saved.result_availability?.answer?.reason, original.result_availability?.answer?.reason);
}

async function cutNativeStoreApproval(executable: string, args: string[], cwd: string, env: NodeJS.ProcessEnv,
  directory: string, ref: RunReference, timeout: number, expectedWrites: number) {
  type Claim = ReturnType<typeof observeProjectFileStoreClaim>;
  // The installed JS launcher owns a separate child. Interrupt its already
  // admitted Native executable directly, so the approval cannot outlive us.
  const child = spawn(executable, args, {cwd, env, stdio: 'ignore'});
  let exited = false;
  const completed = new Promise<{signal?: NodeJS.Signals | null; error?: Error}>(resolve => {
    child.once('error', error => {exited = true; resolve({error});});
    child.once('close', (_code, signal) => {exited = true; resolve({signal});});
  });
  const deadline = Date.now() + timeout;
  let cut: Claim | undefined;
  try {
    while (!exited && Date.now() < deadline) {
      try {
        const saved = observeProjectFileStoreClaim(directory, ref);
        // Take a single durable snapshot and require it again after the child
        // exits. A missed window must fail the case rather than count as recovery.
        if (saved.lease?.state === 'claimed' && saved.lease.expires > Date.now() && saved.resolution &&
          saved.dispatched === 2 * expectedWrites && saved.applied === expectedWrites &&
          saved.rowReceipts === expectedWrites && saved.receipts === 3 * expectedWrites &&
          saved.publications === 0 && child.kill('SIGKILL')) {
          cut = saved;
          break;
        }
      } catch (error) {
        const sqlite = error as {code?: string; errcode?: number};
        if (sqlite.code !== 'ERR_SQLITE_ERROR' || ![5, 6].includes((sqlite.errcode ?? 0) & 255)) throw error;
      }
      await wait(1);
    }
  } finally {
    if (!exited && !cut) child.kill('SIGKILL');
    await completed;
  }
  const {error, signal} = await completed;
  assert.ifError(error);
  assert(cut?.lease, expectedWrites === 0
    ? 'The Native CLI must stop after the original empty claim COMMIT'
    : 'The Native CLI must stop after all original receipts COMMIT and before Result publication');
  assert.equal(signal, 'SIGKILL');
  assert(child.pid);
  assert.deepEqual(observeProjectFileStoreClaim(directory, ref), cut);
  return {pid: child.pid, ...cut, lease: cut.lease};
}

type FixtureOptions = {
  root: string;
  entry: 'cli' | 'sdk';
  https?: {key: string; certificate: string};
  platformPackage: string;
  refusedDestination?: 'write-denied' | 'absent';
  sourceFiles?: readonly {path: string; body: string}[];
  delegatedLookupKey?: string;
  delegateEarlierRead?: boolean;
  wideEnvironment: boolean;
  declaredSource?: (ReturnType<typeof projectFileStoreThreeCsvCases>[number] |
    ReturnType<typeof projectFileStoreLargeCsv>)['declaredSource'];
  splitListing: boolean;
  standardStore: boolean;
  productStoreDefaults?: string;
  storeObjects?: number;
  resultBytes?: number;
  requestMemory?: FixtureRequestMemory;
  artifact: Parameters<typeof writeFiniteValuesOperatorFixture>[0]['artifact'];
};

async function prepareInstalledStore(
  {root, entry, artifact, platformPackage, refusedDestination, sourceFiles, resultBytes, splitListing, standardStore, wideEnvironment,
    declaredSource, delegatedLookupKey, delegateEarlierRead, https, productStoreDefaults, storeObjects,
    requestMemory = {retainedBytes: projectFileStoreInventoryAcceptance.budgetBytes,
      executionBytes: projectFileStoreInventoryAcceptance.budgetBytes}}: FixtureOptions,
) {
  const directory = join(root, 'installation');
  const home = join(root, 'home');
  const operator = join(home, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  const configuration = await writeFiniteValuesOperatorFixture({
    artifactDirectory: platformPackage, artifact, directory, resultName: 'answer', resultBytes,
    ...(https ? {configuredHttps: true, cancellation: true} : {}),
    requestMemory,
  });
  const destination = join(directory, 'destination');
  await mkdir(destination, {mode: 0o700});
  await writeFile(join(destination, 'existing.txt'), 'original bytes\n', {flag: 'wx'});
  const sourceDirectory = join(directory, splitListing ? 'input' : 'source-data');
  if (sourceFiles?.length || wideEnvironment) {
    await mkdir(sourceDirectory, {mode: 0o700});
    await Promise.all((sourceFiles ?? []).map(file => writeFile(join(sourceDirectory, file.path), file.body, {flag: 'wx'})));
  }
  const sourceConnection = declaredSource?.connection ?? 'source';
  const tables = declaredSource?.tables ?? Object.fromEntries(
    (wideEnvironment ? ['events', ...Array.from({length: 16}, (_, i) => `archive_${i}`)] : [])
      .map(name => [name, {format: 'csv', path: `${name}.csv`, key: ['id'],
        columns: {id: 'int64', note: 'string'}}]),
  );
  for (const [name, table] of Object.entries(tables)) {
    if (!sourceFiles?.some(file => file.path === table.path)) {
      await writeFile(join(sourceDirectory, table.path), 'id,note\n42,alpha\n', {flag: 'wx'});
    }
  }
  if (productStoreDefaults || standardStore || declaredSource) {
    const path = join(configuration, 'run-installation.json');
    const run = JSON.parse(await readFile(path, 'utf8'));
    if (productStoreDefaults) {
      Object.assign(run.native.run, await readNativeProductStoreDefaults(productStoreDefaults));
      if (storeObjects !== undefined) run.native.run.store_objects = storeObjects;
    } else {
      run.native.run.store_capacity_bytes = nativeSourceResultStore.capacityBytes;
      run.native.run.store_objects = declaredSource ? 100_000 : nativeSourceResultStore.maxObjects;
      if (declaredSource) run.native.run.store_record_bytes = 1_048_576;
    }
    await writeFile(path, canonicalText(run));
  }
  const config = JSON.parse(await readFile(join(configuration, 'config.json'), 'utf8'));
  const account = JSON.parse(await readFile(join(configuration, 'account.json'), 'utf8'));
  const nativeLocal = config.native.local;
  nativeLocal.initial_host_signing = {
    principal: 'operator', connection: 'cli', resource: 'key/initial-host-attestation',
  };
  nativeLocal.effect_review_readers = https
    ? [httpsStoreReview.principal, httpsStoreReview.owner].sort() : ['operator'];
  if (https) {
    account.entries.push(
      permission('https-store-submit', httpsStoreReview.realization, 'write'),
      {...permission('https-store-reviewer', 'run', ['read', 'resolve']),
        principal: {any_of: [httpsStoreReview.principal]}},
    );
  }
  nativeLocal.installation_files.push('actql.config.json', 'connectors.json');
  account.entries.push(
    permission('effect-reviewer-run', 'run', 'resolve'),
    permission('effect-host-attestation', 'key/initial-host-attestation', 'sign'),
    ...projectFileStorePermissions('operator', refusedDestination === undefined),
  );
  if (sourceFiles?.length) {
    if (!declaredSource) account.entries.push(
      {...permission('read-source-files', 'files', 'read'), connection: {any_of: [sourceConnection]}},
      {...permission('read-source-contents', 'contents', 'read'), connection: {any_of: [sourceConnection]}},
    );
    // An acquired Result carries its accepted Run's effective policy.
    const path = join(configuration, 'read-installation.json');
    const installation = JSON.parse(await readFile(path, 'utf8'));
    const {data_policy_cids: _, ...resultRead} = installation.native.result_read;
    installation.native.result_read = {...resultRead, accepted_run_policy: true};
    await writeFile(path, canonicalText(installation));
  }
  const csvReads = declaredSource ? Object.keys(declaredSource.tables) : wideEnvironment ? ['events'] : [];
  if (sourceFiles?.length) account.entries.push(...csvReads.map(resource =>
    ({...permission('read-csv-' + resource, resource, 'read'), connection: {any_of: [sourceConnection]}})));
  if (delegatedLookupKey !== undefined) {
    const reviewed = delegateEarlierRead ? ['earlier', 'later'] : ['later'];
    await writeDeclaredQuerySource({source: configuration, directory, connection: 'records',
      sources: reviewed.map(resource => ({resource, alias: 'records.' + resource,
        schema: {key: {type: 'string', nullable: false}}, rows: [{key: delegatedLookupKey}],
        facts: {relation_keys: {candidate_keys: [['key']]}}})),
      local: nativeLocal, account});
    const sourceReviewer = entry === 'sdk' ? projectFileStoreReviewer.id : 'operator';
    nativeLocal.source_acquisition_answering_authorities = reviewed.map(resource => {
      const policy = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'read-file-' + resource);
      assert(policy);
      policy.outcome = 'delegate';
      return {source_ref: adoptedSourcePolicy('records', resource, 'declared_file/0.1', 'internal').sourceRef,
        answering_authorities: [sourceReviewer]};
    });
  }
  const key = join(operator, projectFileStoreReviewer.privateKeyFile);
  const host = join(operator, 'host.json');
  if (entry === 'sdk') {
    await writeProjectFileStoreReviewer(configuration, operator, https ? httpsStoreReview.principal : 'operator', 'cli',
      delegatedLookupKey === undefined ? ['effect_set'] : ['read_access', 'effect_set']);
    nativeLocal.reviewer_file = projectFileStoreReviewer.selectionFile;
    nativeLocal.installation_files.push('host.json', projectFileStoreReviewer.selectionFile);
  } else {
    await writeFile(host, canonicalText({version: 'actql-host/0.1'}), {mode: 0o600, flag: 'wx'});
  }
  nativeLocal.installation_files.sort();
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
    left.entry_id.localeCompare(right.entry_id));
  await Promise.all(Object.entries({
    'config.json': config,
    'account.json': account,
    'actql.config.json': {version: 'actql-config/0.1', connectors: 'connectors.json'},
    'connectors.json': {version: 'actql-connectors/0.1', connections: {
      ...(refusedDestination === 'absent' ? {} : {destination: {connector: 'local', root: '../destination'}}),
      ...(sourceFiles?.length || wideEnvironment ? {[sourceConnection]: {connector: 'local',
        root: `../${basename(sourceDirectory)}`, ...(declaredSource || wideEnvironment ? {tables} : {})}} : {}),
    }},
  }).map(([name, body]) => writeFile(join(configuration, name), canonicalText(body))));
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime,
    ...(https ? {NODE_EXTRA_CA_CERTS: https.certificate} : {}),
    ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
  await adoptNativeLocalForTest({runtime: platformPackage, directory, configurationDirectory: configuration,
    initializeSigning: true, environment: env});
  return {directory, configuration, destination, sourceDirectory, env, key};
}

async function observeFile(root: string, name: string) {
  const path = join(root, name);
  const value = await stat(path, {bigint: true});
  return {name, body: await readFile(path, 'utf8'), generation: {
    device: String(value.dev), inode: String(value.ino), size: String(value.size),
  }, mtime: String(value.mtimeNs), ctime: String(value.ctimeNs)};
}

export type InstalledProjectFileStoreCase = {entry: 'cli' | 'sdk'} & (
  {kind: 'initial-refusal'; boundary: 'rows' | 'bytes'} |
  {kind: 'review-resource-refusal'; axis: 'execution' | 'retention'; authored: ReturnType<typeof projectFileStoreLargeCsv>} |
  {kind: 'lookup-before-source-review' | 'lookup-before-source-review-capacity'; productStoreDefaults: string} |
  ({kind: 'lookup-two-source-reviews'; secondDecision: 'approved' | 'rejected'} &
    ({entry: 'cli'; https?: never} | {entry: 'sdk'; https?: FixtureOptions['https']})) |
  {kind: 'capacity'; boundary: 'exact' | 'one-byte-over' | 'claim-cut'} |
  {kind: 'ordinary'; authored: ReturnType<typeof projectFileStoreOrdinaryCases | typeof projectFileStoreWideEnvironmentCases>[number] |
    ReturnType<typeof projectFileStorePriorResult | typeof projectFileStoreLargeCsv> |
    ReturnType<typeof projectFileStoreThreeCsvCases>[number]} |
  {kind: 'split-listing'; observeFirstFailure?: boolean} |
  {kind: 'review-boundary'; count: 135 | 136} |
  {kind: 'single-listing'; count: 82 | 101 | 256; publicationLimit?: '64-kib'} |
  {kind: 'recovery'; cut: 'claim' | 'receipts'; reconcile: 'cli' | 'sdk'}
);

export async function checkInstalledProjectFileStore(
  options: Pick<FixtureOptions, 'root' | 'platformPackage' | 'artifact'> & {
    consumer: string; cli: string; report: object[];
  },
  selected: InstalledProjectFileStoreCase,
) {
  const one = projectFileStoreMember1();
  const {entry} = selected;
  const listingCapacityRefusal = selected.kind === 'single-listing' && selected.publicationLimit === '64-kib';
  const capacityBoundary = selected.kind === 'capacity' ? selected.boundary
    : listingCapacityRefusal ? 'listing-64-kib' : undefined;
  const splitListing = selected.kind === 'split-listing';
  const reviewBoundary = selected.kind === 'review-boundary' ? selected.count : undefined;
  const usesSplitListing = splitListing || reviewBoundary !== undefined;
  const standardStore = usesSplitListing || selected.kind === 'single-listing';
  const recovery = selected.kind === 'recovery' ? selected : undefined;
  const receiptCut = recovery?.cut === 'receipts';
  const claimCut = capacityBoundary === 'claim-cut' || recovery?.cut === 'claim';
  const resumeEntry = recovery?.reconcile ?? entry;
  const capacityRefusal = capacityBoundary !== undefined && capacityBoundary !== 'exact';
  // The existing one-row generated result has 1,626 bytes in its public codec.
  const resultBytes = listingCapacityRefusal ? 64 * 1024
    : capacityBoundary !== undefined ? (capacityRefusal ? 1625 : 1626) : undefined;
  const initialRefusal = selected.kind === 'initial-refusal' ? selected.boundary : undefined;
  const reviewResource = selected.kind === 'review-resource-refusal' ? selected : undefined;
  const budget = projectFileStoreInventoryAcceptance.budgetBytes;
  const requestMemory = reviewResource && {
    // The unchanged positive fixture measured 173,033,539 retained and
    // 313,172,179 execution bytes at Review funding. Keep the known retention
    // case and give the execution refusal a margin below the observed quote.
    retainedBytes: reviewResource.axis === 'retention' ? 170_000_000 : budget,
    executionBytes: reviewResource.axis === 'execution' ? 290_000_000 : budget,
  };
  const initialFailureCode = initialRefusal || reviewResource ? 'ACTQL_E_EXECUTION_LIMIT' : undefined;
  const twoSourceReviews = selected.kind === 'lookup-two-source-reviews' ? selected : undefined;
  const https = twoSourceReviews?.https;
  const sourceReviewCapacityRefusal = selected.kind === 'lookup-before-source-review-capacity';
  const singleSourceReview = selected.kind === 'lookup-before-source-review' || sourceReviewCapacityRefusal;
  const lookupBeforeSourceReview = singleSourceReview || twoSourceReviews !== undefined;
  const authored = initialRefusal ? projectCsvStoreInitialRefusal(initialRefusal)
    : reviewBoundary !== undefined ? projectFileStoreReviewBoundary(reviewBoundary)
    : selected.kind === 'ordinary' || selected.kind === 'review-resource-refusal' ? selected.authored
    : selected.kind === 'single-listing' ? projectFileStoreListedRows(selected.count)
    : sourceReviewCapacityRefusal ? {...projectFileStoreLookupBeforeSourceReview(),
      name: 'project-file-store-lookup-before-source-review-capacity'}
    : lookupBeforeSourceReview ? projectFileStoreLookupBeforeSourceReview(twoSourceReviews !== undefined)
    : splitListing ? projectFileStoreRows101(true) : receiptCut ? projectFileStoreMembers2() : one;
  const timeout = projectFileStoreInventoryAcceptance.captureTimeoutMs;
  const wideEnvironment = 'wideEnvironment' in authored && authored.wideEnvironment;
  const declaredSource = 'declaredSource' in authored ? authored.declaredSource : undefined;
  const conflict = 'conflict' in authored;
  const refusedDestination = 'refusedDestination' in authored &&
    (authored.refusedDestination === 'write-denied' || authored.refusedDestination === 'absent')
    ? authored.refusedDestination : undefined;
  const root = twoSourceReviews
    ? join(options.root, https ? 'https' : entry, twoSourceReviews.secondDecision, authored.name)
    : join(options.root, entry, authored.name);
  const {directory, configuration, destination, sourceDirectory, env, key} =
    await prepareInstalledStore({...options, root, entry, https, refusedDestination,
      sourceFiles: authored.inputs, splitListing: usesSplitListing, standardStore, wideEnvironment, declaredSource, requestMemory,
      ...(singleSourceReview ? {productStoreDefaults: selected.productStoreDefaults} : {}),
      ...(sourceReviewCapacityRefusal ? {storeObjects: 8} : {}),
      ...(lookupBeforeSourceReview ? {delegatedLookupKey: authored.inputs[0].path,
        delegateEarlierRead: twoSourceReviews !== undefined} : {}),
      resultBytes: resultBytes ?? (standardStore || declaredSource ? nativeSourceResultStore.capacityBytes : undefined)});
  const sql = authored.format === 'sql';
  const input = join(root, sql ? 'store.sql' : 'store.json');
  const handoff = join(root, 'original.json');
  await writeFile(input, authored.source, {flag: 'wx'});
  const competitor = await observeFile(destination, 'existing.txt');
  const runReferenceFile = 'run-reference.json';
  const submissionReferenceFile = 'submission.json';
  if (reviewBoundary !== undefined) {
    const installation = JSON.parse(await readFile(join(configuration, 'run-installation.json'), 'utf8'));
    assert.equal(installation.native.run.store_record_bytes, 1_048_576);
  }
  const run = (label: string, args: string[], cwd: string, refused = false) => {
    const child = spawnSync(process.execPath, args, {cwd, env,
      timeout: usesSplitListing ? 100_000 : timeout, encoding: 'utf8', maxBuffer: 1048576});
    options.report.push({case: authored.name, entry, ...(https ? {transport: 'https'} : {}),
      label, pid: child.pid, status: child.status,
      stdout: child.stdout, stderr: child.stderr, signal: child.signal, error: child.error?.message,
      ...(recovery ? {recoveryCut: recovery.cut, reconcileEntry: resumeEntry} : {}),
      ...(receiptCut && label === 'reconcile' &&
        /\bLocalCheckpointContinuationUnavailable\b/u.test(child.stderr)
        ? {checkpointContinuationUnavailable: true} : {})});
    assert.ifError(child.error);
    if (refused) {
      assert.equal(child.signal, null, child.stderr);
      assert.notEqual(child.status, 0, child.stdout);
    } else assert.equal(child.status, 0, child.stderr);
    assert(child.pid > 0);
    assert.throws(() => process.kill(child.pid, 0), {code: 'ESRCH'});
    return child;
  };
  const cliArguments = (...args: string[]) => [
    options.cli, '--mode', 'local', '--config-root', configuration, '--config-file', 'config.json',
    '--input-root', root, ...args,
  ];
  const cli = (label: string, ...args: string[]) => run(label, cliArguments(...args), root);
  const readRefusedStoreRun = async (label: 'status' | 'cold', ref: RunReference) => {
    const child = cli(label, 'status', '--ref-file', runReferenceFile,
      '--submission-ref-file', submissionReferenceFile, '--json');
    const saved = JSON.parse(child.stdout);
    assert.equal(saved.kind, 'local_saved_run_state');
    assert.deepEqual(saved.ref, ref);
    const submissionRef = JSON.parse(await readFile(join(root, submissionReferenceFile), 'utf8'));
    assert.deepEqual(saved.submissionRef, submissionRef);
    const state: RunState = saved.state;
    assert(state.control);
    assert.equal(saved.controlRevision, String(state.control.revision));
    return {pid: child.pid, state};
  };
  const sdk = (phase: 'submit' | 'approve-source' | 'approve' | 'cold-source-refusal' | 'cold' | 'refuse' | 'refuse-lookup' | 'approve-claim-cut' | 'approve-receipt-cut' |
    'reconcile' | 'reconciled-status' | 'waiting-review') =>
    run(phase, [
      ...(splitListing && selected.observeFirstFailure && phase === 'submit'
        ? ['--import', new URL('./project-file-store-split-failure-observer.mjs', import.meta.url).href] : []),
      '--input-type=module', '-e', sdkStorePhase, phase, directory, input, handoff, key,
      String(timeout), authored.format, String(authored.expectedWrites),
      ...(https ? [JSON.stringify(https)] : [])], options.consumer);
  if (refusedDestination !== undefined) {
    if (entry === 'sdk') {
      const initial = sdk('refuse');
      const cold = sdk('refuse-lookup');
      assert.notEqual(initial.pid, cold.pid);
      const refusal = JSON.parse(initial.stdout);
      assert.deepEqual(JSON.parse(cold.stdout), refusal);
      options.report.push({case: authored.name, entry, phase: 'protected-target-refusal',
        pids: [initial.pid, cold.pid], refusal});
    } else {
      run('refuse', cliArguments('run', basename(input), '--format', 'aql-json',
        '--stop-before', 'commit'), root, true);
    }
    assertProjectFileStoreNotAccepted(directory);
    assert.deepEqual(await readdir(destination), ['existing.txt']);
    assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
    return;
  }
  let startPid: number;
  let submitted: StorePhase;
  if (entry === 'cli') {
    const checked = JSON.parse(cli('check', 'check', '--json', '--format', authored.format,
      '--program-file', basename(input)).stdout);
    assert.equal(checked.outcome, 'completed');
    assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked));
    const reference = join(root, submissionReferenceFile);
    await writeFile(reference, cli('new-submission', 'new-submission', '--request-id',
      'project-file-store').stdout, {flag: 'wx'});
    const argumentsForRun = ['run', basename(input), '--format', sql ? 'sql' : 'aql-json',
      ...(lookupBeforeSourceReview ? ['--json'] : ['--stop-before', 'commit']),
      '--submission-ref-file', basename(reference), '--operation-attempt-id', 'project-file-store'];
    const started = initialFailureCode
      ? run('run', cliArguments(...argumentsForRun, '--json'), root, true)
      : cli('run', ...argumentsForRun);
    startPid = started.pid;
    const lookup = JSON.parse(cli('lookup', 'lookup-submission', '--submission-ref-file',
      basename(reference)).stdout);
    assert.equal(lookup.phase, 'ready');
    if (reviewResource) {
      assert.equal(started.status, 1);
      await writeFile(join(root, runReferenceFile), JSON.stringify(lookup.ref), {flag: 'wx'});
      const {state: saved} = await readRefusedStoreRun('status', lookup.ref);
      compareSavedStoreState(saved, JSON.parse(started.stdout));
      submitted = {ref: lookup.ref, state: saved};
    } else {
      let runId: string;
      if (initialRefusal) {
        assert.equal(started.status, 1);
        const state = JSON.parse(started.stdout);
        assert.equal(state.status, 'failed');
        assert.equal(state.control?.physical_stop, 'confirmed');
        assert.equal(state.result_available, false);
        assert.equal(state.terminal_error?.code, initialFailureCode);
        runId = state.run_id;
      } else if (lookupBeforeSourceReview) {
        runId = (JSON.parse(started.stdout) as RunState).run_id;
      } else {
        const line = started.stdout.split('\n').find(line => line.startsWith('Run: '));
        assert(line);
        runId = JSON.parse(line.slice(5));
      }
      submitted = {ref: lookup.ref, state: JSON.parse(cli('status', 'status', runId, '--json').stdout)};
      assert.equal(submitted.state.run_id, runId);
      if (reviewBoundary !== undefined) {
        const checkpoint = submitted.state.checkpoint;
        assert(checkpoint);
        const match = /^Stored Effect Preview requires ([0-9]+) bytes \(display limit 65536\)\. No changes are shown\.$/mu.exec(started.stdout);
        assert(match);
        const displayBytes = Number(match[1]);
        assert(Number.isSafeInteger(displayBytes) && displayBytes > 65_536);
        const lines = started.stdout.split('\n');
        assert(lines.includes('State: "waiting_checkpoint"'));
        assert(lines.includes('Checkpoint: ' + JSON.stringify(checkpoint.checkpoint_id)));
        assert(lines.includes('  Original CID: ' + JSON.stringify(checkpoint.checkpoint_cid)));
        assert.match(started.stdout, /reviewCheckpoint/u);
        assert.doesNotMatch(started.stdout, /^  Changes:|^    Row:|^      (?:Before|After):/mu);
        options.report.push({case: authored.name, entry, phase: 'waiting-preview-display',
          runId, checkpointCid: checkpoint.checkpoint_cid, displayBytes, displayLimitBytes: 65_536});
        console.log('ACTQL_FILE_STORE_REVIEW_BOUNDARY ' + JSON.stringify({
          entry, rows: reviewBoundary, phase: 'waiting-preview-display',
          displayBytes, displayLimitBytes: 65_536,
        }));
      }
    }
  } else {
    const started = sdk('submit');
    startPid = started.pid;
    submitted = JSON.parse(started.stdout);
    if (splitListing && selected.observeFirstFailure) {
      const observations = started.stderr.split('\n').filter(line => line.startsWith('STORE_FIRST_FAILURE '));
      assert.equal(observations.length, 1, 'The installed SDK failure observer must reach its original ABI');
      const observed = JSON.parse(observations[0].slice('STORE_FIRST_FAILURE '.length));
      assert.equal(observed.available, true, 'The installed SDK failure observer must resolve its original breakpoint');
      if (submitted.state.status === 'failed') {
        assert.equal(typeof observed.closedType, 'string', 'A failed split STORE must record the original closed error');
        if (observed.closedType === 'NativeLocalDirectFileEffectIssue.Host') {
          assert.equal(typeof observed.managedIssue, 'string', 'The Host failure must preserve its managed child');
        }
      }
    }
  }
  const {ref, state: waiting} = submitted;
  if (lookupBeforeSourceReview) {
    const observeAcquisition = () => {
      const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
      try {
        const modelLookupRows = database.prepare(`SELECT count(*) AS count FROM actql_records
          WHERE namespace IN ('client_lookup_activation_originals', 'client_lookup_page_originals')`).get()?.count;
        assert.equal(modelLookupRows, 0, 'A Model-free STORE must use the original Source receipt');
        const runs = database.prepare(`SELECT revision, json_extract(CAST(body AS TEXT), '$.source_progress') AS wire
          FROM actql_records WHERE namespace = 'client_runs' AND
          json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
          .all(ref.runDefinitionCid);
        assert.equal(runs.length, 1);
        const {wire, revision} = runs[0];
        assert(typeof revision === 'number' && Number.isSafeInteger(revision));
        const sources: unknown[][] | null = wire === null ? null : JSON.parse(String(wire));
        const models = database.prepare(`SELECT count(*) AS observed FROM actql_records
          WHERE namespace IN ('client_model_call_originals', 'client_model_call_settlements')`).get()?.observed;
        const writes = database.prepare(`SELECT count(*) AS observed FROM actql_records
          WHERE namespace = 'client_effect_row_receipt'`).get()?.observed;
        const custody = sources === null ? [] : readRunSourceCustody(database, ref.runDefinitionCid);
        assert.equal(custody.length, sources?.length ?? 0);
        return {revision, sources, custody, modelLookupRows, models, writes};
      } finally { database.close(); }
    };
    const before = observeAcquisition();
    options.report.push({case: authored.name, entry, phase: 'first-checkpoint', pid: startPid,
      runId: waiting.run_id, status: waiting.status, kind: waiting.checkpoint?.kind, ...before});
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.equal(waiting.control?.physical_stop, 'confirmed');
    assert.equal(waiting.checkpoint?.kind, 'read_access');
    const program = JSON.parse(authored.source) as {stages: {id: string; steps: object[]}[]};
    const earlierStage = program.stages.findIndex(stage => stage.id === 'earlier_review');
    const listingStage = program.stages.findIndex(stage => stage.id === 'listing');
    const lookupStage = program.stages.findIndex(stage => stage.id === 'lookup');
    const laterStage = program.stages.findIndex(stage => stage.id === 'save');
    assert(listingStage >= 0 && listingStage < lookupStage && lookupStage < laterStage);
    assert(twoSourceReviews ? earlierStage >= 0 && earlierStage < listingStage : earlierStage < 0);
    const lookupStep = program.stages[lookupStage].steps.findIndex(step => 'join' in step);
    assert(lookupStep >= 0);
    const coordinates = (sources: unknown[][]) => sources.map(source => source.slice(0, 3));
    const requiredSlots = (sources: unknown[][] | null) => {
      assert(sources, 'The same Run must already own the checked Source inventory');
      const listing = sources.filter(source => source[0] === listingStage && source[2] === null);
      const lookup = sources.filter(source => source[0] === lookupStage && source[2] === lookupStep);
      const later = sources.filter(source => source[0] === laterStage && source[2] === null);
      const earlier = sources.filter(source => source[0] === earlierStage && source[2] === null);
      assert.equal(earlier.length, twoSourceReviews ? 1 : 0);
      assert.equal(sources.length, twoSourceReviews ? 4 : 3);
      assert.equal(listing.length, 1, 'One original listing occurrence');
      assert.equal(lookup.length, 1, 'One original versioned Lookup occurrence');
      assert.equal(later.length, 1, 'One original delegated Direct occurrence');
      return {sources, earlier: earlier[0], listing: listing[0], lookup: lookup[0], later: later[0]};
    };
    const waitingSources = requiredSlots(before.sources);
    assert(waitingSources.sources.every(source => source.length === 4 && source[3] === 'not_started'));
    const requireReturnedCustody = (custody: ReturnType<typeof readRunSourceCustody>) => {
      for (const {holding, capacity} of custody) {
        assert.equal(holding, undefined);
        assert.equal(capacity, undefined);
      }
    };
    requireReturnedCustody(before.custody);
    assert.deepEqual([before.models, before.writes], [0, 0]);
    assert.deepEqual(await readdir(destination), ['existing.txt']);

    const approve = async (
      phase: 'approve-source' | 'approve',
      checkpoint: NonNullable<RunState['checkpoint']>,
      readDecision: 'approved' | 'rejected' = 'approved',
      nextReadCheckpoint: 'read_access' | 'effect_set' = 'effect_set',
    ) => {
      if (entry === 'cli') {
        const label = twoSourceReviews ? phase + '-' + checkpoint.checkpoint_id
          : phase === 'approve-source' ? 'approve-later-source' : 'approve-store';
        const args = cliArguments(
          readDecision === 'approved' ? 'approve' : 'reject', checkpoint.checkpoint_id,
          ...(readDecision === 'approved' ? ['--wait'] : []), '--json');
        const expectsRefusal = phase === 'approve-source' && sourceReviewCapacityRefusal;
        const child = run(label, args, root, expectsRefusal);
        if (expectsRefusal) assert.equal(child.status, 1);
        return {pid: child.pid, state: JSON.parse(child.stdout) as RunState};
      }
      await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id, checkpoint: checkpoint.checkpoint_id,
        checkpointCid: checkpoint.checkpoint_cid, checkpointKind: checkpoint.kind, readDecision, nextReadCheckpoint,
        capacityRefusal: phase === 'approve-source' && sourceReviewCapacityRefusal}));
      const child = sdk(phase);
      const answered: StorePhase = JSON.parse(child.stdout);
      assert.deepEqual(answered.ref, ref);
      return {pid: child.pid, state: answered.state};
    };
    if (entry === 'sdk') await rename(input, input + '.withheld');
    const approvalPids: number[] = [];
    let checkpoint = waiting.checkpoint;
    if (twoSourceReviews) {
      const firstReview = await approve('approve-source', checkpoint, 'approved', 'read_access');
      approvalPids.push(firstReview.pid);
      const pending = entry === 'cli'
        ? JSON.parse(cli('after-first-source-approval', 'status', waiting.run_id, '--json').stdout) as RunState
        : firstReview.state;
      assert.equal(pending.run_id, waiting.run_id);
      assert.equal(pending.status, 'waiting_checkpoint');
      assert.equal(pending.control?.physical_stop, 'confirmed');
      assert.equal(pending.checkpoint?.kind, 'read_access');
      assert.notEqual(pending.checkpoint.checkpoint_cid, checkpoint.checkpoint_cid);
      const held = observeAcquisition();
      const positions = requiredSlots(held.sources);
      assert(positions.sources.every(source => source[3] === 'not_started'));
      assert(positions.earlier);
      assert.deepEqual(positions.earlier.slice(4), [checkpoint.checkpoint_id, checkpoint.checkpoint_cid]);
      assert.equal(positions.listing.length, 4);
      assert.equal(positions.lookup.length, 4);
      assert.equal(positions.later.length, 4);
      requireReturnedCustody(held.custody);
      assert.deepEqual([held.modelLookupRows, held.models, held.writes], [0, 0]);
      checkpoint = pending.checkpoint;
    }
    const sourceReview = await approve('approve-source', checkpoint, twoSourceReviews?.secondDecision);
    const afterSource = entry === 'cli'
      ? JSON.parse(cli('after-source', 'status', waiting.run_id, '--json').stdout) as RunState
      : sourceReview.state;
    assert.equal(afterSource.run_id, waiting.run_id);
    if (sourceReviewCapacityRefusal) {
      assert.equal(afterSource.status, 'failed');
      assert.equal(afterSource.control?.physical_stop, 'confirmed');
      assert.equal(afterSource.result_available, false);
      assert.equal(afterSource.checkpoint, undefined);
      assert.equal(afterSource.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
      assert.equal(afterSource.terminal_error?.message, 'Saving the Effect review exceeded the Store capacity.');
      const stopped = observeAcquisition();
      const consumed = requiredSlots(stopped.sources);
      assert.deepEqual(coordinates(consumed.sources), coordinates(waitingSources.sources));
      for (const source of consumed.sources) {
        assert.equal(source[3], 'received');
        const ack = source.at(-1);
        assert(typeof ack === 'string' && /^[1-9][0-9]*$/u.test(ack));
        assert(BigInt(ack) > BigInt(before.revision) && BigInt(ack) <= BigInt(stopped.revision));
      }
      requireReturnedCustody(stopped.custody);
      assert.deepEqual([stopped.modelLookupRows, stopped.models, stopped.writes], [0, 0, 0]);
      const claim = observeProjectFileStoreClaim(directory, ref);
      assert.deepEqual([claim.dispatched, claim.applied, claim.receipts, claim.publications], [0, 0, 0, 0]);
      assert.equal(claim.lease, undefined);
      assert.deepEqual(await readdir(destination), ['existing.txt']);
      assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);

      const installed = JSON.parse(await readFile(join(configuration, 'run-installation.json'), 'utf8')).native.run;
      assert.equal(installed.store_objects, 8);
      if (entry === 'cli') await rename(input, input + '.withheld');
      for (const path of [join(sourceDirectory, authored.inputs[0].path), join(directory, 'query-source.json')]) {
        await rename(path, path + '.withheld');
      }
      await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id, capacityRefusal: true}));
      const cold = sdk('cold');
      const repeated: StorePhase = JSON.parse(cold.stdout);
      assert.deepEqual(repeated.ref, ref);
      compareSavedStoreState(repeated.state, afterSource);
      assert.equal(repeated.starts, 0);
      assert.deepEqual(observeAcquisition(), stopped);
      assert.deepEqual(observeProjectFileStoreClaim(directory, ref), claim);
      assert.deepEqual(await readdir(destination), ['existing.txt']);
      assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
      const pids = [startPid, sourceReview.pid, cold.pid];
      assert.equal(new Set(pids).size, pids.length);
      options.report.push({case: authored.name, entry, phase: 'store-object-capacity-refused', storeObjects: 8,
        runId: waiting.run_id, pids, reason: afterSource.terminal_error, physicalStop: 'confirmed',
        coldAddedStarts: 0, closed: true, ...stopped});
      return;
    }
    if (twoSourceReviews?.secondDecision === 'rejected') {
      assert.equal(afterSource.status, 'cancelled');
      assert.equal(afterSource.control?.physical_stop, 'confirmed');
      const stopped = observeAcquisition();
      assert(requiredSlots(stopped.sources).sources.every(source => source[3] === 'not_started'));
      requireReturnedCustody(stopped.custody);
      assert.deepEqual([stopped.modelLookupRows, stopped.models, stopped.writes], [0, 0]);
      assert.deepEqual(await readdir(destination), ['existing.txt']);
      assert.equal(new Set([startPid, ...approvalPids, sourceReview.pid]).size, 3);
      let coldPid: number;
      if (entry === 'sdk') {
        await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id, readDecision: 'rejected'}));
        const cold = sdk('cold-source-refusal');
        const repeated = JSON.parse(cold.stdout);
        assert.deepEqual(repeated.ref, ref);
        assert.deepEqual([repeated.state.run_id, repeated.state.status,
          repeated.state.control?.physical_stop, repeated.starts], [waiting.run_id, 'cancelled', 'confirmed', 0]);
        coldPid = cold.pid;
      } else {
        const cold = cli('cold-source-refusal', 'status', waiting.run_id, '--json');
        const repeated: RunState = JSON.parse(cold.stdout);
        assert.deepEqual([repeated.run_id, repeated.status, repeated.control?.physical_stop],
          [waiting.run_id, 'cancelled', 'confirmed']);
        coldPid = cold.pid;
      }
      const pids = [startPid, ...approvalPids, sourceReview.pid, coldPid];
      assert.equal(new Set(pids).size, pids.length);
      const afterCold = observeAcquisition();
      assert.deepEqual(afterCold, {...stopped, revision: afterCold.revision});
      options.report.push({case: authored.name, entry, transport: https ? 'https' : 'local', phase: 'second-source-refused',
        runId: waiting.run_id, pids, ...stopped});
      return;
    }
    assert.equal(afterSource.status, 'waiting_checkpoint');
    assert.equal(afterSource.checkpoint?.kind, 'effect_set');
    assert.notEqual(afterSource.checkpoint.checkpoint_cid, checkpoint.checkpoint_cid);
    const acquired = observeAcquisition();
    const acquiredSlots = requiredSlots(acquired.sources);
    assert.deepEqual(coordinates(acquiredSlots.sources), coordinates(waitingSources.sources));
    for (const source of acquiredSlots.sources) {
      assert.equal(source[3], 'received');
      const revision = source.at(-1);
      assert(typeof revision === 'string' && /^[1-9][0-9]*$/u.test(revision));
      assert(BigInt(revision) > BigInt(before.revision) && BigInt(revision) <= BigInt(acquired.revision));
    }
    const lookup = acquiredSlots.lookup;
    const ordinal = acquiredSlots.sources.indexOf(lookup);
    assert(ordinal >= 0);
    assert.equal(lookup.length, 5, 'The completed Model-free Lookup is recorded without a replay body');
    requireReturnedCustody(acquired.custody);
    assert.deepEqual([acquired.models, acquired.writes], [0, 0]);

    const effectReview = await approve('approve', afterSource.checkpoint);
    if (entry === 'sdk') {
      assert.deepEqual([effectReview.state.run_id, effectReview.state.status, effectReview.state.control?.physical_stop],
        [waiting.run_id, 'succeeded', 'confirmed']);
    }
    const stored = observeAcquisition();
    assert(stored.revision >= acquired.revision);
    assert.deepEqual(stored.sources, acquired.sources);
    assert.deepEqual([stored.models, stored.writes], [0, 1]);
    requireReturnedCustody(stored.custody);
    const expected = authored.expectedFiles[0];
    assert.deepEqual(await readdir(destination).then(files => files.sort()), ['existing.txt', expected.path].sort());
    assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
    const original = await observeFile(destination, expected.path);
    assert.equal(original.body, expected.body);
    await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id,
      checkpoint: afterSource.checkpoint.checkpoint_id}));
    if (entry === 'cli') await rename(input, input + '.withheld');
    for (const path of [join(sourceDirectory, expected.path), join(directory, 'query-source.json')]) {
      await rename(path, path + '.withheld');
    }
    const cold = sdk('cold');
    const readback = JSON.parse(cold.stdout);
    assert.deepEqual(readback.ref, ref);
    assert.equal(readback.state.run_id, waiting.run_id);
    assert.deepEqual([readback.state.status, readback.state.control?.physical_stop, readback.starts], ['succeeded', 'confirmed', 0]);
    assert.deepEqual(readback.rows, [{...authored.expectedProjection[0],
      contentCid: 'sha256:' + createHash('sha256').update(expected.body).digest('hex')}]);
    const reread = observeAcquisition();
    assert(reread.revision >= stored.revision);
    assert.deepEqual(reread, {...stored, revision: reread.revision});
    assert.deepEqual(await observeFile(destination, expected.path), original);
    const pids = [startPid, ...approvalPids, sourceReview.pid, effectReview.pid, cold.pid];
    assert.equal(new Set(pids).size, pids.length);
    options.report.push({case: authored.name, entry, transport: https ? 'https' : 'local', phase: 'cold', runId: waiting.run_id,
      approvalEntry: entry, submitPid: startPid, sourceApprovalPid: sourceReview.pid, effectApprovalPid: effectReview.pid,
      coldPid: cold.pid, coldAddedStarts: readback.starts, modelLookupRows: stored.modelLookupRows,
      lookupReceipt: {ordinal, ackRevision: lookup[4], heldBytes: 0, reservedObjects: 0},
      laterSourceReceipt: acquiredSlots.later, sourceReceiptRevisions: acquiredSlots.sources.map(source => source.at(-1)),
      modelCalls: stored.models, writes: stored.writes, rows: readback.rows});
    return;
  }
  if (initialFailureCode) {
    assert.equal(waiting.status, 'failed');
    assert.equal(waiting.control?.physical_stop, 'confirmed');
    assert.equal(waiting.result_available, false);
    assert.equal(waiting.terminal_error?.code, initialFailureCode);
    assert.equal(waiting.checkpoint, undefined);
    const reviewEvidence = () => {
      assert(reviewResource);
      const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
      try {
        const sources = assertProjectCsvSourcesHaveNoBodies(db, ref.runDefinitionCid);
        assert.equal(sources.length, reviewResource.authored.bodylessSourceCount);
        assert(sources.every(source => source[3] === 'received'));
        const unstarted = db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace IN " +
          "('effect_capture_custody', 'effect_preview_custody', 'client_effect_ledger_entries')").get();
        assert.equal(unstarted?.count, 0);
        return sources;
      } finally { db.close(); }
    };
    const sourceReceipts = reviewResource ? reviewEvidence() : undefined;
    if (reviewResource) {
      const axis = reviewResource.axis === 'retention' ? 'retained' : 'execution';
      assert.equal(waiting.terminal_error?.message, `Preparing the Effect exceeded the Run's ${axis} memory limit`);
    }
    const records = () => {
      const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
      try {
        return db.prepare("SELECT namespace, record_key, revision, body FROM actql_records WHERE " +
          "namespace IN ('client_runs', 'client_run_execution_decisions', 'client_effect_row_receipt', " +
          "'client_model_call_originals', 'client_model_call_settlements', 'committed_result', 'public_index') " +
          "ORDER BY namespace, record_key").all();
      } finally { db.close(); }
    };
    const pending = observeProjectFileStoreClaim(directory, ref);
    assert.equal(pending.runId, waiting.run_id);
    assert.deepEqual([pending.dispatched, pending.applied, pending.receipts, pending.publications], [0, 0, 0, 0]);
    assert.equal(pending.resolution, null);
    assert.equal(pending.lease, undefined);
    const before = records();
    assert.equal(before.filter(record => record.namespace === 'client_runs').length, 1);
    assert(before.every(record => record.namespace === 'client_runs' || record.namespace === 'client_run_execution_decisions'));
    await rename(input, input + '.withheld');
    const submissionRef = reviewResource && entry === 'sdk' ? submitted.submissionRef : undefined;
    if (reviewResource && entry === 'sdk') assert(submissionRef);
    await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id, capacityRefusal: true, submissionRef}), {flag: 'wx'});
    if (reviewResource) {
      for (const file of authored.inputs) {
        await rename(join(sourceDirectory, file.path), join(root, file.path + '.withheld'));
      }
    }
    if (entry === 'cli' && reviewResource) {
      const cold = await readRefusedStoreRun('cold', ref);
      assert.notEqual(cold.pid, startPid);
      compareSavedStoreState(cold.state, waiting);
    } else {
      const cold = entry === 'cli' ? cli('cold', 'status', waiting.run_id, '--json') : sdk('cold');
      assert.notEqual(cold.pid, startPid);
      const observation = JSON.parse(cold.stdout);
      compareSavedStoreState(entry === 'cli' ? observation : observation.state, waiting);
      if (entry === 'sdk') {
        assert.equal(observation.starts, 0);
        assert.deepEqual(observation.ref, ref);
      }
    }
    assert.deepEqual(records(), before);
    if (reviewResource) assert.deepEqual(reviewEvidence(), sourceReceipts);
    assert.deepEqual(observeProjectFileStoreClaim(directory, ref), pending);
    assert.deepEqual(await readdir(destination), ['existing.txt']);
    assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
    options.report.push({case: authored.name, entry, runId: waiting.run_id,
      boundary: reviewResource?.axis ?? initialRefusal,
      ...(reviewResource ? {requestMemory, sourceReceipts} : {}),
      physicalStop: 'confirmed', coldAddedStarts: 0, writes: 0, ref, terminal: waiting});
    return;
  }
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert(waiting.checkpoint);
  assert.equal(waiting.checkpoint.kind, 'effect_set');
  if ('expectedPhysicalStop' in authored) assert.equal(waiting.control?.physical_stop, authored.expectedPhysicalStop);
  assert.deepEqual(await readdir(destination), ['existing.txt']);
  assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
  assertCombinedProjectFileStore(directory);
  if (wideEnvironment) {
    const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      // Each fresh installation contains exactly one material packet. Check
      // the real stored Check Environment rather than the configuration size.
      const chunks = db.prepare(`SELECT body FROM actql_records
        WHERE namespace = 'client_task_run_materials' ORDER BY record_key`).all();
      const wire = Buffer.concat(chunks.map(({body}) => {
        assert(body instanceof Uint8Array);
        return body;
      })).toString('utf8');
      const material = JSON.parse(wire);
      const environmentBytes = Buffer.byteLength(material.check_environment);
      assert(environmentBytes > 65_536, `Check Environment was only ${environmentBytes} bytes`);
      options.report.push({case: authored.name, entry, runId: waiting.run_id,
        phase: 'original-effect-materials', environmentBytes});
    } finally {
      db.close();
    }
  }
  const readBodylessSourceReceipts = () => {
    if (!('bodylessSourceCount' in authored)) return;
    const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const positions = assertProjectCsvSourcesHaveNoBodies(database, ref.runDefinitionCid);
      assert.equal(positions.length, authored.bodylessSourceCount);
      assert(positions.every(position => position[3] === 'received'));
      return positions;
    } finally {database.close();}
  };
  const originalBodylessSourceReceipts = readBodylessSourceReceipts();
  const attempts = observeProjectFileStoreAttempts(directory, ref);
  assert.deepEqual(attempts.sources.map(source => source.contentCid).sort(),
    ('capturedContents' in authored ? authored.capturedContents : authored.inputs).map(file => 'sha256:' + createHash('sha256').update(file.body).digest('hex')).sort());
  if ('derivedContents' in authored) {
    assert.deepEqual(observeProjectFileStoreGeneratedContent(directory, ref),
      authored.derivedContents.map(file => 'sha256:' + createHash('sha256').update(file.body).digest('hex')).sort());
  }
  const beforeApproval = await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true});
  if (capacityBoundary === 'exact') {
    const [privateBytes, ...otherPayloads] = observeProjectFileStoreSealedPayloadBytes(directory);
    assert.equal(otherPayloads.length, 0);
    assert(Number.isSafeInteger(privateBytes) && privateBytes > 0);
  }
  if (listingCapacityRefusal) {
    assert(resultBytes !== undefined);
    const [sealedBytes, ...otherPayloads] = observeProjectFileStoreSealedPayloadBytes(directory);
    assert.equal(otherPayloads.length, 0);
    assert(Number.isSafeInteger(sealedBytes) && sealedBytes > resultBytes);
    const run = JSON.parse(await readFile(join(configuration, 'run-installation.json'), 'utf8')).native.run;
    const read = JSON.parse(await readFile(join(configuration, 'read-installation.json'), 'utf8')).native.result_read;
    assert.equal(run.result_payload_bytes, resultBytes);
    assert.equal(read.max_bytes, resultBytes);
    options.report.push({case: authored.name, entry, runId: waiting.run_id, phase: 'publication-capacity',
      sealedBytes, publicationLimitBytes: resultBytes});
  }
  options.report.push({case: authored.name, entry, runId: waiting.run_id, phase: 'before-approval',
    acquisitions: attempts.sources.length, executionAttempts: attempts.execution.length,
    physicalStarts: attempts.physicalStarts, observedStarts: submitted.starts,
    writerAttempts: beforeApproval.snapshot.dispatch.length});
  await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id,
    checkpoint: waiting.checkpoint.checkpoint_id, conflict,
    ...(capacityBoundary ? {capacityRefusal} : {})}), {flag: 'wx'});
  await rename(input, input + '.withheld');
  for (const file of authored.inputs) {
    await rename(join(sourceDirectory, file.path), join(root, file.path + '.withheld'));
  }
  if (reviewBoundary !== undefined) {
    const reopened = sdk('waiting-review');
    assert.notEqual(reopened.pid, startPid);
    const observation = JSON.parse(reopened.stdout);
    assert.deepEqual(observation.ref, ref);
    compareSavedStoreState(observation.state, waiting);
    assert.equal(observation.state.checkpoint.checkpoint_id, waiting.checkpoint.checkpoint_id);
    assert.equal(observation.state.checkpoint.checkpoint_cid, waiting.checkpoint.checkpoint_cid);
    assert.equal(observation.starts, 0);
    assert.equal(observation.reviewRows, authored.expectedWrites);
    assert.deepEqual(observeProjectFileStoreAttempts(directory, ref), attempts);
    assert.deepEqual(await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true}),
      beforeApproval);
    assert.deepEqual(await readdir(destination), ['existing.txt']);
    options.report.push({case: authored.name, entry, phase: 'waiting-review', runId: waiting.run_id,
      ref, pid: reopened.pid, rows: observation.reviewRows, reviewCid: observation.reviewCid,
      reviewBytes: observation.reviewBytes, additionalStarts: observation.starts, writes: 0});
    console.log('ACTQL_FILE_STORE_REVIEW_BOUNDARY ' + JSON.stringify({
      entry, rows: observation.reviewRows, phase: 'waiting-review', status: observation.state.status,
      reviewBytes: observation.reviewBytes, additionalStarts: observation.starts, writes: 0,
    }));
  }
  if (entry === 'cli' && authored.name === one.name) {
    const refused = run('approve-unregistered-reviewer',
      cliArguments('approve', waiting.checkpoint.checkpoint_id,
        '--signer', 'unregistered-store-reviewer'), root, true);
    assert.match(refused.stderr, /LocalConfiguredCheckpointSignerUnavailable/u);
    const pending: RunState = JSON.parse(cli('status-after-refused-signature',
      'status', waiting.run_id, '--json').stdout);
    compareSavedStoreState(pending, waiting);
    assert.deepEqual(pending.checkpoint, waiting.checkpoint);
    assert.deepEqual(observeProjectFileStoreAttempts(directory, ref), attempts);
    await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true});
    assert.deepEqual(await readdir(destination), ['existing.txt']);
    assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
  }
  const expected = authored.expectedFiles;
  const conflicted = conflict ? expected[0].path : undefined;
  if (conflicted) await writeFile(join(destination, conflicted), 'competing bytes\n', {flag: 'wx'});
  const beforeConflict = conflicted ? await observeFile(destination, conflicted) : undefined;
  let interruptedPid: number | undefined;
  let claimedRevision: number | undefined;
  let nativeClaim: Awaited<ReturnType<typeof cutNativeStoreApproval>> | undefined;
  let savedRecoveryClaim: ReturnType<typeof observeProjectFileStoreClaim> | undefined;
  let committedBeforeReopen: Awaited<ReturnType<typeof observeProjectFileStoreLedger>> | undefined;
  let filesBeforeReopen: Awaited<ReturnType<typeof observeFile>>[] | undefined;
  if (claimCut || receiptCut) {
    let expires: number;
    if (entry === 'cli') {
      nativeClaim = await cutNativeStoreApproval(join(options.platformPackage, 'bin/actql-native-client'),
        cliArguments('approve', waiting.checkpoint.checkpoint_id, '--wait', '--json').slice(1),
        root, env, directory, ref, timeout, receiptCut ? expected.length : 0);
      interruptedPid = nativeClaim.pid;
      assert.equal(nativeClaim.runId, waiting.run_id);
      assert.equal(nativeClaim.lease.generation, 1);
      assert(nativeClaim.resolution);
      const live = cli('claim-cut-live', 'status', waiting.run_id, '--json');
      const observed: RunState = JSON.parse(live.stdout);
      assert.notEqual(live.pid, interruptedPid);
      assert.equal(observed.run_id, waiting.run_id);
      assert.equal(observed.status, 'resuming');
      const {pid: _pid, ...claim} = nativeClaim;
      assert.deepEqual(observeProjectFileStoreClaim(directory, ref), claim);
      expires = nativeClaim.lease.expires;
      assert(expires > Date.now());
    } else {
      // Exit after the actual SDK Store COMMIT and before its caller can receive the claim.
      const cut = sdk(receiptCut ? 'approve-receipt-cut' : 'approve-claim-cut');
      interruptedPid = cut.pid;
      const claimed = JSON.parse(cut.stdout);
      claimedRevision = claimed.revision;
      assert.equal(claimed.runId, waiting.run_id);
      assert.deepEqual(claimed.ref, ref);
      assert(Number.isSafeInteger(claimed.generation) && claimed.generation > 0);
      assert.equal(claimed.entered, receiptCut ? 2 * expected.length : 0);
      assert.equal(claimed.receipts, receiptCut ? 2 * expected.length : 0);
      assert.equal(claimed.starts, 0);
      expires = claimed.expires;
    }
    if (receiptCut) {
      committedBeforeReopen = await observeProjectFileStoreLedger(directory, expected);
      filesBeforeReopen = await Promise.all(expected.map(file => observeFile(destination, file.path)));
    } else {
      await observeProjectFileStoreLedger(directory, expected, {beforeApproval: true});
      assert.deepEqual(await readdir(destination), ['existing.txt']);
    }
    await wait(Math.max(0, expires - Date.now()) + 1);
    if (recovery) {
      const saved = observeProjectFileStoreClaim(directory, ref);
      assert.equal(saved.runId, waiting.run_id);
      assert.equal(saved.lease?.state, 'claimed');
      assert(saved.resolution);
      assert.equal(saved.revision, nativeClaim?.revision ?? claimedRevision);
      assert.equal(saved.dispatched, receiptCut ? 2 * expected.length : 0);
      assert.equal(saved.receipts, receiptCut ? 3 * expected.length : 0);
      assert.equal(saved.applied, receiptCut ? expected.length : 0);
      assert.equal(saved.rowReceipts, receiptCut ? expected.length : 0);
      assert.equal(saved.publications, 0);
      assert(Date.now() > expires);
      assert.deepEqual(observeProjectFileStoreAttempts(directory, ref), attempts);
      savedRecoveryClaim = saved;
      options.report.push({case: authored.name, entry, runId: waiting.run_id,
        phase: 'recovery-cut', cut: recovery.cut, reconcileEntry: resumeEntry, pid: interruptedPid,
        revision: saved.revision, generation: saved.lease.generation, writes: receiptCut ? expected.length : 0,
        receipts: receiptCut ? expected.length : 0});
    }
  }
  let approved: ReturnType<typeof run>;
  try {
    approved = claimCut || receiptCut
      ? (resumeEntry === 'cli' ? cli('reconcile', 'reconcile', waiting.run_id) : sdk('reconcile'))
      : (entry === 'cli'
        ? cli('approve', 'approve', waiting.checkpoint.checkpoint_id, '--wait', '--json') : sdk('approve'));
  } catch (issue) {
    // Keep the first public failure. Reading the existing Journal after the
    // child exits can still establish whether approval saved a claim or wrote.
    const phase = {case: authored.name, entry, runId: waiting.run_id, phase: 'approval-process-failed'};
    try {
      const claim = observeProjectFileStoreClaim(directory, ref);
      assert.equal(claim.runId, waiting.run_id);
      const saved = observeProjectFileStoreAttempts(directory, ref);
      options.report.push({...phase, revision: claim.revision, resolutionSaved: Boolean(claim.resolution),
        lease: claim.lease && {state: claim.lease.state, generation: claim.lease.generation},
        writerAttempts: claim.dispatched, receiptRecords: claim.receipts,
        ...projectFileStoreAttemptDelta(attempts, saved)});
    } catch {
      options.report.push({...phase, savedProgress: 'unavailable'});
    }
    throw issue;
  }
  const approval = JSON.parse(approved.stdout);
  const answered: RunState = resumeEntry === 'cli' ? approval : approval.state;
  let terminal = answered;
  let availabilityPid: number | undefined;
  if (recovery) {
    assert.equal(answered.run_id, waiting.run_id);
    assert.equal(answered.status, 'succeeded');
    assert.equal(answered.control?.physical_stop, 'confirmed');
    // The reconciliation result is the settlement observation. Both public
    // entries then read current Result availability before the cold replay.
    const status = resumeEntry === 'cli'
      ? cli('reconciled-status', 'status', waiting.run_id, '--json') : sdk('reconciled-status');
    availabilityPid = status.pid;
    const observed = JSON.parse(status.stdout);
    terminal = resumeEntry === 'cli' ? observed : observed.state;
    if (resumeEntry === 'sdk') {
      assert.deepEqual(observed.ref, ref);
      assert.equal(observed.starts, 0);
    }
    assert.equal(terminal.status, answered.status);
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.result_available, true);
    assert.equal(terminal.revision, answered.revision + (answered.result_available ? 0 : 1));
  }
  assert.equal(terminal.run_id, waiting.run_id);
  if (resumeEntry === 'sdk') assert.equal(approval.starts, 0);
  const approvedAttempts = observeProjectFileStoreAttempts(directory, ref);
  const afterApproval = projectFileStoreAttemptDelta(attempts, approvedAttempts);
  options.report.push({case: authored.name, entry, runId: waiting.run_id, phase: 'after-approval',
    ...afterApproval, observedStarts: resumeEntry === 'sdk' ? approval.starts : undefined});
  assert.deepEqual(approvedAttempts, attempts, 'Approval must reuse the original Source and execution attempts');
  assert.deepEqual(readBodylessSourceReceipts(), originalBodylessSourceReceipts);
  const observeColdAttempts = (observedStarts?: number) => {
    const coldAttempts = observeProjectFileStoreAttempts(directory, ref);
    const afterCold = projectFileStoreAttemptDelta(approvedAttempts, coldAttempts);
    options.report.push({case: authored.name, entry, runId: waiting.run_id, phase: 'after-cold-read',
      ...afterCold, observedStarts});
    assert.deepEqual(coldAttempts, approvedAttempts, 'A cold read must reuse the original Source and execution attempts');
    return afterApproval.additionalAttempts + afterCold.additionalAttempts;
  };
  if (capacityRefusal) {
    const refusedLedger = await observeProjectFileStoreLedger(directory, expected, {beforeApproval: true});
    const cold = entry === 'cli' ? cli('cold', 'status', waiting.run_id, '--json') : sdk('cold');
    const observed = JSON.parse(cold.stdout);
    if (entry === 'cli') {
      const lookup = JSON.parse(cli('cold-lookup', 'lookup-submission',
        '--submission-ref-file', 'submission.json').stdout);
      assert.equal(lookup.phase, 'ready');
      assert.deepEqual(lookup.ref, ref);
    } else {
      assert.deepEqual(observed.ref, ref);
      assert.equal(observed.starts, 0);
    }
    assert.equal(terminal.status, 'failed');
    assert.equal(terminal.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.result_available, false);
    assert.equal(new Set([startPid, approved.pid, cold.pid]).size, 3);
    if (claimedRevision !== undefined) {
      assert.equal(new Set([startPid, interruptedPid, approved.pid, cold.pid]).size, 4);
      assert(terminal.revision > claimedRevision);
    }
    if (nativeClaim) {
      assert.equal(new Set([startPid, interruptedPid, approved.pid, cold.pid]).size, 4);
      const ended = observeProjectFileStoreClaim(directory, ref);
      assert.equal(ended.runId, nativeClaim.runId);
      assert.equal(ended.resolution, nativeClaim.resolution);
      assert(ended.lease);
      assert.equal(ended.lease.state, 'completed');
      assert.equal(ended.lease.generation, nativeClaim.lease.generation + 1);
      assert(ended.revision > nativeClaim.revision);
      assert.equal(ended.dispatched, 0);
      assert.equal(ended.receipts, 0);
      claimedRevision = nativeClaim.revision;
    }
    compareSavedStoreState(entry === 'cli' ? observed : observed.state, terminal);
    const coldLedger = await observeProjectFileStoreLedger(directory, expected, {beforeApproval: true});
    assert.deepEqual(coldLedger, refusedLedger);
    const additionalAttempts = observeColdAttempts(entry === 'sdk' ? observed.starts : undefined);
    assert.deepEqual(await readdir(destination), ['existing.txt']);
    assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
    options.report.push({case: authored.name, entry, publicationCapacityCase: capacityBoundary,
      resultBytes, ref, runId: terminal.run_id,
      terminal, ...(interruptedPid ? {interruptedPid, claimedRevision} : {}),
      successfulStores: refusedLedger.successfulStores,
      writerAttempts: refusedLedger.snapshot.dispatch.length,
      acknowledgments: refusedLedger.snapshot.acknowledgments.length,
      receipts: refusedLedger.snapshot.receipts.length,
      additionalWrites: coldLedger.snapshot.dispatch.length - refusedLedger.snapshot.dispatch.length,
      additionalAttempts});
    return;
  }
  assert.equal(terminal.status, conflict ? 'failed' : 'succeeded', JSON.stringify(terminal));
  if ('expectedPhysicalStop' in authored) {
    assert.equal(terminal.control?.physical_stop, authored.expectedPhysicalStop);
  } else if ('expectedTerminalStop' in authored) {
    assert.equal(terminal.control?.physical_stop, authored.expectedTerminalStop);
  } else if (usesSplitListing || recovery || capacityBoundary === 'exact') {
    assert.equal(terminal.control?.physical_stop, 'confirmed');
  }
  if (capacityBoundary === 'exact') {
    assert.deepEqual(observeProjectFileStoreSealedPayloadBytes(directory), [resultBytes],
      'The acknowledged terminal approval returns its private payload allocation before delivery');
  }
  const ledger = await observeProjectFileStoreLedger(directory, expected, {conflict});
  assert.equal(ledger.successfulStores, conflict ? 0 : authored.expectedWrites);
  assert.equal(ledger.memberPreviews, authored.expectedDefinitions);
  const applied = await Promise.all(expected.map(file => observeFile(destination, file.path)));
  if (committedBeforeReopen) {
    assert.deepEqual(ledger, committedBeforeReopen);
    assert.deepEqual(applied, filesBeforeReopen);
  }
  for (const [index, file] of expected.entries()) {
    if (conflict) {
      assert.deepEqual(applied[index], beforeConflict);
      continue;
    }
    assert.equal(applied[index].body, file.body);
    const receipt = ledger.receipts.find(receipt => receipt.path === file.path);
    assert(receipt);
    assert.deepEqual(applied[index].generation, receipt.acknowledgment.replacement_generation);
  }
  const originalSources = declaredSource ? readCommittedRunSourceEvidence(directory, ref.runDefinitionCid,
    authored.inputs.map(file => join(sourceDirectory, file.path))) : undefined;
  if (originalSources) {
    assert.equal(originalSources.length, authored.inputs.length);
    assert.equal(new Set(originalSources.map(evidence => evidence.source_ref)).size, authored.inputs.length);
  }
  const cold = entry === 'cli' ? cli('cold', 'status', waiting.run_id, '--json') : sdk('cold');
  if (recovery) {
    assert(interruptedPid);
    assert(availabilityPid);
    assert.equal(new Set([startPid, interruptedPid, approved.pid, availabilityPid, cold.pid]).size, 5);
    assert(savedRecoveryClaim);
    assert(terminal.revision > savedRecoveryClaim.revision);
    const completed = observeProjectFileStoreClaim(directory, ref);
    assert.equal(completed.runId, savedRecoveryClaim.runId);
    assert.equal(completed.resolution, savedRecoveryClaim.resolution);
  } else {
    assert.equal(new Set([startPid, approved.pid, cold.pid]).size, 3);
  }
  let rows: StorePhase['rows'];
  let coldObservedStarts: number | undefined;
  if (entry === 'cli') {
    const observed: RunState = JSON.parse(cold.stdout);
    compareSavedStoreState(observed, terminal);
    if (!conflict) {
      // approve --wait returns the verified Result before a cold observer.
      assert.equal(terminal.result_available, true);
      assert.deepEqual(terminal.next_action, {kind: 'read_result', results: [authored.resultName]});
      assert.equal(terminal.result_availability?.answer?.state, 'available');
      assert.equal(terminal.result_availability?.answer?.reason, 'confirmed_present');
      const reread = cli('cold-confirmed', 'status', waiting.run_id, '--json');
      assert.notEqual(reread.pid, cold.pid);
      compareSavedStoreState(JSON.parse(reread.stdout), observed);
    }
    const lookup = JSON.parse(cli('cold-lookup', 'lookup-submission',
      '--submission-ref-file', 'submission.json').stdout);
    assert.equal(lookup.phase, 'ready');
    assert.deepEqual(lookup.ref, ref);
    if (!conflict) {
      const result = cli('cold-result', 'result', waiting.run_id, '--result',
        authored.resultName, '--format', 'jsonl');
      rows = result.stdout.trimEnd().split('\n').map(line => {
        const row = JSON.parse(line);
        const contentCid = row.content.metadata.content_cid;
        return 'path' in row
          ? {path: row.path, contentCid, size_bytes: Number(row.size_bytes)}
          : {name: row.name, contentCid, size_bytes: row.size_bytes, row_count: row.row_count};
      });
      if (rows.length > 1) rows.sort((left, right) => {
        assert('path' in left && 'path' in right);
        return left.path.localeCompare(right.path);
      });
    }
  } else {
    const saved: StorePhase = JSON.parse(cold.stdout);
    assert.deepEqual(saved.ref, ref);
    compareSavedStoreState(saved.state, terminal);
    if (resumeEntry === 'sdk') assert.deepEqual(saved.rows, approval.rows);
    assert.equal(saved.starts, 0);
    coldObservedStarts = saved.starts;
    rows = saved.rows;
  }
  if (conflict) {
    assert.equal(rows, undefined);
  } else {
    assert(rows);
    assert.deepEqual(rows.map(({contentCid, ...row}) => {
      const receipt = 'path' in row ? ledger.receipts.find(value => value.path === row.path) : ledger.receipts[0];
      assert(receipt);
      assert.equal(contentCid, receipt.acknowledgment.content_cid);
      return row;
    }), authored.expectedProjection);
  }
  assert.deepEqual(await observeProjectFileStoreLedger(directory, expected, {conflict}), ledger);
  if (originalSources) assert.deepEqual(readCommittedRunSourceEvidence(directory, ref.runDefinitionCid,
    authored.inputs.map(file => join(sourceDirectory, file.path))), originalSources);
  const additionalAttempts = observeColdAttempts(coldObservedStarts);
  assert.deepEqual(await Promise.all(expected.map(file => observeFile(destination, file.path))), applied);
  assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
  if (capacityBoundary === 'exact') {
    assert.deepEqual(observeProjectFileStoreSealedPayloadBytes(directory), [resultBytes],
      'A cold delivery keeps the original published payload and creates no private replacement');
  }
  assert.deepEqual(readBodylessSourceReceipts(), originalBodylessSourceReceipts);
  options.report.push({case: authored.name, entry, ref, runId: terminal.run_id,
    ...(originalBodylessSourceReceipts ? {sourceReceipts: originalBodylessSourceReceipts} : {}),
    ...(capacityBoundary ? {publicationCapacityCase: capacityBoundary, resultBytes} : {}),
    ...(usesSplitListing ? {resultRows: rows?.length} : {}),
    ...('expectedPhysicalStop' in authored || 'expectedTerminalStop' in authored ? {physicalStop: terminal.control?.physical_stop, startPid,
      approvePid: approved.pid, coldPid: cold.pid, rows} : {}),
    ...(recovery ? {recoveryCut: recovery.cut, reconcileEntry: resumeEntry,
      cutPid: interruptedPid, reconcilePid: approved.pid, coldPid: cold.pid,
      terminal, reconcileWrites: receiptCut ? 0 : ledger.successfulStores} : {}),
    ...(originalSources ? {sourceEvidenceCids: originalSources.map(evidence => evidence.source_evidence_cid)} : {}),
    successfulStores: ledger.successfulStores, additionalWrites: 0, additionalAttempts});
  if (reviewBoundary !== undefined) {
    console.log('ACTQL_FILE_STORE_REVIEW_BOUNDARY ' + JSON.stringify({
      entry, rows: rows?.length, phase: 'cold', status: terminal.status,
      physicalStop: terminal.control?.physical_stop,
      writes: ledger.successfulStores, additionalWrites: 0, additionalAttempts,
    }));
  }
}
