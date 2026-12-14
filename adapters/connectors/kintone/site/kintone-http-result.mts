export type KintoneBoundedHttpRead = (status: number | undefined, body: () => unknown,
  bytes: number, code: string) => Uint8Array;

export type KintoneHttpWrite = <Observation, Value>(status: number, observation: Observation,
  project: () => Value) => Value | Readonly<{
    kind: 'unclassified-response'; observation: Observation; cause: unknown;
  }>;

export type KintoneHttpTarget = Readonly<{operation: string; method: 'POST' | 'PUT';
  path: string; override: 'GET' | 'DELETE' | undefined}>;
