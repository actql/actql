///|
extern "C" fn execution_domain_page_bytes_ffi() -> Int64 = "actql_bootstrap_page_bytes"

///|
extern "C" fn read_context_layout_bytes_ffi() -> Int64 = "actql_bootstrap_read_context_layout_bytes"

///|
/// Necessary coexistence DATA from the selected provider's actual layout.
/// The payload remains the caller's complete live allocation allowance; this
/// adds its original control table and context without issuing an extent,
/// estimating spare capacity or proving all managed inputs fit the facility.
pub fn execution_domain_necessary_bytes(
  domain_bytes : Int64,
  payload_bytes : Int64,
) -> Int64 {
  let page = execution_domain_page_bytes_ffi()
  let context = read_context_layout_bytes_ffi()
  guard page > 0L &&
    context > 0L &&
    payload_bytes > 0L &&
    domain_bytes > 0L &&
    domain_bytes % page == 0L &&
    command_backing_control_necessary_bytes(domain_bytes) is Some(control) else {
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
