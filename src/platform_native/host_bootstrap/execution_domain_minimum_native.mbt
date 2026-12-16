///|
/// Necessary coexistence DATA from the selected provider's actual layout.
/// The payload remains the caller's complete live allocation allowance; this
/// adds its original control table and context without issuing an extent,
/// estimating spare capacity or proving all managed inputs fit the facility.
pub fn execution_domain_necessary_bytes(
  domain_bytes : Int64,
  payload_bytes : Int64,
  physical_port? : CommandBackingPort,
) -> Int64 {
  let port = select_command_backing_port(physical_port)
  guard port is Some(port) && native_backing_operations is Some(operations) else {
    return -1L
  }
  let page = (operations.page_bytes)(port)
  let context = (operations.read_context_bytes)(port)
  guard page > 0L &&
    context > 0L &&
    payload_bytes > 0L &&
    domain_bytes > 0L &&
    domain_bytes % page == 0L &&
    command_backing_control_necessary_bytes(domain_bytes, physical_port=port)
    is Some(control) else {
    return -1L
  }
  let tail = page - 1L
  let maximum = 9223372036854775807L
  if context > maximum - tail || payload_bytes > maximum - tail {
    return -1L
  }
  let context = (context + tail) / page * page
  let payload = (payload_bytes + tail) / page * page
  if context > maximum - control || payload > maximum - control - context {
    return -1L
  }
  control + context + payload
}
