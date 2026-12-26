import {connect as connectLocal, publishSource, type RestConnectorOptions} from '../../../packages/local-node/index.js';
import {connect, type EmbeddedHostInstallation} from '../../../packages/node/index.js';

const projectDirectory = '/project';
const directory = '/project/store';
const decodePage: NonNullable<RestConnectorOptions['decodePage']> = {dock: rows => rows};
const restConnectors: RestConnectorOptions = {projectDirectory, decodePage};
const installation: EmbeddedHostInstallation = {directory, restConnectors};
void connect({mode: 'local', installation});
void connectLocal({mode: 'local', installation: {directory, restConnectors}});
void publishSource({directory, projectDirectory, decodePage});

// @ts-expect-error Only the Host can select the installed registrations.
void connect({mode: 'local', installation: {directory, connectorTable: {}}});
// @ts-expect-error Decode only the received rows, without a credential or transport argument.
void publishSource({directory, projectDirectory, decodePage: {dock: (rows: string, token: string) => rows + token}});
// @ts-expect-error An asynchronous transformation cannot return the received page synchronously.
void connectLocal({mode: 'local', installation: {directory, restConnectors: {decodePage: {dock: async (rows: string) => rows}}}});
// @ts-expect-error Registration is read-only through the installed view.
decodePage.dock = (rows: string) => rows;
