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
extern "js" fn node_compute_diagnostic(
  value : NodeComputeSettlement,
  field : String,
) -> String =
  #| (value, field) => value[field] ?? ""

///|
extern "js" fn node_compute_failure_message(
  cause : @publication_js.JsDeliveryValue,
) -> String =
  #| cause => typeof cause === 'string' ? cause
  #|   : cause instanceof Error ? cause.message : ""

///|
fn cooperative_compute_diagnostic(
  value : NodeComputeSettlement,
  field : String,
) -> String? {
  let text = node_compute_diagnostic(value, field)
  if text == "" {
    None
  } else {
    Some(text)
  }
}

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
  () -> Bool,
) -> @js_async.Promise[NodeComputeSettlement]

///|
pub type NodeInstalledCooperativeCompute = (String) -> NodeCooperativeCompute

///|
pub fn node_cooperative_compute(
  physical : NodeCooperativeCompute,
) -> @acquisition_host.CooperativeCompute {
  node_cooperative_compute_with_limits((_, _, _) => physical)
}

///|
pub fn node_installed_cooperative_compute(
  physical : NodeInstalledCooperativeCompute,
) -> @acquisition_host.CooperativeCompute {
  node_cooperative_compute_with_limits((memory, frame, bounds) => {
    physical(cooperative_duckdb_bounds_wire(memory, frame, bounds))
  })
}

///|
fn node_cooperative_compute_with_limits(
  port : (
    Int64,
    @duckdb.TransportColumnLimits,
    @acquisition_host.CooperativePhysicalBounds,
  ) -> NodeCooperativeCompute,
) -> @acquisition_host.CooperativeCompute {
  (memory, limits, bounds, charge, execute, current, start) => {
    let physical_failure : Ref[@publication_js.JsDeliveryValue?] = Ref(None)
    let physical_call = async fn(
      action : () -> @js_async.Promise[Bool],
    ) noraise {
      match @publication_js.observe_js_operation(action) {
        Ok(value) => value
        Err(issue) => {
          if physical_failure.val is None {
            physical_failure.val = Some(issue)
          }
          false
        }
      }
    }
    let io = () => {
      port(memory, limits, bounds)(
        memory,
        limits.max_rows,
        limits.max_bytes,
        charge,
        (begin, command, commit) => {
          @js_async.Promise::from_async(() => {
            execute(
              () => physical_call(begin),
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
                physical_call(() => command(statement, insert, fields, chunk))
              },
              () => physical_call(commit),
            )
          })
        },
        current,
        start,
      )
    }
    match @publication_js.observe_js_operation(io) {
      Ok(value) =>
        {
          completed: node_compute_completed(value) &&
          physical_failure.val is None,
          stopped: node_compute_stopped(value),
          release: () => node_compute_released(value),
          primary: match physical_failure.val {
            Some(issue) => Some(node_compute_failure_message(issue))
            None => cooperative_compute_diagnostic(value, "primary")
          },
          rollback: cooperative_compute_diagnostic(value, "rollback"),
          cleanup: cooperative_compute_diagnostic(value, "cleanup"),
        }
      Err(issue) =>
        {
          completed: false,
          stopped: false,
          release: () => false,
          primary: Some(node_compute_failure_message(issue)),
          rollback: None,
          cleanup: None,
        }
    }
  }
}
