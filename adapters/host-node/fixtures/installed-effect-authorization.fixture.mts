import assert from 'node:assert/strict';
import {runtimeCore} from '../../host-common/runtime-core.mjs';
import {installedCheckpointLimits, installedHostDeciderOptions, openInstalledEffectCheckpointAuthorization,
  withCombinedEffectDecision, type InstalledCheckpointAuthorization} from '../client-checkpoints.mjs';
import {canonicalJson} from '../local-account-config.mjs';

type Runtime = Parameters<typeof runtimeCore>[0];
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

// Use the installed Effect's actual shared gate and limits. These tests stop at
// the physical decision callback and cannot persist or answer a Checkpoint.
export async function installedEffectAuthorizationFixture(moon: Runtime,
    options: InstalledCheckpointAuthorization = {}) {
  const authorization = {...options, accountConfiguration: canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'effect-decision',
    entries: [{entry_id: 'records', outcome: 'delegate', principal: {all: true},
      connection: {any_of: ['reference']}, resource: {any_of: ['records']},
      operation: {any_of: ['effect', 'read']}, exclusions: []}],
  })};
  const ownerPrincipal = 'owner';
  const authorityScopeCid = cid('3');
  const authorities = [{keyId: 'reviewer-key', reviewerId: 'reviewer'}];
  const decider = installedHostDeciderOptions(authorization, ['reviewer']);
  const {binding, configurationCid} = await withCombinedEffectDecision({
    ownerPrincipal, authorityScopeCid, siteKey: 'local', realizationKey: 'source-free-values',
    environmentCid: cid('4'), authorization, decider,
  }, undefined, ({binding, configurationCid}) => ({binding, configurationCid}));
  const limits = installedCheckpointLimits(authorization);
  const unexpected = (): never => assert.fail('The Effect decision must not persist a Checkpoint');
  return {
    open(runId: string) {
      return openInstalledEffectCheckpointAuthorization({
        account: {principal: ownerPrincipal, accountConfiguration: authorization.accountConfiguration, ...decider},
        configurationCid, authorityScopeCid, contractControl: runtimeCore(moon).publicationControl,
        journalPort: {persistCheckpoint: unexpected, submitResolution: unexpected},
        holdEffectEvidence: unexpected, binding, authorities, effectClaims: [],
        checkpointTtlMs: limits.checkpointTtlMs, maxReviewBytes: limits.maxReviewBytes, now: Date.now,
      }, {runId, runDefinitionCid: cid('1'), unitId: 'effect', declaredResults: ['answer'],
        reviewWire: '{}', continuationWire: '{}', beforeDefer: unexpected});
    },
    close: decider.decisionBudget.close,
  };
}
