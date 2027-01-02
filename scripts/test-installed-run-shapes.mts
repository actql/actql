import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {once} from 'node:events';
import {access, mkdir, readFile, readdir, realpath, rename, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {dirname, isAbsolute, join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {setTimeout as delay} from 'node:timers/promises';
import type {RunReference} from '../packages/sdk/index.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {admitInstalledNativeArtifact} from './native-cli-artifact-reader.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {adoptedDirectModelProfile, checkAdoptedDirectModelRequest} from './fixtures/direct-model-physical.fixture.mjs';
import {installedCaseNormalizationCases} from './fixtures/installed-case-normalization.fixture.mjs';
import {readCommittedEffectReceipts} from './fixtures/committed-effect-approval.fixture.mjs';
import {readModelResponseCommits, readOriginalModelCalls, stopAfterObservedModelCommit} from './fixtures/committed-model-settlement.fixture.mjs';
import {readJoinedModelLease} from './fixtures/installed-dependent-model.fixture.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './fixtures/native-local-adoption.mjs';
import {modelObservationPolicy} from './fixtures/native-file-model-effect-policy.mjs';
import {projectFileStoreReviewer} from './fixtures/project-file-store-reviewer.mjs';
import {assertSavedRunReread, savedRunState} from './fixtures/saved-run-state.fixture.mjs';
import {withHeldNativePublicationLock} from './fixtures/native-publication-lock.fixture.mjs';
import providerCases from './fixtures/installed-engine-csv-provider-cases.json' with {type: 'json'};
import matrix from './fixtures/installed-run-shape-cases.json' with {type: 'json'};
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};

const runChild = promisify(execFile);
const deadline = 90_000;
const prior = 'submission.json';
const reviewer = 'direct-model-reviewer';
const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
const settlementFixture = new URL('./fixtures/committed-model-settlement.fixture.mjs', import.meta.url).href;
const [consumer, platformPackage, sourceSha, selection, ...extra] = process.argv.slice(2);
const caseNormalizationSelected = selection === '--case-normalization';
const savedResponseFirstSelected = selection === '--saved-response-first-operations';
const reconcileOnly = selection === '--checkpointless-effect-recovery-cli-reconcile';
const modelImportsSelected = selection === '--additional-model-imports';
const effectPublicationSelected = selection === '--effect-publication-ownership';
const csvInferStoreSelected = selection === '--csv-infer-store';
const terminalCapacitySelected = selection === '--terminal-capacity-matrix';
const interruptedModelSelected = selection === '--values-model-store-owner-loss';
const modelSettlementRecoverySelected = selection === '--model-settlement-recovery';
const useModelImportStoreDefaults = modelImportsSelected || effectPublicationSelected ||
  modelSettlementRecoverySelected;
assert(consumer && platformPackage && sourceSha && extra.length === 0 &&
  (selection === undefined || useModelImportStoreDefaults || selection === '--terminal-parity' ||
    selection === '--public-run-naming' || selection === '--engine-csv-providers' ||
    selection === '--checkpointless-effect-recovery' || selection === '--checkpointless-effect-recovery-sdk' ||
    selection === '--checkpointless-effect-recovery-cli' || reconcileOnly ||
    caseNormalizationSelected || csvInferStoreSelected ||
    terminalCapacitySelected || savedResponseFirstSelected || interruptedModelSelected) &&
  [consumer, platformPackage].every(isAbsolute), 'Pass the installed consumer, Native platform package and source SHA');
const configuredStoreDefaultsFile = process.env.ACTQL_ENGINE_PRODUCT_STORE_DEFAULTS;
if (selection === '--engine-csv-providers' || caseNormalizationSelected ||
    (useModelImportStoreDefaults && configuredStoreDefaultsFile)) {
  assert(configuredStoreDefaultsFile && isAbsolute(configuredStoreDefaultsFile), 'Pass the original product Store defaults');
}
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

async function prepareModelImportStoreDefaults() {
  const project = join(scratch.path, 'store-default-project');
  await runChild(process.execPath, [cli, 'init', '--template', 'deal-review-mock', project], {
    cwd: scratch.path, timeout: deadline,
  });
  const {native: {run}} = JSON.parse(await readFile(join(project, '.actql', 'source', 'run.json'), 'utf8'));
  const {result_payload_bytes, store_capacity_bytes, store_objects, store_record_bytes} = run;
  const file = join(scratch.path, 'store-defaults.json');
  await writeFile(file, canonicalText({result_payload_bytes, store_capacity_bytes, store_objects, store_record_bytes}),
    {flag: 'wx'});
  return file;
}
const engineStoreDefaultsFile = configuredStoreDefaultsFile ??
  (useModelImportStoreDefaults ? await prepareModelImportStoreDefaults() : undefined);

// The child resolves the released SDK in the installed consumer. Issuance,
// submission, each signed continuation and the cold read own separate PIDs.
const sdkChild = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {once} from 'node:events';
import {existsSync, renameSync, writeFileSync, writeSync} from 'node:fs';
import {access, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {connect} from '@actql/node';
import {signCheckpointAnswer} from '@actql/sdk';
const [project, phase, document, format, reference, checkpointId, checkpointKind, nextCheckpoint, deadline,
  entry, hostKey, certificate, settlementFixture, resultNamesWire, modelCutCount] = process.argv.slice(1);
const cutSelection = modelCutCount ? {count: Number(modelCutCount)} : {slot: 0};
const [resultName, ...additionalResultNames] = JSON.parse(resultNamesWire);
process.chdir(project);
let physicalStarts = 0;
let accountAvailable = true;
const explanationRequests = [];
let host, server, client;
const read = async path => JSON.parse(await readFile(path, 'utf8'));
const signal = () => AbortSignal.timeout(Number(deadline));
const controlsFile = 'naming-controls.json';
async function attachReady(lookup, submitted) {
  assert.equal(lookup.kind, 'ready', JSON.stringify(lookup));
  if (submitted) assert.deepEqual(submitted.ref, lookup.admission.ref);
  return client.attach(lookup.admission.ref);
}
const namedRun = (input, options) => format === 'json' ? client.run(input, options) : client.run(input, {...options, format});
function pendingId(state) {
  return state.checkpoint?.checkpoint_id ?? state.checkpoint?.id;
}
let value;
try {
  if (entry === 'https') {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const principal = 'numeric-operator';
    const account = await readFile(join(project, 'source/account.json'));
    host = await openInstalledRemoteHttpHost({directory: project,
      authenticate: token => token === 'Bearer installed-shape' ? principal : undefined,
      authorization: {principal, connection: 'cli', realization: 'source-free-values',
        currentAccount: subject => accountAvailable && subject === principal ? account : undefined,
        observe(name) {if (name === 'physical_start_reserved') physicalStarts++;}}});
    server = createServer({key: await readFile(hostKey), cert: await readFile(certificate)}, (request, response) => {
      const operation = request.url?.split('?')[0].split('/').at(-1);
      if (operation === 'run-plan' || operation === 'run-explanation' || operation === 'run-explanation-context') {
        explanationRequests.push(operation);
      }
      return host.handler(request, response);
    });
    const listening = once(server, 'listening');
    server.listen(0, '127.0.0.1');
    await listening;
    client = await connect({mode: 'remote', durability: 'durable', token: 'installed-shape',
      endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
  } else {
    client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
      directory: project,
      // A continuation of a CLI Run opens the already adopted Project.
      ...(entry === 'retained-sdk' ? {} : {restConnectors: {projectDirectory: join(project, 'source')}}),
      authorization: {observe(name) {if (name === 'physical_start_reserved') physicalStarts++;}},
    }});
  }
  if (phase === 'issue') {
    value = client.newSubmission({nonce: 'installed-shape'});
  } else if (phase === 'check') {
    const source = await readFile(document, 'utf8');
    const input = format === 'json' ? JSON.parse(source) : source;
    value = await client.check(input, format === 'json' ? {kind: 'program', scope: 'bound_input'}
      : {kind: 'text', format, scope: 'bound_input'});
    assert.equal(physicalStarts, 0);
  } else if (phase === 'named-control-status') {
    const records = await read(controlsFile);
    value = await Promise.all(records.map(async ({ref, state}) => {
      const run = await client.attach(ref);
      assert.deepEqual(run.ref, ref);
      const cold = await run.status();
      assert.deepEqual(cold, state);
      return {ref, state: cold};
    }));
    assert.equal(physicalStarts, 0);
  } else if (phase.startsWith('checkpointless-')) {
    const submissionRef = await read(reference);
    const run = await attachReady(await client.lookupSubmission(submissionRef));
    const operation = phase.slice('checkpointless-'.length);
    let state;
    if (operation !== 'attach') {
      // The Model settlement is durable while the producer still owns
      // the Write. Keep this Execution through the producer's exit.
      const timeout = signal();
      await writeFile('checkpointless-observer-ready', '', {flag: 'wx'});
      for (;;) {
        try {await access('checkpointless-resume'); break;}
        catch (error) {if (error.code !== 'ENOENT') throw error;}
        await delay(5, undefined, {signal: timeout});
      }
      switch (operation) {
        case 'status': state = await run.status({signal: timeout}); break;
        case 'wait': state = await run.wait({signal: timeout}); break;
        case 'reconcile': state = await run.reconcile({signal: timeout}); break;
        default: assert.fail('Unknown recovery operation: ' + operation);
      }
    }
    assert.equal(physicalStarts, 0);
    value = {ref: run.ref, state, physicalStarts};
  } else {
    const submissionRef = await read(reference);
    const resubmitting = phase === 'resubmit-after-settlement';
    const attachToReconcile = phase === 'attach-then-reconcile';
    let submitted, refusal;
    if (phase === 'submit' || phase === 'submit-refusal' || phase === 'cut-before-effect-review' || resubmitting) {
      if (phase === 'cut-before-effect-review') {
        const {stopAfterCommittedModelSettlement} = await import(settlementFixture);
        stopAfterCommittedModelSettlement({...cutSelection, stop(boundary, detail, runId) {
          const committed = JSON.stringify({boundary, ...detail, runId});
          writeFileSync('checkpointless-settlement-committed.tmp', committed, {flag: 'wx'});
          renameSync('checkpointless-settlement-committed.tmp', 'checkpointless-settlement-committed');
          // Keep the producer's original Store while the separate lookup
          // binds the reference and any required observer obtains Execution.
          const wait = new Int32Array(new SharedArrayBuffer(4));
          const stopAt = performance.now() + Number(deadline);
          while (!existsSync('checkpointless-producer-release')) {
            const remaining = stopAt - performance.now();
            assert(remaining > 0, 'The committed settlement was not observed');
            Atomics.wait(wait, 0, 0, Math.min(remaining, 5));
          }
          writeSync(1, committed + '\n');
          process.exit(77);
        }});
      }
      const source = await readFile(document, 'utf8');
      try {
        if (resubmitting) writeFileSync('saved-response-resubmit-entered', '', {flag: 'wx'});
        submitted = format === 'json' ? await client.run(JSON.parse(source), {submissionRef})
          : await client.run(source, {format, submissionRef});
        if (resubmitting) writeFileSync('saved-response-resubmit-returned', '', {flag: 'wx'});
      } catch (error) {
        if (phase !== 'submit-refusal') throw error;
        assert.equal(error.code, 'SubmissionPreparationFailed');
        assert.equal(error.outcome.kind, 'preparation_failed');
        assert.deepEqual(error.outcome.submissionRef, submissionRef);
        refusal = error.outcome;
      }
    } else if (phase === 'named-submit') {
      for (const removed of ['start', 'startSource', 'plan']) assert.equal(typeof client[removed], 'undefined');
      const source = await readFile(document, 'utf8');
      const input = format === 'json' ? JSON.parse(source) : source;
      const original = {submissionRef, attemptId: 'naming-original', parameters: {}};
      const options = format === 'json' ? {kind: 'program', parameters: {}}
        : {kind: 'aql', format, parameters: {}};
      assert((await client.explain(input, options)).plan);
      const concurrent = await Promise.allSettled([namedRun(input, original), namedRun(input, original)]);
      const [first, duplicate] = concurrent.map(reply => {
        if (reply.status === 'rejected') throw reply.reason;
        return reply.value;
      });
      assert.deepEqual(duplicate.ref, first.ref);
      const other = format === 'json' ? {...input, id: input.id + '-other'} : source.replace('id = 1', 'id = 2');
      assert.notDeepEqual(other, input);
      await assert.rejects(namedRun(other, {...original, attemptId: 'naming-conflict'}), {code: 'SubmissionConflict'});
      submitted = first;
    }
    const lookup = resubmitting || attachToReconcile ? undefined : await client.lookupSubmission(submissionRef);
    if (phase === 'submit-refusal') {
      assert(refusal);
      assert.deepEqual(lookup, refusal);
      value = refusal;
    } else if (phase === 'lookup') {
      value = lookup;
    } else {
      // Reuse the Execution returned by the resubmission. An extra attach
      // here would make it unclear which operation recovered the saved Run.
      const run = resubmitting ? submitted
        : attachToReconcile ? await client.attach(await read('run-reference.json'))
        : await attachReady(lookup, submitted);
      assert(run);
      let revoked;
      let verifyReplacedCheckpoint;
      if (phase === 'approve' || phase === 'named-approve' || phase === 'named-control' || phase === 'cut-after-settlement') {
        const {items} = await client.checkpoints({checkpointId});
        assert.deepEqual(items.map(item => [item.kind, item.checkpointId]), [[checkpointKind, checkpointId]]);
        const store = checkpointKind === 'effect_set';
        const keyFile = store
          ? join(process.env.HOME, '.config', 'actql', ${JSON.stringify(projectFileStoreReviewer.privateKeyFile)})
          : join(project, 'source/direct-model-reviewer-key.pem');
        const key = createPrivateKey(await readFile(keyFile));
        let signatures = 0;
        const signer = {
          keyId: store ? ${JSON.stringify(projectFileStoreReviewer.keyId)} : 'direct-model-reviewer-key',
          reviewerId: store ? ${JSON.stringify(projectFileStoreReviewer.id)} : 'direct-model-reviewer',
          authorityScopeCid: run.ref.authorityScopeCid, sign: bytes => {signatures++; return sign(null, bytes, key);},
        };
        if (phase === 'named-control') {
          const mark = (stage, physicalStop) => writeSync(2, JSON.stringify({namedControlStage: stage, physicalStop}) + '\n');
          const source = await readFile(document, 'utf8');
          const sibling = nonce => namedRun(source, {submissionRef: client.newSubmission({nonce}), parameters: {}});
          const waiting = async original => {
            const state = await original.wait({signal: signal()});
            assert.equal(state.status, 'waiting_checkpoint');
            assert.equal(state.control?.physical_stop, 'confirmed');
            assert(pendingId(state));
            return pendingId(state);
          };
          const rejected = await sibling('naming-reject');
          const rejectedId = await waiting(rejected);
          assert.notDeepEqual(rejected.ref, run.ref);
          await assert.rejects(run.approve(rejectedId, {signer, signal: signal()}), {code: 'CheckpointUnavailable'});
          assert.equal(signatures, 0);
          const ownSigner = {...signer, authorityScopeCid: rejected.ref.authorityScopeCid};
          assert.deepEqual((await rejected.reject(rejectedId, {signer: ownSigner, signal: signal()})).results
            .map(item => [item.status, item.decision]), [['committed', 'rejected']]);
          assert.equal(signatures, 1);
          const rejectedState = await rejected.wait({until: 'terminal', signal: signal()});
          mark('rejected-terminal', rejectedState.control?.physical_stop);
          await assert.rejects(rejected.approve(rejectedId, {signer: ownSigner, signal: signal()}), {code: 'CheckpointUnavailable'});
          assert.equal(signatures, 1);
          if (entry === 'https') {
            const before = await run.status();
            const beforeSigning = signatures;
            try {
              await assert.rejects(run.approve(checkpointId, {signal: signal(), signer: {...signer, sign(bytes) {
                const signature = signer.sign(bytes);
                accountAvailable = false;
                return signature;
              }}}), {code: 'CheckpointAnswerDenied'});
            } finally {accountAvailable = true;}
            // Approval signs its evidence and then its resolution.
            assert.equal(signatures - beforeSigning, 2);
            assert.deepEqual(await run.status(), before);
            revoked = 'CheckpointAnswerDenied';
          }
          const cancelled = await sibling('naming-cancel');
          await waiting(cancelled);
          mark('cancel-waiting');
          assert.equal((await cancelled.cancel({signal: signal()})).kind, 'accepted');
          mark('cancel-accepted');
          const cancelledState = await cancelled.wait({until: 'terminal', signal: signal()});
          mark('cancelled-terminal', cancelledState.control?.physical_stop);
          // A terminal reply can precede the physical stop receipt. Keep the
          // existing child deadline while reading the same originals.
          const stopSignal = signal();
          const stopped = await Promise.all([[rejected, rejectedState, 'rejected-stopped'],
            [cancelled, cancelledState, 'cancelled-stopped']].map(async ([original, first, stage]) => {
            let state = first;
            assert.equal(state.status, 'cancelled');
            while (state.control?.physical_stop === 'unknown') {
              await delay(10, undefined, {signal: stopSignal});
              state = await original.status({signal: stopSignal});
            }
            assert.equal(state.status, 'cancelled');
            assert.equal(state.control?.physical_stop, 'confirmed');
            assert.equal(state.result_available, false);
            assert.equal(state.run_id, first.run_id);
            mark(stage, state.control.physical_stop);
            return {ref: original.ref, state};
          }));
          assert.equal((await run.status()).status, 'waiting_checkpoint');
          value = {stopped, revoked};
          mark('original-still-waiting');
        } else {
          let resolution;
          if (phase === 'named-approve') {
            resolution = await run.approve(checkpointId, {signer, signal: signal()});
            if (nextCheckpoint === 'true') {
              verifyReplacedCheckpoint = async state => {
                assert.equal(state.status, 'waiting_checkpoint');
                assert.notEqual(pendingId(state), checkpointId);
                const count = signatures;
                await assert.rejects(run.approve(checkpointId, {signer, signal: signal()}), {code: 'CheckpointUnavailable'});
                assert.equal(signatures, count);
                assert.deepEqual(await run.status(), state);
              };
            }
          } else {
            const answer = await signCheckpointAnswer(items[0], 'approved', signer);
            if (phase === 'cut-after-settlement') {
              const {stopAfterCommittedModelSettlement} = await import(settlementFixture);
              const {resolution_cid: resolutionCid} = JSON.parse(answer.resolutionWire);
              assert.match(resolutionCid, /^sha256:[0-9a-f]{64}$/u);
              stopAfterCommittedModelSettlement({...cutSelection, stop(boundary, detail, runId) {
                writeSync(1, JSON.stringify({boundary, ...detail, runId, ref: run.ref, resolutionCid}) + '\n');
                process.exit(77);
              }});
            }
            resolution = await client.resolveCheckpoints([answer]);
          }
          assert.deepEqual(resolution.results.map(item => [item.status, item.decision]), [['committed', 'approved']]);
        }
      }
      if (phase !== 'named-control') {
        const reconcile = phase === 'reconcile' || phase === 'interrupted-model-reconcile' || attachToReconcile;
        const status = phase === 'cold' || phase === 'named-cold' || phase === 'interrupted-model-status';
        const state = status ? await run.status() : reconcile
          ? await run.reconcile({signal: signal()})
          : await run.wait({...(resubmitting || phase === 'wait-terminal' ||
            phase.endsWith('approve') && nextCheckpoint === 'false' ? {until: 'terminal'} : {}),
            signal: signal()});
        if (phase === 'cut-before-effect-review') {
          const {run_id: runId, status, control, terminal_error: terminal} = state;
          console.error(JSON.stringify({missingSettlementCut: {runId, status, control, terminalCode: terminal?.code}}));
        }
        assert(!['cut-after-settlement', 'cut-before-effect-review'].includes(phase),
          'The child must stop at the first durable settlement');
        await verifyReplacedCheckpoint?.(state);
        const rows = state.status === 'succeeded' ? await run.result(resultName).all({signal: signal()}) : undefined;
        if (phase === 'cold' || phase.startsWith('interrupted-model-')) assert.equal(physicalStarts, 0);
        let savedExplanation;
        if (phase.startsWith('named-') && state.status === 'succeeded') {
          if (phase === 'named-cold') assert.equal(physicalStarts, 0);
          assert.equal(typeof run.plan, 'undefined');
          const observed = explanationRequests.length;
          savedExplanation = await run.explain({signal: signal()});
          assert.equal(savedExplanation.version, 'actql-run-explanation-view/0.1');
          assert.deepEqual(savedExplanation.run_ref, run.ref);
          assert(savedExplanation.plan_view);
          if (entry === 'https') assert.deepEqual(explanationRequests.slice(observed), ['run-explanation']);
        }
        const namedRows = {};
        if (state.status === 'succeeded') {
          for (const name of additionalResultNames) {
            namedRows[name] = await run.result(name).all({signal: signal()});
          }
        }
        value = {state, rows, ref: run.ref, savedExplanation,
          ...(additionalResultNames.length > 0 ? {namedRows} : {})};
      }
    }
  }
} finally {
  try {await client?.close();}
  finally {
    try {
      if (server?.listening) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
    } finally {await host?.close();}
  }
}
console.log(JSON.stringify(value, (_key, item) => typeof item === 'bigint' ? item.toString() : item));
`;

type TerminalCapacityCase = {
  name: string;
  source: string;
  program: string;
  format: 'json' | 'aql';
  csv: boolean;
  store: boolean;
  model: false;
  secondTable: false;
  resultName: 'file';
  csvInputs?: {events: string; labels: string};
  expectedRows: [];
  expectedPosts: [];
  expectedStoreBody: string | null;
  expectedContentBody: string;
  attachmentRows: number;
  terminalCapacityRows: number;
  terminalCapacityArtifactBytes: number;
};
type Case = typeof matrix.cases[number] | typeof matrix.modelImports[number] | typeof providerCases.cases[number]
  | typeof matrix.effectPublication[number]
  | Awaited<ReturnType<typeof installedCaseNormalizationCases>>[number]
  | TerminalCapacityCase;
type Entry = 'cli' | 'sdk' | 'https';
const terminalCases = [
  {cause: 'activation', at: 'submit', status: 'failed', posts: 0, entries: 0,
    code: 'ACTQL_E_UNPUBLISHED_RUN'},
  {cause: 'lost-response', at: 'approve', status: 'needs_reconciliation', posts: 1, entries: 1},
  {cause: 'raw', at: 'approve', status: 'failed', posts: 0, entries: 0,
    code: 'ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED'},
  {cause: 'item-limit', at: 'submit', status: 'failed', posts: 0, entries: 0,
    code: 'ACTQL_E_EXECUTION_LIMIT', message: 'Model input exceeded its item limit'},
] as const;
type TerminalCase = typeof terminalCases[number];
type EffectRecoveryOperation = 'attach' | 'status' | 'wait' | 'reconcile';
type EffectRecoveryObservation = {
  revision: number;
  checkpointKind: string | null;
  requests: number;
  storage: ReturnType<typeof journalCounts>;
};
type ModelSettlementRecovery = {
  cause: 'model-settlement-recovery';
  outcome: 'success' | 'unanswered' | 'foreign-account';
  authority: 'delegate' | 'allow';
};
type SavedResponseOperation = 'cli-status-then-reconcile' | 'sdk-status-then-reconcile'
  | 'cli-reconcile-first' | 'sdk-attach-then-reconcile' | 'same-submission-resubmit';
type CrossCheck = TerminalCase | ModelSettlementRecovery | {cause: 'saved-response'; operation: SavedResponseOperation}
  | {cause: 'checkpointless-effect-recovery'; recoverWith: 'cli' | 'sdk'; operation: EffectRecoveryOperation}
  | {cause: 'preparation'; code: string}
  | {cause: 'undeclared-source'}
  | {cause: 'public-run-naming'}
  | {cause: 'interrupted-model-owner'};
type State = {run_id: string; revision: number; status: string;
  control?: {revision: number; physical_stop: string};
  checkpoint?: {id?: string; checkpoint_id?: string; checkpoint_cid?: string; kind?: string};
  next_action?: {kind: string; checkpoint_id?: string};
  result_available: boolean; terminal_error?: {code: string; message: string}};
type Ref = RunReference;
type Lookup = {kind?: string; phase?: string; requestId?: string; ref?: Ref;
  submissionRef?: unknown; admission?: {ref: Ref}; problem?: unknown; outcome?: {problem?: unknown}};
type Check = {outcome: string; report: {verdict: string; runnable: {verdict: string; reasons: unknown[]}}};
type InterruptedModelObservation = {
  owner: 'live' | 'lost'; operation: 'status' | 'reconcile'; entry: 'cli' | 'sdk';
  state?: State; requests?: number; originalWireSha256?: string;
  storage?: ReturnType<typeof journalCounts>; failure?: unknown;
};
type Report = {name: string; phase: string; pids: Record<string, number>; requests: number; runId?: string;
  programSha256?: string; resultName?: string; normalizationJournalCid?: string;
  check?: Check['report']; failure?: unknown; lastState?: ReturnType<typeof terminal>; coldFailure?: unknown;
  modelSettlementRecovery?: {
    authority: ModelSettlementRecovery['authority'];
    outcome: ModelSettlementRecovery['outcome'];
    ref: Ref;
    cut: ReturnType<typeof readModelResponseCommits>;
    recovered?: ReturnType<typeof terminal>;
    cold?: ReturnType<typeof terminal>;
    coldAdditionalRequests?: number;
  };
  coldObservation?: {startedAt: number; finishedAt: number; storedAt: string; observedAt: string};
  storage?: ReturnType<typeof journalCounts>;
  interruptedModel?: {
    entered: ReturnType<typeof readModelResponseCommits>;
    savedMaterials: {task: boolean; effect: boolean};
    originalWireSha256: string;
    killed?: 'SIGKILL';
    observed: InterruptedModelObservation[];
  };
  effectRecovery?: {
    entry: 'cli' | 'sdk';
    firstOperation: EffectRecoveryOperation;
    beforeResponse?: ReturnType<typeof readModelResponseCommits>;
    missingCut?: ReturnType<typeof readModelResponseCommits>;
    missingCutReadIssue?: unknown;
    before?: EffectRecoveryObservation;
    after?: EffectRecoveryObservation;
    producerStop?: {revision: number; status: string; stop: string};
    observed?: ReturnType<typeof terminal>;
  };
  failedModelApproval?: {before: ReturnType<typeof observeModelApproval>; after: ReturnType<typeof observeModelApproval>};
  namingControls?: {stopped: {ref: Ref; state: State}[]; revoked?: string};
  modelHandoff?: {
    submittedBy: Entry; signedAndSettledBy: 'sdk'; reconciledBy?: 'cli' | 'sdk';
    recovery?: {
      operation: SavedResponseOperation;
      ref: Ref;
      submissionRef: unknown;
      cutPid: number;
      cutAttemptCid: string;
      cutResolutionCid: string;
      originalLeaseExpiresAt: number;
      original: ReturnType<typeof journalCounts>;
      afterRecovery?: ReturnType<typeof journalCounts>;
      rows?: unknown;
    };
  };
  crossCheck?: {
    kind: CrossCheck['cause']; stop?: string; status?: string; revision?: number;
    sent: number; entries: number; settlements: number; extraSends: number;
  };
  verifiedRefusal?: {problem: unknown; coldLookup: Lookup; coldAdditionalRequests: number};
  verified?: {approvals: number; effectApproval?: string; cold: ReturnType<typeof terminal>; rows: unknown; revision?: number;
    namedRows?: Record<string, unknown>; writes: number; coldAdditionalRequests: number}};

function journalCounts(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const count = database.prepare('SELECT count(*) AS count FROM actql_records WHERE namespace = ?');
    return Object.fromEntries(['client_runs', 'public_index', 'client_model_call_originals',
      'client_model_call_settlements', 'client_effect_row_receipt'].map(namespace => [namespace, count.get(namespace)?.count]));
  } finally {database.close();}
}

// Exactly one isolated Run produced this receipt. Keep the saved evidence
// bytes intact through the public cold lookup and Result read.
function savedNormalizationReceipt(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const receipts = database.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace='publication_contract' AND CASE WHEN json_valid(CAST(body AS TEXT))
      THEN json_extract(CAST(body AS TEXT), '$.version')='actql-run-receipt/0.1' ELSE 0 END`).all();
    assert.equal(receipts.length, 1);
    const receipt = receipts[0];
    assert(receipt.body instanceof Uint8Array);
    const wire = Buffer.from(receipt.body).toString('utf8');
    const {normalization_journal_cid: cid} = JSON.parse(wire);
    assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
    return {key: receipt.record_key, revision: receipt.revision, wire, cid};
  } finally {database.close();}
}

function terminal(state: State) {
  return {runId: state.run_id, status: state.status, stop: state.control?.physical_stop,
    available: state.result_available, error: state.terminal_error};
}

function savedTerminal(journal: string, runId: string) {
  return terminal(savedRunState(journal, runId));
}

function observeModelApproval(journal: string, ref: Ref, checkpointId: string, requests: number) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const row = database.prepare(`SELECT revision, json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
      FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(ref.runDefinitionCid);
    const checkpoint = typeof row?.checkpoint === 'string' ? JSON.parse(row.checkpoint) : undefined;
    const artifact = typeof checkpoint?.checkpoint === 'string' ? JSON.parse(checkpoint.checkpoint) : undefined;
    const sameCheckpoint = artifact?.checkpoint_id === checkpointId;
    const counts = journalCounts(journal);
    return {revision: row?.revision, sameCheckpoint,
      resolutionSaved: sameCheckpoint ? typeof checkpoint.resolution_cid === 'string' : undefined,
      requests, entries: counts.client_model_call_originals, settlements: counts.client_model_call_settlements,
      writes: counts.client_effect_row_receipt};
  } finally {database.close();}
}

function effectRecoveryRunOriginal(journal: string, definition: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const row = database.prepare(`SELECT revision, CAST(body AS TEXT) AS body
      FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(definition);
    assert(row && typeof row.body === 'string');
    const body = JSON.parse(row.body);
    return {revision: Number(row.revision), body, wire: row.body,
      checkpoint: typeof body.checkpoint === 'string' ? JSON.parse(body.checkpoint) : body.checkpoint};
  } finally {database.close();}
}

async function awaitRecoveryFile(file: string, stopped: AbortSignal) {
  const signal = AbortSignal.any([stopped, AbortSignal.timeout(deadline)]);
  for (;;) {
    try {await access(file); return;}
    catch (error) {if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;}
    await delay(5, undefined, {signal});
  }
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

async function runCase(entry: Entry, testCase: Case, report: Report, crossCheck?: CrossCheck) {
  const project = join(scratch.path, report.name);
  const home = project + '-home';
  const journal = join(project, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile);
  const destination = join(project, 'destination');
  const refFile = join(project, prior);
  const env: NodeJS.ProcessEnv = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
    ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
  const dependentModel = 'dependentModel' in testCase ? testCase.dependentModel : undefined;
  const lateRefusal = crossCheck?.cause === 'preparation';
  const naming = crossCheck?.cause === 'public-run-naming';
  const modelRecovery = crossCheck?.cause === 'model-settlement-recovery' ? crossCheck : undefined;
  const automaticRecovery = modelRecovery?.authority === 'allow';
  const effectRecovery = crossCheck?.cause === 'checkpointless-effect-recovery' ? crossCheck : undefined;
  const interruptedModel = crossCheck?.cause === 'interrupted-model-owner';
  let allowResponse = () => {};
  const responseReady = new Promise<void>(resolve => {allowResponse = resolve;});
  let modelEntered = () => {};
  const modelRequest = new Promise<void>(resolve => {modelEntered = resolve;});
  const undeclaredSource = crossCheck?.cause === 'undeclared-source';
  const expectedRefusal = lateRefusal ? crossCheck.code
    : undeclaredSource ? 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN'
    : 'expectedPreparationRefusal' in testCase ? testCase.expectedPreparationRefusal : undefined;
  const expectedContent = 'expectedContentBody' in testCase && typeof testCase.expectedContentBody === 'string'
    ? testCase.expectedContentBody : undefined;
  const expectedNamedResults = 'expectedNamedResults' in testCase ? testCase.expectedNamedResults ?? {} : {};
  const additionalResultNames = Object.keys(expectedNamedResults);
  const fixtureResultName = 'resultName' in testCase ? testCase.resultName : undefined;
  const resultName = fixtureResultName ?? 'answer';
  if (fixtureResultName !== undefined) report.resultName = resultName;
  const finish = crossCheck && 'at' in crossCheck ? crossCheck : undefined;
  const modelRefusal = finish?.cause === 'activation' || finish?.cause === 'raw' ? finish.cause : 'ordinary';
  const source = finish?.cause === 'item-limit'
    ? testCase.source.replace('WHERE id = 1', 'WHERE id <= 2') : testCase.source;
  if (finish?.cause === 'item-limit') assert.notEqual(source, testCase.source);
  report.programSha256 = createHash('sha256').update(source).digest('hex');
  const expectedBatches = 'expectedModelBatchSizes' in testCase ? testCase.expectedModelBatchSizes : undefined;
  const modelBatchSizes = expectedBatches ?? testCase.expectedPosts.map(() => 1);
  assert(modelBatchSizes.every(size => Number.isSafeInteger(size) && size > 0));
  assert.equal(modelBatchSizes.reduce((total, size) => total + size, 0), testCase.expectedPosts.length);
  const defaultModelItems = testCase.expectedPosts.length === 2 || (expectedRefusal && !undeclaredSource) ? 2 : 1;
  const fixture = {
    modelItems: Math.max(defaultModelItems, ...modelBatchSizes),
    ...(undeclaredSource ? {omitResourceClassifications: true} : {}),
    ...(crossCheck && !undeclaredSource ? {terminalParity: modelRefusal} : {}),
    ...(dependentModel ? {dependentModel} : {}),
    ...(testCase.store ? {storeReview: entry === 'cli' ? 'initial-local' : 'external-signature'} : {}),
    ...(effectRecovery || interruptedModel || automaticRecovery ? {settledEffectRecovery: true} : {}),
    ...(modelRecovery ||
      (useModelImportStoreDefaults && testCase.store && !crossCheck && !('expectedPreparationRefusal' in testCase))
      ? {engineStoreDefaultsFile} : {}),
    ...(additionalResultNames.length > 0 ? {additionalResultNames} : {}),
    ...(fixtureResultName !== undefined ? {
      resultName, engineStoreDefaultsFile,
      csvInputs: 'csvInputs' in testCase ? testCase.csvInputs : providerCases.csv,
    } : {}),
    ...(testCase.csv ? {
      resultPayloadBytes: 65_536, secondTable: testCase.secondTable,
      ...(modelRecovery ? {csvInputs: {events: 'id,name\n1,first\n2,second\n', labels: ''}} : {}),
      modelDataPolicy: testCase.secondTable ? matrix.modelPolicies.eventsAndLabels : matrix.modelPolicies.events,
    } : {modelDataPolicy: JSON.parse(modelObservationPolicy([]))}),
    ...('terminalCapacityRows' in testCase ? {
      terminalCapacityRows: testCase.terminalCapacityRows,
      resultPayloadBytes: testCase.terminalCapacityArtifactBytes,
    } : {}),
  };
  const document = {file: testCase.program, format: testCase.format, source,
    ...(lateRefusal ? {} : {fixture})};
  const nativeArgs = [cli, '--mode', 'local', '--config-root', join(project, 'source'),
    '--config-file', 'config.json', '--input-root', project];
  const programInput = ['--format', document.format, '--program-file', document.file];
  const input = [...programInput, '--json'];
  const selection = ['--submission-ref-file', prior];
  const profile = adoptedDirectModelProfile('direct-project');
  let peerError: unknown;
  const recoveryInputs: string[] = [];
  let unanswered = false;
  const provider = createServer(tls, async (request, response) => {
    try {
      const requestIndex = report.requests++;
      const expected = testCase.expectedPosts[requestIndex];
      assert(expected !== undefined, 'Unexpected Model request');
      assert.equal(request.method, 'POST');
      assert.equal(request.url, profile.path);
      let wire = '';
      for await (const piece of request) { wire += piece; assert(wire.length <= 32768); }
      if (modelRecovery) {
        const {text} = JSON.parse(JSON.parse(wire).messages[1].content);
        if (requestIndex < 2) {
          assert(['first', 'second'].includes(text) && !recoveryInputs.includes(text));
        } else {
          assert.equal(modelRecovery.outcome, 'success');
          assert.equal(text, 'ok');
        }
        checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, text);
        recoveryInputs.push(text);
        if (modelRecovery.outcome === 'unanswered' && text === 'second') {
          unanswered = true;
          return;
        }
      } else {
        checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, expected);
      }
      if (effectRecovery || interruptedModel || automaticRecovery) {
        modelEntered();
        await responseReady;
      }
      if (interruptedModel) {
        response.destroy();
        return;
      }
      if (finish?.cause === 'lost-response' && report.requests === 1) {
        response.destroy();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json', 'x-request-id': 'installed-run-shape'});
      if (expectedContent !== undefined && report.requests === 2) {
        const final = JSON.parse(profile.response);
        final.choices[0].message.content = '{"answer":false}';
        response.end(JSON.stringify(final));
      } else response.end(profile.response);
    } catch (error) {peerError ??= error; response.destroy();}
  });

  async function child(phase: string, args: string[], cwd: string, expectedExit = 0, signal?: AbortSignal) {
    report.phase = phase;
    const command = runChild(process.execPath, args, {cwd, env, signal, timeout: deadline, maxBuffer: 2 * 1024 * 1024});
    assert(command.child.pid);
    report.pids[phase] = command.child.pid;
    try {
      const result = await command;
      assert.equal(expectedExit, 0, `${phase} did not stop at its selected boundary`);
      return result.stdout;
    } catch (error) {
      if (expectedExit !== 0 && (error as {code?: number | string}).code === expectedExit) {
        return (error as {stdout: string}).stdout;
      }
      report.phase = phase;
      throw error;
    }
  }
  const native = async (phase: string, ...args: string[]) => JSON.parse(await child(phase, [...nativeArgs, ...args], project));
  const sdkConnection = entry === 'https' ? 'https'
    : entry === 'cli' && crossCheck?.cause === 'saved-response' ? 'retained-sdk' : 'sdk';
  const sdk = async (phase: string, label = phase,
    approval?: {checkpoint: string; kind: 'model_invocation' | 'effect_set'; nextCheckpoint: boolean},
    selected = sdkConnection, signal?: AbortSignal) =>
    JSON.parse(await child(label,
      ['--input-type=module', '-e', sdkChild, project, phase, document.file, document.format, prior,
        approval?.checkpoint ?? '', approval?.kind ?? '', String(approval?.nextCheckpoint ?? false), String(deadline),
        selected, key, certificate, settlementFixture, JSON.stringify([resultName, ...additionalResultNames]), modelRecovery ? '2' : ''],
      consumer, phase === 'cut-after-settlement' || phase === 'cut-before-effect-review' ? 77 : 0, signal));
  const lookup = async (label: string): Promise<Lookup> => entry === 'cli'
    ? native(label, 'lookup-submission', ...selection) : sdk('lookup', label);
  const lookupPhase = (saved: Lookup) => {
    if (entry !== 'cli') return saved.kind;
    assert.equal(saved.kind, 'local_submission_lookup');
    return saved.phase;
  };
  const nativeRows = async (phase: string, runId: string, name = resultName) => (await child(phase,
    [...nativeArgs, 'result', runId, '--result', name, '--format', 'jsonl'], project))
    .trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
  async function nativeNamedRows(phase: string, runId: string) {
    const rows: Record<string, unknown> = {};
    for (const name of additionalResultNames) {
      rows[name] = await nativeRows(phase + '-' + name, runId, name);
    }
    return rows;
  }
  const runFile = 'run-reference.json';
  const runSelection = ['--ref-file', runFile, ...selection];
  async function retainReference(ref: Ref) {
    await writeFile(join(project, runFile), canonicalText(ref), {flag: 'wx'});
  }
  async function rejectForeignReconciliation(ref: Ref, runId: string) {
    const unrelated = 'unrelated-run-reference.json';
    await writeFile(join(project, unrelated),
      canonicalText({...ref, namespaceId: ref.namespaceId + '-unrelated'}), {flag: 'wx'});
    const before = savedRunState(journal, runId);
    const counts = journalCounts(journal);
    const requests = report.requests;
    await assert.rejects(native('reconcile-unrelated', 'reconcile', '--ref-file', unrelated, '--json'),
      (error: {code?: number; stdout?: string; stderr?: string}) =>
        error.code === 1 && error.stdout?.trim() === '' &&
        /\bLocalOriginalRunReferenceMismatch\b/u.test(error.stderr ?? ''));
    assert.deepEqual(savedRunState(journal, runId), before);
    assert.deepEqual(journalCounts(journal), counts);
    assert.equal(report.requests, requests);
  }
  const readModelCut = (ref: Ref) => readModelResponseCommits(journal, ref.runDefinitionCid);

  function retainModelRecoveryCut(ref: Ref, cut: ReturnType<typeof readModelResponseCommits>) {
    assert(modelRecovery);
    assert.equal(cut.calls.length, 2);
    assert.deepEqual(cut.calls.map(call => call.slot).sort(), [0, 1]);
    assert.deepEqual([...recoveryInputs].sort(), ['first', 'second']);
    assert.equal(cut.publicIndex, 0);
    assert.equal(cut.committedResults, 0);
    assert.equal(cut.calls.filter(call => call.saved !== null).length,
      modelRecovery.outcome === 'unanswered' ? 1 : 2);
    report.modelSettlementRecovery = {authority: modelRecovery.authority, outcome: modelRecovery.outcome, ref, cut};
  }

  async function checkModelRecoveryResult(ref: Ref, cut: ReturnType<typeof readModelResponseCommits>,
    recovered?: State) {
    assert(modelRecovery && report.modelSettlementRecovery);
    const before = report.requests;
    const observed = entry === 'cli'
      ? {state: await native('matrix-cold', 'status', cut.runId, '--json'), ref}
      : await sdk('cold', 'matrix-cold');
    const cold: State = observed.state;
    assert.deepEqual(observed.ref, ref);
    assert.equal(cold.run_id, cut.runId);
    assert.notEqual(report.pids['matrix-cold'], report.pids['settlement-cut']);
    if (recovered) assert.notEqual(report.pids['matrix-cold'], report.pids['matrix-reconcile']);
    const succeeded = modelRecovery.outcome === 'success';
    if (succeeded) {
      assert.deepEqual([cold.status, cold.control?.physical_stop, cold.result_available],
        ['succeeded', 'confirmed', true]);
      assert.deepEqual(recoveryInputs.slice(2), ['ok', 'ok']);
      const delivered = entry === 'cli' ? await nativeRows('matrix-result', cut.runId) : observed.rows;
      assert.deepEqual(delivered, [{outcome: 'ok'}, {outcome: 'ok'}]);
    } else {
      assert.equal(cold.result_available, false);
      assert.equal(report.requests, 2);
      if (modelRecovery.outcome === 'unanswered') {
        assert.deepEqual([cold.status, cold.control?.physical_stop], ['needs_reconciliation', 'unknown']);
      }
    }
    const final = readModelCut(ref);
    assert.equal(final.publicIndex, succeeded ? 1 : 0);
    assert.equal(final.calls.length, succeeded ? 4 : 2);
    if (succeeded) assert(final.calls.every(call => call.saved));
    for (const original of cut.calls) {
      assert.deepEqual(final.calls.find(call => call.attempt === original.attempt), original);
    }
    const storage = journalCounts(journal);
    assert.equal(storage.client_runs, 1);
    assert.equal(storage.client_effect_row_receipt, 0);
    assert.equal(report.requests, before);
    assert.ifError(peerError);
    Object.assign(report.modelSettlementRecovery, {recovered: recovered && terminal(recovered),
      cold: terminal(cold), coldAdditionalRequests: report.requests - before});
    report.phase = 'complete';
  }

  async function recoverAutomaticallyAllowedModel() {
    const lifetime = new AbortController();
    const original = sdk('cut-before-effect-review', 'settlement-cut', undefined, sdkConnection, lifetime.signal);
    void original.catch(() => {});
    let observer: ReturnType<typeof sdk> | undefined;
    try {
      await Promise.race([modelRequest, original.then(() => assert.fail('Original returned before Model entry'))]);
      const before = readModelResponseCommits(journal);
      assert(before.calls.length > 0 && before.calls.every(call => !call.saved));
      assert.equal(before.checkpointId, undefined);
      allowResponse();
      const committed = join(project, 'checkpointless-settlement-committed');
      await Promise.race([awaitRecoveryFile(committed, lifetime.signal),
        original.then(() => assert.fail('Original left before the second settlement'))]);
      const marker = JSON.parse(await readFile(committed, 'utf8'));
      const admitted = await sdk('lookup', 'lookup-original-ref');
      assert.equal(admitted.kind, 'ready');
      const ref: Ref = admitted.admission.ref;
      await retainReference(ref);
      const account = JSON.parse(await readFile(join(project, 'state/account.json'), 'utf8'));
      assert.deepEqual(account.entries.filter((item: {entry_id: string}) => item.entry_id === 'direct-task')
        .map((item: {outcome: string}) => item.outcome), ['allow']);
      const cut = readModelCut(ref);
      retainModelRecoveryCut(ref, cut);
      assert.deepEqual([marker.boundary, marker.runDefinitionCid, marker.runId],
        ['infer_model_settlement_committed', ref.runDefinitionCid, cut.runId]);
      assert(cut.calls.some(call => call.attempt === marker.attemptCid && call.saved));
      const stored = effectRecoveryRunOriginal(journal, ref.runDefinitionCid);
      assert(stored.checkpoint == null);
      assert.equal(stored.body.dispatch_reserved, true);
      assert.equal(stored.body.physical_start_claimed, true);

      observer = sdk('checkpointless-reconcile', 'matrix-reconcile', undefined, sdkConnection, lifetime.signal);
      void observer.catch(() => {});
      await Promise.race([awaitRecoveryFile(join(project, 'checkpointless-observer-ready'), lifetime.signal),
        observer.then(() => assert.fail('Recovery ran before original Store release'))]);
      assert.deepEqual(readModelCut(ref), cut);
      assert.equal(report.requests, 2);
      await writeFile(join(project, 'checkpointless-producer-release'), '', {flag: 'wx'});
      assert.deepEqual(await original, marker);
      await rename(join(project, 'data', 'events.csv'), join(project, 'data', 'withheld-events.csv'));
      await writeFile(join(project, 'checkpointless-resume'), '', {flag: 'wx'});
      const recovered = await observer;
      assert.deepEqual(recovered.ref, ref);
      assert.equal(recovered.physicalStarts, 0);
      assert.equal(recovered.state.run_id, cut.runId);
      assert.notEqual(report.pids['settlement-cut'], report.pids['matrix-reconcile']);
      assert.deepEqual([recovered.state.status, recovered.state.result_available, report.requests],
        ['needs_reconciliation', false, 2]);

      const resumed = await sdk('resubmit-after-settlement', 'matrix-resubmit');
      assert.deepEqual(resumed.ref, ref);
      assert.equal(resumed.state.run_id, cut.runId);
      assert.notEqual(report.pids['settlement-cut'], report.pids['matrix-resubmit']);
      assert.notEqual(report.pids['matrix-reconcile'], report.pids['matrix-resubmit']);
      assert.equal(resumed.state.status, 'succeeded');
      assert(resumed.state.checkpoint == null);
      await checkModelRecoveryResult(ref, cut, resumed.state);
    } finally {
      lifetime.abort();
      allowResponse();
      await original.catch(() => {});
      await observer?.catch(() => {});
    }
  }

  async function recoverDelegatedModel(state: State, ref: Ref) {
    assert(modelRecovery);
    assert.deepEqual([state.status, state.checkpoint?.kind, report.requests],
      ['waiting_checkpoint', 'model_invocation', 0]);
    const checkpoint = state.checkpoint?.checkpoint_id ?? state.checkpoint?.id;
    assert(checkpoint);
    assert.equal(readModelCut(ref).calls.length, 0);
    const observe = () => {
      const saved = readModelCut(ref);
      if (saved.checkpointId !== checkpoint || saved.expires === undefined ||
          saved.publicIndex !== 0 || saved.committedResults !== 0 || report.requests !== 2 ||
          saved.calls.length !== 2 ||
          saved.calls.filter(call => call.saved !== null).length !== (modelRecovery.outcome === 'unanswered' ? 1 : 2) ||
          (modelRecovery.outcome === 'unanswered' && !unanswered)) return;
      return saved;
    };
    let cut;
    if (entry === 'sdk' && modelRecovery.outcome !== 'unanswered') {
      const marker = await sdk('cut-after-settlement', 'settlement-cut',
        {checkpoint, kind: 'model_invocation', nextCheckpoint: false});
      cut = observe();
      assert(cut);
      assert.deepEqual(marker.ref, ref);
      assert.deepEqual([marker.boundary, marker.runDefinitionCid, marker.runId],
        ['infer_model_settlement_committed', ref.runDefinitionCid, state.run_id]);
      assert(cut.calls.some(call => call.attempt === marker.attemptCid && call.saved));
    } else {
      const childSpec = entry === 'cli' ? {
        executable: join(platformPackage, 'bin/actql-native-client'), cwd: project,
        args: [...nativeArgs.slice(1), 'approve', checkpoint, '--signer', reviewer, '--wait', '--json'],
        env: {...env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)},
      } : {
        executable: process.execPath, cwd: consumer,
        args: ['--input-type=module', '-e', sdkChild, project, 'approve', document.file, document.format,
          prior, checkpoint, 'model_invocation', 'false', String(deadline), 'sdk',
          key, certificate, settlementFixture, JSON.stringify([resultName]), ''],
        env,
      };
      const stopped = await stopAfterObservedModelCommit({...childSpec, timeout: deadline, observe});
      report.pids['settlement-cut'] = stopped.pid;
      cut = stopped.committed;
    }
    retainModelRecoveryCut(ref, cut);
    assert.equal(cut.runId, state.run_id);
    assert(cut.expires !== undefined);
    const remaining = cut.expires - Date.now();
    assert(remaining < deadline, 'Use the original claim expiry');
    if (remaining >= 0) await delay(remaining + 1);

    if (modelRecovery.outcome === 'foreign-account') {
      const accountPath = join(project, 'state/account.json');
      const original = await readFile(accountPath);
      const account = JSON.parse(original.toString());
      assert.equal(typeof account.account_id, 'string');
      account.account_id += '-different';
      const before = journalCounts(journal);
      try {
        await writeFile(accountPath, JSON.stringify(account));
        await assert.rejects(sdk('reconcile', 'foreign-account-reconcile'),
          (error: {code?: number; stderr?: string}) =>
            error.code === 1 && /\bLocalHostOpeningUnavailable\b/u.test(error.stderr ?? ''));
      } finally {
        await writeFile(accountPath, original);
      }
      assert.deepEqual(readModelCut(ref), cut);
      assert.deepEqual(journalCounts(journal), before);
      await checkModelRecoveryResult(ref, cut);
      return;
    }
    const recovered: State = entry === 'cli'
      ? await native('matrix-reconcile', 'reconcile', state.run_id, '--json')
      : (await sdk('reconcile', 'matrix-reconcile')).state;
    assert.equal(recovered.run_id, cut.runId);
    assert.notEqual(report.pids['settlement-cut'], report.pids['matrix-reconcile']);
    if (modelRecovery.outcome === 'success') {
      assert.deepEqual([recovered.status, recovered.control?.physical_stop, recovered.checkpoint?.kind],
        ['waiting_checkpoint', 'confirmed', 'model_invocation']);
      const next = recovered.checkpoint?.checkpoint_id ?? recovered.checkpoint?.id;
      assert(next && next !== checkpoint);
      assert.equal(report.requests, 2);
      assert.deepEqual(readModelCut(ref).calls, cut.calls);
      if (entry === 'cli') {
        await native('matrix-next', 'approve', next, '--signer', reviewer, '--wait', '--json');
      } else {
        await sdk('approve', 'matrix-next', {checkpoint: next, kind: 'model_invocation', nextCheckpoint: false});
      }
    } else {
      assert.deepEqual([recovered.status, recovered.result_available, report.requests],
        ['needs_reconciliation', false, 2]);
    }
    await checkModelRecoveryResult(ref, cut, recovered);
  }

  async function nativeStopped(phase: string, expectedExit: number, ...args: string[]): Promise<State | undefined> {
    const wire = (await child(phase, [...nativeArgs, ...args], project, expectedExit)).trim();
    if (!wire) return undefined;
    const reply = JSON.parse(wire);
    return reply.state ?? reply;
  }
  async function verifyFailedRun(expected: TerminalCase, original?: State) {
    const requests = report.requests;
    const counts = journalCounts(journal);
    const saved = await lookup('cold-lookup');
    const ref = saved.admission?.ref ?? saved.ref;
    assert.equal(lookupPhase(saved), 'ready');
    assert.deepEqual(saved.submissionRef, JSON.parse(await readFile(refFile, 'utf8')));
    assert(ref);
    await retainReference(ref);
    const cold = entry === 'cli'
      ? await native('cold', 'status', ...runSelection, '--json') : await sdk('cold');
    assert.deepEqual(cold.ref, ref);
    const state: State = cold.state;
    report.runId ??= state.run_id;
    assert.equal(state.run_id, report.runId);
    const retained = savedRunState(journal, state.run_id);
    assert.deepEqual(terminal(state), terminal(retained));
    assert.equal(state.revision, retained.revision);
    assert.equal(state.control?.revision, retained.control?.revision);
    if (original) {
      assert.deepEqual(terminal(original), terminal(retained));
      assert.equal(original.revision, retained.revision);
    }
    assert.equal(state.status, expected.status);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    if ('code' in expected) assert.equal(state.terminal_error?.code, expected.code);
    if ('message' in expected) assert.equal(state.terminal_error?.message, expected.message);
    assert.equal(requests, expected.posts);
    assert.equal(report.requests, requests);
    assert.equal(counts.client_runs, 1);
    assert.equal(counts.client_model_call_originals, expected.entries);
    assert.equal(counts.client_model_call_settlements, 0);
    assert.equal(counts.public_index, 0);
    assert.equal(counts.client_effect_row_receipt, 0);
    assert.deepEqual(await readdir(destination), []);
    assert.deepEqual(journalCounts(journal), counts);
    assert.equal(new Set(Object.values(report.pids)).size, Object.keys(report.pids).length);
    assert.ifError(peerError);
    report.lastState = terminal(state);
    report.storage = counts;
    report.crossCheck = {kind: expected.cause, status: state.status, stop: state.control.physical_stop,
      revision: state.revision, sent: requests, entries: expected.entries, settlements: 0,
      extraSends: report.requests - requests};
    report.phase = 'complete';
  }

  async function verifyStore(runDefinitionCid: string) {
    assert.equal(journalCounts(journal).client_effect_row_receipt, testCase.store ? 1 : 0);
    if (!testCase.store) return undefined;
    const receipts = readCommittedEffectReceipts(project, runDefinitionCid);
    assert.equal(receipts.length, 1);
    assert.deepEqual(await readdir(destination), ['one.jsonl']);
    const output = join(destination, 'one.jsonl');
    const contents = testCase.expectedStoreBody;
    assert(contents !== null);
    assert.equal(await readFile(output, 'utf8'), contents);
    const {ino, mtimeNs} = await stat(output, {bigint: true});
    return {contents, ino, mtimeNs, receipts};
  }

  let pendingApproval: {ref: Ref; checkpointId: string; before: ReturnType<typeof observeModelApproval>} | undefined;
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
    // A handoff shares the same explicit operator adoption. Use the Runtime
    // selected by its installed CLI, even when the SDK submits first.
    const adoptionRuntime = entry === 'cli' || crossCheck?.cause === 'saved-response' || effectRecovery?.recoverWith === 'cli'
      ? await realpath(platformPackage) : join(localNode, '_build/local-runtime');
    if (crossCheck?.cause === 'saved-response' || effectRecovery?.recoverWith === 'cli') {
      const runtime = await nativeLocalAdoptionRuntimeForTest(adoptionRuntime);
      assert(runtime);
      env.ACTQL_NATIVE_LOCAL_RUNTIME = runtime;
    }
    await child('adopt', [installer, project, endpoint, sourceSha, 'direct-project', certificate,
      testCase.csv ? 'csv-file-store' : 'file-store',
      adoptionRuntime,
      lateRefusal ? '--mismatched-model-policy' : testCase.csv ? '--eight-row-source' : '--match-model-policy', policy], consumer);
    const checked = entry === 'cli' ? await native('check', 'check', ...input) : await sdk('check');
    report.check = checked.report;
    assertCheck(checked);
    assert.equal(journalCounts(journal).client_runs, 0);
    assert.equal(report.requests, 0);
    assert.deepEqual(await readdir(destination), []);
    const issued = entry === 'cli' ? await native('issue', 'new-submission', '--request-id', 'installed-shape') : await sdk('issue');
    await writeFile(refFile, canonicalText(issued), {flag: 'wx'});
    if (automaticRecovery) {
      await recoverAutomaticallyAllowedModel();
      return;
    }
    if (interruptedModel) {
      assert.equal(entry, 'cli');
      // Target the Native owner, since killing the launcher leaves its child alive.
      const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
      assert(runtime && env.ACTQL_TEST_NATIVE_LOCAL_CLI);
      report.phase = 'submit-until-model-entry';
      const owner = runChild(env.ACTQL_TEST_NATIVE_LOCAL_CLI, [...nativeArgs.slice(1), 'run',
        ...input, ...selection, '--operation-attempt-id', 'installed-shape'], {
        cwd: project, env: {...env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, timeout: deadline,
        maxBuffer: 2 * 1024 * 1024,
      });
      assert(owner.child.pid);
      report.pids['interrupted-model-owner'] = owner.child.pid;
      const exited = owner.then(() => undefined, (error: {signal?: string; stdout?: string}) => error);
      try {
        await Promise.race([modelRequest, exited.then(error => {
          assert.ifError(error);
          assert.fail('Native Run returned before the original Model POST entered');
        })]);
        const saved = await lookup('entered-run');
        assert.equal(lookupPhase(saved), 'ready');
        assert.deepEqual(saved.submissionRef, issued);
        const ref = saved.ref;
        assert(ref);
        const definition = ref.runDefinitionCid;
        await retainReference(ref);
        const entered = readModelResponseCommits(journal, definition);
        report.runId = entered.runId;
        const durable = effectRecoveryRunOriginal(journal, definition);
        const savedMaterials = {
          task: typeof durable.body.task_materials_cid === 'string',
          effect: typeof durable.body.effect_material_originals === 'string',
        };
        const originalWireSha256 = createHash('sha256').update(durable.wire).digest('hex');
        const observation: NonNullable<Report['interruptedModel']> = {
          entered, savedMaterials, originalWireSha256, observed: [],
        };
        report.interruptedModel = observation;
        assert.equal(entered.checkpointId, undefined, 'Allow enters before any Model approval');
        assert.deepEqual(entered.calls.map(call => [call.slot, call.saved]), [[0, null]]);
        const counts = journalCounts(journal);
        assert.deepEqual(counts, {client_runs: 1, public_index: 0, client_model_call_originals: 1,
          client_model_call_settlements: 0, client_effect_row_receipt: 0});
        assert.equal(entered.committedResults, 0);
        assert.equal(report.requests, 1);
        assert.deepEqual(await readdir(destination), []);
        const failures: unknown[] = [];
        async function observeOwner(
          ownerState: InterruptedModelObservation['owner'],
          operation: InterruptedModelObservation['operation'],
          observer: InterruptedModelObservation['entry'],
        ) {
          const observed: InterruptedModelObservation = {owner: ownerState, operation, entry: observer};
          observation.observed.push(observed);
          const label = ownerState + '-' + operation + '-' + observer;
          try {
            const reply = observer === 'cli'
              ? await native(label, operation, ...(operation === 'status' ? runSelection : ['--ref-file', runFile]),
                '--json')
              : await sdk('interrupted-model-' + operation, label, undefined, 'retained-sdk');
            if (observer === 'sdk' || operation === 'status' || reply.ref !== undefined) {
              assert.deepEqual(reply.ref, ref);
            }
            if (observer === 'cli' && operation === 'status') assert.deepEqual(reply.submissionRef, issued);
            const state: State = reply.state ?? reply;
            observed.state = state;
            observed.requests = report.requests;
            observed.storage = journalCounts(journal);
            const current = effectRecoveryRunOriginal(journal, definition);
            observed.originalWireSha256 = createHash('sha256').update(current.wire).digest('hex');
            assert.deepEqual([state.run_id, state.control?.revision, state.result_available],
              [entered.runId, entered.revision, false]);
            assert.equal(state.status, ownerState === 'live' ? 'running' : 'needs_reconciliation');
            if (ownerState === 'lost') {
              assert.equal(state.control?.physical_stop, 'unknown');
              assert.deepEqual(state.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
            }
            assert.equal(current.revision, durable.revision);
            assert.equal(current.wire, durable.wire);
            assert.deepEqual(readModelResponseCommits(journal, definition), entered);
            assert.deepEqual(observed.storage, counts);
            assert.deepEqual(await readdir(destination), []);
            assert.equal(report.requests, 1);
            assert.ifError(peerError);
          } catch (error) {
            observed.failure = diagnostic(error);
            failures.push(error);
          }
        }
        report.phase = 'observe-live-model-owner';
        await Promise.all([observeOwner('live', 'status', 'cli'), observeOwner('live', 'status', 'sdk')]);
        assert.equal(owner.child.exitCode, null);
        assert.equal(owner.child.signalCode, null);
        assert(owner.child.kill('SIGKILL'));
        const cut = await exited;
        assert(cut);
        assert.equal(cut.signal, 'SIGKILL');
        assert.equal(cut.stdout, '');
        observation.killed = 'SIGKILL';
        allowResponse();

        report.phase = 'observe-interrupted-model-owner';
        await observeOwner('lost', 'reconcile', 'cli');
        await observeOwner('lost', 'reconcile', 'sdk');
        await observeOwner('lost', 'status', 'cli');
        assert.equal(new Set(Object.values(report.pids)).size, Object.keys(report.pids).length);
        if (failures.length) throw new AggregateError(failures, 'Observe the live and interrupted Native Model owner');
        assert.deepEqual(savedMaterials, testCase.store
          ? {task: false, effect: true}
          : {task: true, effect: false});
        report.storage = counts;
        report.crossCheck = {kind: 'interrupted-model-owner', status: 'needs_reconciliation', stop: 'unknown',
          sent: 1, entries: 1, settlements: 0, extraSends: 0};
        report.phase = 'complete';
        return;
      } finally {
        if (owner.child.exitCode === null && owner.child.signalCode === null) owner.child.kill('SIGKILL');
        await exited;
        allowResponse();
      }
    }
    if (effectRecovery) {
      const recoveryReport: NonNullable<Report['effectRecovery']> = {
        entry: effectRecovery.recoverWith, firstOperation: effectRecovery.operation,
      };
      report.effectRecovery = recoveryReport;
      const processLifetime = new AbortController();
      const original = sdk('cut-before-effect-review', undefined, undefined, sdkConnection, processLifetime.signal);
      let observer: Promise<{ref: Ref; state?: State; physicalStarts: number}> | undefined;
      try {
        await Promise.race([modelRequest, original.then(() => assert.fail('Model stopped before the provider entered'))]);
        // A separate SDK process can take longer to open than the Model
        // response deadline. Release the mock reply after the durable Entry
        // read, then obtain the public reference while the producer is held.
        const beforeResponse = readModelResponseCommits(journal);
        const definition = beforeResponse.runDefinitionCid;
        assert.equal(beforeResponse.calls.length, 1);
        const [originalEntry] = beforeResponse.calls;
        assert(originalEntry && originalEntry.slot === 0 && originalEntry.saved === null);
        assert.equal(report.requests, 1);
        recoveryReport.beforeResponse = beforeResponse;
        const durableCut = original.catch(error => {
          // The recovery operation has not been released. Keep the producer's
          // original failure and identify how far its admitted call progressed.
          try {
            recoveryReport.missingCut = readModelResponseCommits(journal, definition);
          } catch (readIssue) {
            recoveryReport.missingCutReadIssue = diagnostic(readIssue);
          }
          throw error;
        });
        void durableCut.catch(() => {});
        allowResponse();
        const committed = join(project, 'checkpointless-settlement-committed');
        await Promise.race([
          awaitRecoveryFile(committed, processLifetime.signal),
          durableCut.then(() => assert.fail('Producer returned before the committed settlement was observed')),
        ]);
        const event = JSON.parse(await readFile(committed, 'utf8'));
        assert.equal(event.boundary, 'infer_model_settlement_committed');
        assert.equal(event.attemptCid, originalEntry.attempt);
        assert.equal(event.runDefinitionCid, definition);
        assert.equal(event.runId, beforeResponse.runId);
        const held = readModelResponseCommits(journal, definition);
        assert.equal(held.calls.length, 1);
        assert(held.calls[0]?.saved && held.calls[0].attempt === originalEntry.attempt);
        const heldRows = journalCounts(journal);
        assert.equal(heldRows.public_index, 0);
        assert.equal(heldRows.client_effect_row_receipt, 0);
        const admitted = await sdk('lookup', 'lookup-original-ref');
        assert.equal(admitted.kind, 'ready');
        assert.deepEqual(admitted.submissionRef, issued);
        const ref: Ref = admitted.admission.ref;
        assert.equal(ref.runDefinitionCid, definition);
        await retainReference(ref);
        if (effectRecovery.recoverWith === 'sdk' && effectRecovery.operation !== 'attach') {
          observer = sdk('checkpointless-' + effectRecovery.operation, 'first-recovery',
            undefined, sdkConnection, processLifetime.signal);
          void observer.catch(() => {});
          await Promise.race([
            awaitRecoveryFile(join(project, 'checkpointless-observer-ready'), processLifetime.signal),
            observer.then(() => assert.fail('Observer completed before the producer stopped')),
          ]);
          // This attach can only observe the still-owned producer. The
          // selected recovery operation must run after the original exit.
        }
        assert.deepEqual(readModelResponseCommits(journal, definition), held);
        assert.deepEqual(journalCounts(journal), heldRows);
        assert.equal(report.requests, 1);
        await writeFile(join(project, 'checkpointless-producer-release'), '', {flag: 'wx'});
        const cut = await durableCut;
        assert.equal(cut.boundary, 'infer_model_settlement_committed');
        assert.equal(cut.runDefinitionCid, ref.runDefinitionCid);
        assert.equal(cut.runId, beforeResponse.runId);
        assert.equal(cut.attemptCid, originalEntry.attempt);
        const before = effectRecoveryRunOriginal(journal, ref.runDefinitionCid);
        assert(before.checkpoint == null);
        assert.equal(typeof before.body.effect_material_originals, 'string');
        const source = readOriginalModelCalls(journal, ref.runDefinitionCid, 1);
        assert.equal(source.runId, cut.runId);
        assert(source.calls[0]?.kind === 'saved' && source.calls[0]?.attemptCid === cut.attemptCid);
        const beforeStorage = journalCounts(journal);
        assert.equal(beforeStorage.client_runs, 1);
        assert.equal(beforeStorage.client_model_call_originals, 1);
        assert.equal(beforeStorage.client_model_call_settlements, 1);
        assert.equal(beforeStorage.public_index, 0);
        assert.equal(beforeStorage.client_effect_row_receipt, 0);
        assert.equal(report.requests, 1);
        report.runId = cut.runId;
        recoveryReport.before = {revision: before.revision, checkpointKind: null,
          requests: report.requests, storage: beforeStorage};
        await rename(join(project, 'data', 'events.csv'), join(project, 'data', 'withheld-events.csv'));
        let pending: State | undefined;
        if (effectRecovery.recoverWith === 'cli') {
          switch (effectRecovery.operation) {
            case 'attach': {
              const reply = await native('first-recovery', 'attach', '--ref-file', runFile);
              assert.deepEqual(reply.ref, ref);
              break;
            }
            case 'status': {
              const reply = await native('first-recovery', 'status', ...runSelection, '--json');
              assert.deepEqual(reply.ref, ref);
              assert.deepEqual(reply.submissionRef, issued);
              pending = reply.state;
              break;
            }
            case 'wait':
              pending = await native('first-recovery', 'wait', '--ref-file', runFile);
              break;
            case 'reconcile': {
              const reply = await native('first-recovery', 'reconcile', '--ref-file', runFile, '--json');
              pending = reply.state ?? reply;
              break;
            }
          }
        } else {
          if (observer) await writeFile(join(project, 'checkpointless-resume'), '', {flag: 'wx'});
          const reply = observer ? await observer : await sdk('checkpointless-attach', 'first-recovery');
          assert.deepEqual(reply.ref, ref);
          assert.equal(reply.physicalStarts, 0);
          pending = reply.state;
        }
        const after = effectRecoveryRunOriginal(journal, ref.runDefinitionCid);
        const checkpoint = typeof after.checkpoint?.checkpoint === 'string'
          ? JSON.parse(after.checkpoint.checkpoint) : after.checkpoint?.checkpoint;
        const afterStorage = journalCounts(journal);
        recoveryReport.after = {revision: after.revision, checkpointKind: checkpoint?.kind ?? null,
          requests: report.requests, storage: afterStorage};
        assert(after.revision > before.revision);
        assert(after.checkpoint);
        assert.equal(checkpoint?.kind, 'effect_set');
        assert(after.checkpoint.resolution_cid == null);
        assert.equal(checkpoint.run_id, cut.runId);
        assert.equal(checkpoint.run_definition_cid, ref.runDefinitionCid);
        const storedCheckpoint: State = JSON.parse(after.checkpoint.state);
        assert.equal(storedCheckpoint.run_id, cut.runId);
        assert.equal(storedCheckpoint.status, 'waiting_checkpoint');
        assert.equal(storedCheckpoint.checkpoint?.checkpoint_id, checkpoint.checkpoint_id);
        assert.equal(storedCheckpoint.checkpoint?.checkpoint_cid, checkpoint.checkpoint_cid);
        // The retained Submission records the stopped producer. The public
        // status operation restores the Checkpoint's lifecycle and stop jointly.
        const producer = savedRunState(journal, cut.runId);
        assert.equal(producer.control?.revision, after.revision);
        assert.equal(producer.control.physical_stop, 'confirmed');
        recoveryReport.producerStop = {revision: producer.control.revision, status: producer.status,
          stop: producer.control.physical_stop};
        if (effectRecovery.operation === 'attach') {
          assert.equal(pending, undefined);
          const cold = effectRecovery.recoverWith === 'cli'
            ? await native('observe-after-attach', 'status', ...runSelection, '--json')
            : await sdk('cold', 'observe-after-attach');
          assert.deepEqual(cold.ref, ref);
          if (effectRecovery.recoverWith === 'cli') assert.deepEqual(cold.submissionRef, issued);
          assert.notEqual(report.pids['observe-after-attach'], report.pids['first-recovery']);
          assert.notEqual(report.pids['observe-after-attach'], report.pids['cut-before-effect-review']);
          pending = cold.state;
        }
        assert(pending, 'The authorized recovery observation must return a Run state');
        recoveryReport.observed = terminal(pending);
        assert.deepEqual(terminal(pending), {...terminal(storedCheckpoint), stop: 'confirmed'});
        assert.equal(pending.control?.revision, after.revision);
        assert.equal(pending.checkpoint?.kind, checkpoint.kind);
        assert.equal(pending.checkpoint?.id ?? pending.checkpoint?.checkpoint_id, checkpoint.checkpoint_id);
        assert.equal(pending.checkpoint?.checkpoint_cid, checkpoint.checkpoint_cid);
        assert.deepEqual(pending.next_action, storedCheckpoint.next_action);
        assert.deepEqual(effectRecoveryRunOriginal(journal, ref.runDefinitionCid), after);
        assert.deepEqual(journalCounts(journal), afterStorage);
        assert.deepEqual(readOriginalModelCalls(journal, ref.runDefinitionCid, 1), source);
        const extraSends = report.requests - recoveryReport.before.requests;
        assert.equal(extraSends, 0);
        assert.deepEqual(afterStorage, beforeStorage);
        assert.deepEqual(await readdir(destination), []);
        assert.notEqual(report.pids['cut-before-effect-review'], report.pids['first-recovery']);
        assert.ifError(peerError);
        report.storage = afterStorage;
        report.crossCheck = {kind: effectRecovery.cause, status: pending.status,
          stop: pending.control?.physical_stop, revision: after.revision, sent: report.requests,
          entries: Number(afterStorage.client_model_call_originals),
          settlements: Number(afterStorage.client_model_call_settlements), extraSends};
        report.phase = 'complete';
        return;
      } finally {
        processLifetime.abort();
        allowResponse();
        await original.catch(() => {});
        await observer?.catch(() => {});
      }
    }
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
      if (lateRefusal) report.crossCheck = {kind: 'preparation', sent: 0, entries: 0, settlements: 0, extraSends: 0};
      report.phase = 'complete';
      return;
    }
    if (finish?.at === 'submit') {
      const original = entry === 'cli'
        ? await nativeStopped('submit', 1, 'run', ...input, ...selection, '--operation-attempt-id', 'installed-shape')
        : (await sdk('submit')).state;
      if (entry !== 'cli') assert(original);
      await verifyFailedRun(finish, original);
      return;
    }
    let cliNamedArgs: string[] | undefined;
    const cliInline = ['--source', source, '--format', document.format, '--json'];
    if (naming && entry === 'cli') {
      await writeFile(join(project, 'naming-parameters.json'), '{}\n', {flag: 'wx'});
      cliNamedArgs = [...selection, '--params', 'naming-parameters.json', '--operation-attempt-id', 'installed-shape',
        '--request-id', 'installed-shape', '--request-name', 'installed-shape', ...(testCase.store ? ['--stop-before', 'commit'] : [])];
      const explanation = await native('explain-before-run', 'explain', ...programInput,
        '--params', 'naming-parameters.json', '--explanation-json');
      assert.equal(explanation.plan.provider_io, 0);
      const help = await child('command-help', [...nativeArgs, '--help'], project);
      assert.doesNotMatch(help, /^\s+start\s{2,}/mu);
      const beforeArgumentRefusals = journalCounts(journal);
      const rejectArguments = (phase: string, args: string[], diagnostic: RegExp) =>
        assert.rejects(native(phase, ...args), (error: {code?: number; stdout?: string; stderr?: string}) => {
          assert.equal(error.code, 2);
          assert.equal(error.stdout, '');
          assert.match(error.stderr ?? '', /\bACTQL_E_ARGUMENT_INVALID\b/u);
          assert.match(error.stderr ?? '', diagnostic);
          return true;
        });
      await rejectArguments('removed-aql-file', ['aql', '--program-file', document.file],
        /unexpected argument '--program-file'/u);
      await rejectArguments('removed-aql-named', ['aql', 'SELECT 42 AS n', '--request-id', 'installed-shape'],
        /unexpected argument '--request-id'/u);
      if (document.format !== 'json') {
        await rejectArguments('inline-without-format', ['run', '--source', source, '--json', ...cliNamedArgs],
          /required argument was not provided: 'format' \(required by 'source'\)/u);
        await rejectArguments('both-input-kinds', ['run', '--source', source, ...input, ...cliNamedArgs],
          /conflicting arguments: program-file and source/u);
      }
      const afterArgumentRefusals = journalCounts(journal);
      assert.deepEqual(afterArgumentRefusals, beforeArgumentRefusals);
      assert.equal(afterArgumentRefusals.client_runs, 0);
      assert.equal(report.requests, 0);
    }
    const firstInline = naming && testCase.store && document.format === 'aql';
    const submitCli = (phase: string) => native(phase, 'run', ...(firstInline ? cliInline : input),
      ...(cliNamedArgs ?? [...selection, '--operation-attempt-id', 'installed-shape']));
    const submitted = entry === 'cli' ? await (async () => {
      if (!naming || testCase.store) return submitCli('submit');
      assert.equal(journalCounts(journal).client_runs, 0);
      const concurrent = await Promise.allSettled([submitCli('submit'), submitCli('submit-overlap')]);
      const winner = concurrent.find(reply => reply.status === 'fulfilled');
      if (!winner) throw new AggregateError(concurrent.map(reply =>
        reply.status === 'rejected' ? reply.reason : undefined), 'Neither first submission was admitted');
      for (const reply of concurrent) {
        if (reply.status === 'fulfilled') assert.deepEqual(reply.value, winner.value);
        else {
          const problem = reply.reason as {code?: number; stdout?: string; stderr?: string};
          assert.equal(problem.code, 1);
          assert.equal(problem.stdout, '');
          assert.match(problem.stderr ?? '', /\b(?:LocalPublicationStoreLockUnavailable|LocalSubmissionAcceptanceUnknown)\b/u);
        }
      }
      assert.notEqual(report.pids.submit, report.pids['submit-overlap']);
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        const starts = database.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.physical_start_claimed') AS started
          FROM actql_records WHERE namespace='client_runs'`).all().map(row => row.started);
        assert.deepEqual(starts, [1], 'one admitted original holds its physical-start claim');
      } finally {database.close();}
      return winner.value;
    })() : await sdk(naming ? 'named-submit' : 'submit', 'submit');
    let state: State = entry === 'cli' ? submitted : submitted.state;
    assert(state.run_id);
    report.runId = state.run_id;
    report.lastState = terminal(state);
    let rows = submitted.rows;
    let namedRows = submitted.namedRows;
    let savedExplanation = submitted.savedExplanation;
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
    if (modelRecovery) {
      await recoverDelegatedModel(state, ref);
      return;
    }
    if (naming) {
      if (entry === 'cli') {
        assert(cliNamedArgs);
        const explainSaved = (phase: string) => native(phase, 'explain', '--run', state.run_id, '--json');
        const before = await explainSaved('explain-original-run');
        const replayInput = firstInline || document.format === 'json' ? input : cliInline;
        const replayArguments = cliNamedArgs;
        const replay = async () => {
          const phases = ['replay-first', 'replay-overlap'] as const;
          const outcomes = await Promise.allSettled(phases.map(phase =>
            native(phase, 'run', ...replayInput, ...replayArguments)));
          return outcomes.map((outcome, index) => ({phase: phases[index], outcome}));
        };
        const beforeReplay = journalCounts(journal);
        const replays = testCase.store ? await replay()
          : await withHeldNativePublicationLock(join(project, 'results', '.actql-publication.lock'), async () => {
            const observations = await replay();
            await assert.rejects(native('fresh-under-publication-lock', 'run', ...input),
              (error: {code?: number; stdout?: string; stderr?: string}) =>
                error.code === 1 && error.stdout === '' &&
                /\bLocalPublicationStoreLockUnavailable\b/u.test(error.stderr ?? ''));
            return observations;
          });
        for (const {phase, outcome} of replays) {
          report.phase = phase;
          if (outcome.status === 'rejected') throw outcome.reason;
          assert.deepEqual(outcome.value, submitted);
        }
        assert.deepEqual(journalCounts(journal), beforeReplay);
        assert.deepEqual(await explainSaved('explain-replayed-run'), before);
        const retained = await lookup('replayed-lookup');
        assert.deepEqual(retained.ref, ref);
        const competingInputs: [string, ...string[]][] = [];
        if (document.format !== 'json') {
          const alternateFormat = 'aql-text';
          assert.equal(document.format, 'aql');
          assert.notEqual(document.format, alternateFormat);
          assert.equal(await readFile(join(project, document.file), 'utf8'), source);
          const changed = source.replace('id = 1', 'id = 2');
          assert.notEqual(changed, source);
          competingInputs.push(
            ['different-body', '--source', changed, '--format', document.format],
            ['different-format', '--program-file', document.file, '--format', alternateFormat],
          );
        }
        for (const [label, ...competing] of competingInputs) {
          await assert.rejects(native(label, 'run', ...competing, '--json', ...cliNamedArgs),
            (error: {code?: number; stdout?: string; stderr?: string}) =>
              error.code === 1 && error.stdout?.trim() === '' &&
              /\bLocalSubmissionIntentConflict\b/u.test(error.stderr ?? ''));
        }
        if (competingInputs.length > 0) {
          assert.deepEqual(await lookup('lookup-after-conflicts'), retained);
        }
      } else if (testCase.store) {
        const checkpoint = state.checkpoint?.id ?? state.checkpoint?.checkpoint_id;
        assert(checkpoint);
        const controls: NonNullable<Report['namingControls']> = await sdk('named-control', 'named-control',
          {checkpoint, kind: 'model_invocation', nextCheckpoint: false});
        if (entry === 'https') assert.equal(controls.revoked, 'CheckpointAnswerDenied');
        await writeFile(join(project, 'naming-controls.json'), canonicalText(controls.stopped), {flag: 'wx'});
        assert.deepEqual(await sdk('named-control-status'), controls.stopped);
        report.namingControls = controls;
      }
      assert.equal(report.requests, 0);
      assert.equal(journalCounts(journal).client_effect_row_receipt, 0);
      assert.deepEqual(await readdir(destination), []);
    }
    if (finish?.at === 'approve' || crossCheck?.cause === 'saved-response') {
      assert.equal(state.status, 'waiting_checkpoint');
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.checkpoint?.kind, 'model_invocation');
      assert.equal(report.requests, 0);
      assert.deepEqual(await readdir(destination), []);
      const checkpoint = state.checkpoint?.id ?? state.checkpoint?.checkpoint_id;
      assert(checkpoint);
      const approval = {checkpoint, kind: 'model_invocation', nextCheckpoint: false} as const;
      pendingApproval = {ref, checkpointId: checkpoint, before: observeModelApproval(journal, ref, checkpoint, report.requests)};
      if (finish) {
        let original: State | undefined;
        if (entry === 'cli') {
          try {
            original = await nativeStopped('approve', 0, 'approve', checkpoint, '--signer', reviewer, '--wait', '--json');
            assert(original);
          } catch (error) {
            const reply = error as {code?: number; stdout?: string; stderr?: string};
            if (finish.cause !== 'lost-response' || reply.code !== 1 || reply.stdout?.trim() ||
                !reply.stderr?.includes('LocalResultPublicationNotReady')) throw error;
          }
        } else {
          original = (await sdk('approve', 'approve', {...approval, nextCheckpoint: finish.cause === 'lost-response'})).state;
          assert(original);
        }
        await verifyFailedRun(finish, original);
        return;
      }
      assert(crossCheck?.cause === 'saved-response');
      const cut = await sdk('cut-after-settlement', 'cut-after-settlement', approval);
      assert.equal(cut.boundary, 'infer_model_settlement_committed');
      assert.equal(cut.runId, state.run_id);
      assert.deepEqual(cut.ref, ref);
      assert.equal(cut.runDefinitionCid, ref.runDefinitionCid);
      assert.equal(cut.slot, 0);
      assert.equal(report.requests, 1);
      const modelHandoff: NonNullable<Report['modelHandoff']> = {submittedBy: entry, signedAndSettledBy: 'sdk'};
      report.modelHandoff = modelHandoff;
      const originalStorage = journalCounts(journal);
      assert.equal(originalStorage.public_index, 0);
      const before = readOriginalModelCalls(journal, ref.runDefinitionCid, 1);
      assert.equal(before.runId, state.run_id);
      assert(before.calls[0]?.kind === 'saved' && before.calls[0].attemptCid === cut.attemptCid);
      const lease = readJoinedModelLease(project, ref);
      assert.equal(lease.resolution, cut.resolutionCid);
      assert.deepEqual(lease.settlements, [cut.attemptCid]);
      await rename(join(project, 'data', 'events.csv'), join(project, 'data', 'withheld-events.csv'));
      const operation = crossCheck.operation;
      const cliRecovery = operation === 'cli-reconcile-first' || operation === 'cli-status-then-reconcile';
      if (entry === 'cli' && operation === 'cli-status-then-reconcile') {
        const joined = observeModelApproval(journal, ref, checkpoint, report.requests);
        await rejectForeignReconciliation(ref, state.run_id);
        assert.deepEqual(observeModelApproval(journal, ref, checkpoint, report.requests), joined);
        assert.deepEqual(readJoinedModelLease(project, ref), lease);
      }
      await retainReference(ref);
      const leaseWait = AbortSignal.timeout(deadline);
      let remaining = lease.expires - Date.now();
      while (remaining >= 0) {
        assert(remaining < deadline, 'The original lease must fit the test boundary');
        await delay(remaining + 1, undefined, {signal: leaseWait});
        remaining = lease.expires - Date.now();
      }
      modelHandoff.recovery = {operation, ref, submissionRef: issued, cutPid: report.pids['cut-after-settlement'],
        cutAttemptCid: cut.attemptCid, cutResolutionCid: cut.resolutionCid, originalLeaseExpiresAt: lease.expires,
        original: originalStorage};
      if (operation === 'cli-status-then-reconcile' || operation === 'sdk-status-then-reconcile') {
        const observer = cliRecovery
          ? await native('before-reconcile', 'status', ...runSelection, '--json')
          : await sdk('cold', 'before-reconcile');
        assert.deepEqual(observer.ref, ref);
        assert.equal(observer.state.run_id, state.run_id);
        assert.equal(observer.state.status, 'resuming');
        assert.equal(observer.state.result_available, false);
      }
      assert.deepEqual(readJoinedModelLease(project, ref), lease);
      assert.deepEqual(readOriginalModelCalls(journal, ref.runDefinitionCid, 1), before);
      assert.deepEqual(journalCounts(journal), originalStorage);
      assert.equal(report.requests, 1);
      const reconciliation = cliRecovery
        ? await native('reconcile', 'reconcile', '--ref-file', runFile, '--json')
        : await sdk(operation === 'same-submission-resubmit' ? 'resubmit-after-settlement'
          : operation === 'sdk-attach-then-reconcile' ? 'attach-then-reconcile' : 'reconcile');
      if (!cliRecovery) assert.deepEqual(reconciliation.ref, ref);
      const afterRecovery = journalCounts(journal);
      assert.deepEqual(afterRecovery, {...originalStorage, public_index: 1});
      modelHandoff.recovery.afterRecovery = afterRecovery;
      assert.deepEqual(readOriginalModelCalls(journal, ref.runDefinitionCid, 1), before);
      assert.equal(report.requests, 1);
      const recovered: State = reconciliation.state ?? reconciliation;
      assert.equal(recovered.run_id, state.run_id);
      assert.equal(recovered.status, 'succeeded');
      assert.equal(recovered.control?.physical_stop, 'confirmed');
      assert.equal(recovered.result_available, true);
      if (operation !== 'same-submission-resubmit') modelHandoff.reconciledBy = cliRecovery ? 'cli' : 'sdk';
      const requestsBeforeCold = report.requests;
      assert.equal(requestsBeforeCold, 1);
      let coldState: State;
      let coldRows: unknown;
      if (cliRecovery) {
        const rowsBeforeCold = entry === 'cli' ? await nativeRows('recovered-result', recovered.run_id) : undefined;
        // An authenticated Journal-only status preserves the outcome and
        // leaves current Result availability for a fresh Store observation.
        const retained = await native('cold-reference-status', 'status', ...runSelection, '--json');
        assert.deepEqual(retained.ref, ref);
        assert.deepEqual(retained.submissionRef, issued);
        assert.deepEqual(terminal(retained.state), {...terminal(recovered), available: false});
        assert.deepEqual(Object.keys(retained.state.result_availability), ['answer']);
        assert.equal(retained.state.result_availability.answer.state, 'unknown');
        assert.equal(retained.state.result_availability.answer.reason, 'verification_pending');
        assert.deepEqual(retained.state.next_action, {kind: 'refresh_availability', results: ['answer']});
        // Positional status reads current Store availability and returns the
        // portable RunState directly.
        coldState = await native('cold', 'status', state.run_id, '--json');
        // Use the existing Result process after the cold status in both CLI recovery cases.
        const phase = rowsBeforeCold === undefined ? 'recovered-result' : 'cold-recovered-result';
        coldRows = await nativeRows(phase, recovered.run_id);
        if (rowsBeforeCold !== undefined) assert.deepEqual(coldRows, rowsBeforeCold);
      } else {
        const cold = await sdk('cold');
        assert.deepEqual(cold.ref, ref);
        coldState = cold.state;
        coldRows = cold.rows;
        assert.deepEqual(coldRows, reconciliation.rows);
      }
      assert.deepEqual(terminal(coldState), terminal(recovered));
      assert.deepEqual(coldRows, testCase.expectedRows);
      modelHandoff.recovery.rows = coldRows;
      assert.deepEqual(journalCounts(journal), afterRecovery);
      assert.deepEqual(readOriginalModelCalls(journal, ref.runDefinitionCid, 1), before);
      assert.equal(report.requests, requestsBeforeCold);
      assert.deepEqual(await readdir(destination), []);
      assert.equal(new Set(Object.values(report.pids)).size, Object.keys(report.pids).length);
      assert.ifError(peerError);
      assert.equal(new Set(Object.values(report.pids)).size, Object.keys(report.pids).length);
      report.storage = journalCounts(journal);
      assert.equal(report.storage.client_runs, 1);
      assert.equal(report.storage.client_model_call_originals, 1);
      assert.equal(report.storage.client_model_call_settlements, 1);
      assert.equal(report.storage.client_effect_row_receipt, 0);
      report.lastState = terminal(coldState);
      report.crossCheck = {kind: 'saved-response', status: recovered.status, stop: recovered.control.physical_stop,
        revision: recovered.revision, sent: requestsBeforeCold, entries: 1, settlements: 1,
        extraSends: report.requests - requestsBeforeCold};
      report.phase = 'complete';
      return;
    }
    const answered = new Set<string>();
    let settledPosts = 0;
    for (const [index, batchSize] of modelBatchSizes.entries()) {
      assert.equal(state.run_id, report.runId);
      assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(terminal(state)));
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.checkpoint?.kind, 'model_invocation');
      const checkpoint = state.checkpoint?.id ?? state.checkpoint?.checkpoint_id;
      assert(checkpoint && !answered.has(checkpoint));
      answered.add(checkpoint);
      assert.equal(report.requests, settledPosts);
      if (dependentModel) assert.equal(journalCounts(journal).client_model_call_settlements, settledPosts);
      assert.deepEqual(await readdir(destination), []);
      pendingApproval = {ref, checkpointId: checkpoint, before: observeModelApproval(journal, ref, checkpoint, report.requests)};
      if (entry === 'cli') {
        state = await native('approve-' + index, 'approve', checkpoint, '--signer', reviewer, '--wait', '--json');
      } else {
        const answer = await sdk(naming ? 'named-approve' : 'approve', 'approve-' + index, {checkpoint, kind: 'model_invocation',
          nextCheckpoint: index + 1 < modelBatchSizes.length || testCase.store});
        assert.deepEqual(answer.ref, ref);
        state = answer.state;
        rows = answer.rows;
        namedRows = answer.namedRows;
        savedExplanation = answer.savedExplanation;
      }
      pendingApproval = undefined;
      report.lastState = terminal(state);
      settledPosts += batchSize;
      if (expectedBatches !== undefined) {
        assert.equal(report.requests, settledPosts);
        const counts = journalCounts(journal);
        assert.equal(counts.client_model_call_originals, settledPosts);
        assert.equal(counts.client_model_call_settlements, settledPosts);
        assert.equal(counts.client_effect_row_receipt, 0);
        assert.equal(counts.public_index, 0);
      }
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
        const answer = await sdk(naming ? 'named-approve' : 'approve', 'approve-effect',
          {checkpoint, kind: 'effect_set', nextCheckpoint: false});
        assert.deepEqual(answer.ref, ref);
        state = answer.state;
        rows = answer.rows;
        namedRows = answer.namedRows;
        savedExplanation = answer.savedExplanation;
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
    assert.equal(beforeCold.client_runs, 1 + (report.namingControls?.stopped.length ?? 0));
    assert.equal(beforeCold.client_model_call_originals, testCase.expectedPosts.length);
    assert.equal(beforeCold.client_model_call_settlements, testCase.expectedPosts.length);
    if (fixtureResultName !== undefined || expectedBatches !== undefined) assert.equal(beforeCold.public_index, 1);
    const requestsBeforeCold = report.requests;
    const originalStore = await verifyStore(ref.runDefinitionCid);
    const terminalContent = 'terminalCapacityRows' in testCase ? await (async () => {
      const run = JSON.parse(await readFile(join(project, 'source', 'run.json'), 'utf8'));
      const store = join(project, run.native.run.store_name);
      const files = (await readdir(store)).filter(file => /^captured-content-[0-9a-f]{64}$/u.test(file));
      assert.equal(files.length, 1);
      const path = join(store, files[0]);
      assert.equal(await readFile(path, 'utf8'), testCase.expectedContentBody);
      const {dev, ino, mtimeNs, ctimeNs} = await stat(path, {bigint: true});
      return {path, original: [dev, ino, mtimeNs, ctimeNs]};
    })() : undefined;
    const normalization = caseNormalizationSelected ? savedNormalizationReceipt(journal) : undefined;
    if (entry === 'cli') {
      rows = await nativeRows('first-published-result', state.run_id);
      namedRows = await nativeNamedRows('first-published-result', state.run_id);
    }
    if (terminalContent) {
      const programPath = join(project, document.file);
      await rename(programPath, programPath + '.withheld');
    }
    const cold = entry === 'cli' ? await (async () => {
      const original = fixtureResultName !== undefined ? savedRunState(journal, state.run_id) : undefined;
      const startedAt = Date.now();
      const observed = await native('cold', 'status', state.run_id, '--json');
      const finishedAt = Date.now();
      if (original) {
        report.coldObservation = {startedAt, finishedAt, storedAt: original.updated_at, observedAt: observed.updated_at};
        assertSavedRunReread(journal, original, observed, [resultName, ...additionalResultNames], {startedAt, finishedAt});
      }
      return {state: observed, rows: await nativeRows('cold-result', state.run_id),
        namedRows: await nativeNamedRows('cold-result', state.run_id)};
    })() : await sdk(naming ? 'named-cold' : 'cold', 'cold');
    if (entry === 'cli' && testCase.name === 'c-m0-w0' && !crossCheck) {
      await retainReference(ref);
      await rejectForeignReconciliation(ref, state.run_id);
      const reconciled = await native('reconcile', 'reconcile', '--ref-file', runFile, '--json');
      const observed = reconciled.state ?? reconciled;
      assert.deepEqual(terminal(observed), terminal(cold.state));
      assert.equal(observed.revision, cold.state.revision);
      assert.deepEqual(await nativeRows('reconciled-result', state.run_id), cold.rows);
    }
    const saved = await lookup('cold-lookup');
    assert.equal(lookupPhase(saved), 'ready');
    assert.deepEqual(saved.admission?.ref ?? saved.ref, ref);
    if (entry !== 'cli') {
      assert.deepEqual(cold.ref, ref);
      if (naming) {
        assert(savedExplanation);
        assert.deepEqual(cold.savedExplanation, savedExplanation);
      }
    }
    assert.deepEqual(terminal(cold.state), {runId: report.runId, status: 'succeeded', stop: 'confirmed',
      available: true, error: undefined});
    if (entry !== 'cli' && fixtureResultName !== undefined) assert.equal(cold.state.revision, state.revision);
    assert.deepEqual(cold.rows, rows);
    assert.deepEqual(namedRows ?? {}, expectedNamedResults);
    assert.deepEqual(cold.namedRows ?? {}, expectedNamedResults);
    const contentBody = originalStore?.contents ?? expectedContent;
    if (contentBody !== undefined) {
      const cid = 'sha256:' + createHash('sha256').update(contentBody).digest('hex');
      assert.equal(cold.rows.length, 1);
      const {name, content, media_type, size_bytes, row_count} = cold.rows[0];
      const bytes = Buffer.byteLength(contentBody);
      assert.deepEqual(Object.keys(cold.rows[0]).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
      assert.deepEqual([name, media_type, Number(size_bytes), Number(row_count)],
        ['one.jsonl', 'application/x-ndjson', bytes, 'attachmentRows' in testCase ? testCase.attachmentRows : 1]);
      assert.deepEqual([content.metadata.content_cid, content.metadata.media_type, Number(content.metadata.size_bytes)],
        [cid, media_type, bytes]);
    } else {
      if (fixtureResultName !== undefined) {
        const canonicalRows = (values: unknown[]) => values.map(value => canonicalText(value)).sort();
        assert.deepEqual(canonicalRows(cold.rows), canonicalRows(testCase.expectedRows));
      } else {
        assert.deepEqual(cold.rows, testCase.expectedRows);
      }
    }
    if (!testCase.store) assert.deepEqual(await readdir(destination), []);
    assert.equal(new Set(Object.values(report.pids)).size, Object.keys(report.pids).length);
    assert.deepEqual(journalCounts(journal), beforeCold);
    if (normalization) {
      assert.deepEqual(savedNormalizationReceipt(journal), normalization);
      report.normalizationJournalCid = normalization.cid;
    }
    assert.deepEqual(await verifyStore(ref.runDefinitionCid), originalStore);
    if (terminalContent) {
      const {dev, ino, mtimeNs, ctimeNs} = await stat(terminalContent.path, {bigint: true});
      assert.deepEqual([dev, ino, mtimeNs, ctimeNs], terminalContent.original);
    }
    assert.equal(report.requests, testCase.expectedPosts.length);
    assert.ifError(peerError);
    report.storage = beforeCold;
    report.verified = {approvals: answered.size, ...(effectApproval ? {effectApproval} : {}),
      cold: terminal(cold.state), rows: cold.rows,
      ...(fixtureResultName !== undefined ? {revision: cold.state.revision} : {}),
      ...(additionalResultNames.length > 0 ? {namedRows: cold.namedRows} : {}),
      writes: testCase.store ? 1 : 0, coldAdditionalRequests: report.requests - requestsBeforeCold};
    if (naming) {
      report.crossCheck = {kind: 'public-run-naming', status: cold.state.status, stop: cold.state.control?.physical_stop,
        revision: cold.state.revision, sent: report.requests, entries: Number(beforeCold.client_model_call_originals),
        settlements: Number(beforeCold.client_model_call_settlements), extraSends: report.requests - requestsBeforeCold};
    }
    report.phase = 'complete';
  } catch (error) {
    report.failure = {phase: report.phase, problem: diagnostic(error), peer: peerError && diagnostic(peerError)};
    if (pendingApproval) {
      const {ref, checkpointId, before} = pendingApproval;
      try {report.failedModelApproval = {before, after: observeModelApproval(journal, ref, checkpointId, report.requests)};}
      catch { /* Keep the original public failure if its saved approval cannot be read. */ }
    }
    // A failed public reply can still own a saved Run. Lookup once, then read
    // that Run using the same entry point. In particular, no retry of submit,
    // approve or STORE may fill a missing terminal or refusal.
    if ('submit' in report.pids) {
      try {
        const saved = await lookup('failure-lookup');
        const phase = lookupPhase(saved);
        if (phase === 'ready') {
          const runId = report.runId ?? saved.requestId;
          const state = entry !== 'cli' ? (await sdk('cold', 'failure-status')).state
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
assert.equal(matrix.modelImports.length, 25);
assert.equal(providerCases.cases.length, 12);
const caseNormalizations = caseNormalizationSelected ? await (async () => {
  const {DuckDBInstance}: typeof import('@duckdb/node-api') =
    createRequire(join(localNode, 'package.json'))('@duckdb/node-api');
  const database = await DuckDBInstance.create(':memory:');
  try {
    const connection = await database.connect();
    try { return await installedCaseNormalizationCases(connection); }
    finally { connection.closeSync(); }
  } finally { database.closeSync(); }
})() : [];
const modelImportCases = [...matrix.modelImports, ...matrix.effectPublication];
const allCases = [...matrix.cases, ...modelImportCases, ...providerCases.cases, ...caseNormalizations];
assert.equal(new Set(allCases.map(attempt => attempt.name)).size, allCases.length);
const originalEffectCases = new Set([
  'independent-model-content-producer-first-store',
  'independent-model-content-producer-second-store',
  'same-unit-model-content-producer-first-store',
  'same-unit-model-content-producer-second-store',
  'effect-import-values-and-file-model-store',
]);
const effectPublicationCases = matrix.modelImports.filter(candidate => originalEffectCases.has(candidate.name));
assert.equal(effectPublicationCases.length, originalEffectCases.size);
async function readTerminalCapacityCases(): Promise<TerminalCapacityCase[]> {
  const filename = process.env.ACTQL_TERMINAL_CAPACITY_MATRIX;
  assert(filename && isAbsolute(filename), 'Pass the original terminal capacity selection');
  const selected = JSON.parse(await readFile(filename, 'utf8')) as {
    adoption: {relationAndArtifactRows: number; installedArtifactProfileBytes: number};
    scenarios: Array<{
      input: 'values' | 'csv'; rows: number; store: boolean; program: string; programSha256: string;
      expectedContent: string; expectedBytes: number; expectedContentCid: string;
      csv: {path: string; sha256: string} | null;
    }>;
  };
  const original = selected.scenarios.filter(row => row.input === 'csv' || row.store);
  assert.equal(original.length, 6);
  const inputs = dirname(filename);
  return Promise.all(original.map(async row => {
    const [source, expectedContent] = await Promise.all([
      readFile(resolve(inputs, row.program), 'utf8'),
      readFile(resolve(inputs, row.expectedContent), 'utf8'),
    ]);
    assert.equal(createHash('sha256').update(source).digest('hex'), row.programSha256);
    assert.equal(Buffer.byteLength(expectedContent), row.expectedBytes);
    assert.equal('sha256:' + createHash('sha256').update(expectedContent).digest('hex'), row.expectedContentCid);
    let csvInputs: TerminalCapacityCase['csvInputs'];
    if (row.input === 'csv') {
      assert(row.csv);
      const events = await readFile(resolve(inputs, row.csv.path), 'utf8');
      assert.equal(createHash('sha256').update(events).digest('hex'), row.csv.sha256);
      csvInputs = {events, labels: providerCases.csv.labels};
    }
    return {
      name: `terminal-${row.input}-${row.rows}-${row.store ? 'store' : 'result'}`,
      program: row.input === 'csv' ? 'terminal.aql' : 'terminal.program.json',
      source, format: row.input === 'csv' ? 'aql' : 'json', csv: row.input === 'csv', store: row.store,
      secondTable: false, model: false, resultName: 'file', csvInputs,
      expectedRows: [], expectedPosts: [], expectedStoreBody: row.store ? expectedContent : null,
      expectedContentBody: expectedContent, attachmentRows: row.rows,
      terminalCapacityRows: selected.adoption.relationAndArtifactRows,
      terminalCapacityArtifactBytes: selected.adoption.installedArtifactProfileBytes,
    };
  }));
}
const cases = modelImportsSelected ? modelImportCases
  : effectPublicationSelected ? [...effectPublicationCases, ...matrix.effectPublication]
  : selection === '--engine-csv-providers' ? providerCases.cases
  : caseNormalizationSelected ? caseNormalizations
  : terminalCapacitySelected ? await readTerminalCapacityCases()
  : csvInferStoreSelected ? matrix.cases.filter(({name}) => name === 'c-m1-w1') : matrix.cases;
if (csvInferStoreSelected) assert.equal(cases.length, 1, 'Expected the original CSV INFER and STORE case');
const reports: Report[] = [];
const failures: Error[] = [];
async function observeCase(entry: Entry, testCase: Case, crossCheck?: CrossCheck) {
  const recovery = crossCheck?.cause === 'saved-response' ? crossCheck.operation : undefined;
  const recoveryName = recovery === 'cli-status-then-reconcile' ? (entry === 'cli' ? 'cli-reconcile' : undefined)
    : recovery === 'sdk-status-then-reconcile' ? undefined : recovery;
  const effectRecovery = crossCheck?.cause === 'checkpointless-effect-recovery' ? crossCheck : undefined;
  const name = [entry, testCase.name, crossCheck?.cause, recoveryName,
    effectRecovery?.recoverWith, effectRecovery?.operation].filter(Boolean).join('-');
  const report: Report = {name, phase: 'prepare', pids: {}, requests: 0};
  reports.push(report);
  try {
    await runCase(entry, testCase, report, crossCheck);
    console.log(`${report.name} succeeded`);
  } catch (error) {
    failures.push(new Error(`${report.name}: ${JSON.stringify(report.failure)}`, {cause: error}));
  }
  return report.crossCheck;
}
const cliEffectRecoverySelected = reconcileOnly || selection === '--checkpointless-effect-recovery-cli';
const checkpointlessEffectSelected = cliEffectRecoverySelected || selection === '--checkpointless-effect-recovery' ||
  selection === '--checkpointless-effect-recovery-sdk';
if (checkpointlessEffectSelected) {
  const testCase = matrix.cases.find(candidate => candidate.name === 'c-m1-w1');
  assert(testCase?.csv && testCase.store);
  const entries = selection === '--checkpointless-effect-recovery-sdk' ? ['sdk'] as const
    : cliEffectRecoverySelected ? ['cli'] as const : ['cli', 'sdk'] as const;
  const operations = reconcileOnly ? ['reconcile'] as const : ['attach', 'status', 'wait', 'reconcile'] as const;
  for (const recoverWith of entries) {
    for (const operation of operations) {
      await observeCase('sdk', testCase, {cause: 'checkpointless-effect-recovery', recoverWith, operation});
    }
  }
  assert.equal(reports.length, entries.length * operations.length);
}
if (savedResponseFirstSelected) {
  const testCase = matrix.cases.find(candidate => candidate.name === 'c-m1-w0');
  assert(testCase?.csv && !testCase.store && testCase.expectedPosts.length === 1);
  const operations = ['cli-reconcile-first', 'sdk-attach-then-reconcile',
    'same-submission-resubmit'] as const;
  for (const operation of operations) {
    await observeCase('sdk', testCase, {cause: 'saved-response', operation});
  }
  assert.equal(reports.length, operations.length);
}
if (interruptedModelSelected) {
  for (const [name, store] of [['a-m1-w0', false], ['a-m1-w1', true]] as const) {
    const testCase = matrix.cases.find(candidate => candidate.name === name);
    assert(testCase && !testCase.csv && testCase.store === store);
    await observeCase('cli', testCase, {cause: 'interrupted-model-owner'});
  }
  assert.equal(reports.length, 2);
}
if (!modelSettlementRecoverySelected &&
    !interruptedModelSelected && !checkpointlessEffectSelected && !savedResponseFirstSelected &&
    selection !== '--terminal-parity' && selection !== '--public-run-naming') {
  const observeEntry = async (entry: Entry) => {
    for (const testCase of cases) await observeCase(entry, testCase);
  };
  if (terminalCapacitySelected) {
    await observeEntry('cli');
    await observeEntry('sdk');
  } else {
    await Promise.all((['cli', 'sdk'] as const).map(observeEntry));
  }
  assert.equal(reports.length, cases.length * 2);
}
if (caseNormalizationSelected) {
  const byName = new Map(reports.map(report => [report.name, report]));
  for (const test of caseNormalizations) {
    const native = byName.get('cli-' + test.name);
    const sdk = byName.get('sdk-' + test.name);
    if (native?.phase !== 'complete' || sdk?.phase !== 'complete') continue;
    if (native.normalizationJournalCid !== sdk.normalizationJournalCid) {
      failures.push(new Error(test.name + ': CLI and SDK retained different original normalization journals'));
    }
  }
  for (const entry of ['cli', 'sdk'] as const) {
    const implicit = byName.get(entry + '-case-searched-int64-select');
    const explicit = byName.get(entry + '-case-searched-int64-explicit');
    if (implicit?.phase !== 'complete' || explicit?.phase !== 'complete') continue;
    if (implicit.normalizationJournalCid === explicit.normalizationJournalCid) {
      failures.push(new Error(entry + ': omitted ELSE did not receive its own normalization journal'));
    }
  }
}
if (modelImportsSelected) {
  for (const name of ['effect-import-values-and-file-model', 'effect-import-values-and-file-model-store']) {
    const testCase = matrix.modelImports.find(candidate => candidate.name === name);
    assert(testCase);
    await Promise.all((['cli', 'sdk'] as const).map(entry =>
      observeCase(entry, testCase, {cause: 'undeclared-source'})));
  }
}
if (modelImportsSelected || selection === '--terminal-parity') {
  const programs = ['c-m1-w0', 'c-m1-w1'].map(name => {
    const testCase = matrix.cases.find(candidate => candidate.name === name);
    assert(testCase);
    return testCase;
  });
  const start = reports.length;
  for (const terminalCase of terminalCases) {
    for (const program of programs) {
      const observed = await Promise.all((['cli', 'sdk', 'https'] as const).map(entry =>
        observeCase(entry, program, terminalCase)));
      if (observed.every(item => item !== undefined)) {
        try {
          const facts = ({status, stop, sent, entries, settlements, extraSends}: NonNullable<Report['crossCheck']>) =>
            ({status, stop, sent, entries, settlements, extraSends});
          const [native, local, remote] = observed;
          assert.deepEqual(facts(local), facts(native));
          assert.deepEqual(facts(remote), facts(native));
        } catch (error) {
          failures.push(new Error(`${program.name} ${terminalCase.cause}: terminal parity`, {cause: error}));
        }
      }
    }
  }
  const [result] = programs;
  await Promise.all([
    observeCase('cli', result, {cause: 'saved-response', operation: 'sdk-status-then-reconcile'}),
    observeCase('cli', result, {cause: 'saved-response', operation: 'cli-status-then-reconcile'}),
    observeCase('sdk', result, {cause: 'saved-response', operation: 'cli-status-then-reconcile'}),
    observeCase('cli', result, {cause: 'preparation', code: 'ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE'}),
    observeCase('sdk', result, {cause: 'preparation', code: 'ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE'}),
  ]);
  assert.equal(reports.length - start, 29);
}
if (modelImportsSelected || selection === '--public-run-naming') {
  const runNaming = {cause: 'public-run-naming'} as const;
  for (const [name, entries] of [
    ['c-m0-w0', ['cli', 'sdk', 'https']],
    ['b-m0-w0', ['cli', 'sdk', 'https']],
    ['c-m1-w1', ['cli', 'sdk', 'https']],
  ] as const) {
    const testCase = matrix.cases.find(candidate => candidate.name === name);
    assert(testCase);
    await Promise.all(entries.map(entry => observeCase(entry, testCase, runNaming)));
  }
}
if (modelSettlementRecoverySelected) {
  const original = matrix.cases.find(candidate => candidate.name === 'f20-14-j-m1-w0');
  assert(original && !original.store);
  const specimens: readonly [string, 'file' | 'values', 'cli' | 'sdk',
    ModelSettlementRecovery['authority'], ModelSettlementRecovery['outcome']][] = [
    ['file-success-cli', 'file', 'cli', 'delegate', 'success'],
    ['values-success-cli', 'values', 'cli', 'delegate', 'success'],
    ['file-success-sdk', 'file', 'sdk', 'delegate', 'success'],
    ['values-success-sdk', 'values', 'sdk', 'delegate', 'success'],
    ['file-unanswered-sdk', 'file', 'sdk', 'delegate', 'unanswered'],
    ['values-foreign-account-sdk', 'values', 'sdk', 'delegate', 'foreign-account'],
    ['file-success-allow-sdk', 'file', 'sdk', 'allow', 'success'],
  ];
  for (const [name, input, entry, authority, outcome] of specimens) {
    const program = JSON.parse(original.source);
    program.id = 'model-settlement-' + input + '-outcomes';
    const [seed, main] = program.stages;
    seed.steps[0].values.rows = [{id: '1', text: 'first'}, {id: '2', text: 'second'}];
    if (input === 'file') {
      seed.inputs = {events: {connector: 'local', resource: 'events', view: 'records'}};
      seed.steps = [{from: 'events', filter: {lte: [{field: 'id'}, {literal: 2}]}},
        {select: [{id: 'name'}, {text: 'name'}], as: 'seed'}];
    }
    main.steps[1].infer.on_non_success = 'outcomes';
    const testCase = {...original, name, source: JSON.stringify(program), csv: input === 'file',
      expectedPosts: ['first', 'second', 'ok', 'ok'], expectedModelBatchSizes: [2, 2]};
    await observeCase(entry, testCase, {cause: 'model-settlement-recovery', authority, outcome});
  }
}
await writeFile(join(scratch.path, 'report.json'), JSON.stringify({sourceSha, reports}, null, 2) + '\n');
if (failures.length) throw new AggregateError(failures, 'Installed Run shapes did not all complete');
scratch.passed();
