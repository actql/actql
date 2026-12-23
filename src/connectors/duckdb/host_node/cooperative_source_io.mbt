///|
#external
type NodeSourceSettlement

///|
extern "js" fn node_source_outcome(value : NodeSourceSettlement) -> String =
  #| value => value?.outcome ?? ""

///|
extern "js" fn node_source_failure_code(value : NodeSourceSettlement) -> String =
  #| value => typeof value.code === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,63}$/.test(value.code) ? value.code : ""

///|
extern "js" fn node_source_closed(value : NodeSourceSettlement) -> Bool =
  #|value => value.closed()

///|
type NodeSourcePhysicalCommand = (
  NativeNodeReadStatement,
  (String) -> Bool,
  (Int32, String) -> Bool,
) -> @js_async.Promise[Bool]

///|
pub type NodeCooperativeSourceRead = (
  String,
  Int64,
  Int32,
  Int32,
  (NodeSourcePhysicalCommand) -> @js_async.Promise[Bool],
  () -> Bool,
  () -> Bool,
  (Int64) -> Bool,
) -> @js_async.Promise[NodeSourceSettlement]

///|
pub type NodeInstalledCooperativeSourceRead = (String) -> NodeCooperativeSourceRead

///|
fn cooperative_duckdb_bounds_wire(
  memory : Int64,
  frame : @duckdb.TransportColumnLimits,
  bounds : @acquisition_host.CooperativePhysicalBounds,
) -> String {
  let limits : Json = {
    "memoryBytes": memory.to_double(),
    "threads": 1,
    "maxRows": bounds.result.max_rows,
    "maxCells": bounds.result.max_cells,
    "maxColumns": frame.max_columns,
    "maxParameters": bounds.max_parameters,
    "maxTransportBytes": bounds.transfer_bytes.to_double(),
    "maxSqlBytes": bounds.max_sql_bytes,
  }
  limits.stringify()
}

///|
/// Adapt the installed JS physical callback to the same MoonBit Source owner.
/// The JS command runs only the statement issued by that owner.
pub fn node_cooperative_source_read(
  physical : NodeCooperativeSourceRead,
) -> @acquisition_host.CooperativeSourceRead {
  node_cooperative_source_read_with_limits((_, _, _) => physical)
}

///|
pub fn node_installed_cooperative_source_read(
  physical : NodeInstalledCooperativeSourceRead,
) -> @acquisition_host.CooperativeSourceRead {
  node_cooperative_source_read_with_limits((memory, frame, bounds) => {
    physical(cooperative_duckdb_bounds_wire(memory, frame, bounds))
  })
}

///|
fn node_cooperative_source_read_with_limits(
  port : (
    Int64,
    @duckdb.TransportColumnLimits,
    @acquisition_host.CooperativePhysicalBounds,
  ) -> NodeCooperativeSourceRead,
) -> @acquisition_host.CooperativeSourceRead {
  (path, memory, limits, bounds, read, require_current, accounting) => {
    let io = () => {
      port(memory, limits, bounds)(
        path,
        memory,
        limits.max_rows,
        limits.max_bytes,
        command => {
          @js_async.Promise::from_async(() => {
            read((statement, fields, chunk) => {
              let frame = encode_node_read_statement(statement, limits) catch {
                _ => return false
              }
              match
                @publication_js.observe_js_operation(() => {
                  command(frame, fields, chunk)
                }) {
                Ok(value) => value
                Err(_) => false
              }
            })
          })
        },
        require_current,
        accounting.start,
        accounting.charge,
      )
    }
    match @publication_js.observe_js_operation(io) {
      Ok(value) => {
        let closed = () => node_source_closed(value)
        match node_source_outcome(value) {
          "completed" => { outcome: Completed, closed, }
          "declined" => { outcome: Declined, closed, }
          "failed" => {
            let code = node_source_failure_code(value)
            {
              outcome: Failed(
                Observed(if code.is_empty() { None } else { Some(code) }),
              ),
              closed,
            }
          }
          _ => { outcome: Failed(ReplyUnavailable), closed: () => false, }
        }
      }
      Err(_) => { outcome: Failed(ReplyUnavailable), closed: () => false, }
    }
  }
}
