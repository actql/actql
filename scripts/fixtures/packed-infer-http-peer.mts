import assert from 'node:assert/strict';
import {createServer, type ServerOptions} from 'node:https';

type PackedInferReply = {id: string; risk: string; reason?: string | null; completionTokens?: number; errorStatus?: number};
export type PackedInferHttpEvent = 'request_validated' | 'reply_ready' | 'response_finished' | 'response_closed';

export function packedInferHttpPeer(tls: ServerOptions,
  reply: (text: string) => PackedInferReply | Promise<PackedInferReply>,
  {model = 'packed-risk-model', instructions = 'Classify urgency.', observe}: {
    model?: string;
    instructions?: string;
    observe?: (text: string, event: PackedInferHttpEvent) => void;
  } = {}) {
  let failure: unknown;
  const server = createServer(tls, async (request, response) => {
    try {
      assert.equal(request.method, 'POST');
      assert.equal(request.url, '/v1/chat/completions');
      assert.equal(request.headers.authorization, 'Bearer packed-infer-fixture-token');
      let wire = '';
      for await (const bytes of request) {
        wire += bytes;
        assert.ok(Buffer.byteLength(wire) <= 1000);
      }
      const {messages, model: selected} = JSON.parse(wire);
      assert.equal(selected, model);
      const {text} = JSON.parse(messages[1].content);
      assert.equal(typeof text, 'string');
      assert.deepEqual(messages, [{role: 'system', content: instructions},
        {role: 'user', content: JSON.stringify({text})}]);
      if (observe !== undefined) {
        observe(text, 'request_validated');
        response.once('finish', () => observe(text, 'response_finished'));
        response.once('close', () => observe(text, 'response_closed'));
      }
      const {id, risk, reason = null, completionTokens = 2, errorStatus} = await reply(text);
      observe?.(text, 'reply_ready');
      if (errorStatus !== undefined) {
        response.writeHead(errorStatus, {'content-type': 'application/json'}).end(JSON.stringify({
          error: {message: 'Fixture provider refused the request'},
        }));
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'}).end(JSON.stringify({
        id, model, object: 'chat.completion', created: 1,
        choices: [{index: 0, message: {role: 'assistant', content: JSON.stringify({reason, risk})},
          finish_reason: 'stop'}],
        usage: {prompt_tokens: 1, completion_tokens: completionTokens, total_tokens: 1 + completionTokens},
      }));
    } catch (issue) {
      failure ??= issue;
      response.destroy();
    }
  });
  return {server, assertHealthy() { if (failure !== undefined) throw failure; }};
}
