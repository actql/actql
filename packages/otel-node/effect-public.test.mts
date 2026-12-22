// Reuse the independently authored public Effect acceptance. This adapter adds
// only an OTLP collector; no receipt, approval or execution owner is replaced.
import test from 'node:test';
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {fileURLToPath} from 'node:url';
import {connect} from '../sdk/index.mjs';
import {openInstalledRemoteHttpHost} from '../local-node/http-host.mjs';
import {publishEffect} from '../local-node/index.mjs';
import {createNodeHostObservability} from './index.mjs';
import {effectObservationPrograms, runInstalledEffectInventoryAcceptance} from
  '../../scripts/fixtures/installed-effect-inventory-acceptance.mjs';
import {records, attributes} from './test/otlp-fixture.mjs';

import type {AddressInfo} from 'node:net';
import type {CollectorPacket} from './test/otlp-fixture.mjs';

test('public HTTPS Effect approval, restart and lost reply retain Owner outcomes', async t => {
  const packets: CollectorPacket[] = [], adapters: ReturnType<typeof createNodeHostObservability>[] = [];
  let received = 0;
  const collector = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) {
      received += chunk.length;
      assert.ok(received <= 8 * 1024 * 1024, 'finite acceptance payload');
      chunks.push(chunk);
    }
    assert.ok(packets.length < 4096);
    packets.push({path: request.url, body: Buffer.concat(chunks)});
    response.end();
  }).listen(0, '127.0.0.1');
  await once(collector, 'listening');
  t.after(async () => {
    for (const adapter of adapters) await adapter.close();
    await new Promise<Error | undefined>(resolve => collector.close(resolve));
  });
  const endpoint = `http://127.0.0.1:${(collector.address() as AddressInfo).port}`;
  const setup = fileURLToPath(new URL('../../scripts/fixtures/native-github-effect-inventory-adoption.mjs', import.meta.url));
  for (const program of effectObservationPrograms) {
    await t.test(program, async () => {
      const result = await runInstalledEffectInventoryAcceptance({connect, publishEffect, program, setup,
        async openInstalledRemoteHttpHost(options) {
          const adapter = createNodeHostObservability({endpoint,
            logs: {endpoint: `${endpoint}/v1/logs`},
            operations: {include: ['run', 'effect', 'approval', 'checkpoint',
              'recovery', 'cleanup', 'publication']}});
          adapters.push(adapter);
          const host = await openInstalledRemoteHttpHost({...options, observation: adapter.connection});
          return Object.freeze({...host, async close() {
            try { return await host.close(); }
            finally { await adapter.close(); }
          }});
        }});
      assert.equal(result.distinctCredentialJournals, 2);
      assert.deepEqual(result.providerSends, program === 'waiting-cancellation' ? [0, 0] : [1, 0],
        'approval/restart/unknown observation never adds an Effect send');
    });
  }
  const logs = records(packets, 'logs').map(record => attributes(record, 6));
  const applications = logs.filter(value => value['actql.operation'] === 'effect' &&
    value['actql.event'] === 'application_observed');
  await t.test('one committed application is observed', () => {
    assert.ok(applications.some(value => value['actql.outcome'] === 'committed'),
      JSON.stringify({applications, events: [...new Set(logs.map(value => value['actql.event']))],
        status: adapters.map(adapter => adapter.status())}));
  });
  await t.test('lost reply retains Owner uncertainty', () => {
    assert.ok(applications.some(value => value['actql.outcome'] === 'needs_reconciliation'));
  });
  for (const expected of ['waiting_checkpoint', 'cancelled']) {
    await t.test('reports ' + expected, () => assert.ok(logs.some(value => value['actql.outcome'] === expected)));
  }
  await t.test('reports checkpoint resolution', () => {
    assert.ok(logs.some(value => value['actql.event'] === 'checkpoint_resolved'));
  });
  await t.test('redacts credentials and inputs', () => {
    for (const packet of packets) for (const secret of [
      'synthetic-owner-token', 'synthetic-reviewer-token', 'synthetic-ephemeral-',
      'beta lost reply', 'alpha forward', 'I_ALPHA', 'I_BETA']) {
      assert.equal(packet.body.includes(Buffer.from(secret)), false, secret);
    }
  });
});
