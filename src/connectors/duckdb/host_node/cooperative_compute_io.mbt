///|
#external
type NodeComputeSettlement

///|
extern "js" fn node_compute_completed(value : NodeComputeSettlement) -> Bool =
  #|value => value.completed

///|
extern "js" fn node_compute_stopped(value : NodeComputeSettlement) -> Bool =
  #|value => value.stopped

///|
extern "js" fn node_compute_released(value : NodeComputeSettlement) -> Bool =
  #|value => value.release()

///|
type NodeComputePhysicalCommand = (
  NativeNodeReadStatement,
  Bool,
  (String) -> Bool,
  (Int32, String) -> Bool,
) -> @js_async.Promise[Bool]

///|
type NodeComputePhysicalBoundary = () -> @js_async.Promise[Bool]

///|
pub type NodeCooperativeCompute = (
  Int64,
  Int32,
  Int32,
  (Int64) -> Bool,
  (
    NodeComputePhysicalBoundary,
    NodeComputePhysicalCommand,
    NodeComputePhysicalBoundary,
  ) -> @js_async.Promise[Bool],
  () -> Bool,
) -> @js_async.Promise[NodeComputeSettlement]

///|
pub type NodeInstalledCooperativeCompute = (String) -> NodeCooperativeCompute

///|
pub fn node_cooperative_compute(
  physical : NodeCooperativeCompute,
) -> @native_source.CooperativeCompute {
  node_cooperative_compute_with_limits((_, _, _) => physical)
}

///|
pub fn node_installed_cooperative_compute(
  physical : NodeInstalledCooperativeCompute,
) -> @native_source.CooperativeCompute {
  node_cooperative_compute_with_limits((memory, frame, bounds) => {
    physical(cooperative_duckdb_bounds_wire(memory, frame, bounds))
  })
}

///|
fn node_cooperative_compute_with_limits(
  port : (
    Int64,
    @duckdb.TransportColumnLimits,
    @native_source.CooperativePhysicalBounds,
  ) -> NodeCooperativeCompute,
) -> @native_source.CooperativeCompute {
  (memory, limits, bounds, charge, execute, current) => {
    let io = () => {
      port(memory, limits, bounds)(
        memory,
        limits.max_rows,
        limits.max_bytes,
        charge,
        (begin, command, commit) => {
          @js_async.Promise::from_async(() => {
            execute(
              () => @publication_js.observe_js_operation(begin).unwrap_or(false),
              (sql, parameters, insert, fields, chunk) => {
                let statement = encode_node_read_statement(
                  {
                    sql,
                    parameters: FixedArray::from_array(parameters),
                    max_rows: limits.max_rows,
                  },
                  limits,
                ) catch {
                  _ => return false
                }
                @publication_js.observe_js_operation(() => {
                  command(statement, insert, fields, chunk)
                }).unwrap_or(false)
              },
              () => {
                @publication_js.observe_js_operation(commit).unwrap_or(false)
              },
            )
          })
        },
        current,
      )
    }
    match @publication_js.observe_js_operation(io) {
      Ok(value) =>
        {
          completed: node_compute_completed(value),
          stopped: node_compute_stopped(value),
          release: () => node_compute_released(value),
        }
      Err(_) => { completed: false, stopped: false, release: () => false, }
    }
  }
}
