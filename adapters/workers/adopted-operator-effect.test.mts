import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import type {Client, RunReference, RunState} from '@actql/sdk';
import {githubCommentApprovalLogicalResultCid, githubCommentApprovalRow, githubCommentProgram, githubCommentWorld,
  logicalCommentBody, loseCommentReply, requireUnresolvedGithubComment} from '../connectors/github/test/github-comment-exchange.fixture.mjs';
import {graphqlRoute} from '../connectors/github/test/github-graphql.fixture.mjs';
import {githubReadFixtureConnectorId, githubReadFixtureDeclaration} from '../connectors/github/test/github-publication.fixture.mjs';
import {nativeLocalDefaultAssets, workerdRuntimeOriginals} from '../../scripts/native-cli-default-assets.mjs';
import {canonicalJson, contentCid} from '../../scripts/fixtures/configuration-wire.mjs';
import {nativeFiniteRunPolicyFixture} from '../../scripts/fixtures/native-finite-run-policy.mjs';
import {checkWorkerNodeBuiltins, runtimeProfile} from './runtime.mjs';
import {collectionProgram} from '../../scripts/fixtures/packed-collection-program.fixture.mjs';

const hostHome = '/home/worker';
const stateParent = hostHome + '/state';
const source = stateParent + '/source';
const origin = 'https://github.fixture.invalid';
const owner = 'octocat';
const repo = 'hello';
const connectorId = githubReadFixtureConnectorId;
const connection = 'github:github.fixture.invalid/' + owner + '/' + repo;
const principal = 'operator';
const issuerKeyPath = hostHome + '/effect-issuer.pem';

function permission(entry_id: string, resource: string, operations: string[], scope = 'cli', outcome = 'allow') {
  return {entry_id, outcome, exclusions: [], principal: {any_of: [principal]},
    connection: {any_of: [scope]}, resource: {any_of: [resource]}, operation: {any_of: operations}};
}

async function operatorFiles(runtimeWire: string, world: ReturnType<typeof githubCommentWorld>, sourceFreeMaxWork?: number) {
  const assets = nativeLocalDefaultAssets();
  const asset = (role: string) => assets.get(role)!.toString('utf8');
  const fixture = async (name: string) => JSON.parse(await readFile(new URL(
    '../../scripts/fixtures/native-local-cli/' + name, import.meta.url), 'utf8'));
  const [run, read] = await Promise.all([fixture('run-installation.json'), fixture('read-installation.json')]);
  const environment = JSON.parse(asset('environment'));
  const resultPolicyWire = asset('result-policy');
  const policyCid = contentCid(JSON.parse(resultPolicyWire));
  const {dependencies, profile, retainedPolicy} = nativeFiniteRunPolicyFixture(policyCid);
  const store = canonicalJson({version: 'actql-local-store-owner/0.1', root: stateParent + '/results', principalId: principal});
  Object.assign(run.native.run, {
    store_authority_cid: 'sha256:' + createHash('sha256').update(store).digest('hex'),
    retention_policy_wire: canonicalJson(retainedPolicy),
    source_free: {registry: asset('registry'), values: asset('values'), fragment: asset('fragment'),
      ordered: asset('ordered'), result_policy_cid: policyCid, result_policy_wire: resultPolicyWire,
      ...(sourceFreeMaxWork === undefined ? {} : {max_work: sourceFreeMaxWork})},
  });
  delete read.native.result_read.expires_at;
  Object.assign(read.native.result_read, {data_policy_cids: [policyCid],
    run_policy_profile_cid: contentCid(profile),
    run_file: 'run-installation.json', retention_file: 'retention.json', store_file: 'store.json'});

  const authority = 'fixture-issuer';
  const signingResource = 'key/initial-host-attestation';
  const account = canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'github-fixture',
    entries: [
      permission('compute-write', 'source-free-values', ['write']),
      permission('effect-issuer', 'credential/' + authority, ['issue']),
      permission('host-attestation', signingResource, ['sign']),
      permission('publish', 'run', ['publish', 'submit']),
      permission('result-answer-read', 'result/answer', ['read']),
      permission('reviewer', 'run', ['resolve']),
      permission('run-read', 'run', ['read']),
      permission('target-effect', 'issue_comments', ['effect'], connection, 'delegate'),
      {...permission('target-read', 'issues', ['read'], connection),
        resource: {any_of: ['issue_comments', 'issues']}},
    ]});
  const row_mapping = {body: {field: 'comment', null_behavior: 'reject'},
    subject_id: {field: 'node_id', null_behavior: 'reject'}};
  const repositoryId = world.names.get(owner + '/' + repo);
  assert(repositoryId);
  const repository = world.repositories.get(repositoryId);
  assert(repository);
  const {catalog_cid: catalogCid} = await githubReadFixtureDeclaration();

  const documents = {
    'effect.json': canonicalJson({version: 'actql-installed-github-effect/0.1', connectorId,
      accountConfigurationWire: account, siteProfilePath: source + '/site.json', publicationPath: source + '/publication.json',
      writes: [{resource: 'issue_comments', sources: Object.entries(row_mapping)
        .map(([target, field]) => ({target, ...field}))}]}),
    'site.json': canonicalJson({version: 'actql-installed-github-site/0.1', apiOrigin: origin, owner,
      repo, namespaceId: 'fixture', environment: 'test', siteKey: 'fixture-site', siteGeneration: 1,
      credentialAuthorityId: authority, credentialKeyId: 'fixture-key',
      credentialPrivateKeyPath: issuerKeyPath, journalRoot: stateParent + '/unused-credential-journal',
      tokenEnvironment: 'WORKER_EFFECT_FIXTURE_TOKEN'}),
    'publication.json': canonicalJson({version: 'actql-github-publication/0.1', apiOrigin: origin, owner,
      repo, connectorId, catalogCid, repository: {id: repository.databaseId, node_id: repositoryId}}),
    'issuer.json': canonicalJson({version: 'actql-config/0.1', native: {credential_issuer: {
      enabled: true, issuer_authority: authority, principal, connection: 'cli', max_uses: 1,
      expires_at: '2099-01-01T00:00:00.000Z'}}}),
    'profile.json': canonicalJson(profile),
    'read-installation.json': canonicalJson(read),
    'retention.json': canonicalJson(dependencies),
    'run-installation.json': canonicalJson(run),
    'runtime.json': runtimeWire,
    'store.json': store,
  };
  const configuration = canonicalJson({version: 'actql-config/0.1', account_config: 'account.json', native: {
    check_environment: {file: 'environment.json', evidence_bundle_cid: environment.evidence_bundle_cid},
    local: {account_id: 'github-fixture', principal, connection: 'cli', state_parent: stateParent, state_name: 'state',
      managed_root: stateParent, sqlite_library: '/unused-sqlite', signature_library: '/unused-signature',
      submission_ttl_ms: 60000, journal_record_limit: 32, journal_snapshot_bytes: 8388608,
      installation_files: [...Object.keys(documents), 'host.json'].sort(), run_policy_profile_file: 'profile.json',
      read_file: 'read-installation.json', run_file: 'run-installation.json',
      initial_host_signing: {principal, connection: 'cli', resource: signingResource},
      effect_http_installation: {profile_file: 'effect.json', site_file: 'site.json',
        publication_file: 'publication.json', issuer_file: 'issuer.json'}},
  }});
  return Object.fromEntries([
    ...Object.entries({...documents, 'account.json': account, 'config.json': configuration,
      'environment.json': asset('environment')}).map(([name, body]) => [source + '/' + name, body]),
    [issuerKeyPath, generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'})],
    [hostHome + '/.config/actql/host.json', canonicalJson({version: 'actql-host/0.1'})],
  ]);
}

function commentProgram() {
  const field = {type: 'string', nullable: false};
  const mappingCid = contentCid({resource: 'issue_comments', kind: 'create', key: null,
    target_schema: {type: 'object', nullable: false, additional_properties: false,
      fields: {id: field, subject_id: field, body: field}},
    write_fields: ['body', 'subject_id'], row_mapping: {
      body: {field: 'comment', null_behavior: 'reject'},
      subject_id: {field: 'node_id', null_behavior: 'reject'},
    }});
  return githubCommentProgram({target: 'connector://' + connectorId + '/issue_comments',
    mappingRef: 'mapping:' + connectorId + '/issue_comments/create-' + mappingCid.slice(7, 23) + '.v1'},
  [githubCommentApprovalRow]);
}

test('the installed Workerd Operator approves one original Effect and reopens its applied state',
  {timeout: 75000}, async t => {
    const installedHost = fileURLToPath(new URL('./installed-host.mjs', import.meta.url));
    const observer = fileURLToPath(new URL('./installed-journal-observer.fixture.mjs', import.meta.url));
    const {outputFiles: [worker]} = await build({
      entryPoints: [fileURLToPath(new URL('./adopted-operator-effect.fixture.mjs', import.meta.url))],
      bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
      plugins: [{name: 'observe-effect-journal', setup(builder) {
        builder.onResolve({filter: /\/_build\/workers\/modules\/bridge\.mjs$/}, args =>
          args.importer === installedHost ? {path: observer} : undefined);
      }}],
    });
    checkWorkerNodeBuiltins(worker.text);
    const world = githubCommentWorld();
    function fixtureRuntime(state: typeof world, loseMutationReply = false) {
      const route = graphqlRoute(() => state);
      const requests: {query: string; variables: Record<string, string>}[] = [];
      const runtime = new Miniflare(convertV4MiniflareOptions({
        ...runtimeProfile, modules: true, script: worker.text,
        async outboundService(request) {
          const body = await request.text();
          assert.equal(request.method, 'POST');
          assert.equal(request.url, origin + '/graphql');
          assert.equal(request.headers.get('authorization'), 'Bearer owned-effect-token');
          const exchange = JSON.parse(body) as typeof requests[number];
          requests.push(exchange);
          const reply = await route.handle({body});
          if (loseMutationReply && exchange.query.startsWith(loseCommentReply.bodyIncludes)) {
            // The mock has already applied the mutation. Fail while returning its response.
            return new Response(new ReadableStream({pull(controller) {
              controller.error(new Error('Lost the original mutation response'));
            }}), {status: reply.status, headers: reply.headers});
          }
          return Response.json(reply.body, {status: reply.status, headers: reply.headers});
        },
      }));
      return {runtime, requests};
    }
    const {runtime, requests} = fixtureRuntime(world);
    const send = async (path: string, body: unknown, target = runtime) => {
      const reply = await target.dispatchFetch('http://worker.test/' + path, {
        method: 'POST', body: JSON.stringify(body), signal: AbortSignal.timeout(25000),
      });
      assert.equal(reply.status, 200, await reply.clone().text());
      return reply.json() as Promise<{ref: RunReference; runId: string; status: string;
        checkpoint: {kind: string; checkpoint_id: string}; starts: RunReference[];
        receiptWrites: number; receipt: {body: string; key: string};
        approval: Awaited<ReturnType<Client['approve']>>; snapshot: {
          ref: RunReference; runId: string; revision: number; status: RunState['status'];
          stop: string; resultAvailable: boolean; nextAction: RunState['next_action'];
          result?: {resultArtifactCid: string; resultSchemaCid: string; logicalResultCid?: string; rows: unknown};
          effects: {snapshot: {value: {state: string}}; history: {state: string; entryCid: string}[]}[];
        }}>;
    };
    try {
      const originals = workerdRuntimeOriginals('a'.repeat(40));
      const program = commentProgram();
      const waiting = await send('submit', {originals, files: await operatorFiles(originals.wire, world), program});
      assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
      assert.equal(waiting.checkpoint.kind, 'effect_set');
      assert.deepEqual(waiting.starts, [waiting.ref]);
      assert.equal(requests.filter(({query}) => query.startsWith('mutation ')).length, 0);
      assert.equal(waiting.receiptWrites, 0);

      const approved = await send('approve', waiting.ref);
      assert.equal(approved.snapshot.runId, waiting.runId);
      assert.deepEqual(approved.snapshot.ref, waiting.ref);
      assert.equal(approved.snapshot.status, 'succeeded');
      assert.equal(approved.snapshot.stop, 'confirmed');
      assert.equal(approved.snapshot.resultAvailable, true);
      assert.ok(approved.snapshot.result);
      assert.deepEqual(approved.snapshot.result.rows, [githubCommentApprovalRow]);
      assert.equal(approved.snapshot.result.logicalResultCid, githubCommentApprovalLogicalResultCid);
      assert.match(approved.snapshot.result.resultArtifactCid, /^sha256:[a-f0-9]{64}$/u);
      assert.match(approved.snapshot.result.resultSchemaCid, /^sha256:[a-f0-9]{64}$/u);
      assert.deepEqual(approved.snapshot.effects.map(effect => effect.snapshot.value.state), ['applied']);
      assert.equal(approved.snapshot.effects[0].history.at(-1)?.state, 'applied');
      assert.equal(approved.approval.signed.length, 1);
      assert.equal(approved.approval.results.length, 1);
      const [decision] = approved.approval.results;
      const signed = JSON.parse(approved.approval.signed[0].resolutionWire);
      assert.equal(decision.status, 'committed');
      assert.equal(decision.decision, 'approved');
      assert.equal(decision.resolutionCid, signed.resolution_cid);
      assert.equal(signed.checkpoint_id, waiting.checkpoint.checkpoint_id);
      assert.equal(signed.run_id, waiting.runId);
      assert.equal(signed.run_definition_cid, waiting.ref.runDefinitionCid);
      assert.equal(signed.actor, principal);
      assert.equal(signed.proof.scheme, 'ed25519-v1');
      assert.equal(Buffer.from(signed.proof.signature, 'base64').length, 64);
      assert.equal(approved.receiptWrites, 1);
      const outcome = JSON.parse(approved.receipt.body);
      assert.equal(outcome.version, 'actql-effect-row-outcome-receipt/0.1');
      assert.equal(outcome.typed_outcome.state, 'applied');
      assert.equal(outcome.receipt_cid, approved.receipt.key);
      assert.match(outcome.receipt_cid, /^sha256:[a-f0-9]{64}$/u);
      const dispatch = approved.snapshot.effects[0].history.find(entry => entry.state === 'dispatching');
      assert.ok(dispatch);
      assert.equal(outcome.dispatch_entry_cid, dispatch.entryCid);
      const mutations = requests.filter(({query}) => query.startsWith('mutation ActqlAddComment('));
      assert.equal(mutations.length, 1);
      assert.equal(mutations[0].variables.subjectId, githubCommentApprovalRow.node_id);
      assert.equal(logicalCommentBody(mutations[0].variables.body), githubCommentApprovalRow.comment);

      const count = requests.length;
      const restored = await send('reopen', waiting.ref);
      assert.deepEqual(restored.snapshot, approved.snapshot);
      assert.ok(restored.snapshot.result);
      assert.deepEqual(restored.receipt, approved.receipt);
      assert.equal(restored.receiptWrites, 1);
      assert.deepEqual(restored.starts, []);
      assert.equal(requests.length, count);
      t.diagnostic(JSON.stringify({bundleSha256: createHash('sha256').update(worker.contents).digest('hex'),
        runtimeOriginalsSha256: originals.sha256, runId: restored.snapshot.runId,
        revision: restored.snapshot.revision, stop: restored.snapshot.stop,
        resultArtifactCid: restored.snapshot.result.resultArtifactCid,
        logicalResultCid: restored.snapshot.result.logicalResultCid,
        resultSchemaCid: restored.snapshot.result.resultSchemaCid, reviewerKeyId: signed.proof.key_id,
        programSha256: createHash('sha256').update(program).digest('hex'),
        resolutionCid: decision.resolutionCid, receiptCid: outcome.receipt_cid,
        receiptSha256: createHash('sha256').update(restored.receipt.body).digest('hex'),
        mutationsBeforeApproval: 0, approvedMutations: mutations.length,
        additionalRequests: requests.length - count, additionalStarts: restored.starts.length}));
    } finally {
      await runtime.dispose();
    }

    await t.test('an applied Effect with a lost reply is not resent after reopening', async evidence => {
      const original = githubCommentWorld();
      const {runtime: faulted, requests: visits} = fixtureRuntime(original, true);
      const mutations = () => visits.filter(({query}) => query.startsWith(loseCommentReply.bodyIncludes));
      try {
        const originals = workerdRuntimeOriginals('a'.repeat(40));
        const waiting = await send('submit', {
          originals, files: await operatorFiles(originals.wire, original), program: commentProgram(),
        }, faulted);
        assert.equal(waiting.status, 'waiting_checkpoint');
        assert.equal(waiting.checkpoint.kind, 'effect_set');
        assert.deepEqual(waiting.starts, [waiting.ref]);
        assert.deepEqual(mutations(), []);

        const unknown = await send('approve', waiting.ref, faulted);
        requireUnresolvedGithubComment({run_id: unknown.snapshot.runId,
          status: unknown.snapshot.status, next_action: unknown.snapshot.nextAction}, waiting.runId);
        assert.deepEqual(unknown.snapshot.ref, waiting.ref);
        assert.equal(unknown.snapshot.stop, 'confirmed');
        assert.equal(unknown.snapshot.resultAvailable, false);
        assert.equal(unknown.snapshot.result, undefined);
        assert.deepEqual(unknown.starts, []);
        assert.equal(mutations().length, 1);
        const {subjectId, body} = mutations()[0].variables;
        assert.equal(subjectId, githubCommentApprovalRow.node_id);
        assert.equal(logicalCommentBody(body), githubCommentApprovalRow.comment);
        assert.deepEqual(original.comments, [{subjectId, body, fullDatabaseId: '1000'}]);

        const prior = visits.length;
        const restored = await send('reopen', waiting.ref, faulted);
        assert.deepEqual(restored.snapshot, unknown.snapshot);
        assert.deepEqual(restored.starts, []);
        const additionalRequestsOnReopen = visits.length - prior;
        assert.equal(additionalRequestsOnReopen, 0);
        const reconciled = await send('reconcile', waiting.ref, faulted);
        requireUnresolvedGithubComment({run_id: reconciled.snapshot.runId,
          status: reconciled.snapshot.status, next_action: reconciled.snapshot.nextAction}, waiting.runId);
        assert.deepEqual(reconciled.snapshot.ref, waiting.ref);
        assert.equal(reconciled.snapshot.stop, 'confirmed');
        assert.equal(reconciled.snapshot.resultAvailable, false);
        assert.deepEqual(reconciled.starts, []);
        assert.equal(mutations().length, 1);
        assert.deepEqual(original.comments, [{subjectId, body, fullDatabaseId: '1000'}]);
        evidence.diagnostic(JSON.stringify({runId: restored.snapshot.runId, revision: restored.snapshot.revision,
          status: restored.snapshot.status, stop: restored.snapshot.stop, resultAvailable: restored.snapshot.resultAvailable,
          mutations: mutations().length, additionalRequestsOnReopen, additionalStarts: restored.starts.length}));
      } finally {
        await faulted.dispose();
      }
    });

    await t.test('the adopted Source-free work limit survives the original failed Run reopening', async evidence => {
      const workLimit = 100000;
      let outbound = 0;
      const bounded = new Miniflare(convertV4MiniflareOptions({...runtimeProfile,
        modules: true, script: worker.text,
        outboundService() { outbound++; throw new Error('Unexpected external request'); },
      }));
      const exchange = async (path: string, body: unknown) => {
        const reply = await bounded.dispatchFetch('http://worker.test/' + path, {
          method: 'POST', body: JSON.stringify(body), signal: AbortSignal.timeout(25000),
        });
        assert.equal(reply.status, 200, await reply.clone().text());
        return reply.json() as Promise<{snapshot: {ref: RunReference; runId: string; revision: number;
          status: string; stop: string; resultAvailable: boolean; terminalError: {code: string; message: string};
          resultRefusal: string}; starts: RunReference[]; diagnostics?: unknown[]}>;
      };
      try {
        const originals = workerdRuntimeOriginals('a'.repeat(40));
        const first = await exchange('bounded-collection', {
          originals, files: await operatorFiles(originals.wire, world, workLimit), program: collectionProgram(100000),
        });
        evidence.diagnostic(JSON.stringify(first));
        assert.equal(first.snapshot.status, 'failed');
        assert.equal(first.snapshot.stop, 'confirmed');
        assert.equal(first.snapshot.resultAvailable, false);
        assert.equal(first.snapshot.resultRefusal, 'ResultAccessDenied');
        assert.equal(first.snapshot.terminalError.code, 'ACTQL_E_UNPUBLISHED_RUN');
        assert.match(first.snapshot.terminalError.message, /setting=native\.run\.source_free\.max_work/u);
        assert.match(first.snapshot.terminalError.message, /policy=100000;/u);
        assert.deepEqual(first.starts, [first.snapshot.ref]);
        const cold = await exchange('bounded-reopen', first.snapshot.ref);
        assert.deepEqual(cold.snapshot, first.snapshot);
        assert.deepEqual(cold.starts, []);
        assert.equal(outbound, 0);
      } finally {
        await bounded.dispose();
      }
    });
  });
