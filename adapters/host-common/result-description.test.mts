import assert from 'node:assert/strict';
import test from 'node:test';
import {describeAuthorizedResult, installResultAccessAuthority,
  installResultAccessService} from './result-access.mjs';

type Authority = Parameters<typeof installResultAccessAuthority>[0];
type Service = Parameters<typeof installResultAccessService>[0];
type Request = Parameters<typeof describeAuthorizedResult>[1];
type MockStore = {
  confirmCommittedIndex(ref: Request['indexKey']): Promise<unknown>;
  readPublicationContract(): Promise<unknown>;
  beginDeliveryAttempt(): never;
  appendDeliveryCompletion(): never;
  observeTrustedClock(identity: string, at: string): Promise<void>;
  readCommittedResultRetentionExtension(): Promise<void>;
  readCommittedResultDescriptionEvidence(key: Request['indexKey'], definition: string, original: unknown): Promise<unknown>;
  consumeManifestReadGrant(): Promise<void>;
};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const key = {namespaceId: 'description', authorityScopeCid: cid('a'),
  runDefinitionCid: cid('b')};
const request = () => ({indexKey: {...key}, principalId: 'principal',
  purpose: 'inspect' as const, resultName: 'answer', format: 'jsonl' as const, attemptId: 'metadata',
  maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64});
const projected = {programDefinitionCid: cid('c'), resultDefinitionCid: cid('d'),
  resultArtifactCid: cid('e'), resultSchemaCid: cid('f'), resultName: 'answer',
  columns: [{name: 'a', contract: {type: 'number', nullable: false}}],
  serialization: {format: 'jsonl', version: 'actql-jsonl/0.1', contractCid: cid('1')}};

// These test doubles verify adapter sequencing, not publication semantics.
// Packed acceptance separately exercises the real MoonBit and Store owners.
function fixture(authorize: Authority['authorizeResultDescription']) {
  const calls: unknown[][] = [];
  const index = {public_index_entry_cid: cid('2'), result_manifest_cid: cid('3')};
  const write = () => assert.fail('Description must not write delivery state');
  const store: MockStore = {
    async confirmCommittedIndex(ref) {
      calls.push(['index', ref]); return index;
    },
    async readPublicationContract() { calls.push(['contract']); return {}; },
    beginDeliveryAttempt: write, appendDeliveryCompletion: write,
    async observeTrustedClock() { calls.push(['clock']); },
    async readCommittedResultRetentionExtension() {},
    async readCommittedResultDescriptionEvidence(_key, _definition, original) {
      calls.push(['metadata', original]); return {bindings: [], definition: {}, schemaWire: '{}'};
    },
    async consumeManifestReadGrant() { calls.push(['consume']); },
  };
  const methods = ['issueResultReadGrant', 'resultReadAvailability',
    'resultReadExtendedAvailability', 'resultReadGrantValidAt',
    'beginResultAccessProgress', 'resultAccessProgressAction',
    'recordResultAccessRequestAuthorization', 'recordResultAccessResolution',
    'recordResultAccessInitialAvailability', 'recordResultAccessReadAdmission',
    'recordResultAccessGrant'];
  const control = {...Object.fromEntries(methods.map(name => [name, () => {}])),
    trustedClockNotBefore() {assert.fail('Describe must use its common clock directly');},
    resultReadDefinitionCid: () => cid('d'),
    resultReadRetentionPolicyCid: () => cid('4'),
    resultRetentionClockContractCid: () => cid('5'),
    resultMetadataRetentionState: () => 'retained',
    issueManifestReadGrant: () => ({wire: 'manifest grant'}),
    manifestReadGrantAllowsBytes: () => true,
    manifestReadGrantValidAt: () => true,
    describeCommittedResult: () => projected,
  };
  const admission = {authorizationContextCid: cid('6'), dataCeilingCid: cid('7'),
    egressAdmissionCid: cid('8'), expiresAt: '2026-10-01T00:00:00.000Z',
    maxBytes: 1048576, maxUses: 1};
  const authority = installResultAccessAuthority({
    authorizeResultReadRequest() {}, admitResultRead() {}, authorizeResultRead() {},
    authorizeResultDescription: authorize,
    admitResultDescription: async () => admission,
  } as unknown as Authority);
  return {calls, service: installResultAccessService({store, control, authority,
    now: () => '2026-09-30T00:00:00.000Z', createDigest() {},
    limits: {maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64},
    frameLimits: {maxRowBytes: 1024, maxDepth: 64, maxFrameBytes: 4096}} as unknown as Service)};
}

test('current authorization is rechecked after admission and before response', async () => {
  for (const deniedStage of ['read', 'response']) {
    const stages: string[] = [];
    const {service} = fixture(async value => {
      stages.push(value.stage); return value.stage !== deniedStage;
    });
    await assert.rejects(describeAuthorizedResult(service, request()),
      {code: 'ResultAccessDenied'});
    assert.equal(stages.at(-1), deniedStage);
  }
});
