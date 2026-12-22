// Exercise cancellation while the original producer is alive between its
// dispatch reservation and physical start. The barrier observes the real
// SQLite commit and never supplies a Run, a cancellation, or a receipt.
import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {existsSync, writeFileSync} from 'node:fs';
import {access, readFile, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {connect} from '@actql/node';
import type {Client, RunReference} from '@actql/node';
import {observeCommittedUnstartedRun, withPackedAdoptedSourceFree} from './packed-adopted-source-free.mjs';

type Mode = 'local' | 'remote';
type SubmissionRef = ReturnType<Client['newSubmission']>;
const source = await readFile('fixtures/graph-parallel.program.json', 'utf8');
const script = fileURLToPath(import.meta.url);
const marker = (directory: string, name: string) => join(directory, name);
const options = (submissionRef: SubmissionRef) => ({format: 'json' as const, submissionRef});

function reservations(directory: string) {
  const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const row = database.prepare(`SELECT COUNT(*) AS runs,
       COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.dispatch_reserved')), 0) AS dispatch,
       COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.physical_start_claimed')), 0) AS starts
       FROM actql_records WHERE namespace = 'client_runs'`).get();
    assert(row);
    return {...row};
  } finally { database.close(); }
}

async function submit(mode: Mode, directory: string) {
  const events: string[] = [];
  const release = marker(directory, 'release-cancelled-submission');
  const wait = new Int32Array(new SharedArrayBuffer(4));
  await withPackedAdoptedSourceFree(mode, directory, name => events.push(name), async connection => {
    const client = await connect(connection);
    try {
      const submissionRef = client.newSubmission({nonce: `sga-cancel-${mode}-${randomUUID()}`});
      assert.deepEqual(reservations(directory), {runs: 0, dispatch: 0, starts: 0});
      let reached = false;
      const restore = observeCommittedUnstartedRun(directory, true, () => {
        if (reached) return;
        reached = true;
        assert.deepEqual(reservations(directory), {runs: 1, dispatch: 1, starts: 0});
        writeFileSync(marker(directory, 'reserved-submission.json'), JSON.stringify(submissionRef), {flag: 'wx'});
        const deadline = Date.now() + 30_000;
        while (!existsSync(release)) {
          assert(Date.now() < deadline, 'the cancellation did not reach the reserved Run');
          Atomics.wait(wait, 0, 0, 10);
        }
      });
      try {
        const execution = await client.startSource(source, options(submissionRef));
        assert(reached);
        const terminal = await execution.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(terminal.status, 'cancelled');
        assert.equal(terminal.control!.physical_stop, 'confirmed');
        assert.equal(terminal.result_available, false);
        await writeFile(marker(directory, 'producer-result.json'), JSON.stringify({ref: execution.ref, events}), {flag: 'wx'});
      } finally { restore(); }
    } finally { await client.close(); }
  });
}

async function cancel(mode: Mode) {
  const directory = resolve(`sga-cancel-${mode}-state`);
  const adopt = process.env.ACTQL_TEST_INPUT_STAGE_ADOPTER;
  assert(adopt, 'Packed Graph cancellation needs its same-version Native adopter');
  execFileSync(process.execPath, [adopt, directory, '--source-only', '["answer"]', '--allow-run-cancellation'], {timeout: 30_000});
  const reserved = marker(directory, 'reserved-submission.json');
  const release = marker(directory, 'release-cancelled-submission');
  const original = promisify(execFile)(process.execPath, [script, mode, directory],
    {timeout: 60_000, killSignal: 'SIGKILL'});
  const finish = original.then(() => {throw new Error('Original submission finished before cancellation');});
  const available = async () => {
    const deadline = AbortSignal.timeout(30_000);
    while (!await access(reserved).then(() => true, () => false)) await delay(10, undefined, {signal: deadline});
  };
  let cancelledRef: RunReference | undefined;
  try {
    await Promise.race([available(), finish]);
    const submissionRef: SubmissionRef = JSON.parse(await readFile(reserved, 'utf8'));
    await withPackedAdoptedSourceFree(mode, directory, () => {}, async connection => {
      const client = await connect(connection);
      try {
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.submissionRef, submissionRef);
        const execution = await client.attach(lookup.admission.ref);
        const running = await execution.status();
        assert.equal(running.status, 'running');
        if (connection.mode === 'remote') {
          const foreign = {...execution.ref, authorityScopeCid: `sha256:${'0'.repeat(64)}`};
          const refused = await fetch(new URL('actql/client/0.1/cancel', connection.endpoint), {
            method: 'POST', headers: {'content-type': 'application/json', authorization: `Bearer ${connection.token}`},
            body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', runners: [], consentRefs: []},
              ref: foreign, cancelId: 'foreign-run-cancellation', expectedRevision: running.control!.revision,
              attemptRef: {operation: 'cancel', attemptId: 'foreign-invocation'}}),
          });
          assert.equal(refused.status, 403);
          assert.deepEqual(await refused.json(), {code: 'ClientConnectionDenied'});
          assert.deepEqual((await execution.status()).control, running.control);
        }
        assert.equal((await execution.cancel()).kind, 'accepted');
        assert.equal((await execution.status()).control!.cancellation_requested, true);
        cancelledRef = execution.ref;
      } finally { await client.close(); }
    });
  } finally {
    await writeFile(release, '', {flag: 'wx'});
    await Promise.allSettled([original, finish]);
  }
  await original;
  const producer: {ref: RunReference; events: string[]} = JSON.parse(
    await readFile(marker(directory, 'producer-result.json'), 'utf8'));
  assert.deepEqual(producer.ref, cancelledRef);
  assert.deepEqual(reservations(directory), {runs: 1, dispatch: 1, starts: 0});
  assert.equal(producer.events.filter(name => name === 'physical_start_reserved').length, 0);
  assert.equal(producer.events.filter(name => name === 'computed').length, 0);

  const submissionRef: SubmissionRef = JSON.parse(await readFile(reserved, 'utf8'));
  await withPackedAdoptedSourceFree(mode, directory, name => producer.events.push(name), async connection => {
    const client = await connect(connection);
    try {
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, producer.ref);
      const restored = await client.attach(producer.ref);
      const state = await restored.status();
      assert.equal(state.status, 'cancelled');
      assert.equal(state.control!.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      await assert.rejects(restored.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual((await client.startSource(source, options(submissionRef))).ref, producer.ref);
      assert.deepEqual((await client.attach(producer.ref)).ref, producer.ref);
    } finally { await client.close(); }
  });
  assert.deepEqual(reservations(directory), {runs: 1, dispatch: 1, starts: 0});
  assert.equal(producer.events.filter(name => name === 'physical_start_reserved' || name === 'computed').length, 0);
  console.log(`packed ${mode} Graph Run cancellation before physical start passed`);
}

const [mode, directory] = process.argv.slice(2);
if (mode === 'local' || mode === 'remote') {
  assert(directory);
  await submit(mode, directory);
} else {
  for (const transport of ['local', 'remote'] as const) await cancel(transport);
}
