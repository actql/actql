import assert from 'node:assert/strict';
import test from 'node:test';
import {installedEffectSettlements} from './embedded-local-lifecycle.mjs';

const deferred = () => {
  let resolve, reject;
  const promise = new Promise((yes, no) => {resolve = yes; reject = no;});
  return {promise, resolve, reject};
};

for (const failed of [false, true]) {
  test(`initial Effect observation retains settlement after early acceptance (${failed ? 'failure' : 'success'})`, async () => {
    const work = deferred(), holding = deferred(), entered = deferred(), retained = [], diagnostics = [];
    const accepted = {ref: {runDefinitionCid: 'explicit-original'}, durability: 'explicit', revision: 1};
    const primary = new Error('OriginalEffectFailure');
    let starts = 0, settlements = 0;
    const lifecycle = installedEffectSettlements({retainOperation(promise) {retained.push(promise);}});
    try {
      const result = lifecycle.start(accepted, {
        effectRun: {start(original) {
          starts++; assert.equal(original, accepted); return work.promise;
        }},
        diagnostic(...args) { diagnostics.push(args); },
        async settle() { settlements++; entered.resolve(); await holding.promise; },
      });
      assert.deepEqual(result, accepted);
      assert.equal(result.ref, accepted.ref);
      assert.equal(starts, 1);
      assert.equal(retained.length, 1);
      assert.notEqual(retained[0], work.promise);
      let settled = false;
      retained[0].then(() => {settled = true;});
      if (failed) work.reject(primary); else work.resolve({kind: 'started'});
      await entered.promise;
      assert.equal(settled, false);
      holding.resolve(); await retained[0];
      assert.equal(settled, true);
      assert.equal(settlements, 1);
      assert.equal(diagnostics.length, failed ? 1 : 0);
      if (failed) assert.equal(diagnostics[0][0], 'effect_start_failed');
    } finally {
      work.resolve({kind: 'started'}); holding.resolve();
      await work.promise.catch(() => {});
      if (retained.length) await retained[0];
    }
  });
}
