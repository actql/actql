// Keep the installed combined Host's Run and operation custody. Only the
// request/reply transport and the fixture's current connection can fail.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm} from 'node:fs/promises';
import {createServer} from 'node:http';
import {createServer as createTlsServer} from 'node:https';
import {registerHooks} from 'node:module';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {after} from 'node:test';
import {connect} from '../../packages/sdk/index.mjs';

const scratch = new URL('../../_build/client-cancel-tests/', import.meta.url).pathname;
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=actql-cancel-fixture', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'remote.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'remote.crt'));
setDefaultCACertificates([...getCACertificates('default'), tlsCertificate.toString('utf8')]);
after(() => rm(tlsRoot, {recursive: true, force: true}));

export const cid = digit => `sha256:${digit.repeat(64)}`;
const responseFixtureName = 'saved-request';
const principal = userInfo().username;
const keys = generateKeyPairSync('ed25519');
const reviewers = [{
  keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
  publicKey: keys.publicKey.export({type: 'spki', format: 'pem'}),
}];
const hostKey = {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})};
const fixtureAccount = JSON.stringify({version: 'actql-execution-account-config/0.1',
  account_id: 'public-cancellation-fixture', entries: [{
    entry_id: 'read-write', outcome: 'allow', principal: {all: true},
    connection: {all: true}, resource: {all: true},
    operation: {any_of: ['read', 'write']}, exclusions: [],
  }]});

// Wrap the original ingress constructor without connecting a second Host or
// changing any of its Journal, dispatch, or Run observation ports.
const fixtureKey = Symbol.for('actql.test.combined.cancellation.ingress');
const wrappers = new Map();
let boundary;
for (const [file, name, local] of [['in-process-client.mjs', 'createNodeInProcessClientHost', true],
  ['client-http.mjs', 'createClientHttpHandler', false]]) {
  const url = new URL(file, import.meta.url);
  const original = JSON.stringify(new URL('?cancellation-test-original', url).href);
  const script = `export * from ${original};
    import {${name} as original} from ${original};
    export const ${name} = (...args) => globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(fixtureKey))})](original, ${local}, args);`;
  wrappers.set(url.href, 'data:text/javascript,' + encodeURIComponent(script));
}
globalThis[fixtureKey] = (original, local, [options, ...args]) => {
  const fixture = boundary;
  if (!fixture) return original(options, ...args);
  const port = original({...options, authorizeConnection(input) {
    return fixture.authorized() && options.authorizeConnection(input);
  }, cancel(input) {
    fixture.cancelInvoked();
    return options.cancel(fixture.cancelAllowed() ? input :
      Object.freeze({...input, principalId: 'fixture-unauthorized-principal'}));
  }, cancelRequest(input) {
    fixture.cancelInvoked();
    return options.cancelRequest(input);
  }}, ...args);
  return local ? {...port, perform: (...request) => fixture.perform(port, request)} : port;
};
let heldHost;
function loadHeldHost() {
  // The in-flight cases still depend on a hold after the original reservation.
  if (heldHost === undefined) {
    const hook = registerHooks({resolve(specifier, context, next) {
      const resolved = next(specifier, context);
      const url = wrappers.get(resolved.url);
      return url === undefined ? resolved : {url, shortCircuit: true};
    }});
    heldHost = import('./embedded-local.mjs').finally(() => hook.deregister());
  }
  return heldHost;
}

export async function fixture(t, transport, loss, {physicalStart = false, terminal = false,
  reply = null, runId = 'saved-run', targetOperation = 'cancel', cancelResponseCache,
  transformCancelReply, transformRunReply, transformLookupReply} = {}) {
  const fixtureRoot = await mkdtemp(join(tmpdir(), 'actql-cancel-loss-'));
  const directory = terminal ? join(await realpath(fixtureRoot), 'host') : fixtureRoot;
  let database, host, server, client;
  const reached = Promise.withResolvers(), release = Promise.withResolvers();
  const cut = physicalStart ? 'physical_start_reserved' : 'dispatch_reserved';
  const installation = {directory, authorization: {accountConfiguration: fixtureAccount, reviewers, hostKey,
    async faultInjection(step) {
      if (terminal || step !== cut) return;
      reached.resolve();
      await release.promise;
    }}};
  t.after(async () => {
    release.resolve();
    await client?.close();
    if (server !== undefined) {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    }
    await host?.close();
    database?.close();
    await rm(fixtureRoot, {recursive: true, force: true});
  });
  let authorized = true, cancelAllowed = true, cancelCalls = 0, submits = 0, credentialFailure;
  const operations = [];
  // Existing capture faults still target the durable cancellation DTO, which
  // is now nested in the invocation-bound public result.
  const alterReply = value => transformCancelReply !== undefined
    ? {...value, cancellation: transformCancelReply(value.cancellation)} : cancelResponseCache !== undefined
    ? Object.assign(cancelResponseCache, value) : reply === 'foreign_ref'
    ? {...value, cancellation: {...value.cancellation,
      ref: {...value.cancellation.ref, runDefinitionCid: cid('f')}}}
    : reply === 'malformed' ? {}
    : reply === 'response_object' ? new Response('{}') : value;
  let pendingLoss = loss;
  let setup = true;
  const phaseFor = operation => {
    if (setup && operation !== 'connect') return;
    operations.push(operation);
    if (operation === 'submit-intent') submits++;
    if (operation !== targetOperation) return;
    const phase = pendingLoss;
    pendingLoss = undefined;
    return phase;
  };
  const opening = {
    authorized: () => authorized, cancelAllowed: () => cancelAllowed,
    cancelInvoked: () => {cancelCalls++;},
    async perform(port, input) {
      const operation = input[0];
      const phase = phaseFor(operation);
      if (phase === 'before-dispatch') throw new Error('LostCancelTransport');
      const value = await port.perform(...input);
      if (phase === 'after-commit') throw new Error('LostCancelTransport');
      if (operation === targetOperation) return alterReply(value);
      if (operation === 'status' && transformRunReply && !setup) return transformRunReply(value);
      if (operation === 'lookup-request' && transformLookupReply) return transformLookupReply(value);
      return value;
    },
  };
  boundary = terminal ? undefined : opening;
  try {
    let openRemote;
    if (terminal) {
      const {adoptValuesHost} = await import('./fixtures/adopted-values-host.mjs');
      const accountPath = await adoptValuesHost(directory, {
        cancellation: true, configuredHttps: transport === 'https', resultNames: ['main'],
      });
      if (transport === 'in-process') {
        const {open} = await import('@actql/node');
        client = await open({stateDir: directory});
      } else {
        assert.equal(transport, 'https');
        const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
        const account = await readFile(accountPath);
        openRemote = () => openInstalledRemoteHttpHost({directory,
          authenticate: header => header === 'Bearer test-token' ? 'operator' : undefined, authorization: {
            principal: 'operator', connection: 'cli', realization: 'source-free-values',
            currentAccount: subject => authorized && subject === 'operator' ? account : undefined,
          }});
      }
    } else {
      const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await loadHeldHost();
      if (transport === 'in-process') {
        client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
      } else {
        openRemote = () => openInstalledRemoteHttpHost({...installation,
          authenticate: () => principal, loopbackHttp: transport === 'http',
          workspaceId: transport === 'http' ? 'local' : undefined});
      }
    }
    if (openRemote !== undefined) {
      host = await openRemote();
      const serve = (request, response) => {
        const operation = request.url.split('/').at(-1);
        const phase = phaseFor(operation);
        if (phase === 'before-dispatch') {
          request.resume();
          response.destroy();
          return;
        }
        const transform = operation === targetOperation &&
          (reply !== null || cancelResponseCache !== undefined || transformCancelReply !== undefined)
          ? alterReply : operation === 'status' && !setup ? transformRunReply
          : operation === 'lookup-request' ? transformLookupReply : undefined;
        if (phase === 'after-commit' || transform !== undefined) {
          const end = response.end;
          response.end = function(data, ...args) {
            if (response.statusCode !== 200) return end.call(this, data, ...args);
            if (phase === 'after-commit') {
              response.destroy();
              return response;
            }
            return end.call(this, JSON.stringify(transform(JSON.parse(data.toString()))), ...args);
          };
        }
        void host.handler(request, response);
      };
      server = transport === 'https'
        ? createTlsServer({key: tlsKey, cert: tlsCertificate}, serve) : createServer(serve);
      await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
      const token = async () => { if (credentialFailure) throw credentialFailure; return 'test-token'; };
      const port = server.address().port;
      client = transport === 'http' ? await connect(`actql://127.0.0.1:${port}/local?transport=http`, {token})
        : await connect({mode: 'remote', endpoint: `https://127.0.0.1:${port}/`, token});
    }
  } finally {
    boundary = undefined;
  }
  const source = terminal ? 'SELECT 1 / 0 AS answer' : `SELECT '${runId}' AS answer`;
  const initial = await client.startSource(source, {format: 'sql', requestId: responseFixtureName});
  const signal = AbortSignal.timeout(15_000);
  if (terminal) {
    assert.equal((await initial.wait({signal})).status, 'failed');
  } else {
    await Promise.race([reached.promise, delay(15_000, false, {ref: false})]).then(value => {
      assert.notEqual(value, false, `physical fault boundary ${cut} was not entered`);
    });
  }
  const initialState = await initial.status();
  setup = false;
  const execution = await client.attach(initial.ref);
  database = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  const original = database.prepare(`SELECT CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace = 'client_runs'`).get();
  const requestId = JSON.parse(JSON.parse(original.body).request).caller_request_id;
  const stored = () => database.prepare(`SELECT revision, CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace = 'client_runs'`).all()
    .map(row => {
      const original = JSON.parse(row.body);
      return {revision: Number(original.cancellation_head?.observed_revision ?? row.revision),
      cancellation_requested: original.cancellation_head != null || original.cancellation_requested ? 1 : 0,
      physical_start_reserved: original.physical_start_claimed ? 1 : 0,
      physical_close_confirmed: original.physical_close_confirmed ? 1 : 0};
    });
  const before = stored();
  assert.equal(before.length, 1);
  assert.equal(before[0].cancellation_requested, 0);
  assert.equal(before[0].physical_start_reserved, physicalStart ? 1 : 0);
  let cancelSequence = 0, lastCancellationOptions;
  return {client, execution, before, stored, operations, runId: initialState.run_id,
    scopeRef: client.profile.scopeRef, requestId,
    cancelOptions() {
      lastCancellationOptions = {cancelId: `fixture-cancel-${++cancelSequence}`,
        expectedRevision: stored()[0].revision, attemptId: `fixture-attempt-${cancelSequence}`};
      return lastCancellationOptions;
    },
    cancellationRef: () => ({...execution.ref, cancelId: lastCancellationOptions.cancelId,
      expectedRevision: lastCancellationOptions.expectedRevision}),
    counts: () => ({cancelCalls, submits}),
    authorize: value => { authorized = value; },
    authorizeCancel: value => { cancelAllowed = value; },
    rejectCredentials: value => { credentialFailure = value; }};
}

