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
/// Authenticate the original ReadAccess Review and frame it for the same
/// private Checkpoint custody used by an Effect preview.
pub fn client_effect_read_checkpoint_review_body(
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
/// Authenticate the original ReadAccess question in the same wire profile
/// that issued it, further bounded by the current reader's limits.
fn authenticate_effect_read_review_scope(
  request : ClientRequestIdentity,
  artifact : @checkpoint.SealedCheckpoint,
  authorization : ClientEffectCheckpointAuthorization,
  wire : String,
  reader : @checkpoint.WireLimits,
) -> @canonical.CanonicalValue? {
  let checkpoint = artifact.checkpoint
  let issued = client_checkpoint_journal_limits()
  let bytes = reader.max_wire_bytes.min(issued.max_wire_bytes)
  let nodes = reader.max_nodes.min(issued.max_nodes)
  let depth = reader.max_depth.min(issued.max_depth)
  let context = client_request_authority_scope_cid(request)
  guard bytes > 0 &&
    nodes > 0 &&
    depth > 0 &&
    checkpoint.subject is @checkpoint.RunUnit(unit_id~, run_definition_cid~, ..) &&
    authorization.decision_subject_cid == checkpoint.required_artifact_cid &&
    authorization.requested_claims == checkpoint.requirements &&
    @scalar.admit_utf8_length(wire, bytes) is Ok(_) &&
    @sha.text_hex(wire) is Ok(digest) &&
    checkpoint.review_projection_cid == "sha256:" + digest &&
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
    })
    is Ok(parsed) else {
    return None
  }
  try {
    let review = @canonical.from_source(
      parsed,
      nodes,
      depth,
      bytes,
      data_keys=true,
    )
    guard @canonical.object_field_count(review) == Some(3) &&
      @canonical.object_field(review, "configuration_cid")
      is Some(String(configuration)) &&
      authorization.configuration_cid == Some(configuration) &&
      @canonical.object_field(review, "context_cid")
      is Some(String(review_context)) &&
      review_context == context &&
      @canonical.object_field(review, "scope") is Some(scope) &&
      @canonical.object_field(scope, "run_definition_cid")
      is Some(String(scope_definition)) &&
      scope_definition == run_definition_cid &&
      @canonical.object_field(scope, "unit_id") is Some(String(scope_unit)) &&
      scope_unit == unit_id &&
      @canonical.object_field(scope, "authority_scope_cid")
      is Some(String(scope_context)) &&
      scope_context == context &&
      @canonical.cid_value(scope, bytes, nodes, depth) ==
      checkpoint.required_artifact_cid else {
      return None
    }
    Some(scope)
  } catch {
    _ => None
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
    let confirmed = if source_read_identity_matches(artifact) {
      checkpoint.effect_authorization is Some(authorization) &&
      checkpoint.binding.authorization_context_cid ==
      client_request_authority_scope_cid(request) &&
      admit_client_effect_source_read_scope(
        request, artifact, authorization, wire, limits,
      )
      is Some(_)
    } else {
      checkpoint.target_review_matches(request, wire, limits)
    }
    guard confirmed else { return Err(InvalidMaterial) }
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
