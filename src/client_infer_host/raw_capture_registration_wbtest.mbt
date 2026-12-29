///|
// Ordinary preparation provides the actual compiled/Run/scope provenance.
// Policy applicability, current clock and Store availability are doubles here;
// this is not actual Node installation, nominal saved receipt or public INFER.
fn raw_registration_policy(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  changed~ : String = "",
  selected_at~ : String = "2026-10-02T00:00:00.000Z",
  response_profile~ : @environment.ModelResponseProfile = async_response_profile(),
) -> @publication.BoundModelRawCapturePolicy raise {
  let originals = raw_registration_policy_bodies(active)
  let data_cid = @publication.captured_effect_dependency_body_cid(originals[3])
  let (_, definition, _) = @publication.model_invocation_scope_run(
    @model.prepared_model_scope(prepared).unwrap(),
  )
  let fields : Map[String, Json] = {
    "version": Json::string("actql-model-raw-capture-policy/0.1"),
    "purpose": Json::string("model_raw_capture"),
    "run_definition_cid": Json::string(definition),
    "scope_cid": Json::string(
      @publication.model_invocation_scope_cid(
        @model.prepared_model_scope(prepared).unwrap(),
      ),
    ),
    "model_task_cid": Json::string(
      @model.prepared_model_identities(prepared).unwrap().1,
    ),
    "response_profile_cid": Json::string(
      @environment.model_response_profile_identity(response_profile),
    ),
    "store_authority_cid": Json::string("sha256:" + "e".repeat(64)),
    "effective_data_policy_cid": Json::string(data_cid),
    "retention_contract_cid": Json::string(
      @publication.captured_effect_dependency_body_cid(originals[0]),
    ),
    "metadata_retention_policy_cid": Json::string(
      @publication.captured_effect_dependency_body_cid(originals[1]),
    ),
    "clock_contract_cid": Json::string(
      @publication.captured_effect_dependency_body_cid(originals[2]),
    ),
    "selected_at": Json::string(selected_at),
    "available_until": Json::string("2026-10-02T01:00:00.000Z"),
    "delete_by": Json::string("2026-10-02T02:00:00.000Z"),
    "extension_ceiling_at": Json::string("2026-10-02T02:00:00.000Z"),
    "metadata_delete_by": Json::string("2026-10-02T03:00:00.000Z"),
  }
  if !changed.is_empty() {
    fields[changed] = Json::string("sha256:" + "f".repeat(64))
  }
  let policy = @publication.seal_run_evidence_value(
    "model_raw_capture_policy",
    fixture_canonical(Json::object(fields)),
    8192,
    128,
    8,
  ).unwrap()
  @publication.bind_model_raw_capture_policy(
    policy,
    originals[0],
    originals[1],
    originals[2],
    originals[3],
  ).unwrap()
}

///|
fn raw_registration_policy_bodies(
  active : Execution,
) -> Array[@publication.CapturedEffectDependencyBody] {
  let originals = [
    (
      "retention_contract", "raw-retention-fixture", "sha256:52b5203f74728093e67d207b2a3c33d0b4b9bc7c10753df1d052eca825cdbc32",
    ),
    (
      "metadata_retention_policy", "raw-metadata-fixture", "sha256:7a8f73a0a50704a2826e26b5a2d7179dcf9d29acb6d354abbc1885f558c7e895",
    ),
    (
      "clock_contract", "raw-clock-fixture", "sha256:d67d8062754216896c89195ae0552d2f80a725455e6d5da88e3211dff0c06479",
    ),
  ].map(entry => {
    let (kind, name, cid) = entry
    @publication.admit_hashed_effect_dependency_body(
      kind,
      cid,
      "{\"name\":\"" +
      name +
      "\",\"version\":\"actql-installed-local-policy/0.1\"}",
      8192,
      128,
      8,
    ).unwrap()
  })
  let compiled = active.run_binding.unwrap().compiled
  let (_, data_cid, data_wire) = @publication_host.client_compiled_run_evaluation_policy_body(
    compiled,
  ).unwrap()
  let data = @publication.admit_captured_effect_dependency_body(
    "data_policy",
    Some(data_cid),
    data_wire,
    8192,
    128,
    8,
  ).unwrap()
  originals.push(data)
  originals
}

///|
test "raw capture registration requires its distinct original account tuple" {
  for capture_allowed in [false, true] {
    let calls = Ref(0)
    let current = Ref(
      evidence_account(
        @authorization.Allow,
        operations=if capture_allowed {
          ["infer", "model_raw_capture"]
        } else {
          ["infer"]
        },
      ),
    )
    let at = Ref("2026-10-02T00:00:00.000Z")
    let (active, prepared, dispatch, work) = entry_gate_fixture(
      calls,
      current,
      at,
      Ref(Some(egress_fixture_observation())),
    )
    let scope = @model.prepared_model_scope(prepared).unwrap()
    let result = @publication_host.register_client_model_raw_capture(
      dispatch,
      scope,
      raw_registration_policy(active, prepared),
      async_response_profile(),
      async_response_installation(),
      None,
      current.val,
      at.val,
      "sha256:" + "e".repeat(64),
      () => true,
      () => Ok((current.val, at.val)),
    )
    if capture_allowed {
      let registration = result.unwrap()
      assert_true(
        @publication_host.client_model_raw_capture_matches(
          registration, dispatch, scope,
        ),
      )
      assert_true(
        @publication_host.check_client_model_raw_capture_current(registration)
        is Ok(_),
      )
      assert_true(
        @publication_host.check_client_model_raw_capture_at(
          registration,
          current.val,
          "2026-10-01T00:00:00.000Z",
        )
        is Err(@publication_host.Expired),
      )
    } else {
      assert_true(
        result is Err(@publication_host.Authorization(@authorization.Denied)),
      )
    }
    assert_eq(calls.val, 0)
    assert_true(cancel(active))
    assert_true(fixture_finish(active, initial_work=work) is Stopped(..))
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "raw capture registration retains fixed selection and rechecks current facts" {
  let calls = Ref(0)
  let current = Ref(
    evidence_account(@authorization.Allow, operations=[
      "infer", "model_raw_capture",
    ]),
  )
  let at = Ref("2026-10-02T00:00:00.000Z")
  let available = Ref(true)
  let (active, prepared, dispatch, work) = entry_gate_fixture(
    calls,
    current,
    at,
    Ref(Some(egress_fixture_observation())),
  )
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let policy = raw_registration_policy(active, prepared)
  let register = selected => {
    @publication_host.register_client_model_raw_capture(
      dispatch,
      scope,
      selected,
      async_response_profile(),
      async_response_installation(),
      None,
      current.val,
      at.val,
      "sha256:" + "e".repeat(64),
      () => available.val,
      () => Ok((current.val, at.val)),
    )
  }
  for
    field in [
      "run_definition_cid", "scope_cid", "model_task_cid", "response_profile_cid",
      "store_authority_cid",
    ] {
    assert_true(
      register(raw_registration_policy(active, prepared, changed=field))
      is Err(@publication_host.ForeignPolicy),
    )
  }
  let registration = register(policy).unwrap()
  let original_wire = @publication.run_evidence_value_json(
    @publication.model_raw_capture_policy_value(policy),
  )
  available.val = false
  assert_true(
    @publication_host.check_client_model_raw_capture_current(registration)
    is Err(@publication_host.UnavailableSelection),
  )
  available.val = true
  at.val = "2026-10-02T01:00:00.000Z"
  assert_true(
    @publication_host.check_client_model_raw_capture_current(registration)
    is Err(@publication_host.Expired),
  )
  at.val = "2026-10-02T00:00:00.000Z"
  current.val = evidence_account(@authorization.Deny, operations=[
    "infer", "model_raw_capture",
  ])
  assert_true(
    @publication_host.check_client_model_raw_capture_current(registration)
    is Err(@publication_host.Authorization(@authorization.ForeignDecision)),
  )
  assert_eq(
    @publication.run_evidence_value_json(
      @publication.model_raw_capture_policy_value(
        @publication_host.client_model_raw_capture_policy(registration),
      ),
    ),
    original_wire,
  )
  assert_eq(calls.val, 0)
  assert_true(cancel(active))
  assert_true(fixture_finish(active, initial_work=work) is Stopped(..))
  assert_true(cleanup(active).unwrap())
}

///|
priv enum RawPhysicalCheck {
  CapturePermission
  SendAdmission
}

///|
fn check_original_raw_call(scenario : RawPhysicalCheck) -> Unit raise {
  let calls = Ref(0)
  let current = Ref(
    evidence_account(@authorization.Allow, operations=[
      "infer", "model_raw_capture",
    ]),
  )
  let allowed = current.val
  let original_egress = egress_fixture_observation()
  let egress = Ref(Some(original_egress))
  let at = Ref("2026-10-02T00:00:00.000Z")
  let ready = Ref(false)
  let original_call : Ref[@model.ModelPhysicalCall?] = Ref(None)
  let original_request : Ref[@model.ModelRequest?] = Ref(None)
  let profile = async_response_profile()
  let (active, prefix) = async_response_fixture(
    calls,
    Ref(0),
    Ref(0),
    [],
    ready,
    Ref(true),
    @model.PhysicalUnknown({ input_tokens: None, output_tokens: None, }),
    current~,
    egress~,
    now=at,
    observe_call=call => original_call.val = Some(call),
    observe_entry=(entry, request) => {
      original_request.val = Some(request)
      if @model.register_model_physical_call_for_request(
          entry,
          request,
          () => @model.PhysicalPending,
          () => (),
          _ => false,
        )
        is Some(_) {
        abort("the consumed Entry already owns a different transport")
      }
    },
    profile~,
  )
  let prepared = prepared_call_set(active).unwrap()
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let registration = @publication_host.register_client_model_raw_capture(
    active.dispatch_admission.unwrap(),
    scope,
    raw_registration_policy(active, prepared, response_profile=profile),
    profile,
    async_response_installation(),
    None,
    current.val,
    at.val,
    "sha256:" + "e".repeat(64),
    () => true,
    () => Ok((current.val, at.val)),
  ).unwrap()
  guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
    abort("original call must reach its physical observation")
  }
  let call = original_call.val.unwrap()
  let request = original_request.val.unwrap()
  assert_true(
    @model.check_model_physical_call_dispatch_current(
      call, request, profile, registration,
    )
    is Ok(_),
  )
  let copied = { ..request, slot_cid: request.slot_cid, }
  assert_true(
    @model.check_model_physical_call_dispatch_current(
      call, copied, profile, registration,
    )
    is Err(Dispatch(CallEntryRefused)),
  )
  match scenario {
    CapturePermission => {
      current.val = evidence_account(@authorization.Allow, operations=["infer"])
      assert_true(
        @model.check_model_physical_call_dispatch_current(
          call, request, profile, registration,
        )
        is Err(Raw(Authorization(_))),
      )
    }
    SendAdmission => {
      egress.val = None
      assert_true(
        @model.check_model_physical_call_dispatch_current(
          call, request, profile, registration,
        )
        is Ok(_),
      )
    }
  }
  current.val = allowed
  egress.val = Some(original_egress)
  let original = active.run_binding.unwrap()
  let (copy, copied_definition) = invocation_fixture_compiled(active)
  assert_eq(
    @publication.publication_contract_identity(original.definition),
    @publication.publication_contract_identity(copied_definition),
  )
  assert_false(physical_equal(copy, original.compiled))
  let save = @model.observe_model_raw_capture(
    call,
    registration,
    "sha256:" + "f".repeat(64),
    12,
    429,
    true,
    at.val,
  ).unwrap()
  assert_true(
    @model.model_raw_capture_save_matches_run(
      save,
      original.compiled,
      original.definition,
    ),
  )
  assert_false(
    @model.model_raw_capture_save_matches_run(save, copy, copied_definition),
  )
  assert_true(cancel(active))
  assert_true(
    @model.check_model_physical_call_dispatch_current(
      call, request, profile, registration,
    )
    is Err(Dispatch(CallEntryRefused)),
  )
  ready.val = true
  assert_true(
    fixture_finish(active, initial_work=work)
    is Failed(Model(@model.UnknownCalls), ..),
  )
  assert_true(!cleanup(active).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_false(
    @model.model_raw_capture_save_matches_run(
      save,
      original.compiled,
      original.definition,
    ),
  )
  assert_eq(calls.val, 1)
}

///|
test "raw save still checks its distinct Raw permission and original compiled Run" {
  check_original_raw_call(CapturePermission)
}

///|
test "raw Native dispatch uses the admitted call set and refuses copied or cancelled Entries" {
  check_original_raw_call(SendAdmission)
}

///|
test "raw capture registration policy issuer preserves the registered body without granting capture" {
  let calls = Ref(0)
  let current = Ref(
    evidence_account(@authorization.Allow, operations=["infer"]),
  )
  let at = Ref("2026-10-02T00:00:00.000Z")
  let (active, prepared, dispatch, work) = entry_gate_fixture(
    calls,
    current,
    at,
    Ref(Some(egress_fixture_observation())),
  )
  let scope = @model.prepared_model_scope(prepared).unwrap()
  // Existing independently assembled fixture fields/preimage remain unchanged.
  // Its originals only double installed applicability and physical Store custody.
  let expected = raw_registration_policy(active, prepared)
  let originals = raw_registration_policy_bodies(active)
  let issued = @publication_host.issue_client_model_raw_capture_policy(
    dispatch,
    scope,
    async_response_profile(),
    async_response_installation(),
    None,
    "sha256:" + "e".repeat(64),
    originals[0],
    originals[1],
    originals[2],
    originals[3],
    at.val,
    "2026-10-02T01:00:00.000Z",
    "2026-10-02T02:00:00.000Z",
    "2026-10-02T02:00:00.000Z",
    "2026-10-02T03:00:00.000Z",
  ).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(
      @publication.model_raw_capture_policy_value(issued),
    ),
    @publication.run_evidence_value_json(
      @publication.model_raw_capture_policy_value(expected),
    ),
  )
  assert_eq(
    @publication.run_evidence_value_identity(
      @publication.model_raw_capture_policy_value(issued),
    ),
    @publication.run_evidence_value_identity(
      @publication.model_raw_capture_policy_value(expected),
    ),
  )
  assert_true(
    @publication_host.register_client_model_raw_capture(
      dispatch,
      scope,
      issued,
      async_response_profile(),
      async_response_installation(),
      None,
      current.val,
      at.val,
      "sha256:" + "e".repeat(64),
      () => true,
      () => Ok((current.val, at.val)),
    )
    is Err(@publication_host.Authorization(@authorization.Denied)),
  )
  assert_eq(calls.val, 0)
  assert_true(cancel(active))
  assert_true(fixture_finish(active, initial_work=work) is Stopped(..))
  assert_true(cleanup(active).unwrap())
}

///|
test "raw capture registration policy issuer refuses mismatched originals and fixed intervals" {
  let calls = Ref(0)
  let current = Ref(evidence_account(@authorization.Allow))
  let at = Ref("2026-10-02T00:00:00.000Z")
  let (active, prepared, dispatch, work) = entry_gate_fixture(
    calls,
    current,
    at,
    Ref(Some(egress_fixture_observation())),
  )
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let originals = raw_registration_policy_bodies(active)
  let issue = (installation, retention, data, available) => {
    @publication_host.issue_client_model_raw_capture_policy(
      dispatch,
      scope,
      async_response_profile(),
      installation,
      None,
      "sha256:" + "e".repeat(64),
      retention,
      originals[1],
      originals[2],
      data,
      at.val,
      available,
      "2026-10-02T02:00:00.000Z",
      "2026-10-02T02:00:00.000Z",
      "2026-10-02T03:00:00.000Z",
    )
  }
  let installed = async_response_installation()
  assert_true(
    issue(
      { ..installed, endpoint: "https://foreign.invalid/", },
      originals[0],
      originals[3],
      "2026-10-02T01:00:00.000Z",
    )
    is Err(@publication_host.ForeignProfile),
  )
  assert_true(
    issue(installed, originals[0], originals[2], "2026-10-02T01:00:00.000Z")
    is Err(@publication_host.ForeignPolicy),
  )
  assert_true(
    issue(installed, originals[1], originals[3], "2026-10-02T01:00:00.000Z")
    is Err(@publication_host.Evidence(_)),
  )
  for
    invalid in [
      "not-a-clock", "2026-10-01T23:59:59.000Z", "2026-10-02T03:00:00.000Z",
    ] {
    assert_true(
      issue(installed, originals[0], originals[3], invalid)
      is Err(@publication_host.Evidence(_)),
    )
  }
  assert_eq(calls.val, 0)
  assert_true(cancel(active))
  assert_true(fixture_finish(active, initial_work=work) is Stopped(..))
  assert_true(cleanup(active).unwrap())
}

///|
test "saved upstream Raw selection rechecks the original scope, clock and Account without dispatch" {
  let calls = Ref(0)
  let account = evidence_account(@authorization.Allow, operations=[
    "infer", "model_raw_capture",
  ])
  let at = "2026-10-02T00:00:00.000Z"
  let (active, prepared, _, work) = entry_gate_fixture(
    calls,
    Ref(account),
    Ref(at),
    Ref(Some(egress_fixture_observation())),
  )
  let run = active.run_binding.unwrap()
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let live = active.call_scope.unwrap()
  let current = Ref(true)
  let saved = @publication_host.read_client_infer_saved_call_scope(
    run.compiled,
    run.definition,
    active.occurrence,
    active.plan.unwrap(),
    @publication_host.client_infer_call_scope_snapshot(live).unwrap(),
    "sha256:" + "a".repeat(64),
    () => current.val,
  ).unwrap()
  let restored = @publication_host.restore_client_infer_call_scope(
    saved,
    live.input,
    local_model_observation_test_export(live.input),
  ).unwrap()
  let store = "sha256:" + "e".repeat(64)
  let expiry = "2026-10-02T01:00:00.000Z"
  let policy = raw_registration_policy(active, prepared)
  let read = (call, selected, authority, until) => {
    guard @publication_host.client_model_raw_capture_origin(
        run.compiled,
        run.definition,
        call,
        saved,
        scope,
      )
      is Some(original) else {
      return Err(@publication_host.ClientModelRawCaptureIssue::ForeignRun)
    }
    original.restore_read(
      selected,
      async_response_profile(),
      async_response_installation(),
      None,
      account,
      at,
      authority,
      (
        until, "2026-10-02T02:00:00.000Z", "2026-10-02T02:00:00.000Z", "2026-10-02T03:00:00.000Z",
      ),
    )
  }
  assert_true(active.dispatch_admission is None)
  let future = raw_registration_policy(
    active,
    prepared,
    selected_at="2026-10-02T00:00:00.001Z",
  )
  assert_true(
    read(restored, future, store, expiry) is Err(@publication_host.Expired),
  )
  let proof = read(restored, policy, store, expiry).unwrap()
  assert_true(active.dispatch_admission is None)
  proof.check_at(account, at).unwrap()
  assert_true(proof.check_at(account, expiry) is Err(@publication_host.Expired))
  assert_true(
    proof.check_at(account, "2026-10-01T23:59:59.999Z")
    is Err(@publication_host.Expired),
  )
  assert_true(
    proof.check_at(evidence_account(@authorization.Deny), at) is Err(_),
  )
  assert_true(
    read(live, policy, store, expiry) is Err(@publication_host.ForeignRun),
  )
  assert_true(
    read(restored, policy, "sha256:" + "d".repeat(64), expiry)
    is Err(@publication_host.ForeignPolicy),
  )
  assert_true(
    read(restored, policy, store, "2026-10-02T01:00:00.001Z")
    is Err(@publication_host.ForeignPolicy),
  )
  assert_true(
    read(
      restored,
      raw_registration_policy(active, prepared, changed="scope_cid"),
      store,
      expiry,
    )
    is Err(@publication_host.ForeignPolicy),
  )
  current.val = false
  assert_true(
    read(restored, policy, store, expiry) is Err(@publication_host.ForeignRun),
  )
  assert_eq(calls.val, 0)
  assert_true(cancel(active))
  assert_true(fixture_finish(active, initial_work=work) is Stopped(..))
  assert_true(cleanup(active).unwrap())
}
