// Authored SDK view of the compiled Client ABI. The backend cannot infer the
// detached JS data type or the public rejection vocabulary from the ABI.
import type {projectRejectedRunObservation} from '../operation-presentation.mjs';
import type {ResponseData} from './data.mjs';

export function createRunObservation(version: string, statuses: readonly string[]):
  (reply: ResponseData, decode: (reply: ResponseData) => boolean,
   rejected: (problem: Parameters<typeof projectRejectedRunObservation>[2]) => never) => void;
