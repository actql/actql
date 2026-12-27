///|
// Independently authored update Program and Mapping, admitted by the existing
// Common owners. Explicit fixture policy/capacity is not installed authority.
fn checked_original_update_prepared() -> @publication_host.PreparedClientEffectComputation raise {
  let (_, base, limits) = local_effect_export_fixture()
  let original = @program_check.checking_environment_wire(base)
  let original_mapping = @environment.member_at(original, MappingContracts, 0).unwrap()
  let original_mapping_body = @decode.open_object(
    @environment.member_body(original_mapping),
  ).unwrap()
  let original_mapping_identity = @decode.text(
    @decode.lookup(original_mapping_body, "mapping_contract_cid").unwrap(),
  ).unwrap()
  let mapping_writer = @encode.writer(20000, 2000, 100)
  @environment.emit_member(original_mapping, mapping_writer)
  let mapping = @encode.finish(mapping_writer)
    .replace(
      old="\"mapping_contract_cid\":\"" + original_mapping_identity + "\",",
      new="",
    )
    .replace(old="\"effect_kind\":\"create\"", new="\"effect_kind\":\"update\"")
    .replace(old="\"scope:create\"", new="\"scope:update\"")
    .replace(old="\"selector_class\":\"none\"", new="\"selector_class\":\"id\"")
  let mapping_cid = "sha256:" + @sha.hex(@utf8.encode(mapping))
  let mapping = mapping.replace(
    old="\"mapping_ref\":",
    new="\"mapping_contract_cid\":\"" + mapping_cid + "\",\"mapping_ref\":",
  )
  let environment_writer = @encode.writer(40000, 4000, 100)
  @environment.emit(original, environment_writer)
  let body = @encode.finish(environment_writer).replace(
    old="\"evidence_bundle_cid\":\"" + @environment.cid(original) + "\",",
    new="",
  )
  let old_mapping_writer = @encode.writer(20000, 2000, 100)
  @environment.emit_member(original_mapping, old_mapping_writer)
  let body = body.replace(old=@encode.finish(old_mapping_writer), new=mapping)
  let environment_cid = "sha256:" + @sha.hex(@utf8.encode(body))
  let body = body.replace(
    old="\"host_policy_profile\":",
    new="\"evidence_bundle_cid\":\"" +
      environment_cid +
      "\",\"host_policy_profile\":",
  )
  let admitted = match
    @environment.read(@utf8.encode(body), environment_cid, {
      max_bytes: 40000,
      max_nodes: 4000,
      max_depth: 100,
      max_members: 100,
    }) {
    Ok(value) => value
    Err(issue) => fail("Update fixture environment: " + @debug.to_string(issue))
  }
  let environment = @program_check.checking_environment(
    admitted,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  let program =
    #|{"version":"actql/0.1","id":"original-checked-update","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"value":{"type":"number","nullable":false}},"rows":[{"id":"one","value":7},{"id":"two","value":9}]},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value","id"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"},"id":"id","set":{"Name":{"field":"value"}}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  @publication_host.prepare_client_effect_computation(
    program,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
}

///|
fn checked_original_update_execution() -> (
  @strategy.CapturedEffectRunDAG,
  @strategy.CapturedEffectInputs,
  @client_local_host.LocalValuesExecution,
) raise {
  checked_original_effect_execution(checked_original_update_prepared())
}

///|
fn checked_original_effect_execution(
  prepared : @publication_host.PreparedClientEffectComputation,
) -> (
  @strategy.CapturedEffectRunDAG,
  @strategy.CapturedEffectInputs,
  @client_local_host.LocalValuesExecution,
) raise {
  let (allowed, definition, _) = captured_subject_compile_allowed(prepared)
  let bound = @publication_host.bind_client_effect_compiled_run(
    prepared, allowed, definition,
  ).unwrap()
  let registry = registered_installed_sequence_contracts()
  let values = @identity.stringify_value(
    registered_values(),
    100000,
    10000,
    100,
  )
  let fragment = Some(
    @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
  )
  let capacity = @client_local_host.client_effect_local_ledger_limits(
    prepared,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let captured = @publication_host.open_prepared_source_free_client_effect_run(
    bound, capacity,
  ).unwrap()
  let configured = @client_local_host.configure_source_free_effect_local_retained_host(
    bound,
    captured,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let execution = @client_local_host.execute_retained_effect_local_tasks_guarded(
    configured,
    captured,
    64,
    1000,
    () => true,
  ).unwrap()
  let inputs = @strategy.pin_captured_effect_sources(captured, 2).unwrap()
  (captured, inputs, execution)
}

///|
fn checked_original_export(
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  execution : @client_local_host.LocalValuesExecution,
  max_batch_bytes~ : Int32? = None,
) -> (
  @client_local_host.LocalValuesEffectResultExport,
  @strategy.CapturedEffectLocalResultExport,
  @execution.CompletedOutputExport,
) raise {
  let (rows, limits) = values_effect_export_test_limits()
  let limits = match max_batch_bytes {
    None => limits
    Some(max_batch_bytes) => { ..limits, max_batch_bytes, }
  }
  let index = values_effect_export_test_index(inputs, "out")
  let export_owner = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let exported = export_owner.captured_export().unwrap()
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  while !@execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
    ()
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  (export_owner, exported, stream)
}

///|
test "actual Captured Mapping uses only its original typed Result row and current export" {
  let (captured, inputs, execution) = checked_original_update_execution()
  let (export_owner, exported, stream) = checked_original_export(
    captured, inputs, execution,
  )
  let plan = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  let (_, first) = @execution.next_completed_output_export_original_row(
      stream, 1000, 20, 10000,
    )
    .unwrap()
    .unwrap()
  let (rows, limits) = values_effect_export_test_limits()
  let index = values_effect_export_test_index(inputs, "out")
  let separate_owner = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let separate_export = separate_owner.captured_export().unwrap()
  let foreign_plan = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  assert_true(
    @strategy.project_captured_effect_checked_proposal_row(
      foreign_plan,
      separate_export,
      first,
      10,
      10000,
      { max_nodes: 100, max_depth: 20, max_text_bytes: 1000, },
    )
    is Err(@strategy.ForeignExport),
  )
  @strategy.cancel_captured_effect_proposal_plan(foreign_plan)
  separate_owner.close()
  let first_checked = @strategy.project_captured_effect_checked_proposal_row(
    plan,
    exported,
    first,
    10,
    10000,
    { max_nodes: 100, max_depth: 20, max_text_bytes: 1000, },
  ).unwrap()
  let selected = @strategy.captured_effect_checked_proposal_row_selector(
    first_checked,
  ).unwrap()
  assert_true(selected.value is @admitted.Text("one"))
  let (name, original) = @strategy.captured_effect_checked_proposal_row_field_at(
    first_checked, 0,
  ).unwrap()
  assert_eq(name, "Name")
  assert_true(original.value is @admitted.Number(7))
  assert_eq(
    @strategy.captured_effect_checked_proposal_row_field_count(first_checked),
    Some(1),
  )
  let (_, second) = @execution.next_completed_output_export_original_row(
      stream, 1000, 20, 10000,
    )
    .unwrap()
    .unwrap()
  assert_false(
    @strategy.captured_effect_checked_proposal_row_available(first_checked),
  )
  let unordered_plan = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  assert_true(
    @strategy.project_captured_effect_checked_proposal_row(
      unordered_plan,
      exported,
      second,
      10,
      10000,
      { max_nodes: 100, max_depth: 20, max_text_bytes: 1000, },
    )
    is Err(@strategy.CapturedEffectCheckedProposalIssue::RowOrder),
  )
  @strategy.cancel_captured_effect_proposal_plan(unordered_plan)
  let second_checked = @strategy.project_captured_effect_checked_proposal_row(
    plan,
    exported,
    second,
    10,
    10000,
    { max_nodes: 100, max_depth: 20, max_text_bytes: 1000, },
  ).unwrap()
  assert_true(
    @strategy.captured_effect_checked_proposal_row_selector(second_checked).unwrap().value
    is @admitted.Text("two"),
  )
  assert_true(
    @strategy.captured_effect_local_result_original_row_available(
      inputs, exported, second,
    ),
  )
  @strategy.release_captured_effect_inputs(inputs) |> ignore
  // The stream retains its own original row; it cannot replace the retired
  // Effect pin inventory after an awaited physical consumer.
  assert_true(@execution.completed_output_export_original_row_available(second))
  assert_false(
    @strategy.captured_effect_local_result_original_row_available(
      inputs, exported, second,
    ),
  )
  assert_false(
    @strategy.captured_effect_checked_proposal_row_available(second_checked),
  )
  export_owner.close()
  assert_false(
    @strategy.captured_effect_checked_proposal_row_available(second_checked),
  )
  assert_true(
    @strategy.captured_effect_checked_proposal_row_field_at(second_checked, 0)
    is None,
  )
  @strategy.retire_captured_effect_checked_proposal_row(first_checked)
  @strategy.retire_captured_effect_checked_proposal_row(second_checked)
  @execution.cancel_completed_output_export(stream)
  @strategy.cancel_captured_effect_proposal_plan(plan)
  values_effect_export_test_close(captured, inputs, execution)
}

///|
test "captured Mapping funds original changes and selector before their writers" {
  let (captured, inputs, execution) = checked_original_update_execution()
  let (rows, limits) = values_effect_export_test_limits()
  let index = values_effect_export_test_index(inputs, "out")
  let owner = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    owner.captured_export().unwrap(),
  )
  while !@execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
    ()
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  let (index, _, row) = @execution.next_completed_output_export_canonical_row(
      stream, 1000, 20, 10000,
    )
    .unwrap()
    .unwrap()
  let changes = "{\"state\":\"present\",\"value\":{\"Name\":7}}"
  let selector = "\"one\""
  let expected = [
    (changes.length(), 4, 2, 0),
    (selector.length(), 1, 0, changes.length()),
  ]
  let exact = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  assert_eq(@strategy.captured_effect_proposal_plan_staged_rows(exact), Some(2))
  let seen = []
  let fenced = Ref(true)
  let rendered = @strategy.project_captured_effect_proposal_row(
    exact,
    row,
    index,
    10,
    10000,
    1000,
    1000,
    20,
    before_encode=Some(fn(bytes, nodes, depth, prior_units) {
      let call = seen.length()
      seen.push((bytes, nodes, depth, prior_units))
      fenced.val = fenced.val &&
        @strategy.finish_captured_effect_proposal_plan(exact, 0)
        is Err(@strategy.CapturedEffectProposalIssue::NotReady) &&
        @strategy.project_captured_effect_proposal_row(
          exact, row, index, 10, 10000, 1000, 1000, 20,
        )
        is Err(@strategy.CapturedEffectProposalIssue::NotReady)
      bytes <= expected[call].0
    }),
  ).unwrap()
  assert_eq(seen, expected)
  assert_true(fenced.val)
  assert_eq(rendered, (selector, changes))
  @strategy.finish_captured_effect_proposal_plan(exact, 1).unwrap()
  let short = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  let calls = Ref(0)
  assert_true(
    @strategy.project_captured_effect_proposal_row(
      short,
      row,
      index,
      10,
      10000,
      1000,
      1000,
      20,
      before_encode=Some(fn(bytes, _, _, _) {
        calls.val += 1
        bytes <= changes.length() - 1
      }),
    )
    is Err(
      @strategy.CapturedEffectProposalIssue::Changes(@stage_results.OutputLimit),
    ),
  )
  assert_eq(calls.val, 1)
  let cancelled = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  assert_true(
    @strategy.project_captured_effect_proposal_row(
      cancelled,
      row,
      index,
      10,
      10000,
      1000,
      1000,
      20,
      before_encode=Some(fn(_, _, _, _) {
        @strategy.cancel_captured_effect_proposal_plan(cancelled)
        true
      }),
    )
    is Err(@strategy.CapturedEffectProposalIssue::NotReady),
  )
  let explicitly_cancelled = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  @strategy.cancel_captured_effect_proposal_plan(explicitly_cancelled)
  // The original export and inputs are still live. Probe the exact index
  // each terminal plan would otherwise consume, including after finish.
  let (next_index, _, next_row) = @execution.next_completed_output_export_canonical_row(
      stream, 1000, 20, 10000,
    )
    .unwrap()
    .unwrap()
  assert_eq(next_index, index + 1)
  for
    (closed, source, ordinal) in [
      (short, row, index),
      (cancelled, row, index),
      (explicitly_cancelled, row, index),
      (exact, next_row, next_index),
    ] {
    assert_true(
      @strategy.project_captured_effect_proposal_row(
        closed, source, ordinal, 10, 10000, 1000, 1000, 20,
      )
      is Err(@strategy.CapturedEffectProposalIssue::NotReady),
    )
    assert_true(
      @strategy.finish_captured_effect_proposal_plan(closed, ordinal)
      is Err(@strategy.CapturedEffectProposalIssue::NotReady),
    )
  }
  @execution.cancel_completed_output_export(stream)
  owner.close()
  values_effect_export_test_close(captured, inputs, execution)
}

///|
test "source-free CREATE funds exact proposal bytes and refuses a cancelled proposal" {
  let (document, environment, computation_limits) = local_effect_export_fixture()
  let prepared = @publication_host.prepare_client_effect_computation(
    document,
    Json,
    environment,
    None,
    [],
    computation_limits,
  ).unwrap()
  let (captured, inputs, execution) = checked_original_effect_execution(
    prepared,
  )
  let (rows, limits) = values_effect_export_test_limits()
  let result_index = values_effect_export_test_index(inputs, "out")
  let owner = execution
    .prepare_effect_result_export(
      captured, inputs, result_index, rows, 100, 10000, limits,
    )
    .unwrap()
  defer {
    owner.close()
    values_effect_export_test_close(captured, inputs, execution)
  }
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    owner.captured_export().unwrap(),
  )
  while !@execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
    ()
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  defer @execution.cancel_completed_output_export(stream)
  let (index, _, row) = @execution.next_completed_output_export_canonical_row(
      stream, 1000, 20, 10000,
    )
    .unwrap()
    .unwrap()
  let changes = "{\"state\":\"present\",\"value\":{\"Name\":1}}"
  let exact = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  let observed = []
  let result = @strategy.project_captured_effect_proposal_row(
    exact,
    row,
    index,
    10,
    10000,
    1000,
    1000,
    20,
    before_encode=Some(fn(bytes, nodes, depth, prior) {
      observed.push((bytes, nodes, depth, prior))
      bytes == changes.length()
    }),
  ).unwrap()
  assert_eq(observed, [(changes.length(), 4, 2, 0)])
  assert_eq(result, ("null", changes))
  @strategy.finish_captured_effect_proposal_plan(exact, 1).unwrap()

  let unfunded = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  assert_true(
    @strategy.project_captured_effect_proposal_row(
      unfunded,
      row,
      index,
      10,
      10000,
      1000,
      1000,
      20,
      before_encode=Some((bytes, _, _, _) => bytes < changes.length()),
    )
    is Err(@strategy.Create(@stage_results.OutputLimit)),
  )
  let cancelled = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 10000,
  ).unwrap()
  assert_true(
    @strategy.project_captured_effect_proposal_row(
      cancelled,
      row,
      index,
      10,
      10000,
      1000,
      1000,
      20,
      before_encode=Some(fn(_, _, _, _) {
        @strategy.cancel_captured_effect_proposal_plan(cancelled)
        true
      }),
    )
    is Err(@strategy.NotReady),
  )
}
