///|
test "Effect apply checks exact selected route and failure policy" {
  let a = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(a, "request-1", 32).unwrap()
  let (halt_wire, _) = preview_apply_test_wire(scope, "halt")
  let halt = @publication.admit_effect_preview_identity(
    halt_wire, a, authoring, 8192, 256, 12,
  ).unwrap()
  let single = prepare_effect_apply_capability_observation(
    a,
    SingleSerial,
    PerItem,
    PerItemFailure,
    true,
    true,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_eq(effect_apply_capability_idempotency_mode(single), "unavailable")
  assert_eq(effect_apply_capability_reconciliation_mode(single), "manual")
  assert_true(
    check_effect_preview_apply_capabilities(halt, [single], 1, 1) is Ok(_),
  )
  let collection = prepare_effect_apply_capability_observation(
    a,
    CollectionContinue,
    PerItem,
    PerItemFailure,
    true,
    true,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(halt, [collection], 1, 1)
    is Err(UnsupportedPolicy(0)),
  )
  let (continue_wire, _) = preview_apply_test_wire(scope, "continue")
  let continued = @publication.admit_effect_preview_identity(
    continue_wire, a, authoring, 8192, 256, 12,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(continued, [collection], 1, 1)
    is Ok(_),
  )
  assert_true(
    check_effect_preview_apply_capabilities(continued, [], 1, 1)
    is Err(InventoryMismatch),
  )
  let foreign = prepare_effect_apply_capability_observation(
    preview_footprint_test_cid("b"),
    SingleSerial,
    PerItem,
    PerItemFailure,
    true,
    true,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(halt, [foreign], 1, 1)
    is Err(ForeignEvidence(0)),
  )
  let unknown = prepare_effect_apply_capability_observation(
    a,
    SingleSerial,
    PerItem,
    PerItemFailure,
    true,
    true,
    UnavailableIdempotency,
    NoReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(halt, [unknown], 1, 1)
    is Err(UnknownWithoutReconciliation(0)),
  )
  let batch_atomic = prepare_effect_apply_capability_observation(
    a,
    CollectionContinue,
    ProviderBatchAtomic,
    PerItemFailure,
    true,
    true,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(continued, [batch_atomic], 1, 1)
    is Err(UnsupportedPolicy(0)),
  )
  let no_row_identity = prepare_effect_apply_capability_observation(
    a,
    CollectionContinue,
    PerItem,
    PerItemFailure,
    false,
    true,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(continued, [no_row_identity], 1, 1)
    is Err(UnsupportedPolicy(0)),
  )
  let unordered = prepare_effect_apply_capability_observation(
    a,
    SingleSerial,
    PerItem,
    PerItemFailure,
    true,
    false,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(halt, [unordered], 1, 1)
    is Err(UnsupportedPolicy(0)),
  )
  let whole_request = prepare_effect_apply_capability_observation(
    a,
    CollectionContinue,
    PerItem,
    WholeRequestFailure,
    true,
    true,
    UnavailableIdempotency,
    ManualReconciliation,
  ).unwrap()
  assert_true(
    check_effect_preview_apply_capabilities(continued, [whole_request], 1, 1)
    is Err(UnsupportedPolicy(0)),
  )
  assert_true(
    prepare_effect_apply_capability_from_codes(a, 0, 0, 0, true, true, 3, 1)
    is Err(InvalidCode),
  )
  assert_true(
    check_effect_preview_apply_capabilities(halt, [single], 1, 0)
    is Err(InvalidLimits),
  )
}

///|
test "Effect commit admits an original Preview row only after the required approval" {
  for
    (basis, checkpoint, resolution) in [
      ("account_allow", "checkpoint", "resolution"),
      ("resumed", "", "resolution"),
      ("resumed", "checkpoint", ""),
    ] {
    let rejected : Result[String, EffectCommitRowIssue[String]] = admit_effect_commit_row(
      "update",
      () => "required",
      basis,
      checkpoint,
      resolution,
      () => abort("Preview row inspected before approval"),
    )
    assert_true(rejected is Err(ApprovalRequired))
  }
  let admissions = Ref(0)
  let admitted : Result[String, EffectCommitRowIssue[String]] = admit_effect_commit_row(
    "update",
    () => "required",
    "resumed",
    "checkpoint",
    "resolution",
    () => {
      admissions.val += 1
      Ok("original row")
    },
  )
  assert_true(admitted is Ok("original row"))
  assert_eq(admissions.val, 1)
  let refused : Result[String, EffectCommitRowIssue[String]] = admit_effect_commit_row(
    "update",
    () => "required",
    "resumed",
    "checkpoint",
    "resolution",
    () => Err("foreign row"),
  )
  assert_true(refused is Err(PreviewRejected("foreign row")))
  let command : Result[String, EffectCommitRowIssue[String]] = admit_effect_commit_row(
    "command",
    () => abort("Command read Mapping data"),
    "account_allow",
    "",
    "",
    () => Ok("original command"),
  )
  assert_true(command is Ok("original command"))
}

///|
test "Effect commit requires one original decision per connection and resource" {
  let members = [("primary", "rows"), ("second", "rows"), ("primary", "rows")]
  let primary : EffectCommitDecisionFacts = {
    connection: "primary",
    resource: "rows",
    action: "dispatch",
    boundary: "effect_commit",
    subject_cid: "preview",
    operation: "effect",
  }
  let second = { ..primary, connection: "second", }
  assert_true(
    effect_commit_decisions_admit(members, [second, primary], "preview"),
  )
  assert_false(effect_commit_decisions_admit(members, [primary], "preview"))
  assert_false(
    effect_commit_decisions_admit(members, [primary, primary], "preview"),
  )
  assert_false(
    effect_commit_decisions_admit(members, [primary, second], "foreign"),
  )
  assert_false(
    effect_commit_decisions_admit(
      members,
      [primary, { ..second, operation: "read", }],
      "preview",
    ),
  )
}
