import assert from 'node:assert/strict';
import fs, {type FileHandle} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import * as gcs from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {installedConnectorForRegistration, loadInstalledConnectorModule, loadInstalledEffectModule}
  from '../../../host-node/installed-connectors.mjs';
import {readSourceProfileJson} from '../../../host-node/source-profile-json.mjs';
import {retainInstalledHostInitializationFailure} from '../../../host-node/installed-host-cleanup.mjs';
import {loadInstalledGcsSource, installedGcsSourceIdentityParts} from '../host/installed-gcs-source.mjs';
import {readInstalledGcsSite} from '../host/installed-gcs-site.mjs';

const sourceEntry = installedConnectorForRegistration(installedConnectors, 'source', 'gcs');
const effectEntry = installedConnectorForRegistration(installedConnectors, 'effect', 'gcs');

async function fixture(t: TestContext) {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'gcs-site-bounds-', label: 'GCS original Site configuration read'});
  const path = join(scratch.path, 'site.json');
  const site = {version: 'actql-installed-gcs-site/0.1', credentialAuthorityId: 'fixture',
    credentialKeyId: 'fixture', credentialPrivateKeyPath: join(scratch.path, 'never-opened.key'),
    environment: 'fixture', journalRoot: join(scratch.path, 'never-opened-journal'),
    namespaceId: 'fixture', siteGeneration: 1, siteKey: 'fixture', tokenEnvironment: 'FIXTURE_TOKEN'};
  const body = JSON.stringify(site);
  const profile = {version: 'actql-installed-gcs-source/0.1', connectorId: 'storage',
    project: 'fixture-project', bucket: 'actql-fixture', prefix: 'e\u0301/',
    mediaType: 'application/pdf', siteProfilePath: path,
    accountConfigurationWire: '{"account_id":"fixture"}',
    limits: {maxListingItems: 3, maxExaminedItems: 9, maxPages: 4, maxAttempts: 4,
      maxListingBytes: 32768, maxDurationMs: 10000, maxPathBytes: 1024,
      maxPageBytes: 8192, maxPageItems: 9, maxRequestBytes: 4096, maxContentBytes: 4096}};
  let coreCalls = 0, secretCalls = 0;
  const reachedCore = Object.freeze(new Error('ReachedBoundDeclarationBoundary'));
  // Reader/domain boundary only, not a Host construction or lifecycle proof.
  // Actual Common/Resource composition has separate installed-bound tests.
  const unavailable = () => assert.fail('Reader test must stop before Site construction');
  const construction = {configurationReader: {readJson: readSourceProfileJson},
    prepareDerivedDeclaredCommands() {coreCalls++; throw reachedCore;},
    prepareReadTargetWithMappings: unavailable, openRowSite: unavailable, createRowSource: unavailable};
  const options = {root: scratch.path, principalId: 'fixture', construction,
    resolveSecret() { secretCalls++; assert.fail('UnexpectedCredentialOperation'); }} as unknown as
    Parameters<typeof loadInstalledGcsSource>[1];
  const open = fs.open;
  const state = {bytes: 0, reads: 0, opens: 0, closes: 0, allowClose: true, handle: undefined as FileHandle | undefined};
  fs.open = (async (name: Parameters<typeof open>[0], ...args: [flags?: string | number, mode?: number]) => {
    const handle = await open(name, ...args);
    if (name !== path) return handle;
    state.handle = handle;
    state.opens++;
    return {
      async read(...parameters: Parameters<FileHandle['read']>) {
        state.reads++;
        const result = await handle.read(...parameters);
        state.bytes += result.bytesRead;
        return result;
      },
      async close() {
        state.closes++;
        if (!state.allowClose) return false;
        await handle.close();
      },
    };
  }) as unknown as typeof open;
  syncBuiltinESMExports();
  t.after(async () => {
    fs.open = open;
    syncBuiltinESMExports();
    await state.handle?.close();
    scratch.passed();
  });
  return {path, body, site, profile, options, state, reachedCore,
    coreCalls: () => coreCalls, secretCalls: () => secretCalls};
}

test('registered GCS Source startup reads the selected Site original before credential or provider access', async t => {
  const f = await fixture(t);
  assert.ok(sourceEntry.implementationFiles?.some(file => file.path ===
    'adapters/connectors/gcs/host/installed-gcs-site.mjs'));
  const installed = await loadInstalledConnectorModule(sourceEntry);
  const options = {...f.options, providerMoon: gcs, installation: sourceEntry};
  await fs.writeFile(f.path, f.body);
  await assert.rejects(async () => installed.load(f.profile, options), error => error === f.reachedCore);
  assert.equal(f.state.opens, 1);
  assert.equal(f.state.closes, 1);
  assert.equal(f.coreCalls(), 1);

  const {gcsInstalledSiteTextFieldValid: _, ...providerWithoutValidator} = gcs;
  await assert.rejects(async () => installed.load(f.profile, {...options, providerMoon: providerWithoutValidator}),
    {code: 'GcsCollectionProviderUnavailable'});
  assert.equal(f.state.opens, 1, 'an incompatible provider ABI must be refused before reading the Site');

  await fs.writeFile(f.path, JSON.stringify({...f.site, tokenEnvironment: ['FIXTURE_TOKEN']}));
  await assert.rejects(async () => installed.load(f.profile, options), {code: 'InvalidInstalledGcsSite'});
  await assert.rejects(installedGcsSourceIdentityParts(f.profile, f.profile, readSourceProfileJson, sourceEntry),
    {code: 'InvalidInstalledGcsSite'});
  assert.equal(f.state.opens, 3);
  assert.equal(f.state.closes, 3);
  assert.equal(f.coreCalls(), 1);
  assert.equal(f.secretCalls(), 0);
});

test('GCS Site load accepts exactly its original 1 MiB ceiling and stops at lookahead', async t => {
  const f = await fixture(t);
  await fs.writeFile(f.path, f.body + ' '.repeat(1048576 - Buffer.byteLength(f.body)));
  await assert.rejects(loadInstalledGcsSource(f.profile, f.options), error => error === f.reachedCore);
  assert.equal(f.coreCalls(), 1);
  assert.equal(f.state.bytes, 1048576);
  assert.equal(f.state.closes, 1);
  await fs.appendFile(f.path, ' ');
  f.state.bytes = 0;
  await assert.rejects(loadInstalledGcsSource(f.profile, f.options), {code: 'InvalidInstalledGcsSite'});
  assert.equal(f.state.bytes, 1048577);
  assert.equal(f.coreCalls(), 1);
  assert.equal(f.secretCalls(), 0);
});

test('GCS Site identity uses the same 1 MiB ceiling without changing its original parts', async t => {
  const f = await fixture(t);
  await fs.writeFile(f.path, f.body);
  const parts = await installedGcsSourceIdentityParts(f.profile, f.profile, readSourceProfileJson, sourceEntry);
  assert.deepEqual(parts[2], f.site);
  assert.equal((parts[0] as {accountConfigurationWire: {account_id: string}}).accountConfigurationWire.account_id, 'fixture');
  await fs.appendFile(f.path, ' '.repeat(1048577));
  f.state.bytes = 0;
  await assert.rejects(installedGcsSourceIdentityParts(f.profile, f.profile, readSourceProfileJson, sourceEntry),
    {message: 'InvalidInstalledSourceProfile'});
  assert.equal(f.state.bytes, 1048577);
  assert.equal(f.coreCalls(), 0);
  assert.equal(f.secretCalls(), 0);
});

test('GCS Source and Effect identity and Source-only startup use the catalog field checks', async t => {
  const f = await fixture(t);
  const source = await loadInstalledConnectorModule(sourceEntry);
  const effect = await loadInstalledEffectModule(effectEntry);
  const effectProfile = {version: 'actql-installed-gcs-effect/0.1',
    accountConfigurationWire: f.profile.accountConfigurationWire, bucket: f.profile.bucket,
    connectorId: f.profile.connectorId, prefix: f.profile.prefix, project: f.profile.project,
    catalogCid: `sha256:${'a'.repeat(64)}`, publicationEvidenceCid: `sha256:${'b'.repeat(64)}`,
    publicationPath: f.path + '.publication', siteProfilePath: f.path};
  const site = {...f.site, credentialAuthorityId: 'é'.repeat(128),
    siteGeneration: Number.MAX_SAFE_INTEGER, tokenEnvironment: '_' + 'A'.repeat(63)};
  await fs.writeFile(f.path, JSON.stringify(site));
  assert.deepEqual(await readInstalledGcsSite(f.path, readSourceProfileJson, gcs), site);
  const reads: string[] = [];
  const loadProvider = async () => ({gcsInstalledSiteTextFieldValid(field: string, value: string, maxBytes: number) {
    reads.push(field);
    return gcs.gcsInstalledSiteTextFieldValid(field, value, maxBytes);
  }});
  const sourceParts = await source.identityParts(f.profile, f.profile, readSourceProfileJson, sourceEntry, {loadProvider});
  const effectParts = await effect.identityParts(effectProfile, readSourceProfileJson, effectEntry, {loadProvider});
  assert.ok(Array.isArray(sourceParts) && Array.isArray(effectParts));
  assert.deepEqual(sourceParts[2], site);
  assert.deepEqual(effectParts[2], site);
  assert.equal(reads.filter(field => field === 'credentialAuthorityId').length, 2);
  await assert.rejects(loadInstalledGcsSource(f.profile, f.options), error => error === f.reachedCore);
  assert.equal(f.coreCalls(), 1);
  const invalid = [
    {credentialAuthorityId: site.credentialAuthorityId + 'a'},
    {credentialPrivateKeyPath: 'relative/key'},
    {journalRoot: '/control\n'},
    {tokenEnvironment: '1TOKEN'},
    {tokenEnvironment: site.tokenEnvironment + 'A'},
    {siteGeneration: Number.MAX_SAFE_INTEGER + 1},
  ];
  for (const changed of invalid) {
    await fs.writeFile(f.path, JSON.stringify({...site, ...changed}));
    await assert.rejects(readInstalledGcsSite(f.path, readSourceProfileJson, gcs),
      {code: 'InvalidInstalledGcsSite'});
    await assert.rejects(async () => source.identityParts(f.profile, f.profile, readSourceProfileJson, sourceEntry),
      {code: 'InvalidInstalledGcsSite'});
    await assert.rejects(async () => effect.identityParts(effectProfile, readSourceProfileJson, effectEntry),
      {code: 'InvalidInstalledGcsSite'});
    await assert.rejects(loadInstalledGcsSource(f.profile, f.options), {code: 'InvalidInstalledGcsSite'});
  }
  assert.equal(f.state.opens, 4 * (invalid.length + 1));
  assert.equal(f.state.closes, f.state.opens);
  assert.equal(f.coreCalls(), 1);
  assert.equal(f.secretCalls(), 0);
});

test('GCS Site error projection retains its original FD through initialization cleanup', async t => {
  const f = await fixture(t);
  await fs.writeFile(f.path, f.body);
  f.state.allowClose = false;
  let failure: unknown;
  await assert.rejects(loadInstalledGcsSource(f.profile, f.options), error => {
    failure = error;
    assert.equal((error as {code?: string}).code, 'InvalidInstalledGcsSite');
    assert.equal((error as {cleanupHandle: {status(): {pending: boolean}}}).cleanupHandle.status().pending, true);
    return true;
  });
  const outer = await retainInstalledHostInitializationFailure(failure, {});
  assert.equal(outer.cleanupPending, true);
  await f.state.handle!.stat();
  const reads = f.state.reads;
  f.state.allowClose = true;
  await outer.cleanupHandle!.retry();
  assert.equal(outer.cleanupPending, false);
  await assert.rejects(f.state.handle!.stat(), {code: 'EBADF'});
  assert.equal(f.state.opens, 1);
  assert.equal(f.state.reads, reads);
  assert.equal(f.coreCalls(), 0);
  assert.equal(f.secretCalls(), 0);
});
