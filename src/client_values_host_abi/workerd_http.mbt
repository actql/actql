///|
/// Return the same pull extent used by the installed Source reader.
/// No credentials or connection are acquired here.
#export_name("clientWorkerdHttp")
pub fn client_workerd_http(
  custom_ca : Bool,
  pinned_address : Bool,
  connect_deadline : Bool,
  response_bound : Int32,
) -> Result[Int32, @js_http.JsOriginalHttpIssue] {
  @js_http.workerd_http_admission(custom_ca, pinned_address, connect_deadline).map(_ => {
      @js_http.source_http_chunk_extent(response_bound)
    },
  )
}
