import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';

test('Model batch boundary marks survive termination before the answer returns', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-model-batch-trace-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  const file = join(directory, 'observations.jsonl');
  const fixture = new URL('./model-batch-boundary-trace.mjs', import.meta.url);
  const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import {channel} from 'node:diagnostics_channel';
    import {createServer} from 'node:https';
    import {startModelBatchBoundaryTrace} from ${JSON.stringify(fixture.href)};
    const trace = startModelBatchBoundaryTrace(process.argv[1]);
    const peer = createServer();
    trace.observeProvider(peer, 12345);
    const timing = channel('actql:test:checkpoint-answer-timing');
    const time = stage => timing.publish({stage, began: performance.now(), ended: performance.now()});
    time('read');
    trace.mark('answer-2-start');
    time('fixture-value');
    time('read');
    const request = {origin: 'https://localhost:12345', path: '/v1/chat/completions'};
    const unrelated = {...request, origin: 'https://localhost:12346'};
    channel('undici:request:create').publish({request: unrelated});
    channel('undici:client:beforeConnect').publish({connectParams: {port: '12346'}});
    channel('undici:client:sendHeaders').publish({request: unrelated, headers: 'fixture-header'});
    channel('undici:request:create').publish({request});
    channel('undici:client:beforeConnect').publish({connectParams: {port: '12345'}});
    const controller = new AbortController();
    const reason = {code: 'UndiciOriginalCallTimeout'};
    controller.abort(reason);
    assert.equal(controller.signal.reason, reason);
    channel('undici:client:connected').publish({connectParams: {port: '12345'}});
    channel('undici:client:sendHeaders').publish({request, headers: 'fixture-header'});
    peer.emit('request');
    channel('undici:request:trailers').publish({request: unrelated});
    channel('undici:request:trailers').publish({request});
    process.kill(process.pid, 'SIGKILL');
  `, file], {encoding: 'utf8', timeout: 10_000});
  assert.ifError(child.error);
  assert.equal(child.signal, 'SIGKILL', child.stderr);
  const rows = readFileSync(file, 'utf8').trimEnd().split('\n').map(line => JSON.parse(line));
  assert.deepEqual(rows.map(row => row.event), [
    'child-start', 'provider-listening', 'answer-2-start', 'checkpoint-answer-stage', 'model-request-created',
    'model-connect-start', 'model-original-deadline', 'model-connected',
    'model-headers-sent', 'provider-headers-received', 'model-response-received',
  ]);
  rows.forEach((row, index) => {
    if (row.event === 'checkpoint-answer-stage') {
      assert.deepEqual(Object.keys(row), ['event', 'stage', 'elapsedMs', 'durationMs']);
      assert.equal(row.stage, 'read');
      assert.ok(Number.isFinite(row.durationMs) && row.durationMs >= 0);
    } else {
      assert.deepEqual(Object.keys(row), ['event', 'elapsedMs']);
    }
    assert.ok(Number.isFinite(row.elapsedMs));
    assert.ok(row.elapsedMs >= (rows[index - 1]?.elapsedMs ?? 0));
  });
});
