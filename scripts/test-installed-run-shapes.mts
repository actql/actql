import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, readFile, readdir, realpath, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {isAbsolute, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {canonicalText} from './check-canonical-json.mjs';
import {admitInstalledNativeArtifact} from './native-cli-artifact-reader.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {adoptedDirectModelProfile, checkAdoptedDirectModelRequest} from './fixtures/direct-model-physical.fixture.mjs';
import {projectFileStoreReviewer} from './fixtures/project-file-store-reviewer.mjs';
import matrix from './fixtures/installed-run-shape-cases.json' with {type: 'json'};
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};

const runChild = promisify(execFile);
const deadline = 90_000;
const prior = 'submission.json';
const reviewer = 'direct-model-reviewer';
const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
const [consumer, platformPackage, sourceSha, selection, ...extra] = process.argv.slice(2);
assert(consumer && platformPackage && sourceSha && extra.length === 0 &&
  (selection === undefined || selection === '--additional-model-imports') &&
  [consumer, platformPackage].every(isAbsolute), 'Pass the installed consumer, Native platform package and source SHA');
const checkout = checkoutState(fileURLToPath(new URL('../', import.meta.url)));
assert(checkout.clean && checkout.revision === sourceSha, 'Use the exact clean acceptance source');
const artifact = await admitInstalledNativeArtifact(platformPackage, sourceSha);
const localNode = join(consumer, 'node_modules/@actql/local-node');
const sdkArtifact = JSON.parse(await readFile(join(localNode, '_build/local-runtime/artifact.json'), 'utf8'));
assert.equal(sdkArtifact.sourceSha, sourceSha);
assert.equal(sdkArtifact.localRuntime.sha256, artifact.localRuntime?.sha256);

const scratch = await createOwnedScratch({parent: await realpath(tmpdir()), prefix: 'actql-installed-run-shapes-',
  label: 'Installed Run shapes'});
const certificate = join(scratch.path, 'ca.pem'), key = join(scratch.path, 'key.pem');
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', key, '-out', certificate,
  '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {stdio: 'ignore'});
const tls = {key: await readFile(key), cert: await readFile(certificate)};
const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');

// The child resolves the released SDK in the installed consumer. Issuance,
// submission, each signed continuation and the cold read own separate PIDs.
const sdkChild = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {connect} from '@actql/node';
import {signCheckpointAnswer} from '@actql/sdk';
const [project, phase, document, format, reference, checkpointId, checkpointKind, nextCheckpoint, deadline] = process.argv.slice(1);
process.chdir(project);
let physicalStarts = 0;
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
  directory: project, restConnectors: {projectDirectory: join(project, 'source')},
  authorization: {observe(name) {if (name === 'physical_start_reserved') physicalStarts++;}},
}});
const read = async path => JSON.parse(await readFile(path, 'utf8'));
const signal = () => AbortSignal.timeout(Number(deadline));
let value;
try {
  if (phase === 'issue') {
    value = client.newSubmission({nonce: 'installed-shape'});
  } else if (phase === 'check') {
    const source = await readFile(document, 'utf8');
    const input = format === 'json' ? JSON.parse(source) : source;
    value = await client.check(input, format === 'json' ? {kind: 'program', scope: 'bound_input'}
      : {kind: 'text', format, scope: 'bound_input'});
    assert.equal(physicalStarts, 0);
  } else {
    const submissionRef = await read(reference);
    let submitted, refusal;
    if (phase === 'submit' || phase === 'submit-refusal') {
      const source = await readFile(document, 'utf8');
      try {
        submitted = format === 'json' ? await client.start(JSON.parse(source), {submissionRef})
          : await client.startSource(source, {format, submissionRef});
      } catch (error) {
        if (phase !== 'submit-refusal') throw error;
        assert.equal(error.code, 'SubmissionPreparationFailed');
        assert.equal(error.outcome.kind, 'preparation_failed');
        assert.deepEqual(error.outcome.submissionRef, submissionRef);
        refusal = error.outcome;
      }
    }
    const lookup = await client.lookupSubmission(submissionRef);
    if (phase === 'submit-refusal') {
      assert(refusal);
      assert.deepEqual(lookup, refusal);
      value = refusal;
    } else if (phase === 'lookup') {
      value = lookup;
    } else {
      assert.equal(lookup.kind, 'ready', JSON.stringify(lookup));
      if (submitted) assert.deepEqual(submitted.ref, lookup.admission.ref);
      const run = await client.attach(lookup.admission.ref);
      if (phase === 'approve') {
        const {items} = await client.checkpoints({checkpointId});
        assert.deepEqual(items.map(item => [item.kind, item.checkpointId]), [[checkpointKind, checkpointId]]);
        const store = checkpointKind === 'effect_set';
        const keyFile = store
          ? join(process.env.HOME, '.config', 'actql', ${JSON.stringify(projectFileStoreReviewer.privateKeyFile)})
          : join(project, 'source/direct-model-reviewer-key.pem');
        const key = createPrivateKey(await readFile(keyFile));
        const answer = await signCheckpointAnswer(items[0], 'approved', {
          keyId: store ? ${JSON.stringify(projectFileStoreReviewer.keyId)} : 'direct-model-reviewer-key',
          reviewerId: store ? ${JSON.stringify(projectFileStoreReviewer.id)} : 'direct-model-reviewer',
          authorityScopeCid: run.ref.authorityScopeCid, sign: bytes => sign(null, bytes, key),
        });
        assert.deepEqual((await client.resolveCheckpoints([answer])).results.map(item => [item.status, item.decision]),
          [['committed', 'approved']]);
      }
      const state = phase === 'cold' ? await run.status()
        : await run.wait(phase === 'approve' && nextCheckpoint === 'false' ? {until: 'terminal', signal: signal()}
          : {signal: signal()});
      const rows = state.status === 'succeeded' ? await run.result('answer').all({signal: signal()}) : undefined;
      if (phase === 'cold') assert.equal(physicalStarts, 0);
      value = {state, rows, ref: run.ref};
    }
  }
} finally {await client.close();}
console.log(JSON.stringify(value, (_key, item) => typeof item === 'bigint' ? item.toString() : item));
`;

type Case = typeof matrix.cases[number] | typeof matrix.modelImports[number];
type State = {run_id: string; status: string; control?: {physical_stop: string};
  checkpoint?: {id?: string; checkpoint_id?: string; kind?: string};
  result_available: boolean; terminal_error?: {code: string; message: string}};
type Ref = {runDefinitionCid: string};
type Lookup = {kind?: string; phase?: string; requestId?: string; ref?: Ref;
  submissionRef?: unknown; admission?: {ref: Ref}; problem?: unknown; outcome?: {problem?: unknown}};
type Check = {outcome: string; report: {verdict: string; runnable: {verdict: string; reasons: unknown[]}}};
type Report = {name: string; phase: string; pids: Record<string, number>; requests: number; runId?: string;
  check?: Check['report']; failure?: unknown; lastState?: ReturnType<typeof terminal>; coldFailure?: unknown;
  storage?: ReturnType<typeof journalCounts>;
  verifiedRefusal?: {problem: unknown; coldLookup: Lookup; coldAdditionalRequests: number};
  verified?: {approvals: number; effectApproval?: string; cold: ReturnType<typeof terminal>; rows: unknown;
    writes: number; coldAdditionalRequests: number}};

function journalCounts(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const count = database.prepare('SELECT count(*) AS count FROM actql_records WHERE namespace = ?');
    return Object.fromEntries(['client_runs', 'public_index', 'client_model_call_originals',
      'client_model_call_settlements', 'client_effect_row_receipt'].map(namespace => [namespace, count.get(namespace)?.count]));
  } finally {database.close();}
}

function terminal(state: State) {
  return {runId: state.run_id, status: state.status, stop: state.control?.physical_stop,
    available: state.result_available, error: state.terminal_error};
}

function savedTerminal(journal: string, runId: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const saved = database.prepare(`SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'),
    '$.state') AS wire FROM actql_records WHERE namespace='client_submitted_intents' AND
    json_extract(json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state'), '$.run_id')=?`).all(runId);
    assert.equal(saved.length, 1);
    return terminal(JSON.parse(String(saved[0].wire)));
  } finally {database.close();}
}

function assertCheck(checked: Check) {
  assert.equal(checked.outcome, 'completed');
  assert.equal(checked.report.verdict, 'verified');
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
}

function diagnostic(error: unknown) {
  if (!(error instanceof Error)) return String(error);
  const child = error as Error & {code?: unknown; signal?: unknown; stdout?: string; stderr?: string};
  // An execFile error message includes the whole command, including the SDK
  // script. Keep the child's output and closed exit facts independently.
  return child.stdout !== undefined || child.stderr !== undefined
    ? {code: child.code, signal: child.signal, stdout: child.stdout, stderr: child.stderr}
    : {message: error.message};
}

async function runCase(entry: 'cli' | 'sdk', testCase: Case, report: Report) {
  const project = join(scratch.path, report.name);
  const home = project + '-home';
  const journal = join(project, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile);
  const destination = join(project, 'destination');
  const refFile = join(project, prior);
  const env: NodeJS.ProcessEnv = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
    ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
  const dependentModel = 'dependentModel' in testCase ? testCase.dependentModel : undefined;
  const expectedRefusal = 'expectedPreparationRefusal' in testCase ? testCase.expectedPreparationRefusal : undefined;
  const expectedContent = 'expectedContentBody' in testCase && typeof testCase.expectedContentBody === 'string'
    ? testCase.expectedContentBody : undefined;
  const document = {file: testCase.program, format: testCase.format, source: testCase.source,
    fixture: {
      modelItems: testCase.expectedPosts.length === 2 || expectedRefusal ? 2 : 1,
      ...(dependentModel ? {dependentModel} : {}),
      ...(testCase.store ? {storeReview: entry === 'cli' ? 'initial-local' : 'external-signature'} : {}),
      ...(testCase.csv ? {
        resultPayloadBytes: 65_536, secondTable: testCase.secondTable,
        modelDataPolicy: testCase.secondTable ? matrix.modelPolicies.eventsAndLabels : matrix.modelPolicies.events,
      } : {}),
    }};
  const nativeArgs = [cli, '--mode', 'local', '--config-root', join(project, 'source'),
    '--config-file', 'config.json', '--input-root', project];
  const input = ['--format', document.format, '--program-file', document.file, '--json'];
  const selection = ['--submission-ref-file', prior];
  const profile = adoptedDirectModelProfile('direct-project');
  let peerError: unknown;
  const provider = createServer(tls, async (request, response) => {
    try {
      const text = testCase.expectedPosts[report.requests++];
      assert(text !== undefined, 'Unexpected Model request');
      assert.equal(request.method, 'POST');
      assert.equal(request.url, profile.path);
      let wire = '';
      for await (const piece of request) { wire += piece; assert(wire.length <= 32768); }
      checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, text);
      response.writeHead(200, {'content-type': 'application/json', 'x-request-id': 'installed-run-shape'});
      if (expectedContent !== undefined && report.requests === 2) {
        const final = JSON.parse(profile.response);
        final.choices[0].message.content = '{"answer":false}';
        response.end(JSON.stringify(final));
      } else response.end(profile.response);
    } catch (error) {peerError ??= error; response.destroy();}
  });

  async function child(phase: string, args: string[], cwd: string) {
    report.phase = phase;
    const command = runChild(process.execPath, args, {cwd, env, timeout: deadline, maxBuffer: 2 * 1024 * 1024});
    assert(command.child.pid);
    report.pids[phase] = command.child.pid;
    return (await command).stdout;
  }
  const native = async (phase: string, ...args: string[]) => JSON.parse(await child(phase, [...nativeArgs, ...args], project));
  const sdk = async (phase: string, label = phase,
    approval?: {checkpoint: string; kind: 'model_invocation' | 'effect_set'; nextCheckpoint: boolean}) =>
    JSON.parse(await child(label,
      ['--input-type=module', '-e', sdkChild, project, phase, document.file, document.format, prior,
        approval?.checkpoint ?? '', approval?.kind ?? '', String(approval?.nextCheckpoint ?? false), String(deadline)], consumer));
  const lookup = async (label: string): Promise<Lookup> => entry === 'cli'
    ? native(label, 'lookup-submission', ...selection) : sdk('lookup', label);
  const lookupPhase = (saved: Lookup) => {
    if (entry === 'sdk') return saved.kind;
    assert.equal(saved.kind, 'local_submission_lookup');
    return saved.phase;
  };
  const nativeRows = async (phase: string, runId: string) => (await child(phase,
    [...nativeArgs, 'result', runId, '--result', 'answer', '--format', 'jsonl'], project))
    .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));

  async function verifyStore() {
    assert.equal(journalCounts(journal).client_effect_row_receipt, testCase.store ? 1 : 0);
    if (!testCase.store) return undefined;
    assert.deepEqual(await readdir(destination), ['one.jsonl']);
    const output = join(destination, 'one.jsonl');
    const contents = testCase.expectedStoreBody;
    assert(contents !== null);
    assert.equal(await readFile(output, 'utf8'), contents);
    const {ino, mtimeNs} = await stat(output, {bigint: true});
    return {contents, ino, mtimeNs};
  }

  try {
    const listening = once(provider, 'listening');
    provider.listen(0, '127.0.0.1');
    await listening;
    await mkdir(home, {mode: 0o700});
    const operator = join(home, '.config', 'actql');
    await mkdir(operator, {recursive: true, mode: 0o700});
    if (!testCase.store || entry === 'cli') {
      await writeFile(join(operator, 'host.json'), canonicalText({version: 'actql-host/0.1'}), {mode: 0o600});
    }
    const policy = project + '-program.json';
    await writeFile(policy, canonicalText(document), {flag: 'wx'});
    const endpoint = `https://localhost:${(provider.address() as AddressInfo).port}${profile.path}`;
    await child('adopt', [installer, project, endpoint, sourceSha, 'direct-project', certificate,
      testCase.csv ? 'csv-file-store' : 'file-store',
      entry === 'cli' ? platformPackage : join(localNode, '_build/local-runtime'),
      testCase.csv ? '--eight-row-source' : '--match-model-policy', policy], consumer);
    const checked = entry === 'cli' ? await native('check', 'check', ...input) : await sdk('check');
    report.check = checked.report;
    assertCheck(checked);
    assert.equal(journalCounts(journal).client_runs, 0);
    assert.equal(report.requests, 0);
    assert.deepEqual(await readdir(destination), []);
    const issued = entry === 'cli' ? await native('issue', 'new-submission', '--request-id', 'installed-shape') : await sdk('issue');
    await writeFile(refFile, canonicalText(issued), {flag: 'wx'});
    if (expectedRefusal) {
      let refusal: Lookup | undefined;
      if (entry === 'cli') {
        await assert.rejects(native('submit', 'run', ...input, ...selection, '--operation-attempt-id', 'installed-shape'),
          (error: {code?: number; stdout?: string; stderr?: string}) => {
            assert.equal(error.code, 1);
            assert.equal(error.stdout, '');
            assert(error.stderr?.includes(expectedRefusal), error.stderr);
            return true;
          });
      } else {
        refusal = await sdk('submit-refusal', 'submit');
      }
      const beforeCold = journalCounts(journal);
      assert.equal(report.requests, 0);
      assert.ifError(peerError);
      assert(Object.values(beforeCold).every(count => count === 0), JSON.stringify(beforeCold));
      const saved = await lookup('cold-lookup');
      assert.equal(lookupPhase(saved), 'preparation_failed');
      assert.deepEqual(saved.submissionRef, issued);
      assert.deepEqual(saved.problem, {code: expectedRefusal, classification: 'operation_failed'});
      assert.equal(saved.ref ?? saved.admission, undefined);
      if (refusal) assert.deepEqual(saved, refusal);
      assert.notEqual(report.pids.submit, report.pids['cold-lookup']);
      assert.deepEqual(journalCounts(journal), beforeCold);
      assert.deepEqual(await readdir(destination), []);
      assert.equal(report.requests, 0);
      assert.ifError(peerError);
      report.storage = beforeCold;
      report.verifiedRefusal = {problem: saved.problem, coldLookup: saved, coldAdditionalRequests: report.requests};
      report.phase = 'complete';
      return;
    }
    const submitted = entry === 'cli' ? await native('submit', 'run', ...input, ...selection,
      '--operation-attempt-id', 'installed-shape') : await sdk('submit');
    let state: State = entry === 'cli' ? submitted : submitted.state;
    assert(state.run_id);
    report.runId = state.run_id;
    report.lastState = terminal(state);
    let rows = submitted.rows;
    let ref: Ref;
    if (entry === 'cli') {
      const saved = await lookup('submitted-lookup');
      assert.equal(lookupPhase(saved), 'ready');
      assert(saved.ref);
      ref = saved.ref;
    } else {
      ref = submitted.ref;
    }
    assert.match(ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
    const answered = new Set<string>();
    for (const [index] of testCase.expectedPosts.entries()) {
      assert.equal(state.run_id, report.runId);
      assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(terminal(state)));
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.checkpoint?.kind, 'model_invocation');
      const checkpoint = state.checkpoint?.id ?? state.checkpoint?.checkpoint_id;
      assert(checkpoint && !answered.has(checkpoint));
      answered.add(checkpoint);
      assert.equal(report.requests, index);
      if (dependentModel) assert.equal(journalCounts(journal).client_model_call_settlements, index);
      assert.deepEqual(await readdir(destination), []);
      if (entry === 'cli') {
        state = await native('approve-' + index, 'approve', checkpoint, '--signer', reviewer, '--wait', '--json');
      } else {
        const answer = await sdk('approve', 'approve-' + index, {checkpoint, kind: 'model_invocation',
          nextCheckpoint: index + 1 < testCase.expectedPosts.length || testCase.store});
        assert.deepEqual(answer.ref, ref);
        state = answer.state;
        rows = answer.rows;
      }
      report.lastState = terminal(state);
    }
    let effectApproval: string | undefined;
    if (testCase.store) {
      assert.equal(state.run_id, report.runId);
      assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(terminal(state)));
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.checkpoint?.kind, 'effect_set');
      const checkpoint = state.checkpoint?.id ?? state.checkpoint?.checkpoint_id;
      assert(checkpoint && !answered.has(checkpoint));
      assert.equal(report.requests, testCase.expectedPosts.length);
      assert.equal(journalCounts(journal).client_effect_row_receipt, 0);
      assert.deepEqual(await readdir(destination), []);
      if (entry === 'cli') {
        state = await native('approve-effect', 'approve', checkpoint, '--wait', '--json');
      } else {
        const answer = await sdk('approve', 'approve-effect', {checkpoint, kind: 'effect_set', nextCheckpoint: false});
        assert.deepEqual(answer.ref, ref);
        state = answer.state;
        rows = answer.rows;
      }
      effectApproval = checkpoint;
      report.lastState = terminal(state);
    }
    assert.equal(state.run_id, report.runId);
    assert.equal(state.status, 'succeeded', JSON.stringify(terminal(state)));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(report.requests, testCase.expectedPosts.length);
    assert.ifError(peerError);
    const beforeCold = journalCounts(journal);
    assert.equal(beforeCold.client_runs, 1);
    assert.equal(beforeCold.client_model_call_originals, testCase.expectedPosts.length);
    assert.equal(beforeCold.client_model_call_settlements, testCase.expectedPosts.length);
    const requestsBeforeCold = report.requests;
    const originalStore = await verifyStore();
    if (entry === 'cli') rows = await nativeRows('first-published-result', state.run_id);
    const cold = entry === 'cli' ? {state: await native('cold', 'status', state.run_id, '--json'),
      rows: await nativeRows('cold-result', state.run_id)} : await sdk('cold');
    const saved = await lookup('cold-lookup');
    assert.equal(lookupPhase(saved), 'ready');
    assert.deepEqual(saved.admission?.ref ?? saved.ref, ref);
    if (entry === 'sdk') assert.deepEqual(cold.ref, ref);
    assert.deepEqual(terminal(cold.state), {runId: report.runId, status: 'succeeded', stop: 'confirmed',
      available: true, error: undefined});
    assert.deepEqual(cold.rows, rows);
    const contentBody = originalStore?.contents ?? expectedContent;
    if (contentBody !== undefined) {
      const cid = 'sha256:' + createHash('sha256').update(contentBody).digest('hex');
      assert.equal(cold.rows.length, 1);
      const {name, content, media_type, size_bytes, row_count} = cold.rows[0];
      const bytes = Buffer.byteLength(contentBody);
      assert.deepEqual(Object.keys(cold.rows[0]).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
      assert.deepEqual([name, media_type, Number(size_bytes), Number(row_count)],
        ['one.jsonl', 'application/x-ndjson', bytes, 1]);
      assert.deepEqual([content.metadata.content_cid, content.metadata.media_type, Number(content.metadata.size_bytes)],
        [cid, media_type, bytes]);
    } else {
      assert.deepEqual(cold.rows, testCase.expectedRows);
    }
    if (!testCase.store) assert.deepEqual(await readdir(destination), []);
    assert.equal(new Set(Object.values(report.pids)).size, Object.keys(report.pids).length);
    assert.deepEqual(journalCounts(journal), beforeCold);
    assert.deepEqual(await verifyStore(), originalStore);
    assert.equal(report.requests, testCase.expectedPosts.length);
    assert.ifError(peerError);
    report.storage = beforeCold;
    report.verified = {approvals: answered.size, ...(effectApproval ? {effectApproval} : {}),
      cold: terminal(cold.state), rows: cold.rows,
      writes: testCase.store ? 1 : 0, coldAdditionalRequests: report.requests - requestsBeforeCold};
    report.phase = 'complete';
  } catch (error) {
    report.failure = {phase: report.phase, problem: diagnostic(error), peer: peerError && diagnostic(peerError)};
    // A failed public reply can still own a saved Run. Lookup once, then read
    // that Run using the same entry point. In particular, no retry of submit,
    // approve or STORE may fill a missing terminal or refusal.
    if ('submit' in report.pids) {
      try {
        const saved = await lookup('failure-lookup');
        const phase = lookupPhase(saved);
        if (phase === 'ready') {
          const runId = report.runId ?? saved.requestId;
          const state = entry === 'sdk' ? (await sdk('cold', 'failure-status')).state
            : runId ? await native('failure-status', 'status', runId, '--json') : undefined;
          report.coldFailure = state ? terminal(state) : {phase, unavailableRunId: true};
          if (state?.status === 'failed') {
            const observed = terminal(state);
            assert(state.terminal_error?.code && state.terminal_error.message);
            assert.equal(observed.stop, 'confirmed');
            assert.equal(observed.available, false);
            assert.equal(journalCounts(journal).public_index, 0);
            const retained = savedTerminal(journal, state.run_id);
            assert.deepEqual(retained, observed);
            // A CLI exit-1 reply can still contain the original failed Run.
            const primary = diagnostic(error);
            const output = typeof primary === 'object' && 'stdout' in primary ? primary.stdout : undefined;
            if (output?.trim()) {
              const original = JSON.parse(output) as State;
              assert.deepEqual(terminal(original), retained);
            }
            report.coldFailure = {phase, retained};
          }
        } else {
          const problem = saved.problem ?? saved.outcome?.problem;
          report.coldFailure = {phase, problem};
          if (phase === 'preparation_failed' || phase === 'not_accepted') {
            assert(problem);
            assert.equal(journalCounts(journal).client_runs, 0);
            assert.equal(report.requests, 0);
            assert.deepEqual(await readdir(destination), []);
          }
        }
      } catch (cold) {report.coldFailure = {observed: report.coldFailure, verification: diagnostic(cold)};}
    }
    try {report.storage = journalCounts(journal);} catch { /* Adoption may have refused before creating a Journal. */ }
    throw error;
  } finally {
    await new Promise<void>(resolve => {provider.close(() => resolve()); provider.closeAllConnections();});
  }
}

assert.equal(matrix.cases.length, 27);
assert.equal(matrix.modelImports.length, 14);
const allCases = [...matrix.cases, ...matrix.modelImports];
assert.equal(new Set(allCases.map(attempt => attempt.name)).size, allCases.length);
const cases = selection === '--additional-model-imports' ? matrix.modelImports : matrix.cases;
const reports: Report[] = [];
const failures: Error[] = [];
await Promise.all((['cli', 'sdk'] as const).map(async entry => {
  for (const testCase of cases) {
    const report: Report = {name: `${entry}-${testCase.name}`, phase: 'prepare', pids: {}, requests: 0};
    reports.push(report);
    try {
      await runCase(entry, testCase, report);
      console.log(`${report.name} succeeded`);
    } catch (error) {
      failures.push(new Error(`${report.name}: ${JSON.stringify(report.failure)}`, {cause: error}));
    }
  }
}));
await writeFile(join(scratch.path, 'report.json'), JSON.stringify({sourceSha, reports}, null, 2) + '\n');
if (failures.length) throw new AggregateError(failures, 'Installed Run shapes did not all complete');
assert.equal(reports.length, cases.length * 2);
scratch.passed();
