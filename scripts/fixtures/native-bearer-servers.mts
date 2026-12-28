// HTTPS servers for the native bearer credential tests. They verify the
// server side only (no client certificate is requested), so a bearer client
// is authenticated by its Authorization header alone. The fixture owns the
// credential files it hands to the test and can replace them atomically on
// request, which lets the test observe that every request rereads the file.
import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer, type ServerOptions} from 'node:https';
import type {IncomingMessage, ServerResponse} from 'node:http';
import {chmod, mkdir, rename, symlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {nativeResolutionFixture} from './native-effect-resolution-fixture.mjs';

const tokenA = 'bearer-token-a';
const tokenB = 'bearer-token-b.~+/==';
const controlToken = 'bearer-control';
const maxToken = 'm'.repeat(4096);
const maxProjectedToken = 'p'.repeat(8191);

async function readBody(request: IncomingMessage) {
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of request) {
    length += chunk.length;
    if (length > 65_536) throw new Error('bearer fixture body too large');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

function reply(response: ServerResponse, status: number, body: unknown) {
  response.writeHead(status, {'content-type': 'application/json'});
  response.end(JSON.stringify(body));
}

async function replaceAtomically(directory: string, name: string, content: string, mode: number) {
  const temporary = join(directory, `.${name}.next`);
  await writeFile(temporary, content, {mode});
  await chmod(temporary, mode);
  await rename(temporary, join(directory, name));
}

async function listen(server: ReturnType<typeof createServer>, host: string) {
  server.listen(0, host);
  await once(server, 'listening');
  const address = server.address();
  if (address === null || typeof address === 'string') {
    throw new Error('bearer fixture listener has no TCP address');
  }
  return `https://${host}:${address.port}`;
}

type NativeBearerServerOptions = Required<Pick<ServerOptions, 'key' | 'cert'>> & {
  host: string; root: string; allowEffectWrite?: boolean; allowEffectCreate?: boolean;
  allowLocalEffectRejection?: boolean; allowCredentialReturn?: boolean;
};

export async function startNativeBearerServers({host, key, cert, root,
  allowEffectWrite = false, allowEffectCreate = false, allowLocalEffectRejection = false,
  allowCredentialReturn = false}: NativeBearerServerOptions) {
  const directory = join(root, 'bearer');
  await mkdir(directory, {recursive: true, mode: 0o700});
  const files = {
    rotating: [`${tokenA}\n`, 0o600],
    control: [`${controlToken}\n`, 0o600],
    max: [maxToken, 0o600],
    'group-readable': [`${tokenA}\n`, 0o640],
    empty: ['', 0o600],
    oversized: ['o'.repeat(4097), 0o600],
    'projected-max': [maxProjectedToken + '\n', 0o600],
    'projected-oversized': [maxProjectedToken + '=\n', 0o600],
    'projected-invalid-padding': ['projected=token\n', 0o600],
    'invalid-characters': ['bearer token a\n', 0o600],
    'two-newlines': [`${tokenA}\n\n`, 0o600],
  } satisfies Record<string, [string, number]>;
  for (const [name, [content, mode]] of Object.entries(files)) {
    await writeFile(join(directory, name), content, {mode});
    await chmod(join(directory, name), mode);
  }
  await symlink(join(directory, 'rotating'), join(directory, 'symlink'));
  let expected = tokenA;
  let probes = 0;
  let effectTargetReads = 0;
  let effectTargetWrites = 0;
  const effectCreatedValues: {Id: string; Count__c: number}[] = [];
  let effectTargetValue = 7;
  let localEffectRejections = 0;
  const credentialReturnRequests: {method: string | undefined; path: string;
    authorized: boolean; body: string}[] = [];
  const foreignRequests: {url: string | undefined; authorization: boolean}[] = [];
  const foreign = createServer({key, cert}, async (request, response) => {
    await readBody(request);
    if (request.url === '/foreign/landing-count') {
      reply(response, 200, {requests: foreignRequests.length,
        authorized: foreignRequests.filter(item => item.authorization)
          .length});
      return;
    }
    foreignRequests.push({url: request.url,
      authorization: request.headers.authorization !== undefined});
    reply(response, 200, {landed: true});
  });
  const foreignOrigin = await listen(foreign, host);
  const bearer = createServer({key, cert}, async (request, response) => {
    const body = await readBody(request);
    const authorization = request.headers.authorization;
    const control = authorization === `Bearer ${controlToken}`;
    if (allowCredentialReturn && (request.url === '/services/data/v61.0/sobjects/Account/001-original' ||
        request.url === '/credential-return' || request.url === '/credential-return-redirect')) {
      const authorized = authorization === 'Bearer fixture-token';
      const text = body.toString('utf8');
      credentialReturnRequests.push({method: request.method, path: request.url, authorized, body: text});
      if (!authorized) { reply(response, 403, {refused: true}); return; }
      if (request.method === 'GET' &&
          request.url === '/services/data/v61.0/sobjects/Account/001-original' && text === '') {
        response.setHeader('etag', '"fixture"');
        reply(response, 200, {retained: true});
      } else if (request.method === 'PATCH' && request.url === '/credential-return') {
        if (text === 'redirected') {
          response.writeHead(302, {location: '/credential-return-redirect'}).end();
        } else if (text === 'rejected') {
          reply(response, 403, {refused: true});
        } else if (text === 'stopped') {
          response.destroy();
        } else if (text === 'admitted' || text === 'withheld' || text === 'revoked') {
          response.setHeader('etag', '"fixture"');
          reply(response, 200, {retained: true});
        } else {
          reply(response, 422, {refused: true});
        }
      } else {
        reply(response, 404, {refused: true});
      }
      return;
    }
    if (allowLocalEffectRejection && request.method === 'POST' &&
        request.url === '/fixture/native-local-effect-rejection') {
      if (!control || request.headers['content-type'] !== 'application/json') {
        reply(response, 403, {refused: true}); return;
      }
      try {
        // Sign this actual original Checkpoint independently. Native/common
        // Resolution admission still checks its binding, authority and current.
        const rejected = nativeResolutionFixture(body.toString('utf8'),
          {decision: 'rejected'});
        localEffectRejections++;
        reply(response, 200, rejected);
      } catch {reply(response, 422, {refused: true});}
      return;
    }
    if (request.url === '/services/data/v66.0/sobjects/ActQL_Test_Record__c/' &&
        request.method === 'POST' && allowEffectCreate) {
      if (!control || request.headers['content-type'] !== 'application/json') {
        reply(response, 403, {refused: true}); return;
      }
      if (body.toString('utf8') !== '{"Count__c":3}') {
        reply(response, 422, {refused: true}); return;
      }
      effectTargetWrites++;
      // Independent Provider-created identity. Never derive an approval,
      // Ledger terminal or Result receipt from this fixture response.
      effectCreatedValues.push({Id: '001000000000001AAA', Count__c: 3});
      reply(response, 201, {id: '001000000000001AAA', success: true, errors: []});
      return;
    }
    if (request.url === '/services/data/v66.0/sobjects/ActQL_Test_Record__c/001000000000001') {
      if (allowEffectWrite && control && request.method === 'PATCH') {
        if (body.toString('utf8') !== '{"Count__c":3}') {
          reply(response, 422, {refused: true}); return;
        }
        effectTargetWrites++;
        effectTargetValue = 3;
        response.writeHead(204); response.end(); return;
      }
      if (request.method !== 'GET') effectTargetWrites++;
      if (!control || request.method !== 'GET') {
        reply(response, 403, {refused: true}); return;
      }
      effectTargetReads++;
      // Independent physical fixture state, never copied from the proposal.
      reply(response, 200, {Id: '001000000000001AAA', Count__c: effectTargetValue}); return;
    }
    switch (`${request.method} ${request.url}`) {
      case 'GET /bearer/current': {
        const authorized = authorization === 'Bearer native-secret';
        reply(response, authorized ? 200 : 403, {authorized});
        return;
      }
      case 'POST /bearer/probe':
        probes += 1;
        if (authorization !== `Bearer ${expected}`) {
          reply(response, 401, {authorized: false});
          return;
        }
        reply(response, 200, {authorized: true});
        return;
      case 'PUT /bearer/put':
        probes += 1;
        if (authorization !== `Bearer ${expected}`) {
          reply(response, 401, {authorized: false});
          return;
        }
        reply(response, 200, {stored: body.length});
        return;
      case 'POST /bearer/max':
        reply(response, authorization === `Bearer ${maxToken}` ? 200 : 401,
          {max: true});
        return;
      case 'POST /bearer/projected-probe':
        probes += 1;
        reply(response, authorization === `Bearer ${maxProjectedToken}` ? 200 : 401,
          {projected: true});
        return;
      case 'POST /bearer/redirect':
        response.writeHead(307, {location: `${foreignOrigin}/landing`});
        response.end();
        return;
      case 'POST /bearer/rotate-to-b':
        if (!control) break;
        await replaceAtomically(directory, 'rotating', `${tokenB}\n`, 0o600);
        expected = tokenB;
        reply(response, 200, {rotated: true});
        return;
      case 'POST /bearer/rotate-to-shared-mode':
        if (!control) break;
        await replaceAtomically(directory, 'rotating', 'bearer-token-c\n',
          0o644);
        expected = 'bearer-token-c';
        reply(response, 200, {rotated: true});
        return;
      case 'POST /bearer/probes':
        if (!control) break;
        reply(response, 200, {probes});
        return;
      default:
        break;
    }
    reply(response, control ? 404 : 403, {refused: true});
  });
  const origin = await listen(bearer, host);
  return {
    origin,
    foreignOrigin,
    directory,
    effectTargets() { return {reads: effectTargetReads, writes: effectTargetWrites}; },
    localEffectRejections() { return localEffectRejections; },
    assertCredentialReturnRequests() {
      const preparationPath = '/services/data/v61.0/sobjects/Account/001-original';
      assert.equal(credentialReturnRequests.length, 8,
        'Every original return case must execute without another request');
      assert.deepEqual(credentialReturnRequests.filter(request => request.path === preparationPath), [
        {method: 'GET', path: preparationPath, authorized: true, body: ''},
        {method: 'GET', path: preparationPath, authorized: true, body: ''},
      ]);
      assert.deepEqual(credentialReturnRequests.filter(request => request.path !== preparationPath),
        ['admitted', 'rejected', 'redirected', 'stopped', 'withheld', 'revoked'].map(body => ({
          method: 'PATCH', path: '/credential-return', authorized: true, body,
        })));
    },
    effectTargetValue() { return effectTargetValue; },
    effectCreatedValues() { return effectCreatedValues.map(value => ({...value})); },
    // Authorization header value expected by the mutual TLS server's
    // combined-authentication route.
    controlAuthorization: `Bearer ${controlToken}`,
    async close() {
      bearer.close();
      foreign.close();
      await Promise.all([once(bearer, 'close'), once(foreign, 'close')]);
    },
  };
}
