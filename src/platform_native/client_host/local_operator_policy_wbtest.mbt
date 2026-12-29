///|
test "CLI selection and SDK adoption bind the same operator policy and exact delegated Effect" {
  let (path, root_opening, custody) = product_staging_test_roots(
    name="operator-policy",
  )
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let crypto = epoch_test_crypto()
  let cid = "sha256:" + "a".repeat(64)
  let policy = decision => {
    @utf8.encode(
      "{\"version\":\"actql-host/0.1\",\"effect_policy\":{\"decision\":\"" +
      decision +
      "\",\"policy_contract_cid\":\"" +
      cid +
      "\"}}",
    )
  }
  let body = policy("allow")
  let generation = local_adoption_write(root, "host.json", body)
    |> operator_fixture_ok("operator policy")
  let capture = prepare_local_operator_host_capture(
      path,
      [],
      "host.json",
      false,
      root_opening,
    )
    |> operator_fixture_ok("operator capture")
  let original = capture.open() |> operator_fixture_ok("operator open")
  let selected = select_native_local_configuration(
      root,
      "account.json",
      ["host.json"],
      None,
      crypto,
      operator_host=Some(original),
    )
    |> operator_fixture_ok("SDK selection")
  assert_eq(selected.files[0].generation, generation)
  assert_eq(selected.files[0].body, body)
  let admitted = original.operator_policy()
    |> operator_fixture_ok("CLI selection")
  let account = @authorization.admit_account_configuration_json(
    @authorization.local_mock_account_configuration({
      account_id: "operator-account",
      principal: "operator",
      control_connection: "local-host",
      sources: [("target", "records")],
      model_tasks: [],
      request_target: None,
      update_target: Some(("target", "records")),
      signing_key_resource: None,
    }).unwrap(),
  ).unwrap()
  let tuple : @authorization.AccessTuple = {
    principal: "operator",
    connection: "target",
    resource: "records",
    operation: "effect",
  }
  let preview = "sha256:" + "4".repeat(64)
  let context = "sha256:" + "5".repeat(64)
  let delegated_action = operator_effect_answer(
    admitted.effect,
    account,
    tuple,
    preview,
    context,
  )
  assert_true(
    @authorization.bind_dispatch_authorization(
      account,
      tuple,
      EffectCommit,
      preview,
      context,
      delegated_action~,
    )
    is Ok(_),
  )
  assert_true(
    @authorization.bind_dispatch_authorization(
      account,
      tuple,
      EffectCommit,
      cid,
      context,
      delegated_action~,
    )
    is Err(ForeignDecision),
  )
  assert_true(
    @authorization.bind_dispatch_authorization(
      account,
      { ..tuple, operation: "write", },
      EffectCommit,
      preview,
      context,
      delegated_action~,
    )
    is Err(Denied),
  )
  for decision in ["review", "deny"] {
    let other = native_operator_policy(policy(decision))
      |> operator_fixture_ok("other policy")
    assert_true(
      operator_effect_answer(other.effect, account, tuple, preview, context)
      is None,
    )
  }
  assert_true(native_operator_policy(policy("unexpected")) is Err(_))
  capture.close() |> operator_fixture_ok("close")
  root.close().unwrap()
  crypto.close_checked().unwrap()
}

///|
test "operator Account reference must match the adopted bytes and stay current" {
  let (path, root_opening, custody) = product_staging_test_roots(
    name="operator-account",
  )
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let wire = b"{\"version\":\"actql-host/0.1\",\"account_config\":\"./accounts.json\"}"
  let body = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"original\",\"entries\":[]}"
  local_adoption_write(root, "host.json", wire)
  |> operator_fixture_ok("operator policy")
  |> ignore
  let capture = prepare_local_operator_host_capture(
      path,
      [],
      "host.json",
      false,
      root_opening,
    )
    |> operator_fixture_ok("operator capture")
  let original = capture.open() |> operator_fixture_ok("operator open")
  assert_true(original.bind_operator_account(body, None) is Err(_))
  let generation = local_adoption_write(root, "accounts.json", body)
    |> operator_fixture_ok("account")
  let other = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"replaced\",\"entries\":[]}"
  assert_true(
    original.bind_operator_account(other, None) is Err(ForeignAccount),
  )
  let selected = original.bind_operator_account(body, None)
    |> operator_fixture_ok("bound")
  assert_true(selected.check_current() is Ok(_))
  root.reclaim_generation("accounts.json", generation).unwrap()
  assert_true(selected.check_current() is Err(SourceChanged))
  capture.close() |> operator_fixture_ok("close")
  root.close().unwrap()
}

///|
test "a Host signer name selects only its registered principal key and Checkpoint kind" {
  let body = b"{\"version\":\"actql-host/0.1\",\"signers\":{\"operator-a\":{\"principal\":\"owner\",\"key_id\":\"registered\",\"private_key\":\"./private.pem\",\"public_key\":\"./public.pem\",\"checkpoint_kinds\":[\"model_invocation\"]}}}"
  assert_true(native_operator_policy(body) is Ok(_))
  let config = admit_native_local_public_host_configuration(body)
    |> operator_fixture_ok("host signers")
  let name = Some("operator-a")
  assert_true(
    operator_signer_selection(
      config,
      name,
      "owner",
      "registered",
      ModelInvocation,
    )
    is Some(_),
  )
  assert_true(
    operator_signer_selection(
      config,
      None,
      "owner",
      "registered",
      ModelInvocation,
    )
    is Some(_),
  )
  assert_true(
    operator_signer_selection(
      config,
      Some("unknown"),
      "owner",
      "registered",
      ModelInvocation,
    )
    is None,
  )
  assert_true(
    operator_signer_selection(
      config,
      name,
      "other",
      "registered",
      ModelInvocation,
    )
    is None,
  )
  assert_true(
    operator_signer_selection(config, name, "owner", "foreign", ModelInvocation)
    is None,
  )
  assert_true(
    operator_signer_selection(config, name, "owner", "registered", EffectSet)
    is None,
  )
  assert_true(
    operator_signer_selection(config, name, "owner", "registered", RunScope)
    is None,
  )
  assert_false(initial_reviewer_host_configuration(body))
}

///|
test "Run policy only answers the original delegated preparation in its active scope" {
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[{"entry_id":"values","outcome":"delegate","exclusions":[],"principal":{"all":true},"connection":{"any_of":["local"]},"resource":{"any_of":["source-free-values"]},"operation":{"any_of":["write"]}}]}
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let tuple : @authorization.AccessTuple = {
    principal: "owner",
    connection: "local",
    resource: "source-free-values",
    operation: "write",
  }
  let policy =
    #|{"version":"actql-host/0.1","run_policy":{"principal":"owner","namespace":"local","decision":"allow","expires_at":"2027-01-01T00:00:00.000Z","policy_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}
  let intent = "sha256:" + "b".repeat(64)
  let scope = "sha256:" + "c".repeat(64)
  let expires = @values.timestamp_epoch_milliseconds("2027-01-01T00:00:00.000Z").unwrap()
  let decide = (
    decision : String,
    principal : String,
    namespace_id : String,
    at : Int64,
  ) => {
    let body = @utf8.encode(policy.replace(old="allow", new=decision))
    guard native_operator_policy(body) is Ok({ run: Some(run), .. }) &&
      @authorization.evaluate_account(account, { ..tuple, principal, })
      is Delegate(matched) else {
      abort("invalid fixture")
    }
    run.decide(
      matched,
      account.configuration_cid(),
      namespace_id,
      intent,
      scope,
      at,
    )
  }
  assert_true(decide("allow", "owner", "local", expires - 1L) is PermitRun)
  assert_true(decide("allow", "owner", "local", expires) is RejectRun)
  assert_true(decide("allow", "other", "local", expires - 1L) is RejectRun)
  assert_true(decide("allow", "owner", "foreign", expires - 1L) is RejectRun)
  assert_true(decide("review", "owner", "local", expires - 1L) is ReviewRun)
  assert_true(decide("deny", "owner", "local", expires - 1L) is RejectRun)
  assert_true(
    @authorization.evaluate_account(account, { ..tuple, operation: "submit", })
    is Deny(_),
  )
}

///|
test "CLI names and SDK proofs require the same adopted reviewer, kind and public file" {
  let (path, root_opening, custody) = product_staging_test_roots(
    name="operator-signer",
  )
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let config = admit_native_local_public_host_configuration(
      b"{\"version\":\"actql-host/0.1\",\"signers\":{\"release\":{\"principal\":\"owner\",\"key_id\":\"review\",\"private_key\":\"./private.pem\",\"public_key\":\"./public.pem\",\"checkpoint_kinds\":[\"effect_set\",\"read_access\"]}}}",
    )
    |> operator_fixture_ok("registered effect reviewer")
  let generation = local_adoption_write(
      root, "public.pem", b"review public key",
    )
    |> operator_fixture_ok("reviewer key")
  for name in [Some("release"), None] {
    for kind in [@checkpoint.EffectSet, @checkpoint.ReadAccess] {
      let selected = (principal, key, pem) => {
        operator_answer_selection(config, root, name, principal, key, pem, kind)
      }
      assert_true(selected("owner", "review", "review public key") is Some(_))
      assert_true(selected("other", "review", "review public key") is None)
      assert_true(selected("owner", "other", "review public key") is None)
      assert_true(selected("owner", "review", "foreign public key") is None)
    }
    assert_true(
      operator_answer_selection(
        config,
        root,
        name,
        "owner",
        "review",
        "review public key",
        RunScope,
      )
      is None,
    )
  }
  assert_true(
    operator_answer_selection(
      config,
      root,
      Some("unknown"),
      "owner",
      "review",
      "review public key",
      EffectSet,
    )
    is None,
  )
  root.reclaim_generation("public.pem", generation).unwrap()
  assert_true(
    operator_answer_selection(
      config,
      root,
      Some("release"),
      "owner",
      "review",
      "review public key",
      ReadAccess,
    )
    is None,
  )
  root.close().unwrap()
}

///|
test "a registered reviewer grant cannot substitute the read, Effect or preparation subject" {
  let cid = "sha256:" + "a".repeat(64)
  let scope : @credential.LocalSigningCredentialScope = {
    account_configuration_cid: cid,
    account_id: "account",
    attempt_id: "approval",
    authority_scope_cid: cid,
    checkpoint_cid: cid,
    checkpoint_id: "checkpoint",
    checkpoint_kind: @checkpoint.ReadAccess,
    host_adoption_cid: cid,
    key_configuration_cid: cid,
    key_generation_cid: cid,
    key_id: "reviewer",
    key_public_key_cid: cid,
    preimage: cid,
    principal: "owner",
    request_cid: cid,
    request_scope_cid: cid,
    run_definition_cid: Some(cid),
    submission_scope_cid: cid,
    purpose: @credential.ReviewerProof,
    subject: @credential.ReadAccessSigningSubject(
      prepared_invocation_cid=cid,
      read_scope_cid=cid,
      unit_definition_cid=cid,
    ),
  }
  assert_true(registered_signing_scope_supported(scope))
  assert_false(
    registered_signing_scope_supported({
      ..scope,
      purpose: @credential.HostAttestation,
    }),
  )
  assert_false(
    registered_signing_scope_supported({
      ..scope,
      checkpoint_kind: @checkpoint.EffectSet,
    }),
  )
  let effect : @credential.LocalSigningCredentialScope = {
    ..scope,
    checkpoint_kind: @checkpoint.EffectSet,
    subject: @credential.RunInvocationSigningSubject(
      run_invocation_cid=cid,
      unit_definition_cid=cid,
    ),
  }
  assert_true(registered_signing_scope_supported(effect))
  assert_false(
    registered_signing_scope_supported({
      ..effect,
      checkpoint_kind: @checkpoint.ReadAccess,
    }),
  )
  let held : @credential.LocalSigningCredentialScope = {
    ..scope,
    checkpoint_kind: @checkpoint.RunScope,
    run_definition_cid: None,
    subject: @credential.RunScopeSigningSubject(
      prepare_attempt_id="prepare",
      prepared_invocation_cid=cid,
    ),
  }
  assert_true(registered_signing_scope_supported(held))
  let grant = @credential.prepare_local_signing_credential_grant(
    "issuer", held, 1000L, 1,
  ).unwrap()
  assert_eq(@credential.local_signing_credential_grant_scope(grant), held)
  assert_true(
    @credential.prepare_local_signing_credential_grant(
      "issuer",
      { ..held, run_definition_cid: Some(cid), },
      1000L,
      1,
    )
    is Err(_),
  )
  assert_false(
    registered_signing_scope_supported({
      ..held,
      run_definition_cid: Some(cid),
    }),
  )
  assert_false(
    registered_signing_scope_supported({
      ..held,
      purpose: @credential.HostAttestation,
    }),
  )
  assert_false(
    registered_signing_scope_supported({ ..held, subject: scope.subject, }),
  )
}
