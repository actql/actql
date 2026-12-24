import type {InferEvidenceCaptureScope} from '@actql/node';

declare const capture: InferEvidenceCaptureScope;
const kind: 'full' | 'typed-input' | 'usage' = capture.kind;
void kind;
