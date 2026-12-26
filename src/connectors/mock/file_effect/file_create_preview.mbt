///|
/// Compose the approved row data and its physical request commitment.
fn file_create_preview_row(
  after : Json,
  correlation : Json,
  identity : @installed_effect.InstalledFileEffectCreateIdentity,
  pending : String,
  limits : @checkpoint.WireLimits,
) -> Result[@installed_effect.InstalledFileEffectCreatePreview, Unit] {
  guard correlation is Object(target) &&
    target.length() == 2 &&
    target.get("content_cid") is Some(String(content)) &&
    target.get("occurrence") is Some(Number(ordinal, ..)) &&
    ordinal >= 0.0 &&
    ordinal <= 2147483647.0 &&
    ordinal == ordinal.to_int().to_double() &&
    after is Object(fields) &&
    fields.length() == 2 &&
    fields.get("state") is Some(String("present")) &&
    fields.get("value") is Some(Object(_) as value) else {
    return Err(())
  }
  guard @publication.effect_file_create_storage_key(
      identity.run_definition_cid,
      identity.installation_cid,
      identity.effect_identity_cid,
      content,
      ordinal.to_int(),
    )
    is Ok(key) else {
    return Err(())
  }
  let payload = @canonical.from_json(
    value,
    limits.max_nodes,
    limits.max_depth,
    limits.max_wire_bytes,
    data_keys=true,
  ) catch {
    _ => return Err(())
  }
  guard file_insert_request_wire(
      identity.installation_cid,
      identity.mapping_cid,
      key,
      payload,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      ordered_target=None,
    )
    is Ok(request) &&
    @sha.text_hex(request) is Ok(digest) else {
    return Err(())
  }
  Ok({
    change: {
      "target_row_identity": correlation,
      "target_guard": { "state": "not_applicable" },
      "before": { "state": "absent" },
      "after": after,
      "intended_changes": after,
      "row_preview_cid": Json::string(pending),
      "row_idempotency_key": Json::string(pending),
    },
    request_cid: "sha256:" + digest,
    storage_key: key,
  })
}
