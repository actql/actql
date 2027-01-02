///|
// External roots below exercise exact all-slot matching only. They are not
// authority, accounting, adopted-attempt or durable Store evidence.
fn observation_failure_record(
  saved : @model.VerifiedModelCapture,
  index : Int32,
) -> @publication.RunEvidenceValue raise {
  let call = @model.verified_model_capture_call_at(saved, index).unwrap()
  guard @json.parse(@publication.run_evidence_value_json(call))
    is Object(fields) else {
    abort("invalid checked call")
  }
  let root : Json = Json::string("sha256:" + "a".repeat(64))
  slot_binding_seal(
    Json::object({
      "version": Json::string("actql-model-slot-capture/0.1"),
      "slot_cid": fields["model_call_slot_cid"],
      "model_task_cid": fields["model_task_cid"],
      "fixed_request_cid": fields["fixed_request_cid"],
      "input_artifact_cid": fields["input_artifact_cid"],
      "input_key_cid": fields["input_key_cid"],
      "ordered_attempt_cids": Json::array([root]),
      "adopted_attempt_cid": root,
      "outcome": Json::string(
        @model.verified_model_capture_outcome(saved, index).unwrap(),
      ),
      "typed_value_artifact_cid": Json::null(),
      "accounting_evidence_cid": root,
      "authority_evidence_cid": root,
      "policy_cid": root,
      "outcome_evidence_cid": root,
      "response_artifact_cid": Json::null(),
      "response_issuer_evidence_cid": Json::null(),
      "attachment_admission_cids": Json::array([]),
    }),
  )
}

///|
let invocation_fixture_policy_wire =
  #|{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}

///|
fn invocation_fixture_policy_cid() -> String {
  "sha256:" + @sha.hex(@utf8.encode(invocation_fixture_policy_wire))
}

///|
fn invocation_fixture_compiled(
  active : Execution,
  alternate_plan~ : Bool = false,
  run_id~ : String = "infer-run",
  prepare_expires_at~ : String = "2099-01-01T00:00:00.000Z",
) -> (@publication_host.ClientCompiledRun, @publication.PublicationContract) {
  let prepared = active.occurrence.owner
  let plan = if alternate_plan {
    fixture_checked_model_plan(active.occurrence)
  } else {
    active.plan.unwrap()
  }
  let (compiled, definition) = invocation_fixture_compile_original(
    prepared, plan, run_id, prepare_expires_at,
  )
  if !alternate_plan && active.phase is Input && active.work == 0L {
    bind_run(active, compiled, definition).unwrap()
  }
  (compiled, definition)
}

///|
fn invocation_fixture_compile_original(
  prepared : @publication_host.PreparedClientProgram,
  plan : @publication_host.ClientInferPlanGraph,
  run_id : String,
  prepare_expires_at : String,
) -> (@publication_host.ClientCompiledRun, @publication.PublicationContract) {
  let compiled = original_input_capacity_compiled(
    prepared,
    plan,
    prepare_expires_at~,
  )
  // Source-free Result retention uses an explicit Host policy original, not
  // the Model's egress contract. Keep unknown output provenance unchanged.
  let compiled = @publication_host.with_client_infer_result_policy(
    compiled,
    invocation_fixture_policy_cid(),
    invocation_fixture_policy_wire,
    16384,
    1024,
    20,
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "infer-scope", run_id, "2026-10-02T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  (compiled, definition)
}

///|
fn invocation_fixture_observation(
  active : Execution,
  compiled : @publication_host.ClientCompiledRun,
  records : Array[@publication.RunEvidenceValue],
  changed~ : String = "",
) -> @publication.RunEvidenceValue raise {
  let template = @publication_host.client_compiled_run_template(compiled)
  let artifact = @publication_host.client_infer_call_scope_artifact(
    active.call_scope.unwrap(),
  )
  let root : Json = Json::string(invocation_fixture_policy_cid())
  let fields : Map[String, Json] = {
    "version": Json::string("actql-observation-set/0.1"),
    "invocation_template_cid": Json::string(
      @publication.run_evidence_value_identity(template),
    ),
    "captured_input_artifact_cids": Json::array([
      Json::string(@publication.run_evidence_value_identity(artifact)),
    ]),
    "source_evidence_cids": Json::array([]),
    "data_policy_cid": root,
    "consistency": Json::string("no_external_sources"),
    "capture_started_at": Json::null(),
    "capture_completed_at": Json::null(),
    "replayability": Json::object({
      "materialized": Json::boolean(false),
      "availability_evidence_cids": Json::array([]),
    }),
    "model_slot_capture_cids": Json::array(
      records.map(value => {
        Json::string(@publication.run_evidence_value_identity(value))
      }),
    ),
  }
  match changed {
    "input" => fields["captured_input_artifact_cids"] = Json::array([root])
    "missing_input" => fields["captured_input_artifact_cids"] = Json::array([])
    "extra_input" =>
      fields["captured_input_artifact_cids"] = Json::array([
        Json::string(@publication.run_evidence_value_identity(artifact)),
        root,
      ])
    "source" => {
      fields["source_evidence_cids"] = Json::array([root])
      fields["consistency"] = Json::string("independent_snapshots")
      fields["capture_started_at"] = Json::string("2026-10-02T00:00:00.000Z")
      fields["capture_completed_at"] = Json::string("2026-10-02T00:00:00.000Z")
    }
    "policy" =>
      fields["data_policy_cid"] = Json::string("sha256:" + "b".repeat(64))
    _ => ()
  }
  @publication.seal_run_evidence_value(
    "observation_set",
    fixture_canonical(Json::object(fields)),
    16384,
    1024,
    20,
  ).unwrap()
}

///|
fn invocation_fixture_invocation(
  compiled : @publication_host.ClientCompiledRun,
  observation : @publication.RunEvidenceValue,
  capture : @model.VerifiedModelCapture,
  records : Array[@publication.RunEvidenceValue],
) -> @publication.PublicationContract {
  let bindings : Array[@publication.BoundModelSlotCapture] = []
  for index, record in records {
    bindings.push(
      @model.bind_verified_model_slot_capture(capture, index, record).unwrap(),
    )
  }
  @publication.issue_run_invocation_from_originals(
    @publication_host.client_compiled_run_template(compiled),
    observation,
    @publication.OriginalModelSlots(bindings),
    @publication.NoContentGenerations,
    16384,
    1024,
    20,
  ).unwrap()
}

///|
// These fixtures verify Run/execution references only. Their external roots
// do not attest to attempt adoption, accounting, authorization or Store sync.
test "Infer Run output stays independently retained after canonical Definition readmission" {
  let calls = Ref(0)
  let active = failed_outcome_start(
    @model.Timeout,
    calls,
    rows="[{\"id\":\"b\",\"text\":\"second\"},{\"id\":\"a\",\"text\":\"first\"}]",
    mixed=true,
  )
  let (compiled, definition) = invocation_fixture_compiled(active)
  assert_true(fixture_finish(active) is Complete(_, ..))
  let capture = acquire_capture(active).unwrap()
  let records = [
    observation_failure_record(capture, 0),
    slot_binding_seal(
      slot_binding_record(invocation_evidence(active, 1).unwrap()),
    ),
  ]
  let observation = invocation_fixture_observation(active, compiled, records)
  let invocation = invocation_fixture_invocation(
    compiled, observation, capture, records,
  )
  let artifact = @publication_host.client_infer_call_scope_artifact(
    active.call_scope.unwrap(),
  )
  assert_true(
    @publication.model_invocation_matches(
      @publication_host.client_compiled_run_template(compiled),
      observation,
      invocation,
      [@publication.run_evidence_value_identity(artifact)],
      invocation_fixture_policy_cid(),
    ),
  )
  // Re-admitted canonical DATA does not replace the original live binding.
  let copied_definition = @publication.admit_publication_contract(
    "run_definition",
    @publication.publication_contract_json(definition),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_false(physical_equal(definition, copied_definition))
  bind_run(active, compiled, copied_definition).unwrap()
  assert_true(
    physical_equal(active.run_binding.unwrap().definition, definition),
  )
  assert_true(
    @publication_host.client_compiled_run_has_original_definition(
      compiled, definition,
    ),
  )
  assert_false(
    @publication_host.client_compiled_run_has_original_definition(
      compiled, copied_definition,
    ),
  )
  let (foreign_compiled, foreign_definition) = invocation_fixture_compiled(
    active,
    alternate_plan=true,
    run_id="other-run",
  )
  assert_true(bind_run(active, foreign_compiled, definition) is Err(ForeignRun))
  assert_true(bind_run(active, compiled, foreign_definition) is Err(ForeignRun))
  let changed = @publication.publication_contract_json(definition).replace(
    old="infer-run",
    new="changed-run",
  )
  assert_true(
    @publication.admit_publication_contract(
      "run_definition", changed, 1000000, 100000, 100,
    )
    is Err(@publication.IdentityMismatch),
  )
  let original = acquire_output(active).unwrap()
  let consumer = acquire_output(active).unwrap()
  let completed = output(original).unwrap()
  assert_eq(@relation.completed_row_count(completed), 2)
  assert_true(
    @relation.completed_cell(completed, 0, 0) is Some(@relation.Text("a")),
  )
  assert_true(
    @relation.completed_cell(completed, 0, 1)
    is Some(@relation.Text("failed:timeout")),
  )
  assert_true(@relation.completed_cell(completed, 0, 2) is Some(@relation.Null))
  assert_true(
    @relation.completed_cell(completed, 1, 0) is Some(@relation.Text("b")),
  )
  assert_true(
    @relation.completed_cell(completed, 1, 1) is Some(@relation.Text("ok")),
  )
  assert_true(@model.release_verified_model_capture(capture))
  assert_false(cleanup(active).unwrap())
  assert_true(release_output(original))
  assert_false(release_output(original))
  assert_true(output(original) is None)
  assert_true(output(consumer) is Some(_))
  assert_true(!cleanup(active).unwrap())
  assert_true(release_output(consumer))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 2)
}

///|
test "saved Infer scope and terminal publication check original input policy and observation references" {
  let calls = Ref(0)
  let active = failed_outcome_start(@model.Timeout, calls)
  let (compiled, definition) = invocation_fixture_compiled(active)
  assert_true(fixture_finish(active) is Complete(_, ..))
  let capture = acquire_capture(active).unwrap()
  let records = [observation_failure_record(capture, 0)]
  let original = invocation_fixture_observation(active, compiled, records)
  let original_invocation = invocation_fixture_invocation(
    compiled, original, capture, records,
  )
  let scope = active.call_scope.unwrap()
  let admission = @publication_host.client_compiled_run_admission(compiled)
  let template = @publication_host.client_compiled_run_template(compiled)
  let inputs = [
    @publication.run_evidence_value_identity(
      @publication_host.client_infer_call_scope_artifact(scope),
    ),
  ]
  let policy = invocation_fixture_policy_cid()
  assert_true(
    @publication_host.check_client_infer_saved_observation_scope(
      scope, admission, definition, original, compiled,
    )
    is Ok(_),
  )
  assert_true(
    @publication.model_invocation_matches(
      template, original, original_invocation, inputs, policy,
    ),
  )
  for
    (changed, field) in [
      ("input", "observation.captured_input_artifact_cids"),
      ("missing_input", "observation.captured_input_artifact_cids"),
      ("extra_input", "observation.captured_input_artifact_cids"),
      ("source", "observation.source_evidence_cids"),
      ("policy", "observation.data_policy_cid"),
    ] {
    let observation = invocation_fixture_observation(
      active,
      compiled,
      records,
      changed~,
    )
    guard @publication_host.check_client_infer_saved_observation_scope(
        scope, admission, definition, observation, compiled,
      )
      is Err(@publication.RunEvidenceReferenceMismatch(actual)) else {
      abort("the changed observation must fail with its exact typed cause")
    }
    assert_eq(actual, field)
    let invocation = invocation_fixture_invocation(
      compiled, observation, capture, records,
    )
    assert_false(
      @publication.model_invocation_matches(
        template, observation, invocation, inputs, policy,
      ),
    )
    // The original observation, template, input and policy still match. Only
    // the supplied Invocation refers to the other observation.
    assert_false(
      @publication.model_invocation_matches(
        template, original, invocation, inputs, policy,
      ),
    )
    assert_eq(active.output_uses, 0)
  }
  assert_true(@model.release_verified_model_capture(capture))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
}

///|
test "an Infer execution cannot acquire a Run retrospectively or switch Runs" {
  let calls = Ref(0)
  let active = failed_outcome_start(@model.Timeout, calls)
  let (compiled, definition) = invocation_fixture_compiled(active)
  bind_run(active, compiled, definition).unwrap()
  let other_definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "infer-scope", "other-run", "2026-10-02T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(bind_run(active, compiled, other_definition) is Err(ForeignRun))
  assert_true(fixture_finish(active) is Complete(_, ..))
  bind_run(active, compiled, definition).unwrap()
  let (another_compilation, same_definition) = invocation_fixture_compiled(
    active,
  )
  assert_eq(
    @publication.publication_contract_identity(same_definition),
    @publication.publication_contract_identity(definition),
  )
  assert_true(
    bind_run(active, another_compilation, same_definition) is Err(ForeignRun),
  )
  let (alternate_plan, alternate_definition) = invocation_fixture_compiled(
    active,
    alternate_plan=true,
  )
  assert_true(
    bind_run(active, alternate_plan, alternate_definition) is Err(ForeignRun),
  )
  assert_true(
    physical_equal(active.run_binding.unwrap().definition, definition),
  )

  assert_true(cleanup(active).unwrap())
  assert_true(
    bind_run(active, compiled, definition) is Err(IncompleteExecution),
  )
  let late = failed_outcome_start(@model.Timeout, calls)
  assert_true(fixture_finish(late) is Complete(_, ..))
  let (late_compiled, late_definition) = invocation_fixture_compiled(late)
  assert_true(
    bind_run(late, late_compiled, late_definition) is Err(IncompleteExecution),
  )
  assert_true(late.run_binding is None)
  assert_eq(late.output_uses, 0)
  assert_true(cleanup(late).unwrap())
  assert_eq(calls.val, 2)
}

///|
test "zero-key Infer keeps an explicit empty slot inventory at the Run boundary" {
  let calls = Ref(0)
  let active = failed_outcome_start(@model.Timeout, calls, rows="[]")
  let (compiled, definition) = invocation_fixture_compiled(active)
  assert_true(fixture_finish(active) is Complete(_, ..))
  let capture = acquire_capture(active).unwrap()
  let records : Array[@publication.RunEvidenceValue] = []
  let observation = invocation_fixture_observation(active, compiled, records)
  let invocation = invocation_fixture_invocation(
    compiled, observation, capture, records,
  )
  let scope = active.call_scope.unwrap()
  let artifact = @publication_host.client_infer_call_scope_artifact(scope)
  assert_true(
    @publication_host.check_client_infer_saved_observation_scope(
      scope,
      @publication_host.client_compiled_run_admission(compiled),
      definition,
      observation,
      compiled,
    )
    is Ok(_),
  )
  assert_true(
    @publication.model_invocation_matches(
      @publication_host.client_compiled_run_template(compiled),
      observation,
      invocation,
      [@publication.run_evidence_value_identity(artifact)],
      invocation_fixture_policy_cid(),
    ),
  )
  let held = acquire_output(active).unwrap()
  assert_eq(@publication.model_observation_slot_count(observation), Some(0))
  assert_eq(@relation.completed_row_count(output(held).unwrap()), 0)
  assert_true(@model.release_verified_model_capture(capture))
  assert_false(cleanup(active).unwrap())
  assert_true(release_output(held))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 0)
}
