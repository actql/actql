// The Native test produces the ACK bytes before the original delivery. The
// loopback drops that reply and compares the opaque retry on a new connection.
import assert from 'node:assert/strict';
import type {ChildProcess} from 'node:child_process';
import {once} from 'node:events';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {TLSSocket} from 'node:tls';

export async function testBundleReports(root: string, agentRoot: string,
    tls: {ca: Buffer; peer: string}, run: (origin: string) => ChildProcess) {
  let failure: unknown;
  const lost = new Map<string, {body: Buffer; ack: Buffer}>();
  const returned = new Set<string>();
  const server = createServer({
    key: await readFile(join(root, 'server.key')),
    cert: await readFile(join(root, 'server.crt')),
    ca: tls.ca, requestCert: true, rejectUnauthorized: true,
  }, (request, response) => {
    async function receive() {
      assert(request.socket instanceof TLSSocket && request.socket.authorized);
      assert.equal(request.socket.getPeerCertificate().fingerprint256, tls.peer);
      assert.equal(request.method, 'POST');
      const path = request.url;
      assert(path);
      assert.match(path, /^\/[0-9]+$/);
      const chunks: Buffer[] = [];
      for await (const chunk of request) chunks.push(chunk);
      const body = Buffer.concat(chunks);
      assert(body.length > 0);
      const first = lost.get(path);
      if (!first) {
        const ack = await readFile(join(agentRoot, 'ack-' + path.slice(1)));
        lost.set(path, {body, ack});
        response.destroy();
        return;
      }
      assert.deepEqual(body, first.body);
      assert(!returned.has(path));
      returned.add(path);
      response.writeHead(200, {'Content-Type': 'application/json'});
      response.end(first.ack);
    }
    void receive().catch(error => {
      failure ??= error;
      response.destroy();
    });
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const address = server.address();
    assert(address && typeof address !== 'string');
    const child = run('https://127.0.0.1:' + address.port);
    const closed = await once(child, 'close');
    assert.ifError(failure);
    assert.deepEqual(closed, [0, null]);
    assert.equal(lost.size, 2);
    assert.equal(returned.size, 2);
    console.log('Native Bundle mTLS verified both replays after lost retain and release ACKs.');
  } finally {
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
}
