///|
fn sourceview_policy_fixture(
  profile : String,
  uninterpreted_facts~ : Bool = false,
) -> (@environment.WireEnvironment, @snapshot.EnvironmentSnapshot) {
  let (original, snapshot) = sourceview_snapshot_fixture(uninterpreted_facts~)
  if profile == "{}" {
    return (original, snapshot)
  }
  try {
    let writer = @encode.writer(1000000, 100000, 100)
    @environment.emit(original, writer)
    let body = @encode.finish(writer)
      .replace(
        old="\"evidence_bundle_cid\":\"" + @environment.cid(original) + "\",",
        new="",
      )
      .replace(
        old="\"host_policy_profile\":{}",
        new="\"host_policy_profile\":" + profile,
      )
    let cid = "sha256:" + @sha.hex(@utf8.encode(body))
    let wire = body.replace(
      old="\"host_policy_profile\":",
      new="\"evidence_bundle_cid\":\"" + cid + "\",\"host_policy_profile\":",
    )
    let environment = @environment.read(@utf8.encode(wire), cid, {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_members: 1000,
    }).unwrap()
    let snapshot = @snapshot.read_member(
      @environment.member_at(environment, @environment.SchemaSnapshots, 0).unwrap(),
      { max_bytes: 100000, max_nodes: 10000, max_depth: 100, },
    ).unwrap()
    (environment, snapshot)
  } catch {
    _ => abort("SourceView policy fixture encoding")
  }
}

///|
fn sourceview_catalog(
  environment : @environment.WireEnvironment,
) -> @environment.SourceRequestContracts {
  let caps : @environment.Limits = {
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
    max_members: 1000,
  }
  let registry = @environment.check_contract_registry(environment, caps).unwrap()
  let contents = @environment.check_catalog_contents(registry, caps).unwrap()
  let references = @environment.check_catalog_references(contents, {
    max_work: 1000000,
    max_references: 10000,
  }).unwrap()
  let policies = @environment.check_source_data_policies(references, {
    max_work: 1000000,
    max_policies: 1000,
  }).unwrap()
  let values = @environment.check_protocol_value_contracts(policies, {
    max_envelopes: 1000,
    contracts: { max_nodes: 100000, max_depth: 100, max_text_bytes: 1000000, },
  }).unwrap()
  let shapes = @environment.check_source_view_shapes(values, {
    max_work: 1000000,
    max_views: 1000,
  }).unwrap()
  let modes = @environment.check_source_read_modes(shapes, 1000000).unwrap()
  let carriers = @environment.check_carrier_schemas(modes, {
    max_work: 1000000,
    max_schemas: 1000,
    bodies: { max_bytes: 1000000, max_nodes: 100000, max_depth: 100, },
  }).unwrap()
  @environment.check_source_request_contracts(carriers, {
    max_work: 1000000,
    max_roles: 10000,
  }).unwrap()
}

///|
test "reconciled Program inputs retain SourceView registrations and the same environment" {
  let remote = []
  let (stages, wiring, _, _, locals, evidence) = wired_inputs_fixture(
    true,
    remote=Some(remote),
  )
  let views = remote[0]
  let snapshots = evidence.unwrap()
  let wired = @pipeline_check_context.attach_result_wiring(
    stages,
    wiring,
    max_work=1000000,
    max_text_bytes=1000000,
  ).unwrap()
  let result = @pipeline_check_context.attach_reconciled_inputs(
    wired,
    snapshots,
    locals,
    sourceviews=Some(views),
    max_work=1000000,
    max_text_bytes=1000000,
    max_local_input_nodes=100000,
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.reconciled_sourceviews(result).unwrap(),
      views,
    ),
  )
  check_source_contract_inventory(result, views)
  let source = @stages.operations_source(
    @stages.bound_operations(@pipeline_check_context.stage_operations(stages)),
  )
  let binding_declarations = @binding_declarations.prepare(
    @stages.program(source),
    { max_bindings: 100, max_work: 100000, },
  ).unwrap()
  let slots = @request_slots.collect(source, binding_declarations, {
    max_work: 1000000,
    max_slots: 1000,
  }).unwrap()
  let request_limits : @sourceviews.RequestLimits = {
    max_work: 1000000,
    max_pairs: 1000,
    values: { max_nodes: 10000, max_depth: 100, max_text_bytes: 100000, },
  }
  let requests = @pipeline_check_context.check_source_requests(
    result, slots, request_limits,
  ).unwrap()
  let pushdowns = @pipeline_check_context.source_request_pushdowns(requests).unwrap()
  let selected_view = @environment.source_request_member(
    @sourceviews.selected_contract(
      @sourceviews.pipeline_input_source(views, 0, 0).unwrap(),
    ),
  )
  let selected_pushdown = @environment.source_pushdown(pushdowns, selected_view).unwrap()
  assert_true(
    physical_equal(
      @environment.reference_member(selected_pushdown.reference),
      selected_view,
    ),
  )
  assert_eq(
    @environment.pushdown_operation_count(selected_pushdown.contract),
    0,
  )
  let dependencies = @environment.check_pushdown_body_dependencies(
    pushdowns,
    @environment.pushdown_envelope(selected_pushdown.contract),
  ).unwrap()
  assert_eq(@environment.catalog_body_dependency_count(dependencies), 1)
  assert_true(
    physical_equal(
      @pipeline_check_context.source_request_inputs(requests),
      result,
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.source_request_slots(requests),
      slots,
    ),
  )
  let parameters = @pipeline_check_context.source_request_parameters(requests).unwrap()
  assert_true(
    physical_equal(
      @sourceviews.request_parameter_values(parameters),
      @references.bound_values(
        @stages.bound_program_index(
          @pipeline_check_context.stage_operations(stages),
        ),
      ),
    ),
  )
  assert_eq(
    @sourceviews.pipeline_requests_count(
      @pipeline_check_context.source_request_stage(requests, 0).unwrap(),
    ),
    1,
  )
  assert_eq(
    @sourceviews.pipeline_requests_count(
      @pipeline_check_context.source_request_stage(requests, 1).unwrap(),
    ),
    0,
  )
  assert_true(
    @sourceviews.pipeline_request_at(
      @pipeline_check_context.source_request_stage(requests, 0).unwrap(),
      0,
    )
    is Some(@sourceviews.Direct(_, _)),
  )
  assert_true(@pipeline_check_context.source_request_stage(requests, 2) is None)
  for i in 0..<2 {
    let joined = @pipeline_check_context.source_request_joins(requests, i).unwrap()
    assert_eq(@sourceviews.keyed_join_count(joined), 0)
    let facts = @pipeline_check_context.source_request_keyed_facts(requests, i).unwrap()
    assert_eq(@sourceviews.keyed_facts_count(facts), 0)
    assert_true(physical_equal(@sourceviews.keyed_facts_joins(facts), joined))
    assert_true(
      physical_equal(
        @sourceviews.keyed_facts_owner(facts),
        @pipeline_check_context.source_request_facts(requests).unwrap(),
      ),
    )
    assert_true(
      physical_equal(
        @sourceviews.keyed_joins_requests(joined),
        @pipeline_check_context.source_request_stage(requests, i).unwrap(),
      ),
    )
  }
  assert_true(@pipeline_check_context.source_request_joins(requests, 2) is None)
  let (request_work, request_pairs, request_nodes, request_text) = @pipeline_check_context.source_request_usage(
    requests,
  )
  let exact_requests : @sourceviews.RequestLimits = {
    max_work: request_work,
    max_pairs: request_pairs,
    values: {
      ..request_limits.values,
      max_nodes: request_nodes,
      max_text_bytes: request_text,
    },
  }
  let row_inputs : Array[Array[@program.TargetRows]] = [[], []]
  let rows = @pipeline_check_context.check_source_row_bounds(
    requests,
    row_inputs,
    request_work + 2,
  ).unwrap()
  row_inputs.clear()
  assert_true(
    physical_equal(@pipeline_check_context.source_rows_requests(rows), requests),
  )
  assert_eq(@pipeline_check_context.source_rows_work(rows), request_work + 2)
  for i in 0..<2 {
    assert_true(
      physical_equal(
        @sourceviews.keyed_rows_facts(
          @pipeline_check_context.source_rows_stage(rows, i).unwrap(),
        ),
        @pipeline_check_context.source_request_keyed_facts(requests, i).unwrap(),
      ),
    )
  }
  assert_true(@pipeline_check_context.source_rows_stage(rows, 2) is None)
  assert_true(
    @pipeline_check_context.check_source_row_bounds(
      requests,
      [[], []],
      request_work + 1,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.check_source_row_bounds(
      requests,
      [[]],
      request_work + 2,
    )
    is Err(StageCountMismatch),
  )
  assert_true(
    @pipeline_check_context.check_source_row_bounds(requests, [[], []], -1)
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.check_source_requests(result, slots, exact_requests)
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.check_source_requests(result, slots, {
      ..exact_requests,
      max_work: request_work - 1,
    })
    is Err(_),
  )
  assert_true(
    @pipeline_check_context.check_source_requests(result, slots, {
      ..exact_requests,
      max_work: -1,
    })
    is Err(InvalidLimits),
  )
  let foreign_source = @stages.prepare(@stages.program(source), {
    max_parameters: 100,
    max_nodes: 1000,
    max_depth: 100,
    max_text_bytes: 10000,
  }).unwrap()
  let foreign_slots = @request_slots.collect(
    foreign_source,
    binding_declarations,
    { max_work: 1000000, max_slots: 1000, },
  ).unwrap()
  assert_true(
    @pipeline_check_context.check_source_requests(
      result, foreign_slots, request_limits,
    )
    is Err(ForeignSource),
  )
  assert_true(
    physical_equal(
      @sourceviews.pipeline_environment(views),
      @local_inputs.program_environment(snapshots),
    ),
  )
  for i in 0..<2 {
    let attached = @pipeline_check_context.reconciled_sourceview_stage(
      result, i,
    ).unwrap()
    let uses = @pipeline_check_context.reconciled_sourceview_uses(result, i).unwrap()
    assert_true(
      physical_equal(@sourceviews.pipeline_uses_attachment(uses), attached),
    )
    assert_true(
      physical_equal(
        @sourceviews.pipeline_uses_results(uses),
        @pipeline_check_context.stage_results(stages),
      ),
    )
    assert_eq(
      @sourceviews.pipeline_use_count(uses, 0),
      if i == 0 {
        Some(0)
      } else {
        None
      },
    )
    assert_true(
      physical_equal(@sourceviews.attached_pipeline_inputs(attached), views),
    )
    assert_true(
      physical_equal(
        @sourceviews.attached_pipeline_stage(attached),
        @local_inputs.reconciled_stage(locals[i]),
      ),
    )
  }
  assert_true(
    @pipeline_check_context.reconciled_sourceview_stage(result, -1) is None,
  )
  assert_true(
    @pipeline_check_context.reconciled_sourceview_stage(result, 2) is None,
  )
  let usage = @pipeline_check_context.reconciled_usage(result)
  let prior = @local_inputs.program_environment_usage(snapshots)
  let (wired_work, wired_text) = @pipeline_check_context.wired_usage(wired)
  let mut expected_work = wired_work +
    prior.work +
    @sourceviews.pipeline_inputs_work(views)
  for i in 0..<2 {
    let stage = @local_inputs.reconciled_stage(locals[i])
    expected_work += 1 +
      @local_inputs.reconciled_work(locals[i]) -
      @stages.collection_work(stage) -
      @local_inputs.environment_usage(
        @local_inputs.reconciled_inputs(locals[i]),
      ).work
    expected_work += @sourceviews.pipeline_attachment_work(
        @pipeline_check_context.reconciled_sourceview_stage(result, i).unwrap(),
      ) -
      @sourceviews.pipeline_inputs_work(views) -
      @stages.collection_work(stage)
    expected_work += @sourceviews.pipeline_uses_work(
      @pipeline_check_context.reconciled_sourceview_uses(result, i).unwrap(),
    )
  }
  assert_eq(usage, {
    work: expected_work,
    text_bytes: wired_text + prior.text_bytes,
    local_input_nodes: prior.nodes,
  })
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      sourceviews=Some(views),
      max_work=usage.work,
      max_text_bytes=usage.text_bytes,
      max_local_input_nodes=usage.local_input_nodes,
    )
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      sourceviews=Some(views),
      max_work=usage.work - 1,
      max_text_bytes=usage.text_bytes,
      max_local_input_nodes=usage.local_input_nodes,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      max_work=1000000,
      max_text_bytes=1000000,
      max_local_input_nodes=100000,
    )
    is Err(MissingSourceViews(0)),
  )
  let original = @sourceviews.pipeline_resolution(views)
  let source = @local_inputs.environment_program(snapshots)
  let foreign_source = @stages.prepare(@stages.program(source), {
    max_parameters: 100,
    max_nodes: 10000,
    max_depth: 100,
    max_text_bytes: 100000,
  }).unwrap()
  let foreign_inputs = @source_inputs.collect(foreign_source, {
    max_work: 100000,
    max_order_keys: 100,
  }).unwrap()
  let foreign_program = @sourceviews.prepare_pipeline_inputs(
    @sourceviews.resolve(foreign_inputs, @sourceviews.catalog(original), {
      max_work: 1000000,
      max_inputs: 100,
      max_views: 100,
    }).unwrap(),
    1000000,
  ).unwrap()
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      sourceviews=Some(foreign_program),
      max_work=1000000,
      max_text_bytes=1000000,
      max_local_input_nodes=100000,
    )
    is Err(ForeignProgram),
  )
  let recollected = @source_inputs.collect(source, {
    max_work: 100000,
    max_order_keys: 100,
  }).unwrap()
  let other = @sourceviews.prepare_pipeline_inputs(
    @sourceviews.resolve(recollected, @sourceviews.catalog(original), {
      max_work: 1000000,
      max_inputs: 100,
      max_views: 100,
    }).unwrap(),
    1000000,
  ).unwrap()
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      sourceviews=Some(other),
      max_work=1000000,
      max_text_bytes=1000000,
      max_local_input_nodes=100000,
    )
    is Err(ForeignSourceViews(0)),
  )
  let (foreign_environment, _) = sourceview_snapshot_fixture()
  let wrong_environment = @sourceviews.prepare_pipeline_inputs(
    @sourceviews.resolve(
      @sourceviews.inputs(original),
      sourceview_catalog(foreign_environment),
      { max_work: 1000000, max_inputs: 100, max_views: 100, },
    ).unwrap(),
    1000000,
  ).unwrap()
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      sourceviews=Some(wrong_environment),
      max_work=1000000,
      max_text_bytes=1000000,
      max_local_input_nodes=100000,
    )
    is Err(ForeignSourceEnvironment),
  )
  // Even in the same environment, rereading Carrier contracts creates different
  // registrations from the ones retained by the already checked pipeline.
  let wrong_carriers = @sourceviews.prepare_pipeline_inputs(
    @sourceviews.resolve(
      @sourceviews.inputs(original),
      sourceview_catalog(@sourceviews.pipeline_environment(views)),
      { max_work: 1000000, max_inputs: 100, max_views: 100, },
    ).unwrap(),
    1000000,
  ).unwrap()
  assert_true(
    @pipeline_check_context.attach_reconciled_inputs(
      wired,
      snapshots,
      locals,
      sourceviews=Some(wrong_carriers),
      max_work=1000000,
      max_text_bytes=1000000,
      max_local_input_nodes=100000,
    )
    is Err(SourceViewAttachment(0, @sourceviews.ForeignInput("remote"))),
  )
  remote.clear()
  locals.clear()
  assert_true(
    physical_equal(
      @pipeline_check_context.reconciled_sourceviews(result).unwrap(),
      views,
    ),
  )
}
