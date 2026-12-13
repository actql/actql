import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {existsSync} from 'node:fs';
import {chmod, link, lstat, mkdtemp, readFile, readdir, rename, rm, symlink, unlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {promisify} from 'node:util';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {ensureAuthorizationRuntime, ensureCheckpointRuntime} from './authorization-fixture.mjs';
import {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';
import {openSourceCaptureFiles} from './local-continuation-evidence.mjs';
import {createPrivateEvidenceKey, loadPrivateEvidenceKey} from './fixtures/raw-private-evidence-key.fixture.mjs';

import {openSqliteCheckpointJournal} from
  './sqlite-checkpoint-journal.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';

ensureAuthorizationRuntime();
ensureCheckpointRuntime();
const runtime = await loadCheckpointRuntime();
function classifier(t, state, observed = []) {
  const journal = openSqliteCheckpointJournal(join(state, 'journal'), {
    runtime: {...runtime, runOutcomeTerminal(status) {
      observed.push(status);
      return runtime.runOutcomeTerminal(status);
    }},
    expectedAuthorityScopeCid: `sha256:${'5'.repeat(64)}`,
    authorizeResolution() { throw new Error('not used'); },
    attestResolution() { throw new Error('not used'); },
  });
  t.after(() => journal.close());
  return journal.isTerminalRunOutcome;
}
const moon = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href);

test('the combined Source capture file port uses the original retention and holding records', async t => {
  const state = await mkdtemp(join(tmpdir(), 'actql-source-capture-files-'));
  t.after(() => rm(state, {recursive: true, force: true}));
  const control = runtimeCore(moon).publicationControl;
  const files = openSourceCaptureFiles(state, control);
  const runId = 'd504cd47-c25c-40a4-9c1a-c51dfdad4808';
  const request = `sha256:${'1'.repeat(64)}`;
  const keyId = `sha256:${'2'.repeat(64)}`;
  const semanticCid = `sha256:${'3'.repeat(64)}`;
  const holdingCid = `sha256:${'4'.repeat(64)}`;
  const objectCid = `sha256:${'5'.repeat(64)}`;
  const body = Buffer.from('fixture ciphertext');
  const retained = {holding_cid: holdingCid, semantic_cid: semanticCid,
    object_cid: objectCid, bytes: body.length};
  const current = () => {};
  const initial = await files.read(runId, keyId, request, current);
  assert.deepEqual(initial, {ledger: undefined, retained: []});
  await files.publish(runId, keyId, request, initial.ledger, retained, body, current);
  const reopened = openSourceCaptureFiles(state, control);
  const selected = await reopened.read(runId, keyId, request, current);
  assert.deepEqual(selected, {ledger: {version: 'actql-local-continuation-retention/0.1',
    prepare_attempt_id: `effect-${runId}`, request_cid: request, key_id: keyId,
    holdings: [{name: 'source_capture', holding_cid: holdingCid, semantic_cid: semanticCid,
      key_id: keyId, state: 'held'}]}, retained: [retained]});
  assert.deepEqual(await readFile(join(reopened.privateStore, 'objects', objectCid.slice(7))), body);
  assert.deepEqual((await readdir(reopened.privateStore)).sort(), ['objects', 'physical-holdings', 'staging']);
  assert.deepEqual(await readdir(join(reopened.privateStore, 'staging')), []);
  await assert.rejects(reopened.read(runId, `sha256:${'6'.repeat(64)}`, request, current),
    {code: 'SourceCaptureCustodyUnavailable'});
  const holdingDir = join(reopened.privateStore, 'physical-holdings');
  const misplaced = join(state, 'holding-directory');
  await rename(holdingDir, misplaced);
  await symlink(misplaced, holdingDir);
  await assert.rejects(reopened.read(runId, keyId, request, current),
    {code: 'SourceCaptureCustodyUnavailable'});
  await unlink(holdingDir);
  await rename(misplaced, holdingDir);
  const recordPath = join(holdingDir, `${holdingCid.slice(7)}.json`);
  await rename(recordPath, misplaced);
  await assert.rejects(reopened.read(runId, keyId, request, current),
    {code: 'SourceCaptureCustodyUnavailable'});
  await rename(misplaced, recordPath);
  const retirement = await reopened.readRetirement(runId, keyId, request, current);
  assert.deepEqual(retirement.held, [retained]);
  const checked = [];
  const verify = async (entry, recorded) => { assert.deepEqual(entry, retained); checked.push(recorded); };
  const logical = [{source_holding_cid: holdingCid, source_semantic_cid: semanticCid}];
  const foreignLink = join(state, 'foreign-ciphertext-link');
  await link(join(reopened.privateStore, 'objects', objectCid.slice(7)), foreignLink);
  await assert.rejects(reopened.retire(retirement.ledger, async () => {}, current),
    {code: 'SourceCaptureCustodyUnavailable'});
  assert.deepEqual(await readFile(foreignLink), body);
  await unlink(foreignLink);
  assert.deepEqual(await reopened.retire(retirement.ledger, verify, current), logical);
  assert.deepEqual(await readdir(holdingDir), []);
  assert.deepEqual(await readdir(join(reopened.privateStore, 'objects')), []);
  const afterRestart = openSourceCaptureFiles(state, control);
  const interrupted = await afterRestart.readRetirement(runId, keyId, request, current);
  assert.deepEqual(interrupted.logical, logical);
  assert.deepEqual(interrupted.held, []);
  assert.deepEqual(await afterRestart.retire(interrupted.ledger, verify, current), logical);
  assert.deepEqual(checked, [true, true]);
  await afterRestart.finishRetirement(runId, interrupted.ledger, current);
  assert.deepEqual(await readdir(join(reopened.privateStore, 'physical-holding-deletions')), []);
  assert.equal(await afterRestart.readRetirement(runId, keyId, request, current), undefined);
  await afterRestart.finishRetirement(runId, undefined, current);
});

test('Source capture files preserve retained prefixes across stops and current failures', async t => {
  const control = runtimeCore(moon).publicationControl;
  const runChild = promisify(execFile);
  const child = `
    import fs, {existsSync, readFileSync, writeFileSync} from 'node:fs';
    import {syncBuiltinESMExports} from 'node:module';
    import {dirname} from 'node:path';
    const {modules, state, run, keyId, holding, ledgerPath, holdingPath, objectPath, digestPath, boundary, failure, index} =
      JSON.parse(process.argv[1]);
    if (boundary === 'staged') {
      const link = fs.promises.link;
      fs.promises.link = async (from, to) => {
        if (to === objectPath) process.kill(process.pid, 'SIGKILL');
        return link(from, to);
      };
    } else if (boundary === 'linked') {
      const open = fs.promises.open;
      fs.promises.open = async (path, flags, mode) => {
        const handle = await open(path, flags, mode);
        if (path !== dirname(objectPath)) return handle;
        const close = handle.close.bind(handle);
        handle.close = async () => {
          await close();
          if (existsSync(objectPath)) process.kill(process.pid, 'SIGKILL');
        };
        return handle;
      };
    }
    syncBuiltinESMExports();
    const {openSourceCaptureFiles} = await import(modules.files);
    const {runtimeCore} = await import(modules.runtime);
    const moon = await import(modules.moon);
    const files = openSourceCaptureFiles(state, runtimeCore(moon).publicationControl);
    const before = await files.read(run.runId, keyId, run.request, () => {});
    function current() {
      const reached = boundary === 'ledger' ? existsSync(ledgerPath) &&
        JSON.parse(readFileSync(ledgerPath, 'utf8')).holdings.length === index
        : existsSync(boundary === 'holding' ? holdingPath : boundary === 'digest' ? digestPath : objectPath);
      if (!reached) return;
      if (failure === 'stop') process.kill(process.pid, 'SIGKILL');
      throw new Error('FixtureSourceCurrentLost');
    }
    try {
      await files.publish(run.runId, keyId, run.request, before.ledger, holding, Buffer.from('new'), current, synced => {
        if (synced.length !== index || !existsSync(holdingPath) || existsSync(objectPath)) {
          throw new Error('FixtureSourceWrongWriteOrder');
        }
        writeFileSync(digestPath, 'ready');
      });
    } catch (error) {
      if (error.message !== 'FixtureSourceCurrentLost') throw error;
      process.exit(78);
    }
    throw new Error('FixtureSourceBoundaryNotReached');
  `;
  const modules = {files: new URL('./local-continuation-evidence.mjs', import.meta.url).href,
    runtime: new URL('../host-common/runtime-core.mjs', import.meta.url).href,
    moon: new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href};
  const run = {runId: '7a4cfdde-5e80-40f9-9838-d58251998fe2', request: `sha256:${'1'.repeat(64)}`};
  const sibling = {runId: 'b42600c9-7060-4826-80bd-05d43f00f090', request: `sha256:${'2'.repeat(64)}`};
  const keyId = `sha256:${'3'.repeat(64)}`;
  const holding = {holding_cid: `sha256:${'4'.repeat(64)}`, semantic_cid: `sha256:${'5'.repeat(64)}`,
    object_cid: `sha256:${'6'.repeat(64)}`, bytes: 3};
  const prior = {holding_cid: `sha256:${'7'.repeat(64)}`, semantic_cid: `sha256:${'8'.repeat(64)}`,
    object_cid: `sha256:${'9'.repeat(64)}`, bytes: 3};
  const other = {holding_cid: `sha256:${'a'.repeat(64)}`, semantic_cid: `sha256:${'b'.repeat(64)}`,
    object_cid: `sha256:${'c'.repeat(64)}`, bytes: 3};
  for (const index of [1, 2]) {
    for (const boundary of ['ledger', 'holding', 'digest', 'staged', 'linked', 'ciphertext']) {
      for (const failure of boundary === 'staged' || boundary === 'linked' ? ['stop'] : ['stop', 'current']) {
        await t.test(`${index}: ${boundary}, ${failure}`, async caseTest => {
          const state = await mkdtemp(join(tmpdir(), 'actql-source-capture-interrupted-'));
          caseTest.after(() => rm(state, {recursive: true, force: true}));
          const files = openSourceCaptureFiles(state, control);
          const object = capture => join(files.privateStore, 'objects', capture.object_cid.slice(7));
          const holder = capture => join(files.privateStore, 'physical-holdings', `${capture.holding_cid.slice(7)}.json`);
          const ledgerPath = join(state, 'attempts', `effect-${run.runId}.json`);
          const digestPath = join(state, 'digest-observed');
          const current = () => {};
          await files.publish(sibling.runId, keyId, sibling.request, undefined, other, Buffer.from('sib'), current);
          if (index === 2) await files.publish(run.runId, keyId, run.request, undefined, prior, Buffer.from('old'), current);
          await assert.rejects(runChild(process.execPath, ['--input-type=module', '--eval', child,
            JSON.stringify({modules, state, run, keyId, holding, index, boundary, failure,
              ledgerPath, digestPath, holdingPath: holder(holding), objectPath: object(holding)})]),
          failure === 'stop' ? {signal: 'SIGKILL'} : {code: 78});
          assert.equal(existsSync(holder(holding)), boundary !== 'ledger');
          assert.equal(existsSync(object(holding)), boundary === 'ciphertext' || boundary === 'linked');
          assert.equal(existsSync(digestPath), boundary !== 'ledger' && boundary !== 'holding');
          const staging = join(files.privateStore, 'staging');
          assert.equal((await readdir(staging)).length, boundary === 'staged' || boundary === 'linked' ? 1 : 0);
          if (boundary === 'linked') assert.equal((await lstat(object(holding))).nlink, 2);
          const recovered = openSourceCaptureFiles(state, control);
          const selection = await recovered.readRetirement(run.runId, keyId, run.request, current);
          assert.equal(selection.logical.length, index);
          if (boundary === 'ledger' || boundary === 'holding') {
            await recovered.discardUnchargedHolding(selection.ledger, holding.holding_cid, current);
            const selected = await recovered.read(run.runId, keyId, run.request, current);
            assert.deepEqual(selected.retained, index === 2 ? [prior] : []);
            if (index === 2) assert.deepEqual(await readFile(object(prior)), Buffer.from('old'));
          } else {
            const checked = [];
            const removed = await recovered.retire(selection.ledger, async (candidate, recorded) => {
              assert.equal(recorded, true);
              checked.push(candidate);
            }, current);
            assert.deepEqual(checked, index === 2 ? [prior, holding] : [holding]);
            assert.deepEqual(removed, selection.logical);
            await recovered.finishRetirement(run.runId, selection.ledger, current);
          }
          assert.equal(existsSync(holder(holding)), false);
          assert.equal(existsSync(object(holding)), false);
          assert.deepEqual(await readdir(staging), []);
          assert.equal(existsSync(holder(other)), true);
          assert.deepEqual(await readFile(object(other)), Buffer.from('sib'));
          if (boundary === 'ledger' || boundary === 'holding') {
            const retained = await recovered.read(run.runId, keyId, run.request, current);
            await recovered.publish(run.runId, keyId, run.request, retained.ledger, holding, Buffer.from('new'), current);
            const retry = await recovered.read(run.runId, keyId, run.request, current);
            assert.deepEqual(retry.retained, index === 2 ? [prior, holding] : [holding]);
            if (index === 2) assert.deepEqual(await readFile(object(prior)), Buffer.from('old'));
          }
        });
      }
    }
  }
});

test('a retained Source capture survives restart with exact bytes and terminal custody',
  async t => {
    const state = await mkdtemp(join(tmpdir(), 'actql-source-evidence-'));
    t.after(() => rm(state, {recursive: true, force: true}));
    await createPrivateEvidenceKey(state);
    const key = await loadPrivateEvidenceKey(state);
    const isTerminalRunOutcome = classifier(t, state);
    let status = 'waiting_checkpoint';
    const open = () => openContinuationEvidence({stateDirectory: state,
      ...key, isTerminalRunOutcome, contractControl: runtimeCore(moon).publicationControl,
      preparation: () => ({status: 'run_created', runStatus: status})});
    let evidence = open();
    t.after(() => evidence.close());
    // Authored independently: source text preserves distinct Unicode bytes,
    // a null scalar, and a typed integer representation through the Store.
    const wire = '{"occurrence":0,"rows":[["é",null,"17"],["é",true,"-4"]]}';
    const [captureCid] = await evidence.hold('effect-source-run',
      `sha256:${'2'.repeat(64)}`, [{name: 'source_capture', wire}]);
    await evidence.close();
    evidence = open();
    const opened = await evidence.open('effect-source-run');
    assert.deepEqual(opened.held('source_capture'), [captureCid]);
    assert.deepEqual(opened.held('captured_input'), []);
    assert.equal((await opened.bytes('source_capture', captureCid,
      {maxBytes: 4096})).toString('utf8'), wire);
    for (status of ['waiting_checkpoint', 'resuming', 'needs_reconciliation']) {
      await evidence.settle();
      assert.equal((await opened.bytes('source_capture', captureCid)).toString('utf8'), wire);
    }
    status = 'cancelled';
    await evidence.settle();
    await assert.rejects(opened.bytes('source_capture', captureCid),
      {code: 'ContinuationEvidenceRetired'});
  });

test('a bounded evidence read refuses by recorded size before loading bytes',
  async t => {
    const state = await mkdtemp(join(tmpdir(), 'actql-evidence-bound-'));
    t.after(() => rm(state, {recursive: true, force: true}));
    await createPrivateEvidenceKey(state);
    const key = await loadPrivateEvidenceKey(state);
    const isTerminalRunOutcome = classifier(t, state);
    const evidence = openContinuationEvidence({stateDirectory: state,
      ...key, isTerminalRunOutcome, contractControl: runtimeCore(moon).publicationControl,
      preparation: () => ({status: 'waiting_checkpoint'})});
    t.after(() => evidence.close());
    const small = JSON.stringify({kind: 'review', text: 'x'.repeat(100)});
    const large = JSON.stringify({kind: 'review', text: 'y'.repeat(20_000)});
    const [smallCid, largeCid] = await evidence.hold('attempt-1',
      `sha256:${'1'.repeat(64)}`, [
        {name: 'review_projection', wire: small},
        {name: 'captured_input', wire: large},
      ]);
    const opened = await evidence.open('attempt-1');
    assert.deepEqual(opened.held('review_projection'), [smallCid]);
    assert.deepEqual(opened.held('continuation_record'), []);
    // Within the bound: the exact bytes, verified against their CID.
    assert.equal((await opened.bytes('review_projection', smallCid,
      {maxBytes: 4096})).toString('utf8'), small);
    // The recorded envelope size already exceeds the bound: refused before
    // the object is consumed.
    await assert.rejects(opened.bytes('captured_input', largeCid,
      {maxBytes: 1024}), {code: 'EvidenceReadLimitExceeded'});
    // A plaintext just over the bound whose envelope fits the size
    // allowance is still refused after decryption, never returned.
    await assert.rejects(opened.bytes('review_projection', smallCid,
      {maxBytes: small.length - 1}), {code: 'EvidenceReadLimitExceeded'});
    for (const maxBytes of [0, -1, 1.5]) {
      await assert.rejects(opened.bytes('review_projection', smallCid,
        {maxBytes}), {code: 'InvalidEvidenceReadLimit'});
    }
    // Only an exact held reference is readable.
    await assert.rejects(opened.bytes('review_projection', largeCid,
      {maxBytes: 1_000_000}), {code: 'ContinuationEvidenceNotHeld'});
  });

// These expectations are authored independently of the Core implementation.
for (const [status, terminal] of [
  ['preparing', false], ['running', false], ['waiting_checkpoint', false],
  ['resuming', false], ['needs_reconciliation', false], ['succeeded', true],
  ['failed', true], ['cancelled', true], ['unknown', false], ['', false],
  ['Succeeded', false], ['succeeded ', false], [undefined, false], [null, false],
  [{status: 'succeeded'}, false],
]) {
  test(`retention consumes the shared outcome classifier for ${JSON.stringify(status)}`,
    async t => {
      const state = await mkdtemp(join(tmpdir(), 'actql-terminal-evidence-'));
      t.after(() => rm(state, {recursive: true, force: true}));
      await createPrivateEvidenceKey(state);
      const key = await loadPrivateEvidenceKey(state);
      const calls = [];
      const isTerminalRunOutcome = classifier(t, state, calls);
      const evidence = openContinuationEvidence({stateDirectory: state, ...key,
        contractControl: runtimeCore(moon).publicationControl,
        isTerminalRunOutcome,
        preparation: () => ({status: 'run_created', runStatus: status})});
      t.after(() => evidence.close());
      const [capture, request] = await evidence.hold('attempt',
        `sha256:${'2'.repeat(64)}`, [
          {name: 'source_capture', wire: '{"rows":[1]}'},
          {name: 'invocation_request', wire: '{"request":"identity"}'},
        ]);
      const result = await evidence.settle();
      assert.equal(result.retired.length, terminal ? 1 : 0);
      assert.deepEqual(result.pending, []);
      assert.deepEqual(calls, typeof status === 'string' ? [status] : []);
      const opened = await evidence.open('attempt');
      if (terminal) await assert.rejects(opened.bytes('source_capture', capture),
        {code: 'ContinuationEvidenceRetired'});
      else assert.equal((await opened.bytes('source_capture', capture)).toString(),
        '{"rows":[1]}');
      assert.equal((await opened.bytes('invocation_request', request)).toString(),
        '{"request":"identity"}', 'terminality does not retire request identity');
    });
}

test('terminal outcome leaves failed physical retirement pending until cleanup succeeds',
  async t => {
    const state = await mkdtemp(join(tmpdir(), 'actql-terminal-cleanup-'));
    t.after(() => rm(state, {recursive: true, force: true}));
    await createPrivateEvidenceKey(state);
    const key = await loadPrivateEvidenceKey(state);
    const isTerminalRunOutcome = classifier(t, state);
    const evidence = openContinuationEvidence({stateDirectory: state, ...key,
      contractControl: runtimeCore(moon).publicationControl, isTerminalRunOutcome,
      preparation: () => ({status: 'run_created', runStatus: 'succeeded'})});
    t.after(() => evidence.close());
    await evidence.hold('attempt', `sha256:${'2'.repeat(64)}`,
      [{name: 'source_capture', wire: '{"rows":[1]}'}]);
    const holdings = join(state, 'private-store', 'physical-holdings');
    await chmod(holdings, 0o500);
    t.after(() => chmod(holdings, 0o700).catch(() => {}));
    const pending = await evidence.settle();
    assert.equal(pending.retired.length, 0);
    assert.equal(pending.pending.length, 1);
    assert.equal(pending.pending[0].code, 'EACCES');
    const ledger = () => readFile(join(state, 'attempts', 'attempt.json'), 'utf8')
      .then(JSON.parse);
    assert.equal((await ledger()).holdings[0].state, 'retiring');
    assert.equal((await readdir(holdings)).length, 1);
    await chmod(holdings, 0o700);
    const settled = await evidence.settle();
    assert.equal(settled.retired.length, 1);
    assert.deepEqual(settled.pending, []);
    assert.equal((await ledger()).holdings[0].state, 'retired');
    assert.deepEqual(await readdir(holdings), []);
  });

for (const [current, abandoned, retired] of [
  [undefined, false, false], [undefined, true, true],
  [{status: 'ended'}, false, true],
  [{status: 'waiting_checkpoint'}, false, false],
  [{status: 'resuming'}, false, false],
  [{status: 'unknown'}, false, false],
]) {
  test(`non-Run retention keeps its own obligation for ${current?.status}, abandoned=${abandoned}`,
    async t => {
      const state = await mkdtemp(join(tmpdir(), 'actql-retention-branch-'));
      t.after(() => rm(state, {recursive: true, force: true}));
      await createPrivateEvidenceKey(state);
      const key = await loadPrivateEvidenceKey(state);
      const calls = [];
      const evidence = openContinuationEvidence({stateDirectory: state, ...key,
        contractControl: runtimeCore(moon).publicationControl,
        isTerminalRunOutcome: classifier(t, state, calls),
        preparation: () => current});
      t.after(() => evidence.close());
      await evidence.hold('attempt', `sha256:${'2'.repeat(64)}`,
        [{name: 'source_capture', wire: '{"rows":[1]}'}]);
      if (abandoned) await evidence.abandon('attempt');
      const result = await evidence.settle();
      assert.equal(result.retired.length, retired ? 1 : 0);
      assert.deepEqual(result.pending, []);
      assert.deepEqual(calls, [], 'non-Run branches do not consult outcome classification');
    });
}

test('evidence requires the owned outcome classifier port', () => {
  for (const isTerminalRunOutcome of [undefined, null, true, 'succeeded']) {
    assert.throws(() => openContinuationEvidence({stateDirectory: '/unused',
      key: Buffer.alloc(32), keyId: 'key', preparation: () => undefined,
      contractControl: runtimeCore(moon).publicationControl,
      isTerminalRunOutcome}), {code: 'InvalidContinuationEvidencePort'});
  }
});
