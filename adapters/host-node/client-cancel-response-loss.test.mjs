import assert from 'node:assert/strict';
import test from 'node:test';
import * as sdk from '../../packages/sdk/index.mjs';
import {terminalFixture} from './client-cancel-response-loss.fixture.mjs';

for (const [entrance, transport] of [['local', 'in-process'], ['https', 'https']]) {
  test(`${transport}: Run cancellation explains the original already-terminal Run`, async t => {
    const terminal = await terminalFixture(t, transport);
    const reply = await terminal.execution.cancel(terminal.cancelOptions());
    assert.deepEqual(sdk.explainCancellation(reply), {
      observation: 'already_terminal', revision: terminal.before[0].revision,
      summary: 'The Host reports the Run is already terminal for cancellation. Refresh Run state for Effect and release details.',
      next: {operation: 'status', ref: {...terminal.execution.ref}},
    }, '[check-mutation:cancel-explanation]');
    assert.equal(sdk.explainCancellation(reply, {locale: 'ja'}).summary,
      'Hostは取消しについてRunが既に終端状態にあると報告しました。Effect・解放の詳細はRunの現在状態で確認してください。');
    assert.equal(terminal.stored()[0].cancellation_requested, 0);
  });

  test(`${entrance}: request cancellation already-terminal observation does not invent its Run outcome`, async t => {
    const f = await terminalFixture(t, transport);
    const answer = await f.client.cancelRequest(f.requestId);
    assert.equal(answer.kind, 'already_terminal');
    const explanation = sdk.explainRequestCancellation(answer);
    assert.equal(explanation.observation, 'already_terminal');
    assert.equal(explanation.summary, 'The Host reports that this request is already terminal. This response does not establish its execution outcome, physical stop or resource release.');
    assert.deepEqual(explanation.next.ref, f.execution.ref);
    assert.equal(Object.hasOwn(explanation, 'runStatus'), false);
    assert.equal((await f.execution.status()).status, 'failed');
    assert.deepEqual(f.stored(), f.before);
  });
}
