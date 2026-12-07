///|
pub fn Client::get_local_preparation(
  _self : Client,
  _url : String,
  _installation : @filesystem.PrivateFileProjection,
  _expires_at_milliseconds : Int64,
  request_target~ : @io.CredentialRequestTarget? = None,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  ignore(request_target)
  Err(UnsupportedTarget)
}
