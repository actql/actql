// The installed File Effect uses the same adopted Model and original File
// for Account Allow and for a signed response to the Effect checkpoint.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {mkdir, readFile, realpath, rename, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {promisify} from 'node:util';
import {admitInstalledLocalRuntime} from '../../packages/native-cli/lib/local-runtime.mjs';
import localSqliteFormat from '../local-sqlite-format.json' with {type: 'json'};
import {canonicalText} from '../check-canonical-json.mjs';
import type {admitInstalledNativeArtifact} from '../native-cli-artifact-reader.mjs';
import {effectTargetSnapshot, observeInstalledModel} from '../native-cli-model-scenario.mjs';
import {prepareNativeNumericOperator} from '../test-native-cli-source-free-install.mjs';
import {writeAdoptedModelAuthorization} from './adopted-model-authorization.mjs';
import {nativeFiniteRunPolicyFixture, nativeFixtureContractCid} from './native-finite-run-policy.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';

const execFileAsync = promisify(execFile);
export const httpsRealization = 'https-source-query';

type InstalledModelContext = {
  artifact: Awaited<ReturnType<typeof admitInstalledNativeArtifact>>;
  consumer: string;
  platformPackage: string;
  sourceSha: string;
  scratch: {path: string};
  report: object[];
};

export const directFileEffectOperation = String.raw`
import assert from 'node:assert/strict';
import {readFile, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {join} from 'node:path';
import {syncBuiltinESMExports} from 'node:module';
import {connect} from '@actql/node';
import {getSubmissionOutcome, signCheckpointAnswer} from '@actql/sdk';

const [project, phase, handoff, fixture, mode, requestId] = process.argv.slice(1);
const crashAfterReceipt = phase === 'approve-crash';
const crashAfterPreparing = phase === 'prepare-crash';
const failSource = phase === 'fail-source';
const refuseSourceReturn = phase === 'refuse-source-return';
if (crashAfterReceipt || crashAfterPreparing || failSource) {
  const {renameSync} = await import('node:fs');
  const {DatabaseSync} = await import('node:sqlite');
  const {prepare, exec} = DatabaseSync.prototype;
  const watchedWrites = new WeakSet();
  let sourceRemoved = false;
  DatabaseSync.prototype.prepare = function (sql) {
    const statement = prepare.call(this, sql);
    const statementKind = failSource ? 'UPDATE' : 'INSERT INTO';
    if (sql.trim().toUpperCase().startsWith(statementKind)) {
      const {run} = statement;
      const database = this;
      statement.run = function (...args) {
        const result = run.apply(this, args);
        if ((crashAfterReceipt && args[0] === 'client_effect_row_receipt') ||
            (crashAfterPreparing && args[0] === 'client_submission_preparing_attempt')) {
          watchedWrites.add(database);
        }
        if (failSource && !sourceRemoved && args[0] === 'client_runs') {
          const body = args.findLast(value => value instanceof Uint8Array);
          if (JSON.parse(Buffer.from(body).toString()).physical_start_claimed) watchedWrites.add(database);
        }
        return result;
      };
    }
    return statement;
  };
  DatabaseSync.prototype.exec = function (sql) {
    const result = exec.call(this, sql);
    if (sql === 'ROLLBACK') watchedWrites.delete(this);
    if (sql === 'COMMIT' && watchedWrites.delete(this)) {
      // Stop after a durable submission or row receipt, or remove the input
      // after first start so the real Source open fails.
      if (!failSource) process.kill(process.pid, 'SIGKILL');
      else {
        const file = join(project, 'mock/data.json');
        renameSync(file, file + '.withheld');
        sourceRemoved = true;
      }
    }
    return result;
  };
}
const input = JSON.parse(fixture);
const modeled = input.modelDocumentPath !== undefined;
const fs = process.getBuiltinModule('node:fs');
const {renameSync, openSync, readSync, closeSync} = fs;
let refusedReturns = 0;
const readersAtEof = new Set();
const sourceReaders = new Set();
let replacements = 0;
const countReplacements = input.accountAllow || input.ordered || input.countDelegateReplacements;
if (countReplacements) {
  assert(modeled && mode === 'local');
  assert(['submit', 'approve', 'cold', 'replay'].includes(phase));
  assert(!input.accountAllow || phase === 'submit' || phase === 'cold');
  const target = join(fs.realpathSync(join(project, 'mock')), 'data.json');
  fs.renameSync = (from, to) => {
    renameSync(from, to);
    if (fs.realpathSync(to) === target) replacements++;
  };
}
const document = input.modelDocumentPath ?? input.documentPath ?? 'nullable-update.aql';
if (modeled) process.chdir(project);
const starts = [];
let decisions = 0;
let decisionPreview;
const authorization = {observe(name, detail) {
  if (name === 'physical_start_reserved') starts.push(detail.ref);
}, ...(input.decision === undefined ? {} : {async decide(view, {signal}) {
  assert.equal(phase, 'submit');
  assert.equal(view.boundary, 'effect_commit');
  assert.equal(view.tuple.operation, 'effect');
  assert.equal(view.tuple.connection, 'salesforce');
  assert.equal(view.tuple.resource, 'Account');
  assert.equal(view.subject.subject_cid, view.subjectArtifactCid);
  decisionPreview = view.subjectArtifactCid;
  assert.deepEqual(view.requiredClaims, ['effect_scope_approved']);
  assert.equal(view.answeringAuthorities.length, 1);
  await Promise.resolve();
  signal.throwIfAborted();
  decisions++;
  return {decision: input.decision, subject: view.subject,
    authority: view.answeringAuthorities[0], claims: view.requiredClaims};
}})};
const directory = modeled && !input.mockModelProject ? project : join(project, '.actql');
const answerFile = handoff + '.answer';
let host, server, client, currentAccount, deniedAccount;
async function checkFailedRun(run, state) {
  assert.equal(state.status, 'failed');
  if (failSource || (phase === 'cold-failed' && !input.overlappingTargets)) {
    assert.equal(state.result_available, false);
    assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_READ_UNAVAILABLE');
    assert.equal(state.terminal_error?.message, 'LocalOriginalSourceWorkUnavailable:source-filesystem');
  }
  if (input.overlappingTargets) {
    assert.equal(state.terminal_error.code, 'ACTQL_E_EFFECT_TARGET_REFUSED');
    assert.equal(state.result_available, false);
    assert.equal((await client.checkpoints()).items.length, 0);
  }
  assert.equal(state.control.physical_stop, 'confirmed');
  await assert.rejects(run.result(input.resultName).all());
}
try {
  if (mode === 'local') {
    client = await connect({mode,
      ...(input.mockModelProject && (phase === 'submit' || refuseSourceReturn) ? {profile: 'mock'} : {}),
      installation: {directory, authorization}});
  } else {
    assert.equal(mode, 'remote');
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const accountWire = await readFile(join(directory, 'source/account.json'));
    const account = JSON.parse(accountWire);
    const principal = account.account_id;
    const {connection, realization} = input.https;
    if (!modeled) {
      const runGrant = account.entries.find(entry => entry.entry_id === 'local-run');
      assert(runGrant.operation.any_of.includes('resolve'));
      runGrant.operation.any_of = runGrant.operation.any_of.filter(operation => operation !== 'resolve');
      deniedAccount = Buffer.from(JSON.stringify(account));
    }
    currentAccount = accountWire;
    host = await openInstalledRemoteHttpHost({directory,
      authenticate: header => header === 'Bearer file-effect-check' ? principal : undefined,
      authorization: {...authorization, principal, connection, realization,
        currentAccount: subject => subject === principal ? currentAccount : undefined}});
    const [key, cert] = await Promise.all((input.tls ?? ['host.key', 'host.crt'].map(name => join(project, name)))
      .map(name => readFile(name)));
    server = createServer({key, cert}, host.handler);
    await new Promise((resolve, reject) => {server.once('error', reject); server.listen(0, '127.0.0.1', resolve);});
    client = await connect({mode, endpoint: 'https://127.0.0.1:' + server.address().port + '/',
      token: 'file-effect-check', durability: 'durable'});
  }
  if (crashAfterPreparing || phase === 'cancel-prepared' || phase === 'cold-prepared-cancelled') {
    const source = await readFile(join(project, document), 'utf8');
    const submit = submissionRef => client.run(source, {
      format: input.format, stopBefore: 'commit', submissionRef,
      parameterDeclarations: input.parameterDeclarations, parameters: input.parameters,
    });
    if (crashAfterPreparing) {
      const submissionRef = client.newSubmission({nonce: 'cancel-before-run'});
      await writeFile(handoff, JSON.stringify(submissionRef), {flag: 'wx'});
      await submit(submissionRef);
      assert.fail('Submission should stop after the Preparing commit');
    }
    const submissionRef = JSON.parse(await readFile(handoff, 'utf8'));
    assert.match(requestId, /^sha256:[0-9a-f]{64}$/u);
    if (phase === 'cancel-prepared') {
      const preparing = await client.lookupSubmission(submissionRef);
      assert.equal(preparing.kind, 'preparing');
      const cancellation = await client.cancelRequest(requestId);
      assert.equal(cancellation.kind, 'accepted');
      assert.equal(cancellation.ref, undefined);
    } else {
      const cancellation = await client.cancelRequest(requestId);
      assert.equal(cancellation.kind, 'already_requested');
      assert.equal(cancellation.ref, undefined);
    }
    const cancelled = await client.lookupSubmission(submissionRef);
    assert.deepEqual(cancelled, {
      kind: 'preparation_failed', submissionRef,
      intentCid: cancelled.intentCid,
      problem: {code: 'ClientRequestCancelled', classification: 'operation_failed'},
    });
    assert.match(cancelled.intentCid, /^sha256:[0-9a-f]{64}$/u);
    await assert.rejects(submit(submissionRef), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      assert.deepEqual(error.outcome, cancelled);
      return true;
    });
    assert.deepEqual(starts, []);
    console.log(JSON.stringify(cancelled));
  } else if (phase === 'submit' || failSource || refuseSourceReturn) {
    const identity = input.cancelRequestName === undefined
      ? {submissionRef: client.newSubmission({nonce: 'direct-file-effect'})}
      : {requestId: input.cancelRequestName};
    const source = await readFile(join(project, document), 'utf8');
    if (input.withoutInfer) {
      const checked = await client.check(JSON.parse(source), {kind: 'program', scope: 'bound_input'});
      assert.equal(checked.outcome, 'completed');
      assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked));
      assert.deepEqual(starts, []);
    }
    if (refuseSourceReturn) {
      assert(modeled && input.mockModelProject && mode === 'local');
      const target = fs.realpathSync(join(project, 'mock/data.json'));
      fs.openSync = (path, flags, ...args) => {
        const fd = openSync(path, flags, ...args);
        if (path === target && (flags & fs.constants.O_NONBLOCK) !== 0) sourceReaders.add(fd);
        return fd;
      };
      fs.readSync = (fd, ...args) => {
        const read = readSync(fd, ...args);
        if (read === 0 && sourceReaders.has(fd)) readersAtEof.add(fd);
        return read;
      };
      fs.closeSync = fd => {
        if (readersAtEof.has(fd)) {
          refusedReturns++;
          throw Object.assign(new Error('Original Query reader return refused'), {code: 'EIO'});
        }
        closeSync(fd);
        sourceReaders.delete(fd);
      };
      syncBuiltinESMExports();
    }
    const submit = input.ordered ? client.run(JSON.parse(source), identity) :
      client.run(source, {
        format: input.format, ...(modeled || input.decision !== undefined ? {} : {stopBefore: 'commit'}), ...identity,
        parameterDeclarations: input.parameterDeclarations, parameters: input.parameters,
      });
    if (refuseSourceReturn) {
      await assert.rejects(submit, {code: 'SubmissionUnknown'});
      assert.equal(refusedReturns, 1);
      assert.equal(readersAtEof.size, 1);
      assert.equal(starts.length, 1);
      console.log(JSON.stringify({refusedReturns}));
    } else if (input.decision === 'reject') {
      const run = await submit;
      const state = await run.status();
      assert.equal(state.status, 'failed');
      assert.equal(state.result_available, false);
      assert.equal((await client.checkpoints()).items.length, 0);
      await assert.rejects(run.result(input.resultName).all());
      assert.equal(decisions, 1);
      console.log(JSON.stringify(run.ref));
    } else if (failSource || input.overlappingTargets) {
      const run = await submit;
      const {submissionRef} = identity;
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, run.ref);
      const state = input.overlappingTargets ? await run.wait() : await run.status();
      await checkFailedRun(run, state);
      assert.deepEqual(starts, [run.ref]);
      await writeFile(handoff, JSON.stringify({submissionRef, ref: run.ref, runId: state.run_id}), {flag: 'wx'});
      console.log(JSON.stringify(run.ref));
    } else if (input.accountAllow) {
      const run = await submit;
      const {submissionRef} = getSubmissionOutcome(run);
      const state = await run.wait({signal: AbortSignal.timeout(15000)});
      assert.equal(state.status, 'succeeded');
      assert.equal(state.result_available, true);
      assert.equal(state.checkpoint ?? null, null);
      assert.deepEqual(await client.checkpoints(), {items: []});
      assert.deepEqual(starts, [run.ref]);
      const rows = await run.result(input.resultName).all();
      assert.deepEqual(rows, input.expectedRows);
      await writeFile(handoff, JSON.stringify({submissionRef, ref: run.ref, runId: state.run_id}), {flag: 'wx'});
      console.log(JSON.stringify({ref: run.ref, state, rows, replacements}));
    } else {
      const run = await submit;
      const {submissionRef} = getSubmissionOutcome(run);
      const state = modeled ? await run.wait({signal: AbortSignal.timeout(15000)}) : await run.status();
      assert.equal(state.status, 'waiting_checkpoint');
      if (input.ordered || input.withoutInfer) assert.equal(state.control?.physical_stop, 'confirmed');
      if (input.decision !== undefined) {
        assert.equal(decisions, 1);
        const {items} = await client.checkpoints();
        assert.equal(items.length, 1);
        assert.equal(items[0].kind, 'effect_set');
        assert.equal(items[0].requiredArtifact.cid, decisionPreview);
      }
      assert.deepEqual(starts, [run.ref]);
      if (modeled || input.documentPath !== undefined) {
        const {items} = await client.checkpoints();
        assert.equal(items.length, 1);
        assert.equal(items[0].kind, 'effect_set');
        assert.equal(items[0].checkpointId, state.checkpoint.id);
        assert.equal(items[0].checkpointCid, state.checkpoint.checkpoint_cid);
        assert.equal(state.result_available, false);
      }
      await writeFile(handoff, JSON.stringify({submissionRef, ref: run.ref, checkpoint: state.checkpoint.id,
        ...(input.ordered ? {checkpointCid: state.checkpoint.checkpoint_cid} : {}), runId: state.run_id}),
        {flag: 'wx'});
      console.log(JSON.stringify(modeled ? {ref: run.ref, state, replacements} : run.ref));
    }
  } else {
    const {submissionRef, ref, checkpoint, checkpointCid, runId} = JSON.parse(await readFile(handoff, 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    const run = await client.attach(ref);
    let resolution;
    let approvedCheckpointStop;
    const cancelling = phase === 'cancel-request' || phase === 'cancel-run' || phase === 'cold-cancelled';
    if (cancelling) {
      const cancelRequest = () => client.cancelRequest(input.cancelRequestName);
      const cancelRun = async () => (await run.cancel()).cancellation;
      if (phase === 'cold-cancelled') {
        assert.equal((await cancelRequest()).kind, 'already_terminal');
        assert.equal((await cancelRun()).kind, 'already_terminal');
      } else {
        assert.equal((await run.status()).status, 'waiting_checkpoint');
        const cancel = phase === 'cancel-request' ? cancelRequest : cancelRun;
        if (mode === 'remote' && phase === 'cancel-request') {
          const authorized = currentAccount;
          const withoutCancel = JSON.parse(authorized);
          const runGrant = withoutCancel.entries.find(entry => entry.entry_id === 'local-run');
          runGrant.operation.any_of = runGrant.operation.any_of.filter(operation => operation !== 'cancel');
          currentAccount = Buffer.from(JSON.stringify(withoutCancel));
          try {
            const waiting = await client.checkpoints({checkpointId: checkpoint});
            assert.equal(waiting.items.length, 1);
            assert.equal(waiting.items[0].checkpointId, checkpoint);
            await assert.rejects(cancel(), {code: 'ClientRequestCancellationDenied', status: 403});
            assert.deepEqual(await client.checkpoints({checkpointId: checkpoint}), waiting);
            assert.equal((await run.status()).status, 'waiting_checkpoint');
          } finally {
            currentAccount = authorized;
          }
        }
        const result = await cancel();
        assert.equal(result.kind, 'accepted');
        assert.deepEqual(result.ref, ref);
      }
    } else if (phase === 'approve' || phase === 'approve-crash') {
      const waiting = await run.status();
      assert.equal(waiting.status, 'waiting_checkpoint');
      if (modeled) {
        assert.equal(waiting.run_id, runId);
        assert.equal(waiting.result_available, false);
      }
      if (input.withoutInfer) {
        assert.equal(waiting.checkpoint.kind, 'effect_set');
        assert.equal(waiting.checkpoint.id, checkpoint);
        assert.equal(waiting.control?.physical_stop, 'confirmed');
        approvedCheckpointStop = {runId: waiting.run_id,
          checkpointCid: waiting.checkpoint.checkpoint_cid, physicalStop: waiting.control.physical_stop};
      }
      if (input.ordered) {
        if (input.cliEntry) assert.equal(waiting.control?.physical_stop, 'confirmed');
        const {items} = await client.checkpoints({checkpointId: checkpoint});
        assert.deepEqual(items.map(({kind, checkpointId, checkpointCid}) => [kind, checkpointId, checkpointCid]),
          [['effect_set', checkpoint, checkpointCid]]);
      }
      let answer, conflictingAnswer;
      const target = join(project, 'mock/data.json');
      const targetOriginal = async () => ({
        bytes: await readFile(target),
        inode: (await stat(target, {bigint: true})).ino,
      });
      if (mode === 'remote') {
        const {items} = await client.checkpoints({checkpointId: checkpoint});
        assert.equal(items.length, 1);
        const [summary] = items;
        assert.equal(summary.checkpointId, checkpoint);
        assert.equal(summary.checkpointCid, waiting.checkpoint.checkpoint_cid);
        const key = createPrivateKey(await readFile(join(directory, 'state/local-signing-key.pem')));
        const publicKey = createPublicKey(key).export({format: 'der', type: 'spki'}).subarray(-32);
        const keyId = 'sha256:' + createHash('sha256').update(JSON.stringify({
          algorithm: 'ed25519', public_key: publicKey.toString('base64'),
          version: 'actql-local-signing-public-key/0.1',
        })).digest('hex');
        const signer = {keyId, reviewerId: JSON.parse(currentAccount).account_id, authorityScopeCid: ref.authorityScopeCid,
          sign: bytes => sign(null, bytes, key)};
        const approved = await signCheckpointAnswer(summary, 'approved', signer);
        if (deniedAccount) {
          const before = await targetOriginal();
          const authorized = currentAccount;
          currentAccount = deniedAccount;
          try {
            await assert.rejects(client.resolveCheckpoints([approved]), {code: 'CheckpointAnswerDenied', status: 403});
            assert.equal((await run.status()).status, 'waiting_checkpoint');
            assert.deepEqual(await targetOriginal(), before);
          } finally {
            currentAccount = authorized;
          }
          conflictingAnswer = await signCheckpointAnswer(summary, 'rejected', signer);
        }
        answer = await client.resolveCheckpoints([approved]);
        assert.deepEqual(answer.signed, [approved]);
      } else {
        answer = await client.approve(checkpoint);
      }
      assert.equal(answer.results.length, 1);
      [resolution] = answer.results;
      assert.equal(resolution.status, 'committed');
      assert.equal(resolution.decision, 'approved');
      if (conflictingAnswer) {
        const replacement = await targetOriginal();
        assert.deepEqual((await client.resolveCheckpoints(answer.signed)).results, [{...resolution, status: 'duplicate'}]);
        const {results} = await client.resolveCheckpoints([conflictingAnswer]);
        assert.equal(results.length, 1);
        assert.equal(results[0].status, 'conflicting');
        assert.deepEqual(await targetOriginal(), replacement);
      }
      if (modeled) {
        assert.equal(answer.signed.length, 1);
        assert.equal(resolution.checkpointCid, waiting.checkpoint.checkpoint_cid);
        if (!input.ordered) {
          await writeFile(answerFile, JSON.stringify({signed: answer.signed, resolution}), {flag: 'wx', mode: 0o600});
        }
      }
    } else if (phase === 'replay') {
      const saved = JSON.parse(await readFile(answerFile, 'utf8'));
      const replay = await client.resolveCheckpoints(saved.signed);
      assert.deepEqual(replay.results, [{...saved.resolution, status: 'duplicate'}]);
      [resolution] = replay.results;
    }
    if (phase === 'recover') {
      await assert.rejects(run.result(input.resultName).all());
      assert.equal((await run.reconcile()).status, 'succeeded');
    }
    const state = modeled && phase === 'approve'
      ? await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)}) : await run.status();
    let rows;
    if (cancelling) {
      assert.equal(state.status, 'cancelled');
      assert.equal(state.control.cancellation_requested, true);
      assert.deepEqual(await client.checkpoints({checkpointId: checkpoint}), {items: []});
      await assert.rejects(run.result(input.resultName).all());
    } else if (phase === 'cold-failed') {
      assert.equal(state.run_id, runId);
      await checkFailedRun(run, state);
    } else {
      assert.equal(state.status, 'succeeded');
      rows = await run.result(input.resultName).all();
      assert.deepEqual(rows, input.expectedRows);
      if (modeled || input.documentPath !== undefined) {
        assert.equal(state.run_id, runId);
        assert.equal(state.result_available, true);
        if (phase === 'cold') {
          const inspection = await run.inspect();
          assert.equal(inspection.run_state.run_id, runId);
          assert.equal(inspection.run_state.status, 'succeeded');
        }
      }
    }
    assert.deepEqual(starts, []);
    if (input.accountAllow) {
      assert.equal(state.checkpoint ?? null, null);
      assert.deepEqual(await client.checkpoints(), {items: []});
    }
    console.log(JSON.stringify(modeled ? {ref: run.ref, state, rows, resolution, replacements,
      approvedCheckpointStop} : run.ref));
  }
} finally {
  try {
    if (refuseSourceReturn && client) await assert.rejects(client.close(), {code: 'ClientCleanupPending'});
    else await client?.close();
  } finally {
    if (refuseSourceReturn) {
      fs.openSync = openSync;
      fs.readSync = readSync;
      fs.closeSync = closeSync;
      syncBuiltinESMExports();
      for (const fd of sourceReaders) closeSync(fd);
    }
    if (server) {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    }
    await host?.close();
    if (countReplacements) fs.renameSync = renameSync;
  }
}
if (input.accountAllow) assert.equal(replacements, phase === 'submit' ? 1 : 0);
if (input.ordered || input.countDelegateReplacements) assert.equal(replacements, phase === 'approve' ? 1 : 0);
`;

export async function adoptInstalledModelClient(project: string, runtime: string, environment: NodeJS.ProcessEnv,
  https: boolean, {fileEffect = false, requireModelApproval = false, accountAllow = false,
    installModelAuthorization = true} = {}) {
  const source = join(project, 'source');
  await mkdir(source, {mode: 0o700});
  const read = async (directory: string, name: string) => JSON.parse(await readFile(join(directory, name), 'utf8'));
  const configuration = await read(project, 'operator.json');
  const local = configuration.native.local;
  if (fileEffect) {
    // Select the same File originals used by the Native CLI Effect scenario.
    local.source_file = 'config.json';
    configuration.native.source = {kind: 'declared_file', data_file: join(project, 'mock/data.json'),
      connections: await readFile(join(project, 'connectors.json'), 'utf8'),
      catalog: await readFile(join(project, 'mock/catalog.json'), 'utf8')};
  }
  if (fileEffect) {
    assert(environment.HOME);
    const operator = join(environment.HOME, '.config', 'actql');
    await mkdir(operator, {recursive: true, mode: 0o700});
    await writeFile(join(operator, 'host.json'), await readFile(join(project, 'host.json')), {mode: 0o600});
  }
  const credentials = await Promise.all(local.model_http_installations.map(async (installation: {credential_installation: string}) =>
    (await read(project, installation.credential_installation)).native.preparation_credential.credential_file as string));
  const files: string[] = [...local.installation_files, 'environment.json', 'account.json', ...credentials];
  await Promise.all(files.map(name => rename(join(project, name), join(source, name))));
  const account = await read(source, 'account.json');
  const grant = (id: string, resource: string, operation: string, principal = local.principal) => ({
    entry_id: id, outcome: 'allow', principal: {any_of: [principal]}, connection: {any_of: [local.connection]},
    resource: {any_of: [resource]}, operation: {any_of: [operation]}, exclusions: [],
  });
  if (installModelAuthorization) {
    const authorization = await writeAdoptedModelAuthorization(source, local.principal, local.connection);
    local.model_authorization_file = authorization.file;
    local.installation_files.push(...authorization.files);
    account.entries.push(grant('joined-model-issuer', 'credential/' + authorization.issuer, 'issue'),
      grant('joined-model-attestation', 'key/' + authorization.hostKey, 'sign', authorization.attester));
  }
  local.installation_files.sort();
  if (requireModelApproval && installModelAuthorization && !https) {
    account.entries.push(grant('joined-model-reviewer-proof', 'key/direct-model-reviewer-key', 'sign'));
  }
  if (requireModelApproval) {
    const modeled = account.entries.filter((entry: {operation: {any_of: string[]}}) => entry.operation.any_of.includes('infer'));
    assert.equal(modeled.length, local.model_http_installations.length);
    for (const entry of modeled) {
      entry.operation.any_of = entry.operation.any_of.filter((operation: string) => operation !== 'infer');
      account.entries.push({...entry, entry_id: entry.entry_id + '-approval', outcome: 'delegate', operation: {any_of: ['infer']}});
    }
  }
  if (accountAllow) {
    assert(fileEffect);
    const targets = account.entries.filter((entry: {operation: {any_of: string[]}}) =>
      entry.operation.any_of.includes('effect'));
    assert.equal(targets.length, 1);
    const [target] = targets;
    assert.deepEqual(target.operation.any_of, ['effect']);
    assert.deepEqual(target.connection.any_of, ['salesforce']);
    assert.deepEqual(target.resource.any_of, ['Opportunity']);
    assert.equal(target.outcome, 'delegate');
    target.outcome = 'allow';
  }
  if (!fileEffect) account.entries.push(grant('joined-model-resolve', 'run', 'resolve'));
  const selected: Record<string, unknown> = {'config.json': configuration, 'account.json': account};
  if (https) account.entries.push(grant('joined-model-https-submit', httpsRealization, 'write'));
  if (https && !fileEffect) {
    const run = await read(source, 'run.json');
    const {dependencies, profile, retainedPolicy} = nativeFiniteRunPolicyFixture(run.native.run.source_free.result_policy_cid, true);
    run.native.run.retention_policy_wire = canonicalText(retainedPolicy);
    const reads = await Promise.all(['read.json', 'file-read.json'].map(async name => {
      const document = await read(source, name);
      document.native.result_read.run_policy_profile_cid = nativeFixtureContractCid(profile);
      return [name, document] as const;
    }));
    Object.assign(selected, {'run.json': run, 'profile.json': profile, 'retention.json': dependencies}, Object.fromEntries(reads));
  }
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
  await Promise.all(Object.entries(selected).map(([name, body]) => writeFile(join(source, name), canonicalText(body), {mode: 0o600})));
  await adoptNativeLocalForTest({directory: project, configurationDirectory: source, runtime,
    environment, initializeSigning: true, cwd: fileEffect ? project : undefined});
}

export async function installedModelInputs({artifact, platformPackage, sourceSha, scratch, report}: InstalledModelContext,
  name: string, maxRows: number, additionalResultNames: string[]) {
  const metadata = artifact.localRuntime;
  assert(metadata);
  const original = admitInstalledLocalRuntime({root: platformPackage, expected: {
    sourceSha, platform: artifact.platform, localRuntimeSha256: metadata.sha256,
  }, metadata});
  const files = new Map(await Promise.all(original.assets.map(async entry =>
    [entry.role, await readFile(join(platformPackage, entry.path), 'utf8')] as const)));
  const resultPolicy = files.get('result-policy');
  const sqlite = original.libraries.find(item => item.role === 'sqlite');
  const crypto = original.libraries.find(item => item.role === 'crypto');
  assert(resultPolicy && sqlite && crypto);
  const assets = {...Object.fromEntries(files), 'result-policy': resultPolicy};
  const runtimeWire = await readFile(join(platformPackage, metadata.path), 'utf8');
  const root = join(scratch.path, name);
  const home = join(await realpath(scratch.path), 'home-' + name);
  await mkdir(home, {mode: 0o700});
  const binary = join(platformPackage, 'bin/actql-native-client');
  const environment = {...process.env, HOME: home, ACTQL_TEST_NATIVE_LOCAL_CLI: binary};
  return {root, binary, environment, assets, runtimeSha256: metadata.sha256, records: report,
    prepareProject: (project: string) => prepareNativeNumericOperator({project, assets, runtimeWire, maxRows,
      libraries: {sqlite: join(platformPackage, sqlite.path), crypto: join(platformPackage, crypto.path)},
      additionalResultNames})};
}

const controlledFileModelEffect = String.raw`
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {connect} from '@actql/node';

const [project, document, modelAuthorization] = process.argv.slice(1);
process.chdir(project);
const client = await connect({mode: 'local', installation: {directory: project}});
try {
  const input = await readFile(document, 'utf8');
  const checked = await client.check(input, {kind: 'text', format: 'aql-text', scope: 'bound_input'});
  assert.equal(checked.outcome, 'completed');
  assert.equal(checked.report.verdict, 'verified');
  assert.equal(checked.report.runnable.verdict, 'yes');
  const submissionRef = client.newSubmission({nonce: 'controlled-file-model-effect'});
  const submit = client.run(input, {format: 'aql-text', stopBefore: 'commit', submissionRef});
  if (modelAuthorization === 'configured') {
    await assert.rejects(submit, {code: 'SubmissionUnknown'});
    assert.equal((await client.checkpoints()).items.length, 0);
  } else {
    const run = await submit;
    const state = await run.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(state.status, 'waiting_checkpoint');
    assert.equal(state.result_available, false);
    const {items} = await client.checkpoints();
    assert.equal(items.length, 1);
    assert.equal(items[0].kind, 'effect_set');
    assert.equal(items[0].checkpointId, state.checkpoint.id);
  }
} finally {
  await client.close();
}
`;

// Use the declared File and controlled HTTP Model from the Native file
// Effect. Both cases omit the Model approval installation; the configured
// Account requires approval, while the other Account allows the call.
export async function checkControlledFileModelEffect(context: InstalledModelContext) {
  const failures: unknown[] = [];
  for (const modelAuthorization of ['absent', 'configured'] as const) {
    const name = 'controlled-file-model-effect-sdk-' + modelAuthorization;
    const configured = modelAuthorization === 'configured';
    try {
      const inputs = await installedModelInputs(context, name, 100, []);
      await observeInstalledModel({...inputs, fileModelEffect: true, installedClientEffect: {
        refusedBeforeProvider: configured,
        adopt: project => adoptInstalledModelClient(project, context.platformPackage, inputs.environment,
          false, {fileEffect: true, requireModelApproval: configured, installModelAuthorization: false}),
        async verify(project, certificate, fixture, providerCalls) {
          assert.equal(fixture.format, 'aql');
          const settings = JSON.parse(await readFile(join(project, 'source/config.json'), 'utf8'));
          const target = join(project, 'mock/data.json');
          assert.equal(settings.native.source.kind, 'declared_file');
          assert.equal(settings.native.source.data_file, target);
          assert.equal(settings.native.local.source_file, 'config.json');
          assert.equal(settings.native.local.model_authorization_file, undefined);
          const account = JSON.parse(await readFile(join(project, 'source/account.json'), 'utf8'));
          const infer = account.entries.filter((entry: {operation: {any_of: string[]}}) =>
            entry.operation.any_of.includes('infer'));
          assert.equal(infer.length, 1);
          assert.equal(infer[0].outcome, configured ? 'delegate' : 'allow');
          const before = await effectTargetSnapshot(target);
          assert.equal(before.bytes, fixture.before);
          await execFileAsync(process.execPath, ['--input-type=module', '-e', controlledFileModelEffect,
            project, fixture.document, modelAuthorization], {cwd: context.consumer, timeout: 30000,
            env: {...inputs.environment, NODE_EXTRA_CA_CERTS: certificate}});
          const modelCalls = configured ? 0 : 1;
          assert.equal(providerCalls(), modelCalls);
          assert.deepEqual(await effectTargetSnapshot(target), before);
          const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
          const journal = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
          try {
            const count = journal.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
            assert.equal(count.get('client_model_call_originals')?.total, modelCalls);
            assert.equal(count.get('client_model_call_settlements')?.total, modelCalls);
            assert.equal(count.get('client_effect_row_receipt')?.total, 0);
          } finally {
            journal.close();
          }
          return {case: name, modelCalls, writes: 0};
        },
      }});
      context.report.push({case: name, outcome: 'passed', modelCalls: configured ? 0 : 1, writes: 0});
    } catch (cause) {
      failures.push(new Error(name, {cause}));
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed controlled Model Effect approval');
}

export async function checkColdAllowedFileReceipt(project: string, runId: string,
  target: Awaited<ReturnType<typeof effectTargetSnapshot>>) {
  const configuration = JSON.parse(await readFile(join(project, 'source/account.json'), 'utf8'));
  const accountCid = nativeFixtureContractCid(configuration);
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const records = database.prepare('SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = ?');
    const original = (namespace: string) => {
      const entries = records.all(namespace);
      assert.equal(entries.length, 1, namespace);
      return JSON.parse(String(entries[0].wire));
    };
    const run = original('client_runs');
    assert.equal(JSON.parse(run.run_definition).run_id, runId);
    const observation = JSON.parse(run.run_observation_originals);
    assert.equal(JSON.parse(observation.authorization).host_policy_cid, accountCid);
    const receipt = original('client_effect_response_meta');
    assert.equal(receipt.backend_kind, 'json_file');
    assert.equal(receipt.account_configuration_cid, accountCid);
    assert(!Object.hasOwn(receipt, 'resolution_cid'));
    assert.equal(receipt.replacement_status, 'acknowledged');
    assert.equal(receipt.replacement_physical_sha256, target.sha256);
    assert.deepEqual(receipt.replacement_generation, {device: target.device, inode: target.inode, size: target.size});
    const row = original('client_effect_row_receipt');
    assert.equal(row.local_operation_receipt_cid, receipt.receipt_cid);
    assert.equal(row.dispatch_entry_cid, receipt.dispatch_entry_cid);
    return {checkpoint: run.checkpoint, checkpoints: records.all('client_checkpoint_id_index').length,
      receiptCid: receipt.receipt_cid, dispatchCid: receipt.dispatch_entry_cid};
  } finally {
    database.close();
  }
}

export async function checkDirectFileModelEffect(context: InstalledModelContext, mode: 'local' | 'remote',
  authority: 'allow' | 'delegate' = 'delegate',
  {ordered = false, entry = 'sdk', withoutInfer = false}:
    {ordered?: boolean; entry?: 'cli' | 'sdk'; withoutInfer?: boolean} = {}) {
  const {consumer, platformPackage, report} = context;
  const accountAllow = authority === 'allow';
  assert(!ordered || (mode === 'local' && authority === 'delegate'));
  assert(!withoutInfer || (mode === 'local' && !ordered && authority === 'delegate'));
  assert(ordered || withoutInfer || entry === 'sdk');
  const orderedName = entry === 'cli' ? 'ordered-file-model-effect-cli' : 'ordered-file-model-effect';
  const name = withoutInfer ? 'file-effect-with-unused-model-' + entry
    : ordered ? orderedName : 'direct-file-model-effect-' + mode + (accountAllow ? '-allow' : '');
  const inputs = await installedModelInputs(context, name, ordered || withoutInfer ? 16 : 100, []);
  const expectedModelCalls = withoutInfer ? 0 : ordered ? 2 : 1;
  const sourceResultImport = mode === 'local' && authority === 'delegate' && !ordered && !withoutInfer;
  const evidence = await observeInstalledModel({...inputs, fileModelEffect: true,
    dependent: ordered ? 'completed' : null, installedClientEffect: {
    sourceResultImport, withoutInfer,
    adopt: project => adoptInstalledModelClient(project, platformPackage, inputs.environment, mode === 'remote',
      {fileEffect: true, accountAllow}),
    async verify(project, certificate, fixture, providerCalls) {
      const target = join(project, 'mock/data.json');
      const handoff = join(project, 'effect-reference.json');
      assert.equal(fixture.format, ordered || sourceResultImport || withoutInfer ? 'json' : 'aql');
      const input = {accountAllow, ordered, withoutInfer, cliEntry: entry === 'cli',
        countDelegateReplacements: sourceResultImport || withoutInfer,
        modelDocumentPath: fixture.document, format: fixture.format === 'json' ? 'json' : 'aql-text', resultName: fixture.resultName,
        expectedRows: fixture.rows, https: {connection: 'cli', realization: httpsRealization},
        tls: [join(dirname(certificate), 'key.pem'), certificate]};
      const step = async (phase: 'submit' | 'approve' | 'cold' | 'replay') => {
        const child = execFileAsync(process.execPath, ['--input-type=module', '-e', directFileEffectOperation,
          project, phase, handoff, JSON.stringify(input), mode], {cwd: consumer, timeout: 30000,
          env: {...inputs.environment, NODE_EXTRA_CA_CERTS: certificate}});
        const {stdout} = await child;
        assert(child.child.pid);
        return {...JSON.parse(stdout), pid: child.child.pid, modelCalls: providerCalls()};
      };
      const before = await effectTargetSnapshot(target);
      assert.equal(before.bytes, fixture.before);
      const submitThroughCli = async () => {
        const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
        assert(runtime);
        const native = (args: string[]) => execFileAsync(inputs.binary, [
          '--mode', 'local', '--config-root', join(project, 'source'), '--config-file', 'config.json',
          '--input-root', project, ...args,
        ], {cwd: project, timeout: 30000,
          env: {...inputs.environment, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}});
        if (withoutInfer) {
          const checked = await native(['--config', join(project, 'actql.config.json'),
            'check', '--format', 'json', '--program-file', fixture.document, '--json']);
          const result = JSON.parse(checked.stdout);
          assert.equal(result.outcome, 'completed');
          assert.equal(result.report.verdict, 'verified', JSON.stringify(result));
          assert.equal(providerCalls(), 0);
          assert.deepEqual(await effectTargetSnapshot(target), before);
        }
        const nonce = withoutInfer ? 'file-effect-with-unused-model' : 'ordered-file-model-effect';
        const issued = await native(['new-submission', '--request-id', nonce]);
        const submissionRef = JSON.parse(issued.stdout);
        const reference = 'effect-submission.json';
        await writeFile(join(project, reference), JSON.stringify(submissionRef), {flag: 'wx'});
        const started = native(['--config', join(project, 'actql.config.json'),
          'run', fixture.document, '--format', 'json', '--stop-before', 'commit',
          '--submission-ref-file', reference, '--operation-attempt-id', nonce, '--json']);
        const state = JSON.parse((await started).stdout);
        assert(started.child.pid);
        assert.equal(state.status, 'waiting_checkpoint');
        assert.equal(state.result_available, false);
        if (withoutInfer) {
          assert.equal(state.checkpoint.kind, 'effect_set');
          assert.equal(state.control?.physical_stop, 'confirmed');
        }
        const {checkpoint_id: checkpoint, checkpoint_cid: checkpointCid} = state.checkpoint;
        assert.match(checkpointCid, /^sha256:[0-9a-f]{64}$/u);
        const lookedUp = await native(['lookup-submission', '--submission-ref-file', reference]);
        const lookup = JSON.parse(lookedUp.stdout);
        assert.equal(lookup.phase, 'ready');
        assert.match(lookup.ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
        await writeFile(handoff, JSON.stringify({submissionRef, ref: lookup.ref, checkpoint, checkpointCid,
          runId: state.run_id}), {flag: 'wx'});
        return {ref: lookup.ref, state, pid: started.child.pid, modelCalls: providerCalls()};
      };
      const submitted = entry === 'cli' ? await submitThroughCli() : await step('submit');
      assert.equal(submitted.modelCalls, expectedModelCalls);
      let approved;
      if (accountAllow) {
        assert.equal(submitted.replacements, 1);
        assert.deepEqual(submitted.rows, fixture.rows);
      } else {
        assert.deepEqual(await effectTargetSnapshot(target), before);
        approved = await step('approve');
        assert.equal(approved.modelCalls, expectedModelCalls);
      }
      const applied = await effectTargetSnapshot(target);
      assert.equal(applied.bytes, fixture.after);
      assert.notEqual(applied.inode, before.inode);
      const cold = await step('cold');
      assert.equal(cold.modelCalls, expectedModelCalls);
      assert.deepEqual(await effectTargetSnapshot(target), applied);
      let replay;
      if (accountAllow) {
        assert.equal(cold.replacements, 0);
        assert.notEqual(cold.pid, submitted.pid);
        const receipt = await checkColdAllowedFileReceipt(project, submitted.state.run_id, applied);
        assert.equal(receipt.checkpoint, null);
        assert.equal(receipt.checkpoints, 0);
      } else if (ordered || withoutInfer) {
        if (entry === 'sdk') assert.equal(submitted.replacements, 0);
        assert.deepEqual([approved.replacements, cold.replacements], [1, 0]);
        assert.equal(new Set([submitted.pid, approved.pid, cold.pid]).size, 3);
      } else {
        replay = await step('replay');
        assert.equal(replay.modelCalls, 1);
        assert.deepEqual(await effectTargetSnapshot(target), applied);
        assert.equal(new Set([submitted.pid, approved.pid, cold.pid, replay.pid]).size, 4);
        if (sourceResultImport) {
          assert.deepEqual([submitted.replacements, approved.replacements, cold.replacements, replay.replacements],
            [0, 1, 0, 0]);
        }
      }
      const completedSteps = accountAllow ? [cold] : ordered || withoutInfer ? [approved, cold] : [approved, cold, replay];
      for (const completed of completedSteps) {
        assert.deepEqual(completed.ref, submitted.ref);
        assert.equal(completed.state.run_id, submitted.state.run_id);
        assert.deepEqual(completed.rows, fixture.rows);
        if (withoutInfer) assert.equal(completed.state.status, 'succeeded');
      }
      if (withoutInfer) {
        assert.equal(submitted.state.control?.physical_stop, 'confirmed');
        assert.deepEqual(approved.approvedCheckpointStop, {runId: submitted.state.run_id,
          checkpointCid: approved.resolution.checkpointCid, physicalStop: 'confirmed'});
        assert.equal(approved.approvedCheckpointStop.checkpointCid, submitted.state.checkpoint.checkpoint_cid);
      }
      return {submitted, approved, cold, replay, providerCalls: providerCalls(),
        targetBeforeApproval: {sha256: before.sha256, inode: before.inode},
        targetAfterApproval: {sha256: applied.sha256, inode: applied.inode}};
    },
  }});
  report.push({mode, authority, ordered, entry, fileModelEffect: evidence});
  const entrance = entry === 'cli' ? mode + ' CLI' : mode;
  console.log(`Installed ${entrance} File Model Effect (${authority}, ${expectedModelCalls} Model calls) applied one row and reopened the original Run without new work`);
}
