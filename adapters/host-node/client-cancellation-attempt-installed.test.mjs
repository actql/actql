import assert from 'node:assert/strict';
import test from 'node:test';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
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
    await writeFile(join(directory, `${phase}.log`), `${error.stdout ?? ''}\n${error.stderr ?? ''}`);
    throw error;
  }
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: combined Journal concurrent Submit/Cancel and observations retain typed facts across Host processes`,
    async ({signal}) => {
      const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-installed-cancel-attempt-',
        label: `${entrance} combined typed cancellation and original lookup`});
      const directory = scratch.path;
      await runChild('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
        '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
        '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: directory, signal});
      const initialOutput = join(directory, 'initial.json');
      await invoke(directory, {directory, entrance, phase: 'typed-initial',
        boundary: 'physical-start', output: initialOutput}, 'initial', signal);
      // The first Host process has exited and its output is complete. The next child
      // only looks up the original submission and cancellation and attaches.
      const initial = JSON.parse(await readFile(initialOutput, 'utf8'));
      assert.equal(initial.conflict.kind, 'conflict');
      assert.equal(initial.accepted.kind, 'accepted');
      assert.equal(initial.already.kind, 'already_satisfied');
      assert.equal(initial.cancelRef.cancelId, 'cancel-é');
      const additionalCancelRef = initial.already.cancellation.cancelRef;
      assert.equal(additionalCancelRef.cancelId, 'cancel-e\u0301');
      assert.deepEqual(initial.replayedRef, initial.ref);
      assert.deepEqual(initial.replayAttempt.attemptRef,
        {operation: 'submit', attemptId: 'concurrent-submission-invocation'});
      assert.equal(initial.replayAttempt.kind, 'already_satisfied');
      assert.deepEqual(initial.observations.ref, initial.ref);
      assert.equal(initial.observations.consistency, 'non_atomic');
      assert.equal(initial.observations.revision, undefined);
      assert.equal(initial.stopped.status, 'cancelled');
      assert.equal(initial.stopped.control.physical_stop, 'confirmed');
      assert.deepEqual(initial.snapshot.issued, {revision: 2, body: '2'});
      assert.equal(initial.snapshot.originals.length, 2);
      assert.equal(initial.snapshot.operations.length, 2);
      assert.equal(initial.computes, 0);
      const restoredOutput = join(directory, 'restored.json');
      await invoke(directory, {directory, entrance, phase: 'restored', output: restoredOutput,
        cancelRef: initial.cancelRef, submissionRef: initial.submissionRef, additionalCancelRef}, 'restored', signal);
      const restored = JSON.parse(await readFile(restoredOutput, 'utf8'));
      assert.deepEqual(restored.ref, initial.ref);
      assert.deepEqual(restored.request.submissionRef, initial.submissionRef);
      assert.deepEqual(restored.lookup, {kind: 'found', cancellation: initial.accepted.cancellation});
      assert.deepEqual(restored.repeated, initial.originalLookup);
      assert.deepEqual(restored.additional, {kind: 'found', cancellation: initial.already.cancellation});
      assert.deepEqual(restored.snapshot, initial.snapshot);
      assert.equal(restored.computes, 0);
      assert.equal(restored.status.status, 'cancelled');
      console.log('INSTALLED_CANCELLATION_ATTEMPT_EVIDENCE', JSON.stringify({directory, entrance, journal: 'combined',
        ref: initial.ref, cancelRef: initial.cancelRef, acceptedAttempt: initial.accepted.attemptRef,
        issued: 2, initialComputes: 0, restoredComputes: 0}));
      scratch.passed();
    });
}

for (const cancelByRequest of [false, true]) {
  test(`installed Local ${cancelByRequest ? 'request' : 'named Run'} cancellation does not accept a skipped Run update`,
    async ({signal}) => {
      const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-installed-cancel-no-update-',
        label: 'installed Local cancellation with a skipped run update'});
      const directory = scratch.path;
      const output = join(directory, 'observed.json');
      await invoke(directory, {directory, entrance: 'local', phase: 'skipped-run-update',
        boundary: 'physical-start', cancelByRequest, output}, 'fault-and-retry', signal);
      const observed = JSON.parse(await readFile(output, 'utf8'));
      assert.equal(observed.accepted.kind, 'accepted');
      assert.equal(observed.stopped.status, 'cancelled');
      const restoredOutput = join(directory, 'restored.json');
      await invoke(directory, {directory, entrance: 'local',
        phase: cancelByRequest ? 'skipped-request-restored' : 'restored', output: restoredOutput,
        submissionRef: observed.submissionRef, cancelRef: observed.cancelRef}, 'restored', signal);
      const restored = JSON.parse(await readFile(restoredOutput, 'utf8'));
      if (!cancelByRequest) {
        assert.deepEqual(restored.lookup, {kind: 'found', cancellation: observed.accepted.cancellation});
      }
      assert.deepEqual(restored.ref, observed.ref);
      assert.equal(restored.computes, 0);
      scratch.passed();
    });
}

test('Local owner can cancel before Run admission and stop a running Run without run:cancel', async ({signal}) => {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-installed-owner-cancel-',
    label: 'Local owner-only cancellation'});
  const child = fileURLToPath(new URL('./fixtures/installed-owner-cancellation.mjs', import.meta.url));
  const {stdout} = await runChild(process.execPath, [child, scratch.path], {signal, encoding: 'utf8'});
  assert.match(stdout, /Foreign principal and Scope started zero transactions\./u);
  scratch.passed();
});
