///|
// Shared canonical record writer for the existing credential use Owner. The
// caller supplies its closed domain; Remote's historical preimage is unchanged.
fn credential_use_record_body(
  grant_cid : String,
  use_id : String,
  use_ordinal : Int32,
  version : String,
) -> Result[String, RemoteCredentialIssue] {
  let writer = @encode.writer(4096, 12, 2) catch {
    _ => return Err(InvalidCredentialGrant)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "grant_cid")
    @encode.string_value(writer, grant_cid)
    @encode.key(writer, "use_id")
    @encode.string_value(writer, use_id)
    @encode.key(writer, "use_ordinal")
    @encode.number_value(writer, use_ordinal.to_double())
    @encode.key(writer, "version")
    @encode.string_value(writer, version)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(InvalidCredentialGrant)
  }
}

///|
fn credential_use_record_object(
  node : @source.Node,
) -> @decode.ObjectView raise RemoteCredentialDecodeStop {
  let cursor = credential_decoded(
    @decode.admit(node, {
      max_nodes: 12,
      max_depth: 2,
      max_string_bytes: 4096,
      max_total_string_bytes: 4096,
    }),
  )
  credential_decoded(
    @decode.closed_object(cursor, [
      "grant_cid", "use_id", "use_ordinal", "version",
    ]),
  )
}

///|
fn credential_use_issuance_current(
  use_id : String,
  now_ms : Int64,
  expires_ms : Int64,
  used_count : Int32,
  max_uses : Int32,
  revoked : Bool,
) -> Bool {
  bounded_text(use_id, 256) &&
  now_ms >= 0L &&
  now_ms < expires_ms &&
  used_count >= 0 &&
  used_count < max_uses &&
  !revoked
}
