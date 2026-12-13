import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {createLocalAuthorizationGate} from './local-account-config.mjs';
import {fail, hex, IDENTIFIER} from './client-checkpoint-admission-inputs.mjs';
import {MODEL_CHECKPOINT_STORAGE} from './client-checkpoint-review.mjs';

import type {ModelCheckpointCallSet} from '../host-common/authorization-gate.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';
import type {openSqliteCheckpointJournal} from './sqlite-checkpoint-journal.mjs';

type GateOptions = NonNullable<Parameters<typeof createLocalAuthorizationGate>[0]>;
type Gate = Awaited<ReturnType<typeof createLocalAuthorizationGate>>;
type Deferral = NonNullable<GateOptions['deferral']>;
type Journal = ReturnType<typeof openSqliteCheckpointJournal>;
type JournalPort = Pick<Journal, 'persistCheckpoint' | 'submitResolution'>;
type RunUnit = Readonly<{runId: string; runDefinitionCid: string; unitId: string}>;
type ModelCheckpointPort = JournalPort & Readonly<{
  modelParentResume?: Readonly<{claim: Readonly<{runId: string}>; checkpointCid: string}>;
  attachModelCallSetCheckpoint?: Journal['attachModelCallSetCheckpoint'];
}>;
type ModelApproval = RunUnit & Readonly<{
  scopeCid: string; tuple: Parameters<Gate['authorize']>[1];
  declaredResults: readonly string[];
  modelCallSet: ModelCheckpointCallSet;
  reviewWire: string; continuationWire: string; beforeDefer(): unknown;
}>;
type ModelAuthorization = ModelApproval & Readonly<{
  journalPort?: ModelCheckpointPort; attachImmediate?: boolean;
}>;
type ApprovalEvidence = Readonly<{
  reference(runId: string, name: 'review_projection', wire: string): Readonly<{semantic_cid: string}>;
  hold(runId: string, runDefinitionCid: string, items: readonly Readonly<{
    name: 'review_projection' | 'continuation_record'; wire: string;
  }>[]): PromiseLike<readonly string[]>;
}>;

type Installation = Readonly<{
  account: Pick<GateOptions, 'accountConfig' | 'accountConstruction' | 'accountConfiguration' |
    'decisionBudget' | 'decisionTimeoutMs' | 'decide' | 'answeringAuthorities'>;
  gate: Pick<Gate, 'configurationCid' | 'contextCid'>;
  principal: string;
  contractControl: Pick<ReturnType<typeof runtimeCore>['publicationControl'], 'admitRunEvidence'>;
  evidence: Pick<ReturnType<typeof openContinuationEvidence>, 'reference' | 'hold'>;
  journal: ModelCheckpointPort;
  authorities: NonNullable<Deferral['authorities']>;
  binding: Deferral['binding'];
  maxReviewBytes: number;
  checkpointTtlMs: number;
  now(): number;
}>;

export async function openInstalledModelAuthorization(
  {account, gate, principal}: Pick<Installation, 'account' | 'gate' | 'principal'>,
  {scopeCid, tuple}: Pick<ModelApproval, 'scopeCid' | 'tuple'>, deferral?: Deferral,
) {
  const model = await createLocalAuthorizationGate({...account, principal,
    requiredClaims: ['invocation_scope_approved'], deferral});
  if (model.configurationCid !== gate.configurationCid || model.contextCid !== gate.contextCid) {
    model.close();
    fail('ModelCheckpointConfigurationChanged');
  }
  return Object.freeze({scopeCid, configurationCid: model.configurationCid, contextCid: model.contextCid,
    authorize: (options?: Parameters<Gate['authorize']>[2]) => model.authorize('activation', tuple,
      {...options, subjectCid: scopeCid}),
    resume: (options?: Parameters<Gate['resume']>[2]) => model.resume('activation', tuple,
      {...options, subjectCid: scopeCid}),
    close: model.close, cleanup: model.cleanup, cleanupPending: model.cleanupPending,
  });
}

export function installedModelCheckpointDeferral({contractControl, evidence, authorities,
  binding, maxReviewBytes, checkpointTtlMs, now}: Pick<Installation, 'contractControl' |
  'authorities' | 'binding' | 'maxReviewBytes' | 'checkpointTtlMs' | 'now'> & Readonly<{
    evidence: ApprovalEvidence;
  }>, {runId, runDefinitionCid, unitId, scopeCid, declaredResults, modelCallSet,
    reviewWire, continuationWire, beforeDefer}: ModelApproval, journal: Deferral['journal']): Deferral {
  const review = contractControl.admitRunEvidence('run_review_projection',
    reviewWire, {maxWireBytes: maxReviewBytes, maxNodes: 10000, maxDepth: 64});
  if (review.wire !== reviewWire || modelCallSet.reviewWire !== undefined &&
      modelCallSet.reviewWire !== reviewWire) fail('ModelReviewProjectionMismatch');
  return {journal, authorities, binding, async describe(view) {
    if (view.boundary !== 'activation' || view.tuple.operation !== 'infer' ||
        view.subject.subject_cid !== scopeCid) fail('InvalidModelCheckpointBoundary');
    await beforeDefer();
    if (Buffer.byteLength(reviewWire) > maxReviewBytes) fail('CheckpointReviewTooLarge');
    const evidenceId = `model-${runId}`;
    // The review's semantic CID excludes its self field. The retained
    // continuation binds that identity to the full-byte storage digest.
    const storedReview = evidence.reference(evidenceId, 'review_projection', reviewWire).semantic_cid;
    const storedContinuation = canonicalValueJson({version: MODEL_CHECKPOINT_STORAGE,
      run_definition_cid: runDefinitionCid, model_invocation_scope_cid: scopeCid,
      review_projection_cid: review.identity, review_storage_cid: storedReview,
      continuation_wire: continuationWire});
    const refs = await evidence.hold(evidenceId, runDefinitionCid, [
      {name: 'review_projection', wire: reviewWire},
      {name: 'continuation_record', wire: storedContinuation},
    ]);
    const created = now();
    return {priorStatus: 'running', declaredResults: [...declaredResults],
      modelCallSet: {...modelCallSet, reviewWire}, body: {
        checkpoint_id: `model-${hex(scopeCid)}`,
        run_id: runId, run_definition_cid: runDefinitionCid,
        continuation_state_cid: refs[1],
        subject: {kind: 'run_unit', run_id: runId, unit_id: unitId, continuation: 'resume_unit'},
        kind: 'model_invocation',
        required_artifact: {artifact_type: 'model_invocation_scope', artifact_cid: scopeCid},
        review_projection_cid: review.identity,
        human_summary: `Approve fixed Model calls for Run ${runId}`,
        created_at: new Date(created).toISOString(),
        expires_at: new Date(created + checkpointTtlMs).toISOString(),
      }};
  }};
}

// Model activation owns its fixed approval subject independently of the
// installed Journal and the physical custody of its review and continuation.
export function bindInstalledModelAuthorization({account, gate, principal, contractControl, evidence,
  journal, authorities, binding, maxReviewBytes, checkpointTtlMs, now}: Installation) {
  return async function modelAuthorization(inputs: ModelAuthorization) {
    const {runId, runDefinitionCid, unitId, scopeCid, tuple,
    declaredResults, modelCallSet, reviewWire, continuationWire, beforeDefer,
      journalPort = journal, attachImmediate = false} = inputs;
    if (!IDENTIFIER.test(runId ?? '') || typeof unitId !== 'string' || unitId.length === 0 ||
        typeof runDefinitionCid !== 'string' || typeof scopeCid !== 'string' ||
        tuple?.operation !== 'infer' || typeof tuple.connection !== 'string' ||
        typeof tuple.resource !== 'string' || !Array.isArray(declaredResults) ||
        typeof reviewWire !== 'string' || typeof continuationWire !== 'string' ||
        typeof beforeDefer !== 'function' || typeof attachImmediate !== 'boolean' ||
        modelCallSet === null || typeof modelCallSet !== 'object') {
      fail('InvalidInstalledModelContinuation');
    }
    if (attachImmediate && journalPort !== journal &&
        (!Object.hasOwn(journalPort, 'modelParentResume') ||
         journalPort.modelParentResume?.claim?.runId !== runId ||
         typeof journalPort.modelParentResume?.checkpointCid !== 'string' ||
         !Object.hasOwn(journalPort, 'attachModelCallSetCheckpoint') ||
         typeof journalPort.attachModelCallSetCheckpoint !== 'function' ||
         journalPort.attachModelCallSetCheckpoint === journal.attachModelCallSetCheckpoint)) {
      fail('ModelImmediateCheckpointChainingUnsupported');
    }
    const port = !attachImmediate ? journalPort : {...journalPort,
      persistCheckpoint: (checkpoint: Parameters<Journal['attachModelCallSetCheckpoint']>[0]) => journalPort.attachModelCallSetCheckpoint!(checkpoint)};
    const deferral = installedModelCheckpointDeferral({contractControl, evidence, authorities,
      binding, maxReviewBytes, checkpointTtlMs, now}, {...inputs, declaredResults: Object.freeze([...declaredResults])},
      port as JournalPort & Deferral['journal']);
    return openInstalledModelAuthorization({gate, principal,
      account: {...account, answeringAuthorities: account.answeringAuthorities ?? authorities.map(item => item.reviewerId)}},
      {scopeCid, tuple: {connection: tuple.connection, resource: tuple.resource, operation: 'infer'}}, deferral);
  };
}
