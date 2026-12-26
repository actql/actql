///|
test "only the common signed mutation envelope lends its saved row" {
  let wire =
    #|{"version":"fixture-record-recovery/0.1","binding":{"siteBindingCid":"site"},"member":{"effectId":"Update","memberIndex":0,"kind":"update","resource":"Account","mappingRef":"mapping:fixture","mappingCid":"mapping"},"requests":[{"request":"dispatch/physical-request","target":"original-target"},"other-dispatch/other-request"]}
  let recovery : @installed_effect.InstalledEffectMutationRecovery = {
    site_binding_version: "fixture-effect-binding/0.1",
    generation_version: "fixture-effect-generation/0.1",
    envelope_version: "fixture-record-recovery/0.1",
    kind: "fixture-record-requests",
    binding_fields: Map([]),
    writes: [],
  }
  let input : NativeRegisteredEffectRecoveryRead = {
    selected_effect: {
      member_index: 0,
      member_cid: "member",
      invocation_cid: "invocation",
      effect_id: "Update",
      kind: "update",
      binding_cid: "site",
      capability_cid: "capability",
      target: "connector://fixture/Account",
      mapping: "mapping:fixture",
      mapping_cid: "mapping",
    },
    recovery: {
      kind: recovery.kind,
      observation_cid: "sha256:" + @sha.text_hex(wire).unwrap(),
      wire,
    },
    rows: [
      {
        source_index: 1,
        dispatch_key_cid: "other-dispatch",
        guard_version_cid: None,
      },
      {
        source_index: 0,
        dispatch_key_cid: "dispatch",
        guard_version_cid: None,
      },
    ],
    after_value_wire: _ => None,
    after_value: _ => None,
    preview_wire: "",
    wire_limits: native_checkpoint_limits(),
    checked_preview: () => None,
    bind_profile: _ => Err(CustodyLost),
    current: () => true,
    reserve: (_, _) => false,
  }
  let requests = registered_mutation_saved_requests(
    recovery,
    "Account",
    input,
    (_, _) => true,
  ).unwrap()
  assert_eq(
    @decode.element_at(requests, input.rows[1].source_index).bind(
      installed_mutation_recovery_row,
    ),
    Some(("dispatch/physical-request", Some("original-target"))),
  )
  assert_eq(
    @decode.element_at(requests, input.rows[0].source_index).bind(
      installed_mutation_recovery_row,
    ),
    Some(("other-dispatch/other-request", None)),
  )
  let second = { ..input.selected_effect, member_index: 1, }
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..input, selected_effect: second, },
      (_, _) => true,
    )
    is Err(CustodyLost),
  )
  let second_wire = wire.replace(
    old="\"memberIndex\":0",
    new="\"memberIndex\":1",
  )
  let second_input = {
    ..input,
    selected_effect: second,
    recovery: {
      ..input.recovery,
      wire: second_wire,
      observation_cid: "sha256:" + @sha.text_hex(second_wire).unwrap(),
    },
  }
  assert_true(
    registered_mutation_saved_requests(recovery, "Account", second_input, (_, _) => {
      true
    })
    is Ok(_),
  )
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..second_input, selected_effect: input.selected_effect, },
      (_, _) => true,
    )
    is Err(CustodyLost),
  )
  let foreign = { ..input.selected_effect, binding_cid: "foreign-site", }
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..input, selected_effect: foreign, },
      (_, _) => true,
    )
    is Err(CustodyLost),
  )
  let old = { ..input.recovery, kind: "obsolete-record-catalog", }
  let spent = Ref(false)
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..input, recovery: old, },
      (_, _) => {
        spent.val = true
        false
      },
    )
    is Err(CustodyLost),
  )
  assert_false(spent.val)
  let tampered = {
    ..input.recovery,
    wire: wire.replace(old="physical-request", new="different-request"),
  }
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..input, recovery: tampered, },
      (_, _) => true,
    )
    is Err(CustodyLost),
  )
}

///|
test "a prepared mutation lends only its original physical request" {
  let (request, operation) = portable_saved_effect_http_request(
    "https://fixture.example",
    {
      operation: "fixture:update",
      verb: Post,
      path: "/records",
      headers: [("accept", "application/json")],
      response_headers: [],
      body: b"{}",
      max_request_bytes: 16,
      max_response_bytes: 32,
    },
  ).unwrap()
  let prepared : NativeRegisteredEffectHttpRow = {
    authority: "issuer",
    registration: "fixture",
    connection: "fixture-connection",
    revision: "fixture/0.1",
    resource: "records",
    request_cid: "request",
    dispatch_key_cid: "dispatch",
    original_membership_cid: "member",
    profile_selection: None,
    request,
    operation,
    response_bytes: 32,
  }
  assert_true(
    { ..prepared, profile_selection: None, }.matches_prepared_mutation(prepared),
  )
  assert_false(
    { ..prepared, request: { ..request, body: "{\"different\":1}", }, }.matches_prepared_mutation(
      prepared,
    ),
  )
  assert_false(
    {
      ..prepared,
      operation: { ..operation, credential: SecretFile("foreign-token"), },
    }.matches_prepared_mutation(prepared),
  )
  assert_false(
    { ..prepared, original_membership_cid: "foreign-member", }.matches_prepared_mutation(
      prepared,
    ),
  )
  assert_false(
    { ..prepared, dispatch_key_cid: "foreign-dispatch", }.matches_prepared_mutation(
      prepared,
    ),
  )
}
