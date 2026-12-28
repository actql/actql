import {sign} from 'node:crypto';
import type {remoteBundleControl} from '../host-common/remote-bundle-control.mjs';

type BundleControl = ReturnType<typeof remoteBundleControl>;
type Projector = Pick<BundleControl, 'signatureEnvelopeProjection'>;
type Signer = Projector & Pick<BundleControl, 'identity' | 'signaturePreimage' | 'prepareSignatureEnvelope'>;
type SigningOptions = Readonly<{keyId: string; privateKey: Parameters<typeof sign>[2]}>;

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;

function envelopeObject(value: unknown, control: Projector) {
  const [version, keyId, runtimeBundleCid, body, signature] =
    control.signatureEnvelopeProjection(value);
  return Object.freeze({version, keyId, runtimeBundleCid, body, signature});
}

export function signRemoteRuntimeBundle(manifest: unknown, control: Signer, {
  keyId,
  privateKey,
}: SigningOptions) {
  if (!text(keyId) || privateKey === undefined ||
      typeof control?.identity !== 'function' ||
      typeof control?.signaturePreimage !== 'function' ||
      typeof control?.prepareSignatureEnvelope !== 'function') {
    fail('InvalidRemoteBundleSigner');
  }
  let signature;
  try {
    signature = sign(null, control.signaturePreimage(manifest), privateKey)
      .toString('base64url');
  } catch (error) {
    fail('RemoteBundleSigningFailed', error);
  }
  return envelopeObject(
    control.prepareSignatureEnvelope(manifest, keyId, signature),
    control,
  );
}
