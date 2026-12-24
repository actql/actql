///|
pub fn[Response, Issue] classify_kintone_http_write(
  status : Double,
  projection : Result[Response, Issue],
) -> @io.WriteHttpObservation[Response, Issue] {
  @io.classify_write_http_projection(status == 200.0, projection)
}
