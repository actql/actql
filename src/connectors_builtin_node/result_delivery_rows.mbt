///|
#export_name("clientDriveResultDelivery")
pub fn client_drive_result_delivery(
  port : @publication_js.JsResultDeliveryIO,
) -> @js_async.Promise[@publication_js.JsResultDeliveryRowReply] {
  @publication_js.drive_result_delivery_js(port)
}

///|
#export_name("clientBindResultAccessClock")
pub fn client_bind_result_access_clock(
  initial : String,
  not_before : (String, String) -> Bool,
) -> (String, String?) -> Bool {
  @publication_host.client_result_access_clock(initial, not_before)
}
