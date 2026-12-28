///|
#export_name("originalHttpDeadline")
pub fn original_http_deadline(
  now : Double,
  expires_at : Double,
  operation_timeout : Double,
  keyed : Bool,
) -> @http.OriginalHttpDeadline {
  @http.original_http_deadline(now, expires_at, operation_timeout, keyed)
}
