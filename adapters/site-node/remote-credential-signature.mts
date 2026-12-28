import {sign} from 'node:crypto';
import type {remoteCredentialControl} from '../host-common/remote-credential-control.mjs';

type Control = ReturnType<typeof remoteCredentialControl>;
type Projector = Pick<Control, 'signatureEnvelopeProjection'>;
type Signer = Projector & Pick<Control, 'signaturePreimage' | 'prepareSignatureEnvelope'>;
type Envelope = Parameters<Control['admitSignatureEnvelope']>[0];
type SigningOptions = Readonly<{keyId: string; privateKey: Parameters<typeof sign>[2]}>;

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;

function envelopeObject(value: unknown, control: Projector): Envelope {
  const [version, keyId, grantCid, body, signature] =
    control.signatureEnvelopeProjection(value);
  return Object.freeze({version, keyId, grantCid, body, signature});
}

export function signRemoteCredentialGrant(grant: unknown, control: Signer, {
  keyId,
  privateKey,
}: SigningOptions) {
  if (!text(keyId) || privateKey === undefined ||
      typeof control?.signaturePreimage !== 'function' ||
      typeof control?.prepareSignatureEnvelope !== 'function' ||
      typeof control?.signatureEnvelopeProjection !== 'function') {
    fail('InvalidRemoteCredentialSigner');
  }
  let signature;
  try {
    signature = sign(null, control.signaturePreimage(grant), privateKey)
      .toString('base64url');
  } catch (error) {
    fail('RemoteCredentialSigningFailed', error);
  }
  return envelopeObject(
    control.prepareSignatureEnvelope(grant, keyId, signature),
    control,
  );
}
