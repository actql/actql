import type {HostInstallation, SourceProfilePaths} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {connect, openLocalHost} from '@actql/local-node';

const paths: SourceProfilePaths = ['/profiles/first.json', '/profiles/second.json',
  '/profiles/third.json'];
const installation: HostInstallation = {directory: '/host', sourceProfilePaths: paths};
const remote: InstalledRemoteHostOptions = {...installation, directory: '/host',
  authenticate: () => 'operator'};
const singular: HostInstallation = {sourceProfilePath: '/profiles/one.json'};
const absent: HostInstallation = {};
// @ts-expect-error Local adopts the Source selection from its directory.
void connect({mode: 'local', owner: 'local', installation: {sourceProfilePaths: paths}});
// @ts-expect-error Local open has no inline Source profile selection.
void openLocalHost({mode: 'local', installation: {sourceProfilePath: '/profiles/one.json'}});
// @ts-expect-error The plural entry does not replace the existing singular entry.
const one: SourceProfilePaths = ['/profiles/one.json'];
// @ts-expect-error Omit Source options to install no Source.
const empty: SourceProfilePaths = [];
// @ts-expect-error A selected profile path is text.
const malformed: SourceProfilePaths = ['/profiles/first.json', 2];
// @ts-expect-error The caller cannot mutate the readonly published selection.
paths.push('/profiles/fourth.json');
void [remote, singular, absent, one, empty, malformed];
