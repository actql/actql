import {connect, openLocalHost, type LocalHostInstallation} from '@actql/local-node';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {open, type EmbeddedHostInstallation, type OpenOptions} from '@actql/node';

const directory = '/host';
const installation: LocalHostInstallation = {directory};
void connect({mode: 'local', owner: 'local', installation});
void openLocalHost({mode: 'local', installation});
void open({stateDir: directory});

// @ts-expect-error The Local client uses the Host's adopted registrations.
void connect({mode: 'local', installation: {directory, connectorTable: {}}});
// A text reference selects an already adopted Source.
void openLocalHost({mode: 'local', installation: {directory, sourceProfilePath: 'source-installation.json'}});

const httpsAcceptsTable: 'connectorTable' extends keyof InstalledRemoteHostOptions ? true : false = false;
const connectAcceptsTable: 'connectorTable' extends keyof EmbeddedHostInstallation ? true : false = false;
const openAcceptsTable: 'connectorTable' extends keyof NonNullable<OpenOptions['installation']> ? true : false = false;
void [httpsAcceptsTable, connectAcceptsTable, openAcceptsTable];
