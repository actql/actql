///|
pub(all) enum ClientEffectResponseProtocol {
  HttpOriginal(String, Int32)
  FileOriginal(@publication.EffectFileOperationReceipt)
}

///|
pub const CLIENT_EFFECT_SAVED_RESPONSE_BYTES : Int32 = 1048576

///|
pub fn client_effect_receipt_wire_limits() -> @checkpoint.WireLimits {
  { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, }
}

///|
/// The original HTTP metadata starts with its CID; a file receipt is an object.
pub fn admit_client_effect_response_protocol(
  metadata : Bytes,
  body : Bytes,
  dispatch_cid : String,
  max_response_bytes : Int32,
  receipt_limits : @checkpoint.WireLimits,
) -> ClientEffectResponseProtocol? {
  if !metadata.is_empty() && metadata[0] == 123 {
    let wire = @utf8.decode(metadata) catch { _ => return None }
    return match
      @publication.admit_saved_effect_file_operation_receipt(
        wire,
        body,
        max_response_bytes,
        receipt_limits.max_wire_bytes,
        receipt_limits.max_nodes,
        receipt_limits.max_depth,
      ) {
      Ok(saved) if saved.operation.dispatch_entry_cid == dispatch_cid =>
        Some(FileOriginal(saved))
      _ => None
    }
  }
  @effect.effect_response_record_fields(
    metadata,
    body,
    max_response_bytes.to_int64(),
  ).map(fields => HttpOriginal(fields.0, fields.1))
}

///|
pub fn ClientEffectResponseProtocol::matches_original_dispatch(
  self : Self,
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord?,
  dispatch : @effect.EffectLedgerEntry,
) -> Bool {
  match self {
    HttpOriginal(_, _) => true
    FileOriginal(saved) =>
      checkpoint is Some(checkpoint) &&
      saved.operation.effect_preview_cid ==
      checkpoint.artifact.checkpoint.required_artifact_cid &&
      saved.operation.dispatch_entry_cid == dispatch.cid &&
      saved.operation.canonical_request_cid == dispatch.canonical_request_cid &&
      saved.operation.authorization_context_cid ==
      client_request_authority_scope_cid(request) &&
      Some(saved.operation.resolution_cid) == checkpoint.resolution_cid
  }
}

///|
pub fn admit_client_effect_outcome_receipt(
  entry : @effect.EffectLedgerEntry,
  body : Bytes,
  limits : @checkpoint.WireLimits,
) -> @publication.PublicationContract? {
  let wire = @utf8.decode(body) catch { _ => return None }
  let terminal = match entry.state {
    @effect.Applied => "applied"
    @effect.Accepted => "accepted"
    @effect.Failed => "failed"
    _ => return None
  }
  match
    @publication.admit_publication_contract(
      "effect_row_outcome_receipt",
      wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(receipt) if Some(@publication.publication_contract_identity(receipt)) ==
      entry.outcome_receipt_cid &&
      @publication.effect_row_outcome_receipt_terminal_state(receipt) ==
      Some(terminal) => Some(receipt)
    _ => None
  }
}
