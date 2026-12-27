import {generateKeyPairSync} from 'node:crypto';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';

const reviewerId = 'direct-model-reviewer', reviewerKey = 'direct-model-reviewer-key';
const hostKey = 'direct-model-host-key', issuer = 'direct-model-issuer', attester = 'direct-model-attester';
const native = (kind: string, data: object) => ({version: 'actql-config/0.1', native: {[kind]: data}});
const write = (name: string, value: unknown) => writeFile(name, canonicalText(value), {mode: 0o600});

export type AdoptedModelAuthorizationLimits = {checkpoint_ttl_ms?: number; max_review_bytes?: number};

export async function writeAdoptedModelAuthorization(directory: string, principal: string, connection: string,
  additionalReviewReaders: readonly string[] = [], limits: AdoptedModelAuthorizationLimits = {}) {
  const signing = async (key: string, purpose: string, signer: string) => {
    const pem = generateKeyPairSync('ed25519');
    const publicKey = pem.publicKey.export({type: 'spki', format: 'pem'});
    await writeFile(join(directory, key + '.pem'), pem.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600, flag: 'wx'});
    await write(join(directory, key + '.json'), native('signing_key', {checkpoint_kinds: ['model_invocation'],
      connection, enabled: true, key_id: key, principal: signer, private_key_file: key + '.pem',
      public_key_pem: publicKey, purpose, resource: 'key/' + key}));
    return publicKey;
  };
  const reviewPublicKey = await signing(reviewerKey, 'reviewer_proof', principal);
  await signing(hostKey, 'host_attestation', attester);
  const materials = {
    'model-authorization.json': native('model_authorization', {answering_authorities: [reviewerId],
      host_key_file: hostKey + '.json', issuer_file: 'model-issuer.json', review_readers: [principal, ...additionalReviewReaders],
      reviewers: [{reviewer_file: 'model-reviewer.json', signing_key_file: reviewerKey + '.json'}],
      ...(limits.checkpoint_ttl_ms === undefined ? {} : {checkpoint_ttl_ms: limits.checkpoint_ttl_ms}),
      ...(limits.max_review_bytes === undefined ? {} : {max_review_bytes: limits.max_review_bytes})}),
    'model-reviewer.json': native('model_reviewer', {connection, enabled: true, key_id: reviewerKey,
      principal, public_key_pem: reviewPublicKey, reviewer_id: reviewerId}),
    'model-issuer.json': native('credential_issuer', {connection, enabled: true,
      expires_at: '2099-01-01T00:00:00.000Z', issuer_authority: issuer, max_uses: 2, principal}),
  };
  for (const [name, body] of Object.entries(materials)) await write(join(directory, name), body);
  return {issuer, hostKey, attester,
    file: 'model-authorization.json', files: [...Object.keys(materials), hostKey + '.json', reviewerKey + '.json']};
}
