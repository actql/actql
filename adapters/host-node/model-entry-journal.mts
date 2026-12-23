import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

export type NodeRemainingPublicationCapacity = () => Readonly<{bytes: bigint; objects: bigint}>;
type EvidenceStorage = Readonly<{
  key: Uint8Array;
  files: object;
  max_record_bytes: number;
  remaining_capacity: NodeRemainingPublicationCapacity;
  fund(bytes: bigint): boolean;
}>;

export type NodeModelRunEvidence = Readonly<{
  retainSources(evidence: readonly unknown[]): Promise<void>;
  retainCompletion(observation: unknown, invocation: unknown): Promise<void>;
}>;

type SavedModelSettlement = 'SavedSuccess' | 'SavedFailure';
type RestoredModelResponseAdmission = Readonly<{
  checkpoint_cid: string; intent_id: string; claimant: string; generation: number; resolution_cid: string;
}>;
type RestoredModelAttempt = Readonly<{attempt_wire: string; authority_wire: string; authority_cid: string;
  deferred?: RestoredModelResponseAdmission}>;
export type RestoredModelCall = Readonly<{
  slot: number;
  attemptCid: string;
}> & (Readonly<{state: 'EnteredUnknown'; original?: RestoredModelAttempt}> | Readonly<{state: SavedModelSettlement; bundleCid: string}>);

export type NodeModelEvidenceLoan = <Value extends SynchronousRuntimeData>(
  use: (evidence: Omit<EvidenceStorage, 'fund'>) => Value,
) => Promise<Value>;
export type NodeModelResourceCutEvidenceLoan = <Value extends SynchronousRuntimeData>(
  bounds: Readonly<{maxWireBytes: number; maxDirectoryEntries: number}>, current: () => void,
  use: (input: Omit<EvidenceStorage, 'fund'>, settlement: Omit<EvidenceStorage, 'fund'>,
    originalStateFiles: object) => Value,
) => Promise<Value>;
