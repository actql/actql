// Exercise the independent Model State codec and the physical encrypted Store
// without granting a Checkpoint, a Run record, or authority to start I/O.
import {join} from 'node:path';
import {createCheckpointModelCustody} from '../client-checkpoint-model-custody.mjs';
import {capturedValueWire, fail, hex, IDENTIFIER} from '../client-checkpoint-admission-inputs.mjs';
import {openContinuationEvidence} from './retired-continuation-evidence.fixture.mjs';

export function modelStateStoreCustody(root: string,
  contractControl: Parameters<typeof createCheckpointModelCustody>[0]['contractControl']) {
  const key = Buffer.alloc(32, 7);
  const evidence = openContinuationEvidence({
    stateDirectory: join(root, 'checkpoints'), contractControl,
    key, keyId: `sha256:${hex(key)}`,
    preparation: () => undefined, isTerminalRunOutcome: () => false,
  });
  let closed = false;
  const custody = createCheckpointModelCustody({contractControl, evidence, IDENTIFIER,
    capturedValueWire, fail, get closed() {return closed;}});
  return {
    ...custody,
    stop() {closed = true;},
    async close() {
      closed = true;
      await evidence.close();
      key.fill(0);
    },
  };
}
