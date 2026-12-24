import type {HostInstallation, LocalHostInstallation} from './index.js';
import type {InstalledRemoteHostOptions} from './http-host.js';
import {open} from '@actql/node';

const calendarArtifact = {tableBytes: new Uint8Array()};
const local: HostInstallation = {
  // @ts-expect-error The adopted installation selects the semantic calendar table.
  calendarArtifact,
};
const embedded: LocalHostInstallation = {
  // @ts-expect-error The Local Host does not accept inline calendar artifacts.
  calendarArtifact,
};
// @ts-expect-error Node open uses the adopted semantic calendar table.
void open({installation: {calendarArtifact}});
const remote: InstalledRemoteHostOptions = {directory: 'private-custody',
  authenticate: () => undefined, authorization: {principal: 'operator', connection: 'cli',
    realization: 'source-free-values', currentAccount: () => undefined},
  // @ts-expect-error HTTPS selects its calendar table from the adopted installation.
  calendarArtifact};
void [local, embedded, remote];
