///|
fn final_test_receipt_field(
  value : @json.CanonicalValue,
  name : String,
) -> String {
  match @json.object_field(value, name) {
    Some(@json.String(cid)) => cid
    _ => abort("Missing computation Receipt field")
  }
}

///|
fn final_test_source_artifact(
  chain : CapturedRunTestChain,
  table~ : Bool = false,
) -> @run_publication.PublicationContract {
  let source = chain.artifact
  let value = captured_test_value(
    @run_publication.publication_contract_json(source),
  )
  let body = "{\"version\":\"actql-effect-source-artifact/0.1\"," +
    (if table { "\"source_table_input\"" } else { "\"source_result\"" }) +
    ":\"rows\",\"source_binding_cid\":\"" +
    ordering_test_cid("a") +
    "\",\"invocation_cid\":\"" +
    @run_publication.publication_contract_identity(chain.invocation) +
    "\",\"store_authority_cid\":\"" +
    ordering_test_cid("d") +
    "\",\"logical_result_cid\":\"" +
    final_test_receipt_field(value, "logical_result_cid") +
    "\",\"result_schema_cid\":\"" +
    final_test_receipt_field(value, "result_schema_cid") +
    "\",\"actual_row_count\":1,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    final_test_receipt_field(value, "effective_data_policy_cid") +
    "\",\"effective_retention_policy_cid\":\"" +
    final_test_receipt_field(value, "effective_retention_policy_cid") +
    "\",\"provenance_evidence_cids\":[]}"
  @run_publication.seal_publication_contract(
    "effect_source_artifact", body, 65536, 4096, 32,
  ).unwrap()
}

///|
fn final_test_source(
  chain : CapturedRunTestChain,
  preview : @run_publication.EffectPreviewIdentity,
  table~ : Bool = false,
) -> @run_publication.CapturedEffectSourceArtifact {
  @run_publication.admit_captured_effect_source_artifact(
    preview,
    0,
    chain.invocation,
    final_test_source_artifact(chain, table~),
    ordering_test_cid("d"),
  ).unwrap()
}

///|
fn final_test_local_wire(body : String) -> String {
  let value = captured_test_value(body)
  let cid = @json.cid_value(value, 65536, 4096, 32) catch {
    _ => abort("Invalid local test identity")
  }
  captured_test_wire(
    @json.object_with_string_field(value, "self_cid", cid).unwrap(),
  )
}

///|
fn final_test_local_source(
  chain : CapturedRunTestChain,
  source : @run_publication.CapturedEffectSourceArtifact,
  table~ : Bool = false,
) -> @run_publication.CapturedLocalEffectSourceEvidence {
  let unit_cid = ordering_test_cid("1")
  let definition = final_test_local_wire(
    "{\"version\":\"" +
    (if table {
      "actql-local-table-input-definition/0.1"
    } else {
      "actql-local-result-definition/0.1"
    }) +
    "\"," +
    "\"unit_definition_cid\":\"" +
    unit_cid +
    "\"," +
    (if table { "\"table_input_name\"" } else { "\"result_name\"" }) +
    ":\"rows\"}",
  )
  let definition_cid = final_test_receipt_field(
    captured_test_value(definition),
    "self_cid",
  )
  let invocation = final_test_local_wire(
    "{\"version\":\"actql-local-computation-semantics/0.1\"," +
    "\"unit_definition_cid\":\"" +
    unit_cid +
    "\",\"used_values_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"local_contracts_cid\":\"" +
    ordering_test_cid("3") +
    "\",\"observation_cids\":[],\"policy_cid\":\"" +
    ordering_test_cid("e") +
    "\"}",
  )
  let invocation_cid = final_test_receipt_field(
    captured_test_value(invocation),
    "self_cid",
  )
  let result = captured_test_value(
    @run_publication.publication_contract_json(chain.artifact),
  )
  let evidence = @run_publication.issue_local_result_occurrence_evidence(
    definition_cid,
    final_test_receipt_field(result, "logical_result_cid"),
    final_test_receipt_field(result, "result_schema_cid"),
    unit_cid,
    [],
    ordering_test_cid("b"),
    final_test_receipt_field(result, "effective_data_policy_cid"),
    "actql-common-host",
    ordering_test_cid("c"),
    65536,
    4096,
    32,
  ).unwrap()
  let retention = manifest_test_retention(
    final_test_receipt_field(result, "effective_data_policy_cid"),
  )
  let artifact = @run_publication.issue_complete_local_result_artifact(
    definition_cid, invocation_cid, evidence, retention, 1, 65536, 4096, 32,
  ).unwrap()
  let manifest = final_test_local_wire(
    "{\"version\":\"actql-local-result-manifest/0.1\"," +
    "\"unit_definition_cid\":\"" +
    unit_cid +
    "\",\"local_invocation_cid\":\"" +
    invocation_cid +
    (if table {
      "\",\"results\":{},\"table_inputs\":{\"rows\":\""
    } else {
      "\",\"results\":{\"rows\":\""
    }) +
    @run_publication.publication_contract_identity(artifact) +
    "\"}}",
  )
  @run_publication.admit_captured_local_effect_source(
    source,
    definition,
    invocation,
    manifest,
    artifact,
    @run_publication.result_ordering_derivation_contract(evidence),
    @run_publication.result_ordering_evidence_contract(evidence),
    retention,
    65536,
    4096,
    32,
  ).unwrap()
}

///|
fn final_test_preview_wire(
  chain : CapturedRunTestChain,
  member_cid : String,
  preview_cid : String,
  plan~ : Bool = true,
  artifact_cid~ : String? = None,
  table~ : Bool = false,
) -> String {
  let receipt = @run_publication.publication_contract_json(chain.receipt)
  let value = captured_test_value(receipt)
  let cid = ordering_test_cid("a")
  let raw = "{\"version\":\"actql-effect-preview/0.1\"," +
    "\"sensitivity\":\"private\",\"retention_class\":\"authority-evidence\"," +
    "\"encryption_required\":true,\"program_semantics_cid\":\"" +
    final_test_receipt_field(value, "program_semantics_cid") +
    "\",\"program_definition_cid\":\"" +
    final_test_receipt_field(value, "program_definition_cid") +
    "\",\"invocation_cid\":\"" +
    final_test_receipt_field(value, "invocation_cid") +
    "\",\"run_identity_cid\":\"" +
    @run_publication.publication_contract_identity(chain.run) +
    "\",\"compiled_plan_cid\":\"" +
    final_test_receipt_field(value, "compiled_plan_cid") +
    "\",\"check_environment_cid\":\"" +
    final_test_receipt_field(value, "check_environment_cid") +
    "\",\"authoring_context\":" +
    @run_publication.run_evidence_value_json(chain.authoring) +
    ",\"barrier_provenance_cids\":[],\"model_derived\":false," +
    "\"model_task_contract_cids\":[],\"model_invocation_evidence_cids\":[]," +
    "\"model_response_artifact_cids\":[],\"effects\":[{" +
    "\"effect_id\":\"WriteOne\",\"effect_kind\":\"" +
    (if table { "store" } else { "update" }) +
    "\"," +
    "\"target\":\"Object\",\"mapping\":\"mapping:fixture\"," +
    "\"resolved_mapping_contract_cid\":\"" +
    cid +
    "\",\"effect_identity_cid\":\"" +
    cid +
    (if plan { "\",\"effect_plan_logical_cid\":\"" + cid } else { "" }) +
    "\"," +
    (if table { "\"source_table_input\"" } else { "\"source_result\"" }) +
    ":\"rows\",\"result_artifact_cid\":\"" +
    artifact_cid.unwrap_or(
      @run_publication.publication_contract_identity(
        final_test_source_artifact(chain, table~),
      ),
    ) +
    "\",\"preview_strength\":\"full_diff\",\"source_binding_cid\":\"" +
    cid +
    "\",\"capability_evidence_cid\":\"" +
    cid +
    "\",\"authority_scope_cid\":\"" +
    cid +
    "\",\"write_footprint\":{\"kind\":\"exact_targets\"," +
    "\"resource_identity_scheme_cid\":\"" +
    cid +
    "\",\"provider_namespace\":\"provider\"," +
    "\"provider_boundary_cid\":\"" +
    cid +
    "\",\"resource_kind\":\"Object\"," +
    "\"provider_object_identity_cids\":[\"" +
    ordering_test_cid("1") +
    "\"]},\"count\":0,\"max_items\":1," +
    "\"required_permissions\":[\"write\"],\"approval\":\"none\"," +
    "\"on_item_failure\":\"halt\",\"changes\":[],\"row_order\":[]," +
    "\"effect_member_preview_cid\":\"" +
    member_cid +
    "\",\"executed\":false}],\"executed\":false," +
    "\"effect_preview_cid\":\"" +
    preview_cid +
    "\"}"
  captured_test_wire(captured_test_value(raw))
}

///|
fn final_test_preview(
  chain : CapturedRunTestChain,
  plan~ : Bool = true,
  artifact_cid~ : String? = None,
  table~ : Bool = false,
) -> @run_publication.EffectPreviewIdentity {
  let placeholder = ordering_test_cid("a")
  let (_, members) = match
    @run_publication.derive_effect_preview_identities(
      final_test_preview_wire(
        chain,
        placeholder,
        placeholder,
        plan~,
        artifact_cid~,
        table~,
      ),
      65536,
      4096,
      32,
    ) {
    Ok(value) => value
    Err(issue) =>
      match issue {
        PreviewShape(_) => abort("Preview derivation: shape")
        InvalidMember => abort("Preview derivation: member")
        RowInventoryMismatch(_) => abort("Preview derivation: inventory")
        RowIdentityMismatch(_, _) => abort("Preview derivation: row")
        MemberIdentityMismatch(_) =>
          abort("Preview derivation: member identity")
        PreviewIdentityMismatch => abort("Preview derivation: identity")
        RunBindingMismatch => abort("Preview derivation: run")
        AuthoringBindingMismatch => abort("Preview derivation: authoring")
        AuthoringIdentityMismatch =>
          abort("Preview derivation: authoring identity")
        Encoding => abort("Preview derivation: encoding")
      }
  }
  let (preview_cid, _) = @run_publication.derive_effect_preview_identities(
    final_test_preview_wire(
      chain,
      members[0],
      placeholder,
      plan~,
      artifact_cid~,
      table~,
    ),
    65536,
    4096,
    32,
  ).unwrap()
  @run_publication.admit_effect_preview_identity(
    final_test_preview_wire(
      chain,
      members[0],
      preview_cid,
      plan~,
      artifact_cid~,
      table~,
    ),
    @run_publication.publication_contract_identity(chain.run),
    @run_publication.run_evidence_value_identity(chain.authoring),
    65536,
    4096,
    32,
  ).unwrap()
}

///|
/// Synthetic reference-closure fixture only. The plan payload and logical CID
/// are not an admitted AoA plan; product capture must supply that proof.
fn final_test_captured_with_plan_inventory(
  chain : CapturedRunTestChain,
  plans_wire : String,
  plan_cids_wire : String,
) -> @run_publication.PublicationContract {
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let effect_free = @run_publication.issue_effect_free_captured_run(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    [snapshot],
    [],
    chain.authoring,
    chain.models,
    65536,
    4096,
    32,
  ).unwrap()
  let value = captured_test_value(
    @run_publication.publication_contract_json(effect_free),
  )
  let context = @json.object_field(value, "effect_context").unwrap()
  let context_body = @json.object_without_field(context, "effect_context_cid").unwrap()
  let context_body_wire = captured_test_wire(context_body)
    .replace(
      old="\"effect_plan_logical_cids\":{}",
      new="\"effect_plan_logical_cids\":" + plan_cids_wire,
    )
    .replace(old="\"effect_plans\":{}", new="\"effect_plans\":" + plans_wire)
    .replace(old="\"effects\":{}", new="\"effects\":{\"WriteOne\":{}}")
    .replace(
      old="\"effect_source_artifacts\":{}",
      new="\"effect_source_artifacts\":{\"WriteOne\":" +
        @run_publication.publication_contract_json(
          final_test_source_artifact(chain),
        ) +
        "}",
    )
    .replace(
      old="\"effect_source_holding_cids\":{}",
      new="\"effect_source_holding_cids\":{\"WriteOne\":\"" +
        @run_publication.effect_source_artifact_holding_cid(
          final_test_source_artifact(chain),
          "WriteOne",
          @run_publication.publication_contract_identity(chain.run),
          ordering_test_cid("d"),
        ).unwrap() +
        "\"}",
    )
    .replace(
      old="\"effect_source_local_inventory\":{}",
      new="\"effect_source_local_inventory\":{\"WriteOne\":" +
        @run_publication.captured_local_effect_source_json(
          final_test_local_source(
            chain,
            final_test_source(chain, final_test_preview(chain)),
          ),
          65536,
          4096,
          32,
        ).unwrap() +
        "}",
    )
  let context_value = captured_test_value(context_body_wire)
  let context_cid = @json.cid_value(context_value, 65536, 4096, 32) catch {
    _ => abort("Invalid Effect Context identity")
  }
  let effect_context = context_body_wire.replace(
    old="{\"authoring_context\":",
    new="{\"effect_context_cid\":\"" + context_cid + "\",\"authoring_context\":",
  )
  let body = @json.object_without_field(value, "captured_run_cid").unwrap()
  let final_body = captured_test_wire(body).replace(
    old=captured_test_wire(context),
    new=effect_context,
  )
  @run_publication.seal_publication_contract(
    "captured_run", final_body, 65536, 4096, 32,
  ).unwrap()
}

///|
fn final_test_captured(
  chain : CapturedRunTestChain,
  table~ : Bool = false,
) -> @run_publication.PublicationContract {
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let preview = final_test_preview(chain, plan=!table, table~)
  let source = final_test_source(chain, preview, table~)
  @run_publication.issue_effectful_captured_run(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    [snapshot],
    [source],
    [final_test_local_source(chain, source, table~)],
    [],
    chain.authoring,
    chain.models,
    preview,
    if table {
      []
    } else {
      [("WriteOne", "{}")]
    },
    65536,
    4096,
    32,
  ).unwrap()
}

///|
test "measured Effect capture keeps the selected codec and workspace" {
  let chain = captured_run_test_chain()
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let preview = final_test_preview(chain, plan=true)
  let source = final_test_source(chain, preview)
  let local_source = final_test_local_source(chain, source)
  let prepared = @run_publication.prepare_captured_effect_dependency_inventory(
    [],
    [],
    4096,
    32,
    _ => true,
  ).unwrap()
  let geometry = @run_publication.prepared_captured_effect_dependency_inventory_geometry(
    prepared,
  )
  let inventory = @run_publication.issue_prepared_captured_effect_dependency_inventory(
    prepared,
    _ => true,
  ).unwrap()
  let make = fn(workspace) {
    @run_publication.prepare_original_effectful_capture_plan(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      [snapshot],
      [source],
      [local_source],
      [],
      chain.authoring,
      chain.models,
      preview,
      ["WriteOne"],
      ["{}"],
      inventory,
      geometry,
      [],
      65536,
      4096,
      32,
      _ => true,
      original_limits=Some((65536, 4096, 32, workspace)),
    ).unwrap()
  }
  let refused = @run_publication.start_planned_captured_run(make(15)).unwrap()
  assert_true(refused.advance(1) is Err(CaptureIssuanceEncoding))
  let plan = make(65536)
  let extent = @run_publication.capture_construction_layout_facts(plan).unwrap()
  assert_eq(extent.4, 1)
  let issuer = @run_publication.start_planned_captured_run(plan).unwrap()
  assert_eq(
    @run_publication.captured_run_preparation_limits(issuer),
    Some((65536, 4096, 32)),
  )
  assert_true(@run_publication.start_planned_captured_run(plan) is None)
  let mut done = false
  for _ in 0..<512 {
    if issuer.advance(64).unwrap().0 {
      done = true
      break
    }
  }
  assert_true(done)
  let actual = issuer.finish_retained().unwrap()
  let original = final_test_captured(chain)
  assert_eq(
    @run_publication.publication_contract_json(actual),
    @run_publication.publication_contract_json(original),
  )
  assert_eq(
    @run_publication.publication_contract_identity(actual),
    @run_publication.publication_contract_identity(original),
  )
}

///|
test "Result-bound source holding requires exact physical and semantic facts" {
  let chain = captured_run_test_chain()
  let artifact = final_test_source_artifact(chain)
  let preview = final_test_preview(
    chain,
    artifact_cid=Some(
      @run_publication.publication_contract_identity(chain.artifact),
    ),
  )
  let source = @run_publication.admit_captured_effect_source_from_result(
    preview,
    0,
    chain.invocation,
    artifact,
    chain.artifact,
    ordering_test_cid("d"),
  ).unwrap()
  assert_eq(
    @run_publication.captured_effect_source_artifact_cid(source),
    @run_publication.publication_contract_identity(artifact),
  )
  assert_true(
    @run_publication.captured_effect_source_matches_result_facts(
      source,
      chain.artifact,
      "rows",
    ),
  )
  assert_true(
    @run_publication.admit_captured_effect_source_artifact(
      preview,
      0,
      chain.invocation,
      artifact,
      ordering_test_cid("d"),
    )
    is Err(_),
  )
  assert_true(
    @run_publication.captured_effect_source_inventory_from_results_valid(
      preview,
      [0],
      [artifact],
      [chain.artifact],
    ),
  )
  assert_false(
    @run_publication.captured_effect_source_inventory_from_results_valid(
      preview,
      [0, 0],
      [artifact, artifact],
      [chain.artifact, chain.artifact],
    ),
  )
  assert_false(
    @run_publication.captured_effect_source_inventory_from_results_valid(
      preview,
      [0],
      [artifact],
      [],
    ),
  )
  let foreign = captured_run_test_chain(
    logical_cid=Some(ordering_test_cid("f")),
  )
  assert_true(
    @run_publication.admit_captured_effect_source_from_result(
      preview,
      0,
      chain.invocation,
      artifact,
      foreign.artifact,
      ordering_test_cid("d"),
    )
    is Err(_),
  )
  assert_false(
    @run_publication.captured_effect_source_inventory_from_results_valid(
      preview,
      [0],
      [artifact],
      [foreign.artifact],
    ),
  )
  assert_true(
    @run_publication.admit_captured_effect_source_from_result(
      preview,
      0,
      chain.invocation,
      artifact,
      chain.artifact,
      ordering_test_cid("e"),
    )
    is Err(_),
  )
}

///|
test "Effectful capture issuer owns its exact Preview plan inventory" {
  let chain = captured_run_test_chain()
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let preview = final_test_preview(chain)
  let issue = fn(
    plans : Array[(String, String)],
    identity : @run_publication.EffectPreviewIdentity,
  ) {
    let source = final_test_source(chain, preview)
    @run_publication.issue_effectful_captured_run(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      [snapshot],
      [source],
      [final_test_local_source(chain, source)],
      [],
      chain.authoring,
      chain.models,
      identity,
      plans,
      65536,
      4096,
      32,
    )
  }
  assert_true(issue([("WriteOne", "{}")], preview) is Ok(_))
  assert_true(
    issue([], preview) is Err(CaptureIssuanceInventoryMismatch("effect_plans")),
  )
  assert_true(
    issue([("Foreign", "{}")], preview)
    is Err(CaptureIssuanceInventoryMismatch("effect_plans")),
  )
  assert_true(
    issue([("WriteOne", "{}"), ("WriteOne", "{}")], preview)
    is Err(CaptureIssuanceInventoryMismatch("effect_plans")),
  )
  assert_true(
    issue([("WriteOne", "{")], preview)
    is Err(CaptureIssuanceInvalidRows("effect_plans")),
  )
  let command = final_test_preview(chain, plan=false)
  assert_true(issue([], command) is Ok(_))
  assert_true(
    issue([("WriteOne", "{}")], command)
    is Err(CaptureIssuanceInventoryMismatch("effect_plans")),
  )
  let foreign_artifact = final_test_preview(
    chain,
    artifact_cid=Some(ordering_test_cid("f")),
  )
  assert_true(
    issue([("WriteOne", "{}")], foreign_artifact)
    is Err(CaptureIssuanceInventoryMismatch("effect_source_artifacts")),
  )
}

///|
test "Result-bound Preview survives capture without changing physical custody" {
  let chain = captured_run_test_chain()
  let physical_preview = final_test_preview(chain, plan=false)
  let physical = final_test_source_artifact(chain)
  let initial_source = final_test_source(chain, physical_preview)
  let local_evidence = final_test_local_source(chain, initial_source)
  let local_value = captured_test_value(
    @run_publication.captured_local_effect_source_json(
      local_evidence, 65536, 4096, 32,
    ).unwrap(),
  )
  let result = @run_publication.admit_publication_contract(
    "result_artifact",
    captured_test_wire(@json.object_field(local_value, "artifact").unwrap()),
    65536,
    4096,
    32,
  ).unwrap()
  let preview = final_test_preview(
    chain,
    plan=false,
    artifact_cid=Some(@run_publication.publication_contract_identity(result)),
  )
  let source = @run_publication.admit_captured_effect_source_from_result(
    preview,
    0,
    chain.invocation,
    physical,
    result,
    ordering_test_cid("d"),
  ).unwrap()
  assert_true(
    @run_publication.captured_effect_source_matches_preview(
      preview,
      0,
      chain.invocation,
      source,
      local_evidence,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    ),
  )
  assert_false(
    @run_publication.captured_effect_source_matches_preview(
      preview,
      0,
      chain.invocation,
      source,
      local_evidence,
      ordering_test_cid("e"),
      65536,
      4096,
      32,
    ),
  )
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let captured = @run_publication.issue_effectful_captured_run(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    [snapshot],
    [source],
    [local_evidence],
    [],
    chain.authoring,
    chain.models,
    preview,
    [],
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    @run_publication.validate_effectful_computation_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      65536,
      4096,
      32,
    )
    is Ok(_),
  )
  let recovered = @run_publication.admit_captured_effect_source_from_capture(
    preview,
    0,
    chain.invocation,
    physical,
    captured,
    ordering_test_cid("d"),
    65536,
    4096,
    32,
  ).unwrap()
  let semantic_result = @run_publication.captured_effect_source_result_from_capture(
    preview,
    0,
    chain.invocation,
    recovered,
    captured,
    ordering_test_cid("d"),
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_identity(semantic_result),
    @run_publication.publication_contract_identity(result),
  )
  assert_true(
    @run_publication.captured_effect_source_result_from_capture(
      preview,
      0,
      chain.invocation,
      recovered,
      captured,
      ordering_test_cid("e"),
      65536,
      4096,
      32,
    )
    is Err(_),
  )
  assert_eq(
    @run_publication.captured_effect_source_artifact_cid(recovered),
    @run_publication.publication_contract_identity(physical),
  )
  assert_eq(
    @run_publication.captured_effect_source_holding_cid(recovered),
    @run_publication.captured_effect_source_holding_cid(initial_source),
  )
  assert_true(
    @run_publication.captured_effect_source_inventory_from_capture_valid(
      preview,
      [0],
      [physical],
      chain.invocation,
      captured,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    ),
  )
  for indices in [[], [0, 0], [1]] {
    assert_false(
      @run_publication.captured_effect_source_inventory_from_capture_valid(
        preview,
        indices,
        indices.map(_ => physical),
        chain.invocation,
        captured,
        ordering_test_cid("d"),
        65536,
        4096,
        32,
      ),
    )
  }
  let foreign = final_test_preview(
    chain,
    plan=false,
    artifact_cid=Some(ordering_test_cid("f")),
  )
  assert_true(
    @run_publication.admit_captured_effect_source_from_capture(
      foreign,
      0,
      chain.invocation,
      physical,
      captured,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    )
    is Err(_),
  )
  let changed_holding = final_test_reseal_captured_context(
    captured,
    "\"effect_source_holding_cids\":{\"WriteOne\":\"" +
    @run_publication.captured_effect_source_holding_cid(source) +
    "\"}",
    "\"effect_source_holding_cids\":{\"WriteOne\":\"" +
    ordering_test_cid("f") +
    "\"}",
  )
  assert_true(
    @run_publication.admit_captured_effect_source_from_capture(
      preview,
      0,
      chain.invocation,
      physical,
      changed_holding,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    )
    is Err(_),
  )
}

///|
fn final_test_reseal_captured_context(
  captured : @run_publication.PublicationContract,
  old : String,
  new : String,
) -> @run_publication.PublicationContract {
  let value = captured_test_value(
    @run_publication.publication_contract_json(captured),
  )
  let context = @json.object_field(value, "effect_context").unwrap()
  let context_body = @json.object_without_field(context, "effect_context_cid").unwrap()
  let altered = captured_test_value(
    captured_test_wire(context_body).replace(old~, new~),
  )
  let cid = @json.cid_value(altered, 65536, 4096, 32) catch {
    _ => abort("Invalid altered Effect Context")
  }
  let complete = @json.object_with_string_field(
    altered, "effect_context_cid", cid,
  ).unwrap()
  let captured_body = @json.object_without_field(value, "captured_run_cid").unwrap()
  @run_publication.seal_publication_contract(
    "captured_run",
    captured_test_wire(captured_body).replace(
      old=captured_test_wire(context),
      new=captured_test_wire(complete),
    ),
    65536,
    4096,
    32,
  ).unwrap()
}

///|
test "Effectful capture re-admits the exact local source inventory" {
  let chain = captured_run_test_chain()
  let captured = final_test_captured(chain)
  let preview = final_test_preview(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let check = fn(candidate : @run_publication.PublicationContract) {
    @run_publication.admit_effectful_final_run_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      candidate,
      preview,
      set_wire,
      member_wires,
      final_test_receipt_wire(chain.receipt, preview, set_cid, candidate),
      65536,
      4096,
      32,
    )
  }
  assert_true(check(captured) is Ok(_))
  let foreign_name = final_test_reseal_captured_context(
    captured, "\"result_name\":\"rows\"", "\"result_name\":\"foreign\"",
  )
  assert_true(check(foreign_name) is Err(_))
  let foreign_member = final_test_reseal_captured_context(
    captured, "\"effect_source_local_inventory\":{\"WriteOne\":", "\"effect_source_local_inventory\":{\"Foreign\":",
  )
  assert_true(check(foreign_member) is Err(_))
}

///|
test "Effectful capture re-admits a private Table source without a Result alias" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain, plan=false, table=true)
  let source = final_test_source(chain, preview, table=true)
  let local_evidence = final_test_local_source(chain, source, table=true)
  let captured = final_test_captured(chain, table=true)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let check = (candidate : @run_publication.PublicationContract) => {
    @run_publication.admit_effectful_final_run_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      candidate,
      preview,
      set_wire,
      member_wires,
      final_test_receipt_wire(chain.receipt, preview, set_cid, candidate),
      65536,
      4096,
      32,
    )
  }
  assert_true(check(captured) is Ok(_))
  assert_true(
    @run_publication.captured_effect_source_matches_preview(
      preview,
      0,
      chain.invocation,
      source,
      local_evidence,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    ),
  )
  let restored = @run_publication.admit_captured_effect_source_from_capture(
    preview,
    0,
    chain.invocation,
    final_test_source_artifact(chain, table=true),
    captured,
    ordering_test_cid("d"),
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.captured_effect_source_holding_cid(restored),
    @run_publication.captured_effect_source_holding_cid(source),
  )
  let artifact = @run_publication.captured_effect_source_table_input_from_capture(
    preview,
    0,
    chain.invocation,
    restored,
    captured,
    ordering_test_cid("d"),
    65536,
    4096,
    32,
  ).unwrap()
  let local_value = captured_test_value(
    @run_publication.captured_local_effect_source_json(
      local_evidence, 65536, 4096, 32,
    ).unwrap(),
  )
  let stored_artifact = @json.object_field(local_value, "artifact").unwrap()
  assert_eq(
    @run_publication.publication_contract_json(artifact),
    captured_test_wire(stored_artifact),
  )
  assert_true(
    @run_publication.captured_effect_source_result_from_capture(
      preview,
      0,
      chain.invocation,
      restored,
      captured,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    )
    is Err(_),
  )
  assert_true(
    @run_publication.captured_effect_source_table_input_from_capture(
      final_test_preview(chain),
      0,
      chain.invocation,
      restored,
      captured,
      ordering_test_cid("d"),
      65536,
      4096,
      32,
    )
    is Err(_),
  )
  for
    (old, replacement) in [
      ("\"source_table_input\":\"rows\"", "\"source_result\":\"rows\""),
      (
        "\"effect_source_local_inventory\":{\"WriteOne\":", "\"effect_source_local_inventory\":{\"Foreign\":",
      ),
    ] {
    assert_true(
      check(final_test_reseal_captured_context(captured, old, replacement))
      is Err(_),
    )
  }
  let definition = @json.object_field(local_value, "definition").unwrap()
  let invocation = @json.object_field(local_value, "invocation").unwrap()
  let manifest = @json.object_field(local_value, "manifest").unwrap()
  let derivation = @run_publication.admit_publication_contract(
    "derivation_evidence",
    captured_test_wire(@json.object_field(local_value, "derivation").unwrap()),
    65536,
    4096,
    32,
  ).unwrap()
  let ordering = @run_publication.admit_publication_contract(
    "ordering_evidence",
    captured_test_wire(@json.object_field(local_value, "ordering").unwrap()),
    65536,
    4096,
    32,
  ).unwrap()
  let retention = @run_publication.admit_publication_contract(
    "result_retention_policy",
    captured_test_wire(@json.object_field(local_value, "retention").unwrap()),
    65536,
    4096,
    32,
  ).unwrap()
  let manifest_body = captured_test_wire(
    @json.object_without_field(manifest, "self_cid").unwrap(),
  )
  let private_map = captured_test_wire(
    @json.object_field(manifest, "table_inputs").unwrap(),
  )
  // Re-seal every changed Manifest: rejection must not rely on a stale hash.
  for
    changed in [
      manifest_body.replace(old="\"table_inputs\":" + private_map + ",", new=""),
      manifest_body
      .replace(old="\"results\":{}", new="\"results\":" + private_map)
      .replace(old="\"table_inputs\":" + private_map + ",", new=""),
      manifest_body.replace(
        old="\"table_inputs\":" + private_map,
        new="\"table_inputs\":{}",
      ),
      manifest_body.replace(
        old="\"unit_definition_cid\":\"" + ordering_test_cid("1") + "\"",
        new="\"unit_definition_cid\":\"" + ordering_test_cid("f") + "\"",
      ),
    ] {
    assert_true(
      @run_publication.admit_captured_local_effect_source(
        source,
        captured_test_wire(definition),
        captured_test_wire(invocation),
        final_test_local_wire(changed),
        artifact,
        derivation,
        ordering,
        retention,
        65536,
        4096,
        32,
      )
      is Err(_),
    )
  }
}

///|
fn final_test_receipts(
  preview : @run_publication.EffectPreviewIdentity,
) -> (String, Array[String], String) {
  let preview_cid = @run_publication.effect_preview_semantic_identity(preview)
  let member_cid = @run_publication.effect_preview_member_identity(preview, 0).unwrap()
  let member_receipt = @run_publication.seal_publication_contract(
    "effect_apply_receipt",
    "{\"version\":\"actql-effect-apply-receipt/0.1\"," +
    "\"run_identity_cid\":\"" +
    @run_publication.effect_preview_run_identity(preview) +
    "\"," +
    "\"effect_preview_cid\":\"" +
    preview_cid +
    "\",\"effect_member_preview_cid\":\"" +
    member_cid +
    "\",\"rows\":[],\"status\":\"applied\"}",
    65536,
    4096,
    32,
  ).unwrap()
  let set = @run_publication.seal_publication_contract(
    "effect_set_apply_receipt",
    "{\"version\":\"actql-effect-set-apply-receipt/0.1\"," +
    "\"effect_preview_cid\":\"" +
    preview_cid +
    "\",\"apply_policy\":\"attempt_all\",\"effects\":[{" +
    "\"effect_id\":\"WriteOne\",\"effect_member_preview_cid\":\"" +
    member_cid +
    "\",\"state\":\"applied\",\"replayed\":false," +
    "\"member_receipt_cid\":\"" +
    @run_publication.publication_contract_identity(member_receipt) +
    "\"}],\"status\":\"applied\"}",
    65536,
    4096,
    32,
  ).unwrap()
  (
    @run_publication.publication_contract_json(set),
    [@run_publication.publication_contract_json(member_receipt)],
    @run_publication.publication_contract_identity(set),
  )
}

///|
fn final_test_receipt_wire(
  computation : @run_publication.PublicationContract,
  preview : @run_publication.EffectPreviewIdentity,
  set_cid : String,
  captured : @run_publication.PublicationContract,
) -> String {
  let body = @json.object_without_field(
    captured_test_value(@run_publication.publication_contract_json(computation)),
    "receipt_identity_cid",
  ).unwrap()
  let wire = captured_test_wire(body).replace(
    old="{\"aoa_ir_version\":",
    new="{\"effect_preview_cid\":\"" +
      @run_publication.effect_preview_semantic_identity(preview) +
      "\",\"effect_set_apply_receipt_cid\":\"" +
      set_cid +
      "\",\"captured_run_cid\":\"" +
      @run_publication.publication_contract_identity(captured) +
      "\",\"aoa_ir_version\":",
  )
  @run_publication.publication_contract_json(
    @run_publication.seal_publication_contract(
      "run_receipt", wire, 65536, 4096, 32,
    ).unwrap(),
  )
}

///|
fn final_test_reseal_receipt(
  wire : String,
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "run_receipt",
    captured_test_wire(
      @json.object_without_field(
        captured_test_value(wire),
        "receipt_identity_cid",
      ).unwrap(),
    ),
    65536,
    4096,
    32,
  ).unwrap()
}

///|
test "final Effectful Receipt references one exact prior chain" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let final_receipt = @run_publication.admit_effectful_final_receipt_references(
    chain.run,
    chain.receipt,
    captured,
    preview,
    set_wire,
    member_wires,
    final_wire,
    65536,
    4096,
    32,
  ).unwrap()
  let complete = @run_publication.admit_effectful_final_run_evidence_chain(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    set_wire,
    member_wires,
    final_wire,
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_identity(complete),
    @run_publication.publication_contract_identity(final_receipt),
  )
  let issued = @run_publication.issue_effectful_final_run_receipt(
    chain.run,
    chain.receipt,
    captured,
    preview,
    set_wire,
    member_wires,
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_identity(issued),
    @run_publication.publication_contract_identity(final_receipt),
  )
  assert_true(
    @run_publication.issue_effectful_final_run_receipt(
      chain.run,
      issued,
      captured,
      preview,
      set_wire,
      member_wires,
      65536,
      4096,
      32,
    )
    is Err(InvalidComputation),
  )
  assert_true(
    @run_publication.publication_contract_identity(final_receipt) !=
    @run_publication.publication_contract_identity(chain.receipt),
  )
  assert_eq(
    @run_publication.effect_preview_member_plan_cid(preview, 0),
    Some(ordering_test_cid("a")),
  )
  let foreign_wire = final_wire.replace(
    old="\"captured_run_cid\":\"" +
      @run_publication.publication_contract_identity(captured) +
      "\"",
    new="\"captured_run_cid\":\"" + ordering_test_cid("f") + "\"",
  )
  let foreign = final_test_reseal_receipt(foreign_wire)
  assert_true(
    @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      @run_publication.publication_contract_json(foreign),
      65536,
      4096,
      32,
    )
    is Err(ForeignFinalReference("captured_run_cid")),
  )
}

///|
test "Effectful publication index binds the final Receipt, not computation" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let final_receipt = @run_publication.admit_publication_contract(
    "run_receipt", final_wire, 65536, 4096, 32,
  ).unwrap()
  let request = @run_publication.issue_publication_request(
    chain.run,
    [chain.definition],
    "namespace-a",
    ordering_test_cid("1"),
    ordering_test_cid("2"),
    ordering_test_cid("3"),
    "2026-09-18T00:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let attempt = @run_publication.issue_publication_attempt(
    request,
    chain.run,
    "effect-attempt",
    ordering_test_cid("4"),
    None,
    "2026-09-18T00:00:01.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let binding = @run_publication.seal_publication_contract(
    "durable_result_binding",
    "{\"version\":\"actql-durable-result-binding/0.1\"," +
    "\"run_definition_cid\":\"" +
    @run_publication.publication_contract_identity(chain.run) +
    "\",\"result_definition_cid\":\"" +
    @run_publication.publication_contract_identity(chain.definition) +
    "\",\"invocation_cid\":\"" +
    @run_publication.publication_contract_identity(chain.invocation) +
    "\",\"logical_result_cid\":\"" +
    ordering_test_cid("5") +
    "\",\"result_schema_cid\":\"" +
    ordering_test_cid("6") +
    "\",\"ordering_evidence_cid\":\"" +
    ordering_test_cid("7") +
    "\",\"codec_contract_cid\":\"" +
    ordering_test_cid("8") +
    "\",\"result_fields\":[\"answer\"]," +
    "\"material_generation_cid\":\"" +
    ordering_test_cid("9") +
    "\",\"store_authority_cid\":\"" +
    ordering_test_cid("a") +
    "\",\"effective_retention_policy_cid\":\"" +
    ordering_test_cid("b") +
    "\",\"row_count\":0,\"byte_count\":0," +
    "\"physical_sha256\":\"" +
    "0".repeat(64) +
    "\"}",
    65536,
    4096,
    32,
  ).unwrap()
  let index = @run_publication.issue_public_index_entry(
    chain.run,
    chain.invocation,
    chain.manifest,
    final_receipt,
    captured,
    [binding],
    request,
    attempt,
    "2026-09-18T00:00:02.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    @run_publication.validate_effectful_publication_commit(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      final_wire,
      request,
      attempt,
      index,
      65536,
      4096,
      32,
    )
    is Ok(_),
  )
  let prepared = @run_publication.prepare_saved_captured_effect_run(
    captured, 65536, 4096, 32,
  ).unwrap()
  assert_true(
    @run_publication.validate_effectful_publication_commit(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      final_wire,
      request,
      attempt,
      index,
      final_wire.length(),
      4096,
      32,
      prepared_capture=Some(prepared),
    )
    is Ok(_),
  )
  let wrong_index = @run_publication.issue_public_index_entry(
    chain.run,
    chain.invocation,
    chain.manifest,
    chain.receipt,
    captured,
    [binding],
    request,
    attempt,
    "2026-09-18T00:00:02.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    @run_publication.validate_effectful_publication_commit(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      final_wire,
      request,
      attempt,
      wrong_index,
      65536,
      4096,
      32,
    )
    is Err(Index(CommitReferenceMismatch("index.run_receipt_cid"))),
  )
  assert_true(
    @run_publication.validate_effectful_publication_commit(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      final_wire,
      request,
      attempt,
      wrong_index,
      final_wire.length(),
      4096,
      32,
      prepared_capture=Some(prepared),
    )
    is Err(Index(CommitReferenceMismatch("index.run_receipt_cid"))),
  )
}

///|
test "final Effectful Receipt rejects foreign set and Preview references" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  for
    (field, expected) in [
      (
        "effect_preview_cid",
        @run_publication.effect_preview_semantic_identity(preview),
      ),
      ("effect_set_apply_receipt_cid", set_cid),
    ] {
    let foreign = final_test_reseal_receipt(
      final_wire.replace(
        old="\"" + field + "\":\"" + expected + "\"",
        new="\"" + field + "\":\"" + ordering_test_cid("f") + "\"",
      ),
    )
    let issue = @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      @run_publication.publication_contract_json(foreign),
      65536,
      4096,
      32,
    )
    match issue {
      Err(ForeignFinalReference(actual)) => assert_eq(actual, field)
      _ => abort("Expected the exact foreign final reference")
    }
  }
}

///|
test "final Effectful Receipt cannot rewrite computation evidence" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let original = final_test_receipt_field(
    captured_test_value(final_wire),
    "program_semantics_cid",
  )
  let altered = final_test_reseal_receipt(
    final_wire.replace(
      old="\"program_semantics_cid\":\"" + original + "\"",
      new="\"program_semantics_cid\":\"" + ordering_test_cid("f") + "\"",
    ),
  )
  assert_true(
    @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      @run_publication.publication_contract_json(altered),
      65536,
      4096,
      32,
    )
    is Err(ChangedComputationEvidence),
  )
}

///|
test "final Effectful Receipt rejects a foreign member outcome" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let foreign_member = member_wires[0].replace(
    old="\"effect_preview_cid\":\"" +
      @run_publication.effect_preview_semantic_identity(preview) +
      "\"",
    new="\"effect_preview_cid\":\"" + ordering_test_cid("f") + "\"",
  )
  assert_true(
    @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      [foreign_member],
      final_wire,
      65536,
      4096,
      32,
    )
    is Err(SetReceipt(_)),
  )
}

///|
test "final Effectful Receipt rejects an unverified captured context" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let original_context = @json.object_field(
    captured_test_value(@run_publication.publication_contract_json(captured)),
    "effect_context",
  ).unwrap()
  let context_cid = final_test_receipt_field(
    original_context, "effect_context_cid",
  )
  let captured_body = @json.object_without_field(
    captured_test_value(@run_publication.publication_contract_json(captured)),
    "captured_run_cid",
  ).unwrap()
  let foreign_captured = @run_publication.seal_publication_contract(
    "captured_run",
    captured_test_wire(captured_body).replace(
      old="\"effect_context_cid\":\"" + context_cid + "\"",
      new="\"effect_context_cid\":\"" + ordering_test_cid("f") + "\"",
    ),
    65536,
    4096,
    32,
  ).unwrap()
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    foreign_captured,
  )
  assert_true(
    @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      foreign_captured,
      preview,
      set_wire,
      member_wires,
      final_wire,
      65536,
      4096,
      32,
    )
    is Err(ForeignEffectContext),
  )
}

///|
test "final Effectful Receipt requires exact captured plan inventories" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  for
    (plans, cids) in [
      ("{}", "{\"WriteOne\":\"" + ordering_test_cid("a") + "\"}"),
      ("{\"WriteOne\":{}}", "{}"),
      (
        "{\"WriteOne\":{},\"Foreign\":{}}",
        "{\"WriteOne\":\"" + ordering_test_cid("a") + "\"}",
      ),
      ("{\"WriteOne\":{}}", "{\"WriteOne\":\"" + ordering_test_cid("f") + "\"}"),
    ] {
    let captured = final_test_captured_with_plan_inventory(chain, plans, cids)
    let final_wire = final_test_receipt_wire(
      chain.receipt,
      preview,
      set_cid,
      captured,
    )
    assert_true(
      @run_publication.admit_effectful_final_receipt_references(
        chain.run,
        chain.receipt,
        captured,
        preview,
        set_wire,
        member_wires,
        final_wire,
        65536,
        4096,
        32,
      )
      is Err(ForeignEffectInventory),
    )
  }
}

///|
test "final Effectful Receipt accepts no invented plan for a planless member" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain, plan=false)
  assert_eq(@run_publication.effect_preview_member_plan_cid(preview, 0), None)
  let captured = final_test_captured_with_plan_inventory(chain, "{}", "{}")
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  assert_true(
    @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      member_wires,
      final_wire,
      65536,
      4096,
      32,
    )
    is Ok(_),
  )
  let invented = final_test_captured_with_plan_inventory(
    chain,
    "{\"WriteOne\":{}}",
    "{\"WriteOne\":\"" + ordering_test_cid("a") + "\"}",
  )
  let invented_final = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    invented,
  )
  assert_true(
    @run_publication.admit_effectful_final_receipt_references(
      chain.run,
      chain.receipt,
      invented,
      preview,
      set_wire,
      member_wires,
      invented_final,
      65536,
      4096,
      32,
    )
    is Err(ForeignEffectInventory),
  )
}

///|
test "Effectful computation chain checks exact captured Result values" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  assert_true(
    @run_publication.validate_effectful_computation_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      65536,
      4096,
      32,
    )
    is Ok(_),
  )
  let holding = @run_publication.effect_source_artifact_holding_cid(
    final_test_source_artifact(chain),
    "WriteOne",
    @run_publication.publication_contract_identity(chain.run),
    ordering_test_cid("d"),
  ).unwrap()
  let foreign_holding = final_test_reseal_captured_context(
    captured,
    holding,
    ordering_test_cid("f"),
  )
  assert_true(
    @run_publication.validate_effectful_computation_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      foreign_holding,
      preview,
      65536,
      4096,
      32,
    )
    is Err(EvidenceInventoryMismatch("captured_effects")),
  )
  assert_true(
    @run_publication.validate_effect_free_run_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      65536,
      4096,
      32,
    )
    is Err(EvidenceNotEffectFree),
  )
  let altered = final_test_reseal_captured_context(
    captured, ",\"row_count\":1}}", ",\"row_count\":2}}",
  )
  assert_true(
    @run_publication.validate_effectful_computation_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      altered,
      preview,
      65536,
      4096,
      32,
    )
    is Err(EvidenceReferenceMismatch("captured_result_payloads")),
  )
  let (set_wire, member_wires, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    altered,
  )
  assert_true(
    @run_publication.admit_effectful_final_run_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      altered,
      preview,
      set_wire,
      member_wires,
      final_wire,
      65536,
      4096,
      32,
    )
    is Err(Computation(EvidenceReferenceMismatch("captured_result_payloads"))),
  )
}

///|
test "Effectful computation chain rejects a foreign captured plan" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured_with_plan_inventory(
    chain,
    "{\"WriteOne\":{}}",
    "{\"WriteOne\":\"" + ordering_test_cid("f") + "\"}",
  )
  assert_true(
    @run_publication.validate_effectful_computation_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      65536,
      4096,
      32,
    )
    is Err(EvidenceInventoryMismatch("captured_effects")),
  )
}

///|
test "Effectful computation chain rejects a foreign source Artifact" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(
    chain,
    artifact_cid=Some(ordering_test_cid("f")),
  )
  let captured = final_test_captured(chain)
  assert_true(
    @run_publication.validate_effectful_computation_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      65536,
      4096,
      32,
    )
    is Err(EvidenceInventoryMismatch("captured_effects")),
  )
}

///|
test "Effect-free commit chain rejects self-identified substituted rows" {
  let chain = captured_run_test_chain()
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let captured = @run_publication.issue_effect_free_captured_run(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    [snapshot],
    [],
    chain.authoring,
    chain.models,
    65536,
    4096,
    32,
  ).unwrap()
  let altered = final_test_reseal_captured_context(
    captured, ",\"row_count\":1}}", ",\"row_count\":2}}",
  )
  assert_true(
    @run_publication.validate_effect_free_run_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      altered,
      65536,
      4096,
      32,
    )
    is Err(EvidenceReferenceMismatch("captured_result_payloads")),
  )
}

///|
test "completion chain retains admitted Set outcomes with its original final Receipt" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, members, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let (receipt, outcomes) = @run_publication.admit_effectful_final_run_evidence_with_outcomes(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    set_wire,
    members,
    final_wire,
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(@run_publication.publication_contract_json(receipt), final_wire)
  assert_eq(@run_publication.effect_set_apply_receipt_disposition(outcomes), 0)
  // The existing fixture has a complete empty row inventory, not an entered row.
  assert_true(
    @run_publication.effect_set_apply_receipt_all_unattempted(outcomes),
  )
}

///|
test "retained public Effect evidence snapshots the admitted chain without reissuing originals" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let prepared_capture = @run_publication.prepare_saved_captured_effect_run(
    captured, 65536, 4096, 32,
  ).unwrap()
  let (set_wire, members, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let definitions = [chain.definition]
  let artifacts = [chain.artifact]
  let derivations = [
    @run_publication.result_ordering_derivation_contract(chain.evidence),
  ]
  let orderings = [
    @run_publication.result_ordering_evidence_contract(chain.evidence),
  ]
  let retentions = [chain.retention]
  let retained = @run_publication.admit_retained_effectful_final_run_evidence(
    chain.run,
    chain.invocation,
    definitions,
    artifacts,
    derivations,
    orderings,
    retentions,
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    set_wire,
    members,
    final_wire,
    65536,
    4096,
    32,
    prepared_capture~,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_json(
      @run_publication.effectful_final_run_evidence_receipt(retained),
    ),
    final_wire,
  )
  assert_true(
    @run_publication.effectful_final_run_evidence_matches_definition(
      retained,
      chain.run,
    ),
  )
  assert_false(
    @run_publication.effectful_final_run_evidence_matches_definition(
      retained,
      chain.artifact,
    ),
  )
  assert_true(
    @run_publication.effectful_final_run_evidence_failed_state(
      retained, "2026-09-18T00:00:00.000Z", 65536, 4096, 32,
    )
    is Err(ActionStatusMismatch),
  )
  // Caller container mutation cannot replace the admitted snapshot. No
  // derivation, ordering, issuer, scope or final Receipt is issued by getters.
  definitions[0] = chain.artifact
  artifacts[0] = chain.definition
  derivations.clear()
  orderings.clear()
  retentions.clear()
  assert_eq(
    @run_publication.publication_contract_json(
      @run_publication.effectful_final_run_evidence_receipt(retained),
    ),
    final_wire,
  )
  assert_true(
    @run_publication.effectful_final_run_evidence_matches_definition(
      retained,
      chain.run,
    ),
  )
  for _ in 0..<10 {
    let outcomes = @run_publication.effectful_final_run_evidence_outcomes(
      retained,
    )
    assert_eq(
      @run_publication.effect_set_apply_receipt_run_status(outcomes),
      "succeeded",
    )
    assert_true(
      @run_publication.effect_set_apply_receipt_all_unattempted(outcomes),
    )
  }
  assert_true(
    @run_publication.admit_retained_effectful_final_run_evidence(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      [],
      [@run_publication.result_ordering_evidence_contract(chain.evidence)],
      [chain.retention],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      members,
      final_wire,
      65536,
      4096,
      32,
      prepared_capture~,
    )
    is Err(ResultEvidence(_)),
  )
}

///|
test "retained Effectful computation transfers SAME checked Result before final publication" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let prepared_capture = @run_publication.prepare_saved_captured_effect_run(
    captured, 65536, 4096, 32,
  ).unwrap()
  let original = @run_publication.admit_retained_effectful_computation(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.retained_effectful_computation_result_count(original),
    1,
  )
  let store = "sha256:" + String::make(64, 'a')
  let holding = original.bind_capture_holding(store).unwrap()
  assert_eq(
    @run_publication.effect_capture_holding_identity(holding),
    @run_publication.effect_computation_record_holding_cid(chain.run, store).unwrap(),
  )
  assert_true(
    physical_equal(
      @run_publication.effect_capture_holding_contract(holding),
      captured,
    ),
  )
  assert_true(original.bind_capture_holding("invalid") is Err(_))
  let snapshot = @run_publication.retained_effectful_computation_result_at(
    original, 0,
  ).unwrap()
  assert_true(
    @run_publication.retained_effectful_computation_result_at(original, -1)
    is None,
  )
  assert_true(
    @run_publication.retained_effectful_computation_result_at(original, 1)
    is None,
  )
  assert_true(
    physical_equal(
      snapshot,
      @run_publication.retained_effectful_computation_result_at(original, 0).unwrap(),
    ),
  )
  assert_eq(
    @run_publication.publication_contract_json(
      @run_publication.captured_result_snapshot_definition(snapshot),
    ),
    @run_publication.publication_contract_json(chain.definition),
  )
  let (_, _, _, rows, bytes) = @run_publication.captured_result_snapshot_payload_identity(
    snapshot,
  )
  assert_eq(rows, 1)
  assert_eq(bytes, 13)
  let snapshot = @run_publication.admit_captured_result_payload(
    snapshot, "[{\"value\":7}]", 65536, 4096, 32,
  ).unwrap()
  let stream = @run_publication.start_captured_result_snapshot_payload(
    snapshot, 65536,
  ).unwrap()
  let chunks = []
  while true {
    match stream.next().unwrap() {
      Some(chunk) => chunks.push(chunk)
      None => break
    }
  }
  assert_eq(chunks.join(""), "[{\"value\":7}]")
  assert_true(stream.next() is Err(_))
  stream.cancel()
  let (set_wire, members, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let receipt = @run_publication.admit_publication_contract(
    "run_receipt", final_wire, 65536, 4096, 32,
  ).unwrap()
  let derivations = [
    @run_publication.result_ordering_derivation_contract(chain.evidence),
  ]
  let orderings = [
    @run_publication.result_ordering_evidence_contract(chain.evidence),
  ]
  let finalized = @run_publication.admit_retained_effectful_final_run_evidence(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    derivations,
    orderings,
    [chain.retention],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    set_wire,
    members,
    final_wire,
    65536,
    4096,
    32,
    prepared_capture~,
    computation=Some(original),
  ).unwrap()
  // Legitimately re-admitted canonical DATA need not be pointer-identical.
  let re_admitted = @run_publication.admit_publication_contract(
    "result_definition",
    @run_publication.publication_contract_json(chain.definition),
    65536,
    4096,
    32,
  ).unwrap()
  @run_publication.validate_retained_effectful_publication_materials(
    finalized,
    chain.run,
    chain.invocation,
    [re_admitted],
    [chain.artifact],
    derivations,
    orderings,
    [chain.retention],
    chain.manifest,
    receipt,
    captured,
  ).unwrap()
  assert_true(
    @run_publication.validate_retained_effectful_publication_materials(
      finalized,
      chain.run,
      chain.invocation,
      [chain.artifact],
      [chain.artifact],
      derivations,
      orderings,
      [chain.retention],
      chain.manifest,
      receipt,
      captured,
    )
    is Err(_),
  )
  assert_true(
    @run_publication.admit_retained_effectful_final_run_evidence(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      derivations,
      orderings,
      [chain.retention],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      members,
      final_wire,
      65536,
      4095,
      32,
      prepared_capture~,
      computation=Some(original),
    )
    is Err(_),
  )
}

///|
test "retained computation rejects foreign chains and serializer failure keeps original snapshot" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let original = @run_publication.admit_retained_effectful_computation(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    65536,
    4096,
    32,
  ).unwrap()
  let snapshot = @run_publication.retained_effectful_computation_result_at(
    original, 0,
  ).unwrap()
  assert_true(
    @run_publication.admit_retained_effectful_computation(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.artifact,
      captured,
      preview,
      65536,
      4096,
      32,
    )
    is Err(_),
  )
  assert_true(
    @run_publication.admit_retained_effectful_computation(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      65536,
      1,
      32,
    )
    is Err(_),
  )
  assert_true(
    @run_publication.admit_captured_result_payload(
      snapshot, "[{\"value\":8}]", 65536, 4096, 32,
    )
    is Err(_),
  )
  let rows = @run_publication.admit_captured_result_payload(
    snapshot, "[{\"value\":7}]", 65536, 4096, 32,
  ).unwrap()
  let short = @run_publication.start_captured_result_snapshot_payload(rows, 1).unwrap()
  assert_true(short.next() is Err(_))
  assert_true(short.next() is Err(_))
  short.cancel()
  let cancelled = @run_publication.start_captured_result_snapshot_payload(
    rows, 65536,
  ).unwrap()
  cancelled.next().unwrap() |> ignore
  cancelled.cancel()
  assert_true(cancelled.next() is Err(_))
  assert_true(
    physical_equal(
      snapshot,
      @run_publication.retained_effectful_computation_result_at(original, 0).unwrap(),
    ),
  )
  let (_, _, _, rows, bytes) = @run_publication.captured_result_snapshot_payload_identity(
    snapshot,
  )
  assert_eq((rows, bytes), (1, 13))
}

///|
test "retained Effectful commit loans the existing observed state protocol and rejects foreign stored request" {
  let schema_wire = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let schema = @json.cid_value(
    captured_test_value(schema_wire),
    65536,
    4096,
    32,
  ) catch {
    _ => abort("authored schema")
  }
  let chain = captured_run_test_chain(schema_cid=schema)
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let prepared_capture = @run_publication.prepare_saved_captured_effect_run(
    captured, 65536, 4096, 32,
  ).unwrap()
  let (set_wire, members, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let receipt = @run_publication.admit_publication_contract(
    "run_receipt", final_wire, 65536, 4096, 32,
  ).unwrap()
  let final_evidence = @run_publication.admit_retained_effectful_final_run_evidence(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    [@run_publication.result_ordering_derivation_contract(chain.evidence)],
    [@run_publication.result_ordering_evidence_contract(chain.evidence)],
    [chain.retention],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    set_wire,
    members,
    final_wire,
    65536,
    4096,
    32,
    prepared_capture~,
  ).unwrap()
  let binding = @run_publication.issue_durable_result_binding(
    chain.run,
    chain.definition,
    chain.invocation,
    chain.artifact,
    @run_publication.result_ordering_evidence_contract(chain.evidence),
    chain.retention,
    ordering_test_cid("8"),
    ["value"],
    schema_wire,
    ordering_test_cid("9"),
    ordering_test_cid("a"),
    1,
    13,
    @sha.hex(@utf8.encode("[{\"value\":7}]")),
    65536,
    4096,
    32,
  ).unwrap()
  let request = @run_publication.issue_publication_request(
    chain.run,
    [chain.definition],
    "namespace-a",
    ordering_test_cid("1"),
    ordering_test_cid("2"),
    ordering_test_cid("3"),
    "2026-09-18T00:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let attempt = @run_publication.issue_publication_attempt(
    request,
    chain.run,
    "original-attempt",
    ordering_test_cid("4"),
    None,
    "2026-09-18T00:00:01.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let index = @run_publication.issue_public_index_entry(
    chain.run,
    chain.invocation,
    chain.manifest,
    receipt,
    captured,
    [binding],
    request,
    attempt,
    "2026-09-18T00:00:02.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    @run_publication.prepare_retained_effectful_publication_commit_check(
      final_evidence,
      [binding],
      request,
      attempt,
      index,
      65536,
      4096,
      32,
      14,
    )
    is Err(_),
  )
  assert_true(
    @run_publication.prepare_retained_effectful_publication_commit_check(
      final_evidence,
      [binding],
      request,
      attempt,
      index,
      65536,
      1,
      32,
      4096,
    )
    is Err(_),
  )
  // One binding retains14 slots, but15 cannot also hold the actual child
  // controls. Construction may retain inputs; it cannot claim validation done.
  let tiny = @run_publication.prepare_retained_effectful_publication_commit_check(
    final_evidence,
    [binding],
    request,
    attempt,
    index,
    65536,
    4096,
    32,
    15,
  ).unwrap()
  assert_true(tiny.finish_view() is Err(_))
  assert_true(tiny.advance(1) is Err(_))
  tiny.cancel()
  let bindings = [binding]
  let owner = @run_publication.prepare_retained_effectful_publication_commit_check(
    final_evidence, bindings, request, attempt, index, 65536, 4096, 32, 4096,
  ).unwrap()
  bindings.clear()
  assert_true(owner.finish_view() is Err(_))
  let first = owner.advance(1).unwrap()
  assert_false(first.0)
  assert_eq(first.1, 1)
  let mut work = first.1
  while true {
    let (done, used) = owner.advance(1).unwrap()
    assert_true(used <= 1)
    work += used
    if done {
      break
    }
  }
  assert_true(work > 1)

  let view = owner.finish_view().unwrap()
  assert_eq(owner.view_count(view), Ok(14))
  assert_true(physical_equal(owner.view_contract(view, 13).unwrap(), binding))
  owner.begin_observed_commit(view, request, attempt, index).unwrap()
  assert_true(owner.release_view(view) is Err(_))
  while !owner.advance_observed_commit(view, 1).unwrap().0 {
    ()
  }
  assert_true(
    physical_equal(owner.finish_observed_commit(view).unwrap(), index),
  )
  let wire = owner
    .observed_run_state_wire(view, "2026-09-18T00:00:03.000Z", 65536, 4096, 32)
    .unwrap()
  assert_true(
    @json.object_field(captured_test_value(wire), "status")
    is Some(@json.String("succeeded")),
  )
  owner.release_observed_commit(view).unwrap()
  owner.release_view(view).unwrap()
  assert_true(owner.view_count(view) is Err(_))
  let other = @run_publication.issue_publication_request(
    chain.run,
    [chain.definition],
    "foreign-namespace",
    ordering_test_cid("1"),
    ordering_test_cid("2"),
    ordering_test_cid("3"),
    "2026-09-18T00:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let owner = @run_publication.prepare_retained_effectful_publication_commit_check(
    final_evidence,
    [binding],
    request,
    attempt,
    index,
    65536,
    4096,
    32,
    4096,
  ).unwrap()
  while !owner.advance(1).unwrap().0 {
    ()
  }
  let view = owner.finish_view().unwrap()
  assert_true(
    owner.begin_observed_commit(view, other, attempt, index) is Err(_),
  )
  owner.release_view(view).unwrap()
}

///|
test "final Receipt codec extent is independent of its already captured computation context" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let captured = final_test_captured(chain)
  let (set_wire, members, set_cid) = final_test_receipts(preview)
  let final_wire = final_test_receipt_wire(
    chain.receipt,
    preview,
    set_cid,
    captured,
  )
  let context = @json.object_field(
    captured_test_value(@run_publication.publication_contract_json(captured)),
    "effect_context",
  ).unwrap()
  let context_wire = captured_test_wire(context)
  let receipt_bytes = final_wire.length()
  assert_true(context_wire.length() > receipt_bytes)
  assert_true(
    @run_publication.issue_effectful_final_run_receipt(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      members,
      receipt_bytes,
      4096,
      32,
    )
    is Err(References(ForeignEffectContext)),
  )
  let prepared = @run_publication.prepare_saved_captured_effect_run(
    captured, 65536, 4096, 32,
  ).unwrap()
  let issued = @run_publication.issue_prepared_effectful_final_run_receipt(
    chain.run,
    chain.receipt,
    captured,
    preview,
    set_wire,
    members,
    receipt_bytes,
    4096,
    32,
    prepared_capture=prepared,
  ).unwrap()
  assert_eq(@run_publication.publication_contract_json(issued), final_wire)
  let (computation_bytes, computation_nodes, computation_depth) = @run_publication.publication_contract_wire_usage(
    chain.receipt,
  ).unwrap()
  // Three new CID fields add exactly 293 ASCII bytes and three nodes. Their
  // context is already captured, so the final codec has no deeper value.
  assert_eq(
    @run_publication.publication_contract_wire_usage(issued),
    Some((computation_bytes + 293, computation_nodes + 3, computation_depth)),
  )
  assert_eq(@utf8.encode(final_wire).length(), computation_bytes + 293)
  let admit_final = (bytes, nodes, depth) => {
    @run_publication.admit_effectful_final_run_evidence_chain(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      members,
      final_wire,
      bytes,
      nodes,
      depth,
      prepared_capture=Some(prepared),
    )
  }
  let prepare_holding = (bytes, nodes, depth) => {
    @run_publication.prepare_effect_capture_holding_binding(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      ordering_test_cid("1"),
      bytes,
      nodes,
      depth,
      prepared=Some(prepared),
    )
  }
  assert_true(admit_final(receipt_bytes, 4096, 32) is Ok(_))
  let computation = @run_publication.admit_retained_effectful_computation(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    captured,
    preview,
    receipt_bytes,
    4096,
    32,
    prepared=Some(prepared),
  ).unwrap()
  let admit_retained = (
    original_capture : @run_publication.PreparedCapturedEffectRun,
  ) => {
    @run_publication.admit_retained_effectful_final_run_evidence(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      [@run_publication.result_ordering_derivation_contract(chain.evidence)],
      [@run_publication.result_ordering_evidence_contract(chain.evidence)],
      [chain.retention],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      set_wire,
      members,
      @run_publication.publication_contract_json(issued),
      receipt_bytes,
      4096,
      32,
      prepared_capture=original_capture,
      computation=Some(computation),
    )
  }
  let retained = admit_retained(prepared).unwrap()
  assert_eq(
    @run_publication.publication_contract_json(
      @run_publication.effectful_final_run_evidence_receipt(retained),
    ),
    final_wire,
  )
  assert_true(prepare_holding(receipt_bytes, 4096, 32) is Ok(_))
  assert_true(
    admit_final(receipt_bytes - 1, 4096, 32)
    is Err(FinalReferences(FinalReceipt(_))),
  )
  // The capture allowance can cover the context but cannot admit a separate
  // computation Receipt that exceeds the caller's byte, node or depth limit.
  for
    (bytes, nodes, depth) in [
      (computation_bytes - 1, 4096, 32),
      (receipt_bytes, 1, 32),
      (receipt_bytes, 4096, 1),
    ] {
    let holding_failure = prepare_holding(bytes, nodes, depth).unwrap_err()
    guard admit_final(bytes, nodes, depth) is Err(Computation(final_failure)) else {
      fail(
        "expected the same computation limit refusal before final Receipt admission",
      )
    }
    assert_eq(final_failure, holding_failure)
  }
  let equal_body_foreign = final_test_captured(chain)
  let foreign_capture = @run_publication.prepare_saved_captured_effect_run(
    equal_body_foreign, 65536, 4096, 32,
  ).unwrap()
  assert_true(
    admit_retained(foreign_capture)
    is Err(FinalChain(FinalReferences(ForeignComputation))),
  )
  assert_eq(
    @run_publication.publication_contract_json(equal_body_foreign),
    @run_publication.publication_contract_json(captured),
  )
  assert_true(
    @run_publication.issue_prepared_effectful_final_run_receipt(
      chain.run,
      chain.receipt,
      equal_body_foreign,
      preview,
      set_wire,
      members,
      receipt_bytes,
      4096,
      32,
      prepared_capture=prepared,
    )
    is Err(References(ForeignComputation)),
  )
  assert_true(
    @run_publication.issue_prepared_effectful_final_run_receipt(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set_wire,
      members,
      receipt_bytes - 1,
      4096,
      32,
      prepared_capture=prepared,
    )
    is Err(References(FinalReceipt(_))),
  )
}

///|
test "final Effectful Receipt preserves exact Set and member codec bounds and their roles" {
  let chain = captured_run_test_chain()
  let captured = final_test_captured(chain)
  let preview = final_test_preview(chain)
  let (set_wire, members, _) = final_test_receipts(preview)
  let member_wire = members[0]
  for
    (kind, wire, nodes, depth) in [
      ("effect_set_apply_receipt", set_wire, 13, 3),
      ("effect_apply_receipt", member_wire, 8, 2),
    ] {
    let bytes = @utf8.encode(wire).length()
    let receipt = @run_publication.admit_publication_contract(
      kind, wire, bytes, nodes, depth,
    ).unwrap()
    assert_eq(
      @run_publication.publication_contract_wire_usage(receipt),
      Some((bytes, nodes, depth)),
    )
    for
      (limited_bytes, limited_nodes, limited_depth) in [
        (bytes - 1, nodes, depth),
        (bytes, nodes - 1, depth),
        (bytes, nodes, depth - 1),
      ] {
      assert_true(
        @run_publication.admit_publication_contract(
          kind, wire, limited_bytes, limited_nodes, limited_depth,
        )
        is Err(_),
      )
    }
  }
  let issue = (set, members) => {
    @run_publication.issue_effectful_final_run_receipt(
      chain.run,
      chain.receipt,
      captured,
      preview,
      set,
      members,
      65536,
      4096,
      32,
    )
  }
  assert_true(issue(set_wire, members) is Ok(_))
  for
    (set, members) in [
      (set_wire, []),
      (set_wire, [""]),
      (set_wire, ["\"unterminated"]),
      (member_wire, [set_wire]),
      ("", members),
    ] {
    assert_true(issue(set, members) is Err(_))
  }
}
