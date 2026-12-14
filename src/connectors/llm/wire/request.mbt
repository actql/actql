///|
// The existing checked generation options supply an Int64. Preserve its
// JSON-safe range without narrowing the value to a machine Int.
fn output_token_limit(count : Int64) -> Json raise @encode.EncodeFailure {
  if count <= 0L || count > 9007199254740991L {
    raise @encode.InvalidNumber
  }
  Json::number(count.to_double())
}
