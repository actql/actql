import assert from 'node:assert/strict';
import test from 'node:test';
import {execFile} from 'node:child_process';
import {access, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

const fixture = fileURLToPath(new URL('./client-cancellation-public.fixture.mjs', import.meta.url));
const runChild = promisify(execFile);

async function invoke(directory, facts, phase, signal) {
  try {
    const {stdout} = await runChild(process.execPath, [fixture, JSON.stringify(facts)],
      {signal, encoding: 'utf8'});
    await writeFile(join(directory, `${phase}.log`), stdout);
  } catch (error) {
    const log = `${error.stdout ?? ''}\n${error.stderr ?? ''}`;
    await writeFile(join(directory, `${phase}.log`), log);
    throw new Error(`InstalledCancellationFailed: ${log}`, {cause: error});
  }
}

for (const entrance of ['local', 'https']) {
  for (const [journal, loss] of [
    ['legacy', 'before-commit'], ['legacy', 'after-commit'],
    ['combined', 'before-commit'], ['combined', 'after-commit'],
  ]) {
    test(`${entrance}: ${journal === 'combined' ? 'combined Journal ' : ''}original cancellation lookup after ${loss} loss preserves publication before physical stop and process restart`,
      async ({signal}) => {
        const scratch = await createOwnedScratch({parent: tmpdir(),
          prefix: 'actql-installed-cancel-', label: `${entrance} original cancellation ${loss}`});
        const directory = scratch.path;
        await runChild('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
          '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
          '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: directory, signal});
        const initialOutput = join(directory, 'initial.json');
        await invoke(directory, {directory, entrance, journal, loss, output: initialOutput, phase: 'initial'}, 'initial', signal);
        const initial = JSON.parse(await readFile(initialOutput, 'utf8'));
        assert.deepEqual(JSON.parse(await readFile(join(directory, 'submission-ref.json'), 'utf8')),
          initial.submissionRef);
        assert.deepEqual(JSON.parse(await readFile(join(directory, 'cancel-ref.json'), 'utf8')),
          initial.cancelRef);
        assert.equal(initial.status.status, 'succeeded');
        assert.equal(initial.publishedBeforeStop.result_available, true);
        assert.equal(initial.publishedBeforeStop.control.physical_stop, 'unknown');
        assert.equal(initial.afterCancellationBeforeStop.status, 'succeeded');
        assert.equal(initial.afterCancellationBeforeStop.control.cancellation_requested, false);
        assert.equal(initial.afterCancellationBeforeStop.control.physical_stop, 'unknown');
        assert.equal(initial.stopped.status, 'succeeded');
        assert.equal(initial.stopped.control.physical_stop, 'confirmed');
        assert.deepEqual(initial.rows, [{id: 1}, {id: 2}]);
        assert.equal(initial.computes, 1);
        if (journal === 'combined') {
          const committed = loss === 'after-commit' ? 1 : 0;
          assert.deepEqual(initial.snapshot.issued, {revision: committed, body: String(committed)});
          assert.equal(initial.snapshot.operations.length, committed);
          assert.equal(initial.snapshot.originals.length, committed);
          if (committed) {
            const [operation] = initial.snapshot.operations;
            assert.equal(initial.snapshot.originals[0].key, operation.key);
            const record = JSON.parse(operation.body);
            assert.equal(record.cancel_id, initial.cancelRef.cancelId);
            assert.equal(record.action, 'already_terminal');
          }
          await assert.rejects(access(join(directory, 'host/requests/client-requests.sqlite3')), {code: 'ENOENT'});
        } else {
          assert.equal(initial.snapshot.requests[0].physical_close_confirmed, 1);
          assert.equal(initial.snapshot.requests[0].observed_terminal_outcome, null,
            'the physical-stop receipt must not seal a cancelled outcome over publication');
          assert.equal(initial.snapshot.issued, 1);
          assert.equal(initial.snapshot.operations.length, 1);
          assert.equal(initial.snapshot.requests[0].cancellation_requested, 0);
        }
        const unresolved = {
          observation: 'outcome_unknown',
          summary: 'The Run cancellation outcome is unknown. The request may have been recorded.',
          next: {operation: 'lookupCancellation', cancelRef: initial.cancelRef},
        };
        assert.deepEqual(initial.explanation, unresolved);
        const restoredOutput = join(directory, 'restored.json');
        // The initial Host and its execution process have exited. The next
        // child only attaches and looks up the original operation; no cancel.
        await invoke(directory, {directory, entrance, journal, output: restoredOutput,
          phase: 'restored', cancelRef: initial.cancelRef, submissionRef: initial.submissionRef}, 'restored', signal);
        const restored = JSON.parse(await readFile(restoredOutput, 'utf8'));
        assert.deepEqual(restored.ref, initial.ref);
        assert.deepEqual(restored.request.admission.ref, initial.ref);
        assert.deepEqual(restored.request.submissionRef, initial.submissionRef);
        assert.equal(restored.status.status, 'succeeded');
        assert.equal(restored.computes, 0);
        assert.deepEqual(restored.snapshot, initial.snapshot);
        assert.deepEqual(restored.lookup, loss === 'after-commit'
          ? {kind: 'found', cancellation: {ref: initial.ref, cancelRef: initial.cancelRef,
            kind: 'already_terminal', revision: initial.cancelRef.expectedRevision}}
          : {kind: 'unknown', cancelRef: initial.cancelRef});
        assert.deepEqual(restored.repeated, restored.lookup);
        assert.deepEqual(restored.lookup, initial.originalLookup,
          'physical stop and restart preserve the original operation outcome');
        const expectedExplanation = loss === 'after-commit' ? {
          observation: 'already_terminal', revision: initial.cancelRef.expectedRevision,
          summary: 'The Host reports the Run is already terminal for cancellation. Refresh Run state for Effect and release details.',
          next: {operation: 'status', ref: initial.ref},
        } : unresolved;
        assert.deepEqual(restored.explanation, expectedExplanation, '[check-mutation:cancel-lookup-public]');
        assert.deepEqual(restored.repeatedExplanation, expectedExplanation);
        assert.equal(restored.copiedExplanationAbsent, true);
        for (const format of ['text', 'html', 'json']) {
          assert.ok(restored.formats[format]);
          assert.doesNotMatch(restored.formats[format], /fixture-token|CANCELLATION_FINAL_COMMIT_REPLY_LOST|edited-after-lookup/);
          if (format === 'json') assert.deepEqual(JSON.parse(restored.formats.json).explanation, expectedExplanation);
        }
        console.log('INSTALLED_CANCELLATION_EVIDENCE', JSON.stringify({directory,
          entrance, journal, loss, ref: initial.ref, cancelRef: initial.cancelRef,
          lookup: restored.lookup.kind, initialComputes: 1, restoredComputes: 0}));
        scratch.passed();
      });
  }
}
