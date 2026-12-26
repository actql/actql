import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import type {TestContext} from 'node:test';
import type {ClientHostOperation, WireConnection, WireRunRef} from '../../../packages/client-wire/index.js';
import {createFixtureClientHttpHandler} from './client-http-preparation.fixture.mjs';

export async function workspaceHttpRequests(t: TestContext, mapping: 'absent' | 'mismatched' | 'failed' | 'matching') {
  const authenticated: string[] = [];
  const mapped: string[] = [];
  const authorized: {operation: ClientHostOperation; connection: WireConnection; principalId: string; ref?: WireRunRef}[] = [];
  let prepared = 0;
  const server = createServer(createFixtureClientHttpHandler({
    loopbackHttp: true,
    authenticate(credential) {
      authenticated.push(credential ?? '');
      return 'authenticated-principal';
    },
    ...(mapping === 'absent' ? {} : {async workspaceForPrincipal(principal: string) {
      mapped.push(principal);
      if (mapping === 'failed') throw new Error('private-binding-cause');
      return mapping === 'matching' ? 'workspace-A' : 'workspace-B';
    }}),
    authorizeConnection({operation, connection, principalId, ref}) {
      authorized.push({operation, connection, principalId, ...(ref === undefined ? {} : {ref})});
      return mapping !== 'matching';
    },
    prepareRequest() {
      prepared++;
      assert.fail('A refused request reached business preparation');
    },
  }));
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => {server.off('error', reject); resolve();});
  });
  t.after(async () => {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  });
  const address = server.address();
  assert.ok(address && typeof address !== 'string');
  const root = `http://127.0.0.1:${address.port}/actql/client/0.1/`;
  return {
    authenticated, mapped, authorized,
    async refused(operation: ClientHostOperation, body: unknown, status: number, code: string) {
      const response = await fetch(root + operation, {method: 'POST', body: JSON.stringify(body),
        headers: {'content-type': 'application/json', authorization: 'Bearer workspace-fixture'}});
      assert.equal(response.status, status, operation);
      assert.deepEqual(await response.json(), {code}, operation);
      assert.equal(prepared, 0, operation);
    },
  };
}
