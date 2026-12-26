// Real SQLite rows and physical publication objects. No installed Journal,
// receipt issuer or authorization decision is supplied by these fixtures.
import {createHash} from 'node:crypto';
import {lstatSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {boundedJournalWalFrames, createJournalPrimaryConnection} from '../../host-node/client-request-journal-sql.mjs';
import {bindCombinedKeyedRawPublication} from '../combined-keyed-raw-publication.mjs';
import {localSqliteCombinedFormat} from '../local-sqlite-format.generated.mjs';
import type {bindLocalSqliteRecordRows} from '../local-sqlite-record-rows.mjs';

type Rows = ReturnType<typeof bindLocalSqliteRecordRows>;
export const profile = {maxReservations: 10n};

export function seedUsage(rows: Rows): undefined {
  rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
}

export const combinedTestDatabaseBytes = 1024 * 1024;

export function combinedPrimaryOptions(path: string, file: {device: bigint; inode: bigint}) {
  return {file, maxDatabaseBytes: combinedTestDatabaseBytes,
    limits: {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000},
    executionLimits: {maxParameters: 7, maxParameterBytes: 1024,
      maxResultRows: localSqliteCombinedFormat.catalog.length + 1},
    walFrames: boundedJournalWalFrames(100000, lstatSync(path).size, combinedTestDatabaseBytes)!};
}

export function openPhysicalIndex(path: string, kind: 'fresh' | 'existing', maxEntries: number, maxWireBytes: number) {
  const owner = createJournalPrimaryConnection(path, () => undefined);
  try {
    const readIdentity = () => {
      const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
      return {device, inode};
    };
    const file = kind === 'fresh' ? owner.selectFreshFile() : readIdentity();
    const options = combinedPrimaryOptions(path, file);
    const store = kind === 'fresh'
      ? owner.openStore({...options, selection: {role: 'combined', kind, profile, seed: seedUsage}})
      : owner.openStore({...options, selection: {role: 'combined', kind, profile}, inspection: {
        maxSourceBytes: combinedTestDatabaseBytes,
        validateSource() {
          const current = readIdentity();
          return current.device === file.device && current.inode === file.inode;
        },
      }});
    return {...store.bindPhysicalObjects!(maxEntries, maxWireBytes), close: () => owner.close()};
  } catch (cause) {
    owner.close();
    throw cause;
  }
}

type Limits = Readonly<{directory: string; capacityBytes: number; maxObjects: number;
  maxObjectBytes: number; namespace?: string; privateEvidenceKey?: Uint8Array}>;

// Select only the holding requested by this physical test. Object-only cases
// do not grant access to any holding. Host admission is tested in MoonBit.
export async function openPhysicalPublication({directory, namespace, ...limits}: Limits,
    kind: 'fresh' | 'existing' = 'fresh') {
  if (kind === 'fresh') mkdirSync(directory, {recursive: true, mode: 0o700});
  const index = openPhysicalIndex(join(directory, 'client.sqlite3'), kind, limits.maxObjects, limits.maxObjectBytes);
  const raw = bindCombinedKeyedRawPublication({...limits, directory: join(directory, 'publication'),
    storeAuthorityCid: 'sha256:' + createHash('sha256').update(directory).digest('hex')},
    index, () => undefined, name => name === namespace);
  async function close() {
    const closed = await raw.close();
    index.close();
    return closed;
  }
  try {
    return {raw, content: await raw.capturedContent(), close};
  } catch (cause) {
    await close();
    throw cause;
  }
}
