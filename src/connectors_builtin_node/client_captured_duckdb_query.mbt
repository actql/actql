///|
extern "js" fn missing_captured_query_ledger(
  ledger : @resources.Ledger,
) -> Bool = "ledger => ledger === undefined"

///|
/// The existing checked choice, physical grant and original Run loan are
/// passed through to Common Source Work.
#export_name("clientOpenCapturedDuckDBQuery")
pub fn client_open_captured_duckdb_query(
  configuration : @duckdb_host.CaptureConfiguration,
  task : Int32,
  path : String,
  schema : String,
  table : String,
  query_contract : String,
  evidence_contract : String,
  fragment : String,
  ledger : @resources.Ledger,
  nonce : String,
  memory : Int64,
  transfer : Int64,
  execution : Int64,
  physical : @duckdb_node.NodeCooperativeSourceRead,
  current : () -> Bool,
) -> @js_async.Promise[
  Result[
    @resident.ResidentBorrowedQueryCapture,
    (@resident.ResidentSourceComputeIssue, () -> Bool),
  ],
] {
  @js_async.Promise::from_async(async fn() noraise {
    let work = match
      @resident.prepare_resident_borrowed_query(
        configuration,
        {
          database_schema: schema,
          table,
          query_contract_body: query_contract,
          evidence_contract_body: evidence_contract,
        },
        fragment,
        task,
        path,
        memory,
        @duckdb_node.node_cooperative_source_read(physical),
        if missing_captured_query_ledger(ledger) {
          None
        } else {
          Some(ledger)
        },
        nonce,
        current,
        { transfer_bytes: transfer, execution_bytes: execution, },
      ) {
      Ok(value) => value
      Err(issue) => return Err((issue, () => true))
    }
    work.capture_borrowed_query()
  })
}

///|
#export_name("clientCapturedDuckDBQueryWindow")
pub fn client_captured_duckdb_query_window(
  configuration : @duckdb_host.CaptureConfiguration,
) -> (Int32, Int32) {
  let transport = match @duckdb_host.configured_capture_owner(configuration) {
    Native(setup) => @duckdb_host.configured_native_host_limits(setup).transport
    Broad(setup) => @duckdb_host.configured_broad_host_limits(setup).transport
  }
  (transport.max_rows, transport.max_bytes)
}
