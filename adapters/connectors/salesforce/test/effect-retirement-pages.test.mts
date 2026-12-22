import assert from 'node:assert/strict';
import {readdir} from 'node:fs/promises';
import {registerHooks} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

for (const [name, failedPage] of [
  ['a reopened Host retries the first Effect retirement page and reclaims later captures', 'first'],
  ['an open Host retries a failed Effect retirement page and reclaims later captures', 'later'],
  ['Host close continues to the next Effect Source page after retrying the first page', 'close'],
] as const) {
  test(name, {timeout: 180_000}, async t => {
    const runtime = new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
      import.meta.url).href;
    const receiver = `${import.meta.url}?retirement-probe`;
    const hooks = registerHooks({
      resolve(specifier, context, next) {
        const resolved = next(specifier, context);
        return resolved.url === runtime && context.parentURL !== receiver
          ? {...resolved, url: receiver, shortCircuit: true} : resolved;
      },
      load(url, context, next) {
        if (url !== receiver) return next(url, context);
        return {format: 'module', shortCircuit: true, source: `
          import {
            clientReadNodeEffectSourceRetirementPage as readSources,
            clientReadNodeEffectCaptureRetirementPage as readCaptures,
          } from ${JSON.stringify(runtime)};
          export * from ${JSON.stringify(runtime)};
          export const probe = {};
          export function clientReadNodeEffectSourceRetirementPage(journal, cursor) {
            probe.beforeSource?.(cursor);
            return readSources(journal, cursor);
          }
          export function clientReadNodeEffectCaptureRetirementPage(journal, cursor) {
            probe.beforeCapture?.(cursor);
            return readCaptures(journal, cursor);
          }
        `};
      },
    });
    t.after(() => hooks.deregister());
    const {probe} = await import(receiver) as {probe: {
      beforeSource?(cursor: string): void; beforeCapture?(cursor: string): void;
    }};
    t.after(() => {
      delete probe.beforeSource;
      delete probe.beforeCapture;
    });
    const {effectProgram} = await import('./installed-salesforce-provider.fixture.mjs');
    const {readComputeEffectInstallation, waitFor} = await import('./read-compute-effect.fixture.mjs');
    const pageSize = 16;
    const records = Array.from({length: 2 * pageSize + 1}, (_, index) => ({
      Id: `a${String(index + 1).padStart(14, '0')}`,
      Name: `before-${index + 1}`,
      External_Key__c: `key-${index + 1}`,
    }));
    const setup = await readComputeEffectInstallation(t, {records});
    const open = () => setup.openHost({authorization: {checkpointTtlMs: 60_000}});
    const first = await open();
    const owner = await first.as('owner-token');
    const runs = [];
    for (const {Id: id} of records) {
      const program = effectProgram({save: {update: {target: 'connector://crm-main/Test_Record__c',
        mapping: setup.mappingRef, from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}, [{id}]);
      const run = await owner.startSource(JSON.stringify(program), {format: 'json',
        submissionRef: owner.newSubmission({nonce: `retirement-${id}`})});
      const state = await waitFor(async () => {
        const current = await run.status();
        return current.status === 'waiting_checkpoint' ? current : undefined;
      });
      runs.push({ref: run.ref, id: state.run_id});
    }
    const reviewer = await first.as('reviewer-token');
    const {items, next} = await reviewer.checkpoints({limit: records.length + 1});
    assert.equal(next, undefined);
    assert.equal(items.length, runs.length);
    await first.close();

    const {readPendingEffectHoldings, storeLocation} = localSqliteCombinedFormat;
    const directory = join(setup.root, 'state');
    const journal = join(directory, storeLocation.stateDirectory, storeLocation.journalDatabaseFile);
    const publication = join(directory, 'publication');
    const physicalHoldings = () => readdir(join(publication, 'physical-holdings'));
    const heldBefore = (await physicalHoldings()).length;
    const captureCount = "SELECT count(*) AS n FROM actql_records WHERE namespace = 'effect_capture_custody'";
    const before = new DatabaseSync(journal, {readOnly: true});
    let keys: string[];
    try {
      keys = before.prepare(readPendingEffectHoldings).all('', records.length + 1)
        .map(({record_key}) => String(record_key));
      assert.equal(before.prepare(captureCount).get()?.n, records.length);
    } finally {before.close();}
    assert.equal(keys.length, records.length);
    const firstCursor = keys[pageSize - 1]!;
    const secondCursor = keys[2 * pageSize - 1]!;

    // The existing Checkpoint expiry path makes these saved captures
    // eligible for retirement inside the new Host.
    t.mock.timers.enable({apis: ['Date'],
      now: Math.max(...items.map(checkpoint => Date.parse(checkpoint.expiresAt))) + 1});
    const sourceCursors: string[] = [];
    const captureCursors: string[] = [];
    let refused = 0;
    let closing = false;
    probe.beforeSource = cursor => {
      sourceCursors.push(cursor);
      if ((failedPage === 'close' && cursor === '' && !closing) ||
          (failedPage !== 'close' && cursor === (failedPage === 'first' ? '' : firstCursor) && refused === 0)) {
        refused++;
        throw new Error('Test unavailable Effect Source retirement page');
      }
    };
    probe.beforeCapture = cursor => captureCursors.push(cursor);
    const restarted = await open();
    if (failedPage === 'close') {
      assert.ok(refused > 0);
      sourceCursors.length = 0;
      closing = true;
      await restarted.close();
      assert.deepEqual(sourceCursors, ['', firstCursor]);
      assert.equal(setup.writes().length, 0);
      return;
    }
    const signal = AbortSignal.timeout(15_000);
    // The first Source page can be read before startup closes the expired
    // Checkpoints. Check the later Sources and their Captures while open.
    const observed = new DatabaseSync(journal, {readOnly: true});
    const pendingSources = observed.prepare(readPendingEffectHoldings);
    const pendingCaptures = observed.prepare(captureCount);
    const snapshot = () => ({
      laterSources: pendingSources.all(firstCursor, records.length).length,
      captures: Number(pendingCaptures.get()?.n),
    });
    try {
      let remaining = snapshot();
      while (remaining.laterSources !== 0 || remaining.captures > pageSize || captureCursors.length < 3) {
        await delay(25, undefined, {signal});
        remaining = snapshot();
      }
      t.diagnostic(JSON.stringify({sourceAttempts: sourceCursors.length, capturePages: captureCursors.length,
        ...remaining}));
    } catch (cause) {
      throw new Error(
        `Effect retirement stopped with Source cursors ${JSON.stringify(sourceCursors)}, ${captureCursors.length} Capture pages and ${JSON.stringify(snapshot())}`,
        {cause});
    } finally {observed.close();}
    assert.equal(refused, 1);
    assert.deepEqual(sourceCursors, failedPage === 'first'
      ? ['', '', firstCursor, secondCursor]
      : ['', firstCursor, firstCursor, secondCursor]);
    assert.ok((await physicalHoldings()).length < heldBefore);
    const ownerAfterExpiry = await restarted.as('owner-token');
    const original = runs.at(-1)!;
    const attached = await ownerAfterExpiry.attach(original.ref);
    assert.deepEqual(attached.ref, original.ref);
    const saved = await attached.status();
    assert.equal(saved.run_id, original.id);
    assert.equal(saved.status, 'cancelled');
    assert.equal(setup.writes().length, 0);
    await restarted.close();
  });
}
