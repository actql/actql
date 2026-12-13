// Original Checkpoint review and answer surfaces. Store reads and signed
// answers still pass the same granted principals, Journal and Host closure.
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import {INSTALLED_EFFECT_CHECKPOINT_LIMITS} from '../host-common/installed-checkpoint-codec-limits.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {bindNodeJournalReadFunding} from './result-access.mjs';
import {coded} from './client-checkpoint-admission-inputs.mjs';

import type {createLocalAuthorizationGate} from './local-account-config.mjs';
import type {WireCheckpointPage, WireCheckpointReview, WireClientBodyByOperation} from '../../packages/client-wire/index.d.ts';
import type {ScopedFacts} from './client-values-journal-bootstrap.mjs';
import type {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';

type Gate = Awaited<ReturnType<typeof createLocalAuthorizationGate>>;
export const MODEL_CHECKPOINT_STORAGE = 'actql-installed-model-checkpoint-storage/0.1';

type CheckpointReadRequest<Operation extends 'checkpoints' | 'checkpoint-review'> =
  WireClientBodyByOperation[Operation] & Readonly<{principalId: string; signal?: AbortSignal}>;
type CheckpointReadFunding = ReturnType<typeof bindNodeJournalReadFunding>;
type CheckpointReadAccess = Readonly<{
  current(): boolean;
  fund_body: CheckpointReadFunding['body'];
  fund_run: CheckpointReadFunding['run'];
  fund_nested: CheckpointReadFunding['nested'];
  fund_construction: CheckpointReadFunding['construction'];
  fund_submission: CheckpointReadFunding['submission'];
}>;
type CombinedPublisher = Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>;
type CheckpointStorage = Parameters<Parameters<CombinedPublisher['withCheckpointEvidenceKey']>[0]>[0] &
  Readonly<{fund: CheckpointReadFunding['construction']}>;
type CombinedCheckpointReadRuntime = Readonly<{
  clientReadNodeCheckpointPage(journal: ScopedFacts, namespaceId: string, authorityScopeCid: string,
    storeAuthorityCid: string, device: bigint, inode: bigint, after: string, limit: number,
    checkpointId: string | undefined, at: string, access: CheckpointReadAccess): unknown;
  clientReadNodeCheckpointReview(journal: ScopedFacts, namespaceId: string, authorityScopeCid: string,
    storeAuthorityCid: string, device: bigint, inode: bigint, checkpointCid: string, at: string,
    limits: Readonly<{max_wire_bytes: number; max_nodes: number; max_depth: number}>,
    access: CheckpointReadAccess, evidence: CheckpointStorage): unknown;
}>;

export function installCombinedCheckpointReads({moon, journal, publisher, workspace, scope, now,
  current, checkpointConnection, readers, maxReviewBytes}: Readonly<{
    moon: unknown; journal: ScopedFacts; publisher: Pick<CombinedPublisher, 'view' | 'withCheckpointEvidenceKey'>;
    workspace: Parameters<typeof bindNodeJournalReadFunding>[0];
    scope: Readonly<{namespaceId: string; authorityScopeCid: string}>;
    now(): string; current(): void;
    checkpointConnection(request: CheckpointReadRequest<'checkpoints' | 'checkpoint-review'>): boolean;
    readers?: ReadonlySet<string>; maxReviewBytes?: number;
  }>) {
  const runtime = moon as CombinedCheckpointReadRuntime;
  const {namespaceId, authorityScopeCid} = scope;
  function accessFor(request: CheckpointReadRequest<'checkpoints' | 'checkpoint-review'>,
      authorize: () => boolean): CheckpointReadAccess {
    const {body, run, nested, construction, submission} = bindNodeJournalReadFunding(workspace, request);
    return {current: authorize, fund_body: body, fund_run: run,
      fund_nested: nested, fund_construction: construction, fund_submission: submission};
  }
  return Object.freeze({
    checkpoints(request: CheckpointReadRequest<'checkpoints'>): WireCheckpointPage {
      request.signal?.throwIfAborted();
      current();
      workspace.begin(request);
      let failure: unknown;
      try {
        const access = accessFor(request, () => checkpointConnection(request));
        const {authorityCid, device, inode} = observeOriginalLocalPublisherDatabase(publisher.view);
        const wire = checked(runtime.clientReadNodeCheckpointPage(journal, namespaceId, authorityScopeCid,
          authorityCid, device, inode, request.after, request.limit, request.checkpointId, now(), access)) as string;
        return JSON.parse(wire) as WireCheckpointPage;
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    },
    async checkpointReview(request: CheckpointReadRequest<'checkpoint-review'>): Promise<WireCheckpointReview> {
      function authorized() {
        request.signal?.throwIfAborted();
        return checkpointConnection(request) && readers?.has(request.principalId) === true;
      }
      if (maxReviewBytes === undefined || !authorized()) throw coded('CheckpointReviewDenied');
      workspace.begin(request);
      let failure: unknown;
      try {
        const access = accessFor(request, authorized);
        const {authorityCid, device, inode} = observeOriginalLocalPublisherDatabase(publisher.view);
        return await publisher.withCheckpointEvidenceKey(evidence => {
          const codec = INSTALLED_EFFECT_CHECKPOINT_LIMITS;
          const limits = {max_wire_bytes: Math.min(request.maxBytes, maxReviewBytes),
            max_nodes: codec.maxNodes, max_depth: codec.maxDepth};
          const read = runtime.clientReadNodeCheckpointReview(journal, namespaceId, authorityScopeCid,
            authorityCid, device, inode, request.checkpointCid, now(), limits, access,
            {...evidence, fund: access.fund_construction});
          return Object.freeze({kind: 'review' as const, checkpointCid: request.checkpointCid,
            artifactCid: runtimeField(read, 0) as string, contentBase64: runtimeField(read, 1) as string,
            byteLength: runtimeField(read, 2) as number});
        });
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    },
  });
}

export async function authorizeLocalCheckpointSigning(gate: Gate, siteKey: string,
    signingResource: string, subjectCid: string, signal?: AbortSignal) {
  const decisions: Awaited<ReturnType<Gate['authorize']>>[] = [];
  for (const [resource, operation] of [['run', 'read'], ['run', 'resolve'], [signingResource, 'sign']] as const) {
    signal?.throwIfAborted();
    const decision = await gate.authorize('preparation',
      {connection: siteKey, resource, operation}, {subjectCid, signal});
    if (decision.action !== 'dispatch') throw new ExecutionAuthorizationError(decision);
    decisions.push(decision);
  }
  return () => {
    gate.assertConfigurationCurrent();
    for (const decision of decisions) gate.assertAccountCurrent(decision);
  };
}
