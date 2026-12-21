import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {basename, dirname, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createInstalledLoaderParent} from '../../../adapters/host-node/fixtures/installed-loader-parent.fixture.mjs';
import {adoptHttpsSiteForTest} from '../native-https-site-adoption.mjs';
import {loadExternalRestModules} from './installed-modules.mjs';

type Loader = typeof import('../../../adapters/host-node/installed-source.mjs');
type Ports = Parameters<typeof createInstalledLoaderParent>[0];

export async function adoptExternalRestCancellationSource({consumerRoot, connectorPackage, directory, profilePath,
  resolveSecret}: {
  consumerRoot: string; connectorPackage: string; directory: string; profilePath: string;
  resolveSecret(): Promise<string>;
}) {
  const {paths, connectorTable} = await loadExternalRestModules({consumerRoot, connectorPackage});
  const packageDirectory = dirname(paths.host);
  const at = (name: string) => pathToFileURL(join(packageDirectory, name));
  const runtimeUrl = at('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const [moon, preparation, servicePorts, {loadInstalledSource}]: [
    Ports['moon'] & Parameters<Loader['loadInstalledSource']>[1]['moon'],
    NonNullable<Ports['preparation']>, NonNullable<Ports['servicePorts']>, Loader,
  ] = await Promise.all([
    import(runtimeUrl.href),
    import(at('adapters/local-node/request-preparation-adapter.mjs').href),
    import(at('adapters/host-node/installed-host-services.mjs').href),
    import(at('adapters/host-node/installed-source.mjs').href),
  ]);
  const root = dirname(profilePath), principal = userInfo().username;
  const baseEnvironmentWire = await readFile(at('spec/local-check-environment.json'), 'utf8');
  const parent = createInstalledLoaderParent({root, principalId: principal, moon, preparation, servicePorts});
  let original: {environment: string; sourceConnection: string};
  try {
    parent.open();
    const source = await parent.load(loadInstalledSource, profilePath,
      {root, principalId: principal, moon, runtimeUrl, baseEnvironmentWire, resolveSecret, connectorTable});
    const sourceConnection = source?.sourceAccess?.connection;
    assert(source && sourceConnection !== undefined, 'Installed REST Source authority unavailable');
    original = {environment: source.environmentWire, sourceConnection};
  } finally {await parent.close();}

  const profile: {siteProfilePath: string} = JSON.parse(await readFile(profilePath, 'utf8'));
  const site = JSON.parse(await readFile(profile.siteProfilePath, 'utf8'));
  await adoptHttpsSiteForTest({directory, profile, site, ...original, principal, cancellation: true,
    realization: 'row-source-acquired',
    siteFile: basename(profile.siteProfilePath), resources: ['customers'], results: ['rows'],
    artifactDirectory: join(packageDirectory, '_build/local-runtime')});
}
