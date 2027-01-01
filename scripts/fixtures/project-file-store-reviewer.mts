import {generateKeyPairSync} from 'node:crypto';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';

export const projectFileStoreReviewer = {
  id: 'file-store-reviewer', keyId: 'file-store-key', privateKeyFile: 'reviewer.key.pem',
  publicKeyFile: 'reviewer.pub.pem', selectionFile: 'reviewer.json',
};

export function projectFileStorePermissions(principal: string, writeAuthorized: boolean) {
  const permissions = [
    ['read-destination-files', 'read', 'allow'],
    ['review-destination-files', 'effect', 'delegate'],
  ];
  if (writeAuthorized) permissions.push(['write-destination-files', 'files.write', 'allow']);
  return permissions.map(([entry_id, operation, outcome]) => ({
    entry_id, outcome, principal: {any_of: [principal]}, connection: {any_of: ['destination']},
    resource: {any_of: ['files']}, operation: {any_of: [operation]}, exclusions: [],
  }));
}

export async function writeProjectFileStoreReviewer(
  configuration: string, operator: string, principal: string, connection: string,
  checkpointKinds: readonly ('read_access' | 'effect_set')[] = ['effect_set'],
) {
  const reviewer = projectFileStoreReviewer;
  const {privateKey, publicKey} = generateKeyPairSync('ed25519');
  const publicKeyPem = publicKey.export({type: 'spki', format: 'pem'});
  await Promise.all([
    writeFile(join(operator, reviewer.privateKeyFile), privateKey.export({type: 'pkcs8', format: 'pem'}),
      {mode: 0o600, flag: 'wx'}),
    writeFile(join(operator, reviewer.publicKeyFile), publicKeyPem, {mode: 0o600, flag: 'wx'}),
    writeFile(join(operator, 'host.json'), canonicalText({version: 'actql-host/0.1', signers: {
      [reviewer.id]: {principal, key_id: reviewer.keyId, private_key: './' + reviewer.privateKeyFile,
        public_key: './' + reviewer.publicKeyFile, checkpoint_kinds: checkpointKinds},
    }}), {mode: 0o600, flag: 'wx'}),
    writeFile(join(configuration, reviewer.selectionFile), canonicalText({
      version: 'actql-config/0.1', native: {effect_reviewer: {
        enabled: true, principal, connection, key_id: reviewer.keyId,
        reviewer_id: reviewer.id, public_key_pem: publicKeyPem,
      }},
    }), {flag: 'wx'}),
  ]);
}
