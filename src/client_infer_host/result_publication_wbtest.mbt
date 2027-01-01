///|
fn publication_result_limits() -> @publication_host.PublicationOutputExportLimits {
  let wire : @relation.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 64,
  }
  {
    max_result_fields: 10,
    max_result_mapping_work: 10000,
    max_result_order_work: 10000,
    max_result_workspace_entries: 1000,
    max_rows: 10,
    values: {
      max_nodes: 1000,
      max_text_bytes: 10000,
      max_depth: 64,
      max_work: 10000,
    },
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: 10,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 64,
    },
    max_batch_bytes: 10000,
  }
}

///|
test "checked Infer Result exports keep independent output custody" {
  let calls = Ref(0)
  let (active, _) = original_observation_failure_fixture(calls)
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    active.occurrence,
  )
  assert_eq(step, 2)
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  let capacity = reserve_original_infer_publication_capacity(active, 65664L, 0L).unwrap()
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(),
    completed_sources=[],
  ).unwrap()
  issuance_finish(issued)
  let limits = publication_result_limits()
  let compiled = active.run_binding.unwrap().compiled
  let selection = @publication_host.prepare_client_compiled_result_transformation(
    compiled,
    0,
    limits.schema.max_bytes,
    limits.schema.max_nodes,
    limits.schema.max_depth,
  ).unwrap()
  assert_eq(
    @publication_host.client_result_transformation_name(selection),
    "answer",
  )
  assert_eq(
    @publication_host.client_result_transformation_task(selection),
    task,
  )
  let expected = @publication.prepare_result_definition(
    @publication_host.prepared_client_identity(active.occurrence.owner).program_definition_cid,
    "answer",
  ).unwrap()
  assert_eq(
    @publication.publication_contract_identity(
      @publication_host.client_result_transformation_definition(selection),
    ),
    @publication.publication_contract_identity(
      @publication.result_definition_contract(expected),
    ),
  )
  let consumers = [
    acquire_output(active).unwrap(),
    acquire_output(active).unwrap(),
  ]
  let exports = consumers.map(consumer => {
    let completed = @relation.restrict_completed_output(
      output(consumer).unwrap(),
      () => output(consumer) is Some(_),
    )
    @publication_host.start_client_result_transformation(
      selection, completed, limits,
    ).unwrap()
  })
  assert_false(cleanup(active).unwrap())
  assert_true(observation_issuance_value(issued) is Some(_))
  for index, publication in exports {
    let mut complete = false
    for _ in 0..<1000 {
      let (done, work) = publication.advance(1).unwrap()
      assert_true(work <= 1)
      if done {
        complete = true
        break
      }
    }
    assert_true(complete)
    let exported = publication.finish().unwrap()
    assert_true(publication.finish() is Err(Output(Closed)))
    let mut wire = ""
    while exported.next().unwrap() is Some(chunk) {
      wire += chunk
    }
    wire += exported.finish().unwrap()
    assert_eq(
      wire, "[{\"id\":\"a\",\"outcome\":\"failed:timeout\",\"value\":null}]",
    )
    exported.cancel()
    assert_true(release_output(consumers[index]))
    assert_false(release_output(consumers[index]))
    assert_true(output(consumers[index]) is None)
    if index == 0 {
      assert_true(output(consumers[1]) is Some(_))
      assert_true(observation_issuance_value(issued) is Some(_))
      assert_false(cleanup(active).unwrap())
    }
  }
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
}

///|
test "Infer Result selection and cancellation do not invent a task or release another consumer" {
  let calls = Ref(0)
  let (active, _) = original_observation_failure_fixture(calls)
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  let capacity = reserve_original_infer_publication_capacity(active, 65664L, 0L).unwrap()
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(),
    completed_sources=[],
  ).unwrap()
  issuance_finish(issued)
  let held = acquire_output(active).unwrap()
  let uses = active.output_uses
  let limits = publication_result_limits()
  let compiled = active.run_binding.unwrap().compiled
  assert_true(
    @publication_host.prepare_client_compiled_result_transformation(
      compiled,
      1,
      limits.schema.max_bytes,
      limits.schema.max_nodes,
      limits.schema.max_depth,
    )
    is Err(MissingResult),
  )
  assert_eq(active.output_uses, uses)
  let selection = @publication_host.prepare_client_compiled_result_transformation(
    compiled,
    0,
    limits.schema.max_bytes,
    limits.schema.max_nodes,
    limits.schema.max_depth,
  ).unwrap()
  let completed = @relation.restrict_completed_output(output(held).unwrap(), () => {
    output(held) is Some(_)
  })
  let limited = @publication_host.start_client_result_transformation(
    selection,
    completed,
    { ..limits, max_result_mapping_work: 0, },
  ).unwrap()
  assert_true(limited.advance(1) is Err(Output(ResultView(Limit))))
  assert_false(limited.cancel())
  assert_eq(active.output_uses, uses)
  let surviving = @publication_host.start_client_result_transformation(
    selection, completed, limits,
  ).unwrap()
  let pending = @publication_host.start_client_result_transformation(
    selection, completed, limits,
  ).unwrap()
  assert_false(pending.advance(1).unwrap().0)
  assert_true(pending.cancel())
  assert_false(pending.cancel())
  assert_true(pending.finish() is Err(Output(Closed)))
  assert_true(pending.advance(1) is Err(Output(Closed)))
  assert_true(surviving.advance(1) is Ok((false, 1)))
  assert_true(surviving.cancel())
  assert_true(output(held) is Some(_))
  assert_false(cleanup(active).unwrap())
  assert_true(release_output(held))
  assert_true(
    @publication_host.start_client_result_transformation(
      selection, completed, limits,
    )
    is Err(Output(ResultView(Unavailable))),
  )
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
}
