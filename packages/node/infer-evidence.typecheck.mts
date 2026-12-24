import {connect, type InferEvidenceCaptureScope} from '@actql/node';

// @ts-expect-error Local uses adopted Model settings and registered physical transport.
void connect({mode: 'local', installation: {modelInstallation: {}}});
// @ts-expect-error An SDK connection cannot install an independent Evidence sink.
void connect({mode: 'local', installation: {inferEvidence: {target: 'named'}}});

declare const capture: InferEvidenceCaptureScope;
const kind: 'full' | 'typed-input' | 'usage' = capture.kind;
// @ts-expect-error Logical target names cannot be physical row offsets.
const physicalTarget: InferEvidenceCaptureScope = {...capture, target: 1};
// @ts-expect-error The capture kind describes an existing disclosure.
const unknownDisclosure: InferEvidenceCaptureScope = {...capture, kind: 'reconstructed-physical'};
void [kind, physicalTarget, unknownDisclosure];
