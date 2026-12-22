import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {createHash, X509Certificate} from 'node:crypto';
import {createServer as createHttpsServer, request as httpsRequest} from 'node:https';
import {once} from 'node:events';
import {createServer as createTcpServer} from 'node:net';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {promisify} from 'node:util';
import * as moon from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {openSqliteDispatchJournal} from
  '../site-node/sqlite-dispatch-journal.mjs';
import * as coordinatorCore from '../../packages/coordinator-core/index.mjs';
import {residentCoordinator} from '../../scripts/fixtures/resident-coordinator.mjs';
import {
  bindPlacedFileGatewayDelivery,
  initializeAdoptedPlacedFileSite,
  outboundSiteCertificateFingerprint,
  startAdoptedHttpsOutboundSiteGateway,
  startHttpsOutboundSiteGateway,
} from './outbound-site-gateway.mjs';
const cid = digit => `sha256:${digit.repeat(64)}`;
const physicalCid = value =>
  `sha256:${createHash('sha256').update(value).digest('hex')}`;
const runtime = runtimeCore(moon);
const control = runtime.remoteSiteControl;
const transferControl = runtime.remoteTransferControl;
const scratch = fileURLToPath(new URL('../../../actql-test-runs/', import.meta.url));

function openssl(root, ...arguments_) {
  execFileSync('openssl', arguments_, {
    cwd: root, stdio: ['ignore', 'pipe', 'pipe'],
  });
}

function issue(root, name, subject, extension) {
  openssl(root, 'genrsa', '-out', `${name}.key`, '2048');
  openssl(
    root,
    'req',
    '-new',
    '-key', `${name}.key`,
    '-out', `${name}.csr`,
    '-subj', subject,
  );
  openssl(
    root,
    'x509',
    '-req',
    '-in', `${name}.csr`,
    '-CA', 'ca.crt',
    '-CAkey', 'ca.key',
    '-CAcreateserial',
    '-out', `${name}.crt`,
    '-days', '1',
    ...(extension === undefined ? [] : ['-extfile', extension]),
  );
}

async function certificates(root) {
  openssl(root, 'genrsa', '-out', 'ca.key', '2048');
  openssl(
    root,
    'req',
    '-x509',
    '-new',
    '-key', 'ca.key',
    '-out', 'ca.crt',
    '-subj', '/CN=ActQL Outbound Test CA',
    '-days', '1',
  );
  await writeFile(
    join(root, 'server.ext'),
    'subjectAltName=DNS:localhost,IP:127.0.0.1\n' +
      'extendedKeyUsage=serverAuth\n',
  );
  await writeFile(
    join(root, 'client.ext'),
    'extendedKeyUsage=clientAuth\n',
  );
  issue(root, 'server', '/CN=localhost', 'server.ext');
  issue(root, 'site', '/CN=site-a', 'client.ext');
  issue(root, 'foreign', '/CN=foreign-site', 'client.ext');
  const read = name => readFile(join(root, name));
  const siteCertificate = await read('site.crt');
  return Object.freeze({
    ca: await read('ca.crt'),
    serverKey: await read('server.key'),
    serverCertificate: await read('server.crt'),
    siteKey: await read('site.key'),
    siteCertificate,
    siteFingerprint: new X509Certificate(siteCertificate).fingerprint256,
    foreignKey: await read('foreign.key'),
    foreignCertificate: await read('foreign.crt'),
  });
}

function post(origin, path, material, body = '{}', extraHeaders = {}, signal) {
  const bytes = Buffer.from(body, 'utf8');
  return new Promise((resolve, reject) => {
    const request = httpsRequest(new URL(path, origin), {
      method: 'POST',
      ca: material.ca,
      cert: material.cert,
      key: material.key,
      servername: 'localhost',
      minVersion: 'TLSv1.3',
      signal,
      headers: {
        'content-type': 'application/json',
        'content-length': String(bytes.byteLength),
        ...extraHeaders,
      },
    }, response => {
      const chunks = [];
      response.on('data', chunk => chunks.push(chunk));
      response.on('error', reject);
      response.on('end', () => resolve(Object.freeze({
        status: response.statusCode,
        body: Buffer.concat(chunks).toString('utf8'),
      })));
    });
    request.on('error', reject);
    request.end(bytes);
  });
}

async function postFromSiteProcess(root, origin, path, peer, body = '{}') {
  const {stdout} = await promisify(execFile)(process.execPath, [
    '--input-type=module', '--eval', `
      import {readFileSync} from 'node:fs';
      import {request} from 'node:https';
      const [url, peer, body] = process.argv.slice(1);
      const response = request(url, {
        method: 'POST',
        ca: readFileSync('ca.crt'),
        cert: readFileSync(peer + '.crt'),
        key: readFileSync(peer + '.key'),
        minVersion: 'TLSv1.3',
        headers: {'content-type': 'application/json', 'content-length': Buffer.byteLength(body)},
      }, async message => {
        const chunks = [];
        for await (const chunk of message) chunks.push(chunk);
        console.log(JSON.stringify({
          pid: process.pid, status: message.statusCode,
          body: Buffer.concat(chunks).toString('utf8'),
        }));
      });
      response.end(body);
    `, new URL(path, origin).href, peer, body,
  ], {cwd: root});
  const result = JSON.parse(stdout);
  assert.notEqual(result.pid, process.pid);
  return result;
}

function postWithLostAck(origin, path, material, body) {
  return new Promise((resolve, reject) => {
    const request = httpsRequest(new URL(path, origin), {
      method: 'POST', ca: material.ca, cert: material.cert, key: material.key,
      servername: 'localhost', minVersion: 'TLSv1.3',
      headers: {'content-type': 'application/json',
        'content-length': Buffer.byteLength(body)},
    }, response => {
      assert.equal(response.statusCode, 200);
      // Lose the ACK body on the actual client stream after the server's
      // admission commit, rather than merely pretending an inspected ACK failed.
      response.on('error', reject);
      response.destroy(Object.assign(new Error('ACK_LOST'), {code: 'ACK_LOST'}));
    });
    request.on('error', reject);
    request.end(body);
  });
}

test('retained-input transport requires every admission and custody hook', async () => {
  const names = ['retainedInputIntentFacts', 'retainedInputPlanEnvelope',
    'admitRetainedInputPlan', 'retainedInputPlanFacts',
    'retainedInputTransferEnvelope', 'admitRetainedInputResult'];
  const owner = Object.fromEntries(names.map(name => [name, () => {}]));
  const options = {key: Buffer.from('unused'), cert: Buffer.from('unused'),
    ca: Buffer.from('unused'), bearerAuthorities: new Map([
      [physicalCid('test-token').slice(7), {siteKey: 'site-a', siteGeneration: 1}]]),
    control, retainedInput: owner, receiveRetainedInput: async () => {}};
  for (const name of names) {
    const incomplete = {...owner};
    delete incomplete[name];
    await assert.rejects(startHttpsOutboundSiteGateway({...options, retainedInput: incomplete}),
      {code: 'InvalidOutboundSiteGatewayConfiguration'});
  }
  await assert.rejects(startHttpsOutboundSiteGateway({...options, receiveRetainedInput: undefined}),
    {code: 'InvalidOutboundSiteGatewayConfiguration'});
});

test('retained-input transport keeps its obligation across stale status and custody failure',
  {timeout: 30_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-retained-custody-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const request = dispatch({dispatchId: 'retained-custody'});
    const identity = control.identity(request);
    // Transport fault isolation: this injected admission port is deliberately
    // not protocol/Native execution evidence. The actual owner and Native
    // process are exercised by test-native-resident-site's retained case.
    const intent = Object.freeze({wire: 'intent'});
    const envelope = '{"test":"retained-plan-envelope"}';
    const report = '{"test":"retained-plan-report"}';
    const admitted = Object.freeze({plan: 'admitted'});
    const retainedInput = {
      retainedInputIntentFacts: () => ({wire: JSON.stringify({dispatch_request_cid: identity})}),
      retainedInputPlanEnvelope: () => envelope,
      admitRetainedInputPlan: (_intent, saved) => {
        assert.equal(saved.wire, report);
        assert.equal(saved.cid, physicalCid(report));
        return admitted;
      },
      retainedInputPlanFacts: () => ({wire: JSON.stringify({dispatch_request_cid: identity})}),
      retainedInputTransferEnvelope: () => { throw new Error('unused'); },
      admitRetainedInputResult: () => { throw new Error('unused'); },
    };
    let custodyCalls = 0;
    let ordinaryObservations = 0;
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]), control, retainedInput,
      receiveRetainedInput: async value => {
        assert.equal(value.admitted, admitted);
        assert.equal(value.operation, 'retained-plan');
        if (++custodyCalls === 1) throw new Error('custody unconfirmed');
      },
      receiveObservation: async value => {
        control.admitResponseJson(value.body, request, false);
        ordinaryObservations++;
        return Object.freeze({});
      },
    });
    t.after(() => gateway.close());
    const controller = new AbortController();
    t.after(() => controller.abort());
    const planned = gateway.retainedPlan({dispatch: request, intent,
      current: {}, limits: {}, signal: controller.signal});
    planned.catch(() => {});
    const path = '/v1/sites/site-a/generations/1/outbound';
    const tls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    const site = runtime.siteControl.create({key: 'site-a', generation: 1,
      runtimeRevision: cid('a'), maxConcurrentOperations: 4, maxConcurrentTransfers: 4,
      maxRetainedBytes: 1_048_576n, maxExecutionBytes: 1_048_576n});
    const journal = control.createJournal(site);
    const siteStore = openSqliteDispatchJournal(join(root, 'site'), {
      siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a'),
    });
    t.after(() => siteStore.close());
    const accepted = siteStore.accept(control.prepareAdmission(journal, request), request, control);
    const stale = control.replyJson(accepted);
    assert.equal((await post(gateway.origin, `${path}/observations`, tls, stale)).status, 200);
    assert.equal(custodyCalls, 0);
    assert.equal(gateway.pending(), 1);
    assert.equal((await post(gateway.origin, `${path}/poll`, tls)).body, envelope);
    assert.equal((await post(gateway.origin, `${path}/observations`, tls, stale)).status, 200);
    assert.equal(ordinaryObservations, 2);
    assert.equal(gateway.pending(), 1);
    assert.equal((await post(gateway.origin, `${path}/observations`, tls, report)).status, 503);
    assert.equal(gateway.pending(), 1);
    assert.equal((await post(gateway.origin, `${path}/poll`, tls)).body, envelope);
    assert.equal((await post(gateway.origin, `${path}/observations`, tls, report)).status, 200);
    assert.equal(await planned, admitted);
    assert.equal(custodyCalls, 2);
    assert.equal(gateway.pending(), 0);
  });

test('placed output offers once and acknowledges only through the original owner',
  {timeout: 30_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-placed-output-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const reserved = createTcpServer().listen(0, '127.0.0.1');
    await once(reserved, 'listening');
    const returnOrigin = `https://127.0.0.1:${reserved.address().port}`;
    await new Promise(resolve => reserved.close(resolve));
    const request = dispatch({dispatchId: 'placed-output'});
    const planEnvelope = '{"kind":"plan-poll"}';
    const outputEnvelope = '{"kind":"output-poll"}';
    const planWire = '{"kind":"plan"}';
    const reportWire = '{"kind":"report"}';
    const ackWire = '{"kind":"durable-ack"}';
    const intent = {};
    const subject = {};
    const plan = {};
    const payloadRequest = {};
    const transferRequest = {};
    const report = {};
    // These ports isolate transport lifetime. MoonBit verifies the actual
    // output contracts and durable Coordinator state in its own tests.
    const outputControl = {...control,
      managedOutputSubjectIdentity: () => 'subject',
      pollOutputPlanJson: () => assert.fail('the owner has already prepared the plan poll'),
      admitPollOutputPlan: wire => {assert.equal(wire, planEnvelope); return intent;},
      admitOutputPlan: wire => {assert.equal(wire, planWire); return plan;},
      outputPlanPayloadRequest: value => {assert.equal(value, plan); return payloadRequest;},
      outputPlanTransferRequest: value => {assert.equal(value, plan); return transferRequest;},
      pollOutputJson: () => assert.fail('the owner supplied the claimed Output poll'),
      pollOutputRequest: value => {assert.equal(value, intent); return request;},
      admitPollOutput: wire => {assert.equal(wire, outputEnvelope); return intent;},
      outputExpectedIdentity: () => ['payload', 'transfer'],
      admitOutputResult: wire => {assert.equal(wire, reportWire); return report;},
      outputResultProjection: value => {
        assert.equal(value, report);
        return ['result', 'payload', 'digest', 'transfer', '2'];
      },
      admitOutputReportReply: (wire, result) => wire === ackWire && result === report,
    };
    const returnPath = '/v1/sites/publication-a/generations/3/transfers';
    let gateway;
    let close;
    let closes = 0;
    let delivery;
    let receivedBytes = 0;
    let borrowed;
    const abi = {
      async clientInitializeInstalledFileSite(_, _fingerprint, open, retire) {
        close = retire;
        const opened = await open({
          key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
          peers: [{fingerprint: material.siteFingerprint, site_key: 'site-a', site_generation: 1}],
          output: {origin: returnOrigin, route: 'direct',
            source_site_key: 'site-a', source_site_generation: 1,
            destination_site_key: 'publication-a', destination_site_generation: 3},
        });
        delivery = opened.transport;
        return {$tag: 1, _0: true};
      },
      clientBorrowPlacedDirectBody(original, transferCid, siteKey, generation, verb, path,
        _requestCid, _manifestCid, _observe, observationOnly) {
        assert.equal(original, plan);
        assert.deepEqual([transferCid, siteKey, generation, verb], ['transfer', 'site-a', 1, 'POST']);
        if (path !== returnPath || observationOnly) return {$tag: 0, _0: 404};
        borrowed?.();
        return {$tag: 1, _0: {
          exact_bytes: 3,
          receive(body) {
            assert.deepEqual(body, Buffer.from('abc'));
            receivedBytes += body.byteLength;
            return {status: 200, body};
          },
        }};
      },
    };
    assert.equal(await initializeAdoptedPlacedFileSite(abi, {}, {
      control: outputControl, idlePollMilliseconds: 10,
    }, {
      prepare(opened, output) {
        assert.equal(output.origin, returnOrigin);
        gateway = opened;
        return {synchronous: undefined};
      },
      close() { return ++closes > 1; },
    }), true);
    t.after(async () => { if (!await close()) await close(); });
    const postReturn = (peer, body) => postFromSiteProcess(root, returnOrigin, returnPath, peer, body);
    const controller = new AbortController();
    t.after(() => controller.abort());
    const path = '/v1/sites/site-a/generations/1/outbound';
    const poll = () => postFromSiteProcess(root, gateway.origin, `${path}/poll`, 'site');
    const postReport = (wire, peer = 'site') =>
      postFromSiteProcess(root, gateway.origin, `${path}/observations`, peer, wire);
    let attempts = 0;
    const confirmedPlan = delivery.planOutput({dispatch: request, intent, subject,
      envelope: planEnvelope, max_chunks: 1, max_manifest_bytes: 4096, max_referenced_bytes: 1n,
      admit(wire) {
        assert.equal(wire, planWire);
        return ++attempts === 1 ? {$tag: 0, _0: new Error('unknown write')} : {$tag: 1, _0: plan};
      },
    }, controller.signal);
    confirmedPlan.catch(() => {});
    assert.equal((await poll()).body, planEnvelope);
    assert.equal((await postReport(planWire)).status, 503);
    assert.equal((await postReport(planWire, 'foreign')).status, 404);
    assert.equal((await postReport(planWire)).status, 200);
    assert.equal(await confirmedPlan, plan);
    assert.equal(attempts, 2);

    let commits = 0;
    const receipt = Object.freeze({wire: ackWire});
    const options = {dispatch: request, intent, payload_request: payloadRequest, transfer_request: transferRequest,
      envelope: outputEnvelope, direct: true, delivery: plan, observe_only: false,
      admit(wire) {
        assert.equal(wire, reportWire);
        return ++commits === 1 ? {$tag: 0, _0: new Error('unconfirmed store seal')} : {$tag: 1, _0: receipt};
      },
    };
    const received = delivery.reportOutput(options, controller.signal);
    received.catch(() => {});
    assert.equal((await postReturn('site', 'abc')).status, 404);
    assert.equal((await poll()).body, outputEnvelope);
    assert.equal((await postReturn('foreign', 'abc')).status, 404);
    assert.equal((await postReturn('site', 'abcd')).status, 409);
    assert.equal(receivedBytes, 0);
    assert.equal((await postReturn('site', 'abc')).body, 'abc');
    assert.equal(receivedBytes, 3);
    assert.equal((await poll()).status, 204);
    assert.equal((await postReport(reportWire)).status, 503);
    assert.equal((await poll()).status, 204);
    assert.equal((await postReport(reportWire)).body, ackWire);
    assert.equal(await received, receipt);

    assert.equal((await postReturn('site', 'abc')).status, 404);
    const recovery = delivery.reportOutput({...options, observe_only: true}, controller.signal);
    recovery.catch(() => {});
    assert.equal((await poll()).status, 204);
    assert.equal((await postReturn('site', 'abc')).status, 404);
    assert.equal((await postReport(reportWire)).body, ackWire);
    assert.equal(await recovery, receipt);
    assert.equal(commits, 3);

    const stopped = new AbortController();
    const abandoned = delivery.reportOutput(options, stopped.signal);
    abandoned.catch(() => {});
    assert.equal((await poll()).body, outputEnvelope);
    const bodyBorrowed = new Promise(resolve => { borrowed = resolve; });
    const split = httpsRequest(new URL(returnPath, returnOrigin), {
      method: 'POST', ca: material.ca, cert: material.siteCertificate, key: material.siteKey,
      headers: {'content-length': '3'},
    });
    const completed = new Promise((resolve, reject) => {
      split.once('error', reject);
      split.once('response', response => {
        response.resume();
        response.once('end', () => resolve(response.statusCode));
      });
    });
    t.after(() => split.destroy());
    split.write('a');
    await bodyBorrowed;
    stopped.abort();
    split.end('bc');
    assert.equal(await completed, 404);
    assert.equal(receivedBytes, 3);
    assert.equal(await close(), false);
    assert.equal((await poll()).status, 204);
    assert.equal((await postReturn('site', 'abc')).status, 404);
    assert.equal(await close(), true);
    const tls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    await assert.rejects(post(returnOrigin, returnPath, tls, 'abc'), {code: 'ECONNREFUSED'});
    await assert.rejects(post(gateway.origin, `${path}/poll`, tls), {code: 'ECONNREFUSED'});
  });

test('placed startup lends the adopted Direct TLS exchange and Site admission to its common owner', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'outbound-placed-input-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const material = await certificates(root);
  const server = createHttpsServer({
    key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
    requestCert: true, rejectUnauthorized: true, minVersion: 'TLSv1.3',
  }, (request, response) => {
    assert.equal(request.socket.getPeerCertificate().fingerprint256, material.siteFingerprint);
    assert.equal(request.url, '/receipt');
    response.writeHead(409).end(Buffer.from([0, 255]));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve, reject) =>
    server.close(error => error ? reject(error) : resolve())));
  const origin = `https://127.0.0.1:${server.address().port}`;
  const original = {};
  const ports = {};
  const openBundleJournal = () => assert.fail('this fixture lends only TLS');
  let close;
  let gateway;
  const abi = {
    async clientInitializeInstalledFileSite(host, fingerprint, open, retire, openExisting) {
      assert.equal(host, original);
      assert.equal(openExisting, openBundleJournal);
      close = retire;
      const exposed = await open({
        key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
        peers: [{fingerprint: material.siteFingerprint, site_key: 'site-a', site_generation: 1}],
        output: {route: 'store'},
        input: {origin, key: material.siteKey, cert: material.siteCertificate, ca: material.ca,
          peer_fingerprint: fingerprint(material.serverCertificate.toString())},
      });
      const response = await exposed.exchangeInput({
        url: origin + '/receipt', method: 'GET', headers: [], body: new Uint8Array(),
      });
      assert.deepEqual(response, {status: 409, body: Buffer.from([0, 255])});
      const {observeSiteAdmission} = exposed.transport;
      const envelope = '{"query":"startup admission"}';
      const requestCid = physicalCid(envelope);
      const observation = JSON.stringify({request_cid: requestCid, accepting: true});
      const observed = observeSiteAdmission('site-a', 1, requestCid, envelope, 1000,
        body => body === observation);
      const site = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
      const path = '/v1/sites/site-a/generations/1/outbound';
      assert.equal((await post(gateway.origin, path + '/poll', site)).body, envelope);
      assert.equal((await post(gateway.origin, path + '/observations', site, observation,
        {'actql-site-admission-request': requestCid})).status, 200);
      assert.equal(await observed, true);
      return {$tag: 1, _0: true};
    },
  };
  t.after(() => close());
  assert.equal(await initializeAdoptedPlacedFileSite(abi, original, {control, idlePollMilliseconds: 3000}, {
    prepare(opened) { gateway = opened; return ports; },
    close() { return true; },
  }, openBundleJournal), true);
});

test('an occupied adopted Direct return refuses startup and retains the original cleanup',
  {timeout: 30_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-placed-startup-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const reserved = createTcpServer().listen(0, '127.0.0.1');
    await once(reserved, 'listening');
    t.after(() => new Promise(resolve => reserved.close(resolve)));
    const original = {};
    const output = Object.freeze({
      origin: `https://127.0.0.1:${reserved.address().port}`, route: 'direct',
      source_site_key: 'site-a', source_site_generation: 1,
      destination_site_key: 'publication-a', destination_site_generation: 3,
    });
    let listener;
    let close;
    let closes = 0;
    const abi = {
      clientBorrowPlacedDirectBody() {
        assert.fail('no output waiter has lent a body');
      },
      async clientInitializeInstalledFileSite(host, fingerprint, open, retire) {
        assert.equal(host, original);
        close = retire;
        try {
          await open({key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
            peers: [{fingerprint: fingerprint(material.siteCertificate.toString()),
              site_key: 'site-a', site_generation: 1}], output});
          assert.fail('the physical port must refuse startup');
        } catch (issue) {
          assert.equal(issue.code, 'EADDRINUSE');
          return {$tag: 0, _0: new Error('Host Listener open refused')};
        }
      },
    };
    await assert.rejects(initializeAdoptedPlacedFileSite(abi, original, {control, idlePollMilliseconds: 10}, {
      prepare(gateway, adoptedOutput) {
        assert.equal(adoptedOutput, output);
        listener = gateway;
        return {synchronous: undefined};
      },
      close() { return ++closes > 1; },
    }), {code: 'EADDRINUSE'});
    t.after(() => listener.close());
    const path = '/v1/sites/site-a/generations/1/outbound/poll';
    assert.equal(await close(), false);
    assert.equal((await postFromSiteProcess(root, listener.origin, path, 'site')).status, 204);
    assert.equal(await close(), true);
    assert.equal(await close(), true);
    assert.equal(closes, 2);
    await assert.rejects(post(listener.origin, path, {ca: material.ca,
      cert: material.siteCertificate, key: material.siteKey}), {code: 'ECONNREFUSED'});
  });

function commonDispatch(request) {
  return coordinatorCore.admitDispatchJson(control.requestJson(request), control.identity(request));
}

function dispatch(overrides = {}) {
  return control.prepare({
    coordinatorAuthority: 'coordinator-a',
    runDefinitionCid: cid('0'),
    taskKey: 'task-a',
    taskAttempt: 1,
    dispatchId: 'dispatch-outbound-a',
    siteKey: 'site-a',
    siteGeneration: 1,
    runtimeBundleCid: cid('a'),
    connectorRegistration: 'local',
    connectorRevision: 'local/1',
    strategyRevision: 'strategy/1',
    inputBindingCid:
      'sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a',
    obligationsCid: cid('2'),
    budgetCid: cid('3'),
    evidenceIssuerCapabilityCid: cid('b'),
    grantCid: cid('4'),
    ...overrides,
  });
}

test('outbound gateway dispatches without an inbound Site listener',
  async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-gateway-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const certificates_ = await certificates(root);
    const fingerprint = outboundSiteCertificateFingerprint(certificates_.siteCertificate.toString());
    assert.equal(fingerprint, certificates_.siteFingerprint);
    assert.equal(outboundSiteCertificateFingerprint('invalid certificate'), '');
    const reserved = createTcpServer();
    await new Promise((resolve, reject) => {
      reserved.once('error', reject);
      reserved.listen(0, '127.0.0.1', resolve);
    });
    t.after(() => reserved.listening && new Promise(resolve => reserved.close(resolve)));
    const port = reserved.address().port;
    const start = () => startAdoptedHttpsOutboundSiteGateway({
      host: '127.0.0.1', port,
      key: certificates_.serverKey.toString(),
      cert: certificates_.serverCertificate.toString(),
      ca: certificates_.ca.toString(),
      peers: [{fingerprint, site_key: 'site-a', site_generation: 1}],
    }, {control, port: 0});
    await assert.rejects(start(), {code: 'EADDRINUSE'});
    await new Promise(resolve => reserved.close(resolve));
    const gateway = await start();
    assert.equal(gateway.port, port);
    t.after(() => gateway.close());
    const request = dispatch();
    const completion = gateway.dispatch({dispatch: request, inputBindingBody: '{}'});
    for (let turn = 0; turn < 100 && gateway.pending() === 0; turn++) {
      await new Promise(resolve => setImmediate(resolve));
    }
    assert.equal(gateway.pending(), 1);
    const path = '/v1/sites/site-a/generations/1/outbound';
    const siteMaterial = {
      ca: certificates_.ca,
      cert: certificates_.siteCertificate,
      key: certificates_.siteKey,
    };
    const physicalPoll = (peer, generation = 1) => {
      const poll = `/v1/sites/site-a/generations/${generation}/outbound/poll`;
      return postFromSiteProcess(root, gateway.origin, poll, peer);
    };
    const refused = await physicalPoll('foreign');
    assert.equal(refused.status, 404);
    const stale = await physicalPoll('site', 2);
    assert.equal(stale.status, 404);
    assert.equal(gateway.pending(), 1);
    const polled = await physicalPoll('site');
    assert.equal(polled.status, 200);
    const envelope = control.admitPollDispatch(polled.body);
    const received = control.pollDispatchRequest(envelope);
    assert.equal(control.identity(received), control.identity(request));
    assert.equal(control.pollDispatchBindingBody(envelope), '{}');
    const altered = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      '{"dispatch_request_cid":"sha256:' + 'f'.repeat(64) + '"}',
    );
    assert.equal(altered.status, 404);
    assert.equal(gateway.pending(), 1);

    const site = runtime.siteControl.create({
      key: 'site-a',
      generation: 1,
      runtimeRevision: cid('a'),
      maxConcurrentOperations: 4,
      maxConcurrentTransfers: 4,
      maxRetainedBytes: 1_048_576n,
      maxExecutionBytes: 1_048_576n,
    });
    const siteJournal = control.createJournal(site);
    const siteStore = openSqliteDispatchJournal(join(root, 'site'), {
      siteKey: 'site-a',
      siteGeneration: 1,
      runtimeRevision: cid('a'),
    });
    t.after(() => siteStore.close());
    let siteAcceptCount = 0;
    siteAcceptCount++;
    const record = siteStore.accept(
      control.prepareAdmission(siteJournal, received),
      received,
      control,
    );
    const observed = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.replyJson(record),
    );
    assert.equal(observed.status, 200);
    assert.equal(gateway.pending(), 1);
    siteStore.advance(control.prepareProvisioning(
      record,
      control.registerExecutionCapability(Object.freeze({
        site,
        runtimeBundleCid: cid('a'),
        connectorRegistration: 'local',
        connectorRevision: 'local/1',
        strategyRevision: 'strategy/1',
        operationCapabilityCid: cid('4'),
      })),
    ), record, control);
    siteStore.advance(control.prepareExecution(record), record, control);
    siteStore.advance(control.prepareSettled(record), record, control);
    const terminal = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.statusJson(record, undefined, undefined, undefined),
    );
    assert.equal(terminal.status, 200);
    const result = await completion;
    assert.equal(result.dispatchRequestCid, control.identity(request));
    assert.deepEqual(result.state, [3, 0, 0, 0, 0]);
    assert.equal(gateway.pending(), 0);
    assert.equal(siteStore.inspect(request, control)?.dispatch_request_cid, control.identity(request));

    const queryCompletion = gateway.query({dispatch: request});
    const queryPoll = await post(
      gateway.origin,
      `${path}/poll`,
      siteMaterial,
    );
    assert.equal(queryPoll.status, 200);
    const queryEnvelope = JSON.parse(queryPoll.body);
    assert.equal(queryEnvelope.version, 'actql-remote-poll-query/0.1');
    const queried = control.admitJson(
      queryEnvelope.request_json,
      queryEnvelope.dispatch_request_cid,
    );
    assert.equal(control.identity(queried), control.identity(request));
    const queryObservation = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.statusJson(record, undefined, undefined, undefined),
    );
    assert.equal(queryObservation.status, 200);
    const queryResult = await queryCompletion;
    assert.equal(queryResult.dispatchRequestCid, control.identity(request));
    assert.deepEqual(queryResult.state, [3, 0, 0, 0, 0]);
    assert.equal(siteAcceptCount, 1);
    assert.equal(gateway.pending(), 0);

    const terminalCompletion = gateway.query({dispatch: request});
    const terminalPoll = await post(
      gateway.origin,
      `${path}/poll`,
      siteMaterial,
    );
    assert.equal(terminalPoll.status, 200);
    assert.equal(
      JSON.parse(terminalPoll.body).version,
      'actql-remote-poll-query/0.1',
    );
    const terminalObservation = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.statusJson(record, undefined, undefined, undefined),
    );
    assert.equal(terminalObservation.status, 200);
    assert.deepEqual((await terminalCompletion).state, [3, 0, 0, 0, 0]);
    assert.equal(siteAcceptCount, 1);

    let releaseFinished = false;
    const releaseCompletion = gateway.release({dispatch: request}).then(value => {
      releaseFinished = true;
      return value;
    }, error => error);
    const releasePoll = await post(
      gateway.origin,
      `${path}/poll`,
      siteMaterial,
    );
    assert.equal(releasePoll.status, 200);
    assert.equal(
      JSON.parse(releasePoll.body).version,
      'actql-remote-poll-release/0.1',
    );
    // A later query has not been offered to the Site. The response to the
    // already-delivered release must still complete the release waiter first.
    let lateQueryFinished = false;
    const lateQuery = gateway.query({dispatch: request}).then(value => {
      lateQueryFinished = true;
      return value;
    }, error => error);
    siteStore.advance(control.prepareRelease(record), record, control);
    siteStore.advance(control.prepareReleased(record), record, control);
    const releaseObservation = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.statusJson(record, undefined, undefined, undefined),
    );
    assert.equal(releaseObservation.status, 200);
    // Waiters settle before the HTTP ACK; no sleep or timeout is needed to
    // distinguish an uncompleted release from the physical released state.
    assert.equal(releaseFinished, true);
    assert.equal(lateQueryFinished, false);
    assert.deepEqual((await releaseCompletion).state, [3, 0, 2, 0, 0]);
    assert.equal(siteAcceptCount, 1);
    assert.equal(gateway.pending(), 1);
    const lateQueryPoll = await post(gateway.origin, `${path}/poll`, siteMaterial);
    assert.equal(lateQueryPoll.status, 200);
    assert.equal(JSON.parse(lateQueryPoll.body).version,
      'actql-remote-poll-query/0.1');
    assert.equal((await post(gateway.origin, `${path}/observations`, siteMaterial,
      control.statusJson(record, undefined, undefined, undefined))).status, 200);
    assert.equal(lateQueryFinished, true);
    assert.deepEqual((await lateQuery).state, [3, 0, 2, 0, 0]);
    assert.equal(gateway.pending(), 0);

    const unseen = dispatch({
      dispatchId: 'dispatch-outbound-unseen',
      taskAttempt: 2,
    });
    const unseenCompletion = gateway.query({dispatch: unseen});
    const unseenResult = unseenCompletion.catch(error => error);
    const unseenPoll = await post(
      gateway.origin,
      `${path}/poll`,
      siteMaterial,
    );
    assert.equal(unseenPoll.status, 200);
    assert.equal(
      JSON.parse(unseenPoll.body).version,
      'actql-remote-poll-query/0.1',
    );
    const notSeen = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.pollNotSeenJson(unseen),
    );
    assert.equal(notSeen.status, 200);
    const unseenError = await unseenResult;
    assert.equal(unseenError.code, 'RemoteDispatchNotSeen');
    assert.equal(unseenError.notSeenBody, control.pollNotSeenJson(unseen));
    assert.equal(siteAcceptCount, 1);
    assert.equal(gateway.pending(), 0);

    const retransmitFirst = gateway.dispatch({
      dispatch: request,
      inputBindingBody: '{}',
    });
    const retransmitSecond = gateway.dispatch({
      dispatch: request,
      inputBindingBody: '{}',
    });
    assert.throws(
      () => gateway.dispatch({
        dispatch: request,
        inputBindingBody: '{"changed":true}',
      }),
      {code: 'OutboundDispatchBindingCollision'},
    );
    assert.equal(gateway.pending(), 1);
    const retransmitPoll = await post(
      gateway.origin,
      `${path}/poll`,
      siteMaterial,
    );
    const retransmitEnvelope = control.admitPollDispatch(
      retransmitPoll.body,
    );
    const retransmitRequest = control.pollDispatchRequest(
      retransmitEnvelope,
    );
    siteAcceptCount++;
    const retransmitRecord = siteStore.accept(
      control.prepareAdmission(siteJournal, retransmitRequest),
      retransmitRequest,
      control,
    );
    const retransmitObservation = await post(
      gateway.origin,
      `${path}/observations`,
      siteMaterial,
      control.replyJson(retransmitRecord),
    );
    assert.equal(retransmitObservation.status, 200);
    await Promise.all([retransmitFirst, retransmitSecond]);
    assert.equal(siteAcceptCount, 2);
    assert.equal(gateway.pending(), 0);

    const collision = dispatch({connectorRevision: 'local/2'});
    const collisionWaiter = gateway.dispatch({
      dispatch: collision,
      inputBindingBody: '{}',
    });
    void collisionWaiter.catch(() => {});
    const collisionPoll = await post(
      gateway.origin,
      `${path}/poll`,
      siteMaterial,
    );
    const collisionEnvelope = control.admitPollDispatch(collisionPoll.body);
    const collisionRequest = control.pollDispatchRequest(collisionEnvelope);
    assert.throws(
      () => siteStore.accept(
        control.prepareAdmission(siteJournal, collisionRequest),
        collisionRequest,
        control,
      ),
      {code: 'MoonBitHostFailure'},
    );

    const foreign = await post(gateway.origin, `${path}/poll`, {
      ca: certificates_.ca,
      cert: certificates_.foreignCertificate,
      key: certificates_.foreignKey,
    });
    assert.equal(foreign.status, 404);
  });

test('Accepted status can resolve dispatch before execution starts',
  {timeout: 30_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-accepted-status-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]),
      control,
    });
    t.after(() => gateway.close());
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
      key: material.siteKey};
    const path = '/v1/sites/site-a/generations/1/outbound';
    const request = dispatch({dispatchId: 'accepted-status-before-start'});
    let resolved = false;
    const dispatched = gateway.dispatch({dispatch: request,
      inputBindingBody: '{}'}).then(value => {
      resolved = true;
      return value;
    }, error => error);
    const offered = await post(gateway.origin, `${path}/poll`, siteMaterial);
    assert.equal(offered.status, 200);
    const envelope = control.admitPollDispatch(offered.body);
    const received = control.pollDispatchRequest(envelope);
    assert.equal(control.identity(received), control.identity(request));
    assert.equal(control.pollDispatchBindingBody(envelope), '{}');
    assert.equal(JSON.parse(control.requestJson(received)).run_definition_cid,
      cid('0'));
    const site = runtime.siteControl.create({
      key: 'site-a', generation: 1, runtimeRevision: cid('a'),
      maxConcurrentOperations: 4, maxConcurrentTransfers: 4,
      maxRetainedBytes: 1_048_576n, maxExecutionBytes: 1_048_576n,
    });
    const siteStore = openSqliteDispatchJournal(join(root, 'site'), {
      siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a'),
    });
    t.after(() => siteStore.close());
    const accepted = siteStore.accept(control.prepareAdmission(
      control.createJournal(site), received), received, control);
    const originalRevision = control.revision(accepted);
    const originalState = siteStore.inspectState(received, control);
    assert.equal((await post(gateway.origin, `${path}/observations`,
      siteMaterial, control.replyJson(accepted))).status, 200);
    assert.equal(resolved, false, 'initial acceptance keeps dispatch pending');
    assert.equal(gateway.pending(), 1);
    // A resident parent may report the same durable revision before its
    // spawned holder claims Provisioning. No query competes for this reply.
    assert.equal((await post(gateway.origin, `${path}/observations`,
      siteMaterial, control.statusJson(accepted,
        undefined, undefined, undefined))).status, 200);
    assert.equal(resolved, true, 'status resolves the exact dispatch waiter');
    const observation = await dispatched;
    assert.equal(observation.dispatchRequestCid, control.identity(request));
    assert.equal(observation.revision, originalRevision);
    assert.deepEqual(observation.state, [0, 0, 0, 0, 0]);
    assert.equal(observation.evidence, undefined);
    assert.equal(observation.subject, undefined);
    assert.equal(observation.measurement, undefined);
    assert.equal(control.revision(accepted), originalRevision);
    assert.deepEqual(siteStore.inspectState(received, control), originalState);
    assert.equal(gateway.pending(), 0);
  });

test('exact query is delivered and answered ahead of an unresolved dispatch',
  {timeout: 30_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-query-priority-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const certificates_ = await certificates(root);
    const gateway = await startHttpsOutboundSiteGateway({
      key: certificates_.serverKey,
      cert: certificates_.serverCertificate,
      ca: certificates_.ca,
      siteAuthorities: new Map([[
        certificates_.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1},
      ]]),
      control,
    });
    t.after(() => gateway.close());
    const path = '/v1/sites/site-a/generations/1/outbound';
    const siteMaterial = {
      ca: certificates_.ca,
      cert: certificates_.siteCertificate,
      key: certificates_.siteKey,
    };
    const site = runtime.siteControl.create({
      key: 'site-a', generation: 1, runtimeRevision: cid('a'),
      maxConcurrentOperations: 4, maxConcurrentTransfers: 4,
      maxRetainedBytes: 1_048_576n, maxExecutionBytes: 1_048_576n,
    });
    const siteJournal = control.createJournal(site);
    const siteStore = openSqliteDispatchJournal(join(root, 'site'), {
      siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a'),
    });
    t.after(() => siteStore.close());

    for (const acceptanceAcknowledged of [false, true]) {
      const request = dispatch({
        dispatchId: `dispatch-query-priority-${acceptanceAcknowledged}`,
        taskAttempt: acceptanceAcknowledged ? 2 : 1,
      });
      const dispatched = gateway.dispatch({dispatch: request,
        inputBindingBody: '{}'}).catch(error => error);
      const firstOffer = await post(gateway.origin, `${path}/poll`, siteMaterial);
      assert.equal(firstOffer.status, 200);
      if (!acceptanceAcknowledged) {
        const notSeen = gateway.query({dispatch: request}).catch(error => error);
        const queryOffer = await post(gateway.origin, `${path}/poll`, siteMaterial);
        assert.equal(JSON.parse(queryOffer.body).version,
          'actql-remote-poll-query/0.1');
        assert.equal((await post(gateway.origin, `${path}/observations`,
          siteMaterial, control.pollNotSeenJson(request))).status, 200);
        assert.equal((await notSeen).code, 'RemoteDispatchNotSeen');
        assert.equal(gateway.pending(), 1);
        const originalOffer = await post(gateway.origin, `${path}/poll`, siteMaterial);
        assert.equal(originalOffer.body, firstOffer.body);
      }
      const accepted = siteStore.accept(
        control.prepareAdmission(siteJournal, request), request, control);
      if (acceptanceAcknowledged) {
        assert.equal((await post(gateway.origin, `${path}/observations`,
          siteMaterial, control.replyJson(accepted))).status, 200);
      }
      const originalRevision = control.revision(accepted);
      // The old dispatch remains pending across multiple queries. A latest
      // state/status response must complete the query, not steal it for that
      // older waiter. No sleep or accepted-as-terminal expectation is used.
      for (let pass = 0; pass < 3; pass++) {
        let queryFinished = false;
        const queried = gateway.query({dispatch: request}).then(result => {
          queryFinished = true;
          return result;
        }, error => error);
        assert.equal(gateway.pending(), 2);
        const offered = await post(gateway.origin, `${path}/poll`, siteMaterial);
        assert.equal(offered.status, 200);
        assert.equal(JSON.parse(offered.body).version,
          'actql-remote-poll-query/0.1');
        assert.equal(JSON.parse(offered.body).dispatch_request_cid,
          control.identity(request));
        if (!acceptanceAcknowledged && pass === 0) {
          // Query admission requires a status response. A delayed acceptance
          // reply still falls back to the exact dispatch waiter; it must not
          // complete or remove the query.
          assert.equal((await post(gateway.origin, `${path}/observations`,
            siteMaterial, control.replyJson(accepted))).status, 200);
          assert.equal(queryFinished, false);
          assert.equal(gateway.pending(), 2);
        }
        const foreign = dispatch({dispatchId: 'unrelated-query-response'});
        assert.equal((await post(gateway.origin, `${path}/observations`,
          siteMaterial, control.pollNotSeenJson(foreign))).status, 404);
        assert.equal(gateway.pending(), 2);
        assert.equal((await post(gateway.origin, `${path}/observations`,
          siteMaterial, control.statusJson(accepted,
            undefined, undefined, undefined))).status, 200);
        // Routing settles the waiter before sending the HTTP ACK. Checking
        // here detects a stolen reply without waiting for a test timeout.
        assert.equal(queryFinished, true);
        const result = await queried;
        assert.equal(result.dispatchRequestCid, control.identity(request));
        assert.deepEqual(result.state, [0, 0, 0, 0, 0]);
        assert.equal(control.revision(accepted), originalRevision);
        assert.equal(gateway.pending(), 1);
      }
      const unrelated = dispatch({dispatchId: `fifo-${acceptanceAcknowledged}`,
        taskAttempt: acceptanceAcknowledged ? 4 : 3});
      const unrelatedSend = gateway.dispatch({dispatch: unrelated,
        inputBindingBody: '{}'}).catch(error => error);
      const queried = gateway.query({dispatch: request}).catch(error => error);
      const fifoOffer = await post(gateway.origin, `${path}/poll`, siteMaterial);
      assert.equal(JSON.parse(fifoOffer.body).version,
        'actql-remote-poll-dispatch/0.1');
      assert.equal(control.identity(control.pollDispatchRequest(
        control.admitPollDispatch(fifoOffer.body))), control.identity(unrelated));
      gateway.withdraw({dispatch: unrelated});
      assert.equal((await unrelatedSend).code, 'RemoteDispatchWithdrawn');
      assert.equal(JSON.parse((await post(gateway.origin, `${path}/poll`,
        siteMaterial)).body).version, 'actql-remote-poll-query/0.1');
      assert.equal((await post(gateway.origin, `${path}/observations`, siteMaterial,
        control.statusJson(accepted, undefined, undefined, undefined))).status, 200);
      assert.equal((await queried).dispatchRequestCid, control.identity(request));
      // This transport change does not silently drop or complete the original
      // dispatch waiter. Its existing explicit withdrawal path still owns it.
      assert.equal(gateway.withdraw({dispatch: request}), true);
      assert.equal((await dispatched).code, 'RemoteDispatchWithdrawn');
      assert.equal(gateway.pending(), 0);
    }
  });

test('the exact Work receives accepted observations before mTLS ACK', {timeout: 15_000}, async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'outbound-original-receiver-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const material = await certificates(root);
  const tls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
  const request = dispatch({dispatchId: 'work-observer'});
  const identity = control.identity(request);
  const coordinator = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
  coordinator.accept(commonDispatch(request));
  const initialRevision = coordinatorCore.durableRevision(coordinator.dispatch(identity).durable);
  let requireRetry = true;
  const observed = [];
  const receiveOriginalObservation = observation => {
    assert.deepEqual(observation.binding, {siteKey: 'site-a', siteGeneration: 1});
    assert.equal(JSON.parse(observation.body).dispatch_request_cid, identity);
    assert.equal(control.responseProjection(observation.response)[0], JSON.parse(observation.body).revision);
    if (requireRetry) throw new Error('original write unavailable');
    coordinator.observe(observation);
    const receipt = Object.freeze({revision: coordinatorCore.durableRevision(coordinator.dispatch(identity).durable)});
    observed.push(receipt);
    return receipt;
  };
  const gateway = await startHttpsOutboundSiteGateway({
    key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
    siteAuthorities: new Map([[material.siteFingerprint,
      {siteKey: 'site-a', siteGeneration: 1}]]),
    bearerAuthorities: new Map([[physicalCid('work-bearer').slice(7),
      {siteKey: 'site-b', siteGeneration: 1}]]),
    control, idlePollMilliseconds: 10,
    receiveObservation: () => assert.fail('the pending Work owns this reply'),
  });
  t.after(() => gateway.close());
  const path = '/v1/sites/site-a/generations/1/outbound';
  const bearer = dispatch({siteKey: 'site-b', dispatchId: 'bearer-work-observer'});
  assert.throws(() => gateway.dispatch({dispatch: bearer, inputBindingBody: '{}',
    receiveOriginalObservation}), {code: 'OutboundSiteBindingUnavailable'});
  assert.throws(() => gateway.query({dispatch: bearer, receiveOriginalObservation}),
    {code: 'OutboundSiteBindingUnavailable'});
  const waiting = gateway.dispatch({dispatch: request, inputBindingBody: '{}',
    receiveOriginalObservation});
  waiting.catch(() => {});
  const wire = (await post(gateway.origin, `${path}/poll`, tls)).body;
  assert.equal(control.identity(control.pollDispatchRequest(control.admitPollDispatch(wire))), identity);
  const site = runtime.siteControl.create({key: 'site-a', generation: 1,
    runtimeRevision: cid('a'), maxConcurrentOperations: 4, maxConcurrentTransfers: 4,
    maxRetainedBytes: 1_048_576n, maxExecutionBytes: 1_048_576n});
  const journal = control.createJournal(site);
  const store = openSqliteDispatchJournal(join(root, 'site'),
    {siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a')});
  t.after(() => store.close());
  const record = store.accept(control.prepareAdmission(journal, request), request, control);
  const accept = control.replyJson(record);
  const postObservation = body => post(gateway.origin, `${path}/observations`, tls, body);
  assert.equal((await postObservation(accept)).status, 503);
  assert.equal(coordinatorCore.durableRevision(coordinator.dispatch(identity).durable), initialRevision);
  assert.equal(gateway.pending(), 1);
  assert.equal((await post(gateway.origin, `${path}/poll`, tls)).status, 204);
  requireRetry = false;
  await assert.rejects(postWithLostAck(gateway.origin, `${path}/observations`, tls, accept),
    {code: 'ACK_LOST'});
  assert.equal(coordinatorCore.durableRevision(coordinator.dispatch(identity).durable), initialRevision + 1);
  assert.equal(gateway.pending(), 1);
  assert.equal((await postObservation(accept)).status, 200);
  assert.equal(observed[0].revision, observed[1].revision);
  assert.equal((await post(gateway.origin, `${path}/poll`, tls)).status, 204);

  const abort = new AbortController();
  const abandonedQuery = gateway.query({dispatch: request, receiveOriginalObservation, signal: abort.signal});
  abort.abort();
  await assert.rejects(abandonedQuery, {name: 'AbortError'});
  assert.equal(gateway.pending(), 1);
  const query = gateway.query({dispatch: request,
    receiveOriginalObservation: observation => receiveOriginalObservation(observation)});
  query.catch(() => {});
  assert.equal((await post(gateway.origin, `${path}/poll`, tls)).body,
    control.pollQueryJson(request));
  assert.equal((await postObservation(control.statusJson(record, undefined, undefined, undefined))).status, 200);
  assert.equal((await query).originalObservation, observed.at(-1));
  store.advance(control.prepareProvisioning(record,
    control.registerExecutionCapability({site, runtimeBundleCid: cid('a'),
      connectorRegistration: 'local', connectorRevision: 'local/1',
      strategyRevision: 'strategy/1', operationCapabilityCid: cid('4')})), record, control);
  assert.equal((await postObservation(control.replyJson(record))).status, 200);
  assert.equal((await waiting).originalObservation, observed.at(-1));
  assert.equal(gateway.pending(), 0);
});

for (const boundary of ['before poll', 'after poll', 'after lost saved-cancellation reply']) {
  test(`Cancel delivery survives old status ${boundary}`, {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'cancel-status-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
      key: material.siteKey};
    const coordinator = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
    let observations = 0;
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]), control,
      receiveObservation: async value => {
        const receipt = coordinator.observe(value);
        observations++;
        return receipt;
      },
    });
    t.after(() => gateway.close());
    const request = dispatch({dispatchId: `cancel-old-status-${boundary}`});
    coordinator.accept(commonDispatch(request));
    const site = runtime.siteControl.create({key: 'site-a', generation: 1,
      runtimeRevision: cid('a'), maxConcurrentOperations: 4,
      maxConcurrentTransfers: 4, maxRetainedBytes: 1_048_576n,
      maxExecutionBytes: 1_048_576n});
    const journal = control.createJournal(site);
    const siteStore = openSqliteDispatchJournal(join(root, 'site'),
      {siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a')});
    t.after(() => siteStore.close());
    const record = siteStore.accept(control.prepareAdmission(journal, request), request, control);
    siteStore.advance(control.prepareProvisioning(record,
      control.registerExecutionCapability({site, runtimeBundleCid: cid('a'),
        connectorRegistration: 'local', connectorRevision: 'local/1',
        strategyRevision: 'strategy/1', operationCapabilityCid: cid('4')})), record, control);
    siteStore.advance(control.prepareExecution(record), record, control);
    const oldRunning = control.statusJson(record, undefined, undefined, undefined);
    let completed = false;
    const cancellation = gateway.cancel({dispatch: request}).then(value => {
      completed = true; return value;
    }).catch(error => error);
    const path = '/v1/sites/site-a/generations/1/outbound';
    const expectedEnvelope = control.pollCancelJson(request);
    const poll = () => post(gateway.origin, `${path}/poll`, siteMaterial);
    if (boundary !== 'before poll') {
      assert.equal((await poll()).body, expectedEnvelope);
    }
    assert.equal((await post(gateway.origin, `${path}/observations`,
      siteMaterial, oldRunning)).status, 200);
    assert.equal(observations, 1, 'ordinary status is still durably admitted');
    assert.equal(completed, false, 'old running status cannot complete cancellation');
    assert.equal(gateway.pending(), 1);
    assert.equal((await poll()).body, expectedEnvelope,
      'the exact original Cancel remains available even after a previous offer');

    // The common journal persists a cancellation disposition, but cleanup
    // is still active. Losing this reply cannot discharge delivery custody.
    siteStore.advance(control.prepareCancelled(record), record, control);
    const savedCancellation = control.statusJson(record, undefined, undefined, undefined);
    if (boundary === 'after lost saved-cancellation reply') {
      const lost = await postWithLostAck(gateway.origin, `${path}/observations`,
        siteMaterial, savedCancellation).catch(error => error);
      assert.equal(lost.code, 'ACK_LOST');
    } else {
      assert.equal((await post(gateway.origin, `${path}/observations`,
        siteMaterial, savedCancellation)).status, 200);
    }
    assert.equal(completed, false, 'cancellation persistence is not cleanup completion');
    assert.equal(gateway.pending(), 1);
    assert.equal((await poll()).body, expectedEnvelope);
    const cancelledRevision = control.revision(record);
    assert.equal((await post(gateway.origin, `${path}/observations`,
      siteMaterial, savedCancellation)).status, 200);
    assert.equal(control.revision(record), cancelledRevision);
    assert.equal(completed, false);
    siteStore.advance(control.prepareRelease(record), record, control);
    siteStore.advance(control.prepareReleased(record), record, control);
    const terminal = control.statusJson(record, undefined, undefined, undefined);
    assert.equal((await post(gateway.origin, `${path}/observations`, siteMaterial, terminal)).status, 200);
    assert.deepEqual((await cancellation).state, [5, 0, 2, 0, 0]);
    assert.equal(gateway.pending(), 0);
    assert.equal((await poll()).status, 204);
  });
}

for (const boundary of ['before poll', 'after poll']) {
  test(`Release delivery survives an old settled status ${boundary}`, {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'release-old-status-'));
    let passed = false;
    t.after(async () => {
      if (passed) await rm(root, {recursive: true, force: true});
      else console.error(`Release delivery fixture retained: ${root}`);
    });
    const material = await certificates(root);
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
      key: material.siteKey};
    const coordinator = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
    let observations = 0;
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]), control,
      receiveObservation: async value => {
        const receipt = coordinator.observe(value);
        observations++;
        return receipt;
      },
    });
    t.after(() => gateway.close());
    const request = dispatch({dispatchId: `release-old-status-${boundary}`});
    coordinator.accept(commonDispatch(request));
    const site = runtime.siteControl.create({key: 'site-a', generation: 1,
      runtimeRevision: cid('a'), maxConcurrentOperations: 4,
      maxConcurrentTransfers: 4, maxRetainedBytes: 1_048_576n,
      maxExecutionBytes: 1_048_576n});
    const journal = control.createJournal(site);
    const siteStore = openSqliteDispatchJournal(join(root, 'site'),
      {siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a')});
    t.after(() => siteStore.close());
    const record = siteStore.accept(control.prepareAdmission(journal, request), request, control);
    siteStore.advance(control.prepareProvisioning(record,
      control.registerExecutionCapability({site, runtimeBundleCid: cid('a'),
        connectorRegistration: 'local', connectorRevision: 'local/1',
        strategyRevision: 'strategy/1', operationCapabilityCid: cid('4')})), record, control);
    siteStore.advance(control.prepareExecution(record), record, control);
    siteStore.advance(control.prepareSettled(record), record, control);
    const oldSettled = control.statusJson(record, undefined, undefined, undefined);
    let completed = false;
    const released = gateway.release({dispatch: request}).then(value => {
      completed = true; return value;
    }).catch(error => error);
    const path = '/v1/sites/site-a/generations/1/outbound';
    const expected = control.pollReleaseJson(request);
    const poll = () => post(gateway.origin, `${path}/poll`, siteMaterial);
    if (boundary === 'after poll') assert.equal((await poll()).body, expected);
    assert.equal((await post(gateway.origin, `${path}/observations`,
      siteMaterial, oldSettled)).status, 200);
    assert.equal(observations, 1, 'the old observation is admitted without proving release');
    assert.equal(completed, false, 'a late settled query must not discharge Release delivery');
    assert.equal(gateway.pending(), 1);
    assert.equal((await poll()).body, expected, 'the same Release remains deliverable');
    siteStore.advance(control.prepareRelease(record), record, control);
    const releasing = control.statusJson(record, undefined, undefined, undefined);
    assert.equal((await post(gateway.origin, `${path}/observations`,
      siteMaterial, releasing)).status, 200);
    assert.equal(completed, false, 'beginning release is not physical completion');
    assert.equal(gateway.pending(), 1);
    assert.equal((await poll()).body, expected);
    siteStore.advance(control.prepareReleased(record), record, control);
    assert.equal((await post(gateway.origin, `${path}/observations`, siteMaterial,
      control.statusJson(record, undefined, undefined, undefined))).status, 200);
    assert.deepEqual((await released).state, [3, 0, 2, 0, 0]);
    assert.equal(gateway.pending(), 0);
    passed = true;
  });
}

for (const receiver of ['durable', 'work', 'transport']) {
  test(`Release delivery preserves before-start cleanup with ${receiver} receiver`, {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'release-before-start-'));
    let passed = false;
    t.after(async () => {
      if (passed) await rm(root, {recursive: true, force: true});
      else console.error(`Before-start Release fixture retained: ${root}`);
    });
    const material = await certificates(root);
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
      key: material.siteKey};
    const coordinator = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]), control,
      ...(receiver === 'durable' ? {
        receiveObservation: value => coordinator.observe(value),
      } : {}),
    });
    t.after(() => gateway.close());
    const request = dispatch({dispatchId: `release-before-start-${receiver}`});
    coordinator.accept(commonDispatch(request));
    const site = runtime.siteControl.create({key: 'site-a', generation: 1,
      runtimeRevision: cid('a'), maxConcurrentOperations: 4,
      maxConcurrentTransfers: 4, maxRetainedBytes: 1_048_576n,
      maxExecutionBytes: 1_048_576n});
    const siteStore = openSqliteDispatchJournal(join(root, 'site'),
      {siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a')});
    t.after(() => siteStore.close());
    const record = siteStore.accept(control.prepareAdmission(
      control.createJournal(site), request), request, control);
    let completed = false;
    let workMayConfirm = false;
    const original = () => coordinator.dispatch(control.identity(request)).record;
    const releaseWork = receiver === 'work' ? bindPlacedFileGatewayDelivery(gateway,
      () => assert.fail('Release does not prepare an input Transfer')).prepareCleanup(
      request,
      true,
      (siteKey, siteGeneration, response) => {
        const body = control.statusJson(record, undefined, undefined, undefined);
        assert.deepEqual(control.responseProjection(response),
          control.responseProjection(control.admitResponseJson(body, request, true)));
        return {$tag: 1, _0: coordinator.observe({body, binding: {siteKey, siteGeneration}})};
      },
      observed => observed.canRetireReleaseDelivery() &&
        workMayConfirm && coordinatorCore.canRetireReleaseDelivery(original()),
    ) : undefined;
    if (releaseWork !== undefined) {
      const abort = new AbortController();
      const firstWait = releaseWork(abort.signal);
      abort.abort();
      await assert.rejects(firstWait, {name: 'AbortError'});
      assert.equal(gateway.pending(), 1);
    }
    const released = (releaseWork?.() ?? gateway.release({dispatch: request})).then(value => {
      completed = true; return value;
    }).catch(error => error);
    const path = '/v1/sites/site-a/generations/1/outbound';
    const postStatus = () => post(gateway.origin, `${path}/observations`, siteMaterial,
      control.statusJson(record, undefined, undefined, undefined));
    assert.equal((await postStatus()).status, 200);
    assert.equal(completed, false, 'Accepted alone has no physical release');
    assert.equal((await post(gateway.origin, `${path}/poll`, siteMaterial)).body,
      control.pollReleaseJson(request));
    siteStore.advance(control.prepareRelease(record), record, control);
    assert.equal((await postStatus()).status, 200);
    assert.equal(completed, false);
    siteStore.advance(control.prepareReleased(record), record, control);
    assert.equal((await postStatus()).status, 200);
    if (releaseWork !== undefined) {
      assert.equal(coordinatorCore.canRetireReleaseDelivery(original()), true);
      assert.equal(coordinatorCore.canRetireCancellationDelivery(original()), false);
      assert.equal(completed, false, 'the Work must confirm its own committed state');
      workMayConfirm = true;
      assert.equal((await postStatus()).status, 200);
      assert.equal(await released, true);
    } else {
      assert.deepEqual((await released).state, [0, 0, 2, 0, 0],
        'Release observes its own cleanup plane without inventing terminal execution');
    }
    assert.equal(gateway.pending(), 0);
    passed = true;
  });
}

test('outbound cancellation cannot admit work before dispatch', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'outbound-cancel-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const certificates_ = await certificates(root);
  const gateway = await startHttpsOutboundSiteGateway({
    key: certificates_.serverKey,
    cert: certificates_.serverCertificate,
    ca: certificates_.ca,
    siteAuthorities: new Map([[
      certificates_.siteFingerprint,
      {siteKey: 'site-a', siteGeneration: 1},
    ]]),
    control,
  });
  t.after(() => gateway.close());
  const path = '/v1/sites/site-a/generations/1/outbound';
  const siteMaterial = {
    ca: certificates_.ca,
    cert: certificates_.siteCertificate,
    key: certificates_.siteKey,
  };
  const request = dispatch();
  const preAborted = new AbortController();
  const preAbortReason = new Error('pre-aborted');
  preAborted.abort(preAbortReason);
  assert.equal(
    await gateway.dispatch({
      dispatch: request,
      inputBindingBody: '{}',
      signal: preAborted.signal,
    }).catch(error => error),
    preAbortReason,
  );
  assert.equal(
    await gateway.query({
      dispatch: request,
      signal: preAborted.signal,
    }).catch(error => error),
    preAbortReason,
  );
  assert.equal(gateway.pending(), 0);
  assert.equal(
    (await post(gateway.origin, `${path}/poll`, siteMaterial)).status,
    204,
  );

  const first = new AbortController();
  const second = new AbortController();
  const firstWaiter = gateway.dispatch({
    dispatch: request,
    inputBindingBody: '{}',
    signal: first.signal,
  });
  const secondWaiter = gateway.dispatch({
    dispatch: request,
    inputBindingBody: '{}',
    signal: second.signal,
  });
  const survivor = gateway.dispatch({
    dispatch: request,
    inputBindingBody: '{}',
  });
  const firstReason = new Error('first waiter left');
  const secondReason = new Error('second waiter left');
  first.abort(firstReason);
  second.abort(secondReason);
  assert.equal(await firstWaiter.catch(error => error), firstReason);
  assert.equal(await secondWaiter.catch(error => error), secondReason);
  assert.equal(gateway.pending(), 1);

  const polled = await post(gateway.origin, `${path}/poll`, siteMaterial);
  assert.equal(polled.status, 200);
  const envelope = control.admitPollDispatch(polled.body);
  const received = control.pollDispatchRequest(envelope);
  const site = runtime.siteControl.create({
    key: 'site-a',
    generation: 1,
    runtimeRevision: cid('a'),
    maxConcurrentOperations: 4,
    maxConcurrentTransfers: 4,
    maxRetainedBytes: 1_048_576n,
    maxExecutionBytes: 1_048_576n,
  });
  const siteJournal = control.createJournal(site);
  const siteStore = openSqliteDispatchJournal(join(root, 'site'), {
    siteKey: 'site-a',
    siteGeneration: 1,
    runtimeRevision: cid('a'),
  });
  t.after(() => siteStore.close());
  const record = siteStore.accept(
    control.prepareAdmission(siteJournal, received),
    received,
    control,
  );
  const observed = await post(
    gateway.origin,
    `${path}/observations`,
    siteMaterial,
    control.replyJson(record),
  );
  assert.equal(observed.status, 200);
  assert.equal(gateway.pending(), 1);
  siteStore.advance(control.prepareProvisioning(
    record,
    control.registerExecutionCapability(Object.freeze({
      site,
      runtimeBundleCid: cid('a'),
      connectorRegistration: 'local',
      connectorRevision: 'local/1',
      strategyRevision: 'strategy/1',
      operationCapabilityCid: cid('4'),
    })),
  ), record, control);
  siteStore.advance(control.prepareExecution(record), record, control);
  siteStore.advance(control.prepareSettled(record), record, control);
  const terminal = await post(
    gateway.origin,
    `${path}/observations`,
    siteMaterial,
    control.statusJson(record, undefined, undefined, undefined),
  );
  assert.equal(terminal.status, 200);
  assert.equal((await survivor).dispatchRequestCid, control.identity(request));
  assert.equal(gateway.pending(), 0);

  const next = dispatch({dispatchId: 'original-response-lost', taskAttempt: 2});
  const original = coordinatorCore.pollDispatchMaterialsJson(
    commonDispatch(next), '{}', 8192, '{}',
  );
  assert.throws(
    () => gateway.dispatch({dispatch: request, dispatchEnvelope: original}),
    {code: 'InvalidOutboundDispatch'},
  );
  const stopWaiting = new AbortController();
  const pending = gateway.dispatch({
    dispatchEnvelope: original,
    signal: stopWaiting.signal,
  }).catch(error => error);
  const offered = await post(gateway.origin, `${path}/poll`, siteMaterial);
  assert.equal(offered.status, 200);
  assert.equal(offered.body, original);
  const originalRequest = control.pollDispatchRequest(control.admitPollDispatch(offered.body));
  const retained = siteStore.accept(control.prepareAdmission(siteJournal, originalRequest),
    originalRequest, control);
  const lost = new Error('lost Site response');
  stopWaiting.abort(lost);
  assert.equal(await pending, lost);
  assert.equal(gateway.pending(), 0);
  assert.equal((await post(gateway.origin, `${path}/poll`, siteMaterial)).status, 204);

  const status = gateway.query({dispatch: originalRequest});
  const query = await post(gateway.origin, `${path}/poll`, siteMaterial);
  assert.equal(query.body, control.pollQueryJson(originalRequest));
  const statusBody = control.statusJson(retained, undefined, undefined, undefined);
  assert.equal((await post(gateway.origin, `${path}/observations`, siteMaterial, statusBody)).status, 200);
  const observedStatus = await status;
  assert.equal(observedStatus.dispatchRequestCid, control.identity(next));
  assert.equal(observedStatus.revision, control.revision(retained));
  assert.deepEqual(control.responseProjection(observedStatus.response),
    control.responseProjection(control.admitResponseJson(statusBody, originalRequest, true)));
  assert.equal((await post(gateway.origin, `${path}/poll`, siteMaterial)).status, 204);
});

test('outbound poll waits for work admitted during the idle window', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'outbound-idle-poll-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const certificates_ = await certificates(root);
  const gateway = await startHttpsOutboundSiteGateway({
    key: certificates_.serverKey,
    cert: certificates_.serverCertificate,
    ca: certificates_.ca,
    siteAuthorities: new Map([[
      certificates_.siteFingerprint,
      {siteKey: 'site-a', siteGeneration: 1},
    ]]),
    control,
    idlePollMilliseconds: 1000,
  });
  t.after(() => gateway.close());
  const path = '/v1/sites/site-a/generations/1/outbound';
  const siteMaterial = {
    ca: certificates_.ca,
    cert: certificates_.siteCertificate,
    key: certificates_.siteKey,
  };
  let pollFinished = false;
  const poll = post(gateway.origin, `${path}/poll`, siteMaterial).then(value => {
    pollFinished = true;
    return value;
  });
  await new Promise(resolve => setTimeout(resolve, 25));
  assert.equal(pollFinished, false);
  const request = dispatch();
  const dispatched = gateway.dispatch({
    dispatch: request,
    inputBindingBody: '{}',
  });
  const dispatchedRejection = dispatched.catch(error => error);
  const response = await poll;
  assert.equal(response.status, 200);
  const envelope = control.admitPollDispatch(response.body);
  assert.equal(
    control.identity(control.pollDispatchRequest(envelope)),
    control.identity(request),
  );
  const closed = gateway.close();
  assert.equal(
    (await dispatchedRejection).message,
    'OutboundSiteGatewayClosed',
  );
  await closed;
});

test('Cancel waiter applies the common retirement projection after durable admission',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'cancel-projection-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
      key: material.siteKey};
    const owner = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
    const projected = [];
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]),
      control: {...control, responseCanRetireCancellationDelivery() {
        assert.fail('a durable receiver must project its latest owner');
      }},
      receiveObservation: value => {
        const receipt = owner.observe(value);
        return {...receipt, canRetireCancellationDelivery() {
          const cid = JSON.parse(value.body).dispatch_request_cid;
          assert.ok(coordinatorCore.durableRevision(owner.dispatch(cid).durable) > 0);
          const eligible = receipt.canRetireCancellationDelivery();
          projected.push(eligible);
          return eligible;
        }};
      },
    });
    t.after(() => gateway.close());
    const cases = [
      [[6, 0, 2, 0, 0], false], [[5, 0, 1, 0, 0], false],
      [[3, 1, 0, 1, 0], false], [[6, 0, 4, 0, 1], false],
      [[3, 0, 5, 0, 0], false], [[3, 0, 2, 0, 0], true],
      [[4, 0, 2, 0, 0], true], [[5, 0, 2, 0, 0], true],
    ];
    for (const [index, [state, expected]] of cases.entries()) {
      const request = dispatch({dispatchId: `retirement-${index}`, taskAttempt: index + 1});
      owner.accept(commonDispatch(request));
      let completed = false;
      const waiting = gateway.cancel({dispatch: request}).then(value => {
        completed = true;
        return value;
      }).catch(error => error);
      const reply = JSON.stringify({version: 'actql-remote-dispatch-status/0.1',
        dispatch_request_cid: control.identity(request), revision: 1, state,
        evidence: null, subject: null, measurement: null});
      const response = await post(gateway.origin,
        '/v1/sites/site-a/generations/1/outbound/observations', siteMaterial, reply);
      assert.equal(response.status, 200);
      assert.equal(projected.at(-1), expected);
      assert.equal(completed, expected);
      if (expected) assert.deepEqual((await waiting).state, state);
    }
    assert.deepEqual(projected, cases.map(([, expected]) => expected));
  });

test('Cancel stays with the original Work when its waiter leaves and admission is unconfirmed',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'cancel-work-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    const owner = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
    const request = dispatch({dispatchId: 'original-work-cancel'});
    owner.accept(commonDispatch(request));
    const body = JSON.stringify({version: 'actql-remote-dispatch-status/0.1',
      dispatch_request_cid: control.identity(request), revision: 1,
      state: [5, 0, 2, 0, 0], evidence: null, subject: null, measurement: null});
    let receives = 0;
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint, {siteKey: 'site-a', siteGeneration: 1}]]),
      control,
      receiveObservation() { assert.fail('cleanup must return to the original Work'); },
    });
    t.after(() => gateway.close());
    const dispatchWaiting = assert.rejects(gateway.dispatch({dispatch: request, inputBindingBody: '{}'}),
      {code: 'RemoteDispatchCancellationStarted'});
    const queryWaiting = assert.rejects(gateway.query({dispatch: request}),
      {code: 'RemoteDispatchCancellationStarted'});
    const cancel = bindPlacedFileGatewayDelivery(gateway,
      () => assert.fail('Cancel cannot prepare a replacement Transfer')).prepareCleanup(
      request, false, (siteKey, siteGeneration, response) => {
        assert.equal(siteKey, 'site-a');
        assert.equal(siteGeneration, 1);
        assert.equal(control.responseCanRetireCancellationDelivery(response), true);
        if (++receives === 1) return {$tag: 0, _0: new Error('commit unconfirmed')};
        return {$tag: 1, _0: owner.observe({body, binding: {siteKey, siteGeneration}})};
      }, receipt => receipt.canRetireCancellationDelivery());
    const controller = new AbortController();
    const abandoned = cancel(controller.signal);
    controller.abort();
    await assert.rejects(abandoned, {name: 'AbortError'});
    await dispatchWaiting;
    await queryWaiting;
    assert.equal(gateway.pending(), 1);
    assert.throws(() => gateway.cancel({dispatch: request}), {code: 'OutboundObservationReceiverCollision'});

    const waiting = cancel();
    const route = '/v1/sites/site-a/generations/1/outbound';
    assert.equal((await post(gateway.origin, `${route}/poll`, siteMaterial)).body,
      control.pollCancelJson(request));
    assert.equal((await post(gateway.origin, `${route}/observations`, siteMaterial, body)).status, 503);
    assert.equal(gateway.pending(), 1);
    assert.equal((await post(gateway.origin, `${route}/observations`, siteMaterial, body)).status, 200);
    assert.equal(await waiting, true);
    assert.equal(receives, 2);
    assert.equal(gateway.pending(), 0);
  });

// A single physical Site record goes through retained output, release, force
// loss and late cleanup. The transport consumes the same durable history.
// This fixture is not the installed public Effect Host's separate Run path.
for (const boundary of ['already admitted', 'receiver await', 'lost newer commit']) {
test(`integrated Cancel ignores an old released reply after later recovered loss: ${boundary}`,
  {timeout: 15_000}, async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'cancel-current-history-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const material = await certificates(root);
  const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
    key: material.siteKey};
  const coordinator = residentCoordinator(coordinatorCore, join(root, 'coordinator'), 'coordinator-a');
  let observations = 0;
  let pausedWire, unconfirmedWire, resumeReceipt, receiptEntered;
  const receiptHeld = new Promise(resolve => { resumeReceipt = resolve; });
  const entered = new Promise(resolve => { receiptEntered = resolve; });
  t.after(() => resumeReceipt());
  const gateway = await startHttpsOutboundSiteGateway({
    key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
    siteAuthorities: new Map([[material.siteFingerprint,
      {siteKey: 'site-a', siteGeneration: 1}]]), control,
    receiveObservation: async value => {
      const receipt = coordinator.observe(value);
      observations++;
      if (value.body === pausedWire) { receiptEntered(); await receiptHeld; }
      if (value.body === unconfirmedWire) {
        unconfirmedWire = undefined;
        throw new Error('Coordinator observation persisted before reply was lost');
      }
      return receipt;
    }});
  t.after(() => gateway.close());
  const request = dispatch({dispatchId: 'integrated-current-cancel'});
  coordinator.accept(commonDispatch(request));
  const path = '/v1/sites/site-a/generations/1/outbound';
  const started = gateway.dispatch({dispatch: request, inputBindingBody: '{}'});
  started.catch(() => {});
  const polled = await post(gateway.origin, `${path}/poll`, siteMaterial);
  assert.equal(polled.status, 200);
  const received = control.pollDispatchRequest(control.admitPollDispatch(polled.body));
  assert.equal(control.identity(received), control.identity(request));
  const site = runtime.siteControl.create({key: 'site-a', generation: 1,
    runtimeRevision: cid('a'), maxConcurrentOperations: 4,
    maxConcurrentTransfers: 4, maxRetainedBytes: 1_048_576n,
    maxExecutionBytes: 1_048_576n});
  const journal = control.createJournal(site);
  const siteStore = openSqliteDispatchJournal(join(root, 'site'),
    {siteKey: 'site-a', siteGeneration: 1, runtimeRevision: cid('a')});
  t.after(() => siteStore.close());
  const record = siteStore.accept(control.prepareAdmission(journal, received),
    received, control);
  siteStore.advance(control.prepareProvisioning(record,
    control.registerExecutionCapability({site, runtimeBundleCid: cid('a'),
      connectorRegistration: 'local', connectorRevision: 'local/1',
      strategyRevision: 'strategy/1', operationCapabilityCid: cid('4')})), record, control);
  siteStore.advance(control.prepareExecution(record), record, control);
  const postStatus = body => post(gateway.origin, `${path}/observations`, siteMaterial, body);
  assert.equal((await postStatus(control.replyJson(record))).status, 200);
  await started;
  const oldRunning = control.statusJson(record, undefined, undefined, undefined);
  siteStore.advance(control.prepareSettled(record), record, control);
  const holding = control.outputHoldingEvidenceIdentity(request, 'integrated-material', 8n);
  siteStore.advance(control.prepareRetained(record, 'integrated-material', holding), record, control);
  const held = control.statusJson(record, undefined, undefined, undefined);
  assert.equal((await postStatus(held)).status, 200);
  assert.equal(control.responseCanRetireCancellationDelivery(
    control.admitResponseJson(held, request, true)), false);
  siteStore.advance(control.prepareRelease(record), record, control);
  siteStore.advance(control.prepareReleased(record), record, control);
  const released = control.statusJson(record, undefined, undefined, undefined);
  assert.equal((await postStatus(released)).status, 200);
  // The Site persists its quarantine then later physical recovery. Only the
  // recovered status reaches the Coordinator; skipped intermediate replies
  // are normal for a disconnected Site and must not restore success.
  siteStore.forceLoss(control.prepareForceLoss(journal, record, true), record, control);
  const quarantined = control.statusJson(record, undefined, undefined, undefined);
  assert.equal(control.responseCanRetireCancellationDelivery(
    control.admitResponseJson(quarantined, request, true)), false);
  siteStore.advance(control.prepareLossRecovery(record), record, control);
  const recovered = control.statusJson(record, undefined, undefined, undefined);
  assert.deepEqual(control.status(record), [6, 1, 5, 0, 0]);
  if (boundary === 'already admitted') {
    assert.equal((await postStatus(recovered)).status, 200);
  }
  assert.equal(control.responseCanRetireCancellationDelivery(
    control.admitResponseJson(recovered, request, true)), false);
  let latest = coordinator.dispatchWire(control.identity(request));
  let completed = false;
  const cancellation = gateway.cancel({dispatch: request}).then(value => {
    completed = true; return value;
  }).catch(error => error);
  assert.equal((await post(gateway.origin, `${path}/poll`, siteMaterial)).body,
    control.pollCancelJson(request));
  if (boundary === 'already admitted') {
    assert.equal((await postStatus(oldRunning)).status, 200);
    assert.equal(completed, false);
    assert.deepEqual(coordinator.dispatchWire(control.identity(request)), latest);
    assert.equal((await postStatus(released)).status, 200);
  } else {
    pausedWire = released;
    const oldReply = postStatus(released);
    await entered;
    if (boundary === 'lost newer commit') unconfirmedWire = recovered;
    assert.equal((await postStatus(recovered)).status, boundary === 'lost newer commit' ? 503 : 200);
    latest = coordinator.dispatchWire(control.identity(request));
    resumeReceipt();
    assert.equal((await oldReply).status, 200);
    assert.equal(completed, false, 'an overtaken receipt cannot retire delivery');
    if (boundary === 'lost newer commit') assert.equal((await postStatus(recovered)).status, 200);
  }
  assert.deepEqual(coordinator.dispatchWire(control.identity(request)), latest,
    'the exact replay cannot replace the latest durable observation');
  assert.equal(completed, false, 'old release cannot retire current loss responsibility');
  assert.equal(gateway.pending(), 1);
  await gateway.close();
  await cancellation;
  t.diagnostic(JSON.stringify({observations,
    finalSiteState: control.status(record), originalDispatchCid: control.identity(request)}));
});

}

for (const mode of ['transport', 'missing', 'asynchronous', 'denied']) {
  test(`Cancel retirement requires a synchronous durable receipt: ${mode}`, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'cancel-receipt-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const siteMaterial = {ca: material.ca, cert: material.siteCertificate,
      key: material.siteKey};
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]), control,
      ...(mode === 'transport' ? {} : {receiveObservation: () =>
        mode === 'missing' ? {} : {canRetireCancellationDelivery:
          mode === 'asynchronous' ? async () => true : () => false}})});
    t.after(() => gateway.close());
    const request = dispatch({dispatchId: 'receipt-' + mode});
    let completed = false;
    const waiting = gateway.cancel({dispatch: request}).then(value => {
      completed = true; return value;
    }).catch(error => error);
    const body = JSON.stringify({version: 'actql-remote-dispatch-status/0.1',
      dispatch_request_cid: control.identity(request), revision: 1,
      state: [5, 0, 2, 0, 0], evidence: null, subject: null, measurement: null});
    assert.equal((await post(gateway.origin,
      '/v1/sites/site-a/generations/1/outbound/observations', siteMaterial, body)).status, 200);
    assert.equal(completed, mode === 'transport');
    assert.equal(gateway.pending(), mode === 'transport' ? 0 : 1);
    await gateway.close();
    await waiting;
  });
}

test('retained current receiver query keeps delivery pending across stale replies and custody failure',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'outbound-retained-current-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const request = dispatch({dispatchId: 'retained-current'});
    const identity = control.identity(request);
    const plan = Object.freeze({testPlan: true});
    const query = Object.freeze({testQuery: true});
    const admitted = Object.freeze({testCurrent: true});
    const envelope = '{"test":"query-b-envelope"}';
    const report = '{"test":"query-b-report"}';
    // Admission is isolated here to prove transport custody only. The real
    // protocol and physical Native receiver are tested independently.
    const unused = () => { throw new Error('unused'); };
    const retainedInput = {
      retainedInputIntentFacts: unused, retainedInputPlanEnvelope: unused,
      admitRetainedInputPlan: unused, retainedInputTransferEnvelope: unused,
      admitRetainedInputResult: unused,
      retainedInputPlanFacts: selected => {
        assert.equal(selected, plan);
        return {wire: JSON.stringify({dispatch_request_cid: identity})};
      },
      prepareRetainedInputCurrentQuery: (selected, challenge) => {
        assert.equal(selected, plan); assert.equal(challenge, 'query-b');
        return query;
      },
      retainedInputCurrentEnvelope: selected => {
        assert.equal(selected, query); return envelope;
      },
      admitRetainedInputCurrentReply: (selected, saved, limits) => {
        assert.equal(selected, query); assert.deepEqual(limits, {testLimit: true});
        assert.equal(saved.wire, report); assert.equal(saved.cid, physicalCid(report));
        return admitted;
      },
    };
    let custodyCalls = 0;
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      siteAuthorities: new Map([[material.siteFingerprint,
        {siteKey: 'site-a', siteGeneration: 1}]]), control, retainedInput,
      receiveRetainedInput: async value => {
        assert.equal(value.operation, 'retained-current');
        assert.equal(value.admitted, admitted);
        if (++custodyCalls === 1) throw new Error('custody unconfirmed');
      },
      receiveObservation: async value => {
        control.admitResponseJson(value.body, request, false);
        return Object.freeze({});
      },
    });
    t.after(() => gateway.close());
    const abort = new AbortController(); t.after(() => abort.abort());
    const pending = gateway.retainedCurrent({dispatch: request, plan, queryId: 'query-b',
      limits: {testLimit: true}, signal: abort.signal});
    pending.catch(() => {});
    const route = '/v1/sites/site-a/generations/1/outbound';
    const tls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    // A different challenge cannot settle this current query, before or after
    // delivery. Merely polling is not proof that a response is current.
    assert.notEqual((await post(gateway.origin, `${route}/observations`, tls,
      '{"test":"query-a-report"}')).status, 200);
    assert.equal(gateway.pending(), 1);
    assert.equal((await post(gateway.origin, `${route}/poll`, tls)).body, envelope);
    assert.notEqual((await post(gateway.origin, `${route}/observations`, tls,
      '{"test":"query-a-report"}')).status, 200);
    assert.equal(gateway.pending(), 1);
    assert.equal(custodyCalls, 0);
    assert.equal((await post(gateway.origin, `${route}/observations`, tls, report)).status, 503);
    assert.equal(gateway.pending(), 1);
    assert.equal((await post(gateway.origin, `${route}/poll`, tls)).body, envelope);
    assert.equal((await post(gateway.origin, `${route}/observations`, tls, report)).status, 200);
    assert.equal(await pending, admitted);
    assert.equal(custodyCalls, 2);
    assert.equal(gateway.pending(), 0);
  });

test('installed File work lends producer current through its own admission port',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'installed-file-current-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const producer = dispatch({dispatchId: 'file-producer'});
    const consumer = dispatch({dispatchId: 'file-consumer', siteKey: 'site-b', siteGeneration: 7});
    const consumerCid = control.identity(consumer);
    const consumerSite = {siteKey: 'site-b', siteGeneration: 7};
    const sourceTls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    const consumerTls = {ca: material.ca, cert: material.foreignCertificate, key: material.foreignKey};
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca, control,
      siteAuthorities: new Map([
        [material.siteFingerprint, {siteKey: 'site-a', siteGeneration: 1}],
        [new X509Certificate(material.foreignCertificate).fingerprint256, consumerSite],
      ]),
    });
    t.after(() => gateway.close());
    const signal = new AbortController();
    const envelope = JSON.stringify({challenge: 'file-current'});
    const wire = JSON.stringify({challenge: 'file-current', current: true});
    const admissions = [];
    const prepared = Promise.withResolvers();
    const pending = gateway.query({dispatch: consumer, signal: signal.signal,
      receiveOriginalObservation: () => assert.fail('No consumer observation was supplied'),
      prepareRetainedConsumerCurrent: request => {
        assert.deepEqual(request, {binding: consumerSite, consumerCid, queryId: 'file-current'});
        prepared.resolve();
        return {dispatch: producer, envelope, admit(saved) {
          assert.deepEqual(saved, {wire, cid: physicalCid(wire)});
          admissions.push(saved);
          return saved;
        }};
      },
    });
    pending.catch(() => {});
    t.after(() => signal.abort());
    const source = '/v1/sites/site-a/generations/1/outbound';
    const borrowed = post(gateway.origin, '/v1/sites/site-b/generations/7/outbound/retained-consumer-current',
      consumerTls, '{}', {'actql-dispatch-cid': consumerCid, 'actql-retained-current-query': 'file-current'});
    borrowed.catch(() => {});
    await prepared.promise;
    assert.equal((await post(gateway.origin, source + '/poll', sourceTls)).body, envelope);
    assert.equal((await post(gateway.origin, source + '/observations', sourceTls, wire)).status, 200);
    assert.deepEqual(await borrowed, {status: 200, body: JSON.stringify({query: envelope, reply: wire})});
    assert.equal(admissions.length, 2);
    signal.abort();
    await assert.rejects(pending);
  });

test('authenticated placed consumer borrows the original producer current reply',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'placed-current-lend-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const producer = dispatch({dispatchId: 'placed-producer'});
    const producerCid = control.identity(producer);
    const consumer = physicalCid('placed-consumer');
    const consumerSite = {siteKey: 'site-b', siteGeneration: 7};
    const sourceTls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    const consumerTls = {ca: material.ca, cert: material.foreignCertificate,
      key: material.foreignKey};
    let current = true;
    let revokeOnReply = true;
    let coordinatorUnavailable = false;
    let reads = 0;
    const simultaneousReads = new Set();
    let confirmSimultaneousReads;
    const bothReads = new Promise(resolve => { confirmSimultaneousReads = resolve; });
    const gateway = await startHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca, control,
      siteAuthorities: new Map([
        [material.siteFingerprint, {siteKey: 'site-a', siteGeneration: 1}],
        [new X509Certificate(material.foreignCertificate).fingerprint256, consumerSite],
      ]),
      prepareRetainedConsumerCurrent: ({binding, consumerCid, queryId}) => {
        reads += 1;
        if (coordinatorUnavailable) throw new Error('Coordinator Read unavailable');
        if (!current || consumerCid !== consumer) return undefined;
        assert.deepEqual(binding, consumerSite);
        if (queryId.endsWith('-reader')) {
          simultaneousReads.add(queryId);
          if (simultaneousReads.size === 2) confirmSimultaneousReads();
        }
        return {
          dispatch: producer,
          envelope: JSON.stringify({dispatch_request_cid: producerCid, challenge: queryId}),
          admit(saved) {
            assert.equal(saved.cid, physicalCid(saved.wire));
            assert.deepEqual(JSON.parse(saved.wire), {challenge: queryId});
            return saved;
          },
        };
      },
      receiveRetainedInput: () => { if (revokeOnReply) current = false; },
    });
    t.after(() => gateway.close());
    const route = '/v1/sites/site-b/generations/7/outbound/retained-consumer-current';
    const headers = challenge => ({'actql-dispatch-cid': consumer,
      'actql-retained-current-query': challenge});
    assert.equal((await post(gateway.origin, route, sourceTls, '{}', headers('foreign'))).status, 404);
    assert.equal(reads, 0);
    coordinatorUnavailable = true;
    const unavailable = await post(gateway.origin, route, consumerTls, '{}', headers('coordinator-unavailable'));
    assert.equal(unavailable.status, 503);
    assert.deepEqual(JSON.parse(unavailable.body), {error: 'current_unavailable'});
    assert.equal(reads, 1);
    assert.equal(gateway.pending(), 0);
    coordinatorUnavailable = false;
    for (const challenge of ['revoked-during-io', 'same-current']) {
      current = true;
      const waiting = post(gateway.origin, route, consumerTls, '{}', headers(challenge));
      waiting.catch(() => {});
      const source = '/v1/sites/site-a/generations/1/outbound';
      const query = await post(gateway.origin, source + '/poll', sourceTls);
      assert.deepEqual(JSON.parse(query.body), {dispatch_request_cid: producerCid, challenge});
      const response = JSON.stringify({challenge});
      assert.equal((await post(gateway.origin, source + '/observations', sourceTls, response)).status, 200);
      const received = await waiting;
      if (revokeOnReply) {
        assert.equal(received.status, 404);
        revokeOnReply = false;
      } else {
        assert.equal(received.status, 200);
        assert.deepEqual(JSON.parse(received.body), {query: query.body, reply: response});
      }
      assert.equal(gateway.pending(), 0);
    }
    assert.equal(reads, 5);

    const source = '/v1/sites/site-a/generations/1/outbound';
    const parallel = ['first-reader', 'second-reader'].map(challenge =>
      post(gateway.origin, route, consumerTls, '{}', headers(challenge)));
    await bothReads;
    assert.equal(gateway.pending(), 2);
    const received = new Set();
    for (let index = 0; index < parallel.length; index++) {
      const query = await post(gateway.origin, source + '/poll', sourceTls);
      assert.equal(query.status, 200);
      const {challenge} = JSON.parse(query.body);
      assert.equal(received.has(challenge), false);
      received.add(challenge);
      assert.equal((await post(gateway.origin, source + '/observations', sourceTls,
        JSON.stringify({challenge}))).status, 200);
    }
    const replies = await Promise.all(parallel);
    assert.deepEqual(replies.map(reply => reply.status), [200, 200]);
    assert.deepEqual(replies.map(reply => JSON.parse(JSON.parse(reply.body).reply).challenge),
      ['first-reader', 'second-reader']);
    assert.equal(gateway.pending(), 0);
    assert.equal(reads, 9);

    const waitingOnClose = post(gateway.origin, route, consumerTls, '{}',
      headers('producer-stops-before-reply'), AbortSignal.timeout(5_000));
    waitingOnClose.catch(() => {});
    const inFlight = await post(gateway.origin, source + '/poll', sourceTls);
    assert.equal(inFlight.status, 200);
    assert.equal(JSON.parse(inFlight.body).challenge, 'producer-stops-before-reply');
    const closing = gateway.close();
    const refused = await waitingOnClose;
    assert.equal(refused.status, 503);
    assert.deepEqual(JSON.parse(refused.body), {error: 'current_unavailable'});
    assert.equal(await closing, true);
    assert.equal(gateway.pending(), 0);
    assert.equal(reads, 10);
  });

test('placed consumer current follows its original Work across status waiters',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'placed-work-current-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const consumer = '/v1/sites/site-b/generations/7/outbound';
    const sourceTls = {ca: material.ca, cert: material.siteCertificate, key: material.siteKey};
    const consumerTls = {ca: material.ca, cert: material.foreignCertificate,
      key: material.foreignKey};
    const custody = [];
    const gateway = await startAdoptedHttpsOutboundSiteGateway({
      key: material.serverKey.toString(),
      cert: material.serverCertificate.toString(),
      ca: material.ca.toString(),
      peers: [
        {fingerprint: material.siteFingerprint, site_key: 'site-a', site_generation: 1},
        {fingerprint: new X509Certificate(material.foreignCertificate).fingerprint256,
          site_key: 'site-b', site_generation: 7},
      ],
    }, {control, receiveRetainedInput: report => custody.push(report.saved.wire)});
    t.after(() => gateway.close());
    const ok = value => ({$tag: 1, _0: value});
    const reads = [];
    let entered;
    let finish;
    const observations = [];
    const workDelivery = bindPlacedFileGatewayDelivery(gateway,
      async (expected, consumerCid, site, generation, queryId, signal) => {
        assert.equal(site, 'site-b');
        assert.equal(generation, 7);
        assert.equal(consumerCid, expected);
        reads.push(queryId);
        entered.resolve();
        try {
          await finish.promise;
          signal.throwIfAborted();
          return ok({query: JSON.stringify({challenge: queryId}),
            reply: JSON.stringify({retained: queryId})});
        } finally {
          assert.equal(signal.aborted, queryId === 'close');
        }
      });
    for (const operation of ['dispatch', 'query', 'close']) {
      entered = Promise.withResolvers();
      finish = Promise.withResolvers();
      const request = dispatch({dispatchId: 'work-current-' + operation,
        siteKey: 'site-b', siteGeneration: 7});
      const identity = control.identity(request);
      const stop = new AbortController();
      t.after(() => stop.abort());
      const observe = (site, generation, response) => {
        assert.equal(site, 'site-b');
        assert.equal(generation, 7);
        observations.push(response);
        return ok({identity});
      };
      const receive = operation === 'dispatch'
        ? workDelivery.send(control.pollJson(request, control.prepareInputBinding('{}')),
          observe, identity, stop.signal)
        : workDelivery.observe(request, observe, identity, stop.signal);
      receive.catch(() => {});
      const headers = id => ({'actql-dispatch-cid': id,
        'actql-retained-current-query': operation});
      const route = consumer + '/retained-consumer-current';
      assert.equal((await post(gateway.origin, route, consumerTls, '{}',
        headers(physicalCid('foreign-consumer')))).status, 404);
      const awaiting = post(gateway.origin, route, consumerTls, '{}', headers(identity),
        operation === 'close' ? AbortSignal.timeout(5_000) : undefined);
      awaiting.catch(() => {});
      await entered.promise;
      const otherPeer = await post(gateway.origin, route, sourceTls, '{}', headers(identity));
      assert.equal(otherPeer.status, 404);
      assert.equal(gateway.pending(), 1);
      if (operation === 'close') {
        const closing = gateway.close();
        finish.resolve();
        const observed = await awaiting;
        assert.equal(observed.status, 503);
        assert.deepEqual(JSON.parse(observed.body), {error: 'current_unavailable'});
        await assert.rejects(receive, {code: 'OutboundSiteGatewayClosed'});
        assert.equal(await closing, true);
        assert.equal(gateway.pending(), 0);
        continue;
      }
      if (operation === 'query') stop.abort();
      finish.resolve();
      const observed = await awaiting;
      if (operation === 'dispatch') {
        assert.equal(observed.status, 200);
        assert.deepEqual(JSON.parse(observed.body), {query: JSON.stringify({challenge: operation}),
          reply: JSON.stringify({retained: operation})});
        const site = runtime.siteControl.create({key: 'site-b', generation: 7,
          runtimeRevision: cid('a'), maxConcurrentOperations: 4, maxConcurrentTransfers: 4,
          maxRetainedBytes: 1_048_576n, maxExecutionBytes: 1_048_576n});
        const siteStore = openSqliteDispatchJournal(join(root, 'consumer'), {
          siteKey: 'site-b', siteGeneration: 7, runtimeRevision: cid('a'),
        });
        t.after(() => siteStore.close());
        const dispatched = await post(gateway.origin, consumer + '/poll', consumerTls);
        const delivered = control.pollDispatchRequest(control.admitPollDispatch(dispatched.body));
        assert.equal(control.identity(delivered), identity);
        const record = siteStore.accept(control.prepareAdmission(control.createJournal(site),
          delivered), delivered, control);
        const accept = await post(gateway.origin, consumer + '/observations', consumerTls,
          control.replyJson(record));
        assert.equal(accept.status, 200);
        siteStore.advance(control.prepareProvisioning(record, control.registerExecutionCapability({
          site, runtimeBundleCid: cid('a'), connectorRegistration: 'local',
          connectorRevision: 'local/1', strategyRevision: 'strategy/1',
          operationCapabilityCid: cid('4'),
        })), record, control);
        siteStore.advance(control.prepareExecution(record), record, control);
        siteStore.advance(control.prepareSettled(record), record, control);
        const terminal = await post(gateway.origin, consumer + '/observations', consumerTls,
          control.statusJson(record, undefined, undefined, undefined));
        assert.equal(terminal.status, 200);
        assert.deepEqual(await receive, {identity});
        assert.equal(gateway.pending(), 0);
        assert.deepEqual(await post(gateway.origin, route, consumerTls, '{}', headers(identity)), observed);
      } else {
        assert.equal(observed.status, 200);
        await assert.rejects(receive, {name: 'AbortError'});
      }
      const returnWork = workDelivery.prepareCleanup(request, true, observe, () => true);
      assert.equal(await returnWork(undefined, true), true);
      assert.equal((await post(gateway.origin, route, consumerTls, '{}', headers(identity))).status, 404);
      assert.equal(gateway.pending(), 0);
    }
    assert.deepEqual(reads, ['dispatch', 'dispatch', 'query', 'close']);
    assert.equal(observations.length, 2);
    assert.deepEqual(custody, []);
  });

test('placed File plan reports return only to the matching Work over mTLS',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'placed-file-plan-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const producer = dispatch({dispatchId: 'work-file-producer'});
    const source = '/v1/sites/site-a/generations/1/outbound';
    const gateway = await startAdoptedHttpsOutboundSiteGateway({
      key: material.serverKey.toString(),
      cert: material.serverCertificate.toString(),
      ca: material.ca.toString(),
      peers: [
        {fingerprint: material.siteFingerprint, site_key: 'site-a', site_generation: 1},
        {fingerprint: new X509Certificate(material.foreignCertificate).fingerprint256,
          site_key: 'site-b', site_generation: 7},
      ],
    }, {control});
    t.after(() => gateway.close());
    const fromSite = (path, body) =>
      postFromSiteProcess(root, gateway.origin, source + path, 'site', body);
    const admitted = [];
    const request = (edge, signal) => {
      const envelope = JSON.stringify({edge});
      const plan = gateway.retainedPlan({dispatch: producer, signal, original: {
        envelope,
        admit({wire, cid}) {
          assert.equal(cid, physicalCid(wire));
          if (wire !== envelope) throw new Error('ForeignTransfer');
          admitted.push(edge);
          return {edge};
        },
      }});
      plan.catch(() => {});
      return plan;
    };
    const left = request('edge-left');
    const right = request('edge-right');
    assert.equal(gateway.pending(), 2);
    const first = await fromSite('/poll');
    assert.deepEqual(JSON.parse(first.body), {edge: 'edge-left'});
    assert.equal((await postFromSiteProcess(root, gateway.origin, source + '/observations',
      'foreign', first.body)).status, 404);
    assert.deepEqual(admitted, []);
    assert.ok((await fromSite('/observations', '{"edge":"unselected"}')).status >= 400);
    assert.equal(gateway.pending(), 2);
    assert.equal((await fromSite('/observations', first.body)).status, 200);
    assert.deepEqual(await left, {edge: 'edge-left'});
    const second = await fromSite('/poll');
    assert.deepEqual(JSON.parse(second.body), {edge: 'edge-right'});
    assert.equal((await fromSite('/observations', second.body)).status, 200);
    assert.deepEqual(await right, {edge: 'edge-right'});
    assert.deepEqual(admitted, ['edge-left', 'edge-right']);
    const stop = new AbortController();
    const stopped = request('edge-stopped', stop.signal);
    const third = await fromSite('/poll');
    stop.abort();
    await assert.rejects(stopped, {name: 'AbortError'});
    assert.ok((await fromSite('/observations', third.body)).status >= 400);
    assert.equal(gateway.pending(), 0);
    assert.deepEqual(admitted, ['edge-left', 'edge-right']);
  });

test('placed File transfer report waits for custody of the original receipt',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'placed-file-transfer-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const producer = dispatch({dispatchId: 'work-file-transfer-producer'});
    const source = '/v1/sites/site-a/generations/1/outbound';
    const gateway = await startAdoptedHttpsOutboundSiteGateway({
      key: material.serverKey.toString(),
      cert: material.serverCertificate.toString(),
      ca: material.ca.toString(),
      peers: [{fingerprint: material.siteFingerprint, site_key: 'site-a', site_generation: 1}],
    }, {control});
    t.after(() => gateway.close());
    const fromSite = (path, body) =>
      postFromSiteProcess(root, gateway.origin, source + path, 'site', body);
    const reports = [];
    const report = JSON.stringify({transfer: 'saved-transfer-a', receipt: 'saved-receipt-a'});
    const envelope = JSON.stringify({plan: 'saved-plan-a'});
    const transfer = gateway.retainedTransfer({dispatch: producer, original: {
      envelope,
      admit({wire, cid}) {
        assert.equal(cid, physicalCid(wire));
        if (wire !== report) throw new Error('ForeignTransfer');
        return JSON.parse(wire);
      },
      receive(receipt) {
        reports.push(receipt);
        if (reports.length === 1) throw new Error('CustodyUnconfirmed');
        return receipt.receipt;
      },
    }});
    transfer.catch(() => {});
    assert.equal((await fromSite('/poll')).body, envelope);
    assert.ok((await fromSite('/observations', '{"receipt":"foreign"}')).status >= 400);
    assert.deepEqual(reports, []);
    assert.equal((await fromSite('/observations', report)).status, 503);
    assert.equal(gateway.pending(), 1);
    const currentEnvelope = JSON.stringify({plan: 'saved-plan-a', query_id: 'current-a'});
    const currentReport = JSON.stringify({receipt: 'saved-receipt-a', query_id: 'current-a'});
    const current = gateway.retainedCurrent({dispatch: producer, original: {
      transferEnvelope: envelope,
      envelope: currentEnvelope,
      admit({wire, cid}) {
        assert.equal(cid, physicalCid(wire));
        if (wire !== currentReport) throw new Error('ForeignQuery');
        return JSON.parse(wire);
      },
    }});
    current.catch(() => {});
    assert.equal((await fromSite('/poll')).body, currentEnvelope);
    assert.ok((await fromSite('/observations',
      '{"receipt":"saved-receipt-a","query_id":"older"}')).status >= 400);
    assert.equal(gateway.pending(), 2);
    assert.equal((await fromSite('/observations', currentReport)).status, 200);
    assert.deepEqual(await current, JSON.parse(currentReport));
    assert.deepEqual(reports, [JSON.parse(report)]);
    assert.equal(gateway.pending(), 1);
    assert.equal((await fromSite('/observations', report)).status, 200);
    assert.equal(await transfer, 'saved-receipt-a');
    assert.deepEqual(reports, [JSON.parse(report), JSON.parse(report)]);
    assert.equal(gateway.pending(), 0);
    assert.ok((await fromSite('/observations', report)).status >= 400);
    assert.equal(reports.length, 2);
  });

test('Site admission polls the exact mTLS peer once and retires refused or expired queries',
  {timeout: 15_000}, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'site-admission-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const gateway = await startAdoptedHttpsOutboundSiteGateway({
      key: material.serverKey, cert: material.serverCertificate, ca: material.ca,
      peers: [
        {fingerprint: material.siteFingerprint, site_key: 'site-a', site_generation: 1},
        {fingerprint: new X509Certificate(material.foreignCertificate).fingerprint256,
          site_key: 'site-a', site_generation: 2},
      ],
    }, {control, idlePollMilliseconds: 10});
    t.after(() => gateway.close());
    const from = (generation, path, body, headers) =>
      post(gateway.origin, `/v1/sites/site-a/generations/${generation}/outbound/${path}`, {
        ca: material.ca,
        key: generation === 1 ? material.siteKey : material.foreignKey,
        cert: generation === 1 ? material.siteCertificate : material.foreignCertificate,
      }, body, headers);
    let admissions = 0;
    const observe = (id, {timeoutMilliseconds = 3000, signal} = {}) => {
      const envelope = JSON.stringify({query: id});
      const requestCid = physicalCid(envelope);
      const headers = {'actql-site-admission-request': requestCid};
      const response = accepting => JSON.stringify({request_cid: requestCid, accepting});
      const pending = gateway.observeSiteAdmission({
        siteKey: 'site-a', siteGeneration: 2, requestCid, envelope,
        timeoutMilliseconds, signal,
        admit(body) {
          admissions += 1;
          if (body === response(true)) return true;
          if (body === response(false)) return false;
          throw new Error('ForeignSiteAdmissionReply');
        },
      });
      return {envelope, pending, headers, response};
    };
    const ready = observe('ready');
    assert.equal((await from(1, 'poll')).status, 204);
    assert.equal((await from(1, 'observations', ready.response(true), ready.headers)).status, 404);
    assert.equal((await from(2, 'observations', ready.response(true), ready.headers)).status, 404);
    assert.equal(admissions, 0);
    assert.equal((await from(2, 'poll')).body, ready.envelope);
    assert.equal((await from(2, 'poll')).status, 204);
    assert.equal((await from(2, 'observations', ready.response(true), ready.headers)).status, 200);
    assert.equal(await ready.pending, true);
    assert.equal((await from(2, 'observations', ready.response(true), ready.headers)).status, 404);
    assert.equal(admissions, 1);

    for (const positiveFromPriorRequest of [false, true]) {
      const refused = observe(`refused-${positiveFromPriorRequest}`);
      assert.equal((await from(2, 'poll')).body, refused.envelope);
      const body = positiveFromPriorRequest ? ready.response(true) : refused.response(false);
      await from(2, 'observations', body, refused.headers);
      assert.equal(await refused.pending, false);
      assert.equal((await from(2, 'poll')).status, 204);
    }

    const expired = observe('expired', {timeoutMilliseconds: 100});
    assert.equal((await from(2, 'poll')).body, expired.envelope);
    await new Promise(resolve => setTimeout(resolve, 150));
    assert.equal(await expired.pending, false);
    assert.equal((await from(2, 'observations', expired.response(true), expired.headers)).status, 404);
    const cancelled = new AbortController();
    const pending = observe('cancelled', {signal: cancelled.signal});
    assert.equal((await from(2, 'poll')).body, pending.envelope);
    cancelled.abort();
    assert.equal(await pending.pending, false);
    assert.equal(gateway.pending(), 0);
    assert.equal((await from(2, 'poll')).status, 204);
    const closing = observe('closing');
    assert.equal(await gateway.close(), true);
    assert.equal(await closing.pending, false);
    assert.equal(admissions, 3);
  });
