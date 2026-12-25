import assert from 'node:assert/strict';
import fs, {type FileHandle} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import * as gcs from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {installedConnectorForRegistration, loadInstalledEffectModule}
  from '../../../host-node/installed-connectors.mjs';
import {readSourceProfileJson} from '../../../host-node/source-profile-json.mjs';
import {retainInstalledHostInitializationFailure} from '../../../host-node/installed-host-cleanup.mjs';
import {readInstalledGcsSite} from '../host/installed-gcs-site.mjs';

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
  return {path, body, site, profile, state};
}

test('GCS Site load accepts exactly its original 1 MiB ceiling and stops at lookahead', async t => {
  const f = await fixture(t);
  await fs.writeFile(f.path, f.body + ' '.repeat(1048576 - Buffer.byteLength(f.body)));
  assert.deepEqual(await readInstalledGcsSite(f.path, readSourceProfileJson, gcs), f.site);
  assert.equal(f.state.bytes, 1048576);
  assert.equal(f.state.closes, 1);
  await fs.appendFile(f.path, ' ');
  f.state.bytes = 0;
  await assert.rejects(readInstalledGcsSite(f.path, readSourceProfileJson, gcs), {code: 'InvalidInstalledGcsSite'});
  assert.equal(f.state.bytes, 1048577);
});

test('GCS Effect identity uses the original Site catalog field checks', async t => {
  const f = await fixture(t);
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
  const effectParts = await effect.identityParts(effectProfile, readSourceProfileJson, effectEntry, {loadProvider});
  assert.ok(Array.isArray(effectParts));
  assert.deepEqual(effectParts[2], site);
  assert.equal(reads.filter(field => field === 'credentialAuthorityId').length, 1);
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
    await assert.rejects(async () => effect.identityParts(effectProfile, readSourceProfileJson, effectEntry),
      {code: 'InvalidInstalledGcsSite'});
  }
  assert.equal(f.state.opens, 2 * (invalid.length + 1));
  assert.equal(f.state.closes, f.state.opens);
});

test('GCS Site error projection retains its original FD through initialization cleanup', async t => {
  const f = await fixture(t);
  await fs.writeFile(f.path, f.body);
  f.state.allowClose = false;
  let failure: unknown;
  await assert.rejects(readInstalledGcsSite(f.path, readSourceProfileJson, gcs), error => {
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
});
