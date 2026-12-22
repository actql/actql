import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {chmod, mkdir, mkdtemp, readdir, readFile, writeFile, rename, rm, stat, symlink} from 'node:fs/promises';
import fs from 'node:fs/promises';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import nodeFs, {renameSync, writeFileSync} from 'node:fs';
import {tmpdir, userInfo} from 'node:os';
import {dirname, join} from 'node:path';
import {createCipheriv, createDecipheriv, createHash, createPublicKey, Hash, verify} from 'node:crypto';
import {spawn, spawnSync} from 'node:child_process';
import {once} from 'node:events';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {submittedRequestId} from './fixtures/submitted-request-id.mjs';
import {readCombinedModelEvidenceFile} from '../../scripts/fixtures/model-custody-fixture.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {ClientError, getSubmissionAttempt, type RunReference} from '../../packages/sdk/index.mjs';
import type {ObservationRecord} from '../../packages/local-node/observation.js';
import {loadExecutionAuthorizationRuntime} from './authorization.mjs';
import {localProjectFilesystem} from './local-files-native.mjs';
import {selectInstalledSerializationGraph} from './local-model-content-publication.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {createHostObservationConnection} from '../host-common/observation.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {initializeOrdinaryMockAccount} from './ordinary-mock-account.mjs';
import {createAccountConstruction} from './account-construction.mjs';
import {openHostInitializationPreparation, closeHostInitializationPreparation}
  from '../local-node/request-preparation-adapter.mjs';
import {canonicalJson, observeInstalledAccountBinding} from './local-account-config.mjs';
import {localSqliteCombinedFormat, localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';
import {scaffoldProject} from '../../packages/native-cli/lib/project-scaffold.mjs';
import {checkStoredResultRetentionVariants} from '../../scripts/fixtures/saved-result-retention-variants.mjs';
import {assertRetiredEffectInputCapacity, observeEffectInputRetirement} from '../../scripts/fixtures/observe-effect-input-retirement.mjs';
import {multipleTargetMockProjectFiles} from './fixtures/mock-multiple-targets.fixture.mjs';
import {isDeepStrictEqual} from 'node:util';








type MockAccountOptions = Parameters<typeof initializeOrdinaryMockAccount>[0];
type MockAccount = NonNullable<Awaited<ReturnType<typeof initializeOrdinaryMockAccount>>>;
type MockAccountDocument = {entries: {entry_id: string; outcome: string}[]};
type MockData = {salesforce: {Account: {rows: {Churn_Risk__c: unknown}[]}}};
type Failure = {
  code?: unknown;
  name?: unknown;
  message?: unknown;
  cause?: Failure;
  primary?: Failure;
  primaryFailure?: Failure;
  errors?: (Failure | undefined)[];
};

function describeFailure(cause: unknown, depth = 0): Failure | undefined {
  if (typeof cause !== 'object' || cause === null || depth === 6) return undefined;
  const record = cause as Record<string, unknown>;
  return {code: record.code, name: record.name, message: record.message,
    cause: describeFailure(record.cause, depth + 1),
    primary: record.primaryFailure === cause ? undefined : describeFailure(record.primaryFailure, depth + 1),
    errors: Array.isArray(record.errors) ? record.errors.slice(0, 8).map(value => describeFailure(value, depth + 1)) : undefined};
}

// Actual Common/Host/SQLite/Store/crypto/FS, in a source checkout. This is not
// a packed public-facade qualification or a permission for a live provider.






test('ordinary combined Journal shares one byte and object limit with keyed Raw', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-raw-capacity-'));
  const journals: ReturnType<typeof prepareOrdinaryHostJournal>[] = [];
  t.after(async () => {
    for (const journal of journals) {
      assert.equal((await journal.closeValuesJournal()).pending, false);
      assert.equal((await journal.close()).pending, false);
    }
    await rm(directory, {recursive: true, force: true});
  });
  const capacityBytes = 4096, maxObjects = 3;
  async function open(name: string, {capacityBytes: bytes = capacityBytes, maxObjects: maximum = maxObjects, withKey = true, useCheckpointKey = false} = {}) {
    const root = join(directory, name);
    const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
    const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
    journals.push(journal);
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(root, 'publication'), capacityBytes: bytes, maxObjects: maximum,
      maxObjectBytes: bytes, maxContractNodes: 4096, maxContractDepth: 64,
    }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    const publisher = await openPublisher();
    if (useCheckpointKey) {
      const raw = await publisher.withCheckpointEvidenceKey(({key}) => publisher.bindPrivateEvidence(key));
      return {root, publisher, raw};
    }
    const key = withKey ? Buffer.alloc(32, 42) : undefined;
    try {return {root, publisher, raw: publisher.bindPrivateEvidence(key)};}
    finally {key?.fill(0);}
  }
  const digest = (body: string | Uint8Array) => 'sha256:' + createHash('sha256').update(body).digest('hex');
  const body = Buffer.from('original keyed Raw bytes');
  const binding = {name: 'lookup_raw_response' as const, wire: '{"original":"descriptor"}',
    semanticCid: digest('semantic'), holdingCid: digest('holding'), contentCid: digest(body), byteCount: body.length};

  const rawFirst = await open('raw-first', {useCheckpointKey: true});
  const evidenceLoan = rawFirst.publisher.bindModelEvidenceKey(undefined);
  const evidenceCapacity = () => evidenceLoan(({remaining_capacity}) => remaining_capacity());
  assert.deepEqual(await evidenceCapacity(), {bytes: BigInt(capacityBytes), objects: BigInt(maxObjects)});
  const holding = await preparePrivatePublicationHolding(rawFirst.raw, binding, body).commit();
  const rawBytes = holding.objects.reduce((total, object) => total + object.byte_count, 0);
  const remaining = capacityBytes - rawBytes;
  assert.equal(holding.objects.length, 2);
  assert.deepEqual(await evidenceCapacity(), {bytes: BigInt(remaining), objects: 1n});
  const supports = (requiredBytes: number, objectCount = 1) =>
    rawFirst.publisher.view.publicationCapacitySupports({requiredBytes, objectCount, maxObjectBytes: requiredBytes});
  assert.equal(supports(remaining), true);
  assert.equal(supports(remaining + 1), false);
  assert.equal(supports(remaining, 2), false);

  await t.test('Table Effect uses the existing Checkpoint key and the same physical Store capacity', async () => {
    const capture = {name: 'effect_capture' as const, wire: '{"original":"table capture"}',
      semanticCid: digest('table manifest'), holdingCid: digest('table physical holding')};
    const sqliteFiles = async () => (await readdir(rawFirst.root, {recursive: true}))
      .filter(name => name.endsWith('.sqlite3')).sort();
    const before = await sqliteFiles();
    const evidence = await rawFirst.raw.effectCapture();
    const retained = await preparePrivatePublicationHolding(evidence, capture).commit();
    assert.equal(retained.namespace, 'publication-private');
    assert.equal(retained.manifest_cid, capture.semanticCid);
    assert.equal(retained.objects.length, 1);
    const [object] = retained.objects;
    assert.deepEqual(await evidenceCapacity(), {bytes: BigInt(remaining - object.byte_count), objects: 0n});
    assert.deepEqual(await evidence.readPrivateEvidence(capture.name, capture.semanticCid, capture.holdingCid),
    Buffer.from(capture.wire));
    const envelope = JSON.parse(await readFile(join(rawFirst.root, 'publication', 'objects', object.cid.slice(7)), 'utf8'));
    const checkpointKey = await readFile(join(rawFirst.root, 'checkpoints', 'private-evidence.key'));
    const rawKey = Buffer.alloc(32, 42);
    function openEnvelope(key: Buffer) {
      const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
      decipher.setAAD(Buffer.from(`actql-private-publication-evidence/0.1\0effect_capture\0${capture.semanticCid}`));
      decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
      return Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
    }
    try {
      assert.deepEqual(openEnvelope(checkpointKey), Buffer.from(capture.wire));
      assert.throws(() => openEnvelope(rawKey));
    } finally {
      checkpointKey.fill(0);
      rawKey.fill(0);
    }
    const after = await sqliteFiles();
    assert.deepEqual(after, before);
    assert.equal(after.some(name => /(?:^|\/)(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(name)),
      false);
  });

  const valuesFirst = await open('values-first');
  const usage = {bytes: BigInt(remaining + 1), objects: 1n, reservations: 1n};
  valuesFirst.publisher.database.store.write(rows => rows.insertNamespaceUsage('publication_payload', usage));
  const rejected = preparePrivatePublicationHolding(valuesFirst.raw, binding, body);
  await assert.rejects(rejected.commit(), {code: 'PublicationStoreCapacity'});
  assert.equal(await rejected.abort(), true);
  assert.deepEqual(valuesFirst.raw.usage(), {bytes: 0n, objects: 0n});

  valuesFirst.publisher.database.store.write(rows =>
    rows.replaceNamespaceUsage('publication_payload', usage, {...usage, bytes: BigInt(remaining)}));
  const exact = await preparePrivatePublicationHolding(valuesFirst.raw, binding, body).commit();
  assert.equal(exact.objects.reduce((total, object) => total + object.byte_count, 0), rawBytes);
  assert.equal(valuesFirst.publisher.view.publicationCapacitySupports({requiredBytes: 1, objectCount: 0, maxObjectBytes: 1}), false);

  const originals = ['retention_contract', 'metadata_retention_policy', 'clock_contract', 'data_policy'].map(kind => {
    const wire = JSON.stringify({fixture: kind});
    return {kind, cid: digest(kind), wire};
  });
  const {name: _lookupName, ...rawBinding} = binding;
  const modelBinding = {...rawBinding, name: 'model_raw_response' as const};
  const model = (await open('model-raw', {maxObjects: 8})).raw;
  for (const {cid, wire} of originals) await model.putSemantic(wire, cid);
  assert.equal(await model.confirmModelRawCaptureOriginals(originals, model.storeAuthorityCid), true);
  await assert.rejects(model.confirmModelRawCaptureOriginals(
    [{...originals[0], wire: '{}'}, ...originals.slice(1)], model.storeAuthorityCid), {code: 'PublicationModelRawOriginalMismatch'});
  await t.test('Model Raw keeps the legacy key, AAD, envelope and holding kind', async () => {
    const modelHolding = await preparePrivatePublicationHolding(model, modelBinding, body).commit();
    assert.equal(modelHolding.version, 'actql-local-physical-holding/0.1');
    assert.equal(modelHolding.namespace, 'publication-private');
    assert.equal(modelHolding.holding_cid, rawBinding.holdingCid);
    assert.equal(modelHolding.manifest_cid, rawBinding.semanticCid);
    assert.equal(modelHolding.objects.length, 2);

    const roles = ['model_raw_descriptor', 'model_raw_content'];
    const plaintext = [Buffer.from(rawBinding.wire), body];
    const key = Buffer.alloc(32, 42);
    try {
      for (const [index, object] of modelHolding.objects.entries()) {
        const envelope = JSON.parse(await readFile(join(directory, 'model-raw', 'publication', 'objects', object.cid.slice(7)), 'utf8'));
        assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
        const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
        decipher.setAAD(Buffer.from(`actql-private-publication-evidence/0.1\0${roles[index]}\0${rawBinding.semanticCid}`));
        decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
        assert.deepEqual(Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]), plaintext[index]);
      }
    } finally {key.fill(0);}
    assert.deepEqual((await model.confirmModelRawEvidence(rawBinding))?.bytes, body);
    await assert.rejects(model.confirmLookupRawEvidence(rawBinding), {code: 'PublicationPrivateEvidenceCorrupt'});
  });

  const withoutKey = (await open('missing-raw-key', {withKey: false})).raw;
  const unkeyed = preparePrivatePublicationHolding(withoutKey, modelBinding, body);
  await assert.rejects(unkeyed.commit(), {code: 'PublicationPrivateEvidenceKeyUnavailable'});
  assert.equal(await unkeyed.abort(), true);
  assert.deepEqual(withoutKey.usage(), {bytes: 0n, objects: 0n});

  const {createGeneratedContentFixture, generatedContentFixtureControl} =
    await import(new URL('./fixtures/generated-content.fixture.mjs', import.meta.url).href);
  const generated = await createGeneratedContentFixture(t);
  await generated.physical.prepared.release();
  const control: ReturnType<typeof runtimeCore>['contentGenerationControl'] = generatedContentFixtureControl;
  const publications = runtimeCore(moon).publicationControl;
  const graph = selectInstalledSerializationGraph({moon, control: publications, preparedProgram: generated.prepared});
  const compiled = publications.prepareCheckedClientCompiledRun(generated.prepared, 'serialization',
    {executionContextCid: digest('execution context'), hostPolicyCid: digest('host policy'),
      expiresAt: '2026-10-14T00:00:00.000Z'}, graph);
  const definition = publications.defineCheckedClientCompiledRun(compiled, {namespaceId: 'fixture',
    runId: 'combined-generated-content', createdAt: '2026-10-13T00:00:04.000Z', validUntil: '2026-10-14T00:00:00.000Z'});
  const bytes = Buffer.from('id\n');
  for (const [name, availableBytes, availableObjects] of [
    ['exact', bytes.length, 1], ['byte-over', bytes.length - 1, 1], ['object-over', bytes.length, 0],
  ] as const) {
    const {root, publisher, raw} = await open('content-' + name,
      {capacityBytes, maxObjects: 3 + availableObjects});
    const encoder = control.encoder(generated.barrier, {maxRows: 10, maxBytes: 32, maxValueNodes: 100,
      maxValueDepth: 8, maxFrames: 20});
    const input = generated.bindInput(encoder);
    const selected = publications.prepareNodeGeneratedContent(publisher.generatedContentStorage,
      compiled, definition, encoder);
    const retained = {bytes: BigInt(remaining - availableBytes), objects: 1n, reservations: 1n};
    publisher.database.store.write(rows => {
      rows.insertNamespaceUsage('publication_payload', retained);
      const total = rows.storeUsage(1n)!;
      rows.replaceStoreUsage(1n, total, {...total, reservations: 1n});
    });
    await preparePrivatePublicationHolding(raw, binding, body).commit();
    const rawOriginal = {bytes: BigInt(rawBytes), objects: 2n};
    assert.deepEqual(raw.usage(), rawOriginal);
    const results = join(root, 'results');
    const before = await readdir(results);
    try {
      const written = control.writeInput(input, 1000, () => true, undefined, {holding: selected});
      if (name !== 'exact') {
        await assert.rejects(written, {code: 'PublicationStoreCapacity'});
        assert.deepEqual(await readdir(results), before);
        assert.deepEqual(publisher.database.store.read(rows => rows.namespaceUsage('publication_payload')), retained);
      } else {
        assert.equal((await written).sizeBytes, bytes.length);
        const limits = {maxBytes: 4096, maxNodes: 100, maxDepth: 8, maxTextUnits: 4096};
        const candidate = control.candidate(encoder,
          {...generated.binding, content_store_cid: publisher.view.storeAuthorityCid}, limits);
        control.persistNodeContent(selected, candidate, () => true, limits);
        const files = (await readdir(results)).filter(file => !before.includes(file));
        assert.equal(files.length, 1);
        assert.deepEqual(await readFile(join(results, files[0])), bytes);
        assert.deepEqual(publisher.database.store.read(rows => rows.namespaceUsage('publication_payload')),
          {bytes: retained.bytes + BigInt(bytes.length), objects: 2n, reservations: 2n});
      }
      assert.deepEqual(raw.usage(), rawOriginal);
    } finally {
      control.retireNodeContent(selected);
    }
  }
});

test('ordinary combined Journal retries a pending Publisher return before retiring SQLite', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-combined-return-'));
  let currentFailure: Error | undefined;
  const journal = prepareOrdinaryHostJournal({host: {}, installation: {get root() {
    if (currentFailure !== undefined) throw currentFailure;
    return root;
  }}, generation: {}});
  const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
  t.after(async () => { await journal.close(); await rm(root, {recursive: true, force: true}); });
  const {openPublisher} = await journal.openCanonicalValuesInstallation({
    directory: join(root, 'publication'), capacityBytes: 1024 * 1024, maxObjects: 16,
    maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64,
  }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
    subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
  const publisher = await openPublisher();
  const authority = publisher.authorityInScope();
  const usage = () => publisher.database.store.read(rows => rows.storeUsage(1n));
  const before = usage();
  const observed = observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner);
  const journalFile = await stat(join(root, 'state', 'client.sqlite3'), {bigint: true});
  assert.deepEqual([observed.authorityCid, observed.device, observed.inode], [authority, journalFile.dev, journalFile.ino]);
  assert.throws(() => observeOriginalLocalPublisherDatabase({...publisher.view}, publisher.owner),
    {code: 'PublicationStoreOwnershipLost'});
  assert.throws(() => observeOriginalLocalPublisherDatabase(publisher.view, {...publisher.owner}),
    {code: 'PublicationStoreOwnershipLost'});
  assert.deepEqual(usage(), before);
  for (let index = 0; index <= 5000; index++) {
    assert.equal(publisher.authorityInScope(), authority);
  }
  const controller = new AbortController();
  controller.abort(new Error('Publisher operation cancelled'));
  try {
    for (const cause of [controller.signal.reason, new Error('Publisher current check failed')]) {
      currentFailure = cause;
      assert.throws(() => publisher.authorityInScope(), error => error === cause);
    }
  } finally {currentFailure = undefined;}
  assert.strictEqual(await openPublisher(), publisher);
  assert.equal(publisher.authorityInScope(), authority);
  const release = Promise.withResolvers<void>(), entered = Promise.withResolvers<void>();
  const name = 'fixture-content', bytes = Buffer.from('test result');
  const file = join(root, 'results', name);
  await writeFile(file, bytes);
  const {dev: device, ino: inode, size} = await stat(file, {bigint: true});
  const reader = publisher.preparePayloadReader(() => undefined);
  const read = reader.start({name, device, inode, bytes: size, sha256: createHash('sha256').update(bytes).digest('hex')},
    {maxFileBytes: 4096, maxReadBytes: 4096, windowBytes: 4096}, async chunk => {
      assert.deepEqual(chunk, bytes);
      entered.resolve();
      await release.promise;
    });
  const returned = Promise.allSettled([read]);
  try {
    await Promise.race([entered.promise, read.then(() => assert.fail('the reader must offer a chunk'))]);
    await assert.rejects(journal.close(), {code: 'PublicationStoreCleanupPending'});
    assert.throws(() => publisher.authorityInScope(), {code: 'HostJournalPreparationUnavailable'});
    assert.deepEqual(reader.status(), {pending: true});
  } finally {
    release.resolve();
    await returned;
    assert.equal((await journal.close()).pending, false);
  }
  assert.deepEqual(reader.status(), {pending: false});
  assert.throws(() => publisher.authorityInScope(), {code: 'HostJournalPreparationUnavailable'});
});

for (const profile of ['explicit Result key', 'Mock key', 'default key'] as const) {
  test(`ordinary combined Model evidence decrypts with its original ${profile}`, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-combined-model-key-'));
    const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
    const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
    const mock = profile === 'Mock key' ? await accountFixture() : undefined;
    const mockAccount = mock === undefined ? undefined : await initializeOrdinaryMockAccount(mock.options);
    const supplied = profile === 'explicit Result key' ? Buffer.alloc(32, 7) : mockAccount?.evidenceKey.key;
    t.after(async () => {
      supplied?.fill(0);
      await mock?.close();
      assert.equal((await journal.closeValuesJournal()).pending, false);
      assert.equal((await journal.close()).pending, false);
      await rm(root, {recursive: true, force: true});
    });
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(root, 'publication'), capacityBytes: 1024 * 1024, maxObjects: 16,
      maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64,
    }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    const publisher = await openPublisher();
    const checkpoint = await readFile(join(root, 'checkpoints', 'private-evidence.key'));
    const original = supplied ?? checkpoint;
    try {
      const plain = Buffer.from('{"fixture":"retained Model evidence"}');
      const nonce = Buffer.alloc(12), cid = createHash('sha256').update(plain).digest('hex');
      const aad = Buffer.from(`actql-private-publication-evidence/0.1\0model_slot_capture\0sha256:${cid}`);
      const [data, tag] = await publisher.bindModelEvidenceKey(supplied)(({key}) => {
        const cipher = createCipheriv('aes-256-gcm', key, nonce);
        cipher.setAAD(aad);
        return [Buffer.concat([cipher.update(plain), cipher.final()]), cipher.getAuthTag()] as const;
      });
      const decode = (key: Uint8Array) => {
        const decipher = createDecipheriv('aes-256-gcm', key, nonce);
        decipher.setAAD(aad);
        decipher.setAuthTag(tag);
        return Buffer.concat([decipher.update(data), decipher.final()]);
      };
      assert.deepEqual(decode(original), plain);
      if (supplied !== undefined) assert.throws(() => decode(checkpoint));
      assert.equal(await publisher.withCheckpointEvidenceKey(({key}) => Buffer.from(key).equals(checkpoint)), true);
    } finally {checkpoint.fill(0);}
  });
}

test('ordinary configured Account adoption reopens its combined Journal and rejects foreign or changed originals', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-configured-account-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const newJournal = () => prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const accountMoon = moon as unknown as Parameters<ReturnType<typeof newJournal>['openCanonicalValuesInstallation']>[1]['moon'] & {
    clientAuthorizeNodeLocalSubmission(policy: object, account: object, realization: string): boolean;
  };
  const principal = 'configured-owner', connection = 'configured-site';
  const wire = (accountId: string, allowRead = false) => canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: accountId,
    entries: allowRead ? [{
      entry_id: 'read-result', outcome: 'allow', principal: {any_of: [principal]},
      connection: {any_of: [connection]}, resource: {any_of: ['result/answer']},
      operation: {any_of: ['read']}, exclusions: [],
    }, {
      entry_id: 'submit', outcome: 'allow', principal: {any_of: [principal]},
      connection: {any_of: [connection]}, resource: {any_of: ['source-free-values']},
      operation: {any_of: ['write']}, exclusions: [],
    }] : [],
  });
  const initial = wire('installed-account') + ' '.repeat(65536);
  const options = {directory: join(root, 'publication'), capacityBytes: 1024 * 1024,
    maxObjects: 16, maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64};
  async function open(owner: ReturnType<typeof newJournal>,
    configuration: {accountConfiguration?: string; accountConfig?: string}, siteKey = connection, observedPrincipal = principal,
    retainedSourceScope?: string) {
    const authorization = {...configuration, siteKey};
    return owner.openCanonicalValuesInstallation(options, {profile: 'configured', moon: accountMoon,
      principal: observedPrincipal, observedAt: '2026-10-13T00:00:04.000Z', currentAuthorization: authorization,
      ...(retainedSourceScope === undefined ? {} : {retainedSourceAdoption: {authorityScopeCid: retainedSourceScope}})});
  }
  const allowsSubmit = (opened: Awaited<ReturnType<typeof open>>) => {
    const policy = opened.journal.publisherInstallation(moon).policy;
    const account = observeInstalledAccountBinding(accountMoon, opened.currentAuthorization);
    assert(policy && account);
    return accountMoon.clientAuthorizeNodeLocalSubmission(policy.original, account.account, 'source-free-values');
  };
  const originalRefused = (code: string) => (cause: unknown) => {
    const failure = describeFailure(cause);
    assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
    assert.equal(failure?.cause?.code, code);
    return true;
  };
  const first = newJournal();
  let scope: string;
  try {
    assert.equal(await first.prepareCanonicalRoot(), 'fresh');
    const opened = await open(first, {accountConfiguration: initial});
    scope = opened.authorityScopeCid;
    assert.equal(opened.connection, connection);
    assert.equal(allowsSubmit(opened), false);
    assert.equal(await readFile(join(root, 'source', 'account.json'), 'utf8'), initial);
    assert((await stat(join(root, 'state', 'client.sqlite3'))).isFile());
    await assert.rejects(stat(join(root, 'requests')), {code: 'ENOENT'});
    await assert.rejects(stat(join(root, 'publication', 'delivery-attempts.sqlite3')), {code: 'ENOENT'});
    await assert.rejects(stat(join(root, 'account', 'account.json')), {code: 'ENOENT'});
  } finally {assert.equal((await first.close()).pending, false);}

  const retained = newJournal();
  try {
    assert.equal(await retained.prepareCanonicalRoot(), 'retained');
    const live = wire('installed-account', true);
    const reopened = await open(retained, {accountConfiguration: live}, connection, principal, scope);
    assert.equal(reopened.retainedStandardSourceAdopted, false);
    assert.equal(reopened.authorityScopeCid, scope);
    assert.equal(reopened.currentAuthorization.accountConfiguration, live);
    assert.equal(allowsSubmit(reopened), true);
    assert.equal(await readFile(join(root, 'source', 'account.json'), 'utf8'), initial);
  } finally {assert.equal((await retained.close()).pending, false);}

  for (const [account, site, caller] of [[wire('different-account', true), connection, principal],
    [initial, 'different-site', principal], [initial, connection, 'different-principal']] as const) {
    const foreign = newJournal();
    try {
      await assert.rejects(open(foreign, {accountConfiguration: account}, site, caller, scope), originalRefused('MoonBitHostFailure'));
    } finally {assert.equal((await foreign.close()).pending, false);}
  }
  for (const [configuration, code] of [[{}, 'LocalAccountJournalOriginalUnavailable'],
    [{accountConfig: join(root, 'missing-account.json')}, 'LocalAccountJournalOriginalUnavailable'],
    [{accountConfiguration: '{'}, 'MoonBitHostFailure'],
    [{accountConfiguration: initial.padEnd(1_000_001)}, 'LocalAccountJournalOriginalUnavailable']] as const) {
    const invalid = newJournal();
    try {
      await assert.rejects(open(invalid, configuration), {code});
    } finally {assert.equal((await invalid.close()).pending, false);}
  }
  for (const [name, code] of [['sdk-read.json', 'MoonBitHostFailure'],
    ['account.json', 'LocalAccountJournalOriginalChanged']] as const) {
    const path = join(root, 'source', name);
    const original = await readFile(path, 'utf8');
    const changed = newJournal();
    try {
      await writeFile(path, original + ' ');
      await assert.rejects(open(changed, {accountConfiguration: initial}), originalRefused(code));
    } finally {
      assert.equal((await changed.close()).pending, false);
      await writeFile(path, original);
    }
  }
});

test('ordinary configured Account adoption preserves the retained standard Source inventory and refuses foreign or concurrent owners', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-standard-source-account-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const newJournal = () => prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const accountMoon = moon as unknown as Parameters<ReturnType<typeof newJournal>['openCanonicalValuesInstallation']>[1]['moon'];
  const principal = 'source-owner', connection = 'actql-remote-host';
  const common = {moon: accountMoon, principal, observedAt: '2026-10-13T00:00:04.000Z'};
  const scope = 'sha256:' + '1'.repeat(64);
  const options = {directory: join(root, 'publication'), capacityBytes: 1024 * 1024,
    maxObjects: 16, maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64};
  const current = canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'effect-owner', entries: []});
  const configuredConnections = Array.from({length: 129}, (_, index) => `source-${index}`);
  const modelTasks = Array.from({length: 65}, (_, index) =>
    ['provider', 'sha256:' + createHash('sha256').update(`registered Task ${index}`).digest('hex')] as const);
  const standard = {...common, profile: 'standard' as const, localSource: {scope, sourceSubmission: true},
    subjects: {controlConnection: connection, configuredConnections, modelTasks,
      requestTarget: [connection, 'salesforce-acquired'] as const}};
  const configured = {...common, profile: 'configured' as const,
    currentAuthorization: {accountConfiguration: current, siteKey: connection},
    retainedSourceAdoption: {authorityScopeCid: scope}};
  const authorization = await loadExecutionAuthorizationRuntime();
  const original = newJournal();
  let saved: string;
  try {
    const opened = await original.openCanonicalValuesInstallation(options, standard);
    assert.equal(opened.authorityScopeCid, scope);
    assert.ok(opened.adoptedAuthorization.accountConfig);
    assert.equal((await stat(opened.adoptedAuthorization.accountConfig)).mode & 0o777, 0o600);
    saved = await readFile(opened.adoptedAuthorization.accountConfig, 'utf8');
    assert.equal(JSON.parse(saved).entries.length, 198);
    const account = authorization.executionAuthorizationAdmit(saved);
    const outcome = (subject: string, resource: string, operation: string) => JSON.parse(
      authorization.executionAuthorizationEvaluationJson(
        authorization.executionAuthorizationEvaluate(account, principal, subject, resource, operation))).outcome;
    for (const source of configuredConnections) assert.equal(outcome(source, 'records', 'read'), 'allow');
    for (const [provider, projectedTask] of modelTasks) assert.equal(outcome(provider, projectedTask, 'infer'), 'allow');
    assert.equal(outcome('unregistered', 'records', 'read'), 'deny');
  } finally {assert.equal((await original.close()).pending, false);}

  const retained = newJournal();
  try {
    const opened = await retained.openCanonicalValuesInstallation(options, configured);
    assert.equal(opened.retainedStandardSourceAdopted, true);
    assert.equal(opened.authorityScopeCid, scope);
    assert.equal(opened.currentAuthorization.accountConfiguration, current);
    const currentAccount = authorization.executionAuthorizationAdmit(current);
    assert.equal(JSON.parse(authorization.executionAuthorizationEvaluationJson(
      authorization.executionAuthorizationEvaluate(currentAccount, principal, configuredConnections[0]!, 'records', 'read'))).outcome, 'deny');
    assert.ok(opened.adoptedAuthorization.accountConfig);
    assert.equal(await readFile(opened.adoptedAuthorization.accountConfig, 'utf8'), saved);
    assert.notEqual(JSON.parse(saved).account_id, 'effect-owner');
    const concurrent = newJournal();
    try {
      await assert.rejects(concurrent.openCanonicalValuesInstallation(options, configured), {code: 'PublicationStoreBusy'});
    } finally {assert.equal((await concurrent.close()).pending, false);}
  } finally {assert.equal((await retained.close()).pending, false);}

  const foreign = newJournal();
  try {
    await assert.rejects(foreign.openCanonicalValuesInstallation(options, {...configured, principal: 'foreign-owner'}), cause => {
      const failure = describeFailure(cause);
      assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
      assert.equal(failure?.cause?.code, 'MoonBitHostFailure');
      return true;
    });
  } finally {assert.equal((await foreign.close()).pending, false);}

  for (const [path, duringJournalOpen] of [[join(root, 'source', 'account.json'), false],
    [join(root, 'state', 'initialization.json'), true]] as const) {
    const originalBytes = await readFile(path);
    const moved = path + '.test-original';
    await rename(path, moved);
    try {
      for (const selection of [standard, configured]) {
        const missing = newJournal();
        try {
          await assert.rejects(missing.openCanonicalValuesInstallation(options, selection), cause => {
            const failure = describeFailure(cause);
            if (duringJournalOpen) assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
            assert.equal((duringJournalOpen ? failure?.cause : failure)?.code, 'LocalFileOriginalChanged');
            return true;
          });
          await assert.rejects(stat(path), {code: 'ENOENT'});
        } finally {assert.equal((await missing.close()).pending, false);}
      }
      assert.deepEqual(await readFile(moved), originalBytes);
    } finally {
      await rename(moved, path);
    }
  }
  const restored = newJournal();
  try {
    const reopened = await restored.openCanonicalValuesInstallation(options, standard);
    assert.equal(reopened.authorityScopeCid, scope);
    assert.ok(reopened.adoptedAuthorization.accountConfig);
    assert.equal(await readFile(reopened.adoptedAuthorization.accountConfig, 'utf8'), saved);
  } finally {assert.equal((await restored.close()).pending, false);}
});


function valuesSubmittedRows(database: DatabaseSync) {
  const statement = database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = ?");
  return ['client_submitted_intents', 'client_runs', 'client_request_lookup_deadlines']
    .map(namespace => statement.get(namespace)?.count);
}

function valuesPhysicalClaims(database: DatabaseSync) {
  return database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'client_runs' " +
    "AND json_extract(CAST(body AS TEXT), '$.physical_start_claimed') = 1").get()?.count;
}
















async function accountFixture() {
  const root = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-account-'));
  const originals = {host: {}, installation: {root}, generation: {}, supplier() {}, moduleLifetime: import.meta};
  const journal = prepareOrdinaryHostJournal(originals);
  assert.equal(await journal.prepareCanonicalRoot(), 'fresh');
  const state = {};
  const current = () => journal.assertInitializationCurrent();
  let accountConstruction: ReturnType<typeof createAccountConstruction> | undefined;
  const parent = openHostInitializationPreparation(state, moon, originals.installation,
    current, () => accountConstruction?.pending() ?? false);
  const construction = accountConstruction = createAccountConstruction({moon, current,
    prepareRead: () => moon.clientProgramPrepareHostAccountRead(parent)});
  // The installed adapter supplies the compiler's field-indexed tuple values.
  // The declaration of the generated module models those values as arrays.
  const accountMoon = moon as unknown as MockAccountOptions['moon'];
  const options = {moon: accountMoon, root, principal: 'local-test', accountConstruction: construction,
    subject: {projectDirectory: root, backend: 'original-mock-test'},
    sources: [['salesforce', 'Account'], ['snowflake', 'usage_30d']], modelTasks: [],
    requestTarget: ['local-mock', 'installed-multi-acquired'], updateTarget: ['salesforce', 'Account'],
    explicitSelection: true, assertExclusiveCurrent: current, storeDirectory: 'source'} satisfies MockAccountOptions;
  return {root, journal, options, async adopt(binding: MockAccount) {
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(root, 'publication'), capacityBytes: 536870912,
      maxObjectBytes: 10000000, maxObjects: 10000, maxContractNodes: 10000, maxContractDepth: 64,
    }, {profile: 'configured', moon: moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'],
      principal: options.principal, observedAt: '2026-10-13T00:00:04.000Z',
      currentAuthorization: binding.authorization,
      localSource: {scope: 'sha256:' + 'a'.repeat(64), sourceSubmission: true}}, undefined, construction);
    const store = (await openPublisher()).view;
    await binding.adoptStore(store);
    return store;
  }, async close() {
    assert.equal(await construction.close(), true);
    closeHostInitializationPreparation(state);
    assert.equal((await journal.close()).pending, false);
  }};
}






test('actual Common Mock profile creates real distinct purpose keys and respects current Deny on reopen', async () => {
  const f = await accountFixture();
  try {
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first?.reviewer && 'reviewers' in first.authorization && 'hostKey' in first.authorization);
    await f.adopt(first);
    assert.equal(first.authorization.reviewers.length, 1);
    assert.notStrictEqual(first.reviewer.privateKey, first.authorization.hostKey.privateKey);
    assert.equal(first.evidenceKey.key.length, 32);
    const document: MockAccountDocument = JSON.parse(await readFile(first.configurationPath, 'utf8'));
    assert.equal(document.entries.find(entry => entry.entry_id === 'mock-update')?.outcome, 'delegate');
    for (const entry of document.entries) entry.outcome = 'deny';
    await writeFile(first.configurationPath, canonicalJson(document));
    const reopened = await initializeOrdinaryMockAccount({...f.options, explicitSelection: false});
    assert.ok(reopened?.reviewer);
    assert.equal(reopened.reviewer.resource, first.reviewer.resource);
    assert.equal(reopened.configurationPath, first.configurationPath);
    assert.equal(JSON.parse(await readFile(first.configurationPath, 'utf8')).entries[0].outcome, 'deny');
    assert.equal((await stat(join(f.root, 'mock-account', 'reviewer.pem'))).mode & 0o777, 0o600);
    first.evidenceKey.key.fill(0); reopened.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock setup requires consent and refuses a missing adopted evidence key', async () => {
  const f = await accountFixture();
  try {
    await assert.rejects(initializeOrdinaryMockAccount({...f.options, explicitSelection: false}),
      {code: 'LocalMockInitializationConsentRequired'});
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first);
    await f.adopt(first);
    const path = join(f.root, 'mock-account', 'continuation.key');
    await rename(path, path + '.test-held');
    await assert.rejects(initializeOrdinaryMockAccount(f.options), {code: 'LocalMockAdoptedStateMissing'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    first.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock Reviewer absence preserves Account originals but cannot issue a signed approval', async () => {
  const f = await accountFixture();
  try {
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first);
    const store = await f.adopt(first);
    const directory = join(f.root, 'mock-account');
    const names = ['initialization.json', 'adopted.json', 'account.json', 'host.pem', 'continuation.key'];
    const before = await Promise.all(names.map(name => readFile(join(directory, name))));
    const reviewerPath = join(directory, 'reviewer.pem');
    const reviewerBytes = await readFile(reviewerPath);
    await rename(reviewerPath, reviewerPath + '.test-held');
    const accountOnly = await initializeOrdinaryMockAccount({...f.options, explicitSelection: false});
    assert.ok(accountOnly);
    assert.equal(accountOnly.reviewer, undefined);
    assert.equal(accountOnly.configurationPath, first.configurationPath);
    assert.deepEqual(accountOnly.authorization, first.authorization);
    assert.deepEqual(accountOnly.evidenceKey.key, first.evidenceKey.key);
    await accountOnly.adoptStore(store);
    await assert.rejects(accountOnly.assertSigningCurrent(store), {code: 'CheckpointSignerUnavailable'});
    assert.throws(() => accountOnly.signingOriginal(store, 1n, 100n), {code: 'CheckpointSignerUnavailable'});
    assert.deepEqual(await Promise.all(names.map(name => readFile(join(directory, name)))), before);
    await assert.rejects(stat(reviewerPath), {code: 'ENOENT'});
    assert.deepEqual(await readFile(reviewerPath + '.test-held'), reviewerBytes);
    first.evidenceKey.key.fill(0); accountOnly.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock adopted Store cannot be recreated from surviving config or keys', async () => {
  const f = await accountFixture();
  try {
    const binding = await initializeOrdinaryMockAccount(f.options);
    assert.ok(binding);
    await f.adopt(binding);
    const path = join(f.root, 'source', 'store.json');
    await rename(path, path + '.test-held');
    await assert.rejects(initializeOrdinaryMockAccount(f.options), {code: 'LocalMockAdoptedStateMissing'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    binding.evidenceKey.key.fill(0);
  } finally {await f.close();}
});
