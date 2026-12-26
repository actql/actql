///|
fn unsigned_preflight(prepared : String, review : String) -> String {
  wire_of(
    canonical_of(
      Json::object({
        "version": Json::string("actql-run-scope-approval/0.1"),
        "prepared_invocation_cid": Json::string(prepared),
        "review_projection_cid": Json::string(review),
        "claim": Json::string("invocation_scope_approved"),
        "approver": Json::string("alice"),
        "approved_at": Json::string("2026-09-25T11:00:00.000Z"),
        "expires_at": Json::string("2026-09-26T10:00:00.000Z"),
      }),
      limits(),
    ).unwrap(),
    limits(),
  ).unwrap()
}

///|
test "preflight approval binds the original invocation separately from each read scope" {
  let start = sealed_of(run_scope_request())
  let read = sealed_of({
    ..run_scope_request(),
    subject: effect_request().subject,
    kind: ReadAccess,
    required_artifact_cid: cid("8"),
    review_projection_cid: cid("9"),
  })
  let prepared = start.checkpoint.required_artifact_cid
  for checkpoint in [start, read] {
    let review = checkpoint.checkpoint.review_projection_cid
    let signed_scope = checkpoint.checkpoint.required_artifact_cid
    let unsigned = unsigned_preflight(signed_scope, review)
    let proof = prepare_preflight_approval_proof(
      checkpoint,
      prepared,
      unsigned,
      limits(),
    ).unwrap()
    assert_eq(
      proof.signing_target(),
      (prepared, checkpoint.checkpoint.required_artifact_cid),
    )
    let candidate = @document.prepare_answer_candidate(
      answer_binding_summary(checkpoint),
      "approved",
      "reviewer-key",
      "alice",
      Some(cid("5")),
      "2026-09-25T11:00:00.000Z",
      document_limits(limits()),
    ).unwrap()
    assert_eq(
      @document.answer_candidate_approval_preimage(candidate),
      Some(proof.preimage()),
    )
    assert_eq(proof.preimage(), canonical_cid(unsigned))
    let (wire, identity) = seal_prepared_invocation_approval_proof(
      proof, "reviewer-key", proof_preparation_encoding_signature,
    ).unwrap()
    // Independent SHA-256 of the canonical unsigned review for each scope.
    assert_eq(
      proof.preimage(),
      if checkpoint == start {
        "sha256:cc7491563f0b95aa5de9647e9d5cba0326992e6291fefe8ea8e0753a78dd3a23"
      } else {
        "sha256:e63adb6af57399d0b53d414543e55b816bfe78c09d49074809d0e76226e6239b"
      },
    )
    assert_eq(canonical_cid(wire), identity)
    let resolution = with_self_cid(
      resolution_fields_for(checkpoint, "approved", Some(identity)),
      "resolution_cid",
    )
    let verified = seal_verified_resolution(
      admit(checkpoint, resolution, Some(wire)).unwrap(),
      "host-key",
      "aG9zdA==",
      limits(),
    ).unwrap()
    let approval = resumed_approval(verified.wire, limits()).unwrap()
    assert_eq(approval.prepared_invocation_cid, Some(signed_scope))
    assert_true(resumed_approval_current(approval, "2026-09-26T09:59:59.999Z"))
    assert_false(resumed_approval_current(approval, "2026-09-26T10:00:00.000Z"))
    assert_true(
      prepare_preflight_approval_proof(
        checkpoint,
        prepared,
        unsigned_preflight(cid("1"), review),
        limits(),
      )
      is Err(EvidenceMismatch("prepared_invocation_cid")),
    )
    assert_true(
      prepare_preflight_approval_proof(
        checkpoint,
        prepared,
        unsigned_preflight(signed_scope, cid("2")),
        limits(),
      )
      is Err(EvidenceMismatch("review_projection_cid")),
    )
  }
  assert_true(
    prepare_preflight_approval_proof(
      start,
      cid("1"),
      unsigned_preflight(cid("1"), start.checkpoint.review_projection_cid),
      limits(),
    )
    is Err(EvidenceMismatch("prepared_invocation_cid")),
  )
  assert_true(
    prepare_preflight_approval_proof(
      sealed_of(effect_request()),
      prepared,
      unsigned_preflight(prepared, cid("4")),
      limits(),
    )
    is Err(EvidenceMismatch("checkpoint_kind")),
  )
}
