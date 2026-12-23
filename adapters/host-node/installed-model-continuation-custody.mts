type Provenance = 'immediate' | 'deferred';
type ResumeClaim = Readonly<{runId: string; intentId: string; claimant: string; generation: number}>;
type DeferredReference = Omit<ResumeClaim, 'runId'> & Readonly<{checkpointCid: string; resolutionCid: string}>;
type ModelCallReference = Readonly<{
  runId: string; runDefinitionCid: string; preparedInvocationCid: string;
  scopeCid: string; providerBindingCid: string; inputArtifactCid: string;
  taskIndex: number; strategyRevision: number;
  ordinal: number; slotCid: string; attemptIndex: number; attemptCid: string;
  authorityCid?: string; provenance?: Provenance;
}> & Partial<DeferredReference>;
type Entry = ModelCallReference & Readonly<{provenance: Provenance}>;

export type ModelCallObservationJournal = Readonly<{
  observeImmediateModelCall(entry: Entry): AwaitableObservation;
  observeResumedCall(entry: Entry): AwaitableObservation;
}>;
type CallObservation = Readonly<{state: 'EnteredUnknown' | 'SavedSuccess' | 'SavedFailure' | 'Unsent'}>;
type AwaitableObservation = CallObservation | PromiseLike<CallObservation>;
