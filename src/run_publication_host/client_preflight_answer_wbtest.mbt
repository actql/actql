///|
/// Both kinds use the common invocation evidence and the actual subject.
/// Only the physical signature operation is stubbed in this protocol test.
fn checked_preflight_answer(
  artifact : @checkpoint.SealedCheckpoint,
  prepared_cid : String,
  context_cid : String,
  configuration_cid : String,
  reviewer : @checkpoint.ReviewerAuthority,
  approved : Bool,
  signed_scope : String,
) -> (@checkpoint.VerifiedResolution, String, String?, String) raise {
  let limits = client_checkpoint_journal_limits()
  let dates = artifact.checkpoint
  let signature = "A".repeat(86) + "=="
  let approval : Json = {
    "version": Json("actql-run-scope-approval/0.1"),
    "prepared_invocation_cid": Json(signed_scope),
    "review_projection_cid": Json(dates.review_projection_cid),
    "claim": Json("invocation_scope_approved"),
    "approver": Json(reviewer.reviewer_id),
    "approved_at": Json(dates.created_at),
    "expires_at": Json(dates.expires_at),
  }
  let fields : Map[String, Json] = {
    "version": Json("actql-checkpoint-resolution/0.1"),
    "resolution_id": Json("answer"),
    "checkpoint_id": Json(dates.checkpoint_id),
    "checkpoint_cid": Json(artifact.checkpoint_cid),
    "decision": Json(if approved { "approved" } else { "rejected" }),
    "actor": Json(reviewer.reviewer_id),
    "decided_at": Json(dates.created_at),
    "required_artifact_cid": Json(dates.required_artifact_cid),
    "review_projection_cid": Json(dates.review_projection_cid),
  }
  match artifact.checkpoint.subject {
    @checkpoint.RunUnit(run_id~, run_definition_cid~, ..) => {
      fields["run_id"] = Json(run_id)
      fields["run_definition_cid"] = Json(run_definition_cid)
    }
    @checkpoint.PrepareAttempt(prepare_attempt_id~) =>
      fields["prepare_attempt_id"] = Json(prepare_attempt_id)
  }
  let evidence = if approved {
    // A valid proof for a different scope must not authorize this read.
    let other = @checkpoint.seal_checkpoint(
      { ..artifact.checkpoint, required_artifact_cid: signed_scope, },
      limits,
    ).unwrap()
    let approval = @checkpoint.prepare_preflight_approval_proof(
      other,
      prepared_cid,
      approval.stringify(),
      limits,
    ).unwrap()
    let (wire, cid) = @checkpoint.seal_prepared_invocation_approval_proof(
      approval,
      reviewer.key_id,
      signature,
    ).unwrap()
    if signed_scope == dates.required_artifact_cid {
      fields["approval_evidence_cid"] = Json(cid)
      Some(wire)
    } else {
      // Keep the original envelope so that only the signed scope differs.
      guard @json.parse(wire) is Object(body) else { fail("missing envelope") }
      body["checkpoint_cid"] = Json(artifact.checkpoint_cid)
      let envelope = Json::object(body)
      fields["approval_evidence_cid"] = Json(
        client_effect_read_cid(envelope).unwrap(),
      )
      Some(
        @canonical.stringify_value(
          client_effect_read_value(envelope).unwrap(),
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ),
      )
    }
  } else {
    None
  }
  let proof = @checkpoint.prepare_resolution_proof(
    artifact,
    Json::object(fields).stringify(),
    limits,
  ).unwrap()
  let wire = @checkpoint.seal_prepared_resolution_proof(
    proof,
    reviewer.key_id,
    signature,
  ).unwrap()
  let authentication : @checkpoint.HostAuthentication = {
    key_id: reviewer.key_id,
    reviewer_id: reviewer.reviewer_id,
    expected_authority_scope_cid: context_cid,
    authority_context_cid: context_cid,
    policy_cid: configuration_cid,
    proof_preimage: proof.preimage(),
  }
  let admitted = @checkpoint.admit_checkpoint_resolution(
    artifact,
    wire,
    evidence,
    authentication,
    [reviewer],
    dates.created_at,
    limits,
  ).unwrap()
  assert_eq(
    admitted.matches_preflight_scope(artifact, dates.required_artifact_cid),
    !approved || signed_scope == dates.required_artifact_cid,
  )
  let verified = @checkpoint.seal_verified_resolution(
    admitted, "host-key", signature, limits,
  ).unwrap()
  assert_true(
    @checkpoint.admit_attested_effect_resolution(
      artifact,
      verified.wire,
      authentication,
      [reviewer],
      limits,
    )
    is Err(ResolutionInvalidField("kind")),
  )
  let restored = @checkpoint.admit_attested_effect_resolution(
    artifact,
    verified.wire,
    authentication,
    [reviewer],
    limits,
    preflight_scope=Some(dates.required_artifact_cid),
  )
  if approved && signed_scope != dates.required_artifact_cid {
    assert_true(restored is Err(EvidenceMismatch("prepared_invocation_cid")))
  } else {
    assert_eq(restored.unwrap().resolution.wire, verified.wire)
  }
  (verified, wire, evidence, signature)
}
