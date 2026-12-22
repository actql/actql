import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {existsSync, writeFileSync} from 'node:fs';
import {access, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {ClientError, connect} from '@actql/node';
import {getSubmissionInput} from '@actql/sdk';
import type {Client, RunReference} from '@actql/node';
import {observeCommittedUnstartedRun, withPackedAdoptedQueryHost} from './packed-adopted-source-free.mjs';

type SubmissionRef = ReturnType<Client['newSubmission']>;
type Profile = 'values' | 'acquired';
const script = fileURLToPath(import.meta.url);
const documents = {
  values: {file: 'values.json', realization: 'source-free-values', result: 'answer'},
  acquired: {file: 'source-program.json', realization: 'duckdb-acquired', result: 'b'},
} as const;
const program = async (profile: Profile) => ({
  ...documents[profile], document: await readFile(documents[profile].file, 'utf8'),
  options: profile === 'acquired' ? {parameters: {minimum: 1}} : {},
});
type Program = Awaited<ReturnType<typeof program>>;
const reserved = 'reserved-submission.json';
const release = 'release-reserved-submission';
const signal = () => AbortSignal.timeout(30_000);
const submit = (client: Client, selected: Program, submissionRef: SubmissionRef) =>
  client.startSource(selected.document, {format: 'json', ...selected.options, submissionRef, signal: signal()});

async function produce(directory: string, profile: Profile) {
  const selected = await program(profile);
  const suspension = new Int32Array(new SharedArrayBuffer(4));
  const events: string[] = [];
  await withPackedAdoptedQueryHost('remote', directory, selected.realization, name => events.push(name), async options => {
    const client = await connect(options);
    try {
      const submissionRef = client.newSubmission({nonce: 'distribution-reserved-' + profile});
      let held = false;
      const restore = observeCommittedUnstartedRun(directory, true, () => {
        if (held) return;
        held = true;
        assert(!events.includes('physical_start_reserved'));
        writeFileSync(join(directory, reserved), JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
        // The second process observes the committed Run before releasing this
        // producer. The deadline bounds failure and does not choose the cut.
        const deadline = Date.now() + 30_000;
        while (!existsSync(join(directory, release))) {
          assert(Date.now() < deadline, 'the observer did not release the original producer');
          Atomics.wait(suspension, 0, 0, 10);
        }
      });
      try {
        const execution = await submit(client, selected, submissionRef).catch(async error => {
          // Cancellation can finish the acquired Run before the producer's
          // submit response arrives. Resolve that original acceptance.
          if (profile !== 'acquired' || !(error instanceof ClientError) ||
              error.code !== 'SubmissionUnknown') throw error;
          assert.deepEqual(getSubmissionInput(error)?.submissionRef, submissionRef);
          const original = await client.lookupSubmission(submissionRef, {signal: signal()});
          assert.equal(original.kind, 'ready');
          const attached = await client.attach(original.admission.ref);
          assert.equal((await attached.status()).status, 'cancelled');
          return attached;
        });
        assert(held);
        const terminal = await execution.wait({signal: signal()});
        assert.equal(terminal.control?.physical_stop, 'confirmed');
        await writeFile(join(directory, 'producer-result.json'),
          JSON.stringify({pid: process.pid, ref: execution.ref, status: terminal.status,
            starts: events.filter(event => event === 'physical_start_reserved').length}), {flag: 'wx'});
      } finally {restore();}
    } finally {await client.close();}
  });
}

async function observePending(directory: string, profile: Profile, cancel: boolean) {
  const selected = await program(profile);
  const original = promisify(execFile)(process.execPath, [script, 'produce', directory, profile],
    {timeout: 60_000, killSignal: 'SIGKILL'});
  const earlyCompletion = original.then(() => assert.fail('the original finished before the observer released it'));
  const ready = async () => {
    const deadline = signal();
    while (!await access(join(directory, reserved)).then(() => true, () => false)) {
      await delay(10, undefined, {signal: deadline});
    }
  };
  let ref: RunReference | undefined;
  try {
    await Promise.race([ready(), earlyCompletion]);
    const submissionRef: SubmissionRef = JSON.parse(await readFile(join(directory, reserved), 'utf8'));
    await withPackedAdoptedQueryHost('remote', directory, selected.realization, () => {}, async options => {
      const client = await connect(options);
      try {
        const lookup = await client.lookupSubmission(submissionRef, {signal: signal()});
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.submissionRef, submissionRef);
        ref = lookup.admission.ref;
        const run = await client.attach(ref);
        const pending = await run.status({signal: signal()});
        assert.equal(pending.status, 'running');
        assert.equal(pending.result_available, false);
        assert.deepEqual(pending.result_availability, {});
        await assert.rejects(run.result(selected.result).all({signal: signal()}), {code: 'ResultUnavailable', rowsYielded: 0});
        if (cancel) {
          assert.equal((await run.cancel()).kind, 'accepted');
          assert.equal((await run.status()).control?.cancellation_requested, true);
          const repeated = await run.cancel();
          assert.equal(repeated.kind, 'already_satisfied');
          assert.equal(repeated.cancellation.kind, 'already_requested');
          assert.deepEqual(repeated.cancellation.ref, run.ref);
        } else {
          const abort = new AbortController();
          const interrupted = assert.rejects(run.wait({since: pending.revision, signal: abort.signal}),
            {code: 'WaitAborted'});
          await new Promise<void>(resolve => setImmediate(resolve));
          abort.abort();
          await interrupted;
          const unchanged = await run.status();
          assert.equal(unchanged.status, pending.status);
          assert.equal(unchanged.revision, pending.revision);
          assert.deepEqual(unchanged.control, pending.control);
        }
      } finally {await client.close();}
    });
  } finally {
    await writeFile(join(directory, release), '', {flag: 'wx'});
    await Promise.allSettled([original, earlyCompletion]);
  }
  await original;
  const producer: {pid: number; ref: RunReference; status: string; starts: number} =
    JSON.parse(await readFile(join(directory, 'producer-result.json'), 'utf8'));
  assert.notEqual(producer.pid, process.pid);
  assert.deepEqual(producer.ref, ref);
  assert.equal(producer.status, cancel ? 'cancelled' : 'succeeded');
  assert.equal(producer.starts, cancel ? 0 : 1);

  let starts = 0;
  await withPackedAdoptedQueryHost('remote', directory, selected.realization, name => {
    if (name === 'physical_start_reserved') starts++;
  }, async options => {
    const client = await connect(options);
    try {
      const submissionRef: SubmissionRef = JSON.parse(await readFile(join(directory, reserved), 'utf8'));
      const recovered = await client.lookupSubmission(submissionRef);
      assert.equal(recovered.kind, 'ready');
      assert.deepEqual(recovered.admission.ref, ref);
      const attached = await client.attach(recovered.admission.ref);
      const replayed = await submit(client, selected, submissionRef);
      assert.deepEqual(replayed.ref, attached.ref);
      const terminal = await replayed.wait({signal: signal()});
      assert.equal(terminal.status, producer.status);
      assert.equal(terminal.control?.physical_stop, 'confirmed');
      if (cancel) {
        const again = await replayed.cancel();
        assert.equal(again.kind, 'already_satisfied');
        assert.equal(again.cancellation.kind, 'already_requested');
        assert.deepEqual(again.cancellation.ref, attached.ref);
        await assert.rejects(replayed.result(selected.result).all(), {code: 'ResultUnavailable', rowsYielded: 0});
      } else {
        assert.deepEqual(await replayed.result(selected.result).all(), [{id: 1}, {id: 2}]);
      }
      assert.equal(starts, 0);
    } finally {await client.close();}
  });
}

const [phase, directory, last] = process.argv.slice(2);
assert(phase && directory && last);
if (phase === 'produce') {
  assert(last === 'values' || last === 'acquired');
  await produce(directory, last);
} else {
  await observePending(phase, 'values', false);
  await observePending(directory, 'values', true);
  await observePending(last, 'acquired', true);
}
