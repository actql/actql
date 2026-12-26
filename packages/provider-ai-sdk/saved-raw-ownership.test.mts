import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {createServer} from 'node:http';
import test from 'node:test';
import {setImmediate as turn} from 'node:timers/promises';
import type {LanguageModelV4GenerateResult} from '@ai-sdk/provider';
import {claimInferIoNotification, createInferIoNotification} from '../../adapters/host-node/infer-io-notification.mjs';
import {fixtureStructuredChatOptions, prepareSelectedChat} from './selected-chat.fixture.mjs';
import {cleanupSdkPreparation, confirmSavedSdkTransportResponse, pollSdkDecode, pollSdkPreparation,
  pollSdkTransport, prepareSdkTransport, sdkTransportRawObservation, startSdkTransport,
  takeSavedSdkDecodedResult, takeSdkDecodedResult} from './_internal/intercepted-request.mjs';

const wire = '{"id":"original-response","model":"reported-model","choices":' +
  '[{"index":0,"message":{"role":"assistant","content":"{\\"risk\\":\\"low\\"}"},' +
  '"finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":2},' +
  '"opaque":"e\u0301\\r\\n"}\r\n';

test('the SDK binds both Raw copies to the original fetch and transfers the decoded result once',
  {timeout: 10000}, async t => {
    const requests: {method?: string; url?: string}[] = [];
    const server = createServer((request, response) => {
      requests.push({method: request.method, url: request.url});
      request.resume();
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(wire);
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    t.after(async () => {
      server.closeAllConnections();
      await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
    });
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const io = claimInferIoNotification(createInferIoNotification());
    const handle = prepareSelectedChat({baseURL: 'http://127.0.0.1:' + address.port + '/v1',
      apiKey: 'fixture-only', selector: 'fixture-chat', modelId: 'gpt-4.1-nano',
      options: {...fixtureStructuredChatOptions('Original e\u0301\r\n', 16),
        responseFormat: {type: 'json', name: 'actql_output', schema: {type: 'object',
          properties: {risk: {type: 'string'}}, required: ['risk'], additionalProperties: false}}},
      maxRequestBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16, notify: io.notify});
    t.after(async () => {
      try {
        for (let i = 0; i < 40; i++) {
          if (cleanupSdkPreparation(handle)) return;
          await turn();
        }
        assert.fail('Original SDK preparation did not retire');
      } finally {io.close();}
    });
    async function wait(poll: (handle: unknown) => {kind: string}, expected: string) {
      for (let i = 0; i < 300; i++) {
        const ticket = io.arm();
        try {
          const {kind} = poll(handle);
          if (kind === expected) return;
          assert.equal(kind, 'pending');
          await ticket.promise;
        } finally {ticket.dispose();}
      }
      assert.fail('Missing SDK observation ' + expected);
    }
    await wait(pollSdkPreparation, 'ready');
    prepareSdkTransport(handle, {responseMode: 'saved-sdk', fetch, observeAt: () => '2026-10-12T00:00:00.000Z',
      responseLimits: {maxBytes: 4096, maxChunkBytes: 4096, maxChunks: 8,
        maxHeaderBytes: 128, observedHeaders: ['content-type']}});
    startSdkTransport(handle);
    await wait(pollSdkTransport, 'response');
    const raw = sdkTransportRawObservation(handle);
    assert.ok(raw);
    assert.equal(createHash('sha256').update(raw.body).digest('hex'),
      '0a5a95dd01f77374a9ce1050f7aff023309720108d7e56d2f7d9bad4e75150c4');
    // Common issues the actual receipt. This boundary owns only the SDK loan.
    const saved = {receipt: Object.freeze({}), bytes: Buffer.from(wire)};
    const refused = {code: 'SdkSavedResponseBindingRefused'};
    const first = raw.body[0]!;
    try {
      raw.body[0] = 0x20;
      const changed = {...saved, bytes: Uint8Array.from(raw.body)};
      assert.throws(() => confirmSavedSdkTransportResponse(handle, raw, changed), refused);
      assert.equal(pollSdkDecode(handle).kind, 'pending');
    } finally {raw.body[0] = first;}
    confirmSavedSdkTransportResponse(handle, raw, saved);
    await wait(pollSdkDecode, 'ready');
    assert.throws(() => takeSdkDecodedResult(handle), {code: 'SdkDecodedResultUnavailable'});
    assert.throws(() => takeSavedSdkDecodedResult(handle, {...saved.receipt}, saved.bytes), refused);
    assert.throws(() => takeSavedSdkDecodedResult(handle, saved.receipt, Buffer.from(saved.bytes)), refused);
    const take = () => takeSavedSdkDecodedResult(handle, saved.receipt, saved.bytes) as LanguageModelV4GenerateResult;
    const result = take();
    assert.equal(result.content.find(part => part.type === 'text')?.text, '{"risk":"low"}');
    assert.deepEqual([result.usage.inputTokens.total, result.usage.outputTokens.total], [3, 2]);
    assert.throws(take, {code: 'SdkDecodedResultUnavailable'});
    assert.throws(() => confirmSavedSdkTransportResponse(handle, raw, saved), refused);
    assert.deepEqual(requests, [{method: 'POST', url: '/v1/chat/completions'}]);
  });
