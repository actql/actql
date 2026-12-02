import {createHash} from 'node:crypto';
import type {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import type {PublicationContract} from '../store-local/publication-contract-store.mjs';

type Store = ReturnType<typeof bindLocalSqliteStore>;
type ReadRows = Parameters<Parameters<Store['read']>[0]>[0];
type WriteRows = Parameters<Parameters<Store['write']>[0]>[0];
type Funding = (bytes: bigint) => void;
const cid = /^sha256:[0-9a-f]{64}$/u;
const attemptDigest = /^[0-9a-f]{64}$/u;

const refuse = (code: string): never => { throw Object.assign(new Error(code), {code}); };

// The approved Common grant supplies maximumUses. The physical record keeps
// the same immutable body and attempt hash used by the previous file owner.
export function selectManifestReadConsumption(grant: PublicationContract, attemptId: string,
  maximumUses: number, fund: Funding) {
  if (grant.name !== 'manifest_read_grant' || !cid.test(grant.identity) ||
      !Number.isSafeInteger(maximumUses) || maximumUses < 1) {
    refuse('InvalidManifestReadGrant');
  }
  if (typeof attemptId !== 'string' || attemptId.length === 0 || attemptId.length > 256) {
    refuse('InvalidManifestReadAttempt');
  }
  const namespace = 'manifest_read_grant_use';
  const prefix = grant.identity + '/';
  const key = {namespace, key: prefix + createHash('sha256').update(attemptId, 'utf8').digest('hex')};
  const grantKey = {namespace: 'publication_contract', key: grant.identity};
  const wire = JSON.stringify({manifestReadGrantCid: grant.identity, attemptId});
  fund(BigInt(Buffer.byteLength(wire) + Buffer.byteLength(grant.wire)));
  const body = Buffer.from(wire, 'utf8');
  const grantBody = Buffer.from(grant.wire, 'utf8');
  const use = {key, revision: 0n, body};
  const contract = {key: grantKey, revision: 0n, body: grantBody};
  return Object.freeze({
    write(rows: WriteRows): undefined {
      const prior = rows.observe({kind: 'key', key});
      if (prior !== undefined) {
        if (!rows.matchExact([contract, use])) refuse('ManifestReadAttemptConflict');
        return undefined;
      }
      const retainedGrant = rows.observe({kind: 'key', key: grantKey});
      if (retainedGrant !== undefined && !rows.matchExact([contract])) {
        refuse('ManifestReadAttemptConflict');
      }
      let after = prefix;
      for (let used = 0; ; used++) {
        const next = rows.observe({kind: 'after', key: {namespace, key: after}});
        if (next === undefined || !next.key.startsWith(prefix)) break;
        if (next.revision !== 0n || !attemptDigest.test(next.key.slice(prefix.length))) {
          refuse('InvalidManifestReadStore');
        }
        if (used === maximumUses - 1) refuse('ManifestReadGrantUseLimit');
        after = next.key;
      }
      if (retainedGrant === undefined) rows.insert(grantKey, grantBody);
      rows.insert(key, body);
      return undefined;
    },
    observed(rows: ReadRows): boolean {
      return rows.matchExact([contract, use]);
    },
  });
}
