import assert from 'node:assert/strict';
import {isDeepStrictEqual} from 'node:util';
import {generateKeyPairSync} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

async function namedHost(t: Pick<import('node:test').TestContext, 'diagnostic'>) {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-named-host-',
    label: 'public named submission custody'});
  t.diagnostic(`Original named Host state and evidence: ${scratch.path}`);
  const keys = generateKeyPairSync('ed25519');
  await writeFile(join(scratch.path, 'keys.json'), JSON.stringify({
    publicKey: keys.publicKey.export({type: 'spki', format: 'pem'}),
    privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})}), {mode: 0o600, flag: 'wx'});
  const fixture = fileURLToPath(new URL('./fixtures/named-submission-host.fixture.mjs', import.meta.url));
  return {
    async run(phase: 'first' | 'second', options: {
      loseReply?: boolean; refuseIndexWrite?: boolean; contend?: boolean;
      loseCommit?: 'before' | 'after'; observeOriginal?: boolean; validateNames?: boolean;
    } = {}) {
      const child = spawnSync(process.execPath, [fixture], {
        input: JSON.stringify({root: scratch.path, phase, ...options}),
        encoding: 'utf8', timeout: 30000, killSignal: 'SIGTERM', maxBuffer: 4 * 1024 * 1024,
      });
      assert.equal(child.error, undefined);
      assert.equal(child.status, 0, child.stderr);
      assert.equal(child.signal, null);
      return JSON.parse(await readFile(join(scratch.path, phase + '.json'), 'utf8'));
    },
    checkDurableState(expected: number, runCount = expected, names = expected) {
      const db = new DatabaseSync(join(scratch.path, 'host/state/client.sqlite3'), {readOnly: true});
      try {
        const count = db.prepare('SELECT COUNT(*) AS n FROM actql_records WHERE namespace = ?');
        const controls = db.prepare('SELECT CAST(body AS TEXT) AS value FROM actql_records WHERE namespace = ? AND record_key = ?');
        const intents = db.prepare(`SELECT CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'client_submitted_intents'`).all();
        let retainedBytes = 0;
        for (const original of intents) {
          const {intent} = JSON.parse(String(original.body));
          assert.equal(typeof intent, 'string');
          assert.match(intent, /猫/u);
          assert(Buffer.byteLength(intent, 'utf8') > intent.length);
          retainedBytes += Buffer.byteLength(intent, 'utf8');
        }
        const usage = db.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'client_submitted_intent_usage' AND record_key = 'retained'`).get();
        assert.equal(usage?.revision, expected);
        assert.equal(usage?.body, `${expected}:${retainedBytes}`);
        for (const [namespace, key] of [['client_submission_name_custody', 'issued'],
          ['client_submission_name_custody', 'retained'], ['client_submitted_intent_custody', 'issued']]) {
          assert.equal(controls.get(namespace!, key!)?.value, String(namespace === 'client_submission_name_custody' ? names : expected), `${namespace}/${key}`);
        }
        for (const namespace of ['client_runs', 'client_submitted_intents', 'client_submission_names']) {
          assert.equal(count.get(namespace)!.n, namespace === 'client_runs' ? runCount : namespace === 'client_submission_names' ? names : expected, namespace);
        }
      } finally {db.close();}
    },
    passed: () => scratch.passed(),
  };
}

for (const loseReply of [false, true]) {
  test(`actual Host named submission survives a new process${loseReply ? ' after lost reply' : ''} without recomputing`, async t => {
    const host = await namedHost(t);
    const first = await host.run('first', {loseReply});
    const second = await host.run('second');
    assert.notEqual(first.pid, second.pid);
    assert.notDeepEqual(first.request.submissionRef.epoch, second.request.submissionRef.epoch);
    assert.deepEqual(second.outcome.submissionRef, first.outcome.submissionRef);
    assert.deepEqual(second.outcome.admission.ref, first.outcome.admission.ref);
    assert.deepEqual(second.rows, first.rows);
    assert.deepEqual(second.plan, first.plan);
    assert.equal(first.computes, 1);
    assert.equal(second.computes, 0);
    assert.equal(first.unknown, loseReply);
    assert.equal(second.unknown, false);
    host.checkDurableState(1);
    host.passed();
  });
}

test('a refused named binding write leaves neither the original submission nor a name to reuse', async t => {
  const host = await namedHost(t);
  const refused = await host.run('first', {refuseIndexWrite: true});
  assert.equal(refused.refusals, 1);
  assert.equal(refused.computes, 0);
  assert.equal(refused.status, 500);
  host.checkDurableState(0);
  const retry = await host.run('second');
  assert.equal(retry.computes, 1);
  assert.equal(retry.outcome.kind, 'ready');
  host.checkDurableState(1);
  host.passed();
});

test('concurrent named submissions retain one original across independent connections', async t => {
  const host = await namedHost(t);
  const competing = await host.run('first', {contend: true});
  assert.notDeepEqual(competing.requests[0].submissionRef, competing.requests[1].submissionRef);
  assert.equal(competing.computes, 1);
  const observed = await host.run('second');
  assert.equal(observed.computes, 0);
  assert.ok(competing.requests.some((request: {submissionRef: unknown}) =>
    isDeepStrictEqual(observed.outcome.submissionRef, request.submissionRef)));
  for (const reply of competing.replies) {
    assert.deepEqual(reply.outcome.submissionRef, observed.outcome.submissionRef);
  }
  host.checkDurableState(1);
  host.passed();
});

for (const cut of ['before', 'after'] as const) {
  test(`a named submission COMMIT reply lost ${cut} the write preserves atomic custody without computing`, async t => {
    const host = await namedHost(t);
    const result = await host.run('first', {loseCommit: cut});
    assert.equal(result.refusals, 1);
    assert.equal(result.computes, 0);
    if (cut === 'before') {
      assert.equal(result.status, 500);
      host.checkDurableState(0);
      const retry = await host.run('second');
      assert.equal(retry.outcome.kind, 'ready');
      assert.equal(retry.computes, 1);
      host.checkDurableState(1);
    } else {
      assert.equal(result.status, 200);
      assert.equal(result.body.kind, 'observed');
      assert.equal(result.body.outcome.kind, 'preparing');
      assert.deepEqual(result.body.outcome.submissionRef, result.request.submissionRef);
      host.checkDurableState(1, 0);
      const observed = await host.run('second', {observeOriginal: true});
      assert.deepEqual(observed.outcome, result.body.outcome);
      assert.equal(observed.computes, 0);
      host.checkDurableState(1, 0);
    }
    host.passed();
  });
}

test('invalid names and occupied explicit references cannot create named bindings', async t => {
  const host = await namedHost(t);
  const checked = await host.run('first', {validateNames: true});
  assert.equal(checked.refusals.length, 6);
  assert.deepEqual(checked.refusals, Array.from({length: 6},
    () => ({status: 400, body: {code: 'InvalidClientRequest'}})));
  assert.deepEqual(checked.occupied, {status: 500, body: {code: 'ClientHostFailure'}});
  assert.deepEqual(checked.current, checked.original);
  assert.equal(checked.computes, 1);
  host.checkDurableState(1, 1, 0);
  host.passed();
});
