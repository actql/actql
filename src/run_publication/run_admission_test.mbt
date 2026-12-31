///|
fn admission_test_cid(digit : String) -> String {
  "sha256:" + digit.repeat(64)
}

///|
fn admission_test_template() -> @run_publication.RunEvidenceValue {
  @run_publication.seal_run_evidence_value(
    "bound_invocation_template",
    "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    admission_test_cid("1") +
    "\",\"parameter_values_cid\":\"" +
    admission_test_cid("2") +
    "\",\"invocation_bindings_cid\":\"" +
    admission_test_cid("3") +
    "\",\"check_environment_cid\":\"" +
    admission_test_cid("4") +
    "\",\"grammar_manifest_cid\":\"" +
    admission_test_cid("5") +
    "\",\"required_profile_contracts\":[]," +
    "\"barrier_contract_manifest_cid\":\"" +
    admission_test_cid("6") +
    "\",\"source_evidence\":\"unbound\"}",
    16384,
    128,
    8,
  ).unwrap()
}

///|
fn admission_test_plan(
  program : String,
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "compiled_plan",
    "{\"version\":\"actql-compiled-plan/0.1\"," +
    "\"compiler_version\":\"compiler-0.1\"," +
    "\"aoa_ir_version\":\"aoa-ir-0.1\"," +
    "\"executable_plan_cid\":\"" +
    admission_test_cid("0") +
    "\",\"program_definition_cid\":\"" +
    program +
    "\",\"program_semantics_cid\":\"" +
    admission_test_cid("a") +
    "\",\"aoa_contract_cid\":\"" +
    admission_test_cid("b") +
    "\",\"aoa_logical_cid\":\"" +
    admission_test_cid("c") +
    "\"}",
    16384,
    128,
    8,
  ).unwrap()
}

///|
fn admission_test_prepared(
  template : @run_publication.RunEvidenceValue,
  plan : @run_publication.PublicationContract,
  decision : String,
) -> @run_publication.RunEvidenceValue {
  @run_publication.seal_run_evidence_value(
    "prepared_invocation",
    "{\"version\":\"actql-prepared-invocation/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @run_publication.run_evidence_value_identity(template) +
    "\",\"compiled_plan_cid\":\"" +
    @run_publication.publication_contract_identity(plan) +
    "\",\"execution_context_cid\":\"" +
    admission_test_cid("8") +
    "\",\"host_policy_cid\":\"" +
    admission_test_cid("9") +
    "\",\"policy_decision\":\"" +
    decision +
    "\",\"expires_at\":\"2026-09-18T03:00:00.000Z\"}",
    16384,
    128,
    8,
  ).unwrap()
}

///|
fn admission_test_authorization(
  prepared : @run_publication.RunEvidenceValue,
  decision : String,
  approval : Bool,
) -> @run_publication.RunEvidenceValue {
  let approval_field = if approval {
    ",\"run_scope_approval_cid\":\"" + admission_test_cid("a") + "\""
  } else {
    ""
  }
  @run_publication.seal_run_evidence_value(
    "run_authorization",
    "{\"version\":\"actql-run-authorization/0.1\"," +
    "\"prepared_invocation_cid\":\"" +
    @run_publication.run_evidence_value_identity(prepared) +
    "\",\"execution_context_cid\":\"" +
    admission_test_cid("8") +
    "\",\"host_policy_cid\":\"" +
    admission_test_cid("9") +
    "\",\"decision\":\"" +
    decision +
    "\"" +
    approval_field +
    "}",
    16384,
    128,
    8,
  ).unwrap()
}

///|
test "Run Definition is issued only from exact admitted allow authority" {
  let template = admission_test_template()
  let plan = admission_test_plan(admission_test_cid("1"))
  let prepared = admission_test_prepared(template, plan, "allow")
  let authorization = admission_test_authorization(prepared, "allowed", false)
  let admission = @run_publication.admit_run_publication(
    template, prepared, authorization, plan,
  ).unwrap()
  assert_eq(
    @run_publication.run_publication_template_cid(admission),
    @run_publication.run_evidence_value_identity(template),
  )
  assert_eq(
    @run_publication.run_publication_compiled_plan_cid(admission),
    @run_publication.publication_contract_identity(plan),
  )
  let definition = @run_publication.issue_run_definition(
    admission,
    "scope",
    "run",
    admission_test_cid("b"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T02:00:00.000Z",
    16384,
    128,
    8,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_name(definition),
    "run_definition",
  )
  assert_true(
    @run_publication.publication_contract_json(definition).contains(
      "\"compiled_plan_cid\":\"" +
      @run_publication.publication_contract_identity(plan) +
      "\"",
    ),
  )
  assert_true(
    @run_publication.publication_contract_json(definition).contains(
      "\"authorization_context_cid\":\"" + admission_test_cid("8") + "\"",
    ),
  )
}

///|
test "local Result evidence refs come from one admitted Run" {
  let template = admission_test_template()
  let plan = admission_test_plan(admission_test_cid("1"))
  let prepared = admission_test_prepared(template, plan, "allow")
  let authorization = admission_test_authorization(prepared, "allowed", false)
  let admission = @run_publication.admit_run_publication(
    template, prepared, authorization, plan,
  ).unwrap()
  let definition = @run_publication.issue_run_definition(
    admission,
    "scope",
    "run",
    admission_test_cid("b"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T02:00:00.000Z",
    16384,
    128,
    8,
  ).unwrap()
  let observe = (policy : String) => {
    @run_publication.seal_run_evidence_value(
      "observation_set",
      "{\"version\":\"actql-observation-set/0.1\",\"invocation_template_cid\":\"" +
      @run_publication.run_evidence_value_identity(template) +
      "\",\"source_evidence_cids\":[],\"captured_input_artifact_cids\":[]," +
      "\"consistency\":\"no_external_sources\",\"capture_started_at\":null," +
      "\"capture_completed_at\":null,\"replayability\":{" +
      "\"materialized\":false,\"availability_evidence_cids\":[]}," +
      "\"data_policy_cid\":\"" +
      policy +
      "\"}",
      16384,
      128,
      8,
    ).unwrap()
  }
  let observation = observe(admission_test_cid("d"))
  let invocation = @run_publication.issue_run_invocation_from_originals(
    template,
    observation,
    @run_publication.NoModelSlots,
    @run_publication.NoContentGenerations,
    16384,
    128,
    8,
  ).unwrap()
  let retention = (policy : String) => {
    @run_publication.seal_publication_contract(
      "result_retention_policy",
      "{\"version\":\"actql-result-retention-policy/0.1\"," +
      "\"retention_contract_cid\":\"" +
      admission_test_cid("e") +
      "\",\"effective_data_policy_cid\":\"" +
      policy +
      "\",\"available_until\":\"2026-09-18T01:00:00.000Z\"," +
      "\"delete_by\":\"2026-09-18T02:00:00.000Z\"," +
      "\"extension_ceiling_at\":\"2026-09-18T02:00:00.000Z\"," +
      "\"metadata_retention_policy_cid\":\"" +
      admission_test_cid("f") +
      "\",\"metadata_delete_by\":\"2026-09-18T03:00:00.000Z\"," +
      "\"clock_contract_cid\":\"" +
      admission_test_cid("0") +
      "\"}",
      16384,
      128,
      8,
    ).unwrap()
  }
  assert_eq(
    @run_publication.resolve_run_local_result_context(
      admission, definition, invocation, observation,
    ),
    Ok(
      (
        admission_test_cid("3"),
        admission_test_cid("d"),
        admission_test_cid("8"),
      ),
    ),
  )
  assert_eq(
    @run_publication.resolve_run_local_result_evidence_refs(
      admission,
      definition,
      invocation,
      observation,
      retention(admission_test_cid("d")),
    ),
    Ok(
      (
        admission_test_cid("3"),
        admission_test_cid("d"),
        admission_test_cid("8"),
      ),
    ),
  )
  assert_true(
    @run_publication.resolve_run_local_result_evidence_refs(
      admission,
      definition,
      invocation,
      observation,
      retention(admission_test_cid("c")),
    )
    is Err(ForeignRetention),
  )
  let other_observation = observe(admission_test_cid("c"))
  assert_true(
    @run_publication.resolve_run_local_result_context(
      admission, definition, invocation, other_observation,
    )
    is Err(ForeignInvocation),
  )
  assert_true(
    @run_publication.resolve_run_local_result_evidence_refs(
      admission,
      definition,
      invocation,
      other_observation,
      retention(admission_test_cid("c")),
    )
    is Err(ForeignInvocation),
  )
}

///|
test "checked Run admission binds Program, Values, semantics, and environment" {
  let template = admission_test_template()
  let plan = admission_test_plan(admission_test_cid("1"))
  let prepared = admission_test_prepared(template, plan, "allow")
  let authorization = admission_test_authorization(prepared, "allowed", false)
  assert_true(
    @run_publication.admit_checked_run_publication(
      template,
      prepared,
      authorization,
      plan,
      admission_test_cid("1"),
      admission_test_cid("2"),
      admission_test_cid("a"),
      admission_test_cid("4"),
    )
    is Ok(_),
  )
  for changed in 0..<4 {
    let program = if changed == 0 {
      admission_test_cid("d")
    } else {
      admission_test_cid("1")
    }
    let parameters = if changed == 1 {
      admission_test_cid("d")
    } else {
      admission_test_cid("2")
    }
    let semantics = if changed == 2 {
      admission_test_cid("d")
    } else {
      admission_test_cid("a")
    }
    let environment = if changed == 3 {
      admission_test_cid("d")
    } else {
      admission_test_cid("4")
    }
    assert_true(
      @run_publication.admit_checked_run_publication(
        template, prepared, authorization, plan, program, parameters, semantics,
        environment,
      )
      is Err(RunAdmissionCheckedProgramMismatch),
    )
  }
}

///|
test "Run admission rejects substituted authority and unverified review" {
  let template = admission_test_template()
  let plan = admission_test_plan(admission_test_cid("1"))
  let allowed = admission_test_prepared(template, plan, "allow")
  let reviewed = admission_test_prepared(template, plan, "review")
  assert_true(
    @run_publication.admit_run_publication(
      template,
      allowed,
      admission_test_authorization(reviewed, "approved", true),
      plan,
    )
    is Err(RunAdmissionPreparedMismatch),
  )
  assert_true(
    @run_publication.admit_run_publication(
      template,
      reviewed,
      admission_test_authorization(reviewed, "approved", false),
      plan,
    )
    is Err(RunAdmissionDecisionMismatch),
  )
  assert_true(
    @run_publication.admit_run_publication(
      template,
      allowed,
      admission_test_authorization(allowed, "approved", true),
      plan,
    )
    is Err(RunAdmissionDecisionMismatch),
  )
  let foreign_plan = admission_test_plan(admission_test_cid("d"))
  let foreign_prepared = admission_test_prepared(
    template, foreign_plan, "allow",
  )
  assert_true(
    @run_publication.admit_run_publication(
      template,
      foreign_prepared,
      admission_test_authorization(foreign_prepared, "allowed", false),
      foreign_plan,
    )
    is Err(RunAdmissionWrongPlan),
  )
}

///|
test "Run Definition cannot outlive admitted preparation" {
  let template = admission_test_template()
  let plan = admission_test_plan(admission_test_cid("1"))
  let prepared = admission_test_prepared(template, plan, "allow")
  let admission = @run_publication.admit_run_publication(
    template,
    prepared,
    admission_test_authorization(prepared, "allowed", false),
    plan,
  ).unwrap()
  assert_true(
    @run_publication.issue_run_definition(
      admission,
      "scope",
      "run",
      admission_test_cid("b"),
      "2026-09-18T00:00:00.000Z",
      "2026-09-18T04:00:00.000Z",
      16384,
      128,
      8,
    )
    is Err(RunAdmissionInvalidLifetime),
  )
}

///|
test "Run program binding rejects foreign checked identities" {
  let template = admission_test_template()
  let plan = admission_test_plan(admission_test_cid("1"))
  let prepared = admission_test_prepared(template, plan, "allow")
  let admission = @run_publication.admit_run_publication(
    template,
    prepared,
    admission_test_authorization(prepared, "allowed", false),
    plan,
  ).unwrap()
  let definition = @run_publication.issue_run_definition(
    admission,
    "scope",
    "run",
    admission_test_cid("b"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T02:00:00.000Z",
    16384,
    128,
    8,
  ).unwrap()
  assert_true(
    @run_publication.check_run_publication_program_binding(
      admission,
      definition,
      admission_test_cid("1"),
      admission_test_cid("a"),
      admission_test_cid("4"),
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.check_run_publication_program_binding(
      admission,
      definition,
      admission_test_cid("f"),
      admission_test_cid("a"),
      admission_test_cid("4"),
    )
    is Err(RunProgramForeignPlan),
  )
  assert_true(
    @run_publication.check_run_publication_program_binding(
      admission,
      definition,
      admission_test_cid("1"),
      admission_test_cid("f"),
      admission_test_cid("4"),
    )
    is Err(RunProgramForeignPlan),
  )
  assert_true(
    @run_publication.check_run_publication_program_binding(
      admission,
      definition,
      admission_test_cid("1"),
      admission_test_cid("a"),
      admission_test_cid("f"),
    )
    is Err(RunProgramForeignTemplate),
  )
  let foreign_run = @run_publication.seal_publication_contract(
    "run_definition",
    "{\"version\":\"actql-run-definition/0.1\"," +
    "\"scope_id\":\"scope\",\"run_id\":\"run\"," +
    "\"compiled_plan_cid\":\"" +
    admission_test_cid("f") +
    "\",\"invocation_template_cid\":\"" +
    @run_publication.run_evidence_value_identity(template) +
    "\",\"authorization_context_cid\":\"" +
    admission_test_cid("8") +
    "\",\"input_artifact_set_cid\":\"" +
    admission_test_cid("b") +
    "\",\"created_at\":\"2026-09-18T00:00:00.000Z\"," +
    "\"valid_until\":\"2026-09-18T02:00:00.000Z\"}",
    16384,
    128,
    8,
  ).unwrap()
  assert_true(
    @run_publication.check_run_publication_program_binding(
      admission,
      foreign_run,
      admission_test_cid("1"),
      admission_test_cid("a"),
      admission_test_cid("4"),
    )
    is Err(RunProgramForeignRun),
  )
  let outlived = @run_publication.seal_publication_contract(
    "run_definition",
    "{\"version\":\"actql-run-definition/0.1\"," +
    "\"scope_id\":\"scope\",\"run_id\":\"run\"," +
    "\"compiled_plan_cid\":\"" +
    @run_publication.publication_contract_identity(plan) +
    "\",\"invocation_template_cid\":\"" +
    @run_publication.run_evidence_value_identity(template) +
    "\",\"authorization_context_cid\":\"" +
    admission_test_cid("8") +
    "\",\"input_artifact_set_cid\":\"" +
    admission_test_cid("b") +
    "\",\"created_at\":\"2026-09-18T00:00:00.000Z\"," +
    "\"valid_until\":\"2026-09-18T04:00:00.000Z\"}",
    16384,
    128,
    8,
  ).unwrap()
  assert_true(
    @run_publication.check_run_publication_program_binding(
      admission,
      outlived,
      admission_test_cid("1"),
      admission_test_cid("a"),
      admission_test_cid("4"),
    )
    is Err(RunProgramInvalidLifetime),
  )
}
