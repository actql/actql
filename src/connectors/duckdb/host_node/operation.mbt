///|
#external
pub type DuckDBOperationPolicy

///|
fn read_issue(result : Result[Unit, @operation.ReadIssue]) -> String {
  match result {
    Ok(_) => ""
    Err(Columns) => "Columns"
    Err(NativeChunkRows) => "NativeChunkRows"
    Err(Rows) => "Rows"
    Err(Cells) => "Cells"
    Err(TransportBytes) => "TransportBytes"
    Err(ChunkBytes) => "ChunkBytes"
    Err(ContainerCapacity) => "ContainerCapacity"
  }
}

///|
extern "js" fn read_policy(
  columns : (Double) -> String,
  rows : (Double, Double) -> String,
  containers : (Double, Double, Double, Double) -> String,
  charge : (Double, (Double) -> Unit) -> String,
  remaining : () -> Double,
  usage : () -> DuckDBOperationPolicy,
) -> DuckDBOperationPolicy =
  #|(columns, rows, containers, charge, remaining, usage) =>
  #|  Object.freeze({columns, rows, containers, charge, remaining, usage})

///|
extern "js" fn read_usage(
  rows : Double,
  cells : Double,
  transport_bytes : Double,
) -> DuckDBOperationPolicy =
  #|(rows, cells, transportBytes) => ({rows, cells, transportBytes})

///|
#export_name("duckdbOperationReadPolicy")
pub fn duckdb_operation_read_policy(
  max_columns : Double,
  max_rows : Double,
  max_cells : Double,
  max_transport_bytes : Double,
  max_container_bytes : Double,
  max_native_vector_rows : Double,
) -> DuckDBOperationPolicy {
  let budget = @operation.ReadBudget::new({
    max_columns: max_columns.to_int64(),
    max_rows: max_rows.to_int64(),
    max_cells: Some(max_cells.to_int64()),
    max_transport_bytes: Some(max_transport_bytes.to_int64()),
    max_container_bytes: optional_bound(max_container_bytes),
    max_native_vector_rows: optional_bound(max_native_vector_rows),
  })
  read_policy(
    n => read_issue(budget.observe_columns(n.to_int64())),
    (n, width) => {
      read_issue(budget.observe_rows(n.to_int64(), width.to_int64()))
    },
    (columns, parameters, pinned, frame) => {
      read_issue(
        budget.check_containers(
          columns.to_int64(),
          parameters.to_int64(),
          pinned.to_int64(),
          frame.to_int64(),
        ),
      )
    },
    (bytes, put) => read_issue(budget.charge(bytes.to_int64(), _ => put(bytes))),
    () => budget.transport_remaining().to_double(),
    () => {
      let (rows, cells, bytes) = budget.usage()
      read_usage(rows.to_double(), cells.to_double(), bytes.to_double())
    },
  )
}

///|
fn optional_bound(value : Double) -> Int64? {
  if value < 0.0 {
    None
  } else {
    Some(value.to_int64())
  }
}

///|
#export_name("duckdbOperationFetch")
pub fn duckdb_operation_fetch(available : Bool, rows : Double) -> String {
  match
    @operation.classify_fetch(available, rows.to_int64(), false, false, false) {
    EmptyChunk => "empty"
    EndOfResult => "end"
    ResultRows => "rows"
    _ => "failed"
  }
}

///|
extern "js" fn session_policy(
  current : () -> String,
  cancelled : () -> Bool,
  command_pending : () -> Bool,
  begin : () -> Unit,
  end : () -> Unit,
  pending : (Bool) -> Unit,
  cancel : () -> Bool,
  close : () -> Bool,
  transaction_started : () -> Unit,
  transaction_committed : () -> Unit,
  return_owned : (NodeSessionReturnOperations) -> @js_async.Promise[Bool],
) -> DuckDBOperationPolicy =
  #|(current, cancelled, commandPending, begin, end, pending, cancel, close,
  #|  transactionStarted, transactionCommitted, returnOwned) => Object.freeze({
  #|  current, cancelled, commandPending, begin, end, pending, cancel, close,
  #|  transactionStarted, transactionCommitted, returnOwned})

///|
#external
priv type NodeSessionReturnOperations

///|
extern "js" fn return_appender(port : NodeSessionReturnOperations) -> Bool =
  #|port => port.closeAppender()

///|
extern "js" fn return_statement(port : NodeSessionReturnOperations) -> Bool =
  #|port => port.closeStatement()

///|
extern "js" fn return_rollback(
  port : NodeSessionReturnOperations,
) -> @js_async.Promise[Bool] =
  #|port => port.rollback()

///|
extern "js" fn return_connection(port : NodeSessionReturnOperations) -> Bool =
  #|port => port.closeConnection()

///|
extern "js" fn return_database(port : NodeSessionReturnOperations) -> Unit =
  #|port => port.closeDatabase()

///|
extern "js" fn record_return_settlement(
  port : NodeSessionReturnOperations,
) -> Unit =
  #|port => port.observeSettlement()

///|
#export_name("duckdbOperationSessionPolicy")
pub fn duckdb_operation_session_policy(
  cancelled : Bool,
) -> DuckDBOperationPolicy {
  let progress = @operation.SessionProgress::new(cancelled)
  session_policy(
    () => {
      match progress.current() {
        Ok(_) => ""
        Err(Cancelled) => "Cancelled"
        Err(SessionClosed) => "SessionClosed"
      }
    },
    () => progress.is_cancelled(),
    () => progress.command_pending(),
    () => progress.begin(),
    () => progress.end(),
    pending => progress.physical_pending(pending),
    () => progress.cancel(),
    () => progress.close(),
    () => progress.transaction_started(),
    () => progress.transaction_committed(),
    port => {
      @js_async.Promise::from_async(() => {
        progress.return_owned({
          close_appender: () => return_appender(port),
          close_statement: () => return_statement(port),
          rollback: () => {
            @publication_js.observe_js_operation(() => return_rollback(port))
            is Ok(true)
          },
          close_connection: () => return_connection(port),
          close_database: () => return_database(port),
          observe_settlement: () => record_return_settlement(port),
        })
      })
    },
  )
}

///|
extern "js" fn batch_policy(
  before_row : (Double) -> Bool,
  staged : (Double) -> Unit,
  rows : () -> Double,
  flushed : () -> Unit,
) -> DuckDBOperationPolicy =
  #|(beforeRow, staged, rows, flushed) => Object.freeze({beforeRow, staged, rows, flushed})

///|
#export_name("duckdbOperationAppendBatch")
pub fn duckdb_operation_append_batch(
  rows : Double,
  bytes : Double,
) -> DuckDBOperationPolicy {
  let batch = @operation.AppendBatch::new(
    rows.to_int64(),
    optional_bound(bytes),
  )
  batch_policy(
    bytes => batch.needs_flush(bytes.to_int64()),
    bytes => batch.staged(bytes.to_int64()),
    () => batch.rows().to_double(),
    () => batch.flushed(),
  )
}

///|
extern "js" fn wait_policy(
  arm : () -> Bool,
  settle : () -> Unit,
  pending : () -> Bool,
) -> DuckDBOperationPolicy =
  #|(arm, settle, pending) => Object.freeze({arm, settle, pending})

///|
#export_name("duckdbOperationCancellationWait")
pub fn duckdb_operation_cancellation_wait() -> DuckDBOperationPolicy {
  let wait = @operation.CancellationWait::new()
  wait_policy(() => wait.arm(), () => wait.settle(), () => wait.pending())
}

///|
extern "js" fn append_policy(
  available : () -> Bool,
  begin : () -> Unit,
  end : () -> Unit,
  invalidate : () -> Unit,
) -> DuckDBOperationPolicy =
  #|(available, begin, end, invalidate) => Object.freeze({available, begin, end, invalidate})

///|
#export_name("duckdbOperationAppendPolicy")
pub fn duckdb_operation_append_policy() -> DuckDBOperationPolicy {
  let owner = @operation.AppendProgress::new()
  append_policy(
    () => owner.available(),
    () => owner.begin(),
    () => owner.end(),
    () => owner.invalidate(),
  )
}

///|
#export_name("duckdbOperationFlushThen")
pub fn duckdb_operation_flush_then(
  flush : () -> Unit,
  finish : () -> Unit,
) -> Unit {
  // A rejected synchronous physical operation throws through this boundary.
  let result : Result[Unit, Unit] = @operation.flush_then(
    () => {
      flush()
      Ok(())
    },
    () => {
      finish()
      Ok(())
    },
  )
  result |> ignore
}

///|
#export_name("duckdbOperationFrameRows")
pub fn duckdb_operation_frame_rows(
  available : Double,
  limit : Double,
) -> Double {
  @operation.frame_rows(available.to_int64(), limit.to_int64()).to_double()
}

///|
#export_name("duckdbOperationFrameRowLimit")
pub fn duckdb_operation_frame_row_limit(
  maximum : Double,
  single_row : Double,
  remaining : Double,
  ordinal : Double,
) -> Double {
  @operation.frame_row_byte_limit(
    maximum.to_int64(),
    optional_bound(single_row),
    remaining.to_int64(),
    ordinal.to_int64(),
  ).to_double()
}

///|
#export_name("duckdbOperationFrameRefusal")
pub fn duckdb_operation_frame_refusal(
  row_limit : Double,
  single_row : Double,
  remaining : Double,
) -> String {
  read_issue(
    Err(
      @operation.frame_refusal(
        row_limit.to_int64(),
        optional_bound(single_row),
        remaining.to_int64(),
      ),
    ),
  )
}
