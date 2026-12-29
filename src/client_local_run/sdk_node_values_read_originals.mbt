///|
/// The Node read profile retains its original authorization preimage order
/// and independent named-read clock. Store custody and latest Account
/// evaluation still come from this authorized public operation.
fn node_values_sdk_read_hash(wire : String) -> (String, String) {
  (wire, "sha256:" + @sha.hex(@utf8.encode(wire)))
}

///|
fn node_values_sdk_read_authorization_wire(
  attempt_id : String,
) -> Result[String, LocalSDKReadOriginalsIssue] {
  try {
    let writer = @encode.writer(16384, 8, 3)
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-local-read/0.1")
    @encode.key(writer, "attemptId")
    @encode.string_value(writer, attempt_id)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(Codec(CapacityExceeded))
    _ => Err(Codec(Encoding))
  }
}

///|
fn node_values_sdk_read_ceiling() -> (String, String) {
  node_values_sdk_read_hash("{\"version\":\"actql-local-read-ceiling/0.1\"}")
}

///|
fn node_values_sdk_read_preimages(
  attempt_id : String,
) -> Result[
  ((String, String), (String, String), (String, String)),
  LocalSDKReadOriginalsIssue,
] {
  node_values_sdk_read_authorization_wire(attempt_id).map(wire => {
    (
      node_values_sdk_read_hash(wire),
      node_values_sdk_read_ceiling(),
      node_values_sdk_read_hash("{\"version\":\"actql-local-egress/0.1\"}"),
    )
  })
}
