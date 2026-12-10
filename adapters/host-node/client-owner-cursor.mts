// A stateless Host binding for existing Owner history prefixes. The token is
// neither authority nor a new history store. Callers reauthorize before read.
import {KeyObject, createPrivateKey, createPublicKey, sign, verify} from 'node:crypto';
import {validRunRef, snapshotClientRequest, ownerHostKey, validOwnerPosition,
  validOwnerCursorClock, ownerCursorExpiry, ownerCursorTime} from '../../packages/client-wire/index.mjs';
import type {OwnerObservationControl} from './client-owner-observations.mjs';

interface Position {generation: string; revision: number; entryCid: string}
interface CursorConfiguration {
  control: Pick<OwnerObservationControl, 'ownerKey' | 'positionValid' | 'cursorExpiry'>;
  privateKey: KeyObject | Parameters<typeof createPrivateKey>[0];
  publicKey: KeyObject | Parameters<typeof createPublicKey>[0];
  now?: () => unknown; maxAgeMs?: number;
}


const domain = 'actql-owner-observation-cursor/0.1';
const mismatch = () => Object.freeze({kind:'cursor_mismatch'});

export function createClientOwnerCursorCodec({control, privateKey, publicKey, now=Date.now, maxAgeMs=300000}: CursorConfiguration) {
  if(typeof now !== 'function' || !Number.isSafeInteger(maxAgeMs) || maxAgeMs < 1) {
    throw new TypeError('InvalidClientOwnerCursorLifetime');
  }
  const clock=()=>{
    const value=now();
    if(!validOwnerCursorClock(value))throw new TypeError('InvalidClientOwnerCursorClock');
    return value;
  };
  const secret = privateKey instanceof KeyObject ? privateKey : createPrivateKey(privateKey);
  const selected = publicKey instanceof KeyObject ? publicKey : createPublicKey(publicKey);
  if (secret.type !== 'private' || selected.type !== 'public' ||
      secret.asymmetricKeyType !== 'ed25519' || selected.asymmetricKeyType !== 'ed25519' ||
      !createPublicKey(secret).export({type:'spki', format:'der'})
        .equals(selected.export({type:'spki', format:'der'}))) {
    throw new TypeError('InvalidClientOwnerCursorKeys');
  }
  const ownerKey = (value: unknown) => ownerHostKey(value, owner => control.ownerKey(JSON.stringify(owner)));
  const validPosition = (value: unknown) => validOwnerPosition(value, position => control.positionValid(JSON.stringify(position)));
  return Object.freeze({
    issue({ref, owner, position}: {ref: unknown; owner: unknown; position: unknown}) {
      if (!validRunRef(ref) || !ref.namespaceId.isWellFormed() ||
          ownerKey(owner) === '' || !validPosition(position)) throw new TypeError('InvalidClientOwnerCursorScope');
      const expiresAt=ownerCursorExpiry(clock(), maxAgeMs);
      if(expiresAt < 0)throw new TypeError('InvalidClientOwnerCursorLifetime');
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
        const wire = new TextDecoder('utf-8', {fatal:true}).decode(bytes);
        const claim: {ref?: unknown; position?: unknown} | null = JSON.parse(wire);
        if (!validRunRef(claim?.ref)) return mismatch();
        const expiresAt = control.cursorExpiry(wire, domain, ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, key);
        const kind = ownerCursorTime(expiresAt, clock);
        if (kind !== 'matched') return Object.freeze({kind});
        return Object.freeze({kind:'matched', position:Object.freeze({...claim.position as Position})});
      } catch {return mismatch();}
    },
  });
}
