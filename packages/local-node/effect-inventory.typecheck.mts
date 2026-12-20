import type {EffectProfilePaths, HostInstallation} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {connect, openLocalHost} from '@actql/local-node';

const paths: EffectProfilePaths = ['/profiles/crm.json', '/profiles/warehouse.json'];
const installation = {directory: '/host', effectProfilePaths: paths} satisfies HostInstallation;
const remote: InstalledRemoteHostOptions = {directory: installation.directory,
  authenticate: () => 'operator', authorization: {
    principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: () => undefined,
  }};
const acceptsInlineProfiles: Extract<keyof InstalledRemoteHostOptions, 'effectProfilePath' |
  'effectProfilePaths'> extends never ? false : true = false;
// @ts-expect-error Local has no inline Effect profile selection.
void connect({mode: 'local', owner: 'local', installation: {effectProfilePath: '/profiles/one.json'}});
// @ts-expect-error Local open has no inline Effect profile selection.
void openLocalHost({mode: 'local', installation: {effectProfilePaths: paths}});
const singular: HostInstallation = {effectProfilePath: '/profiles/one.json'};
// @ts-expect-error One installation uses the existing singular entry.
const one: EffectProfilePaths = ['/profiles/one.json'];
// @ts-expect-error Omit Effect options to install no Effect.
const empty: EffectProfilePaths = [];
// @ts-expect-error Installed Effect paths are text.
const malformed: EffectProfilePaths = ['/profiles/one.json', 2];
// @ts-expect-error The installation selection is readonly.
paths.push('/profiles/third.json');
void [remote, acceptsInlineProfiles, singular, one, empty, malformed];
