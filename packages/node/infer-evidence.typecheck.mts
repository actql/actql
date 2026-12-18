import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost, type InstalledRemoteHostOptions} from '@actql/local-node/http-host';
const installation: InstalledRemoteHostOptions = {
  directory: '/host', authenticate: () => 'owner',
  modelInstallation: {}, llm: {transport: () => []},
  inferEvidence: {
    target: 'named', destination: 'local:independent-evaluator', maxBytes: 65536,
    authorizeCapture: binding => binding.purpose === 'capture',
    sink: {capture: async () => ({status: 'incomplete', reason: 'RequiredEvidenceUnavailable'}), record: async () => {}},
  },
};
void openInstalledRemoteHttpHost(installation);
// @ts-expect-error Local does not accept inline Model installations.
void connect({mode: 'local', installation: {modelInstallation: {}, llm: {transport: () => []}}});
const multiple: InstalledRemoteHostOptions = {...installation, inferEvidence: {
  ...installation.inferEvidence!, target: ['first_assessment', 'second_assessment'] as const,
}};
void openInstalledRemoteHttpHost(multiple);
const invalid: InstalledRemoteHostOptions = {...installation, inferEvidence: {
  ...installation.inferEvidence!,
  // @ts-expect-error Logical target names cannot be physical row offsets.
  target: ['first_assessment', 1],
}};
void invalid;

const typedInput: InstalledRemoteHostOptions = {...installation, inferEvidence: {
  ...installation.inferEvidence!, kind: 'typed-input',
}};
void openInstalledRemoteHttpHost(typedInput);
const invalidKind: InstalledRemoteHostOptions = {...installation, inferEvidence: {
  ...installation.inferEvidence!,
  // @ts-expect-error Only an explicit typed-input projection extends the full default.
  kind: 'reconstructed-physical',
}};
void invalidKind;

const obsolete: InstalledRemoteHostOptions = {...installation, inferEvidence: {
  ...installation.inferEvidence!,
  // @ts-expect-error Capture permissions are for the whole call set.
  authorize: () => true,
}};
void obsolete;
