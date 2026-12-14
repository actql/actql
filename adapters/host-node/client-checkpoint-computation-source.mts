// Run-unit Source approval retains the original Account and read occurrence.
// The installed Source reader and Journal still own physical entry and cleanup.
import {contentCid} from './local-account-config.mjs';
import {coded} from './client-checkpoint-admission-inputs.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';

import type {CapturedOccurrence} from './client-checkpoint-admission-inputs.mjs';
import type {EffectAuthorizationJournal} from './client-checkpoints.mjs';
import type {createLocalAuthorizationGate as installGate} from './local-account-config.mjs';

type Options = NonNullable<Parameters<typeof installGate>[0]>;
type Gate = Awaited<ReturnType<typeof installGate>>;
type Configuration = Pick<Options, 'accountConfiguration' | 'context'> & Readonly<{sourceRef?: string}>;
type Source = Readonly<{configuration: Configuration; gate: Pick<Gate, 'configurationCid' | 'contextCid'>}>;
type JournalPort = Pick<EffectAuthorizationJournal, 'persistCheckpoint' | 'submitResolution'>;
type Deferral = NonNullable<Options['deferral']>;
export type ComputationSourceAuthorization = Readonly<{
  runId: string; runDefinitionCid: string; unitId: string; occurrence: CapturedOccurrence;
  declaredResults: readonly string[]; continuation(): Promise<string> | string; beforeDefer(): unknown;
}>;
type SourceAuthorizationOwner = Readonly<{
  sources?: readonly Configuration[]; installedSources: readonly Source[];
  createLocalAuthorizationGate: typeof installGate;
  journalPort: JournalPort;
  accountConstruction: Options['accountConstruction'];
  decisionOptions: Pick<Options, 'decisionBudget' | 'decisionTimeoutMs'>;
  decide: Options['decide']; answeringAuthorities: Options['answeringAuthorities'];
  authorities: Deferral['authorities']; binding: Deferral['binding'];
  authorityScopeCid: string; ownerPrincipal: string; now(): number;
  maxReviewBytes: number; checkpointTtlMs: number; runValidUntil?: string;
  hold(runId: string, runDefinitionCid: string, reviewWire: string, continuationWire: string):
    PromiseLike<readonly string[]>;
}>;

type SourceGate = Readonly<{
  scopeCid: string;
  assertCurrent: Gate['assertConfigurationCurrent'];
  authorize(options?: Parameters<Gate['authorize']>[2]): ReturnType<Gate['authorize']>;
  resume(options?: Parameters<Gate['resume']>[2]): ReturnType<Gate['resume']>;
  close: Gate['close'];
}>;

export async function openComputationSourceAuthorization(
  owner: SourceAuthorizationOwner, input: ComputationSourceAuthorization,
): Promise<SourceGate> {
  const runtime = await loadCheckpointRuntime();
  return runtime.openEffectReadAuthorization(true, owner, input, {
    refusal: coded,
    create_gate: owner.createLocalAuthorizationGate,
    source_scope_cid: contentCid,
  }) as Promise<SourceGate>;
}
