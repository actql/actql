import {connect, openLocalHost, createInstalledConnectorTable, publishSource, publishEffect,
  type InstalledConnectorEntry, type InstalledConnectorTable,
  type LocalHostInstallation} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import type {EmbeddedHostInstallation, OpenOptions} from '@actql/node';

const entries: readonly InstalledConnectorEntry[] = [{name: 'example',
  registration: 'example', revision: 'example/0.1',
  source: {profileVersion: 'actql-installed-example-source/0.1',
    load: async () => ({check() {}, identityParts() {}, load() {}})}}];
const connectorTable = createInstalledConnectorTable(entries);
const installation: LocalHostInstallation = {directory: '/host'};
void connect({mode: 'local', owner: 'local', installation});
// @ts-expect-error Local uses the installed registrations at its directory.
void openLocalHost({mode: 'local', installation: {connectorTable}});
// @ts-expect-error Local uses the installed registrations at its directory.
void connect({mode: 'local', owner: 'local', installation: {connectorTable}});
const http: InstalledRemoteHostOptions = {directory: '/host', authenticate: () => 'owner',
  authorization: {principal: 'owner', connection: 'local', realization: 'source-free-values',
    currentAccount: () => undefined}};
const acceptsTableAtHttps: 'connectorTable' extends keyof InstalledRemoteHostOptions ? true : false = false;
const acceptsTableAtNodeConnect: 'connectorTable' extends keyof EmbeddedHostInstallation ? true : false = false;
const acceptsTableAtNodeOpen: 'connectorTable' extends keyof NonNullable<OpenOptions['installation']> ? true : false = false;
void publishSource({sourceProfilePath: '/source.json', connectorTable});
void publishEffect({effectProfilePath: '/effect.json', connectorTable});
// @ts-expect-error A plain object is not an admitted table handle.
const forged: InstalledConnectorTable = {};
// @ts-expect-error Installation loading is a lazy function, not an import URL.
createInstalledConnectorTable([{name: 'bad', source: {profileVersion: 'v', load: './provider.mjs'}}]);
// @ts-expect-error The entry inventory is readonly.
entries.push({name: 'later'});
void [http, forged, acceptsTableAtHttps, acceptsTableAtNodeConnect, acceptsTableAtNodeOpen];
