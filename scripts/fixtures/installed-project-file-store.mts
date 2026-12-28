import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {existsSync} from 'node:fs';
import {mkdir, readdir, readFile, rename, stat, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {RunReference, RunState, SubmissionReference} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {
  residentSourceFixturePermission as permission, writeFiniteValuesOperatorFixture,
} from '../test-native-local-source-result.mjs';
import {
  adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest, nativeSourceResultStore,
} from './native-local-adoption.mjs';
import {
  projectFileStoreEmptyContent, projectFileStoreInventoryAcceptance,
  projectFileStoreListedRows, projectFileStoreMember1, projectFileStoreMembers2, projectFileStoreMembers17,
} from './project-file-store-inventory-cases.mjs';
import {
  assertCombinedProjectFileStore, assertProjectFileStoreNotAccepted,
  observeProjectFileStoreAttempts, observeProjectFileStoreLedger,
} from './project-file-store-ledger-observation.mjs';

const sdkStorePhase = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {connect, signCheckpointAnswer} from '@actql/node';

const [phase, directory, input, handoff, key, timeout, format, inventory] = process.argv.slice(1);
const listing = format === 'sql';
const since = performance.now();
function record(stage) {
  if (inventory) console.error(JSON.stringify({stage, elapsedMs: Math.round(performance.now() - since)}));
}
let starts = 0;
const client = await connect({mode: 'local', durability: 'durable', installation: {
  directory,
  ...(phase === 'low-cold' || phase === 'cold' ? {authorization: {
    observe(event) { if (event === 'physical_start_reserved') starts++; },
  }} : {}),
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
      record('verified');
      const run = await (listing ? client.startSource(program, {format: 'sql', submissionRef})
        : client.start(program, {submissionRef}));
      record('submitted');
      const state = await run.wait({signal: AbortSignal.timeout(Number(timeout))});
      record(state.status);
      answer = {submissionRef, ref: run.ref, state};
    }
  } else {
    await assert.rejects(readFile(input), {code: 'ENOENT'});
    const {ref, runId, checkpoint, conflict, submissionRef} = JSON.parse(await readFile(handoff, 'utf8'));
    if (phase === 'low-cold') {
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, ref);
    }
    const run = await client.attach(ref);
    assert.equal((await run.status()).run_id, runId);
    if (phase === 'approve') {
      const {items} = await client.checkpoints({checkpointId: checkpoint});
      assert.equal(items.length, 1);
      const signingKey = createPrivateKey(await readFile(key));
      const signed = await signCheckpointAnswer(items[0], 'approved', {
        keyId: 'file-store-key', reviewerId: 'file-store-reviewer',
        authorityScopeCid: ref.authorityScopeCid, sign: bytes => sign(null, bytes, signingKey),
      });
      const response = await client.resolveCheckpoints([signed]);
      assert.deepEqual(response.results.map(result => [result.status, result.decision]), [['committed', 'approved']]);
    }
    const state = await run.wait({signal: AbortSignal.timeout(Number(timeout))});
    assert.equal(state.status, conflict || phase === 'low-cold' ? 'failed' : 'succeeded', JSON.stringify(state));
    assert.equal(state.run_id, runId);
    const rows = conflict || phase === 'low-cold' ? undefined : (await run.result('answer').all()).map(({name, path, content, size_bytes, row_count}) => ({
      ...(listing ? {path} : {name, row_count: Number(row_count)}),
      contentCid: content.metadata.content_cid, size_bytes: Number(size_bytes),
    }));
    if (listing) rows?.sort((a, b) => a.path.localeCompare(b.path));
    answer = {ref: run.ref, state, rows, starts};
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
  submissionRef?: SubmissionReference;
  starts?: number;
  state: RunState;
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

type FixtureOptions = {
  root: string;
  entry: 'cli' | 'sdk';
  platformPackage: string;
  writeAuthorized: boolean;
  sourceFiles: ReadonlyArray<{path: string; body: string}>;
  lowStore?: boolean;
  artifact: Parameters<typeof writeFiniteValuesOperatorFixture>[0]['artifact'];
};

async function prepareInstalledStore({root, entry, artifact, platformPackage, writeAuthorized, sourceFiles, lowStore}: FixtureOptions) {
  const directory = join(root, 'installation');
  const home = join(root, 'home');
  const operator = join(home, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  const configuration = await writeFiniteValuesOperatorFixture({
    artifactDirectory: platformPackage, artifact, directory, resultName: 'answer',
    requestMemory: {retainedBytes: projectFileStoreInventoryAcceptance.budgetBytes,
      executionBytes: projectFileStoreInventoryAcceptance.budgetBytes},
  });
  const destination = join(directory, 'destination');
  await mkdir(destination, {mode: 0o700});
  await writeFile(join(destination, 'existing.txt'), 'original bytes\n', {flag: 'wx'});
  const source = join(directory, 'input');
  if (sourceFiles.length > 0) {
    await mkdir(source, {mode: 0o700});
    await Promise.all(sourceFiles.map(file => writeFile(join(source, file.path), file.body, {flag: 'wx'})));
    // The positive listing cases keep every original Content and its receipt
    // in the existing standard Source Store adopted for this isolated case.
    const runPath = join(configuration, 'run-installation.json');
    const run = JSON.parse(await readFile(runPath, 'utf8'));
    if (lowStore) {
      assert.equal(run.native.run.store_capacity_bytes, 1024 ** 2);
      assert.equal(run.native.run.store_objects, 8);
    } else {
      run.native.run.store_capacity_bytes = nativeSourceResultStore.capacityBytes;
      run.native.run.store_objects = nativeSourceResultStore.maxObjects;
      await writeFile(runPath, canonicalText(run));
    }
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
  if (sourceFiles.length > 0) {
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
      ...(sourceFiles.length > 0 ? {source: {connector: 'local', root: '../input'}} : {}),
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

function observeStoreRecords(directory: string) {
  const path = join(directory, 'state', 'client.sqlite3');
  if (!existsSync(path)) return [];
  const db = new DatabaseSync(path, {readOnly: true});
  try {
    return db.prepare(`SELECT namespace, revision, count(*) AS records FROM actql_records
      WHERE namespace IN ('captured_content', 'client_runs', 'client_submitted_intents',
        'client_effect_ledger_entries', 'client_effect_row_receipt', 'client_task_run_materials',
        'publication_contract')
      GROUP BY namespace, revision ORDER BY namespace, revision`).all();
  } finally {
    db.close();
  }
}

export const projectFileStoreInventorySelections = [
  'cli-82', 'sdk-82', 'cli-101', 'sdk-101', 'cli-51-50', 'sdk-51-50', 'sdk-low',
] as const;
type InventorySelection = typeof projectFileStoreInventorySelections[number];

export async function checkInstalledProjectFileStore(
  options: Omit<FixtureOptions, 'entry' | 'writeAuthorized' | 'sourceFiles'> & {
    consumer: string; cli: string; report: object[]; inventory?: InventorySelection;
  },
) {
  const one = projectFileStoreMember1();
  const cases = [one, projectFileStoreMembers2(), projectFileStoreMembers17(), projectFileStoreEmptyContent(),
    {...one, name: one.name + '-conflict', conflict: true},
    {...one, name: one.name + '-without-write', refuse: true}];
  const inventory = options.inventory;
  const lowStore = inventory === 'sdk-low';
  const selectedCases = inventory
    ? [projectFileStoreListedRows(lowStore || inventory.endsWith('-82') ? 82 : 101, inventory.endsWith('-51-50'))]
    : cases;
  const timeout = projectFileStoreInventoryAcceptance.captureTimeoutMs;
  for (const entry of ['cli', 'sdk'] as const) {
    if (inventory && !inventory.startsWith(entry + '-')) continue;
    for (const authored of selectedCases) {
      const conflict = 'conflict' in authored;
      const refuse = 'refuse' in authored;
      const listing = authored.format === 'sql';
      const root = join(options.root, entry, authored.name);
      const {directory, configuration, destination, source, env, key} =
        await prepareInstalledStore({...options, root, entry, writeAuthorized: !refuse, sourceFiles: authored.inputs, lowStore});
      const input = join(root, listing ? 'store.sql' : 'store.json');
      const handoff = join(root, 'original.json');
      await writeFile(input, authored.source, {flag: 'wx'});
      const competitor = await observeFile(destination, 'existing.txt');
      const run = (label: string, args: string[], cwd: string, refused = false) => {
        const diagnosticEnv = inventory === 'cli-101' || inventory === 'sdk-101'
          ? {...env, ACTQL_TEST_PROJECT_FILE_SOURCE_FAILURE: '1'} : env;
        const timing = inventory === 'sdk-82' && label === 'submit'
          ? process.env.ACTQL_TEST_PROJECT_FILE_STORE_TIMING : undefined;
        const child = spawnSync(process.execPath, args, {cwd,
          env: {...diagnosticEnv, ACTQL_TEST_PROJECT_FILE_STORE_TIMING: timing},
          timeout: inventory ? 100_000 : timeout,
          encoding: 'utf8', maxBuffer: 1048576});
        options.report.push({case: authored.name, entry, label, pid: child.pid, status: child.status,
          stdout: child.stdout, stderr: child.stderr, signal: child.signal, error: child.error?.message});
        if (inventory && (child.error || child.status !== 0)) {
          options.report.push({case: authored.name, entry, label, savedRecords: observeStoreRecords(directory)});
        }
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
      const sdk = (phase: 'submit' | 'approve' | 'cold' | 'refuse' | 'low-cold') =>
        run(phase, ['--input-type=module', '-e', sdkStorePhase, phase, directory, input, handoff, key,
          String(timeout), authored.format, inventory ?? ''], options.consumer);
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
      if (lowStore) {
        assert.equal(waiting.status, 'failed');
        assert.equal(waiting.control?.physical_stop, 'confirmed');
        assert.equal(waiting.result_available, false);
        assert.equal(waiting.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
        assert.match(waiting.terminal_error.message, /captured Source content.*Store capacity/u);
        assert.deepEqual(await readdir(destination), ['existing.txt']);
        assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
        await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true});
        const saved = observeStoreRecords(directory);
        assert.equal(saved.find(row => row.namespace === 'client_runs')?.records, 1);
        assert(submitted.submissionRef);
        await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id,
          submissionRef: submitted.submissionRef}), {flag: 'wx'});
        await rename(input, input + '.withheld');
        await rename(source, source + '.withheld');
        const cold = sdk('low-cold');
        assert.notEqual(cold.pid, startPid);
        const observation: StorePhase = JSON.parse(cold.stdout);
        assert.deepEqual(observation.ref, ref);
        compareSavedStoreState(observation.state, waiting);
        assert.equal(observation.starts, 0);
        assert.deepEqual(observeStoreRecords(directory), saved);
        await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true});
        assert.deepEqual(await readdir(destination), ['existing.txt']);
        assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
        options.report.push({case: inventory, entry, ref, runId: waiting.run_id, saved,
          successfulStores: 0, additionalWrites: 0, additionalAttempts: observation.starts});
        continue;
      }
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert(waiting.checkpoint);
      assert.equal(waiting.checkpoint.kind, 'effect_set');
      assert.deepEqual(await readdir(destination), ['existing.txt']);
      assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
      assertCombinedProjectFileStore(directory);
      const attempts = observeProjectFileStoreAttempts(directory, ref);
      await observeProjectFileStoreLedger(directory, authored.expectedFiles, {beforeApproval: true});
      await writeFile(handoff, JSON.stringify({ref, runId: waiting.run_id,
        checkpoint: waiting.checkpoint.checkpoint_id, conflict}), {flag: 'wx'});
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
      const approved = entry === 'cli'
        ? cli('approve', 'approve', waiting.checkpoint.checkpoint_id, '--wait', '--json') : sdk('approve');
      const approval = JSON.parse(approved.stdout);
      const terminal: RunState = entry === 'cli' ? approval : approval.state;
      assert.equal(terminal.status, conflict ? 'failed' : 'succeeded', JSON.stringify(terminal));
      assert.equal(terminal.run_id, waiting.run_id);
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
          if (listing) rows.sort((a, b) => {
            assert('path' in a && 'path' in b);
            return a.path.localeCompare(b.path);
          });
        }
      } else {
        const saved: StorePhase = JSON.parse(cold.stdout);
        assert.deepEqual(saved.ref, ref);
        compareSavedStoreState(saved.state, terminal);
        assert.deepEqual(saved.rows, approval.rows);
        assert.equal(saved.starts, 0);
        rows = saved.rows;
      }
      if (conflict) {
        assert.equal(rows, undefined);
      } else {
        assert(rows);
        assert.deepEqual(rows.map(({contentCid, ...row}) => {
          const receipt = 'path' in row
            ? ledger.receipts.find(receipt => receipt.path === row.path)
            : ledger.receipts[0];
          assert(receipt);
          assert.equal(contentCid, receipt.acknowledgment.content_cid);
          return row;
        }), authored.expectedProjection);
      }
      assert.deepEqual(await observeProjectFileStoreLedger(directory, expected, {conflict}), ledger);
      assert.deepEqual(observeProjectFileStoreAttempts(directory, ref), attempts);
      assert.deepEqual(await Promise.all(expected.map(file => observeFile(destination, file.path))), applied);
      assert.deepEqual(await observeFile(destination, 'existing.txt'), competitor);
      options.report.push({case: authored.name, entry, ref, runId: terminal.run_id,
        successfulStores: ledger.successfulStores, additionalWrites: 0, additionalAttempts: 0});
    }
  }
}
