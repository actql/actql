import type {HostInstallation, SourceProfilePaths} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {connect, openLocalHost} from '@actql/local-node';

const paths: SourceProfilePaths = ['/profiles/first.json', '/profiles/second.json',
  '/profiles/third.json'];
const installation = {directory: '/host', sourceProfilePaths: paths} satisfies HostInstallation;
const remote: InstalledRemoteHostOptions = {directory: installation.directory,
  authenticate: () => 'operator', authorization: {
    principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: () => undefined,
  }};
const acceptsInlineProfiles: Extract<keyof InstalledRemoteHostOptions, 'sourceProfilePath' |
  'sourceProfilePaths'> extends never ? false : true = false;
const singular: HostInstallation = {sourceProfilePath: '/profiles/one.json'};
const absent: HostInstallation = {};
// @ts-expect-error Local adopts the Source selection from its directory.
void connect({mode: 'local', owner: 'local', installation: {sourceProfilePaths: paths}});
// A text reference identifies the Source already adopted by this Host.
void openLocalHost({mode: 'local', installation: {sourceProfilePath: 'source-installation.json'}});
// @ts-expect-error A supplied configuration cannot replace the adopted Source.
void openLocalHost({mode: 'local', installation: {sourceProfilePath: {table: 'records'}}});
// @ts-expect-error The plural entry does not replace the existing singular entry.
const one: SourceProfilePaths = ['/profiles/one.json'];
// @ts-expect-error Omit Source options to install no Source.
const empty: SourceProfilePaths = [];
// @ts-expect-error A selected profile path is text.
const malformed: SourceProfilePaths = ['/profiles/first.json', 2];
// @ts-expect-error The caller cannot mutate the readonly published selection.
paths.push('/profiles/fourth.json');
void [remote, acceptsInlineProfiles, singular, absent, one, empty, malformed];
