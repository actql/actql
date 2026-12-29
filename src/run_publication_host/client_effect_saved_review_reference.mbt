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
