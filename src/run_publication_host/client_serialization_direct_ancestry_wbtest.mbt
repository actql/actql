///|
fn cross_stage_capture_serialization_owner() -> PreparedClientProgram raise {
  let serialized = multi_source_program
    .replace(
      old="\"fields\":[\"id\",\"left_amount\",\"right_amount\"],\"from\":\"ordered\"",
      new="\"fields\":[\"name\",\"content\"],\"from\":\"attachment\"",
    )
    .replace(
      old="{\"as\":\"ordered\",\"sort\":[{\"id\":\"asc\"},{\"left_amount\":\"asc\"},{\"right_amount\":\"asc\"}]}",
      new="{\"as\":\"attachment\",\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"id\"],\"name\":\"joined.jsonl\",\"order_by\":[{\"id\":\"asc\"}],\"bounds\":{\"max_rows\":10,\"max_bytes\":1024}}}",
    )
  // Preserve both original Direct occurrences, but serialize the left only.
  // An unrelated captured task does not provide input coverage.
  multi_source_prepared(
    serialized
    .replace(
      old=",\"right_rows\":{\"result\":{\"result\":\"rows\",\"stage\":\"acquire_right\"}}",
      new="",
    )
    .replace(
      old="{\"from\":\"left_rows\",\"join\":{\"kind\":\"inner\",\"max_output_rows\":100,\"on\":[{\"left\":\"id\",\"right\":\"id\"}],\"select\":{\"id\":\"left.id\",\"left_amount\":\"left.amount\",\"right_amount\":\"right.amount\"},\"with\":\"right_rows\"}}",
      new="{\"from\":\"left_rows\",\"select\":[\"id\",\"amount\"]}",
    ),
  )
}

///|
test "terminal serialization refuses an unrelated ordinary Source capture" {
  let owner = cross_stage_capture_serialization_owner()
  let task = @strategy.graph_stage_operation_task(owner.graph, 2, 1).unwrap()
  assert_eq(@strategy.graph_captured_prefix(owner.graph), 2)
  assert_true(
    issue_prepared_client_acquired_serialization_plan_graph(
      owner,
      task,
      1,
      10,
      1024,
      10000,
      run_materials_limits().sequence,
      1000000,
      100000,
      100,
    )
    is Err(UnsupportedGraph),
  )
}

///|
test "serialization's original source selection distinguishes a captured port and a residual port" {
  let left =
    #|{"id":"acquire_left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]}
  let query = multi_source_program
    .replace(
      old="\"connector\":\"crm/right\",\"resource\":\"r\"}},\"results\":{\"rows\":{\"fields\":[\"id\",\"amount\"],\"from\":\"captured\"}},\"steps\":[{\"as\":\"filtered\",\"filter\":\"id >= 0\"},",
      new="\"connector\":\"crm/right\",\"resource\":\"r\"}},\"results\":{\"rows\":{\"fields\":[\"id\",\"amount\"],\"from\":\"captured\"}},\"steps\":[",
    )
    .replace(
      old="\"fields\":[\"id\",\"left_amount\",\"right_amount\"],\"from\":\"ordered\"",
      new="\"fields\":[\"name\",\"content\"],\"from\":\"attachment\"",
    )
    .replace(
      old="{\"as\":\"ordered\",\"sort\":[{\"id\":\"asc\"},{\"left_amount\":\"asc\"},{\"right_amount\":\"asc\"}]}",
      new="{\"as\":\"attachment\",\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"id\"],\"name\":\"joined.jsonl\",\"order_by\":[{\"id\":\"asc\"}],\"bounds\":{\"max_rows\":10,\"max_bytes\":1024}}}",
    )
  let residual_left =
    #|{"id":"acquire_left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"derived"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]},{"from":"captured","derive":{"extra":{"literal":1}},"as":"derived"}]}
  let residual = query.replace(old=left, new=residual_left)
  for (document, supplied) in [(query, false), (residual, true)] {
    let owner = multi_source_prepared(document)
    let unit = 2
    let task = @strategy.graph_stage_operation_task(owner.graph, unit, 1).unwrap()
    let program = @strategy.graph_program(owner.graph)
    let policy = @checked.prepare_serialization_output_source_policy(
      program, unit, 1, 10000, 1000000, 100000, 100,
    ).unwrap()
    let direct = select_client_direct_acquisition_occurrences(owner, 10000).unwrap()
    if !supplied {
      assert_eq(
        client_direct_acquisition_binding_at(direct, 0),
        Some(CaptureTask(0)),
      )
      let coverage = client_serialization_direct_source_coverage(
        owner, task, unit, policy, 10000,
      ).unwrap()
      assert_eq(coverage.occurrences.bindings, [
        CaptureTask(0),
        SupplyPort(1, 0),
      ])
      continue
    }
    assert_eq(
      client_direct_acquisition_binding_at(direct, 0),
      Some(SupplyPort(0, 0)),
    )
    assert_eq(
      client_direct_acquisition_binding_at(direct, 1),
      Some(SupplyPort(1, 0)),
    )
    assert_eq(
      @strategy.graph_stage_target_task(owner.graph, 0, @pipeline.Step(2)),
      Some(0),
    )
  }
}

///|
test "terminal serialization distinguishes two Whole inputs in one original task" {
  let document =
    #|{"version":"actql/0.1","id":"whole-join-content","stages":[{"id":"joined","inputs":{"left_rows":{"connector":"crm/main","resource":"r"},"right_rows":{"connector":"crm/right","resource":"r"}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","left_amount":"left.amount","right_amount":"right.amount"}}},{"as":"unique","assert_rows":{"unique_by":["id"]}},{"as":"attachment","serialize":{"format":"jsonl","fields":["id","left_amount","right_amount"],"name":"joined.jsonl","order_by":[{"id":"asc"},{"left_amount":"asc"},{"right_amount":"asc"}],"bounds":{"max_rows":10,"max_bytes":1024}}}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"joined","result":"file"}}}}
  let owner = multi_source_prepared(document)
  let task = @strategy.graph_stage_operation_task(owner.graph, 0, 2).unwrap()
  let program = @strategy.graph_program(owner.graph)
  let policy = @checked.prepare_serialization_output_source_policy(
    program, 0, 2, 10000, 1000000, 100000, 100,
  ).unwrap()
  let available = Ref(10000)
  let selected = select_client_direct_acquisition_occurrences_owned(
    DirectPure(owner),
    owner,
    available,
  ).unwrap()
  // The two checked Source ports spend three policy probes each. Since these
  // loads belong to the Serialize Unit, there are no upstream import checks.
  let required = @checked.source_execution_count(program) +
    6 +
    (10000 - available.val)
  let coverage = client_serialization_direct_source_coverage(
    owner, task, 0, policy, required,
  ).unwrap()
  assert_eq(coverage.occurrences.bindings, selected.bindings)
  assert_true(
    coverage.upstream is IndependentProducers(upstream) && upstream.is_empty(),
  )
  assert_true(
    client_serialization_direct_source_coverage(
      owner,
      task,
      0,
      policy,
      required - 1,
    )
    is None,
  )
  let component = issue_prepared_client_acquired_serialization_plan_component(
    owner,
    task,
    2,
    10,
    1024,
    10000,
    run_materials_limits().sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  let direct = client_serialization_plan_direct_occurrences(component, owner).unwrap()
  let left = client_direct_acquisition_occurrence_at(direct, 0).unwrap()
  let right = client_direct_acquisition_occurrence_at(direct, 1).unwrap()
  assert_true(left.0 == right.0 && left.2 == right.2 && left.1 != right.1)
  assert_true(
    client_serialization_plan_direct_occurrences(
      component,
      multi_source_prepared(document),
    )
    is None,
  )
}

///|
test "terminal serialization publishes fixed labels but refuses unproved output values" {
  let document =
    #|{"version":"actql/0.1","id":"whole-unpivot-content","stages":[{"id":"main","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"remote","derive":{"first":{"field":"id"},"second":{"field":"id"}},"as":"selected"},{"unpivot":{"columns":["first","second"],"keep":["id"],"name_column":"metric","value_column":"value"},"as":"reshaped"},{"assert_rows":{"unique_by":["id","metric"]}},{"serialize":{"format":"jsonl","fields":["id","metric","value"],"name":"rows.jsonl","order_by":[{"id":"asc"},{"metric":"asc"}],"bounds":{"max_rows":102,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let with_other_unknown = document.replace(
    old="\"second\":{\"field\":\"id\"}",
    new="\"second\":{\"literal\":9}",
  )
  for (text, only_labels) in [(document, true), (with_other_unknown, false)] {
    let owner = multi_source_prepared(text)
    guard prepared_client_serialization_occurrences(owner) is [(task, step)] else {
      fail("Expected one original serialization occurrence")
    }
    let checked = @strategy.graph_program(owner.graph)
    let policy = @checked.prepare_serialization_output_source_policy(
      checked, 0, step, 10000, 1000000, 100000, 100,
    ).unwrap()
    let source = @checked.publication_policy_source_at(policy, 0).unwrap()
    assert_false(
      @checked.source_execution_subject(source).direct_policy.unwrap().unknown_provenance,
    )
    assert_true(policy.unknown_provenance)
    assert_eq(
      @checked.publication_policy_has_unknown_values(policy),
      !only_labels,
    )
    let coverage = client_serialization_direct_source_coverage(
      owner, task, 0, policy, 10000,
    )
    assert_true(coverage is Some(_))
    let planned = issue_prepared_client_acquired_serialization_plan_graph(
      owner,
      task,
      step,
      102,
      8192,
      100000,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    if !only_labels {
      assert_true(planned is Err(UnsupportedGraph))
      continue
    }
    let component = match planned {
      Ok(component) => component
      Err(UnsupportedGraph) =>
        fail("The checked serialization graph was rejected")
      Err(Preparation(_)) => fail("Serialization preparation was rejected")
      Err(Input(_)) => fail("Serialization input was rejected")
      Err(PolicyClosure(_)) => fail("The policy closure was rejected")
      Err(_) => fail("The serialization plan could not be issued")
    }
    assert_eq(
      @publication.captured_effect_dependency_body_cid(component.policy),
      policy.cid,
    )
    let direct = client_serialization_plan_direct_occurrences(component, owner)
    assert_eq(
      client_direct_acquisition_occurrence_at(direct.unwrap(), 0),
      Some((0, 0, task)),
    )
  }
}
