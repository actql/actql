// Run-unit Source approval retains the original Account and read occurrence.
// The installed Source reader and Journal still own physical entry and cleanup.
import {contentCid} from './local-account-config.mjs';
import {fail, IDENTIFIER} from './client-checkpoint-admission-inputs.mjs';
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
export function createCheckpointSourceSelection<Installed extends Source>({sources, installedSources}:
  Readonly<{sources: readonly Configuration[] | undefined; installedSources: readonly Installed[]}>) {
  function installedSource(occurrence: CapturedOccurrence) {
    const installed = sources === undefined ? installedSources[0]
      : installedSources.find(item => item.configuration.sourceRef ===
        occurrence.checkedSource.sourceRef);
    if (installed === undefined ||
        (installed.configuration.sourceRef !== undefined &&
          installed.configuration.sourceRef !== occurrence.checkedSource.sourceRef)) {
      fail('HeldAcquisitionChanged');
    }
    return installed;
  }
  return installedSource;
}

type SourceAuthorizationOwner = Readonly<{
  installedSource: ReturnType<typeof createCheckpointSourceSelection>;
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

// A Source authorizes its own acquisition tuple and occurrence on the
// admitted Run. The Journal owner supplies the exact persistence operation.
export async function openComputationSourceAuthorization({installedSource,
  createLocalAuthorizationGate, journalPort, hold, accountConstruction, decisionOptions,
  decide, answeringAuthorities, authorities, binding, authorityScopeCid, ownerPrincipal,
  now, maxReviewBytes, checkpointTtlMs, runValidUntil}: SourceAuthorizationOwner,
  {runId, runDefinitionCid, unitId, occurrence, declaredResults,
    continuation, beforeDefer}: ComputationSourceAuthorization) {
  // The checked Program/Plan owns Source cardinality. This original port's
  // ordinal is not a second Host limit on the number of acquired Sources.
  if (!IDENTIFIER.test(runId ?? '') || !IDENTIFIER.test(unitId ?? '') ||
      typeof runDefinitionCid !== 'string' ||
      typeof continuation !== 'function' || typeof beforeDefer !== 'function' ||
      !Array.isArray(declaredResults) ||
      ![occurrence?.stage, occurrence?.input, occurrence?.task]
        .every(value => Number.isSafeInteger(value) && value! >= 0)) {
    fail('InvalidComputationSourceContinuation');
  }
  occurrence = JSON.parse(JSON.stringify(occurrence));
  const freeze = (value: unknown) => {
    if (value !== null && typeof value === 'object') {
      for (const item of Object.values(value)) freeze(item);
      Object.freeze(value);
    }
    return value;
  };
  freeze(occurrence);
  declaredResults = Object.freeze([...declaredResults]);
  const {configuration, gate: current} = installedSource(occurrence);
  const scope = Object.freeze({version: 'actql-effect-source-read-scope/0.1',
    run_definition_cid: runDefinitionCid, unit_id: unitId,
    authority_scope_cid: authorityScopeCid,
    principal_id: ownerPrincipal, occurrence});
  const scopeCid = contentCid(scope);
  const read = await createLocalAuthorizationGate({accountConstruction,
    accountConfiguration: configuration.accountConfiguration,
    context: configuration.context, ...decisionOptions, decide,
    answeringAuthorities: answeringAuthorities ?? authorities.map(item => item.reviewerId),
    deferral: {journal: journalPort as typeof journalPort & Deferral['journal'], authorities, binding,
      async describe(view) {
        if (view.boundary !== 'acquisition' ||
            view.subject.subject_cid !== scopeCid) {
          fail('InvalidComputationSourceCheckpointBoundary');
        }
        const runtime = await loadCheckpointRuntime();
        const checkpointId = runtime.effectSourceReadCheckpointId(runId, scopeCid);
        if (checkpointId === undefined) fail('InvalidComputationSourceContinuation');
        // The acquisition owner confirms durable custody before the
        // continuation may refer to any earlier completed Source.
        await beforeDefer();
        const wire = await continuation();
        if (typeof wire !== 'string') fail('InvalidComputationSourceContinuation');
        const reviewWire = JSON.stringify({scope,
          configuration_cid: current.configurationCid,
          context_cid: current.contextCid});
        if (Buffer.byteLength(reviewWire) > maxReviewBytes) fail('CheckpointReviewTooLarge');
        const refs = await hold(runId, runDefinitionCid, reviewWire, wire);
        const created = now();
        const expires = runValidUntil === undefined ? created + checkpointTtlMs
          : Math.min(created + checkpointTtlMs, Date.parse(runValidUntil) - 1);
        if (!Number.isFinite(expires) || expires <= created) fail('RequestedEffectStopLifetimeUnavailable');
        return {priorStatus: 'running', declaredResults, body: {
          checkpoint_id: checkpointId,
          run_id: runId, run_definition_cid: runDefinitionCid,
          continuation_state_cid: refs[1],
          subject: {kind: 'run_unit', run_id: runId, unit_id: unitId,
            continuation: 'resume_unit'},
          kind: 'read_access',
          required_artifact: {artifact_type: 'read_scope', artifact_cid: scopeCid},
          review_projection_cid: refs[0],
          human_summary: `Read ${occurrence.checkedSource.sourceRef} for Run ${runId}`,
          created_at: new Date(created).toISOString(),
          expires_at: new Date(expires).toISOString(),
        }};
      },
    }});
  if (read.configurationCid !== current.configurationCid ||
      read.contextCid !== current.contextCid) {
    read.close();
    fail('SourceCheckpointConfigurationChanged');
  }
  return Object.freeze({scopeCid,
    assertCurrent: () => read.assertConfigurationCurrent(),
    authorize: (options?: Parameters<Gate['authorize']>[2]) => read.authorize('acquisition', occurrence.readTuple,
      {...options, subjectCid: scopeCid}),
    resume: (options?: Parameters<Gate['resume']>[2]) => read.resume('acquisition', occurrence.readTuple,
      {...options, subjectCid: scopeCid}),
    close: () => read.close(),
  });
}
