import assert from 'node:assert/strict';
import test from 'node:test';
import {installOwnedSubmissionRequests} from './client-submission.mjs';
import {originalSubmission} from '../../packages/sdk/submission-fixture.mjs';

for (const selected of [false, true]) {
  test(`submission preparation ${selected ? 'retains' : 'omits'} the selected Source request binding`, async () => {
    const prepared = {};
    const bindings: Array<readonly [object, object]> = [];
    let thenCalls = 0;
    const native = Promise.resolve(prepared);
    Object.defineProperty(native, 'then', {value(...args: unknown[]) {
      thenCalls++;
      return Reflect.apply(Promise.prototype.then, this, args);
    }});
    const {prepareOwned} = installOwnedSubmissionRequests({
      bindOwnedRequest: selected ? (parent, derived) => {bindings.push([parent, derived]);} : undefined,
      prepareSubmit: () => native,
    });
    const request: Parameters<typeof prepareOwned>[0] = {
      principalId: 'actor',
      connection: {mode: 'local', owner: 'local', durability: 'volatile', consentRefs: [], runners: []},
      submissionRef: originalSubmission('original-await'), intentCid: `sha256:${'a'.repeat(64)}`,
      kind: 'aql', input: {text: 'SELECT 1 AS n', format: 'sql'}, parameters: null,
    };
    assert.strictEqual(await prepareOwned(request, 'original'), prepared);
    assert.equal(thenCalls, selected ? 1 : 0);
    if (selected) {
      assert.equal(bindings.length, 2);
      const [[parent, next], [sameRequest, value]] = bindings;
      assert.strictEqual(parent, request);
      assert.equal((next as {requestId: string}).requestId, 'original');
      assert.strictEqual(sameRequest, next);
      assert.strictEqual(value, prepared);
    } else assert.deepEqual(bindings, []);
  });
}
