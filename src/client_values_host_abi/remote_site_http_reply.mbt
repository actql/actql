///|
#export_name("strategyRemoteResponseLimitIssue")
pub fn strategy_remote_response_limit_issue(
  received : Int64,
  limit : Int64,
) -> String {
  if @connector_io.http_response_fits_limit(received, limit) {
    ""
  } else {
    "RemoteSiteResponseTooLarge"
  }
}

///|
#external
pub type RemoteHttpReply

///|
extern "js" fn remote_http_reply(
  body : String,
  code : String,
  status : Int32,
) -> RemoteHttpReply = "(body, code, status) => ({body, code, status})"

///|
#export_name("strategyRemoteHttpReply")
pub fn strategy_remote_http_reply(
  status : Int32,
  read_body : () -> Bytes,
) -> RemoteHttpReply {
  match
    @connector_io.decode_http_200_body(status, () => {
      // Keep the Node client's TextDecoder default of stripping one UTF-8 BOM.
      let body = read_body()
      if body.length() >= 3 &&
        body[0] == b'\xef' &&
        body[1] == b'\xbb' &&
        body[2] == b'\xbf' {
        body[3:]
      } else {
        body[:]
      }
    }) {
    Ok(text) => remote_http_reply(text, "", 0)
    Err(Rejected(rejected)) =>
      remote_http_reply("", "RemoteSiteRejected", rejected)
    Err(_) => remote_http_reply("", "InvalidRemoteSiteResponse", 0)
  }
}

///|
#export_name("strategyRemoteGatewayRetainedReceipts")
pub fn strategy_remote_gateway_retained_receipts() -> (String, String) -> (() -> Unit)? {
  @remote.gateway_retained_receipts()
}
