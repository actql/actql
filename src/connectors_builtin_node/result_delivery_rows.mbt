///|
#export_name("clientDriveResultDelivery")
pub fn client_drive_result_delivery(
  port : @publication_js.JsResultDeliveryIO,
) -> @js_async.Promise[@publication_js.JsResultDeliveryRowReply] {
  @publication_js.drive_result_delivery_js(port)
}

///|
#export_name("clientDriveAuthorizedResult")
pub fn client_drive_authorized_result(
  port : @publication_js.JsResultDeliveryIO,
) -> @js_async.Promise[@publication_js.JsResultDeliveryRowReply] {
  @publication_js.drive_authorized_result_js(port)
}

///|
#export_name("clientBindResultAccessClock")
pub fn client_bind_result_access_clock() -> (String, String?) -> Bool {
  @publication.bind_result_access_clock()
}
