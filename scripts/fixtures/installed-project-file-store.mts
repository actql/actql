import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {setTimeout as wait} from 'node:timers/promises';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, readdir, readFile, rename, stat, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import type {RunReference, RunState} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {
  residentSourceFixturePermission as permission, writeFiniteValuesOperatorFixture,
} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest, nativeSourceResultStore}
  from './native-local-adoption.mjs';
import {
  projectFileStoreEmptyContent, projectFileStoreInventoryAcceptance,
  projectFileStoreMember1, projectFileStoreMembers2, projectFileStoreMembers17, projectFileStoreQueryCapture,
  projectFileStoreRows101,
} from './project-file-store-inventory-cases.mjs';
import {
  assertCombinedProjectFileStore, assertProjectFileStoreNotAccepted,
  observeProjectFileStoreAttempts, observeProjectFileStoreClaim, observeProjectFileStoreLedger,
  observeProjectFileStoreSealedPayloadBytes,
} from './project-file-store-ledger-observation.mjs';
import {observeProjectEffectDependencies} from './project-effect-dependency-observation.mjs';

const sdkStorePhase = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {writeSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {connect, signCheckpointAnswer} from '@actql/node';

const [phase, directory, input, handoff, key, timeout, capacityCase, format] = process.argv.slice(1);
const listing = format === 'sql';
let starts = 0;
let cutRef;
if (phase === 'approve-claim-cut') {
  const exec = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const returned = exec.call(this, sql);
    if (sql !== 'COMMIT' || !cutRef || !this.prepare(
        "SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get()) return returned;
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
    assert.equal(entered, 0);
    assert.equal(receipts, 0);
    assert.equal(starts, 0);
    assert(Number(lease.lease_expires_ms) > Date.now());
    writeSync(1, JSON.stringify({runId: JSON.parse(run.run_definition).run_id,
      ref: cutRef, generation: Number(lease.generation), revision: Number(row.revision),
      expires: Number(lease.lease_expires_ms), dispatched: entered, receipts, starts}) + '\n');
    process.exit(0);
  };
}
const client = await connect({mode: 'local', durability: 'durable', installation: {directory,
  ...(capacityCase || listing ? {authorization: {observe(event) {
    if (event === 'physical_start_reserved') starts++;
  }}} : {}),
}});
let answer;
let primary;
try {
  if (phase === 'submit' || phase === 'refuse') {
    const text = await readFile(input, 'utf8');
    const program = listing ? text : JSON.parse(text);
    const checked = await client.check(program, listing
      ? {kind: 'text', format: 'sql', scope: 'bound_input'}
      : {kind: 'program', scope: 'bound_input'});
    assert.equal(checked.outcome, 'completed');
    const submissionRef = client.newSubmission({nonce: 'project-file-store'});
    if (phase === 'refuse') {
      assert.equal(checked.report.verdict, 'undetermined');
      assert.deepEqual(checked.report.coverage, {limits: [{code: 'implementation_limit'}],
        unresolved: [{boundary: 'source_resolution', reason: 'unresolved_protected'}]});
      await assert.rejects(client.start(program, {submissionRef}), {code: 'SubmissionUnknown'});
      answer = {verdict: checked.report.verdict};
    } else {
      assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked));
      const run = await (listing ? client.startSource(program, {format: 'sql', submissionRef})
        : client.start(program, {submissionRef}));
      const state = await run.wait({signal: AbortSignal.timeout(Number(timeout))});
      answer = {ref: run.ref, state};
    }
  } else {
    await assert.rejects(readFile(input), {code: 'ENOENT'});
    const {ref, runId, checkpoint, conflict, capacityRefusal} = JSON.parse(await readFile(handoff, 'utf8'));
    const run = await client.attach(ref);
    assert.equal((await run.status()).run_id, runId);
    if (phase === 'approve' || phase === 'approve-claim-cut') {
      const {items} = await client.checkpoints({checkpointId: checkpoint});
      assert.equal(items.length, 1);
      const signingKey = createPrivateKey(await readFile(key));
      const signed = await signCheckpointAnswer(items[0], 'approved', {
        keyId: 'file-store-key', reviewerId: 'file-store-reviewer',
        authorityScopeCid: ref.authorityScopeCid, sign: bytes => sign(null, bytes, signingKey),
      });
      if (phase === 'approve-claim-cut') cutRef = ref;
      const response = await client.resolveCheckpoints([signed]);
      assert.notEqual(phase, 'approve-claim-cut', 'Expected the actual claim COMMIT before returning');
      assert.deepEqual(response.results.map(result => [result.status, result.decision]), [['committed', 'approved']]);
    }
    const signal = AbortSignal.timeout(Number(timeout));
    const state = phase === 'reconcile' ? await run.reconcile({signal}) : await run.wait({signal});
    assert.equal(state.status, conflict || capacityRefusal ? 'failed' : 'succeeded', JSON.stringify(state));
    assert.equal(state.run_id, runId);
    const rows = conflict || capacityRefusal ? undefined : (await run.result('answer').all()).map(({name, path, content, size_bytes, row_count}) => ({
      ...(listing ? {path} : {name, row_count: Number(row_count)}),
      contentCid: content.metadata.content_cid, size_bytes: Number(size_bytes),
    }));
    if (listing) rows?.sort((left, right) => left.path.localeCompare(right.path));
    answer = {ref: run.ref, state, rows, ...(capacityCase || listing ? {starts} : {})};
  }
} catch (issue) {
  primary = issue;
  throw issue;
} finally {
  try {
    await client.close();
  } catch (issue) {
    if (primary !== undefined) throw new AggregateError([primary, issue], 'Local STORE execution and close');
    throw issue;
  }
}
console.log(JSON.stringify(answer));
`;

type StorePhase = {
  ref: RunReference;
  state: RunState;
  starts?: number;
  rows?: ({contentCid: string; size_bytes: number} &
    ({name: string; row_count: number} | {path: string}))[];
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

async function cutNativeStoreClaim(executable: string, args: string[], cwd: string, env: NodeJS.ProcessEnv,
  directory: string, ref: RunReference, timeout: number) {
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
        if (saved.lease?.state === 'claimed' && saved.lease.expires > Date.now() &&
          saved.dispatched === 0 && saved.receipts === 0 && child.kill('SIGKILL')) {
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
  assert(cut?.lease, 'The Native CLI must stop after the original empty claim COMMIT');
  assert.equal(signal, 'SIGKILL');
  assert(child.pid);
  assert.deepEqual(observeProjectFileStoreClaim(directory, ref), cut);
  return {pid: child.pid, ...cut, lease: cut.lease};
}

type FixtureOptions = {
  root: string;
  entry: 'cli' | 'sdk';
  platformPackage: string;
  writeAuthorized: boolean;
  resultBytes?: number;
  sourceFiles?: ReadonlyArray<{path: string; body: string}>;
  artifact: Parameters<typeof writeFiniteValuesOperatorFixture>[0]['artifact'];
};

async function prepareInstalledStore({root, entry, artifact, platformPackage, writeAuthorized, resultBytes, sourceFiles}: FixtureOptions) {
  const directory = join(root, 'installation');
  const home = join(root, 'home');
  const operator = join(home, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  const configuration = await writeFiniteValuesOperatorFixture({
    artifactDirectory: platformPackage, artifact, directory, resultName: 'answer', resultBytes,
    requestMemory: {retainedBytes: projectFileStoreInventoryAcceptance.budgetBytes,
      executionBytes: projectFileStoreInventoryAcceptance.budgetBytes},
  });
  const destination = join(directory, 'destination');
  await mkdir(destination, {mode: 0o700});
  await writeFile(join(destination, 'existing.txt'), 'original bytes\n', {flag: 'wx'});
  const source = join(directory, 'input');
  if (sourceFiles) {
    await mkdir(source, {mode: 0o700});
    await Promise.all(sourceFiles.map(file => writeFile(join(source, file.path), file.body, {flag: 'wx'})));
    const runPath = join(configuration, 'run-installation.json');
    const run = JSON.parse(await readFile(runPath, 'utf8'));
    run.native.run.store_capacity_bytes = nativeSourceResultStore.capacityBytes;
    run.native.run.store_objects = nativeSourceResultStore.maxObjects;
    await writeFile(runPath, canonicalText(run));
  }
  const config = JSON.parse(await readFile(join(configuration, 'config.json'), 'utf8'));
  const account = JSON.parse(await readFile(join(configuration, 'account.json'), 'utf8'));
  const nativeLocal = config.native.local;
  nativeLocal.initial_host_signing = {
    principal: 'operator', connection: 'cli', resource: 'key/initial-host-attestation',
  };
  nativeLocal.effect_review_readers = ['operator'];
  nativeLocal.installation_files.push('actql.config.json', 'connectors.json');
  account.entries.push(
    permission('effect-reviewer-run', 'run', 'resolve'),
    permission('effect-host-attestation', 'key/initial-host-attestation', 'sign'),
    {...permission('read-destination-files', 'files', 'read'), connection: {any_of: ['destination']}},
    {...permission('review-destination-files', 'files', 'effect'), connection: {any_of: ['destination']}, outcome: 'delegate'},
  );
  if (writeAuthorized) account.entries.push(
    {...permission('write-destination-files', 'files', 'files.write'), connection: {any_of: ['destination']}},
  );
  if (sourceFiles) {
    for (const resource of ['files', 'contents']) {
      account.entries.push(
        {...permission('read-source-' + resource, resource, 'read'), connection: {any_of: ['source']}},
      );
    }
  }
  const key = join(operator, 'reviewer.key.pem');
  const host = join(operator, 'host.json');
  if (entry === 'sdk') {
    const {privateKey, publicKey} = generateKeyPairSync('ed25519');
    const publicKeyPem = publicKey.export({type: 'spki', format: 'pem'});
    await Promise.all([
      writeFile(key, privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600, flag: 'wx'}),
      writeFile(join(operator, 'reviewer.pub.pem'), publicKeyPem, {mode: 0o600, flag: 'wx'}),
      writeFile(host, canonicalText({version: 'actql-host/0.1', signers: {
        'file-store-reviewer': {principal: 'operator', key_id: 'file-store-key',
          private_key: './reviewer.key.pem', public_key: './reviewer.pub.pem', checkpoint_kinds: ['effect_set']},
      }}), {mode: 0o600, flag: 'wx'}),
      writeFile(join(configuration, 'reviewer.json'), canonicalText({
        version: 'actql-config/0.1', native: {effect_reviewer: {
          enabled: true, principal: 'operator', connection: 'cli', key_id: 'file-store-key',
          reviewer_id: 'file-store-reviewer', public_key_pem: publicKeyPem,
        }},
      }), {flag: 'wx'}),
    ]);
    nativeLocal.reviewer_file = 'reviewer.json';
    nativeLocal.installation_files.push('host.json', 'reviewer.json');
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
      destination: {connector: 'local', root: '../destination'},
      ...(sourceFiles ? {source: {connector: 'local', root: '../input'}} : {}),
    }},
  }).map(([name, body]) => writeFile(join(configuration, name), canonicalText(body))));
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime,
    ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
  await adoptNativeLocalForTest({runtime: platformPackage, directory, configurationDirectory: configuration,
    initializeSigning: true, environment: env});
  return {directory, configuration, destination, source, env, key};
}

async function observeFile(root: string, name: string) {
  const path = join(root, name);
  const value = await stat(path, {bigint: true});
  return {name, body: await readFile(path, 'utf8'), generation: {
    device: String(value.dev), inode: String(value.ino), size: String(value.size),
  }, mtime: String(value.mtimeNs), ctime: String(value.ctimeNs)};
}

export async function checkInstalledProjectFileStore(
  options: Omit<FixtureOptions, 'entry' | 'writeAuthorized' | 'resultBytes' | 'sourceFiles'> & {
    consumer: string; cli: string; report: object[];
    publicationCapacityCase?: {entry: 'cli' | 'sdk'; boundary: 'exact' | 'one-byte-over' | 'claim-cut'};
    splitListingEntry?: 'cli' | 'sdk';
    queryCapture?: boolean;
  },
) {
  const one = projectFileStoreMember1();
  const capacityCase = options.publicationCapacityCase;
  const splitListingEntry = options.splitListingEntry;
  const queryCapture = options.queryCapture;
  assert([capacityCase, splitListingEntry, queryCapture].filter(Boolean).length <= 1);
  const claimCut = capacityCase?.boundary === 'claim-cut';
  const capacityRefusal = capacityCase !== undefined && capacityCase.boundary !== 'exact';
  // The existing one-row generated result has 1,626 bytes in its public codec.
  const resultBytes = capacityCase ? (capacityRefusal ? 1625 : 1626) : undefined;
  const ordinary = [one, projectFileStoreMembers2(), projectFileStoreMembers17(),
    projectFileStoreEmptyContent(), {...one, name: one.name + '-conflict', conflict: true},
    {...one, name: one.name + '-without-write', refuse: true}];
  const cases = queryCapture ? [projectFileStoreQueryCapture()] : splitListingEntry ? [projectFileStoreRows101(true)]
    : capacityCase ? [one] : ordinary;
  const timeout = projectFileStoreInventoryAcceptance.captureTimeoutMs;
  const selectedEntry = queryCapture ? 'cli' : capacityCase?.entry ?? splitListingEntry;
  for (const entry of selectedEntry ? [selectedEntry] : ['cli', 'sdk'] as const) {
    for (const authored of cases) {
      const conflict = 'conflict' in authored;
      const refuse = 'refuse' in authored;
      const listing = authored.format === 'sql';
      const root = join(options.root, entry, authored.name);
      const {directory, configuration, destination, source, env, key} =
        await prepareInstalledStore({...options, root, entry, writeAuthorized: !refuse,
          resultBytes: listing ? nativeSourceResultStore.capacityBytes : resultBytes,
          sourceFiles: listing ? authored.inputs : undefined});
      const input = join(root, listing ? 'store.sql' : 'store.json');
      const handoff = join(root, 'original.json');
      await writeFile(input, authored.source, {flag: 'wx'});
      const competitor = await observeFile(destination, 'existing.txt');
      const run = (label: string, args: string[], cwd: string, refused = false) => {
        const child = spawnSync(process.execPath, args, {cwd, env,
          timeout: listing ? 100_000 : timeout, encoding: 'utf8', maxBuffer: 1048576});
        options.report.push({case: authored.name, entry, label, pid: child.pid, status: child.status,
          stdout: child.stdout, stderr: child.stderr,
          ...(listing ? {signal: child.signal, error: child.error?.message} : {})});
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
      const sdk = (phase: 'submit' | 'approve' | 'cold' | 'refuse' | 'approve-claim-cut' | 'reconcile') =>
        run(phase, ['--input-type=module', '-e', sdkStorePhase, phase, directory, input, handoff, key,
          String(timeout), capacityCase?.boundary ?? '', authored.format], options.consumer);
      if (refuse) {
        if (entry === 'sdk') sdk('refuse');
        else run('refuse', cliArguments('run', basename(input), '--format', 'aql-json',
          '--stop-before', 'commit'), root, true);
        assertProjectFileStoreNotAccepted(directory);
        assert.deepEqual(await readdir(destination), ['existing.txt']);
        assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
        continue;
      }
      let startPid: number;
      let submitted: StorePhase;
      if (entry === 'cli') {
        const checked = JSON.parse(cli('check', 'check', '--json', '--format', authored.format,
          '--program-file', basename(input)).stdout);
        assert.equal(checked.outcome, 'completed');
        assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked));
        const reference = join(root, 'submission.json');
        await writeFile(reference, cli('new-submission', 'new-submission', '--request-id',
          'project-file-store').stdout, {flag: 'wx'});
        const started = cli('run', 'run', basename(input), '--format', listing ? 'sql' : 'aql-json', '--stop-before', 'commit',
          '--submission-ref-file', basename(reference), '--operation-attempt-id', 'project-file-store');
        startPid = started.pid;
        const line = started.stdout.split('\n').find(line => line.startsWith('Run: '));
        assert(line);
        const runId: string = JSON.parse(line.slice(5));
        const lookup = JSON.parse(cli('lookup', 'lookup-submission', '--submission-ref-file',
          basename(reference)).stdout);
        assert.equal(lookup.phase, 'ready');
        submitted = {ref: lookup.ref, state: JSON.parse(cli('status', 'status', runId, '--json').stdout)};
        assert.equal(submitted.state.run_id, runId);
      } else {
        const started = sdk('submit');
        startPid = started.pid;
        submitted = JSON.parse(started.stdout);
      }
      const {ref, state: waiting} = submitted;
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert(waiting.checkpoint);
      assert.equal(waiting.checkpoint.kind, 'effect_set');
      assert.deepEqual(await readdir(destination), ['existing.txt']);
      assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
      assertCombinedProjectFileStore(directory);
      const attempts = observeProjectFileStoreAttempts(directory, ref);
      const beforeApproval = await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true});
      if (listing) options.report.push({case: authored.name, entry, stage: 'before-approval',
        runId: waiting.run_id, successfulStores: beforeApproval.successfulStores,
        publicationBytes: observeProjectFileStoreSealedPayloadBytes(directory)});
      if (queryCapture) {
        const {snapshot} = await observeProjectEffectDependencies(directory, ref, nativeSourceResultStore.capacityBytes);
        assert(snapshot.entries.some(({kind}) => kind === 'acquisition_attempt_receipt'));
        const listingEvidence = snapshot.entries.filter(({kind}) => kind === 'source_evidence')
          .map(({wire}) => JSON.parse(wire)).filter(body =>
            body.version === 'actql-source-evidence/0.1' && body.read_mode === 'snapshot' &&
            body.source_ref === 'connector://source/files#records');
        assert.equal(listingEvidence.length, 1);
        const [original] = listingEvidence;
        assert.equal(original.ordering_evidence.stable, false);
        assert.match(original.snapshot_ref, /^sha256:[0-9a-f]{64}$/u);
        assert.match(original.input_logical_cid, /^sha256:[0-9a-f]{64}$/u);
        // The unordered Whole route uses the logical input itself as the
        // snapshot ref. The Query route uses its completed query observation.
        assert.notEqual(original.snapshot_ref, original.input_logical_cid);
        options.report.push({case: authored.name, entry, stage: 'query-capture',
          queryCaptures: 1, wholeInputs: 0, runId: waiting.run_id});
      }
      await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id,
        checkpoint: waiting.checkpoint.checkpoint_id, conflict, ...(capacityCase ? {capacityRefusal} : {})}), {flag: 'wx'});
      await rename(input, input + '.withheld');
      if (listing) {
        const withheld = source + '.withheld';
        await mkdir(withheld, {mode: 0o700});
        await Promise.all(authored.inputs.map(({path}) => rename(join(source, path), join(withheld, path))));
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
      let nativeClaim: Awaited<ReturnType<typeof cutNativeStoreClaim>> | undefined;
      if (claimCut) {
        let expires: number;
        if (entry === 'cli') {
          nativeClaim = await cutNativeStoreClaim(join(options.platformPackage, 'bin/actql-native-client'),
            cliArguments('approve', waiting.checkpoint.checkpoint_id, '--wait', '--json').slice(1),
            root, env, directory, ref, timeout);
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
          const cut = sdk('approve-claim-cut');
          interruptedPid = cut.pid;
          const claimed = JSON.parse(cut.stdout);
          claimedRevision = claimed.revision;
          assert.equal(claimed.runId, waiting.run_id);
          assert.deepEqual(claimed.ref, ref);
          assert(Number.isSafeInteger(claimed.generation) && claimed.generation > 0);
          assert.equal(claimed.dispatched, 0);
          assert.equal(claimed.receipts, 0);
          assert.equal(claimed.starts, 0);
          expires = claimed.expires;
        }
        await observeProjectFileStoreLedger(directory, expected, {beforeApproval: true});
        assert.deepEqual(await readdir(destination), ['existing.txt']);
        await wait(Math.max(0, expires - Date.now()) + 1);
      }
      const approved = claimCut
        ? (entry === 'cli' ? cli('reconcile', 'reconcile', waiting.run_id) : sdk('reconcile'))
        : (entry === 'cli'
          ? cli('approve', 'approve', waiting.checkpoint.checkpoint_id, '--wait', '--json') : sdk('approve'));
      const approval = JSON.parse(approved.stdout);
      const terminal: RunState = entry === 'cli' ? approval : approval.state;
      if (capacityRefusal) {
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
        assert.equal(terminal.run_id, waiting.run_id);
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
        await observeProjectFileStoreLedger(directory, expected, {beforeApproval: true});
        assert.deepEqual(observeProjectFileStoreAttempts(directory, ref), attempts);
        assert.deepEqual(await readdir(destination), ['existing.txt']);
        assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
        options.report.push({case: authored.name, entry, publicationCapacityCase: capacityCase.boundary,
          resultBytes, ref, runId: terminal.run_id,
          terminal, ...(interruptedPid ? {interruptedPid, claimedRevision} : {}),
          successfulStores: 0, additionalWrites: 0, additionalAttempts: 0});
        continue;
      }
      assert.equal(terminal.status, conflict ? 'failed' : 'succeeded', JSON.stringify(terminal));
      assert.equal(terminal.run_id, waiting.run_id);
      if (listing) assert.equal(terminal.control?.physical_stop, 'confirmed');
      const ledger = await observeProjectFileStoreLedger(directory, expected, {conflict});
      assert.equal(ledger.successfulStores, conflict ? 0 : authored.expectedWrites);
      assert.equal(ledger.memberPreviews, authored.expectedDefinitions);
      const applied = await Promise.all(expected.map(file => observeFile(destination, file.path)));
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
      const cold = entry === 'cli' ? cli('cold', 'status', waiting.run_id, '--json') : sdk('cold');
      assert.equal(new Set([startPid, approved.pid, cold.pid]).size, 3);
      let rows: StorePhase['rows'];
      if (entry === 'cli') {
        const observed: RunState = JSON.parse(cold.stdout);
        if (conflict) {
          compareSavedStoreState(observed, terminal);
        } else {
          // The first status verifies the published Result after approve --wait.
          assert.equal(terminal.result_available, false);
          assert.deepEqual(terminal.next_action, {kind: 'refresh_availability', results: [authored.resultName]});
          assert.equal(terminal.result_availability?.answer?.state, 'unknown');
          assert.equal(terminal.result_availability?.answer?.reason, 'verification_pending');
          assert.equal(observed.run_id, terminal.run_id);
          assert.equal(observed.status, terminal.status);
          assert.deepEqual(observed.control, terminal.control);
          assert.deepEqual(observed.terminal_error, terminal.terminal_error);
          assert.equal(observed.revision, terminal.revision + 1);
          assert.equal(observed.result_available, true);
          assert.deepEqual(observed.next_action, {kind: 'read_result', results: [authored.resultName]});
          assert.equal(observed.result_availability?.answer?.state, 'available');
          assert.equal(observed.result_availability?.answer?.reason, 'confirmed_present');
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
            return {
              ...(listing ? {path: row.path} : {name: row.name, row_count: row.row_count}),
              contentCid: row.content.metadata.content_cid, size_bytes: row.size_bytes,
            };
          });
          if (listing) rows.sort((left, right) => {
            assert('path' in left && 'path' in right);
            return left.path.localeCompare(right.path);
          });
        }
      } else {
        const saved: StorePhase = JSON.parse(cold.stdout);
        assert.deepEqual(saved.ref, ref);
        compareSavedStoreState(saved.state, terminal);
        assert.deepEqual(saved.rows, approval.rows);
        if (capacityCase || listing) assert.equal(saved.starts, 0);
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
      assert.deepEqual(observeProjectFileStoreAttempts(directory, ref), attempts);
      assert.deepEqual(await Promise.all(expected.map(file => observeFile(destination, file.path))), applied);
      assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
      if (resultBytes !== undefined) {
        assert(observeProjectFileStoreSealedPayloadBytes(directory).includes(resultBytes));
      }
      options.report.push({case: authored.name, entry, ref, runId: terminal.run_id,
        ...(capacityCase ? {publicationCapacityCase: capacityCase.boundary, resultBytes} : {}),
        ...(listing ? {terminal, resultRows: rows?.length,
          publicationBytes: observeProjectFileStoreSealedPayloadBytes(directory)} : {}),
        successfulStores: ledger.successfulStores, additionalWrites: 0, additionalAttempts: 0});
    }
  }
}
