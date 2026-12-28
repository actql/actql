import assert from 'node:assert/strict';
import {createHook} from 'node:async_hooks';
import {execFileSync} from 'node:child_process';
import {createPrivateKey, generateKeyPairSync, sign} from 'node:crypto';
import {realpathSync} from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {join, relative, resolve} from 'node:path';
import {setTimeout as waitFor} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {signCheckpointAnswer} from '@actql/sdk';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {adoptedDirectModelProfile, adoptedDirectModelProgram as task, checkAdoptedDirectModelRequest,
  directChatLogicalResultCid, directModelMetadataPeer, directPartialResponseBody, directProviderRefusalBody, expectedDirectModelResult,
  installedDirectDependencyClosure, isAdoptedDirectModelCase} from './direct-model-physical.fixture.mjs';
import {countAdoptedDirectWork, readAdoptedDirectModel, readDirectRawDenial} from './adopted-direct-model-observation.fixture.mjs';
import {observeOwnScopedStateFds} from './conformance.mjs';

const [phase, prepare, sourceSha, caseId] = process.argv.slice(2);
assert(isAdoptedDirectModelCase(caseId));
const profile = adoptedDirectModelProfile(caseId);
assert(phase === caseId || phase === 'cold');
const fresh = phase === caseId, project = resolve('.state'), modules = resolve('node_modules');
const responseLost = caseId.endsWith('-response-loss');
const rawDenied = caseId === 'direct-raw-denied';
const partial = caseId === 'direct-partial-raw';
const rateLimited = caseId.endsWith('-rate-limit');
const refused = rateLimited || caseId.endsWith('-complete-refusal');
const refusalStatus = rateLimited ? 429 : 503;
const unknown = responseLost || partial;
const peerHost = responseLost ? '127.0.0.1' : 'localhost';
const expectedStatus = rawDenied ? 'failed' : unknown ? 'needs_reconciliation' : 'succeeded';
assert.equal(realpathSync(modules), modules);
for (const name of ['@actql/provider-ai-sdk', '@actql/provider-http', 'ai', '@ai-sdk/openai']) {
  assert.throws(() => import.meta.resolve(name), {code: 'ERR_MODULE_NOT_FOUND'});
}
const entry = realpathSync(fileURLToPath(import.meta.resolve('@actql/node')));
assert.equal(relative(modules, entry), '@actql/node/index.mjs');
const directDependencyClosure = await installedDirectDependencyClosure(modules);
const {connect, open} = await import('@actql/node');
type Client = Awaited<ReturnType<typeof open>>;
type Run = Awaited<ReturnType<Client['attach']>>;
async function withDirectModelHttpsClient<T>(directory: string,
  exercise: (client: Awaited<ReturnType<typeof connect>>,
    setDeniedOperation: (operation?: 'read' | 'resolve') => void, endpoint: string) => Promise<T>) {
  const principal = 'numeric-operator';
  const account = await readFile(join(directory, 'source/account.json'));
  let selected = account;
  const host = await openInstalledRemoteHttpHost({directory,
    authenticate(header) {
      if (header === 'Bearer direct-checkpoint-fixture') return principal;
      if (header === 'Bearer direct-effect-reviewer' && caseId === 'direct-project-https') return directModelMetadataPeer;
    },
    authorization: {principal, connection: 'cli', realization: 'source-free-values',
      currentAccount: subject => subject === principal || subject === directModelMetadataPeer ? selected : undefined}});
  const certificate = await readFile('provider.crt');
  const previous = getCACertificates('default');
  const server = createServer({cert: certificate, key: await readFile('provider.key')}, host.handler);
  let remote: Awaited<ReturnType<typeof connect>> | undefined;
  try {
    setDefaultCACertificates([...previous, certificate.toString('utf8')]);
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    remote = await connect({mode: 'remote', durability: 'durable', endpoint, token: 'direct-checkpoint-fixture'});
    return await exercise(remote, operation => {
      if (operation === undefined) {
        selected = account;
        return;
      }
      const denied = JSON.parse(account.toString('utf8')) as {
        entries: Array<{entry_id: string; operation: {any_of: string[]}}>;
      };
      const id = operation === 'read' ? 'numeric-run' : 'direct-resolve';
      const grant = denied.entries.find(entry => entry.entry_id === id);
      assert(grant && grant.operation.any_of.includes(operation));
      grant.operation.any_of = grant.operation.any_of.filter(value => value !== operation);
      if (grant.operation.any_of.length === 0) {
        denied.entries = denied.entries.filter(entry => entry !== grant);
      }
      selected = Buffer.from(JSON.stringify(denied));
    }, endpoint);
  } finally {
    try {await remote?.close();}
    finally {
      try {
        server.closeAllConnections();
        if (server.listening) await new Promise<void>(resolve => server.close(() => resolve()));
        await host.close();
      } finally {setDefaultCACertificates(previous);}
    }
  }
}

if (fresh) {
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'provider.key',
    '-out', 'provider.crt', '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {stdio: 'ignore'});
}
let calls = 0, peerTcpAccepts = 0, peerTlsHandshakes = 0, peerSocketCloses = 0, peerServerName: string | null = null;
let directDnsStarted = 0, directDnsCompleted = 0, firstDns: number | undefined;
let ref: Run['ref'] | undefined, peerFailure: unknown, entered: ReturnType<typeof readAdoptedDirectModel> | undefined;
const server = createServer({cert: await readFile('provider.crt'), key: await readFile('provider.key')},
  async (request, response) => {
    calls++;
    try {
      assert.equal(calls, 1);
      assert(fresh && ref);
      assert.equal(request.method, 'POST');
      assert.equal(request.url, profile.path);
      assert.equal(request.socket.remoteAddress, '127.0.0.1');
      assert.equal(request.headers.host, `${peerHost}:${(server.address() as AddressInfo).port}`);
      entered = readAdoptedDirectModel(project, ref, 'before-response');
      let wire = '';
      for await (const chunk of request) {wire += chunk; assert(wire.length <= 32768);}
      checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire);
      if (responseLost) {
        response.destroy();
      } else if (partial) {
        response.writeHead(503, {'content-type': 'text/plain',
          'content-length': Buffer.byteLength(directProviderRefusalBody), 'x-request-id': 'installed-partial'});
        response.write(directPartialResponseBody);
        // The configured transport deadline owns retirement of the stalled peer.
      } else if (refused) {
        response.writeHead(refusalStatus, {'content-type': 'text/plain', 'x-request-id': 'installed-1'});
        response.end(directProviderRefusalBody);
      } else {
        response.writeHead(200, {'content-type': 'application/json', 'x-request-id': 'installed-1'});
        response.end(profile.response);
      }
    } catch (error) {
      peerFailure = error;
      response.destroy();
    }
  });
server.on('connection', socket => {
  peerTcpAccepts++;
  socket.once('close', () => peerSocketCloses++);
});
server.on('secureConnection', socket => {
  peerTlsHandshakes++;
  peerServerName = (socket as typeof socket & {servername?: string}).servername || null;
});
const oldPort = fresh ? 0 : Number(await readFile('endpoint.fixture', 'utf8'));
await new Promise<void>((done, fail) => {server.once('error', fail); server.listen(oldPort, '127.0.0.1', done);});
const port = (server.address() as AddressInfo).port;
const dns = createHook({init(id, type) {
  if (type !== 'GETADDRINFOREQWRAP') return;
  directDnsStarted++;
  firstDns ??= id;
}, after(id) {if (id === firstDns) directDnsCompleted++;}});

// Observe physical reads of the adopted credential, including complete FD
// retirement. Do not replace the file, Key, HTTP or SDK implementation.
const fs = process.getBuiltinModule('node:fs') as typeof import('node:fs');
const {openSync, closeSync, readSync} = fs;
const openCredentials = new Set<number>(), readCredentials = new Set<number>();
const credential = join(project, 'source/model.key');
let modelCredentialReads = 0;
let client: Client | undefined, succeeded = false, directResult;
let observedArtifactCid: string | undefined;
let failure: {error: unknown} | undefined;
let denial;
let peerClosedBeforeFirstClose = false;
const awaitPeerClose = async () => {
  for (let i = 0; peerSocketCloses === 0 && i < 100; i++) await waitFor(10);
  assert.equal(peerSocketCloses, 1);
};
let before: ReturnType<typeof countAdoptedDirectWork> | undefined;
try {
  if (fresh) {
    assert(prepare && sourceSha);
    await writeFile('endpoint.fixture', String(port), {flag: 'wx', mode: 0o600});
    execFileSync(process.execPath, [prepare, project, `https://${peerHost}:${port}${profile.path}`, sourceSha, caseId], {timeout: 30000});
  }
  fs.openSync = (...args: Parameters<typeof openSync>) => {
    const fd = openSync(...args);
    if (args[0] === credential) openCredentials.add(fd);
    return fd;
  };
  fs.closeSync = fd => {
    closeSync(fd);
    openCredentials.delete(fd);
    readCredentials.delete(fd);
  };
  fs.readSync = ((...args: Parameters<typeof readSync>) => {
    const count = readSync(...args);
    const fd = args[0];
    if (count > 0 && openCredentials.has(fd) && !readCredentials.has(fd)) {
      modelCredentialReads++;
      readCredentials.add(fd);
    }
    return count;
  }) as typeof readSync;
  before = countAdoptedDirectWork(project);
  // The signed dispatch checks egress before Raw capture admission. A denied
  // capture must not read the credential or enter the Model call.
  const originalCounts = {starts: fresh || rawDenied ? 0 : 1, credentialUses: fresh ? 0 : 1};
  assert.deepEqual(before, originalCounts);
  dns.enable();
  client = await open({stateDir: project, durability: 'durable'});
  const noWork = () => {
    assert.deepEqual([calls, directDnsStarted, directDnsCompleted, peerTcpAccepts, peerTlsHandshakes, modelCredentialReads],
      [0, 0, 0, 0, 0, 0]);
    assert.deepEqual(countAdoptedDirectWork(project), originalCounts);
  };
  const submissionRef = fresh ? client.newSubmission({nonce: 'installed-0'}) : JSON.parse(await readFile('submission-0.json', 'utf8'));
  let run: Run;
  if (fresh) {
    const checked = await client.check(task, {kind: 'program', scope: 'bound_input'});
    assert.equal((checked as {report: {verdict: string}}).report.verdict, 'verified', JSON.stringify(checked));
    noWork();
    if (caseId === 'direct-project-https') {
      await client.close();
      client = undefined;
      const submitted = await withDirectModelHttpsClient(project, async remote => {
        const original = await remote.start(task, {submissionRef});
        const waiting = await original.wait({signal: AbortSignal.timeout(5000)});
        assert.equal(waiting.status, 'waiting_checkpoint');
        return original.ref;
      });
      client = await open({stateDir: project, durability: 'durable'});
      run = await client.attach(submitted);
    } else {
      run = await client.start(task, {submissionRef});
    }
    ref = run.ref;
    await writeFile('run-0.json', JSON.stringify(ref), {flag: 'wx', mode: 0o600});
    await writeFile('submission-0.json', JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
    const waiting = await run.wait({signal: AbortSignal.timeout(5000)});
    assert.equal(waiting.status, 'waiting_checkpoint');
    noWork();
    const id = waiting.checkpoint?.id;
    assert(id, 'The waiting Run must expose its public checkpoint ID');
    const {items} = await client.checkpoints({checkpointId: id});
    assert.deepEqual(items.map(({kind, checkpointId}) => [kind, checkpointId]), [['model_invocation', id]]);
    if (caseId === 'direct-project' || caseId === 'direct-project-https') {
      const review = await client.reviewCheckpoint(items[0]);
      const originalRef = run.ref;
      await client.close();
      client = undefined;
      await withDirectModelHttpsClient(project, async (remote, setDeniedOperation, endpoint) => {
        assert.deepEqual((await remote.checkpoints({checkpointId: id})).items, items);
        assert.deepEqual((await remote.checkpoints({limit: 2})).items, items);
        assert.deepEqual(await remote.reviewCheckpoint(items[0]), review);
        if (caseId === 'direct-project-https') {
          await using peer = await connect({mode: 'remote', durability: 'durable', endpoint, token: 'direct-effect-reviewer'});
          assert.deepEqual((await peer.checkpoints({checkpointId: id})).items, []);
          const denied = {code: 'CheckpointReviewDenied', status: 403};
          await assert.rejects(peer.reviewCheckpoint(items[0]), denied);
          await assert.rejects(peer.reviewCheckpoint('sha256:' + 'f'.repeat(64)), denied);
          assert.throws(() => peer.newSubmission(), {code: 'SubmissionEpochUnavailable'});
          await assert.rejects(peer.attach(originalRef), {code: 'ClientConnectionDenied', status: 403});
        }
        await assert.rejects(remote.reviewCheckpoint(items[0], {maxBytes: 1}),
          {code: 'CheckpointReviewTooLarge'});
        setDeniedOperation('read');
        await assert.rejects(remote.checkpoints({checkpointId: id}), {code: 'ClientConnectionDenied'});
        await assert.rejects(remote.reviewCheckpoint(items[0]), {code: 'CheckpointReviewDenied'});
        setDeniedOperation();
        assert.deepEqual(await remote.reviewCheckpoint(items[0]), review);
      });
      client = await open({stateDir: project, durability: 'durable'});
      run = await client.attach(originalRef);
      assert.equal((await run.status()).status, 'waiting_checkpoint');
      noWork();
    }
    const reviewer = {keyId: 'direct-model-reviewer-key', reviewerId: 'direct-model-reviewer'};
    const wrong = generateKeyPairSync('ed25519').privateKey;
    const rejected = await client.resolveCheckpoints([{checkpoint: items[0], decision: 'approved'}],
      {signer: {...reviewer, sign: bytes => sign(null, bytes, wrong)}});
    assert.equal(rejected.results.length, 1);
    assert.equal(rejected.results[0].status, 'invalid');
    assert.match(JSON.stringify(rejected.results[0]), /ResolutionAuthenticationFailed/u);
    assert.equal((await run.status()).status, 'waiting_checkpoint');
    noWork();
    const signing = createPrivateKey(await readFile(join(project, 'source/direct-model-reviewer-key.pem')));
    const signed = await signCheckpointAnswer(items[0], 'approved',
      {...reviewer, sign: bytes => sign(null, bytes, signing)});
    const answer = (active: Pick<Client, 'resolveCheckpoints'>) => active.resolveCheckpoints([signed]);
    const approve = async (active: Pick<Client, 'resolveCheckpoints'>, target: Run) => {
      const approval = await answer(active);
      assert.deepEqual(approval.results.map(item => item.status), ['committed']);
      return target.wait({until: unknown ? undefined : 'terminal', signal: AbortSignal.timeout(10000)})
        .catch(error => {throw peerFailure ?? error;});
    };
    let completed;
    if (caseId === 'direct-project-https') {
      const originalRef = run.ref;
      await client.close();
      client = undefined;
      completed = await withDirectModelHttpsClient(project, async (remote, setDeniedOperation) => {
        const target = await remote.attach(originalRef);
        setDeniedOperation('resolve');
        await assert.rejects(answer(remote), {code: 'CheckpointAnswerDenied', status: 403});
        assert.equal((await target.status()).status, 'waiting_checkpoint');
        noWork();
        setDeniedOperation();
        const state = await approve(remote, target);
        assert.deepEqual((await answer(remote)).results.map(item => item.status), ['duplicate']);
        assert.equal(calls, 1);
        return state;
      });
      client = await open({stateDir: project, durability: 'durable'});
      run = await client.attach(originalRef);
    } else {
      completed = await approve(client, run);
    }
    if (peerFailure !== undefined) throw peerFailure;
    await writeFile('terminal-0.json', JSON.stringify(completed), {flag: 'wx', mode: 0o600});
    assert.equal(completed.status, expectedStatus, JSON.stringify(completed));
    if (rawDenied) assert.equal(entered, undefined);
    else assert(entered);
    if (unknown) {
      await awaitPeerClose();
      peerClosedBeforeFirstClose = true;
    }
  } else {
    ref = JSON.parse(await readFile('run-0.json', 'utf8')) as Run['ref'];
    run = await client.attach(ref);
    assert.deepEqual(run.ref, ref);
  }
  const current = await run.status();
  assert.equal(current.status, expectedStatus);
  const result = run.result('answer');
  if (rawDenied) {
    assert.deepEqual([current.terminal_error?.code, current.control?.physical_stop, current.result_available],
      ['ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED', 'confirmed', false]);
    denial = {runId: current.run_id, revision: current.control!.revision, physicalStop: current.control!.physical_stop,
      code: current.terminal_error!.code, resultAvailable: current.result_available};
  }
  if (unknown || rawDenied) {
    assert.equal(current.result_available, false);
    assert.equal(current.control?.cancellation_requested, false);
    await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
  } else {
    const rows = await result.all();
    const description = await result.describe();
    directResult = {ref: description.ref, resultName: description.resultName, columns: description.columns, rows};
    assert.deepEqual(directResult, {ref, ...expectedDirectModelResult(caseId)});
    observedArtifactCid = description.resultArtifactCid;
  }
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.admission.ref, ref);
  if (!fresh) noWork();
  succeeded = true;
} catch (error) {
  failure = {error};
  console.error(JSON.stringify({phase, calls, peerTcpAccepts, peerTlsHandshakes, peerSocketCloses,
    modelCredentialReads, entered: entered !== undefined}));
} finally {
  try {await client?.close();}
  catch (error) {
    if (failure) console.error('First public close failed after the original error:', error);
    else failure = {error};
  } finally {
    dns.disable();
    fs.openSync = openSync;
    fs.closeSync = closeSync;
    fs.readSync = readSync;
    if (succeeded && !failure && fresh && !rawDenied && !peerClosedBeforeFirstClose) await awaitPeerClose();
    server.closeAllConnections();
    await new Promise<void>((done, fail) => server.close(error => error ? fail(error) : done()));
  }
}
if (failure) throw failure.error;
assert(succeeded && client && ref && before);
assert.equal(openCredentials.size, 0);
const {aliveAfterClose, scopedStateFd0} = observeOwnScopedStateFds([project]);
assert(aliveAfterClose && scopedStateFd0);
const after = countAdoptedDirectWork(project);
const started = after.starts - before.starts, checkedEgress = after.credentialUses - before.credentialUses;
const sends = fresh && !rawDenied ? 1 : 0;
assert.equal(started, sends);
assert.equal(checkedEgress, fresh ? 1 : 0);
const saved = rawDenied ? undefined : readAdoptedDirectModel(project, ref, caseId);
let logicalResultCid: string | undefined;
if (caseId === 'direct-project' || caseId === 'direct-project-https') {
  const inspection = new URL('../test-native-local-source-result.mjs', pathToFileURL(prepare));
  const {inspectNamedResultManifest}: typeof import('../test-native-local-source-result.mjs') = await import(inspection.href);
  const manifest = inspectNamedResultManifest(join(project, 'state/client.sqlite3'), ref.runDefinitionCid);
  const artifact = manifest.results.answer;
  assert.ok(artifact);
  assert.equal(artifact.result_artifact_cid, observedArtifactCid);
  logicalResultCid = artifact.logical_result_cid;
  assert.equal(logicalResultCid, directChatLogicalResultCid);
}
const denied = rawDenied ? readDirectRawDenial(project, ref) : undefined;
if (denied) assert.equal(denial!.runId, denied.runId);
if (fresh && saved) {
  const {runId, scopeCid, slotCid, attemptCid} = saved.journal;
  assert.deepEqual(entered!.journal, {runId, scopeCid, slotCid, attemptCid, state: 'Entered'});
}
const usageEvidenceCid = saved && 'usageEvidenceCid' in saved ? saved.usageEvidenceCid : undefined;
if (fresh && usageEvidenceCid !== undefined) {
  await writeFile('accounting-reference.json', JSON.stringify({
    attemptCid: saved!.journal.attemptCid, evidenceCid: usageEvidenceCid,
  }), {flag: 'wx', mode: 0o600});
}
if (refused || rawDenied) {
  await assert.rejects(readFile('accounting-reference.json'), {code: 'ENOENT'});
}
console.log(JSON.stringify({phase, directHttp: true, adoptedProject: true, calls, peerTcpAccepts, peerTlsHandshakes,
  peerSocketCloses, modelCredentialReads, originalModelStarts: started, directDnsStarted, directDnsCompleted,
  peerServerName, firstCloseReturned: true, aliveScopedFD0: scopedStateFd0, directDependencyClosure,
  originalRunDefinitionCid: ref.runDefinitionCid, originalAuthorityScopeCid: ref.authorityScopeCid,
  originalTerminalStatus: expectedStatus, directJournal: saved?.journal ?? {...denied, ...denial},
  directRaw: saved?.raw, directResult, logicalResultCid,
  ...(rawDenied ? {egressChecks: checkedEgress, directResultRefusal: 'ResultUnavailable'} : {}),
  ...(responseLost ? {directRawAbsent: true} : {}),
  ...(unknown ? {directResultRefusal: 'ResultUnavailable',
    ...(fresh ? {directPeerClosedBeforeFirstClose: peerClosedBeforeFirstClose} : {originalUnknown: true, zeroResend: true})} : {}),
  ...(refused ? {usageCaptures: 0} : {}),
  ...(fresh ? {checkedWithoutPhysicalWork: true,
    ...(usageEvidenceCid === undefined ? {} : {usageEvidenceCid})}
    : {...(unknown || rawDenied ? {} : {originalSavedFirst: true}), egressChecks: checkedEgress})}));
