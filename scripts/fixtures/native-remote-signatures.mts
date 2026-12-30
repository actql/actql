import {sign, type KeyObject} from 'node:crypto';
import {checked} from '../../adapters/host-common/runtime-result.mjs';

type EnvelopeProjection = readonly [
  version: string, keyId: string, subjectCid: string, body: string, signature: string,
  authority: string,
];

export type RuntimeBundleFixtureBindings = {
  strategyRemoteBundleManifestPrepare(
    authority: string, name: string, revision: string, target: string,
    componentCid: string, componentBytes: bigint, registration: string,
    connectorRevision: string, strategyRevision: string,
  ): unknown;
  strategyRemoteBundleComponentPrepare(role: string, cid: string, bytes: bigint): unknown;
  strategyRemoteBundleManifestPrepareComponents(
    authority: string, name: string, revision: string, target: string,
    components: readonly unknown[], registration: string,
    connectorRevision: string, strategyRevision: string,
  ): unknown;
  strategyRemoteBundleSignaturePreimage(manifest: unknown): unknown;
  strategyRemoteBundleSignatureEnvelopePrepare(
    manifest: unknown, keyId: string, signature: string,
  ): unknown;
  strategyRemoteBundleSignatureEnvelopeProjection(envelope: unknown): EnvelopeProjection;
};

export type CredentialFixtureBindings = {
  strategyRemoteCredentialGrantPrepare(
    authority: string, principal: string, namespace: string, environment: string,
    siteKey: string, siteGeneration: number, runtimeBundleCid: string,
    registration: string, revision: string, origin: string, operation: string,
    runInvocationCid: string, taskAttempt: number, dispatchRequestCid: string,
    expiresAt: bigint, maxUses: number,
  ): unknown;
  strategyRemoteCredentialSignaturePreimage(grant: unknown): unknown;
  strategyRemoteCredentialSignatureEnvelopePrepare(
    grant: unknown, keyId: string, signature: string,
  ): unknown;
  strategyRemoteCredentialSignatureEnvelopeProjection(envelope: unknown): EnvelopeProjection;
};

export function signBundleFixture(
  moon: RuntimeBundleFixtureBindings, manifest: unknown, keyId: string, key: KeyObject,
) {
  const preimage = checked(moon.strategyRemoteBundleSignaturePreimage(manifest)) as Uint8Array;
  const signature = sign(null, preimage, key).toString('base64url');
  const envelope = checked(moon.strategyRemoteBundleSignatureEnvelopePrepare(manifest, keyId, signature));
  const [, , runtimeBundleCid, body, admittedSignature] =
    moon.strategyRemoteBundleSignatureEnvelopeProjection(envelope);
  return {runtimeBundleCid, body, signature: admittedSignature};
}

export function signCredentialFixture(
  moon: CredentialFixtureBindings, grant: unknown, keyId: string, key: KeyObject,
) {
  const preimage = checked(moon.strategyRemoteCredentialSignaturePreimage(grant)) as Uint8Array;
  const signature = sign(null, preimage, key).toString('base64url');
  const envelope = checked(moon.strategyRemoteCredentialSignatureEnvelopePrepare(grant, keyId, signature));
  const [, admittedKeyId, grantCid, body, admittedSignature] =
    moon.strategyRemoteCredentialSignatureEnvelopeProjection(envelope);
  return {keyId: admittedKeyId, grantCid, body, signature: admittedSignature};
}
