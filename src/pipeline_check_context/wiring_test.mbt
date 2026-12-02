///|
fn wired_fixture() -> (
  @pipeline_check_context.StageContexts,
  @stage_results.ResultWiring,
  @stage_results.ResultWiring,
  Array[@local_inputs.Attached],
) {
  let (stages, wiring, alternative, locals, _, _) = wired_inputs_fixture(false)
  (stages, wiring, alternative, locals)
}

///|
fn wired_inputs_fixture(
  use_snapshots : Bool,
  capacity_policy~ : @policy.Policy = policy(),
  profile~ : String = "{}",
  expression~ : String = "$n",
  steps~ : String? = None,
  second_steps~ : String? = None,
  accepted~ : Bool = false,
  parameters~ : String = "{\"n\":{\"type\":\"number\",\"default\":1}}",
  supplied~ : @decode.Cursor? = None,
  remote~ : Array[@sourceviews.PipelineInputs]? = None,
  repeat_remote~ : Bool = false,
  uninterpreted_facts~ : Bool = false,
) -> (
  @pipeline_check_context.StageContexts,
  @stage_results.ResultWiring,
  @stage_results.ResultWiring,
  Array[@local_inputs.Attached],
  Array[@local_inputs.ReconciledAttachment],
  @local_inputs.ProgramEnvironmentInputs?,
) {
  let program = @syntax.parse(
    (
      #|{"version":"actql/0.1","id":"p","params":{"n":{"type":"number","default":1}},"stages":[{"id":"first","inputs":{"a":{"carrier":"relation","schema":{"id":{"type":"number","nullable":false}}}},"steps":[{"derive":{"x":"$n"}}],"results":{"out":{"from":"a","fields":["id"]}}},{"id":"second","inputs":{"a":{"result":{"stage":"first","result":"out"}}},"steps":[{"derive":{"x":"$n"}}],"results":{"out":{"from":"a","fields":["id"]}}}],"results":{"out":{"from":{"stage":"second","result":"out"}}}}
    )
    .replace(
      old="\"inputs\":{\"a\":{\"carrier\":\"relation\"",
      new=if remote is Some(_) {
        "\"from\":\"a\",\"inputs\":{\"remote\":{\"connector\":\"crm/main\",\"resource\":\"Opportunity\"}," +
        (if repeat_remote {
          "\"remote_again\":{\"connector\":\"crm/main\",\"resource\":\"Opportunity\"},"
        } else {
          ""
        }) +
        "\"a\":{\"carrier\":\"relation\""
      } else {
        "\"inputs\":{\"a\":{\"carrier\":\"relation\""
      },
    )
    .replace(
      old="\"params\":{\"n\":{\"type\":\"number\",\"default\":1}}",
      new="\"params\":" + parameters,
    )
    .replace(
      old="\"id\":\"second\"",
      new=if accepted {
        "\"id\":\"second\",\"after\":\"accepted\""
      } else {
        "\"id\":\"second\""
      },
    )
    .replace(
      old="\"steps\":[{\"derive\":{\"x\":\"$n\"}}]",
      // A separator prevents the second replacement from selecting this slot
      // again when the default body is textually identical to the template.
      new="\"steps\": " + steps.unwrap_or("[{\"derive\":{\"x\":\"$n\"}}]"),
    )
    .replace(
      old="\"steps\":[{\"derive\":{\"x\":\"$n\"}}]",
      new="\"steps\":" +
        second_steps.unwrap_or(steps.unwrap_or("[{\"derive\":{\"x\":\"$n\"}}]")),
    )
    .replace(old="\"x\":\"$n\"", new="\"x\":" + Json(expression).stringify())
    .replace(old="\"x\":\"$n\"", new="\"x\":" + Json(expression).stringify()),
    {
      source: { max_input_bytes: 10000, max_nodes: 1000, max_depth: 100, },
      tree: {
        max_nodes: 1000,
        max_depth: 100,
        max_string_bytes: 10000,
        max_total_string_bytes: 10000,
      },
      max_stages: 10,
    },
    format=Json,
  ).unwrap()
  let source = @stages.prepare(program, {
    max_parameters: 10,
    max_nodes: 1000,
    max_depth: 100,
    max_text_bytes: 10000,
  }).unwrap()
  let declarations = @stages.declarations(source)
  let (environment, _) = if remote is Some(_) {
    sourceview_policy_fixture(profile, uninterpreted_facts~)
  } else {
    snapshot_wire(profile~)
  }
  let local_limits : @local_inputs.Limits = {
    max_work: 100000,
    max_nodes: 10000,
    max_depth: 100,
    max_text_bytes: 100000,
  }
  let registrations = if use_snapshots && remote is Some(_) {
    Some(
      @pipeline_check_context.prepare_source_registrations(
        source,
        sourceview_catalog(environment),
        local_limits,
        max_inputs=100,
        max_views=100,
        max_order_keys=100,
      ).unwrap(),
    )
  } else {
    None
  }
  let remote_inputs = match remote {
    None => None
    Some(out) =>
      if registrations is Some((views, _)) {
        out.push(views)
        Some(views)
      } else {
        let inputs = @source_inputs.collect(source, {
          max_work: 100000,
          max_order_keys: 100,
        }).unwrap()
        let resolved = @sourceviews.resolve(
          inputs,
          sourceview_catalog(environment),
          { max_work: 1000000, max_inputs: 100, max_views: 100, },
        ).unwrap()
        let prepared = @sourceviews.prepare_pipeline_inputs(resolved, 1000000).unwrap()
        out.push(prepared)
        Some(prepared)
      }
  }
  let coverage = if registrations is Some((_, locals)) {
    Some(locals)
  } else if use_snapshots {
    Some(
      @local_inputs.prepare_environment(
        source,
        environment,
        local_limits,
        sourceviews=remote_inputs.map(v => {
          @sourceviews.inputs(@sourceviews.pipeline_resolution(v))
        }),
      ).unwrap(),
    )
  } else {
    None
  }
  let environment_inputs = match coverage {
    Some(v) =>
      Array::makei(2, i => {
        @local_inputs.program_environment_stage(v, i).unwrap()
      })
    None => []
  }
  guard @parameter.bind(declarations, supplied, {
      max_nodes: 100,
      max_depth: 10,
      max_text_bytes: 1000,
    }).unwrap()
    is Ready(values) else {
    abort("missing default")
  }
  let local_declarations = []
  let pipelines = []
  let results = []
  let contexts = []
  let ports = []
  let imports = []
  let alternative_ports = []
  let collection_limits : @parameter_slots.Limits = {
    max_work: 10000,
    max_slots: 100,
    max_references: 100,
    max_pointer_units: 10000,
    max_direct_text_bytes: 10000,
  }
  let order_limits : @results.OrderCheckLimits = {
    // Include the imported producer visits as well as this pipeline's ten
    // admitted steps. Tests of individual selector budgets set their own caps.
    max_steps: 30,
    max_results: 10,
    max_work: 10000,
    max_text_bytes: 10000,
  }
  let port_limits : @results.PortLimits = {
    max_results: 10,
    max_work: 20000,
    max_nodes: 1000,
    max_text_bytes: 20000,
    max_depth: 100,
  }
  for i in 0..<2 {
    let prepared = if coverage is Some(_) {
      @local_inputs.snapshot_inputs(
        @local_inputs.environment_assertions(environment_inputs[i]),
      )
    } else {
      @local_inputs.prepare(
        source,
        i,
        {
          max_work: 10000,
          max_nodes: 1000,
          max_depth: 100,
          max_text_bytes: 10000,
        },
        sourceviews=remote_inputs.map(v => {
          @sourceviews.inputs(@sourceviews.pipeline_resolution(v))
        }),
      ).unwrap()
    }
    local_declarations.push(prepared)
    let resolved = @stage_results.resolve_imports(source, i, ports, {
      max_work: 10000,
      max_imports: 10,
      max_text_bytes: 10000,
    }).unwrap()
    let input = if i == 0 {
      if use_snapshots {
        @local_inputs.environment_input_at(environment_inputs[i], 0).unwrap().1
      } else {
        @local_inputs.input_at(prepared, 0).unwrap().1
      }
    } else {
      @pipeline.ProducedInput(
        @stage_results.input_producer(
          @stage_results.import_at(resolved, 0).unwrap(),
        ),
      )
    }
    let body = @decode.open_object(
      @syntax.stage_body(@stages.stage_at(source, i).unwrap()),
    ).unwrap()
    let registrations = [("a", input)]
    if remote_inputs is Some(views) {
      for j in 0..<@sourceviews.pipeline_input_count(views, i).unwrap() {
        registrations.push(@sourceviews.pipeline_input_at(views, i, j).unwrap())
      }
    }
    let checked_pipeline = @pipeline.check_with_evidence(
      @decode.required(body, "steps").unwrap(),
      registrations,
      Some(declarations),
      @decode.lookup(body, "from"),
      {
        max_steps: 10,
        max_work: 10000,
        max_text_bytes: 10000,
        max_nodes: 1000,
        max_tokens: 1000,
        max_depth: 100,
      },
      calendar_profile=Some(utc_range_profile()),
    )
    let pipeline = match checked_pipeline {
      Ok(p) => p
      Err(issue) => {
        @debug.debug((issue.kind, issue.path))
        abort("pipeline fixture")
      }
    }
    pipelines.push(pipeline)
    let stage = @stages.collect(source, i, pipeline, collection_limits).unwrap()
    imports.push(
      @stage_results.attach_imports(resolved, stage, max_work=20000).unwrap(),
    )
    let result = @results.check(
      pipeline,
      @decode.required(body, "results").unwrap(),
      {
        max_results: 10,
        max_work: 20000,
        max_text_bytes: 10000,
        max_nodes: 1000,
        max_depth: 100,
      },
    ).unwrap()
    results.push(result)
    let orders = @results.resolve_all_orders(result, order_limits).unwrap()
    let publication = @stage_results.bind_ports(
      stage,
      @results.prepare_ports(orders, port_limits).unwrap(),
    ).unwrap()
    ports.push(publication)
    // Only replace the last publication: its imports still use the original first owner.
    alternative_ports.push(
      if i == 0 {
        publication
      } else {
        @stage_results.bind_ports(
          stage,
          @results.prepare_ports(
            @results.resolve_all_orders(result, order_limits).unwrap(),
            port_limits,
          ).unwrap(),
        ).unwrap()
      },
    )
    let closure = @results.checked_producer_orders(orders)
    let applications = []
    let bindings = []
    for j in 0..<@pipeline.contextual_closure_count(closure) {
      applications.push(
        capacity(
          @pipeline.contextual_orders_pipeline(
            @pipeline.contextual_closure_at(closure, j).unwrap(),
          ),
          capacity_policy~,
        ),
      )
      bindings.push(Some(values))
    }
    let context = @pipeline_check_context.check_resolved_orders(
      orders,
      bindings,
      applications,
      capacity_policy,
      max_work=50000,
      max_text_bytes=50000,
    ).unwrap()
    contexts.push(
      @pipeline_check_context.check_parameter_bindings(
        context,
        max_work=100000,
        max_text_bytes=100000,
      ).unwrap(),
    )
  }
  let operations = @stages.collect_operations(
    source, pipelines, collection_limits,
  ).unwrap()
  let bound = @stages.bind_operations(operations, values, max_work=100000).unwrap()
  let local_attachments = []
  let reconciled = []
  for i in 0..<2 {
    if use_snapshots {
      reconciled.push(
        @local_inputs.attach_reconciled(
          environment_inputs[i],
          @stages.operations_stage_at(operations, i).unwrap(),
          max_work=1000000,
        ).unwrap(),
      )
      continue
    }
    local_attachments.push(
      @local_inputs.attach(
        local_declarations[i],
        @stages.operations_stage_at(operations, i).unwrap(),
        max_work=100000,
      ).unwrap(),
    )
  }
  let checked = @stage_results.collect_checked(operations, results, {
    max_results: 10,
    max_work: 100000,
    max_nodes: 10000,
    max_text_bytes: 100000,
  }).unwrap()
  let stages = @pipeline_check_context.attach_stage_contexts(
    bound,
    checked,
    contexts,
    capacity_policy,
    max_work=1000000,
    max_text_bytes=1000000,
  ).unwrap()
  let limits : @stage_results.WiringLimits = {
    max_work: 100000,
    max_text_bytes: 100000,
    max_imports: 10,
    max_exports: 10,
  }
  let wiring = @stage_results.wire_results(source, ports, imports, limits).unwrap()
  let alternative = @stage_results.wire_results(
    source, alternative_ports, imports, limits,
  ).unwrap()
  ports.clear()
  imports.clear()
  contexts.clear()
  (stages, wiring, alternative, local_attachments, reconciled, coverage)
}

///|
test "Result imports and root exports attach to exact staged publication owners" {
  let (stages, wiring, alternative, _) = wired_fixture()
  let attached = @pipeline_check_context.attach_result_wiring(
    stages,
    wiring,
    max_work=1000000,
    max_text_bytes=1000000,
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.wired_stage_contexts(attached),
      stages,
    ),
  )
  assert_true(
    physical_equal(@pipeline_check_context.result_wiring(attached), wiring),
  )
  let imported = @stage_results.import_at(
    @stage_results.attached_imports(
      @stage_results.wiring_imports_at(wiring, 1).unwrap(),
    ),
    0,
  ).unwrap()
  assert_true(
    physical_equal(
      @stage_results.input_stage(imported),
      @stage_results.wiring_stage_at(wiring, 0).unwrap(),
    ),
  )
  assert_eq(@stage_results.export_count(wiring), 1)
  assert_true(
    physical_equal(
      @stage_results.export_stage(@stage_results.export_at(wiring, 0).unwrap()),
      @stage_results.wiring_stage_at(wiring, 1).unwrap(),
    ),
  )
  let (sw, st) = @pipeline_check_context.stage_usage(stages)
  let (ww, wt) = @stage_results.wiring_usage(wiring)
  let mut shared_work = 0
  let mut shared_text = 0
  for i in 0..<2 {
    let (w, t) = @results.checked_orders_usage(
      @pipeline_check_context.checked_orders(
        @pipeline_check_context.parameter_context(
          @pipeline_check_context.stage_context_at(stages, i).unwrap(),
        ),
      ),
    )
    shared_work += w
    shared_text += t
  }
  let (work, text) = @pipeline_check_context.wired_usage(attached)
  assert_eq((work, text), (sw + ww - shared_work + 2, st + wt - shared_text))
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      wiring,
      max_work=work,
      max_text_bytes=text,
    )
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      wiring,
      max_work=work - 1,
      max_text_bytes=text,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      wiring,
      max_work=work,
      max_text_bytes=text - 1,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      wiring,
      max_work=0,
      max_text_bytes=text,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      wiring,
      max_work=-1,
      max_text_bytes=text,
    )
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      wiring,
      max_work=work,
      max_text_bytes=-1,
    )
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      alternative,
      max_work=1000000,
      max_text_bytes=1000000,
    )
    is Err(ForeignOrders(1)),
  )
  let (_, foreign, _, _) = wired_fixture()
  assert_true(
    @pipeline_check_context.attach_result_wiring(
      stages,
      foreign,
      max_work=1000000,
      max_text_bytes=1000000,
    )
    is Err(ForeignSource),
  )
}
