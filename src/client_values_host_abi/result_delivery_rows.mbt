///|
#export_name("clientDriveResultDelivery")
pub fn client_drive_result_delivery(
  port : @publication_js.JsResultDeliveryIO,
) -> @js_async.Promise[@publication_js.JsResultDeliveryRowReply] {
  @publication_js.drive_result_delivery_js(port)
}
