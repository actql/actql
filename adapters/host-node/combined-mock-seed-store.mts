import {createHash} from 'node:crypto';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {ScopedFacts} from './client-values-journal-bootstrap.mjs';

type ReadRows = Parameters<Parameters<ScopedFacts['read']>[0]>[0];
type WriteRows = Parameters<Parameters<ScopedFacts['write']>[0]>[0];
type Journal = Readonly<{
  read<Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result): Result;
  write<Result extends SynchronousRuntimeData>(body: (rows: WriteRows) => Result): Readonly<{result: Result}>;
  recoverConfirmedWrite(primary: unknown, confirm: (rows: ReadRows) => boolean): boolean;
}>;
type Scope = Readonly<{installationCid: string; connection: string; resource: string}>;

// This record holds the Common seed revision for one selected Mock resource.
// The caller borrows the already admitted installation's combined Journal.
export function bindCombinedMockSeedStore(journal: Journal, scope: Scope, bodyBytes: number) {
  const {installationCid, connection, resource} = scope;
  const name = (value: string) => typeof value === 'string' && value.length > 0 &&
    value.isWellFormed() && !value.includes('\0');
  if (typeof installationCid !== 'string' || !/^sha256:[a-f0-9]{64}$/u.test(installationCid) ||
      !name(connection) || !name(resource) || !Number.isSafeInteger(bodyBytes) || bodyBytes <= 0) {
    throw new TypeError('InvalidMockSeedStoreScope');
  }
  // The typed page uses the original record names. Keep the same spelling
  // here so canonically equivalent external names have separate records.
  const digest = createHash('sha256').update(JSON.stringify([installationCid, connection, resource])).digest('hex');
  const key = Object.freeze({namespace: 'client_mock_seed_revisions', key: `sha256:${digest}`});
  const target = Object.freeze({kind: 'key' as const, key});
  const expectedBytes = BigInt(bodyBytes);
  return Object.freeze({
    connection,
    resource,
    observe() {
      const original = journal.read(rows => {
        const header = rows.observe(target);
        if (header === undefined) return null;
        if (header.bodyBytes !== expectedBytes) throw new Error('InvalidMockSeedRevision');
        return {revision: header.revision, body: rows.copyExact(target, header)};
      });
      const matches = (rows: ReadRows) => original === null
        ? rows.observe(target) === undefined : rows.matchExact([{key, ...original}]);
      return Object.freeze({
        body: original === null ? null : Uint8Array.from(original.body),
        current: () => journal.read(matches),
        replace(body: Uint8Array) {
          if (!(body instanceof Uint8Array) || body.byteLength !== bodyBytes) {
            throw new TypeError('InvalidMockSeedRevision');
          }
          const next = Uint8Array.from(body);
          try {
            return journal.write(rows => {
              if (!matches(rows)) return false;
              if (original === null) {
                rows.insert(key, next);
              } else {
                rows.compareExchange(key, original.revision, next);
              }
              return true;
            }).result;
          } catch (primary) {
            const revision = original === null ? 0n : original.revision + 1n;
            if (!journal.recoverConfirmedWrite(primary, rows =>
              rows.matchExact([{key, revision, body: next}]))) throw primary;
            return true;
          }
        },
      });
    },
  });
}
