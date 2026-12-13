import test from 'node:test';
import assert from 'node:assert/strict';
import {projectOriginalTableCommitResponse} from './table-commit-outcome.mjs';

type Options = Parameters<typeof projectOriginalTableCommitResponse>[0];

const limits = {maxWireBytes: 1024, maxNodes: 64, maxDepth: 8};
function fixture() {
  const physical = '{"opaque_backend":"non-Iceberg","committed":true}';
  const logical = '{"ok":true,"result":{"independent":"logical-receipt"}}';
  const tablePreview = Object.freeze({});
  const saved = {responseBytes: Buffer.from(physical), statusCode: 200};
  const calls: string[] = [];
  const control: Options['control'] = {
    tablePreviewLedgerBinding() { return assert.fail('Projection must not read the Ledger binding'); },
    tablePreviewCommitOutcome(preview, responseWire, statusCode, actualLimits) {
      assert.equal(preview, tablePreview);
      assert.equal(responseWire, logical);
      assert.equal(statusCode, saved.statusCode);
      assert.equal(actualLimits, limits);
      calls.push('common-admission');
      return 'admitted-outcome';
    },
  };
  const bridge: Options['bridge'] = {projectCommitResponse({control: actualControl,
    responseWire, statusCode, limits: actualLimits}) {
    assert.equal(actualControl, control);
    assert.equal(responseWire, physical);
    assert.equal(statusCode, saved.statusCode);
    assert.equal(actualLimits, limits);
    calls.push('selected-connector');
    return logical;
  }};
  return {control, tablePreview, bridge, limits, calls, saved, physical};
}

test('Table response uses the selected Connector projection without a Local fallback', () => {
  const f = fixture();
  assert.equal(projectOriginalTableCommitResponse(f, f.saved), 'admitted-outcome');
  assert.deepEqual(f.calls, ['selected-connector', 'common-admission']);
  assert.equal(f.saved.responseBytes.toString('utf8'), f.physical);
});

test('missing or rejected Table projection preserves the original response', () => {
  const f = fixture();
  assert.throws(() => projectOriginalTableCommitResponse({...f, bridge: {}}, f.saved),
    {code: 'MissingTableCommitProjector'});
  const rejected = new Error('InvalidPhysicalContract');
  assert.throws(() => projectOriginalTableCommitResponse({...f,
    bridge: {projectCommitResponse() { throw rejected; }}}, f.saved), error => error === rejected);
  assert.deepEqual(f.calls, []);
  assert.equal(f.saved.responseBytes.toString('utf8'), f.physical);
});
