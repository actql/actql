import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createPrivateKey, sign} from 'node:crypto';
import {once} from 'node:events';
import {mkdtemp, readFile, readdir, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {build} from 'esbuild';
import type {CheckpointSummary, Execution, RunReference, SignedCheckpointAnswer} from '@actql/sdk';

async function adoptedFiles(directory: string, endpoint: string, ca: string, selection: 'system' | 'configured') {
  const [{nativeLocalDefaultAssets, workerdRuntimeOriginals}, {canonicalJson, contentCid},
    {prepareNativeNumericOperator}, {configureModelTask}, {writeAdoptedModelAuthorization}, model] = await Promise.all([
    import('../../scripts/native-cli-default-assets.mjs'), import('../../scripts/fixtures/configuration-wire.mjs'),
    import('../../scripts/test-native-cli-source-free-install.mjs'), import('../../scripts/native-cli-model-scenario.mjs'),
    import('../../scripts/fixtures/adopted-model-authorization.mjs'), import('../../scripts/fixtures/direct-model-physical.fixture.mjs'),
  ]);
  const originals = workerdRuntimeOriginals('a'.repeat(40));
  const layout = Object.fromEntries([...nativeLocalDefaultAssets()].map(([role, body]) => [role, body.toString('utf8')]));
  const assets = {'result-policy': layout['result-policy'], ...layout};
  const hostHome = '/home/worker';
  const stateParent = hostHome + '/state';
  const source = stateParent + '/source';
  const caPath = source + '/provider.crt';
  await prepareNativeNumericOperator({project: directory, assets, libraries: {sqlite: '/unused-sqlite',
    crypto: '/unused-crypto'}, runtimeWire: originals.wire, maxRows: 16, additionalResultNames: ['answer']});
  const original = JSON.parse(await readFile(new URL('../../scripts/fixtures/public-model-task-signed64.json', import.meta.url), 'utf8'));
  const contract = (name: string, type: string) => ({type: 'object', nullable: false,
    additional_properties: false, fields: {[name]: {type, nullable: false}}});
  const input = contract('text', 'string'), output = contract('answer', 'boolean');
  const promptBody = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions: 'Return the exact boolean.'}};
  const prompt = {...promptBody, self_cid: contentCid(promptBody)};
  const task = {...original.task, input_contract: input, input_schema_cid: contentCid(input),
    output_contract: output, output_schema_cid: contentCid(output), prompt_template_cid: prompt.self_cid};
  const profile = model.adoptedDirectModelProfile('direct-project');
  const configured = await configureModelTask({project: directory, endpoint, certPath: caPath,
    dataPolicy: assets['result-policy'], runtimeSha256: originals.sha256,
    selection: {prefix: 'model', taskId: 'model-task:first.v1', model: profile.model,
      token: model.adoptedDirectModelCredential, provider: 'models/http', apiMode: 'chat-completions'},
    itemCount: 1, projectRegistry: false, originalTask: {prompt, task}});
  const principal = 'numeric-operator';
  const authorization = await writeAdoptedModelAuthorization(directory, principal, 'cli');
  const read = async (name: string) => JSON.parse(await readFile(join(directory, name), 'utf8'));
  const [account, configuration, environment, policy, run, store] = await Promise.all([
    read('account.json'), read('operator.json'), read('environment.json'), read('model-policy.json'), read('run.json'), read('store.json'),
  ]);
  store.root = stateParent + '/results';
  run.native.run.store_authority_cid = contentCid(store);
  environment.model_task_contracts = [configured.task];
  Object.assign(environment.host_policy_profile.capacity, {max_model_request_bytes_per_item: 32768,
    max_model_input_tokens_per_item: 256, max_model_total_duration_ms: 6000});
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = contentCid(environment);
  configuration.native.check_environment.evidence_bundle_cid = environment.evidence_bundle_cid;
  Object.assign(configuration.native.local, {state_parent: stateParent, managed_root: stateParent,
    model_http_installations: [configured.installation], model_authorization_file: authorization.file});
  configuration.native.local.installation_files.push(...configured.files, ...authorization.files);
  configuration.native.local.installation_files.sort();
  const permit = (entry_id: string, resource: string, operation: string, channel = 'cli', subject = principal,
    outcome = 'allow') => ({entry_id, outcome, exclusions: [], principal: {any_of: [subject]},
    connection: {any_of: [channel]}, resource: {any_of: [resource]}, operation: {any_of: [operation]}});
  account.entries.push(permit('model-fixture-issuer', 'credential/' + authorization.issuer, 'issue'),
    permit('model-fixture-raw', configured.task.contract_cid!, 'model_raw_capture', 'models/http'),
    permit('model-fixture-review', 'run', 'resolve'),
    permit('model-fixture-attest', 'key/' + authorization.hostKey, 'sign', 'cli', authorization.attester),
    permit('model-fixture-infer', configured.task.contract_cid!, 'infer', 'models/http', principal, 'delegate'));
  account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
  if (selection === 'system') {
    delete policy.ca_path;
    delete policy.connect_timeout_ms;
    policy.tls_authority = 'system_ca';
  }
  const files: Record<string, string> = Object.fromEntries(await Promise.all((await readdir(directory)).map(async name =>
    [source + '/' + name, await readFile(join(directory, name), 'utf8')])));
  delete files[source + '/operator.json'];
  for (const [name, value] of Object.entries({'config.json': configuration, 'account.json': account,
    'environment.json': environment, 'model-policy.json': policy, 'run.json': run, 'store.json': store})) {
    files[source + '/' + name] = canonicalJson(value);
  }
  if (selection === 'configured') files[caPath] = ca;
  files[hostHome + '/.config/actql/host.json'] = canonicalJson({version: 'actql-host/0.1'});
  return {files, originals, program: model.adoptedDirectModelProgram, expected: model.expectedDirectModelResult('direct-project'),
    reviewer: createPrivateKey(files[source + '/direct-model-reviewer-key.pem'])};
}

test('Workerd Model HTTPS uses installation trust and returns the original transport',
  {timeout: 110_000}, async t => {
    const dir = await mkdtemp(join(tmpdir(), 'actql-workerd-model-'));
    const ca = join(dir, 'cert.pem');
    const key = join(dir, 'key.pem');
    t.after(() => rm(dir, {recursive: true, force: true}));
    execFileSync('/usr/bin/openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes',
      '-days', '2', '-subj', '/CN=ActQL Controlled Workerd Model', '-addext',
      'subjectAltName=IP:127.0.0.1', '-keyout', key, '-out', ca], {stdio: 'ignore', timeout: 15_000});
    const previous = process.env.NODE_EXTRA_CA_CERTS;
    process.env.NODE_EXTRA_CA_CERTS = ca;
    // Miniflare reads the installation trust when its module is first loaded.
    const [{Miniflare, convertV4MiniflareOptions}, {checkWorkerNodeBuiltins, runtimeProfile}] =
      await Promise.all([import('miniflare'), import('./runtime.mjs')]).finally(() => {
        if (previous === undefined) delete process.env.NODE_EXTRA_CA_CERTS;
        else process.env.NODE_EXTRA_CA_CERTS = previous;
      });

    const requests: {method: string | undefined; path: string | undefined; authorization: string | undefined; body: string}[] = [];
    const requestBodies: Buffer[] = [];
    let handshakes = 0;
    let installedReply: string | undefined;
    let markClosed!: () => void;
    const peerClosed = new Promise<void>(resolve => {markClosed = resolve;});
    const server = createServer({key: await readFile(key), cert: await readFile(ca)}, async (request, response) => {
      const parts: Buffer[] = [];
      for await (const part of request) parts.push(part);
      const bytes = Buffer.concat(parts);
      requestBodies.push(bytes);
      requests.push({method: request.method, path: request.url, authorization: request.headers.authorization,
        body: bytes.toString('utf8')});
      response.writeHead(200, {'content-type': 'application/json'});
      if (request.url === '/deadline') {
        response.on('close', markClosed);
        response.flushHeaders();
      } else if (request.url === '/v1/chat/completions' && installedReply !== undefined) {
        response.end(installedReply);
      } else {
        response.end('{"answer":true}');
      }
    });
    server.on('secureConnection', () => {handshakes++;});
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    t.after(async () => {
      server.closeAllConnections();
      if (server.listening) await new Promise<void>(resolve => server.close(() => resolve()));
    });
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const origin = `https://127.0.0.1:${address.port}`;

    const {outputFiles: [worker]} = await build({stdin: {resolveDir: import.meta.dirname, contents: `
      import {workerdHttp} from './host-http.mjs';
      import {instantiate} from '../../_build/workers/modules/bridge.mjs';
      const http = workerdHttp(instantiate({hashSeed: 1}));
      export default {async fetch(request) {
        const {endpoint, customCa, connectMs, timeout, maximum = 128, body: requestBody = '{"prompt":"original"}'} = await request.json();
        let port;
        try {
          port = await http.prepareModel(customCa ? new Uint8Array([1]) : undefined, connectMs,
            timeout, maximum, 256, 64, 8, 2048, ['content-type'], 'POST', endpoint,
            ['authorization', 'content-type'], ['Bearer owned-test-model', 'application/json'], requestBody);
        } catch (error) {return Response.json({refused: error.code ?? error.message});}
        let body = '', status, interrupted = false;
        try {
          const response = await port.invoke();
          status = response.status;
          const reader = response.body.getReader();
          try {
            for (;;) {
              const part = await reader.read();
              if (part.done) break;
              body += new TextDecoder().decode(part.value);
            }
          } finally {reader.releaseLock();}
        } catch {interrupted = true;}
        return Response.json({status, body, interrupted, returned: await port.cleanup()});
      }};`}, bundle: true, platform: 'browser', format: 'esm', write: false, minify: true});
    checkWorkerNodeBuiltins(worker.text);
    const runtime = new Miniflare(convertV4MiniflareOptions({...runtimeProfile, modules: true, script: worker.text}));
    t.after(() => runtime.dispose());
    async function dispatch(path: string, options: {customCa?: boolean; connectMs?: number; timeout: number; maximum?: number; body?: string}) {
      const response = await runtime.dispatchFetch('http://worker.test/', {method: 'POST',
        body: JSON.stringify({endpoint: origin + path, ...options}), signal: AbortSignal.timeout(15_000)});
      assert.equal(response.status, 200, await response.clone().text());
      return response.json();
    }
    await t.test('physical port refuses original custom transport rules and returns a timed out request', async () => {
      for (const policy of [{customCa: true}, {connectMs: 100}, {customCa: true, connectMs: 100}]) {
        assert.deepEqual(await dispatch('/refused', {...policy, timeout: 4000}), {refused: 'MoonBitHostFailure'});
      }
      assert.equal(handshakes, 0);
      assert.deepEqual(requests, []);
      assert.deepEqual(await dispatch('/completed', {timeout: 4000}),
        {status: 200, body: '{"answer":true}', interrupted: false, returned: true});
      assert.deepEqual(await dispatch('/deadline', {timeout: 1500}),
        {status: 200, body: '', interrupted: true, returned: true});
      await Promise.race([peerClosed, once(AbortSignal.timeout(5000), 'abort').then(() => {
        assert.fail('The timed out response stayed open at the TLS peer');
      })]);
      assert.ok(handshakes > 0);
      assert.deepEqual(requests, ['/completed', '/deadline'].map(path => ({method: 'POST', path,
        authorization: 'Bearer owned-test-model', body: '{"prompt":"original"}'})));
    });

    await t.test('direct Model text keeps its UTF-8 byte boundary before physical start', async () => {
      const sent = requests.length;
      const connections = handshakes;
      const body = 'é' + 'x'.repeat(6);
      assert.equal(Buffer.byteLength(body), 8);
      assert.deepEqual(await dispatch('/direct-too-large', {timeout: 4000, maximum: 7, body}),
        {refused: 'InvalidInstalledModelHttp'});
      assert.equal(requests.length, sent);
      assert.equal(handshakes, connections);
      assert.deepEqual(await dispatch('/direct-at-limit', {timeout: 4000, maximum: 8, body}),
        {status: 200, body: '{"answer":true}', interrupted: false, returned: true});
      assert.deepEqual(requestBodies[sent], Buffer.from(body));
      const loneSurrogate = String.fromCharCode(0xD800);
      assert.deepEqual(await dispatch('/direct-replacement-too-large', {timeout: 4000, maximum: 2, body: loneSurrogate}),
        {refused: 'InvalidInstalledModelHttp'});
      assert.deepEqual(await dispatch('/direct-replacement-at-limit', {timeout: 4000, maximum: 3, body: loneSurrogate}),
        {status: 200, body: '{"answer":true}', interrupted: false, returned: true});
      // The original admission counts the replacement extent. Workerd's
      // Request owns the encoding of an isolated UTF-16 surrogate on the wire.
      assert.equal(requestBodies[sent + 1].byteLength, 3);
      assert.equal(requests.length, sent + 2);
    });

    await t.test('the installed Operator resolves the original Model checkpoint and reopens its result', async installedTest => {
      const [{signCheckpointAnswer}, {directChatRequest, directChatResponse, directChatLogicalResultCid}] = await Promise.all([
        import('@actql/sdk'), import('../../scripts/fixtures/direct-model-physical.fixture.mjs'),
      ]);
      installedReply = directChatResponse;
      const installedHttp = fileURLToPath(new URL('./host-http.mjs', import.meta.url));
      const observer = fileURLToPath(new URL('./installed-journal-observer.fixture.mjs', import.meta.url));
      const {outputFiles: [installed]} = await build({
        entryPoints: [fileURLToPath(new URL('./adopted-model-http.fixture.mjs', import.meta.url))],
        bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
        plugins: [{name: 'observe-model-journal', setup(builder) {
          builder.onResolve({filter: /\/_build\/workers\/modules\/bridge\.mjs$/}, args =>
            args.importer === installedHttp ? {path: observer} : undefined);
        }}],
      });
      checkWorkerNodeBuiltins(installed.text);
      const active = new Miniflare(convertV4MiniflareOptions({...runtimeProfile, modules: true, script: installed.text}));
      try {
        type View = {state: {run_id: string; revision: number; status: string; control?: {physical_stop?: string}};
          ref: RunReference; rows?: unknown; resultArtifactCid?: string; logicalResultCid?: string};
        type Response = View & {summary: CheckpointSummary; starts: RunReference[]; snapshot: View;
          modelRows: number; evidence: {namespace: string; key: string; digest: string}[];
          cancellation?: Awaited<ReturnType<Execution['cancel']>>;
          recoveredCancellation?: Awaited<ReturnType<Execution['lookupCancellation']>>;
          resolution: {signed: SignedCheckpointAnswer[]; results: {status: string}[]}};
        const send = async (path: string, body: unknown): Promise<Response> => {
          const response = await active.dispatchFetch('http://worker.test/' + path, {method: 'POST',
            body: JSON.stringify(body), signal: AbortSignal.timeout(25_000)});
          assert.equal(response.status, 200, await response.clone().text());
          return response.json() as Promise<Response>;
        };
        const endpoints = origin + '/v1/chat/completions';
        const materials = await adoptedFiles(join(dir, 'system'), endpoints, await readFile(ca, 'utf8'), 'system');
        const sent = requests.length;
        const {reviewer, expected, ...adoption} = materials;
        const credentialPath = '/home/worker/state/source/model.key';
        // The selected profile has a separate 4096-byte header budget.
        const headerOverhead = 'authorization'.length + 'Bearer '.length +
          'content-type'.length + 'application/json'.length;
        const atHeaderLimit = 'm'.repeat(4096 - headerOverhead);
        const atFileLimit = 'm'.repeat(4095);
        assert.ok(adoption.files[credentialPath]);
        const waiting = await send('submit', {...adoption,
          files: {...adoption.files, [credentialPath]: atHeaderLimit + '\n'},
        });
        assert.equal(waiting.state.status, 'waiting_checkpoint');
        assert.equal(waiting.summary.kind, 'model_invocation');
        assert.deepEqual(waiting.starts, [waiting.ref]);
        assert.equal(waiting.modelRows, 0);
        assert.equal(requests.length, sent);

        const signed = await signCheckpointAnswer(waiting.summary, 'approved', {keyId: 'direct-model-reviewer-key',
          reviewerId: 'direct-model-reviewer', sign: bytes => sign(null, bytes, reviewer)});
        const completed = await send('resolve', {ref: waiting.ref, signed});
        assert.deepEqual(completed.resolution.results.map(result => result.status), ['committed']);
        assert.deepEqual(completed.resolution.signed, [signed]);
        assert.equal(completed.snapshot.state.status, 'succeeded');
        assert.equal(completed.snapshot.state.control?.physical_stop, 'confirmed');
        assert.equal(completed.snapshot.state.run_id, waiting.state.run_id);
        assert.deepEqual(completed.snapshot.rows, expected.rows);
        assert.match(completed.snapshot.resultArtifactCid ?? '', /^sha256:[a-f0-9]{64}$/u);
        assert.equal(completed.snapshot.logicalResultCid, directChatLogicalResultCid);
        assert.deepEqual(completed.evidence.map(({namespace}) => namespace),
          ['client_model_call_originals', 'client_model_call_settlements']);
        assert.equal(completed.evidence[0].key, completed.evidence[1].key);
        assert.match(completed.evidence[0].key, /^sha256:[a-f0-9]{64}$/u);
        assert.equal(requests.length, sent + 1);
        const request = requests[sent];
        assert.equal(request.method, 'POST');
        assert.equal(request.path, '/v1/chat/completions');
        assert.equal(request.body, directChatRequest);
        assert.ok(request.authorization === 'Bearer ' + atHeaderLimit);

        const restored = await send('reopen', {ref: waiting.ref});
        assert.deepEqual(restored.snapshot, completed.snapshot);
        assert.deepEqual(restored.evidence, completed.evidence);
        assert.deepEqual(restored.starts, []);
        assert.equal(requests.length, sent + 1);
        installedTest.diagnostic(JSON.stringify({runId: restored.snapshot.state.run_id,
          revision: restored.snapshot.state.revision, attemptCid: restored.evidence[0].key,
          attemptSha256: restored.evidence[0].digest, settlementSha256: restored.evidence[1].digest,
          resultArtifactCid: restored.snapshot.resultArtifactCid, logicalResultCid: restored.snapshot.logicalResultCid,
          stop: restored.snapshot.state.control?.physical_stop,
          modelRequests: 1, additionalRequests: requests.length - sent - 1, additionalStarts: restored.starts.length}));

        await installedTest.test('overlong headers or malformed installed credentials never enter HTTP', async () => {
          for (const credential of [atFileLimit + '\n', atFileLimit + '=\n', 'token\n\n', 'tok=en\n']) {
            const pending = await send('submit', {...adoption,
              files: {...adoption.files, [credentialPath]: credential},
            });
            const answer = await signCheckpointAnswer(pending.summary, 'approved', {
              keyId: 'direct-model-reviewer-key', reviewerId: 'direct-model-reviewer',
              sign: bytes => sign(null, bytes, reviewer),
            });
            const refused = await send('resolve', {ref: pending.ref, signed: answer});
            assert.deepEqual(refused.resolution.results.map(result => result.status), ['committed']);
            assert.equal(refused.snapshot.state.status, 'failed');
            assert.equal(refused.snapshot.state.control?.physical_stop, 'confirmed');
            assert.deepEqual(refused.snapshot.ref, pending.ref);
            assert.equal(refused.snapshot.rows, undefined);
            const cold = await send('reopen', {ref: pending.ref});
            assert.deepEqual(cold.snapshot, refused.snapshot);
            assert.deepEqual(cold.starts, []);
            assert.equal(requests.length, sent + 1);
          }
        });

        await installedTest.test('configured CA is refused before Workerd adoption or Model approval', async evidence => {
          const {reviewer: _reviewer, expected: _expected, ...configured} = await adoptedFiles(
            join(dir, 'configured'), endpoints, await readFile(ca, 'utf8'), 'configured');
          const response = await active.dispatchFetch('http://worker.test/unsupported-tls', {method: 'POST',
            body: JSON.stringify(configured), signal: AbortSignal.timeout(25_000)});
          assert.equal(response.status, 200, await response.clone().text());
          const refused = await response.json() as {
            initial: unknown; reopened: unknown; writes: unknown; starts: RunReference[];
          };
          assert.deepEqual(refused.initial, {code: 'LocalHostOpeningUnavailable', cleanupPending: false});
          assert.deepEqual(refused.reopened, refused.initial);
          assert.deepEqual(refused.writes, {adoption: 0, checkpoints: 0});
          assert.deepEqual(refused.starts, []);
          assert.equal(requests.length, sent + 1);
          evidence.diagnostic(JSON.stringify({...refused, modelRequests: 0}));
        });

        await installedTest.test('a failed initial credential projection closes the Journal and stays unavailable on reopen', async evidence => {
          const files = {...adoption.files};
          assert.ok(files['/home/worker/state/source/model.key']);
          delete files['/home/worker/state/source/model.key'];
          const response = await active.dispatchFetch('http://worker.test/missing-credential', {method: 'POST',
            body: JSON.stringify({...adoption, files}), signal: AbortSignal.timeout(25_000)});
          assert.equal(response.status, 200, await response.clone().text());
          const {initial, submission, adoptionRow, connections, writes, starts} = await response.json() as {
            initial: {openingFailure: unknown; connections: {opened: number; closed: number}; writes: unknown};
            submission: unknown; adoptionRow: {initialSha256: string; reopenedSha256: string};
            connections: {opened: number; closed: number};
            writes: unknown; starts: RunReference[];
          };
          assert.deepEqual(initial.openingFailure, {code: 'LocalHostOpeningUnavailable', cleanupPending: false});
          assert.ok(initial.connections.opened > 0);
          assert.equal(initial.connections.closed, initial.connections.opened);
          assert.deepEqual(initial.writes, {adoption: 1, credential: 0, attempts: 0});
          assert.deepEqual(submission, {code: 'SubmissionUnknown', cause: {code: 'ClientHostFailure', status: 500}});
          assert.match(adoptionRow.initialSha256, /^[a-f0-9]{64}$/u);
          assert.equal(adoptionRow.reopenedSha256, adoptionRow.initialSha256);
          assert.ok(connections.opened > initial.connections.opened);
          assert.equal(connections.closed, connections.opened);
          assert.deepEqual(writes, initial.writes);
          assert.deepEqual(starts, []);
          assert.equal(requests.length, sent + 1);
          evidence.diagnostic(JSON.stringify({adoptionRow, opening: initial.openingFailure, submission,
            initialConnections: initial.connections, connections, writes, modelRequests: 0, starts: starts.length}));
        });

        await installedTest.test('cancelling a waiting Model Run before approval retains its receipt without sending', async () => {
          const before = requests.length;
          const pending = await send('submit', adoption);
          assert.equal(pending.state.status, 'waiting_checkpoint');
          assert.equal(pending.summary.kind, 'model_invocation');
          assert.deepEqual(pending.starts, [pending.ref]);
          assert.equal(pending.modelRows, 0);
          assert.equal(requests.length, before);

          const cancelled = await send('cancel', {ref: pending.ref});
          const receipt = cancelled.cancellation;
          assert.equal(receipt?.kind, 'accepted', JSON.stringify(receipt));
          assert.equal(cancelled.snapshot.state.run_id, pending.state.run_id);
          assert.deepEqual(cancelled.snapshot.ref, pending.ref);
          assert.equal(cancelled.snapshot.state.status, 'cancelled');
          assert.equal(cancelled.snapshot.state.control?.physical_stop, 'confirmed');
          assert.equal(cancelled.snapshot.rows, undefined);
          assert.equal(cancelled.snapshot.resultArtifactCid, undefined);
          assert.deepEqual(cancelled.starts, []);
          assert.deepEqual(cancelled.evidence, []);
          assert.equal(requests.length, before);

          const cold = await send('reopen', {ref: pending.ref, cancelRef: receipt.cancellation.cancelRef});
          assert.deepEqual(cold.snapshot, cancelled.snapshot);
          assert.deepEqual(cold.recoveredCancellation, {kind: 'found', cancellation: receipt.cancellation});
          assert.deepEqual(cold.starts, []);
          assert.deepEqual(cold.evidence, []);
          assert.equal(requests.length, before);
        });
      } finally {
        await active.dispose();
      }
    });
  });
