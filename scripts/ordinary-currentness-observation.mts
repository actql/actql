import assert from 'node:assert/strict';

export type PhysicalDatabase = Readonly<{device: string; inode: string}>;
type OpenConnection = Readonly<{connection: string}>;
type Snapshot = OpenConnection & Readonly<{snapshot: string}>;
type ObservedMark = Readonly<{database: PhysicalDatabase; dataVersion: number; ownCommit: string}>;
export type CurrentnessEvent = Readonly<{sequence: number; operation: string}> & (
  | (OpenConnection & {kind: 'open'; database: PhysicalDatabase; ownCommit: string})
  | (OpenConnection & {kind: 'close'})
  | (Snapshot & {kind: 'begin-read' | 'end-read'})
  | (Snapshot & {kind: 'marker'; mark: ObservedMark | null})
  | (Snapshot & {kind: 'row'; namespace: string; key: string; acquisition: string})
  | (Snapshot & {kind: 'point-miss'; namespace: string; key: string})
  | {kind: 'unattributed-row'}
  | {kind: 'operation-ended'}
  | (OpenConnection & {kind: 'committed' | 'reconciled'; ownCommit: string})
  | (OpenConnection & {kind: 'invalidated'; reason: 'unknown-commit' | 'file-replaced' | 'marker-unavailable'})
);

function uint64(value: string): bigint {
  assert(typeof value === 'string' && /^(0|[1-9][0-9]{0,19})$/u.test(value));
  const integer = BigInt(value);
  assert(integer <= 0xffff_ffff_ffff_ffffn, 'Physical identity or commit exceeds uint64');
  return integer;
}

function databaseIdentity(value: PhysicalDatabase): string {
  return `${uint64(value.device)}:${uint64(value.inode)}`;
}

type Connection = {
  database: string;
  ownCommit: bigint;
  invalidated: 'unknown-commit' | 'file-replaced' | undefined;
  dataVersion: number | undefined;
  read?: {snapshot: string; operation: string; marked: boolean; accessed: boolean};
  snapshots: Set<string>;
  seen: Map<string, Set<string>>;
};

type Counts = {
  markerSql: number;
  returnedRows: number;
  pointReadMisses: number;
  rowsWithoutProof: number;
  readSnapshotsWithoutProof: number;
  provenRepeats: number;
  withinOperation: number;
  fromEarlierOperation: number;
};

// One tape covers one original process. The enclosing acceptance checks the
// package/source and raw tape before it can use these structural counts.
export function summarizeCurrentness(
  operations: readonly string[], completeCapture: boolean, tape: readonly CurrentnessEvent[],
) {
  const counts = new Map<string, Counts>(operations.map(name => [name, {markerSql: 0,
    returnedRows: 0, pointReadMisses: 0, rowsWithoutProof: 0, readSnapshotsWithoutProof: 0, provenRepeats: 0, withinOperation: 0, fromEarlierOperation: 0}]));
  assert(typeof completeCapture === 'boolean', 'Invalid capture completeness evidence');
  assert(counts.size === operations.length && counts.size > 0
    && operations.every(name => typeof name === 'string' && name.length > 0),
    'Invalid public operation selection');
  const active = new Map<string, Connection>();
  const opened = new Set<string>();
  const acquisitions = new Map<string, string>();
  const ended = new Set<string>();
  const operationOrder = new Map(operations.map((operation, index) => [operation, index] as const));
  let lastOperation = -1;
  for (const [index, event] of tape.entries()) {
    assert.equal(event.sequence, index + 1, 'Missing or duplicated currentness event');
    const output = counts.get(event.operation);
    const order = operationOrder.get(event.operation);
    assert(output && order !== undefined, 'Unexpected public operation');
    assert(order >= lastOperation, 'Currentness events are out of public operation order');
    lastOperation = order;
    assert(!ended.has(event.operation), 'Event after its public operation ended');
    if (event.kind === 'operation-ended') {
      ended.add(event.operation);
      continue;
    }
    if (event.kind === 'unattributed-row') {
      output.returnedRows++;
      output.rowsWithoutProof++;
      continue;
    }
    const identity = event.connection;
    assert(typeof identity === 'string' && identity.length > 0, 'Missing physical connection identity');
    if (event.kind === 'open') {
      assert(!opened.has(identity), 'Physical connection token reused');
      opened.add(identity);
      active.set(identity, {database: databaseIdentity(event.database), ownCommit: uint64(event.ownCommit),
        invalidated: undefined, dataVersion: undefined, snapshots: new Set(), seen: new Map()});
      continue;
    }
    const connection = active.get(identity);
    assert(connection, 'Original physical connection is closed or unknown');
    switch (event.kind) {
      case 'close':
        assert(connection.read === undefined, 'Read snapshot not retired');
        active.delete(identity);
        break;
      case 'begin-read':
        assert(typeof event.snapshot === 'string' && event.snapshot.length > 0 && connection.read === undefined && !connection.snapshots.has(event.snapshot),
          'Overlapping or reused read snapshot');
        connection.snapshots.add(event.snapshot);
        connection.read = {snapshot: event.snapshot, operation: event.operation, marked: false, accessed: false};
        break;
      case 'end-read': {
        const read = connection.read;
        assert(read?.snapshot === event.snapshot && read.operation === event.operation, 'Read snapshot changed');
        if (!read.marked) output.readSnapshotsWithoutProof++;
        delete connection.read;
        break;
      }
      case 'marker': {
        output.markerSql++;
        const read = connection.read;
        assert(read?.snapshot === event.snapshot && read.operation === event.operation,
          'Marker is outside its physical snapshot');
        const mark = event.mark;
        if (mark === null || connection.invalidated !== undefined) {
          connection.seen.clear();
          connection.dataVersion = undefined;
          read.marked = false;
          read.accessed = true;
          break;
        }
        assert.equal(databaseIdentity(mark.database), connection.database, 'Opened physical database changed');
        assert.equal(uint64(mark.ownCommit), connection.ownCommit, 'Marker does not bind the confirmed commit');
        assert(Number.isInteger(mark.dataVersion) && mark.dataVersion >= 0 && mark.dataVersion <= 0xffff_ffff
          && !Object.is(mark.dataVersion, -0),
          'Invalid SQLite data_version bits');
        if (!read.marked && read.accessed) break;
        if (connection.dataVersion !== mark.dataVersion) {
          assert(!read.marked, 'Marker changed within the same read snapshot');
          connection.seen.clear();
          connection.dataVersion = mark.dataVersion;
        }
        read.marked = true;
        break;
      }
      case 'point-miss':
      case 'row': {
        const read = connection.read;
        assert(read?.snapshot === event.snapshot && read.operation === event.operation,
          'Row is outside its physical snapshot');
        assert(typeof event.namespace === 'string' && event.namespace.length > 0
          && typeof event.key === 'string' && event.key.length > 0, 'Physical row has no namespace or key');
        read.accessed = true;
        if (event.kind === 'point-miss') {
          output.pointReadMisses++;
          break;
        }
        assert(typeof event.acquisition === 'string' && event.acquisition.length > 0, 'Physical row acquisition is missing');
        const physical = JSON.stringify([identity, event.snapshot, event.namespace, event.key, event.operation]);
        const earlier = acquisitions.get(event.acquisition);
        if (earlier !== undefined) {
          assert.equal(earlier, physical, 'Physical row acquisition changed scope');
          break;
        }
        acquisitions.set(event.acquisition, physical);
        output.returnedRows++;
        if (!read.marked) {
          output.rowsWithoutProof++;
          break;
        }
        const key = JSON.stringify([event.namespace, event.key]);
        const previous = connection.seen.get(key);
        if (previous === undefined) connection.seen.set(key, new Set([event.operation]));
        else {
          output.provenRepeats++;
          if (previous.has(event.operation)) output.withinOperation++;
          else output.fromEarlierOperation++;
          previous.add(event.operation);
        }
        break;
      }
      case 'invalidated':
        assert(['unknown-commit','file-replaced','marker-unavailable'].includes(event.reason), 'Invalid currentness loss reason');
        // An unresolved Write fences reads. Keep only the earlier proved
        // observations so exact rollback can still account for repeated I/O.
        if (event.reason !== 'unknown-commit' || connection.read !== undefined) {
          connection.seen.clear();
          connection.dataVersion = undefined;
        }
        if (connection.read) {
          connection.read.marked = false;
          connection.read.accessed = true;
        }
        if (connection.invalidated !== 'file-replaced' && event.reason !== 'marker-unavailable') {
          connection.invalidated = event.reason;
        }
        break;
      case 'committed':
      case 'reconciled': {
        assert(connection.read === undefined, 'Commit acknowledgement crossed a read snapshot');
        const confirmed = uint64(event.ownCommit);
        if (event.kind === 'committed') {
          assert(connection.invalidated === undefined && confirmed === connection.ownCommit + 1n,
            'Commit sequence is uncertain or out of order');
        } else {
          // The unresolved disposition fences this connection. Only the
          // original Write can be recovered, and it advances at most once.
          assert(connection.invalidated === 'unknown-commit' &&
            (confirmed === connection.ownCommit || confirmed === connection.ownCommit + 1n),
            'Reconciliation does not bind a known original commit');
          connection.invalidated = undefined;
        }
        if (confirmed !== connection.ownCommit) {
          connection.ownCommit = confirmed;
          connection.seen.clear();
          connection.dataVersion = undefined;
        }
        break;
      }
      default:
        assert.fail('Unknown currentness event kind');
    }
  }
  const completeTape = completeCapture && active.size === 0 && ended.size === counts.size
    && [...counts.values()].every(value => value.rowsWithoutProof === 0 && value.readSnapshotsWithoutProof === 0);
  return Object.fromEntries([...counts].map(([phase, value]) => [phase, {...value,
    repeatCount: completeTape ? value.provenRepeats : null,
  }]));
}
