import type {HostInstallation} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {connect, openLocalHost, publishSource} from '@actql/local-node';
import {open} from '@actql/node';

const paths = ['/profiles/first.json', '/profiles/second.json', '/profiles/third.json'] as const;
const installation = {directory: '/host'} satisfies HostInstallation;
const remote: InstalledRemoteHostOptions = {directory: installation.directory,
  authenticate: () => 'operator', authorization: {
    principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: () => undefined,
  }};
const acceptsInlineProfiles: Extract<keyof InstalledRemoteHostOptions, 'sourceProfilePath' |
  'sourceProfilePaths'> extends never ? false : true = false;
void connect({mode: 'local', owner: 'local', installation});
void open({stateDir: installation.directory});
// @ts-expect-error Local adopts the Source selection from its directory.
void connect({mode: 'local', owner: 'local', installation: {sourceProfilePaths: paths}});
// @ts-expect-error Node open uses the same adopted Source selection.
void open({installation: {sourceProfilePaths: paths}});
// A text reference identifies the Source already adopted by this Host.
void openLocalHost({mode: 'local', installation: {sourceProfilePath: 'source-installation.json'}});
// @ts-expect-error A supplied configuration cannot replace the adopted Source.
void openLocalHost({mode: 'local', installation: {sourceProfilePath: {table: 'records'}}});
void publishSource({directory: '/host', sourceProfilePath: paths[0]});
// @ts-expect-error Explicit publication selects one profile.
void publishSource({sourceProfilePaths: paths});
void [remote, acceptsInlineProfiles];
