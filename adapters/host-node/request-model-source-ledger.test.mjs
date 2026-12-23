import assert from 'node:assert/strict';
import test from 'node:test';
import {clientCreateNodeInferCleanup, clientCloseNodeInferCleanup, clientNodeInferCleanupPending}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {checkNodeEntryCleanupBoundary} from './fixtures/node-entry-cleanup.fixture.mjs';

test('same Model cleanup keeps the first nullable physical failure while retaining both original children', async () => {
  for (const primary of [undefined, null]) {
    const events = [], secondary = new Error('later continuation failure');
    const absent = () => undefined;
    const capture = {async close() {events.push('capture'); throw primary;}};
    const continuation = {async close() {events.push('continuation'); throw secondary;}};
    const ports = {evidence: absent, execution: absent, operation: absent, source: absent,
      publication_pending: () => false, capture: () => capture, continuation: () => continuation,
      original_closed: () => false,
      release_model_input() {assert.fail('failed child remains retained');}};
    const owner = clientCreateNodeInferCleanup();
    const flight = clientCloseNodeInferCleanup(owner, ports);
    assert.strictEqual(clientCloseNodeInferCleanup(owner, ports), flight);
    let caught = false;
    try {await flight;} catch (actual) {caught = true; assert.strictEqual(actual, primary);}
    assert.equal(caught, true); assert.deepEqual(events, ['capture', 'continuation']);
    assert.equal(clientNodeInferCleanupPending(owner, ports), true);
  }
});

test('fixed Node entry forwards only the original installed cleanup envelope beside its captured runtime composition', async () => {
  await checkNodeEntryCleanupBoundary({publicResult: true});
});
