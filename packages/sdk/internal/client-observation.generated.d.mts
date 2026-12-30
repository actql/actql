// Authored types for the private linked MoonBit ABI.
import type {RunObservationFailureExplanation, RunReference, RunState} from '../index.mjs';
import type {WireControlCommand} from '@actql/client-wire';
import type {ClientError} from './errors.mjs';

type Operation = RunObservationFailureExplanation['operation'];
type Body = {ref: RunReference; until?: string | null; since?: number | null};
type Outcome = {state: RunState} | {error: ClientError};
type Completion<Reply> = Record<'unreadable' | 'uncapturable', () => Reply> & {
  received(value: unknown): Reply;
  refused(wireCode: string, failure: ClientError): Reply;
};

export type RunObservationTransport = <Reply>(operation: Operation, body: Body,
  signal: AbortSignal | undefined, complete: Completion<Reply>) => Promise<Reply>;

type ObservedFailure = 'unreadable' | 'malformed' | 'contract' | 'unknownState' | 'stale';
type WaitFailure = 'invalidWait' | 'waitAborted' | 'waitTimedOut';
type Projection = Record<ObservedFailure, (operation: Operation) => Outcome> &
  Record<WaitFailure, () => Outcome> & {
    accept(state: RunState): Outcome;
    unavailable(operation: Operation, error: ClientError): Outcome;
  };

type RunObservation = Record<'status' | 'reconcile', (signal?: AbortSignal) => Promise<Outcome>> & {
  wait(until?: string | null, since?: number | null, signal?: AbortSignal): Promise<Outcome>;
};

export function createRunObservation(ref: RunReference, transport: RunObservationTransport,
  projection: Projection): RunObservation;

export function selectSourceQueryResult(state: RunState, selected: string | undefined): {name: string} | {code: string};
export function checkObservationInputsMatch(expectedScope: string, report: unknown, prepareSubmitted: () => number,
  submitted: (name: string) => {kind: string; bytes: number} | undefined): boolean;


export function controlResponseWireLimit(): number;
export function resourceResponseWireLimit(payloadBytes: number): number;
export function reviewResponseWireLimit(payloadBytes: number): number;
export function verifyCheckpointReview(reply: unknown, checkpointCid: string, maxBytes: number,
  expectedProjection: unknown):
  {artifactCid: string; bytes: Uint8Array} | {code: 'InvalidHostCheckpointReview' | 'ReviewIntegrityFailed'};
export function reviewContentMatchesCid(bytes: Uint8Array, cid: string): boolean;
export function countResponseBytes(limit: number, previous: number, incoming: number, refuse: () => never): number;
export function resultReadLimit(requested: unknown, maximum: number): number | null;
export function resultRowRetainedRefusal(size: number, rowLimit: number, rows: number, bytes: number,
  maxRows: number | undefined, maxBytes: number | undefined): string | undefined;

export function hostOperationIsSubmission(operation: string): boolean;
export function hostHttpResponseSucceeded(status: number): boolean;
export function classifyHostHttpFailure(operation: string, status: number, candidate: unknown):
  Readonly<{kind: 'submissionUnknown' | 'ownedReadRefusal' | 'refused'; code: string}>;
export function projectHostTraceHeaders(parent: unknown): Readonly<{traceparent: string}> | null;
export function validHttpConnectionCredential(credential: unknown, connectionString: boolean): credential is string;

export function prepareRunResumeCommand(ref: RunReference, operationId: unknown, expectedRevision: unknown,
  until: unknown): WireControlCommand | null;
export function resolveRunCancellationRevision(expectedRevision: unknown, validateReference: (revision: number) => boolean,
  observeControl: () => Promise<RunState['control']>):
  Promise<number | 'InvalidCancellationReference' | 'CancellationRevisionUnavailable'>;

export function canonicalJsonText(value: unknown, dataKeys: boolean): string;
export function canonicalContentCid(value: unknown, dataKeys: boolean): string;
export function canonicalBytesCid(value: Uint8Array): string;
export function submittedIntentCid(body: unknown, prepared?: string): string;
export function resultDescriptionCidsMatch(answer: unknown, name: string): boolean;
export function selfCidMatches(value: unknown): boolean;
export function planIdentityMatches(value: unknown): boolean;
export function explanationFactsMatch(value: unknown): boolean;
