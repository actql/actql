import assert from 'node:assert/strict';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {canonicalJson} from '@actql/sdk/host-port';
import type {loadInstalledSource} from '../../adapters/host-node/installed-source.mjs';
import {selectInstalledHostEnvironment} from '../../adapters/host-node/installed-host-policy.mjs';
import {createInstalledLoaderParent} from '../../adapters/host-node/fixtures/installed-loader-parent.fixture.mjs';
import {packedGcsDeclarationAsset} from '../packed-gcs-content-fixture.mjs';
import {gcsContentFixturePageBytes as pageBytes, type checkGcsAcceptanceEnvironment}
  from '../gcs-files-content-environment.mjs';
import {adoptHttpsSiteForTest} from './native-https-site-adoption.mjs';

type GcsDeclaration = typeof import('../../adapters/connectors/gcs/host/gcs-source-declaration.mjs');
type SourceRuntime = Parameters<typeof createInstalledLoaderParent>[0]['moon'] &
  Parameters<typeof loadInstalledSource>[1]['moon'] &
  Parameters<GcsDeclaration['restoreGcsSourceDeclaration']>[0] &
  Parameters<typeof selectInstalledHostEnvironment>[0];
type LoaderPorts = Parameters<typeof createInstalledLoaderParent>[0];

export async function adoptPackedGcsFixture({application, root, entrance, manifest, privateKey}: {
  application: string; root: string; entrance: 'Local' | 'HTTPS';
  manifest: ReturnType<typeof checkGcsAcceptanceEnvironment>; privateKey: string | Uint8Array;
}) {
  assert.ok(manifest.expectedObjects.length <= 3 &&
    manifest.expectedObjects.every(object => object.sizeBytes <= pageBytes));
  const installed = await realpath(join(application, 'node_modules/@actql/local-node'));
  const runtimeUrl = pathToFileURL(join(installed,
    '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'));
  const asset = (path: string) => pathToFileURL(join(installed, path)).href;
  const [moon, {restoreGcsSourceDeclaration}, preparation, servicePorts, sourceModule]: [
    SourceRuntime, GcsDeclaration, NonNullable<LoaderPorts['preparation']>,
    NonNullable<LoaderPorts['servicePorts']>, {loadInstalledSource: typeof loadInstalledSource},
  ] = await Promise.all([
    import(runtimeUrl.href),
    import(pathToFileURL(join(application, packedGcsDeclarationAsset)).href),
    import(asset('adapters/local-node/request-preparation-adapter.mjs')),
    import(asset('adapters/host-node/installed-host-services.mjs')),
    import(asset('adapters/host-node/installed-source.mjs')),
  ]);
  const privateKeyPath = join(root, 'site-key.pem');
  const siteProfilePath = join(root, 'installed-site.json');
  const site = {version: 'actql-installed-gcs-site/0.1',
    credentialAuthorityId: 'packed-gcs', credentialKeyId: 'packed-gcs',
    credentialPrivateKeyPath: privateKeyPath, environment: 'authorized-packed-gcs',
    journalRoot: join(root, 'credential-journal'), namespaceId: 'packed-gcs',
    siteGeneration: 1, siteKey: entrance, tokenEnvironment: 'ACTQL_GCS_UNUSED_TOKEN'};
  const sourceConnection = `gcs:${manifest.project}/${manifest.bucket}`;
  const profile = {version: 'actql-installed-gcs-source/0.1',
    connectorId: 'gcs-acceptance', project: manifest.project, bucket: manifest.bucket, prefix: manifest.prefix,
    mediaType: manifest.expectedObjects[0]!.mediaType, siteProfilePath,
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: 'packed-gcs-read', entries: [{entry_id: 'read', outcome: 'allow', exclusions: [],
        principal: {all: true}, connection: {any_of: [sourceConnection]},
        resource: {any_of: ['contents', 'files']}, operation: {any_of: ['read']}}]}),
    limits: {maxListingItems: 3, maxExaminedItems: 9, maxPages: 4, maxAttempts: 4,
      maxListingBytes: 32768, maxDurationMs: 30000, maxPathBytes: 1024,
      maxPageBytes: pageBytes, maxPageItems: 1, maxRequestBytes: 4096,
      maxContentBytes: Math.min(pageBytes, manifest.limits.maxObjectBytes)}};
  const {declared} = restoreGcsSourceDeclaration(moon, profile, undefined, {includeObjects: true});
  const queryAliases = declared.views.map(view => ({name: `docs.${view.resource}`,
    sourceRef: view.source_ref, sourceViewContractCid: (view as typeof view & {view_cid: string}).view_cid,
    schemaContractCid: view.carrier_schema_cid}));
  const original = {...profile, queryAliases};
  const sourceProfilePath = join(root, 'source.json');
  await Promise.all([
    writeFile(privateKeyPath, privateKey, {flag: 'wx', mode: 0o600}),
    writeFile(siteProfilePath, JSON.stringify(site), {flag: 'wx', mode: 0o600}),
    writeFile(sourceProfilePath, JSON.stringify(original), {flag: 'wx', mode: 0o600}),
  ]);
  const base = await readFile(join(installed, 'spec/local-check-environment.json'), 'utf8');
  const baseEnvironmentWire = selectInstalledHostEnvironment(moon, base.trimEnd(), undefined, {
    version: 'actql-lookup-execution-policy/0.1',
    max_network_attempts_per_request: 3, max_request_bytes_per_attempt: 4096,
    max_total_request_bytes: 73728, max_total_response_bytes: 49152,
    max_total_decoded_response_bytes: 49152, max_total_duration_ms: 30000,
  });
  const principalId = 'operator';
  const parent = createInstalledLoaderParent({root, principalId, moon, preparation, servicePorts});
  parent.open();
  let environment: string;
  try {
    const source = await parent.load(sourceModule.loadInstalledSource, sourceProfilePath,
      {root, principalId, moon, runtimeUrl, baseEnvironmentWire});
    assert(source);
    environment = source.environmentWire;
  } finally { await parent.close(); }
  await adoptHttpsSiteForTest({directory: join(root, 'host'), profile: original, site, environment,
    realization: 'row-source-acquired', sourceConnection, resources: ['contents', 'files'],
    results: ['files'], artifactDirectory: join(installed, '_build/local-runtime')});
}
