// Physical DuckDB adapters load the same connector-private runtime as the
// installed query and resident execution ports.
type ReadPolicy = Readonly<{
  columns(columns: number): string;
  rows(rows: number, columns: number): string;
  containers(columns: number, parameters: number, pinnedRows: number, frameRows: number): string;
  charge(bytes: number, apply: (bytes: number) => void): string;
  command(sql: number, parameters: number): string;
  frame(used: number, bytes: number): string;
  remaining(): number;
  usage(): {rows: number; cells: number; transportBytes: number};
}>;
type SessionPolicy = Readonly<{
  current(): string;
  cancelled(): boolean;
  commandPending(): boolean;
  begin(): void;
  end(): void;
  pending(pending: boolean): void;
  cancel(): boolean;
  close(): boolean;
  transactionStarted(): void;
  transactionCommitted(): void;
  returnOwned(operations: Readonly<{
    closeStatement(): boolean;
    rollback(): Promise<boolean>;
    closeConnection(): boolean;
    closeDatabase(): void;
    observeSettlement(): void;
  }>): Promise<boolean>;
}>;
type Runtime = Readonly<{
  duckdbOperationReadPolicy(maxColumns: number, maxRows: number, maxCells: number,
    maxTransportBytes: number, maxContainerBytes: number, maxNativeVectorRows: number,
    sql: number, parameters: number, frame: number): ReadPolicy;
  duckdbOperationValidFrameLimits(total: number, rows: number, bytes: number, container: number, single: number): boolean;
  duckdbOperationTransportWindow(rows: number, bytes: number, chunkRows: number, chunkBytes: number,
    single: number, receiverRows: number, receiverBytes: number,
    selected: (rows: number, bytes: number, single: number) => void): boolean;
  duckdbOperationFrameRows(available: number, limit: number): number;
  duckdbOperationFrameRowLimit(maximum: number, singleRow: number, remaining: number, ordinal: number): number;
  duckdbOperationFrameRefusal(rowLimit: number, singleRow: number, remaining: number): string;
  duckdbOperationFetch(available: boolean, rows: number): 'empty' | 'end' | 'rows' | 'failed';
  duckdbOperationSessionPolicy(cancelled: boolean): SessionPolicy;
  duckdbOperationCancellationWait(): Readonly<{
    arm(): boolean;
    settle(): void;
    pending(): boolean;
  }>;
}>;

const runtimeUrl = new URL('../../../../_build/js/release/build/connectors/duckdb/host_node/host_node.js', import.meta.url);
const operationRuntime: Runtime = await import(runtimeUrl.href);
export const {
  duckdbOperationReadPolicy,
  duckdbOperationFetch,
  duckdbOperationValidFrameLimits, duckdbOperationTransportWindow,
  duckdbOperationFrameRows,
  duckdbOperationFrameRowLimit,
  duckdbOperationFrameRefusal,
  duckdbOperationSessionPolicy,
  duckdbOperationCancellationWait,
} = operationRuntime;
