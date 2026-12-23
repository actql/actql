import assert from 'node:assert/strict';
import test from 'node:test';
import './acquired-effect-unknown-primary.test.mjs';
import './effect-preflight-custody.test.mjs';
import './acquired-model-publication.test.mjs';
import './acquired-direct-publication.test.mjs';
import {acquisitionEndHandoff, acquisitionFailure} from
  '../host-common/acquisition-outcome.mjs';

test('acquisition end handoff rejects an unissued or conflicting statement',
  () => {
    const handoff = acquisitionEndHandoff();
    assert.throws(() => handoff.retain(new Error('Unissued')),
      {message: 'InvalidAcquisitionEndHandoff'});
    assert.equal(handoff.outcome(new Error('Wrapped')).outcome, 'unknown');
    const first = acquisitionFailure(new Error('ReadLost'), 'stopped');
    assert.equal(handoff.retain(first), first);
    assert.equal(handoff.retain(first), first);
    assert.throws(() => handoff.retain(acquisitionFailure(
      new Error('OtherRead'), 'not_started')),
    {message: 'InvalidAcquisitionEndHandoff'});
    assert.equal(handoff.outcome(new Error('Wrapped')).outcome, 'stopped');
  });
