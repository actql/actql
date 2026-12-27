// Fresh ordinary controls on one original captured Run. The existing default
// remains public cancellation; no internal Host, resubmit, signer or retry.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile, writeFile, stat, rm} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {connect, type Client, type RunReference} from '@actql/node';
import {observeRecordApprovalDescriptors} from './record-approval/scoped-fds.fixture.mjs';
import {assertEffectInputRetired, assertHeldEffectInput, observeEffectInputRetirement} from './observe-effect-input-retirement.mjs';

type FileSnapshot = {bytes: string; file: {dev: string; ino: string; size: string; mtimeNs: string}};
type CheckpointSummary = Exclude<Parameters<Client['reviewCheckpoint']>[0], string>;
type Handoff = {template: string; variant: string; before: FileSnapshot; ref: RunReference;
  runId: string; checkpointId: string; summary: CheckpointSummary; reviewBase64: string};
type ErrorCode = {code?: string};
type Outcome = {mode: string; pid: number; originalRun: boolean; targetUnchanged: boolean;
  reviewRestored?: boolean; currentChanged?: boolean; cancellationKind?: string; runStatus?: string;
  refusal?: unknown; terminalCode?: string; staleApprovalRefused?: boolean;
  effectInputRetirement?: {bytes: number; objects: number; firstClose: boolean};
  effectInputReopened?: {close: string; open: string}};
// Resolve the copied module in the installed child, with its authored interface.
const {workflowWorkObservation} = await import(new URL('./work-observation.fixture.mjs', import.meta.url).href) as
  typeof import('../../adapters/host-node/fixtures/work-observation.fixture.mjs');

const [handoffPath, mode = 'paused-cancel'] = process.argv.slice(2);
assert.equal(typeof handoffPath, 'string');
assert(['approve-deny', 'paused-cancel', 'changed-current'].includes(mode));
const original = JSON.parse(await readFile(handoffPath, 'utf8')) as Handoff;
assert.equal(original.template, 'deal-review-mock');
assert.ok(['two-models', 'two-models-whole'].includes(original.variant));
const roots = [resolve('.actql'), resolve('mock')];
const descriptorsBefore = await observeRecordApprovalDescriptors(roots);
assert.equal(descriptorsBefore.openPaths.length, 0);
const targetState = async () => {
  const info = await stat('mock/data.json', {bigint: true});
  return {bytes: await readFile('mock/data.json', 'utf8'), file: {
    dev: String(info.dev), ino: String(info.ino), size: String(info.size), mtimeNs: String(info.mtimeNs)}};
};
const save = (suffix: string, value: unknown) => writeFile(handoffPath + suffix,
  JSON.stringify(value) + '\n', {mode: 0o600, flag: 'wx'});
const workObservation = workflowWorkObservation({trackOriginal: true});
const actual: Outcome = {mode, pid: process.pid, originalRun: false, targetUnchanged: false};
let client: Client | undefined, failed = false, primary: ErrorCode | undefined, closeFailed = false,
  closeFailure: ErrorCode | undefined, closeReturned = false;
let diagnosticFailed = false, diagnosticFailure: ErrorCode | undefined;
let effectBeforeClose: ReturnType<typeof observeEffectInputRetirement> | undefined;
let retirementObstruction: string | undefined;
let reviewInput: ReturnType<typeof observeEffectInputRetirement> | undefined;
let refusedResolution: string | undefined;
try {
  assert.deepEqual(await targetState(), original.before);
  let expectedTarget = original.before;
  if (mode === 'changed-current') {
    // Change BOTH captured rows so no untouched sibling can legitimately be
    // written. Preserve these external edits rather than restoring old bytes.
    const document = JSON.parse(original.before.bytes) as {salesforce: {Opportunity: {rows: {id: string; StageName: string}[]}}},
      rows = document.salesforce.Opportunity.rows;
    assert.deepEqual(rows.map(row => row.id).sort(), ['006Acme', '006Globex']);
    for (const row of rows) row.StageName = 'Closed Won';
    await writeFile('mock/data.json', JSON.stringify(document, null, 2) + '\n');
    expectedTarget = await targetState();
    assert.notEqual(expectedTarget.bytes, original.before.bytes);
    actual.currentChanged = true;
  }
  client = await connect({mode: 'local', installation: {directory: '.actql',
    observation: workObservation.connection}, profile: 'mock'});
  const execution = await client.attach(original.ref);
  assert.deepEqual(execution.ref, original.ref);
  const before = await execution.status();
  assert.equal(before.run_id, original.runId);
  assert.equal(before.status, 'waiting_checkpoint');
  assert.equal(before.checkpoint!.id, original.checkpointId);
  actual.originalRun = true;
  if (mode === 'paused-cancel') {
    const waiting = observeEffectInputRetirement('.actql', original);
    assert.equal(waiting.runStatus, 'waiting_checkpoint');
    assertHeldEffectInput(waiting);
    await save('.waiting-input.json', waiting);
    const obstruction = join('.actql', 'results', waiting.identity.allocation, 'test-owned-obstruction');
    await writeFile(obstruction, '', {flag: 'wx', mode: 0o600});
    retirementObstruction = obstruction;
    const cancellation = await execution.cancel();
    // Keep the exact returned operation before any outcome assertion/wait.
    await save('.cancellation.json', cancellation);
    assert.equal(cancellation.kind, 'accepted'); actual.cancellationKind = cancellation.kind;
    const terminal = await execution.wait();
    assert.equal(terminal.run_id, original.runId); assert.equal(terminal.status, 'cancelled');
    assert.equal(terminal.control!.physical_stop, 'confirmed'); assert.equal(terminal.result_available, false);
    effectBeforeClose = observeEffectInputRetirement('.actql', original, waiting.identity.material);
    await save('.cancelled-input.json', effectBeforeClose);
    const accepted = cancellation.cancellation;
    assert.deepEqual(accepted.ref, original.ref);
    assert.equal(accepted.cancelRef.expectedRevision, waiting.runRevision);
    assert.deepEqual(effectBeforeClose, {...waiting, runStatus: 'cancelled', runRevision: accepted.revision,
      cancelId: accepted.cancelRef.cancelId, state: 'reclaiming', payloadRevision: waiting.payloadRevision + 1});
    Object.assign(actual, {runStatus: terminal.status, physicalStop: terminal.control!.physical_stop,
      resultAvailable: terminal.result_available});
  } else {
    assert.equal(Buffer.from((await client.reviewCheckpoint(original.summary)).bytes).toString('base64'),
      original.reviewBase64);
    if (mode === 'approve-deny') {
      // A changed source does not replace the adopted Account. The separately
      // adopted Sign-deny test exercises the actual Host decision.
      const held = observeEffectInputRetirement('.actql', original);
      assertHeldEffectInput(held);
      const path = join('.actql', 'source', 'account.json');
      const adopted = join('.actql', 'state', 'account.json');
      const body = await readFile(path);
      assert.deepEqual(await readFile(adopted), body);
      const account = JSON.parse(body.toString('utf8')) as {entries: {operation?: {any_of?: string[]}; outcome: string}[]};
      const rules = account.entries.filter(entry => entry.operation?.any_of?.includes('sign'));
      assert.equal(rules.length, 1);
      assert.deepEqual(rules[0]!.operation!.any_of, ['sign']);
      assert.equal(rules[0]!.outcome, 'allow');
      rules[0]!.outcome = 'deny';
      const denied = JSON.stringify(account);
      try {
        await writeFile(path, denied);
        assert.equal(await readFile(path, 'utf8'), denied);
        await assert.rejects(client.approve(original.checkpointId), cause => {
          const failure = cause as ErrorCode & {authorization?: unknown; signed?: unknown};
          assert.equal(failure.code, 'CheckpointLookupUnavailable');
          assert.equal(failure.authorization, undefined);
          assert.equal(failure.signed, undefined);
          actual.refusal = {code: failure.code};
          return true;
        });
        assert.equal(await readFile(path, 'utf8'), denied);
      } finally {
        await writeFile(path, body);
      }
      assert.deepEqual(await readFile(path), body);
      assert.deepEqual(await readFile(adopted), body);
      const state = await execution.status();
      assert.equal(state.run_id, original.runId); assert.equal(state.status, 'waiting_checkpoint');
      assert.equal(state.checkpoint!.id, original.checkpointId);
      actual.runStatus = state.status;
      assert.deepEqual(state.checkpoint, before.checkpoint);
      assert.deepEqual(observeEffectInputRetirement('.actql', original), held);
      const review = await client.reviewCheckpoint(original.summary);
      assert.equal(review.artifactCid, original.summary.reviewProjectionCid);
      assert.equal(Buffer.from(review.bytes).toString('base64'), original.reviewBase64);
      actual.reviewRestored = true;
    } else {
      // The returned application can retire an unsent refusal before wait
      // resolves. Bind the live payload and ciphertexts to the original Review.
      reviewInput = observeEffectInputRetirement('.actql', original);
      assertHeldEffectInput(reviewInput);
      assert.equal(reviewInput.runStatus, 'waiting_checkpoint');
      assert.equal(reviewInput.runRevision, before.control!.revision);
      const answer = await client.approve(original.checkpointId);
      await save('.approval.json', answer);
      assert.equal(answer.results.length, 1); assert.equal(answer.results[0].status, 'committed');
      assert.equal(answer.signed.length, 1);
      const resolution = JSON.parse(answer.signed[0].resolutionWire);
      assert.equal(resolution.decision, 'approved'); assert.equal(resolution.run_id, original.runId);
      assert.equal(resolution.run_definition_cid, original.ref.runDefinitionCid);
      assert.equal(resolution.checkpoint_cid, (original.summary as CheckpointSummary & {checkpointCid: string}).checkpointCid);
      assert.equal(resolution.review_projection_cid, original.summary.reviewProjectionCid);
      const terminal = await execution.wait();
      Object.assign(actual, {runStatus: terminal.status, terminalCode: terminal.terminal_error?.code,
        physicalStop: terminal.control?.physical_stop, resultAvailable: terminal.result_available});
      assert.equal(terminal.run_id, original.runId); assert.equal(terminal.status, 'failed');
      assert.equal(terminal.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
      assert.equal(terminal.control!.physical_stop, 'confirmed');
      assert.equal(terminal.result_available, false);
      assert.equal(typeof resolution.resolution_cid, 'string');
      refusedResolution = resolution.resolution_cid;
      effectBeforeClose = observeEffectInputRetirement('.actql', original, reviewInput.identity.material, refusedResolution);
      assertEffectInputRetired(reviewInput, effectBeforeClose, terminal.control!.revision);
      // The actual failed preflight's typed cause is observed separately.
      // A generic failed Run or opaque MoonBitHostFailure cannot supply it.
    }
  }
  assert.deepEqual(await targetState(), expectedTarget); actual.targetUnchanged = true;
} catch (error) {failed = true; primary = error as ErrorCode;}
// Preserve this original primary BEFORE FIRST close. Do not retry the public
// action or convert an unobserved/pending close into successful cleanup.
try {
  await save('.cancel.before-close.json', {phase: 'cancel', mode, pid: process.pid,
    failed, primaryCode: primary?.code, firstClose: {attempted: false, returned: false}});
} catch (error) {diagnosticFailed = true; diagnosticFailure = error as ErrorCode;}
if (client !== undefined) {
  try {await client.close(); closeReturned = true;}
  catch (error) {closeFailed = true; closeFailure = error as ErrorCode;}
}
let descriptorsAfter;
try {
  if (effectBeforeClose !== undefined && closeReturned) {
    const {material} = effectBeforeClose.identity;
    const after = observeEffectInputRetirement('.actql', original, material, refusedResolution);
    await save('.closed-input.json', after);
    if (retirementObstruction === undefined) {
      assert.ok(reviewInput && refusedResolution);
      assert.deepEqual(after, effectBeforeClose);
      actual.effectInputRetirement = {bytes: reviewInput.identity.bytes, objects: 1, firstClose: true};
      await save('.effect-input-retirement.json', {before: reviewInput, stopped: effectBeforeClose, after});
    } else {
      await stat(retirementObstruction);
      assert.deepEqual(after, effectBeforeClose);
      const script = fileURLToPath(new URL('./combined-effect-input-retirement-public.mjs', import.meta.url));
      const scanAndDrain = JSON.parse(execFileSync(process.execPath, [
        script, process.cwd(), dirname(resolve(handoffPath)), material,
      ], {encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']}));
      retirementObstruction = undefined;
      const reopened = await connect({mode: 'local', installation: {directory: '.actql'}, profile: 'mock'});
      try {
        const afterReopen = observeEffectInputRetirement('.actql', original, material);
        assertEffectInputRetired(effectBeforeClose, afterReopen);
        const retained = await (await reopened.attach(original.ref)).status();
        assert.equal(retained.run_id, original.runId);
        assert.equal(retained.status, 'cancelled');
        assert.equal(retained.control!.physical_stop, 'confirmed');
        assert.equal(retained.result_available, false);
        actual.effectInputReopened = {close: after.state, open: afterReopen.state};
        await save('.effect-input-retirement.json', {before: effectBeforeClose, after, afterReopen, scanAndDrain});
      } finally {await reopened.close();}
    }
  }
  descriptorsAfter = await observeRecordApprovalDescriptors(roots);
}
catch (error) {diagnosticFailed = true; diagnosticFailure ??= error as ErrorCode;}
finally {
  if (retirementObstruction !== undefined) {
    try {await rm(retirementObstruction, {force: true});}
    catch (error) {diagnosticFailed = true; diagnosticFailure ??= error as ErrorCode;}
  }
}
const fdClosed = descriptorsAfter?.openPaths.length === 0;
const work = workObservation.forOriginal(original.ref);
let workFailed = false;
try {
  assert.equal(work.complete, true); assert.equal(work.sourceAcquisitionStarts, 0);
  assert.equal(work.modelCallStarts, 0); assert.equal(work.effectReplacementReturns, 0);
  if (mode === 'changed-current') {
    assert.deepEqual(work.effectPreflightFailure, {available: true, code: 'EffectTargetVersionMismatch',
      kind: 'target_version_mismatch', phase: 'effect_apply_preflight'});
    actual.refusal = work.effectPreflightFailure; actual.staleApprovalRefused = true;
  }
} catch {workFailed = true;}
console.log(JSON.stringify({...actual, phase: 'cancel',
  status: failed || closeFailed || diagnosticFailed || !fdClosed || workFailed ? 'failed' : 'passed',
  primaryCode: primary?.code, cleanupCode: closeFailure?.code, diagnosticCode: diagnosticFailure?.code,
  firstClose: {attempted: client !== undefined, returned: closeReturned}, workObservation: work,
  aliveScopedFD: {before: descriptorsBefore.openPaths.length, after: descriptorsAfter?.openPaths.length},
  qualification: 'Actual public control and FIRST close; descriptor snapshot is not cleanup acknowledgement'}));
if (failed || closeFailed || diagnosticFailed || !fdClosed || workFailed) process.exitCode = 1;
