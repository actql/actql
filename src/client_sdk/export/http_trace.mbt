///|
extern "js" fn trace_header(traceparent : String) -> JsonData = "traceparent => ({traceparent})"

///|
#export_name("projectHostTraceHeaders")
pub fn project_host_trace_headers(parent : JsonData) -> JsonData {
  guard !parent.absent() else { return json_null() }
  let trace_id = parent.field("traceId")
  let span_id = parent.field("spanId")
  let trace_flags = parent.field("traceFlags")
  guard trace_id.is_string() && span_id.is_string() && trace_flags.is_number() else {
    return json_null()
  }
  match
    @client.host_http_traceparent(
      trace_id.as_text(),
      span_id.as_text(),
      trace_flags.as_number(),
    ) {
    Some(value) => trace_header(value)
    None => json_null()
  }
}
