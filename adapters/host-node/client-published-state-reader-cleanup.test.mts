import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
import {setImmediate as yieldTurn} from 'node:timers/promises';
import type {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';

type PayloadReader = ReturnType<typeof prepareLocalPayloadReader>;

test('Host close waits for the published Run state reader without resending the Effect',
  {timeout: 30_000}, async t => {
    const allowReturn = Promise.withResolvers<void>();
    let armed = false;
    let selected: PayloadReader | undefined;
    let returning = false;
    let returned = false;
    t.after(() => { allowReturn.resolve(); });

    // Delay acknowledgment of the real reader's close. Each other reader,
    // including one from a public status request, runs without the delay.
    const boundary = new URL('../connectors/local/site/root-payload-reader.mjs', import.meta.url);
    const original = new URL('?unwrapped', boundary);
    const fixtureKey = Symbol.for('actql.test.published-state-reader-cleanup');
    const fixtureGlobals = globalThis as typeof globalThis & {[fixtureKey]?: (reader: PayloadReader) => PayloadReader};
    fixtureGlobals[fixtureKey] = reader => Object.freeze({...reader,
      observeGeneration(...args: Parameters<PayloadReader['observeGeneration']>) {
        const observed = reader.observeGeneration(...args);
        if (armed && selected === undefined) selected = reader;
        return observed;
      },
      async close() {
        if (reader !== selected) return reader.close();
        returning = true;
        await allowReturn.promise;
        const result = await reader.close();
        returned = result.pending === false;
        return result;
      },
    });
    const proxy = `data:text/javascript,${encodeURIComponent(`
      import {prepareLocalPayloadReader as prepare} from ${JSON.stringify(original.href)};
      const wrap = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(fixtureKey))})];
      export function prepareLocalPayloadReader(...args) { return wrap(prepare(...args)); }
    `)}`;
    const hook = registerHooks({resolve(specifier, context, next) {
      const resolved = next(specifier, context);
      return resolved.url === boundary.href ? {url: proxy, shortCircuit: true} : resolved;
    }});
    let fixtures;
    let effectProgram;
    try {
      fixtures = await import('../connectors/salesforce/test/read-compute-effect.fixture.mjs');
      ({effectProgram} = await import('../connectors/salesforce/test/installed-salesforce-provider.fixture.mjs'));
    } finally {
      hook.deregister();
      delete fixtureGlobals[fixtureKey];
    }

    const {approveHeldSet, readComputeEffectInstallation, waitFor} = fixtures;
    const setup = await readComputeEffectInstallation(t);
    const first = await setup.openHost();
    const submitter = await first.as('owner-token');
    const recordId = 'a00000000000001';
    const program = effectProgram({save: {update: {target: 'connector://crm-main/Test_Record__c',
      mapping: setup.mappingRef, from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}, [{id: recordId}]);
    const run = await submitter.startSource(JSON.stringify(program), {format: 'json',
      submissionRef: submitter.newSubmission({nonce: 'published-state-reader-cleanup'})});
    await waitFor(async () => (await run.status()).status === 'waiting_checkpoint');
    assert.equal(setup.writes().length, 0);
    await first.close();
    const review = await setup.openHost();
    await approveHeldSet(review, run);
    await review.close();
    assert.equal(setup.writes().length, 0);

    armed = true;
    const publisher = await setup.openHost();
    let closing: Promise<void> | undefined;
    try {
      await waitFor(() => returning);
      assert.equal(returned, false);
      const client = await publisher.as('owner-token');
      const published = await client.attach(run.ref);
      const status = await published.status();
      assert.equal(status.status, 'succeeded');
      assert.equal(status.result_availability?.answer?.state, 'available');
      assert.equal(returned, false);
      assert.equal(setup.writes().length, 1);

      closing = publisher.close();
      const joined = closing.then(() => {
        assert.equal(returned, true, 'First Host close must join the original reader');
      });
      const pending = await Promise.race([joined.then(() => false), yieldTurn(true)]);
      assert.equal(pending, true, 'Host close remains pending while the reader is held');
      allowReturn.resolve();
      await joined;
      assert.equal(setup.writes().length, 1);

      const restarted = await setup.openHost();
      const reopened = await (await restarted.as('owner-token')).attach(run.ref);
      assert.deepEqual(reopened.ref, run.ref);
      const after = await reopened.status();
      assert.equal(after.run_id, status.run_id);
      assert.equal(after.revision, status.revision);
      assert.equal(after.status, 'succeeded');
      assert.deepEqual(await reopened.result('answer').all(), [{id: recordId}]);
      assert.equal(setup.writes().length, 1);
    } finally {
      allowReturn.resolve();
      if (!closing) await publisher.close();
    }
  });
