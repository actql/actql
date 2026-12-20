import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {createPrivateKey, createPublicKey, generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import {once} from 'node:events';
import {realpath, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, type Client, type RunReference} from '../../../../packages/sdk/index.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

type CreateSite = typeof import('../../../host-node/installed-effect-site.mjs').createInstalledEffectSite;
type Capture = Parameters<CreateSite>[0]['prepareCaptured'];
type Recover = ReturnType<typeof import('../../../host-node/installed-row-effect-recovery.mjs').createInstalledRowEffectRecovery>;
type RecoverFacts = Parameters<Recover>[0];
type HostInput = {
  account: string;
  directory: string;
  document: ReturnType<typeof effectProgram>;
  keys: {host: string; reviewer: string};
  profilePaths: string[];
  tls: {ca: string; cert: string; key: string};
};
type OpenOptions = {resumeAfterAnswer?: boolean; observe?(event: string, detail: unknown): void};
type WorkerInput = {input: HostInput; partial: boolean};
type WorkerMessage = {ref?: RunReference; preview?: string};
type CodedFailure = Error & {code?: string};
const observers: {
  captured?: (stage: Awaited<ReturnType<Capture>>, facts: Parameters<Capture>[0]) => void | Promise<void>;
  recover?: (facts: RecoverFacts, prepare: Recover) => ReturnType<Recover>;
  recheck?: (request: unknown, observation: unknown) => void;
  project?: (observation: unknown) => void;
} = {
  captured: undefined, recover: undefined, recheck: undefined, project: undefined,
};
const observerKey = Symbol.for('actql.test.salesforce-composed-recovery');
Object.assign(globalThis, {[observerKey]: observers});

// Observe named production ports. The original Host, approval, recovery,
// authorization and provider still run, including the checks we exercise.
const recoveryUrl = new URL('../../../host-node/installed-row-effect-recovery.mjs', import.meta.url).href;
const siteUrl = new URL('../../../host-node/installed-effect-site.mjs', import.meta.url).href;
const providerUrl = new URL('../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js',
  import.meta.url).href;
const instrument = (url: string, name: string, body: string) => [url,
  'data:text/javascript,' + encodeURIComponent(`
    import { ${name} as original } from ${JSON.stringify(url)};
    export * from ${JSON.stringify(url)};
    const observers = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(observerKey))})];
    export function ${name}(...args) { ${body} }
  `)] as const;
const replacements = new Map([
  instrument(recoveryUrl, 'createInstalledRowEffectRecovery', `
    const recover = original(...args);
    return facts => observers.recover === undefined ? recover(facts) : observers.recover(facts, recover);
  `),
  instrument(siteUrl, 'createInstalledEffectSite', `
    const [options] = args;
    return original({...options, async prepareCaptured(facts) {
      const stage = await options.prepareCaptured(facts);
      await observers.captured?.(stage, facts);
      return stage;
    }});
  `),
  [providerUrl, 'data:text/javascript,' + encodeURIComponent(`
    import * as original from ${JSON.stringify(providerUrl)};
    export * from ${JSON.stringify(providerUrl)};
    const observers = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(observerKey))})];
    export function salesforceRecheckSingleWriteRequest(...args) {
      observers.recheck?.(...args);
      return original.salesforceRecheckSingleWriteRequest(...args);
    }
    export function salesforcePrepareWriteProjection(...args) {
      observers.project?.(...args);
      return original.salesforcePrepareWriteProjection(...args);
    }
  `)],
]);
const hooks = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const replacement = replacements.get(resolved.url);
  return replacement !== undefined && context.parentURL !== replacement
    ? {...resolved, url: replacement, shortCircuit: true} : resolved;
}});

const {openInstalledRemoteHttpHost} = await import('../../../host-node/embedded-local.mjs');
const {publishInstalledEffect} = await import('../../../host-node/installed-effect.mjs');
const {accountConfiguration, effectProgram, installedEffect, recordEntry, salesforceMoon} =
  await import('./installed-salesforce-effect.fixture.mjs');
const {installedEffectResumeLeaseMs} = await import('../../../host-node/installed-effect-site.mjs');
const {recoverCapturedSalesforceSingleRequests} = await import('../host/salesforce-effect-request-recovery.mjs');

const owner = userInfo().username;
const workspace = 'salesforce-composed';
const secret = async () => 'test-only-secret';
const leaseMs = installedEffectResumeLeaseMs(undefined);
const checkpointTtlMs = 120_000;
const orgIds = ['00D000000000001EAA', '00D000000000002EAA'];
const privatePem = (key: KeyObject) => key.export({type: 'pkcs8', format: 'pem'}).toString();
const preview = (facts: {control: Pick<RecoverFacts['control'], 'effectComputationPreviewWire'>}, value: unknown) =>
  facts.control.effectComputationPreviewWire(value);

async function open(input: HostInput, {resumeAfterAnswer = true, observe}: OpenOptions = {}) {
  const reviewerKey = createPrivateKey(input.keys.reviewer);
  const [firstProfile, secondProfile, ...remainingProfiles] = input.profilePaths;
  assert(firstProfile);
  const host = await openInstalledRemoteHttpHost({directory: input.directory,
    workspaceId: workspace, ...(secondProfile === undefined
      ? {effectProfilePath: firstProfile}
      : {effectProfilePaths: [firstProfile, secondProfile, ...remainingProfiles]}),
    resolveEffectSecret: secret, authenticate: header => header === 'Bearer salesforce-fixture' ? owner : undefined,
    authorization: {accountConfiguration: input.account, reviewReaders: [owner],
      hostKey: {keyId: 'host', privateKey: input.keys.host},
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: owner,
        publicKey: createPublicKey(reviewerKey).export({type: 'spki', format: 'pem'})}],
      leaseMs, checkpointTtlMs, resumeAfterAnswer, observe}});
  const trust = getCACertificates('default');
  setDefaultCACertificates([...trust, input.tls.ca]);
  const server = createServer(input.tls, host.handler);
  let client: Client | undefined;
  let closing: Promise<void> | undefined;
  const close = () => closing ??= (async () => {
    try {
      await client?.close();
    } finally {
      if (server.listening) {
        const closed = once(server, 'close');
        server.close();
        server.closeAllConnections();
        await closed;
      }
      try { await host.close(); }
      finally { setDefaultCACertificates(trust); }
    }
  })();
  try {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert(address !== null && typeof address !== 'string');
    client = await connect(`actql://127.0.0.1:${address.port}/${workspace}`, {token: 'salesforce-fixture'});
    return {client, reviewerKey, close};
  } catch (error) {
    await close();
    throw error;
  }
}

async function fixture(t: TestContext, {orgCount = 2, rows = [{left: 'left-original', right: 'right-original'}]} = {}) {
  const ids = orgIds.slice(0, orgCount);
  const account = accountConfiguration([
    ...ids.flatMap((id, index) => ['read', 'effect'].map(operation => ({
      ...recordEntry(id, operation, operation === 'effect' ? 'delegate' : 'allow'),
      entry_id: `org-${index}-${operation}`,
    }))),
    ...[['read', ['result/answer', 'run']], ['write', ['source-free-values']]].map(([operation, resource]) => ({
      entry_id: `host-${operation}`, outcome: 'allow', exclusions: [], principal: {all: true},
      connection: {any_of: ['actql-remote-host']}, resource: {any_of: resource},
      operation: {any_of: [operation]},
    })),
  ]);
  const installations: Awaited<ReturnType<typeof installedEffect>>[] = [];
  for (const [index, orgId] of ids.entries()) {
    installations.push(await installedEffect(t, {writeOperation: 'create',
      writes: [{resource: 'Test_Record__c', kind: 'createFromResult',
        sources: ['External_Key__c', 'Name'].map(target => ({target,
          field: index === 0 ? 'left' : 'right', nullBehavior: 'reject'}))}],
      principalId: owner, accountConfigurationWire: account, connectorId: `salesforce-${index}`,
      siteProfile: {siteKey: `site-${index}`}, org: {orgId, statefulRecords: true}}));
  }
  const directory = join(await realpath(installations[0].root), 'host');
  const certificates = await fixtureCertificates(installations[0].root);
  const tls = {ca: certificates.ca.toString('utf8'), cert: certificates.cert.toString('utf8'),
    key: certificates.key.toString('utf8')};
  const keys = {host: privatePem(generateKeyPairSync('ed25519').privateKey),
    reviewer: privatePem(generateKeyPairSync('ed25519').privateKey)};
  const profilePaths: string[] = [];
  const effects: Record<string, unknown> = {};
  for (const [index, installation] of installations.entries()) {
    const path = join(installation.root, 'host-effect.json');
    await writeFile(path, JSON.stringify({...installation.profile,
      publicationPath: join(installation.root, 'host-publication.json')}));
    const published = await publishInstalledEffect({effectProfilePath: path, directory, resolveEffectSecret: secret}) as
      {mappings: readonly {mappingRef: string}[]};
    const {mappingRef} = published.mappings[0];
    const target = `connector://${installation.profile.connectorId}/Test_Record__c`;
    effects[`save_${index}`] = {create: {target, mapping: mappingRef, from: {result: 'rows'}}};
    profilePaths.push(path);
  }
  const document = effectProgram(effects, rows,
    {left: {type: 'string', nullable: false}, right: {type: 'string', nullable: false}});
  const input = {account, directory, document, keys, profilePaths, tls};
  const writes = () => installations.map(({org}) => org.seen.filter(({method}) => method === 'POST'));
  const reopen = async (options?: OpenOptions) => {
    const host = await open(input, options);
    installations[0].onClose(host.close);
    return host;
  };
  t.after(() => {
    observers.captured = undefined;
    observers.recover = undefined;
    observers.recheck = undefined;
    observers.project = undefined;
  });
  return {input, writeCounts: () => writes().map(requests => requests.length), writes, reopen};
}

async function startAndApprove(host: Awaited<ReturnType<typeof open>>, document: HostInput['document'],
  started?: (ref: RunReference) => void) {
  const {client, reviewerKey} = host;
  const run = await client.startSource(JSON.stringify(document), {
    format: 'json', submissionRef: client.newSubmission({nonce: 'salesforce-composed-effect'}),
  });
  started?.(run.ref);
  const deadline = performance.now() + 10_000;
  let checkpoint: Awaited<ReturnType<Client['checkpoints']>>['items'][number] | undefined;
  while (performance.now() < deadline) {
    [checkpoint] = (await client.checkpoints()).items;
    if (checkpoint !== undefined) break;
    await delay(25);
  }
  assert(checkpoint, JSON.stringify(await run.status()));
  assert.equal(checkpoint.kind, 'effect_set');
  const approval = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
    signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: run.ref.authorityScopeCid,
      sign: bytes => sign(null, bytes, reviewerKey)},
  });
  assert.equal(approval.results[0]?.status, 'committed');
  return run;
}

function stopAfterFirstReceipt(directory: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journalPath = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const result = execute.call(this, sql);
    if (sql === 'COMMIT' && this.location('main') === journalPath &&
        this.prepare('SELECT 1 FROM actql_records WHERE namespace = ?').get('client_effect_row_receipt')) {
      process.exit(77);
    }
    return result;
  };
}

async function startInWorker(t: TestContext, input: HostInput, partial: boolean) {
  const child = fork(fileURLToPath(import.meta.url), ['worker']);
  const exited = once(child, 'exit');
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await exited;
  });
  let ref: RunReference | undefined, originalPreview: string | undefined;
  child.on('message', (message: WorkerMessage) => {
    if (message.ref !== undefined) ref = message.ref;
    if (message.preview !== undefined) originalPreview = message.preview;
  });
  child.send({input, partial});
  assert.deepEqual(await exited, [partial ? 77 : 0, null]);
  assert(ref);
  assert(originalPreview);
  const now = Date.now() + leaseMs + 1;
  t.mock.timers.enable({apis: ['Date'], now});
  return {ref, originalPreview};
}

const wait = (run: Awaited<ReturnType<Client['attach']>>) => run.wait({signal: AbortSignal.timeout(10_000)});

if (process.argv[2] === 'worker') {
  const [{input, partial}] = await once(process, 'message') as [WorkerInput];
  observers.captured = async (stage, facts) => {
    if (stage?.preview === undefined) return;
    await new Promise<void>((resolve, reject) => process.send!({preview: preview(facts, stage.preview)},
      error => error ? reject(error) : resolve()));
  };
  if (partial) stopAfterFirstReceipt(input.directory);
  const host = await open(input, {resumeAfterAnswer: partial});
  const run = await startAndApprove(host, input.document, ref => process.send!({ref}));
  if (partial) throw new Error(`Expected the first receipt to stop the process, reached ${(await wait(run)).status}`);
  await host.close();
  process.disconnect!();
} else {
  test.after(() => {
    hooks.deregister();
    Reflect.deleteProperty(globalThis, observerKey);
  });

  test("Salesforce recovery rejects another member's installed Site", {timeout: 35_000}, async t => {
    const {input, writeCounts, reopen} = await fixture(t);
    const {ref} = await startInWorker(t, input, false);
    let refusal: CodedFailure | undefined;
    observers.recover = async (facts, prepare) => {
      const saved = facts.continuation;
      const provider = saved.provider ?? saved;
      assert.equal(provider.members.length, 2);
      const [first, second] = provider.members;
      assert.notDeepEqual(first.installation, second.installation);
      const substituted = {...provider, members: [first, {...second, installation: first.installation}]};
      const continuation = saved.provider === undefined ? substituted : {...saved, provider: substituted};
      try {
        return await prepare({...facts, continuation});
      } catch (error) {
        if (error instanceof Error) refusal = error;
        throw error;
      }
    };
    const host = await reopen();
    const run = await host.client.attach(ref);
    await assert.rejects(wait(run), {code: 'ClientHostFailure'});
    assert.equal(refusal?.code, 'InstalledRowEffectInstallationChanged', refusal?.stack);
    assert.deepEqual(writeCounts(), [0, 0]);
    await host.close();
    assert.deepEqual(writeCounts(), [0, 0]);
  });

  test('Salesforce recovery sends only the unsent member to its original organization', {timeout: 35_000}, async t => {
    const {input, writeCounts, writes, reopen} = await fixture(t);
    const {ref, originalPreview} = await startInWorker(t, input, true);
    assert.deepEqual(writeCounts(), [1, 0]);
    const previews: string[] = [];
    observers.recover = (facts, prepare) => {
      previews.push(preview(facts, facts.recovered.computation.preview));
      return prepare(facts);
    };
    const diagnostics: {event: string; code?: string; cause?: string}[] = [];
    const host = await reopen({observe(event, detail) {
      const failure = detail as {code?: string; cause?: {code?: string}} | undefined;
      diagnostics.push({event, code: failure?.code, cause: failure?.cause?.code});
    }});
    const run = await host.client.attach(ref);
    assert.deepEqual(run.ref, ref);
    const state = await wait(run).catch(async error => {
      t.diagnostic(JSON.stringify({state: await run.status(), writes: writeCounts(), restoreCalls: previews.length, diagnostics}));
      throw error;
    });
    assert.equal(state.status, 'succeeded');
    assert(previews.length > 0);
    for (const wire of previews) assert.equal(wire, originalPreview);
    assert.deepEqual(writes().map(requests => requests.map(({body}) => body)), [
      ['{"External_Key__c":"left-original","Name":"left-original"}'],
      ['{"External_Key__c":"right-original","Name":"right-original"}'],
    ]);
  });

  test('Salesforce recovery without member selection requires the captured order', {timeout: 35_000}, async t => {
    const {input, writeCounts, reopen} = await fixture(t);
    const {ref} = await startInWorker(t, input, false);
    const stop = Object.assign(new Error('Stop before dispatch'), {code: 'TestStopBeforeDispatch'});
    let checked = 0;
    observers.recover = (facts, prepare) => {
      const journal = facts.journalRecovery;
      assert(journal);
      return prepare({...facts, journalRecovery: {...journal, prepare(original, keys) {
        const recorded = journal.prepare(original, keys);
        const {connectorRecovery} = facts.recovered.computation;
        assert(connectorRecovery);
        const recovered = {...facts.recovered.computation, connectorRecovery};
        const previewWire = preview(facts, recovered.preview);
        const body = JSON.parse(previewWire);
        const options = {moon: salesforceMoon, recovered, recorded, previewWire,
          runIdentityCid: body.run_identity_cid, authoringContextCid: body.authoring_context.authoring_context_cid,
          previewLimits: {maxWireBytes: 1_000_000, maxNodes: 100_000, maxDepth: 64},
          bodyLimits: {maxBytes: 100_000, maxNodes: 10_000, maxDepth: 16},
          requestLimits: {maxPathBytes: 2048, maxTargetBytes: 1024, maxBodyBytes: 100_000},
          maxMembers: 16, maxRows: 200, maxRetainedBytes: 16_000_000};
        assert.deepEqual(recovered.connectorRecovery.map(entry => entry.memberIndex), [0, 1]);
        assert.equal(recoverCapturedSalesforceSingleRequests(options).requests.length, 2);
        const reversed = {...recovered, connectorRecovery: [...recovered.connectorRecovery].reverse()};
        assert.deepEqual(reversed.connectorRecovery.map(entry => entry.memberIndex), [1, 0]);
        assert.throws(() => recoverCapturedSalesforceSingleRequests({...options, recovered: reversed}),
          {code: 'InvalidSalesforceCapturedRequestRecovery'});
        assert.deepEqual(writeCounts(), [0, 0]);
        checked++;
        throw stop;
      }}});
    };
    const host = await reopen();
    await assert.rejects(wait(await host.client.attach(ref)), {code: 'ClientHostFailure'});
    assert(checked > 0);
    assert.deepEqual(writeCounts(), [0, 0]);
    await host.close();
    assert.deepEqual(writeCounts(), [0, 0]);
  });

  test('Salesforce dispatch requires the original Catalog when two Catalogs exist', {timeout: 70_000}, async t => {
    for (const copy of [true, false]) {
      await t.test(copy ? 'an equal copy is refused before any recheck or POST'
        : 'the original supplies the same Catalog to both dispatches', async t => {
        const {input, writes, reopen} = await fixture(t, {orgCount: 1,
          rows: [{left: 'first', right: 'unused'}, {left: 'second', right: 'unused'}]});
        const observations: unknown[] = [];
        let candidateCatalog: unknown, capturedCatalog: unknown, dispatchCatalog: unknown;
        let dispatchFailure: CodedFailure | undefined;
        observers.recheck = (_request, observation) => observations.push(observation);
        observers.project = observation => {candidateCatalog = observation;};
        observers.captured = () => {capturedCatalog = candidateCatalog;};
        observers.recover = async (facts, prepare) => {
          const stage = await prepare(facts);
          assert.equal(typeof stage.apply.refreshPreflight, 'function');
          return {...stage, apply: {...stage.apply,
            async refreshPreflight(input) {
              observations.length = 0;
              const refreshed = await stage.apply.refreshPreflight(input);
              dispatchCatalog = observations.at(-1);
              assert(capturedCatalog);
              assert(dispatchCatalog);
              assert.notStrictEqual(capturedCatalog, dispatchCatalog);
              assert.deepEqual(writes(), [[]]);
              observations.length = 0;
              return copy ? {...refreshed} : refreshed;
            },
            bindDispatch(binding) {
              const dispatch = stage.apply.bindDispatch(binding);
              return async row => {
                try { return await dispatch(row); }
                catch (error) {
                  // Observe the refusal before HTTPS projects it to a public error.
                  if (error instanceof Error) dispatchFailure = error;
                  throw error;
                }
              };
            },
          }};
        };
        const host = await reopen();
        const run = await startAndApprove(host, input.document);
        if (copy) {
          await assert.rejects(wait(run), {code: 'ClientHostFailure'});
          assert.equal(dispatchFailure?.code, 'InvalidInstalledRowEffectRoute');
          assert(dispatchCatalog);
          assert.equal(observations.length, 0);
          assert.deepEqual(writes(), [[]]);
        } else {
          assert.equal((await wait(run)).status, 'succeeded');
          assert(dispatchCatalog);
          assert.ok(observations.length >= 2);
          for (const observation of observations) assert.strictEqual(observation, dispatchCatalog);
          assert.deepEqual(writes().map(requests => requests.map(({body}) => {
            assert(typeof body === 'string');
            return JSON.parse(body);
          })), [[
            {External_Key__c: 'first', Name: 'first'}, {External_Key__c: 'second', Name: 'second'},
          ]]);
        }
        await host.close();
      });
    }
  });
}
