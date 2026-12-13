import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {resolve} from 'node:path';

// Capture the installed Host's existing journal owner without exporting a
// maintenance method on a Client or replacing its SQLite transaction.
export function observeCombinedSubmissionMaintenance() {
  const openings = new Map();
  const slot = Symbol.for('actql.test.combined-submission-maintenance');
  assert.equal(globalThis[slot], undefined);
  globalThis[slot] = (root, journal, moon, install) => {
    openings.set(resolve(root), {journal, moon, install});
  };
  const hooks = registerHooks({
    load(url, context, next) {
      const result = next(url, context);
      if (!url.endsWith('/adapters/host-node/client-values-journal-bootstrap.mjs')) return result;
      const source = Buffer.from(result.source).toString('utf8');
      assert.match(source, /export function openNodeValuesJournal\(/u);
      const submissionModule = new URL('./client-values-submission.mjs', url).href;
      return {...result, source: source.replace('export function openNodeValuesJournal(', 'function originalOpenNodeValuesJournal(') + `
        import {installNodeValuesPreparing as installObservedMaintenance} from ${JSON.stringify(submissionModule)};
        export function openNodeValuesJournal(original, recipe, owner, moon) {
          const journal = originalOpenNodeValuesJournal(original, recipe, owner, moon);
          globalThis[Symbol.for('actql.test.combined-submission-maintenance')]?.(
            original.root, journal, moon, installObservedMaintenance);
          return journal;
        }
      `};
    },
  });
  const select = root => {
    const opening = openings.get(resolve(root));
    assert.ok(opening, 'the actual installed Host opened its combined Journal');
    return opening;
  };
  const physical = (reference, now) => ({
    reference, observedAt: BigInt(now), authorityScopeCid: reference.epoch.authorityScopeCid,
    current: () => true, fundBody: () => true, fundSubmission: () => true,
  });
  return {
    retire(root, reference, now, expectedRevision) {
      const {journal, moon, install} = select(root);
      return install(moon, journal).retire({...physical(reference, now), expectedRevision});
    },
    prepareOriginal(root, {reference, input, actorId, now}) {
      const {journal, moon, install} = select(root);
      const intent = moon.clientSubmittedIntent(JSON.stringify({kind: 'program', input,
        parameters: null}), 1048576, 65536, 64);
      assert.ok(intent);
      return install(moon, journal)({...physical(reference, now), ...journal.submissionLimits,
        intent, actorId, fundRun: () => true, fundEncode: () => true, reauthorize: () => true});
    },
    restartAndRetire(root, {fresh, previous, expectedRevision, acknowledgement, actorId, now, sql = 'SELECT 1 AS n'}) {
      const {journal, moon, install} = select(root);
      const intent = moon.clientSubmittedIntent(JSON.stringify({kind: 'aql',
        input: {text: sql, format: 'sql'}, parameters: null}), 1048576, 65536, 64);
      return install(moon, journal)({
        ...physical(fresh, now), ...journal.submissionLimits, intent, actorId,
        unresolvedHistory: {submissionRef: previous, acknowledgement}, retirementRevision: expectedRevision,
        fundRun: () => true, fundEncode: () => true, reauthorize: () => true,
      });
    },
    close() {
      hooks.deregister();
      openings.clear();
      delete globalThis[slot];
    },
  };
}
