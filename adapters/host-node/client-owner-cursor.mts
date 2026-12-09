// A stateless Host binding for existing Owner history prefixes. The token is
// neither authority nor a new history store. Callers reauthorize before read.
import {KeyObject, createPrivateKey, createPublicKey, sign, verify} from 'node:crypto';
import {validRunRef, snapshotClientRequest} from '../../packages/client-wire/index.mjs';
import type {WireRunRef} from '@actql/client-wire';
import type {OwnerObservationControl} from './client-owner-observations.mjs';

interface Position {generation: string; revision: number; entryCid: string}
interface CursorConfiguration {
  control: Pick<OwnerObservationControl, 'ownerKey' | 'positionValid'>;
  privateKey: KeyObject | Parameters<typeof createPrivateKey>[0];
  publicKey: KeyObject | Parameters<typeof createPublicKey>[0];
  now?: () => unknown; maxAgeMs?: number;
}


const domain = 'actql-owner-observation-cursor/0.1';
const exact = (value: unknown, keys: readonly string[]): value is Record<string, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join(',') === [...keys].sort().join(',');
const sameRef = (a: WireRunRef,b: WireRunRef) => a.namespaceId === b.namespaceId &&
  a.authorityScopeCid === b.authorityScopeCid && a.runDefinitionCid === b.runDefinitionCid;
const mismatch = () => Object.freeze({kind:'cursor_mismatch'});

export function createClientOwnerCursorCodec({control, privateKey, publicKey, now=Date.now, maxAgeMs=300000}: CursorConfiguration) {
  if(typeof now !== 'function' || !Number.isSafeInteger(maxAgeMs) || maxAgeMs < 1) {
    throw new TypeError('InvalidClientOwnerCursorLifetime');
  }
  const clock=()=>{
    const value=now();
    if(!Number.isSafeInteger(value) || (value as number) < 0)throw new TypeError('InvalidClientOwnerCursorClock');
    return value as number;
  };
  const secret = privateKey instanceof KeyObject ? privateKey : createPrivateKey(privateKey);
  const selected = publicKey instanceof KeyObject ? publicKey : createPublicKey(publicKey);
  if (secret.type !== 'private' || selected.type !== 'public' ||
      secret.asymmetricKeyType !== 'ed25519' || selected.asymmetricKeyType !== 'ed25519' ||
      !createPublicKey(secret).export({type:'spki', format:'der'})
        .equals(selected.export({type:'spki', format:'der'}))) {
    throw new TypeError('InvalidClientOwnerCursorKeys');
  }
  const ownerKey = (value: unknown) => exact(value, ['kind','scopeCid','streamCid']) &&
    typeof value.kind === 'string' && typeof value.scopeCid === 'string' && typeof value.streamCid === 'string'
    ? control.ownerKey(JSON.stringify(value)) : '';
  const validPosition = (value: unknown): value is Position => exact(value, ['generation','revision','entryCid']) &&
    typeof value.generation === 'string' && typeof value.revision === 'number' && typeof value.entryCid === 'string' &&
    control.positionValid(JSON.stringify(value));
  return Object.freeze({
    issue({ref, owner, position}: {ref: unknown; owner: unknown; position: unknown}) {
      if (!validRunRef(ref) || !ref.namespaceId.isWellFormed() ||
          ownerKey(owner) === '' || !validPosition(position)) throw new TypeError('InvalidClientOwnerCursorScope');
      const expiresAt=clock()+maxAgeMs;
      if(!Number.isSafeInteger(expiresAt))throw new TypeError('InvalidClientOwnerCursorLifetime');
      const claim = {version:domain, expiresAt, ref:snapshotClientRequest(ref),
        owner:snapshotClientRequest(owner), position:snapshotClientRequest(position)};
      // These fixed fields contain admitted identities and a bounded counter.
      // JSON preserves the exact namespace bytes; configuration NFC does not
      // participate in the signature preimage or matching.
      const bytes = Buffer.from(JSON.stringify(claim), 'utf8');
      const signature = sign(null, bytes, secret);
      return `${bytes.toString('base64url')}.${signature.toString('base64url')}`;
    },
    read(cursor: unknown, {ref, owner}: {ref: unknown; owner: unknown}) {
      if (!validRunRef(ref)) throw new TypeError('InvalidClientOwnerCursorScope');
      const key = ownerKey(owner);
      if (key === '') throw new TypeError('InvalidClientOwnerCursorScope');
      if (typeof cursor !== 'string' || cursor.length > 8192 ||
          !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/u.test(cursor)) return mismatch();
      try {
        const [body, signature] = cursor.split('.');
        const bytes = Buffer.from(body, 'base64url'), seal = Buffer.from(signature, 'base64url');
        if (bytes.toString('base64url') !== body || seal.toString('base64url') !== signature ||
            seal.length !== 64 || !verify(null, bytes, selected, seal)) return mismatch();
        const claim: unknown = JSON.parse(new TextDecoder('utf-8', {fatal:true}).decode(bytes));
        if (!exact(claim, ['version','expiresAt','ref','owner','position']) || claim.version !== domain ||
            !Number.isSafeInteger(claim.expiresAt) || (claim.expiresAt as number) < 0 ||
            !validRunRef(claim.ref) || !validPosition(claim.position) ||
            !sameRef(claim.ref, ref) || ownerKey(claim.owner) !== key) return mismatch();
        if(clock() >= (claim.expiresAt as number))return Object.freeze({kind:'cursor_expired'});
        return Object.freeze({kind:'matched', position:Object.freeze({...claim.position})});
      } catch {return mismatch();}
    },
  });
}
