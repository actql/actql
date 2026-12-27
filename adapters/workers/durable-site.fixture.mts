import {instantiate} from '../../_build/workers/modules/bridge.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';

function refusal(operation: () => unknown) {
  try { operation(); } catch (error) {
    if (error instanceof Error) return error.message;
    throw error;
  }
  throw new Error('Expected durable Site refusal');
}

export function durableSiteCase() {
  const moon = instantiate({hashSeed: 0});
  const core = runtimeCore(moon), control = core.remoteSiteControl;
  const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
  const site = core.siteControl.create({key: 'worker-durable', generation: 1,
    runtimeRevision: cid('a'), maxConcurrentOperations: 1, maxConcurrentTransfers: 1,
    maxRetainedBytes: 1024n, maxExecutionBytes: 1024n});
  const request = control.prepare({coordinatorAuthority: 'coordinator-a',
    runDefinitionCid: cid('0'), taskKey: 'task-a', taskAttempt: 1,
    dispatchId: 'dispatch-a', siteKey: 'worker-durable', siteGeneration: 1,
    runtimeBundleCid: cid('a'), connectorRegistration: 'local',
    connectorRevision: 'local/1', strategyRevision: 'strategy/1',
    inputBindingCid: cid('1'), obligationsCid: cid('2'), budgetCid: cid('3'),
    evidenceIssuerCapabilityCid: cid('b'), grantCid: cid('4')});
  const outputIntentInput: Parameters<typeof control.prepareOutputIntent>[1] = {storeAuthorityCid: cid('c'), publicationAttemptCid: cid('d'),
    resultDefinitionCid: cid('e'), orderingEvidenceCid: cid('f'),
    coordinatorAuthority: 'coordinator-a', transferAttemptId: 'transfer-a', transferRoute: 'direct',
    destinationSite: 'destination', destinationSiteGeneration: 2, transferMaxBytes: 1024n,
    transferExpiresAtMilliseconds: 1000n, sourceGrantCid: cid('1'),
    destinationGrantCid: cid('2'), routeCapabilityCid: cid('3'), transferOrigin: 'https://site.test'};
  const intent = control.prepareOutputIntent(request, outputIntentInput);
  const polled = control.admitPollOutput(control.pollOutputJson(request, intent));
  const outputProjection = control.outputIntentProjection(control.pollOutputIntent(polled));
  const outputRequestMatches = control.identity(control.pollOutputRequest(polled)) === control.identity(request);
  const journal = control.createJournal(site);
  const admission = control.prepareAdmission(journal, request);
  const initial = control.admissionDurableJson(admission);
  const refusedAdmission = refusal(() => control.commitAdmission(admission, false));
  const record = control.commitAdmission(admission, true);
  const initialMatch = control.recordDurableJson(record) === initial;
  const durable = control.admitDurableRecordJson(initial);
  const custody = control.createRuntimeCustody();
  const actions = [control.runtimeSuccessAction(record, custody)];
  control.runtimeCustodyAcquireBundle(custody);
  actions.push(control.runtimeSuccessAction(record, custody));
  const capability = control.registerExecutionCapability({site,
    runtimeBundleCid: cid('a'), connectorRegistration: 'local',
    connectorRevision: 'local/1', strategyRevision: 'strategy/1',
    operationCapabilityCid: cid('4')});
  const transition = control.prepareProvisioning(record, capability);
  const staleTransition = control.prepareProvisioning(record, capability);
  const planned = control.transitionDurableJson(transition);
  const expectedRevision = control.transitionExpectedRevision(transition);
  const refusedCommit = refusal(() => control.commitTransition(transition, false));
  const unchangedAfterRefusal = control.recordDurableJson(record) === initial;
  control.commitTransition(transition, true);
  const plannedMatch = control.recordDurableJson(record) === planned;
  const refusedStaleCommit = refusal(() => control.commitTransition(staleTransition, true));
  const refusedConsumedCommit = refusal(() => control.commitTransition(transition, true));
  const unchangedAfterStaleCommit = control.recordDurableJson(record) === planned;
  actions.push(control.runtimeSuccessAction(record, custody));
  control.runtimeCustodyAcquireOperation(custody);
  actions.push(control.runtimeSuccessAction(record, custody));
  control.commitTransition(control.prepareExecution(record), true);
  actions.push(control.runtimeSuccessAction(record, custody));
  control.runtimeCustodyAcquireOutput(custody);
  actions.push(control.runtimeSuccessAction(record, custody));
  control.runtimeCustodyAcquireHolding(custody);
  actions.push(control.runtimeSuccessAction(record, custody));
  control.runtimeCustodySettleOperation(custody);
  actions.push(control.runtimeSuccessAction(record, custody));
  control.commitTransition(control.prepareSettled(record), true);
  actions.push(control.runtimeSuccessAction(record, custody));
  control.commitTransition(control.prepareRetained(record, 'material-generation', cid('c')), true);
  actions.push(control.runtimeSuccessAction(record, custody));
  const issuer = control.registerEvidenceIssuer({site, runtimeBundleCid: cid('a'),
    connectorRegistration: 'local', connectorRevision: 'local/1',
    strategyRevision: 'strategy/1', evidenceKind: 'actql.remote.physical-output/0.1',
    issuerCapabilityCid: cid('b')});
  const evidence = control.issueExecutionEvidence(issuer, record, cid('d'));
  control.commitTransition(control.prepareEvidence(record, evidence), true);
  actions.push(control.runtimeSuccessAction(record, custody));
  const finishedWire = control.recordDurableJson(record);
  const saved = control.admitDurableRecordJson(finishedWire);
  const restored = control.restoreDurableRecord(control.createJournal(site), saved);
  const collision = refusal(() => control.restoreDurableRecord(journal, durable));
  control.runtimeCustodyReleaseOutput(custody);
  const releasedCustody = refusal(() => control.runtimeSuccessAction(record, custody));
  return {initialMatch, plannedMatch, expectedRevision, refusedCommit, refusedAdmission,
    refusedStaleCommit, refusedConsumedCommit, unchangedAfterStaleCommit,
    outputRequestMatches, outputProjection, outputIntentInput,
    managedExecutionProfileCid: core.managedExecutionProfileCid(),
    unchangedAfterRefusal, actions, collision, releasedCustody,
    initialRevision: control.durableRecordRevision(durable),
    initialIdentityMatches: control.durableRecordIdentity(durable) === control.identity(request),
    initialKey: control.durableRecordKey(durable),
    originalWireMatches: control.durableRecordJson(durable) === initial,
    restoredWireMatches: control.recordDurableJson(restored) === finishedWire,
    restoredRevision: control.revision(restored),
    malformed: refusal(() => control.admitDurableRecordJson(initial + ' ')),
    unknownField: refusal(() => control.admitDurableRecordJson(`${initial.slice(0, -1)},"extra":true}`))};
}
