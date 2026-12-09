import {duckDBPhysicalTarget} from '../../../host-node/duckdb-physical-target.mjs';
import {checkInstalledDuckDBSourceProfile, createInstalledDuckDBSource, installDuckDBSourceProfile}
  from '../../../host-node/installed-duckdb-source.mjs';
import type {InstalledConnectorEntry} from '../../../../packages/local-node/index.d.ts';
import type {LoadOptions} from '../../../host-node/installed-source-inventory.mjs';

type Profile = ReturnType<typeof checkInstalledDuckDBSourceProfile>;
type Options = Pick<LoadOptions, 'root' | 'principalId'> & Readonly<{
  moon: unknown;
  construction?: {createDuckDBSource(): unknown};
  sourceInitialization?: unknown;
  installation: InstalledConnectorEntry;
}>;

export const checkProfile = checkInstalledDuckDBSourceProfile;

// Logical profile canonicalization must not alias distinct provider names.
export function identityParts(profile: Parameters<typeof duckDBPhysicalTarget>[0]) {
  return [profile, duckDBPhysicalTarget(profile)];
}

export function publishedEnvironment({sourceRef, checkEnvironmentWire}: Profile) {
  return {sourceRef, wire: checkEnvironmentWire};
}

export async function load(profile: unknown, {root, principalId, moon, construction, sourceInitialization, installation}: Options) {
  if (construction !== undefined) return construction.createDuckDBSource();
  if (sourceInitialization !== undefined) throw new TypeError('InstalledSourceConstructorUnavailable');
  return createInstalledDuckDBSource(await installDuckDBSourceProfile(profile, {root, principalId}),
    moon as Parameters<typeof createInstalledDuckDBSource>[1], {root, principalId, installation});
}
