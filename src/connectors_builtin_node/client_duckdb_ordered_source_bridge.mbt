///|
fn client_duckdb_order_shape(
  prepared : @publication_host.PreparedClientProgram,
) -> Bool {
  @native_engine.installed_duckdb_order_shape(prepared)
}

///|
#export_name("clientProgramDuckDBStaticSourceOrder")
pub fn client_program_duckdb_static_source_order(
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  work : Int32,
) -> @publication_host.ClientStaticSourcePushdown? {
  @native_engine.installed_duckdb_static_source_order(
    capacity, database_schema, table, sql_bytes, work,
  )
}

///|
#external
type NodeDuckDBWholeReadReply

///|
fn[T] duckdb_whole_value(value : T) -> @publication_js.JsDeliveryValue = "%identity"

///|
extern "js" fn duckdb_whole_checked(
  result : @publication_js.JsDeliveryValue,
) -> NodeDuckDBWholeReadReply = "result => ({ok: true, result})"

///|
fn[T] duckdb_whole_result(
  result : Result[T, @client_row_source_host.RowHostIssue],
) -> NodeDuckDBWholeReadReply {
  duckdb_whole_checked(duckdb_whole_value(result))
}

///|
extern "js" fn duckdb_whole_refusal(
  cause : @publication_js.JsDeliveryValue,
) -> NodeDuckDBWholeReadReply = "cause => ({ok: false, cause})"

///|
#external
pub type NodeDuckDBWholeMeasurement

///|
extern "js" fn duckdb_whole_measurement(
  measured : NodeDuckDBWholeMeasurement,
  consume : (Int32, Int64, Int64, Int64, Int64) -> Result[
    @native_engine.ClientDuckDBOrderedRead?,
    @client_row_source_host.RowHostIssue,
  ],
) -> Result[
  @native_engine.ClientDuckDBOrderedRead?,
  @client_row_source_host.RowHostIssue,
] =
  #|(usage, consume) => consume(usage.rows, usage.cells, usage.bytes, usage.headerBytes, usage.widestRowBytes)

///|
type NodeDuckDBWholeCommand = (
  String,
  (String, String, Int32) -> @js_async.Promise[NodeDuckDBWholeReadReply],
) -> @js_async.Promise[NodeDuckDBWholeMeasurement]

///|
#external
type NodeDuckDBWholeGrant

///|
type NodeDuckDBWholeRead = (
  NodeDuckDBWholeGrant,
  (NodeDuckDBWholeCommand) -> @js_async.Promise[NodeDuckDBWholeReadReply],
  () -> Result[Unit, @client_row_source_host.RowHostIssue],
  (Int64) -> Result[Unit, @client_row_source_host.RowHostIssue],
) -> @js_async.Promise[@native_engine.ClientDuckDBOrderedRead?]

///|
fn duckdb_whole_receiver(
  responses : @client_local_host.InstalledWholeSourceResponses,
  verify_read : () -> @js_async.Promise[Unit],
  accept : (@client_row_source_host.RowPageCharge, String, String, Int32) -> Result[
    Unit,
    @client_row_source_host.RowHostIssue,
  ],
) -> (String, String, Int32) -> @js_async.Promise[NodeDuckDBWholeReadReply] {
  (fields, columns, rows) => {
    @js_async.Promise::from_async(() => {
      if @publication_js.observe_js_operation(verify_read) is Err(cause) {
        return duckdb_whole_refusal(cause)
      }
      duckdb_whole_result(
        responses.accept(ticket => accept(ticket, fields, columns, rows)),
      )
    })
  }
}

///|
/// Drive the installed Whole Source using its original RowRun and the same
/// charged response ownership as the cooperative resident reader.
#export_name("clientProgramReadDuckDBWholeSource")
pub fn client_program_read_duckdb_whole_source(
  prepared : @publication_host.PreparedClientProgram,
  run : @client_row_source_host.RowRun,
  acquisition : @client_row_source_host.RowInputAcquisition,
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  max_rows : Int32,
  max_cells : Int64,
  max_bytes : Int64,
  grant : () -> @js_async.Promise[NodeDuckDBWholeGrant],
  physical : NodeDuckDBWholeRead,
  verify_read : () -> @js_async.Promise[Unit],
  stopped : () -> Bool,
) -> @js_async.Promise[NodeDuckDBWholeReadReply] {
  @js_async.Promise::from_async(() => {
    let statement = @client_local_host.render_installed_catalog_source_sql(
      capacity, database_schema, table, sql_bytes,
    )
    guard statement is Ok(sql) else { return duckdb_whole_result(statement) }
    let target = match @publication_js.observe_js_operation(grant) {
      Ok(value) => value
      Err(cause) => return duckdb_whole_refusal(cause)
    }
    let transport = @client_local_host.InstalledWholeSourceResponses::open(
      run, acquisition, stopped,
    )
    guard transport is Ok(responses) else {
      return duckdb_whole_result(transport)
    }
    let receive_whole = duckdb_whole_receiver(responses, verify_read, (
      ticket,
      fields,
      columns,
      rows,
    ) => {
      @native_engine.accept_installed_duckdb_whole_source_page(
        run, acquisition, ticket, fields, columns, rows,
      ).map(_ => ())
    })
    let read = command => {
      @js_async.Promise::from_async(() => {
        let measured = match
          @publication_js.observe_js_operation(() => command(sql, receive_whole)) {
          Err(cause) => return duckdb_whole_refusal(cause)
          Ok(value) => value
        }
        let ordered = duckdb_whole_measurement(measured, (
          rows,
          cells,
          bytes,
          header_bytes,
          widest_row_bytes,
        ) => {
          @native_engine.prepare_installed_duckdb_ordered_read(
            prepared, run, capacity, database_schema, table, sql_bytes, rows, cells,
            bytes, max_rows, max_cells, max_bytes, header_bytes, widest_row_bytes,
          )
        })
        if ordered is Ok(Some(companion)) {
          if @publication_js.observe_js_operation(verify_read) is Err(cause) {
            return duckdb_whole_refusal(cause)
          }
          let receive_ordered = duckdb_whole_receiver(responses, verify_read, (
            ticket,
            fields,
            columns,
            rows,
          ) => {
            @native_engine.accept_installed_duckdb_ordered_page(
              companion, ticket, fields, columns, rows,
            )
          })
          let statement = @native_engine.installed_duckdb_ordered_statement(
            companion,
          )
          if @publication_js.observe_js_operation(() => {
              command(statement, receive_ordered)
            })
            is Err(cause) {
            return duckdb_whole_refusal(cause)
          }
        }
        duckdb_whole_result(ordered)
      })
    }
    match
      @publication_js.observe_js_operation(() => {
        physical(target, read, () => responses.start(), bytes => {
          responses.meter(bytes)
        })
      }) {
      Err(cause) => duckdb_whole_refusal(cause)
      Ok(ordered) =>
        duckdb_whole_result(responses.consume_observation().map(_ => ordered))
    }
  })
}

///|
#export_name("clientProgramFinishDuckDBOrderedRead")
pub fn client_program_finish_duckdb_ordered_read(
  read : @native_engine.ClientDuckDBOrderedRead,
  captured : @client_row_source_host.RowSourceCapture,
) -> Result[Unit, @client_row_source_host.RowHostIssue] {
  @native_engine.finish_installed_duckdb_ordered_read(read, captured)
}

///|
#export_name("clientProgramDrainDuckDBOrderedRead")
pub fn client_program_drain_duckdb_ordered_read(
  read : @native_engine.ClientDuckDBOrderedRead,
  yield_turn : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Result[Unit, @client_row_source_host.RowHostIssue]] {
  @js_async.Promise::from_async(() => {
    @native_engine.drain_installed_duckdb_ordered_read(read, async fn() noraise {
      try yield_turn().wait() catch {
        _ => false
      } noraise {
        _ => true
      }
    })
  })
}
