import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdtemp, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {bindInstalledSourceHttp, createInstalledSourcePhysicalFiles} from './installed-source-http-transport.mjs';

test('installed Source transport distinguishes its keyed deadline from other TLS body failures', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-keyed-source-deadline-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const {ca, key, cert} = await fixtureCertificates(directory);
  const paths: string[] = [];
  let disconnectPeer: (() => void) | undefined;
  const server = createServer({key, cert}, (request, response) => {
    paths.push(request.url!);
    const socket = response.socket;
    response.writeHead(200, {'content-type': 'application/octet-stream', 'content-length': 9});
    if (request.url === '/peer-disconnect') {
      assert(socket);
      disconnectPeer = () => { socket.destroy(); };
    }
    response.write('123');
  }).listen(0, '127.0.0.1');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  });
  await once(server, 'listening');
  const address = server.address();
  assert(address && typeof address !== 'string');
  const origin = 'https://127.0.0.1:' + address.port;
  const transport = bindInstalledSourceHttp(createInstalledSourcePhysicalFiles());
  const authentication = {name: 'authorization', prefix: 'Bearer '};
  const token = Buffer.from('fixture-token', 'ascii');
  const cases = [
    {path: '/keyed', expiry: 1000, timeout: 3000, keyed: true, codes: ['UndiciOriginalKeyedSourceDeadline']},
    {path: '/credential', expiry: 1000, timeout: 3000, keyed: false, codes: ['UND_ERR_ABORTED', 'UndiciOriginalCallTimeout']},
    {path: '/ordinary', expiry: 3000, timeout: 1000, keyed: true, codes: ['UND_ERR_ABORTED', 'UND_ERR_BODY_TIMEOUT', 'UndiciOriginalCallTimeout']},
    {path: '/peer-disconnect', expiry: 1500, timeout: 3000, keyed: true,
      codes: ['UND_ERR_SOCKET', 'UND_ERR_RES_CONTENT_LENGTH_MISMATCH']},
  ];

  for (const {path, expiry, timeout, keyed, codes} of cases) {
    const call = await transport.prepare(ca, 16, 0, origin, origin + path, token, authentication,
      Date.now() + expiry, timeout, 'GET', [], [], [], '', keyed);
    try {
      const reply = await call.invoke();
      assert.equal(reply.status, 200);
      const reader = reply.body.getReader();
      try {
        const result = await reader.read();
        assert.equal(result.done, false);
        assert.deepEqual(result.value, Buffer.from('123'));
        if (path === '/peer-disconnect') {
          assert(disconnectPeer);
          disconnectPeer();
        }
        await assert.rejects(reader.read(), (error: NodeJS.ErrnoException) => {
          assert(codes.includes(error.code ?? ''), path + ': ' + error.code);
          return true;
        });
      } finally {
        reader.releaseLock();
      }
    } finally {
      assert.equal(await call.cleanup(), true);
    }
  }
  assert.deepEqual(paths, cases.map(row => row.path));
});
