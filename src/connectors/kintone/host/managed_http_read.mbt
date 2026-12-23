///|
pub fn require_kintone_http_read_status(status : Double) -> Bool {
  @io.accepted_credential_http_status(true, () => status, false)
}

///|
pub fn[Response, Issue] classify_kintone_http_write(
  status : Double,
  projection : Result[Response, Issue],
) -> @io.WriteHttpObservation[Response, Issue] {
  @io.classify_write_http_projection(
    require_kintone_http_read_status(status),
    projection,
  )
}
