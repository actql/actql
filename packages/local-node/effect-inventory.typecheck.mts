import type {HostInstallation} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {connect, openLocalHost, publishEffect} from '@actql/local-node';
import {open} from '@actql/node';

const paths = ['/profiles/crm.json', '/profiles/warehouse.json'] as const;
const installation = {directory: '/host'} satisfies HostInstallation;
const remote: InstalledRemoteHostOptions = {directory: installation.directory,
  authenticate: () => 'operator', authorization: {
    principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: () => undefined,
  }};
const acceptsInlineProfiles: Extract<keyof InstalledRemoteHostOptions, 'effectProfilePath' |
  'effectProfilePaths'> extends never ? false : true = false;
// @ts-expect-error Local has no inline Effect profile selection.
void connect({mode: 'local', owner: 'local', installation: {effectProfilePath: paths[0]}});
// @ts-expect-error Local Host opening has no inline Effect profile selection.
void openLocalHost({mode: 'local', installation: {effectProfilePaths: paths}});
// @ts-expect-error Node open uses the same adopted Effect selection.
void open({installation: {effectProfilePaths: paths}});
void publishEffect({directory: '/host', effectProfilePath: paths[0]});
// @ts-expect-error Explicit publication selects one profile.
void publishEffect({effectProfilePaths: paths});
void [remote, acceptsInlineProfiles];
