// The configuration used by the packed Native Graph acceptance Host.
import {readFile} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import type {openInstalledRemoteHttpHost as OpenInstalledRemote} from '../../adapters/host-node/embedded-local.mjs';

export type NativeGraphHostOptions = Parameters<typeof OpenInstalledRemote>[0];
type SourceHostInput = {
  sourceOnly: boolean;
  installation: string;
  cases: readonly {results: object}[];
  beforeDispatch(): void;
};
type FixtureInputs = {
  readProfile?: (path: string, encoding: 'utf8') => Promise<string>;
  currentUser?: () => {username: string};
};

export async function openNativeGraphSourceHost<Host>({
  sourceOnly, installation, cases, beforeDispatch,
}: SourceHostInput, openHost: (options: NativeGraphHostOptions) => Promise<Host>, {
  readProfile = readFile, currentUser = userInfo,
}: FixtureInputs = {}) {
  const sourceProfilePath = sourceOnly ? undefined : join(installation, 'source-profile.json');
  const sourceProfile = sourceOnly ? undefined :
    JSON.parse(await readProfile(sourceProfilePath!, 'utf8')) as {checkEnvironmentWire: string};
  const hostCapacityPolicy: NativeGraphHostOptions['hostCapacityPolicy'] = sourceOnly ? undefined :
    JSON.parse(sourceProfile!.checkEnvironmentWire).host_policy_profile.capacity;
  // Source input permission is separate from public Run/Result observation.
  // Match the current packed Host fixture's original principal, Site and targets.
  const authorization = {accountConfiguration: JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'native-graph-http',
    entries: [{entry_id: 'read-original', outcome: 'allow',
      principal: {any_of: [currentUser().username]},
      connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['run', ...new Set(cases.flatMap(item =>
        Object.keys(item.results).map(name => 'result/' + name)))].sort()},
      operation: {any_of: ['read']}, exclusions: []},
    {entry_id: 'request-original', outcome: 'allow',
      principal: {any_of: [currentUser().username]},
      connection: {any_of: ['actql-remote-host']},
      resource: {any_of: [sourceOnly ? 'source-free-values' : 'duckdb-acquired']},
      operation: {any_of: ['write']}, exclusions: []}],
  })};
  return await openHost({
    directory: join(installation, 'sga-native-state'),
    // This isolated source-only corpus uses Values producers, so it needs no
    // external alias profile or provider schema injected by another test.
    ...(sourceOnly ? {} : {sourceProfilePath, hostCapacityPolicy}),
    authorization,
    beforeDispatch,
    authenticate: header => header === 'Bearer fixture-token'
      ? currentUser().username : undefined,
  });
}
