///|
/// Admitted private continuation of the exact waiting Run. The adopted
/// read owner keeps this data before any review disclosure or decision.
pub struct ClientEffectSavedReviewReference {
  waiting : ClientEffectWaitingOriginal
  fields : @decode.ObjectView
  preview : @publication.EffectPreviewIdentity
  preview_original : @canonical.CanonicalValue
  preview_wire : String
  capture_cid : String
  unit_definition_cid : String?
  program_id : String?
}

///|
/// The exact authenticated private holdings and their admitted public Review.
pub struct ClientEffectSavedReviewConfirmation {
  reference : ClientEffectSavedReviewReference
  wire : String
  captured : String
}

///|
/// Restore authenticated continuation data from the selected waiting
/// Checkpoint. The caller funds the parser, both hashes and Preview decoder
/// in the same existing Read before passing the authenticated wire.
pub fn admit_client_effect_saved_review_reference(
  original : ClientEffectWaitingOriginal,
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectSavedReviewReference, ClientCheckpointJournalIssue] {
  guard wire.length() > 0 && wire.length() <= max_bytes else {
    return Err(InvalidMaterial)
  }
  let bytes = @utf8.encode(wire)
  let checkpoint = original.checkpoint.artifact.checkpoint
  guard bytes.length() <= max_bytes &&
    "sha256:" + @sha.hex(bytes) == checkpoint.continuation_state_cid &&
    @source.parse_json_bytes_preserving(bytes, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "version", "provider", "request_scope_cid", "authority_scope_cid", "request_id",
      "run_definition_wire", "invocation_wire", "result_manifest_wire", "computation_receipt_wire",
      "captured_run_cid", "preview_wire", "review_projection_cid", "authoring_context_cid",
      "unit_definition_cid", "program_id", "result_definition_wires", "result_artifact_wires",
      "result_derivation_wires", "result_ordering_wires", "result_retention_wires",
      "result_schema_wires", "result_codec_cids",
    ])
    is Ok(fields) else {
    return Err(InvalidMaterial)
  }
  let request = original.run.request
  let definition = original.run.definition
  let definition_cid = @publication.publication_contract_identity(definition)
  guard client_checkpoint_text(fields, "version") ==
    Some("actql-python-local-effect-review-reference/0.1") &&
    client_checkpoint_text(fields, "provider") ==
    Some("python-local-project-mock") &&
    client_checkpoint_text(fields, "request_scope_cid") ==
    Some(client_request_scope_cid(request)) &&
    client_checkpoint_text(fields, "authority_scope_cid") ==
    Some(client_request_authority_scope_cid(request)) &&
    client_checkpoint_text(fields, "request_id") ==
    Some(client_request_caller_id(request)) &&
    client_checkpoint_text(fields, "run_definition_wire") ==
    Some(@publication.publication_contract_json(definition)) &&
    client_checkpoint_text(fields, "authoring_context_cid") is Some(authoring) &&
    valid_client_request_cid(authoring) &&
    client_checkpoint_text(fields, "captured_run_cid") is Some(capture_cid) &&
    valid_client_request_cid(capture_cid) &&
    client_checkpoint_text(fields, "review_projection_cid") ==
    Some(checkpoint.review_projection_cid) &&
    client_checkpoint_text(fields, "preview_wire") is Some(preview_wire) &&
    @publication.admit_effect_preview_identity_with_original(
      preview_wire, definition_cid, authoring, max_bytes, max_nodes, max_depth,
    )
    is Ok((preview, preview_original)) &&
    @publication.effect_preview_semantic_identity(preview) ==
    checkpoint.required_artifact_cid else {
    return Err(InvalidMaterial)
  }
  let count = original.checkpoint.declared_results.length()
  for
    field in [
      "result_definition_wires", "result_artifact_wires", "result_derivation_wires",
      "result_ordering_wires", "result_retention_wires", "result_schema_wires", "result_codec_cids",
    ] {
    guard @decode.lookup(fields, field) is Some(cursor) &&
      @decode.array_length(cursor) == Some(count) else {
      return Err(InvalidMaterial)
    }
  }
  let unit_definition_cid = match @decode.field(fields, "unit_definition_cid") {
    Missing => None
    Present(value) =>
      match @decode.text(value) {
        Ok(cid) if valid_client_request_cid(cid) => Some(cid)
        _ => return Err(InvalidMaterial)
      }
    ExplicitNull => return Err(InvalidMaterial)
  }
  let program_id = match @decode.field(fields, "program_id") {
    Missing => None
    Present(value) =>
      match @decode.text(value) {
        Ok(name) if !name.is_empty() &&
          !name.contains("\u{0000}") &&
          @scalar.admit_utf8_length(name, 512) is Ok(_) => Some(name)
        _ => return Err(InvalidMaterial)
      }
    ExplicitNull => return Err(InvalidMaterial)
  }
  Ok({
    waiting: original,
    fields,
    preview,
    preview_original,
    preview_wire,
    capture_cid,
    unit_definition_cid,
    program_id,
  })
}

///|
/// Select the continuation and Review held by the exact waiting Checkpoint.
pub fn ClientEffectWaitingOriginal::review_opening(
  self : ClientEffectWaitingOriginal,
  binding : String,
) -> Result[(String, String), ClientCheckpointJournalIssue] {
  if self.run.publication_binding != Some(binding) {
    return Err(InvalidMaterial)
  }
  let checkpoint = self.checkpoint.artifact.checkpoint
  Ok((checkpoint.continuation_state_cid, checkpoint.review_projection_cid))
}

///|
fn effect_checkpoint_review_matches(
  artifact : @checkpoint.SealedCheckpoint,
  request : ClientRequestIdentity,
  review : @publication.RunEvidenceValue,
) -> Bool {
  let checkpoint = artifact.checkpoint
  @publication.run_evidence_value_identity(review) ==
  checkpoint.review_projection_cid &&
  @publication.effect_review_projection_matches(
    review,
    checkpoint.required_artifact_cid,
    client_request_authority_scope_cid(request),
    checkpoint.requirements.map(@checkpoint.checkpoint_requirement_token)[:],
  )
}

///|
/// Reuse the gate's admitted Review. Its storage name can locate the
/// original Checkpoint without enumerating pending runs.
pub fn ClientEffectCaptureOriginal::effect_checkpoint_review_body(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  review : @publication.RunEvidenceValue,
  maximum : Int32,
  fund : (Int32) -> Bool,
) -> Result[Bytes, ClientCheckpointJournalIssue] {
  guard effect_checkpoint_review_matches(artifact, self.request, review) else {
    return Err(InvalidMaterial)
  }
  client_checkpoint_review_body(artifact, review, maximum, fund)
}

///|
/// Fund the complete private frame. Check the locator before subtracting it
/// so even a negative Int32 limit cannot wrap into a positive allowance.
fn fund_checkpoint_review_body(
  prefix : String,
  wire : String,
  maximum : Int32,
  fund : (Int32) -> Bool,
) -> Bool {
  guard @scalar.admit_utf8_length(prefix, maximum) is Ok(locator) &&
    @scalar.admit_utf8_length(wire, maximum - locator) is Ok(body) else {
    return false
  }
  fund(locator + body)
}

///|
/// Prefix the already matched Review with its exact Checkpoint locator.
/// The prefix belongs to private custody and is not part of the Review.
pub fn client_checkpoint_review_body(
  artifact : @checkpoint.SealedCheckpoint,
  review : @publication.RunEvidenceValue,
  maximum : Int32,
  fund : (Int32) -> Bool,
) -> Result[Bytes, ClientCheckpointJournalIssue] {
  let wire = @publication.run_evidence_value_json(review)
  let prefix = artifact.checkpoint.checkpoint_id + "\n"
  guard fund_checkpoint_review_body(prefix, wire, maximum, fund) else {
    return Err(InvalidMaterial)
  }
  Ok(@utf8.encode(prefix + wire))
}

///|
pub fn client_checkpoint_review_parts(
  plaintext : Bytes,
) -> (String, BytesView)? {
  let delimiter = for index in 0..<plaintext.length().min(513) {
    if plaintext[index] == b'\n' {
      break Some(index)
    }
  } nobreak {
    None
  }
  guard delimiter is Some(split) && split > 0 else { return None }
  let checkpoint_id = @utf8.decode(plaintext[0:split]) catch {
    _ => return None
  }
  Some((checkpoint_id, plaintext[split + 1:]))
}

///|
/// Target Review evidence has the existing raw-wire SHA, unlike the sealed
/// Effect preview Review. The private Checkpoint locator prefix is identical.
pub fn client_effect_target_checkpoint_review_body(
  artifact : @checkpoint.SealedCheckpoint,
  wire : String,
  maximum : Int32,
  fund : (Int32) -> Bool,
) -> Result[Bytes, ClientCheckpointJournalIssue] {
  let prefix = artifact.checkpoint.checkpoint_id + "\n"
  guard artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    artifact.checkpoint.subject is @checkpoint.RunUnit(..) &&
    fund_checkpoint_review_body(prefix, wire, maximum, fund) &&
    @sha.text_hex(wire) is Ok(digest) &&
    "sha256:" + digest == artifact.checkpoint.review_projection_cid else {
    return Err(InvalidMaterial)
  }
  Ok(@utf8.encode(prefix + wire))
}

///|
fn admit_effect_checkpoint_review(
  artifact : @checkpoint.SealedCheckpoint,
  request : ClientRequestIdentity,
  wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[@publication.RunEvidenceValue, ClientCheckpointJournalIssue] {
  guard @publication.admit_run_evidence_value(
      "review_projection",
      wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(review) &&
    effect_checkpoint_review_matches(artifact, request, review) else {
    return Err(InvalidMaterial)
  }
  Ok(review)
}

///|
fn ClientEffectCheckpointOriginal::review_subject(
  self : Self,
) -> (@checkpoint.SealedCheckpoint, ClientRequestIdentity)? {
  match self {
    PendingEffect(original) =>
      Some((original.checkpoint.artifact, original.run.request))
    ClosedEffect(original) if original.checkpoint.resolution_cid is Some(_) =>
      Some((original.checkpoint.artifact, original.request))
    ClosedEffect(_) => None
  }
}

///|
/// The same read may disclose a still waiting Review or the original Review
/// of an answered Checkpoint. An expiry/cancellation has no Review to disclose.
pub fn ClientEffectCheckpointOriginal::confirm_review_original(
  self : Self,
  checkpoint_cid : String,
  wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[String, ClientCheckpointJournalIssue] {
  guard self.review_subject() is Some((artifact, request)) &&
    artifact.checkpoint_cid == checkpoint_cid else {
    return Err(InvalidMaterial)
  }
  if artifact.checkpoint.kind == @checkpoint.ReadAccess {
    let checkpoint = match self {
      PendingEffect(value) => value.checkpoint
      ClosedEffect(value) => value.checkpoint
    }
    guard checkpoint.target_review_matches(request, wire, limits) else {
      return Err(InvalidMaterial)
    }
    return Ok(artifact.checkpoint.review_projection_cid)
  }
  admit_effect_checkpoint_review(artifact, request, wire, limits).map(
    @publication.run_evidence_value_identity,
  )
}

///|
/// A public reader authenticates only the selected public holding. The
/// Checkpoint already binds the original Preview/Review identity. Opening
/// execution continuation, capture and private Preview is a separate use.
pub fn ClientEffectWaitingOriginal::confirm_public_review(
  self : ClientEffectWaitingOriginal,
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientCheckpointJournalIssue] {
  admit_effect_checkpoint_review(
    self.checkpoint.artifact,
    self.run.request,
    wire,
    { max_wire_bytes: max_bytes, max_nodes, max_depth, },
  ).map(_ => wire)
}

///|
/// The retained continuation already binds the admitted Preview to the
/// Checkpoint/Run. Select separate encrypted cells for the same Store.
pub fn ClientEffectSavedReviewReference::holding_coordinates(
  self : ClientEffectSavedReviewReference,
  authority : String,
  namespace_id : String,
  device : UInt64,
  inode : UInt64,
) -> Result[(String, String, String, String), ClientCheckpointJournalIssue] {
  guard client_publication_store_binding_body(
      namespace_id, authority, device, inode,
    )
    is Ok(binding) &&
    self.waiting.run.publication_binding == Some(binding) &&
    @publication.effect_computation_record_holding_cid(
      self.waiting.run.definition,
      authority,
    )
    is Some(capture_key) &&
    @publication.effect_preview_private_holding_cid(self.preview, authority)
    is Some(preview_key) else {
    return Err(InvalidMaterial)
  }
  Ok(
    (
      capture_key,
      self.capture_cid,
      preview_key,
      @publication.effect_preview_semantic_identity(self.preview),
    ),
  )
}

///|
/// Complete the exact authenticated cells before returning Review bytes.
/// Signature, resolution/claim and ordinary Result delivery are independent.
pub fn ClientEffectSavedReviewReference::confirm_review_original(
  self : ClientEffectSavedReviewReference,
  checkpoint : String,
  preview : String,
  capture : String,
  review : String,
  max_review_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectSavedReviewConfirmation, ClientCheckpointJournalIssue] {
  guard preview == self.preview_wire &&
    @scalar.admit_utf8_length(review, max_review_bytes) is Ok(_) &&
    @checkpoint.confirm_checkpoint_persisted(
      self.waiting.checkpoint.artifact,
      checkpoint,
    )
    is Ok(_) &&
    @publication.admit_publication_contract(
      "captured_run", capture, max_bytes, max_nodes, max_depth,
    )
    is Ok(captured) &&
    @publication.publication_contract_identity(captured) == self.capture_cid else {
    return Err(InvalidMaterial)
  }
  let request = self.waiting.run.request
  let checkpoint = self.waiting.checkpoint.artifact.checkpoint
  guard @publication.admit_effect_review_projection(
      self.preview,
      self.preview_wire,
      review,
      client_request_authority_scope_cid(request),
      ["effect_scope_approved"],
      client_local_effect_review_redaction_policy_cid(),
      max_review_bytes,
      max_nodes,
      max_depth,
      preview_limits=Some((max_bytes, max_nodes, max_depth)),
    )
    is Ok(admitted) &&
    @publication.run_evidence_value_identity(admitted) ==
    checkpoint.review_projection_cid else {
    return Err(InvalidMaterial)
  }
  Ok({ reference: self, wire: review, captured: capture, })
}

///|
/// Public Review bytes return only after the complete original confirmation.
pub fn ClientEffectSavedReviewReference::confirm_review(
  self : ClientEffectSavedReviewReference,
  checkpoint : String,
  preview : String,
  capture : String,
  review : String,
  max_review_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientCheckpointJournalIssue] {
  self
  .confirm_review_original(
    checkpoint, preview, capture, review, max_review_bytes, max_bytes, max_nodes,
    max_depth,
  )
  .map(original => original.wire)
}
