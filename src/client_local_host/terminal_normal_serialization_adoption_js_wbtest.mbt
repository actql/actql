///|
test "normal terminal Serialization encodes the same admitted ordered input and retires" {
  let text =
    #|{"version":"actql/0.1","id":"mock-terminal-content","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1},{"id":2}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"two.jsonl","preserve_order":true,"bounds":{"max_rows":2,"max_bytes":64}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let f = request_serialization_plan_fixture(
    text~,
    max_bytes=64,
    captured_document=true,
  )
  let content = Ref(None)
  let starts = Ref(0)
  let returns = Ref(0)
  let ports = terminal_content_test_ports(content, starts, {
    cancel: () => true,
    stopped: () => true,
    cleanup: () => {
      returns.val += 1
      Ok(true)
    },
  })
  let run = prepare_live_terminal_content_for_test(f, ports)
  let foreign = request_serialization_plan_fixture(
    text~,
    max_bytes=64,
    captured_document=true,
  )
  let other_request = @publication_host.prepare_source_free_client_request_identity(
    f.prepared,
    "sha256:" + "a".repeat(64),
    "other-terminal-request",
  ).unwrap()
  let before = @resources.ledger_usage(f.parent.ledger)
  assert_true(
    open_live_terminal_content_for_test(f, run, other_request)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(f.parent.ledger), before)
  let setup = open_live_terminal_content_for_test(f, run, f.request)
    .unwrap()
    .unwrap()
  let expected = b"{\"id\":1}\n{\"id\":2}\n"
  let (executed, settlements, generation) = drive_live_terminal_content_for_test(
    f, setup, content, "two.jsonl", 2, expected,
  )
  assert_eq((starts.val, settlements), (1, 1))
  let executed = executed.unwrap()
  let (_, demand) = content.val.unwrap()
  let generation = generation.unwrap()
  assert_true(
    issue_scheduled_source_free_content_invocation(
      run,
      f.prepared,
      foreign.compiled,
      f.definition,
      executed.run,
      generation,
      65536,
      8192,
      64,
    )
    is Err(ForeignOriginal),
  )
  terminal_output_fixture_cleanup(foreign)
  let publish = () => {
    issue_scheduled_source_free_content_invocation(
      run,
      f.prepared,
      f.compiled,
      f.definition,
      executed.run,
      generation,
      65536,
      8192,
      64,
    )
  }
  let (observation, invocation) = publish().unwrap()
  assert_eq(
    @publication.run_evidence_value_name(observation),
    "observation_set",
  )
  assert_eq(
    @publication.publication_contract_name(invocation),
    "run_invocation",
  )
  assert_true(publish() is Err(WrongPhase))
  let native_output = @publication_host.client_serialization_generation_output_for(
    generation,
    f.compiled,
  ).unwrap()
  let result_limits = demand.result_limits.unwrap()
  let result = @publication_host.prepare_client_result_transformation(
    f.prepared,
    0,
    result_limits.schema.max_bytes,
    result_limits.schema.max_nodes,
    result_limits.schema.max_depth,
  ).unwrap()
  assert_eq(@publication_host.client_result_transformation_name(result), "file")
  let view = @publication_host.start_client_result_transformation(
    result, native_output, result_limits,
  ).unwrap()
  let mut ready = false
  for _ in 0..<1000 {
    let (done, work, issue) = view.advance_progress(7)
    assert_true(issue is None && work >= 0 && work <= 7)
    if done {
      ready = true
      break
    }
  }
  assert_true(ready)
  let result_export = view.finish().unwrap()
  view.cancel() |> ignore
  let row = result_export.next().unwrap().unwrap()
  assert_true(row.contains("\"name\":\"two.jsonl\""))
  assert_true(row.contains("\"size_bytes\":18"))
  assert_true(row.contains("\"row_count\":2"))
  assert_true(
    row.contains(
      "sha256:c63f6dd68b68601e7315ea40d28bc34e55379e4fa65f82b1d32228429aeafcde",
    ),
  )
  assert_true(result_export.next().unwrap() is None)
  result_export.finish().unwrap() |> ignore
  assert_eq(result_export.row_count().unwrap(), 1)
  result_export.cancel()
  assert_true(executed.close())
  assert_eq(returns.val, 1)
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
fn terminal_output_fixture_cleanup(
  f : RequestSerializationPlanFixture,
) -> Unit raise {
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "terminal Serialization borrows admitted rows on both sides of ten thousand" {
  let environment = @json.parse(
    @publication_host.client_local_product_assets().environment,
  )
  guard environment is Object(fields) &&
    fields["host_policy_profile"] is Object(profile) &&
    profile["capacity"] is Object(capacity) else {
    fail("Local fixture capacity")
  }
  fields.remove("evidence_bundle_cid")
  capacity["max_artifact_rows"] = Json(10001)
  capacity["max_relation_output_rows"] = Json(10001)
  capacity["max_artifact_bytes"] = Json(200000)
  let body = @identity.from_json(environment, 100000, 100, 1000000)
  let cid = @identity.cid_value(body, 1000000, 100000, 100)
  fields["evidence_bundle_cid"] = Json(cid)
  let wire = @identity.stringify_value(
    @identity.from_json(environment, 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  let environment = @publication_host.admit_local_relation_check_environment(
    wire, cid,
  ).unwrap()
  for (count, one_byte_short) in [(10000, false), (10001, false), (10001, true)] {
    let rows = StringBuilder()
    let expected = StringBuilder()
    for index in 0..<count {
      let row = "{\"id\":\{count - index}}"
      if index > 0 {
        rows.write_char(',')
      }
      rows.write_string(row)
      expected.write_string(row)
      expected.write_char('\n')
    }
    let bytes = @utf8.encode(expected.to_string())
    let ceiling = if one_byte_short {
      bytes.length() - 1
    } else {
      bytes.length()
    }
    let text = request_serialization_document
      .replace(old="{\"id\":2},{\"id\":1}", new=rows.to_string())
      .replace(old="\"max_rows\":2", new="\"max_rows\":10001")
      .replace(old="\"max_bytes\":128", new="\"max_bytes\":\{ceiling}")
    let f = request_serialization_plan_fixture(
      text~,
      max_rows=10001,
      max_bytes=ceiling,
      environment=Some(environment),
      captured_document=true,
    )
    let content = Ref(None)
    let starts = Ref(0)
    let returns = Ref(0)
    let ports = terminal_content_test_ports(content, starts, {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => {
        returns.val += 1
        Ok(true)
      },
    })
    let run = prepare_live_terminal_content_for_test(f, ports)
    let setup = open_live_terminal_content_for_test(f, run, f.request)
      .unwrap()
      .unwrap()
    let (executed, settlements, _) = drive_live_terminal_content_for_test(
      f, setup, content, "out.jsonl", count, bytes,
    )
    if starts.val == 0 && executed is Err(failure) {
      let diagnostic = match local_values_execution_failure_issue(failure) {
        Driver(issue) =>
          @local_driver.local_dispatch_failure_diagnostic(issue).0
        _ => "unexpected failure before Content"
      }
      fail(
        "terminal content predecessor for \{count} rows refused: \{diagnostic}",
      )
    }
    assert_eq(starts.val, 1)
    let (_, demand) = content.val.unwrap()
    assert_eq(demand.generation_rows, 10001)
    assert_eq(demand.limits.generation_bytes, ceiling)
    if one_byte_short {
      let failure = executed.unwrap_err()
      assert_true(
        local_values_execution_failure_issue(failure)
        is Driver(Configuration(SerializationByteLimit)),
      )
      assert_eq(settlements, 0)
      assert_true(retry_local_values_execution_failure_cleanup(failure))
    } else {
      assert_eq(settlements, 1)
      let execution = executed.unwrap()
      let task = @publication_host.client_compiled_run_serialization(f.compiled).unwrap().task
      let quote = @strategy.strategy_assessment(
        @strategy.captured_managed_task_strategy(execution.run, task).unwrap(),
      )
      assert_true(execution.close())
      if count == 10000 {
        assert_terminal_task_execution_one_byte_short(
          text,
          environment,
          ceiling,
          quote.execution_bytes,
        )
      }
    }
    assert_eq(returns.val, 1)
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
}

///|
fn assert_terminal_task_execution_one_byte_short(
  text : String,
  environment : @checked.CheckEnvironment,
  ceiling : Int32,
  required : Int64,
) -> Unit raise {
  let f = request_serialization_plan_fixture(
    text~,
    max_rows=10001,
    max_bytes=ceiling,
    environment=Some(environment),
    captured_document=true,
  )
  let content = Ref(None)
  let starts = Ref(0)
  let returns = Ref(0)
  let ports = terminal_content_test_ports(content, starts, {
    cancel: () => true,
    stopped: () => true,
    cleanup: () => {
      returns.val += 1
      Ok(true)
    },
  })
  let run = prepare_live_terminal_content_for_test(f, ports)
  let setup = open_live_terminal_content_for_test(f, run, f.request)
    .unwrap()
    .unwrap()
  let task = @publication_host.client_compiled_run_serialization(f.compiled).unwrap().task
  let ledger = f.parent.ledger
  let limit = @resources.ledger_limits(ledger).execution_bytes
  let block = Ref(None)
  let before_attempts = Ref(None)
  let scope = open_source_free_local_tasks_guarded(
    setup,
    1024,
    100000,
    () => true,
    prepare_task=Some((index, original) => {
      if index == task {
        if !local_task_preparation_matches(original, original.run, task) ||
          block.val is Some(_) ||
          required <= 0L {
          return Err(Fenced)
        }
        let usage = @resources.ledger_usage(ledger)
        let bytes = limit - usage.reserved_execution_bytes - required + 1L
        match @resources.reserve_capacity(ledger, 0L, bytes) {
          Ok(reservation) => {
            block.val = Some(reservation)
            before_attempts.val = Some(usage.attempts)
          }
          Err(_) => return Err(Fenced)
        }
      }
      Ok(())
    }),
  ).unwrap()
  let failure = drive_local_task_execution_scope(scope).unwrap_err()
  assert_eq(local_values_execution_failure_task(failure), Some(task))
  assert_true(
    local_values_execution_failure_issue(failure)
    is Driver(Execution(Physical(ExecutionLimit))),
  )
  assert_eq((starts.val, returns.val), (0, 0))
  assert_true(content.val is None)
  assert_eq(Some(@resources.ledger_usage(ledger).attempts), before_attempts.val)
  @resources.settle_capacity(ledger, block.val.unwrap()).unwrap()
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "Content output demand exact and one-short fund the constructor before any projection" {
  let retained = request_serialization_output_retained_controls
  let execution = request_serialization_output_execution_controls
  for retention in [true, false] {
    for short in [false, true] {
      let f = request_serialization_plan_fixture()
      let capacity = f.parent.program_capacity.unwrap()
      let before = @resources.preparation_capacity_working_extents(
        capacity,
        f.input,
      ).unwrap()
      let ledger = f.parent.ledger
      let ceiling = @resources.ledger_limits(ledger)
      let usage = @resources.ledger_usage(ledger)
      let shortfall = if short { 1L } else { 0L }
      let blocker = @resources.reserve_capacity(
        ledger,
        if retention {
          ceiling.retained_bytes -
          usage.held_bytes -
          usage.reserved_retention_bytes -
          retained +
          shortfall
        } else {
          0L
        },
        if retention {
          0L
        } else {
          ceiling.execution_bytes -
          usage.reserved_execution_bytes -
          execution +
          shortfall
        },
      ).unwrap()
      let admitted = @resources.ledger_usage(ledger)
      let projections = Ref(0)
      let selected = prepare_request_serialization_output_limits(
        f.parent,
        f.input,
        f.compiled,
        @publication_host.client_compiled_run_serialization(f.compiled).unwrap(),
        () => {
          projections.val += 1
          Some(client_serialization_workspace_ceiling(10000, 10000000))
        },
      )
      assert_true(f.parent.phase == ContentPlanReserved)
      assert_true(f.parent.program_content is NoContent)
      if short {
        assert_eq(projections.val, 0)
        assert_eq(@resources.ledger_usage(ledger), admitted)
        assert_true(
          if retention {
            selected is Err(Capacity(Resource(RetentionLimit)))
          } else {
            selected is Err(Capacity(Resource(ExecutionLimit)))
          },
        )
        assert_eq(
          @resources.preparation_capacity_working_extents(capacity, f.input),
          Ok(before),
        )
      } else {
        assert_eq(projections.val, 1)
        let funded = @resources.ledger_usage(ledger)
        if retention {
          assert_eq(
            funded.held_bytes + funded.reserved_retention_bytes,
            ceiling.retained_bytes,
          )
        } else {
          assert_eq(funded.reserved_execution_bytes, ceiling.execution_bytes)
        }
        let demand = selected.unwrap()
        assert_eq(demand.limits.generation_bytes, 128)
        assert_eq(demand.limits.export_limits.max_rows, 2)
        assert_eq(demand.limits.export_limits.values.max_text_bytes, 10000000)
        assert_eq(demand.limits.export_limits.payload_wire.max_bytes, 10000000)
        assert_eq(
          @resources.preparation_capacity_working_extents(capacity, f.input),
          Ok((before.0 + retained, before.1 + execution)),
        )
      }
      @resources.settle_capacity(ledger, blocker).unwrap()
      terminal_output_fixture_cleanup(f)
    }
  }
}

///|
test "Content output demand rejects foreign input compiler and same-body other Graph before projection" {
  for which in 0..<3 {
    let f = request_serialization_plan_fixture()
    let foreign = request_serialization_plan_fixture()
    let projections = Ref(0)
    let selected = prepare_request_serialization_output_limits(
      f.parent,
      if which == 0 {
        foreign.input
      } else {
        f.input
      },
      if which == 1 {
        foreign.compiled
      } else {
        f.compiled
      },
      @publication_host.client_compiled_run_serialization(
        if which == 2 {
          foreign.compiled
        } else {
          f.compiled
        },
      ).unwrap(),
      () => {
        projections.val += 1
        Some(client_serialization_workspace_ceiling(10000, 10000000))
      },
    )
    assert_true(selected is Err(ForeignOriginal))
    assert_eq(projections.val, 0)
    assert_true(f.parent.phase == ContentPlanReserved)
    terminal_output_fixture_cleanup(f)
    terminal_output_fixture_cleanup(foreign)
  }
}

///|
test "Content output demand preserves original current failure on both sides and fences constructor reentry" {
  for fail_after_projection in [false, true] {
    let armed = Ref(false)
    let projected = Ref(false)
    let f = request_serialization_plan_fixture(current=() => {
      !armed.val || (fail_after_projection && !projected.val)
    })
    let graph = @publication_host.client_compiled_run_serialization(f.compiled).unwrap()
    let projections = Ref(0)
    let reentry = Ref(false)
    armed.val = true
    let result = prepare_request_serialization_output_limits(
      f.parent,
      f.input,
      f.compiled,
      graph,
      () => {
        projections.val += 1
        reentry.val = prepare_request_serialization_output_limits(
            f.parent,
            f.input,
            f.compiled,
            graph,
            () => Some(client_serialization_workspace_ceiling(10000, 10000000)),
          )
          is Err(ForeignOriginal)
        projected.val = true
        Some(client_serialization_workspace_ceiling(10000, 10000000))
      },
    )
    assert_true(result is Err(Capacity(_)))
    assert_eq(projections.val, if fail_after_projection { 1 } else { 0 })
    assert_eq(reentry.val, fail_after_projection)
    assert_true(f.parent.phase == ContentPlanReserved)
    armed.val = false
    assert_true(
      prepare_request_serialization_output_limits(
        f.parent,
        f.input,
        f.compiled,
        graph,
        () => Some(client_serialization_workspace_ceiling(10000, 10000000)),
      )
      is Err(Capacity(_)),
    )
    terminal_output_fixture_cleanup(f)
  }
  let after_projection = Ref(false)
  let original : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let foreign = request_serialization_plan_fixture()
  let f = request_serialization_plan_fixture(current=() => {
    if after_projection.val {
      original.val.unwrap().program_compilation = foreign.parent.program_compilation
    }
    true
  })
  original.val = Some(f.parent)
  let compilation = f.parent.program_compilation
  let selected = prepare_request_serialization_output_limits(
    f.parent,
    f.input,
    f.compiled,
    @publication_host.client_compiled_run_serialization(f.compiled).unwrap(),
    () => {
      after_projection.val = true
      Some(client_serialization_workspace_ceiling(10000, 10000000))
    },
  )
  assert_true(selected is Err(ForeignOriginal))
  after_projection.val = false
  f.parent.program_compilation = compilation
  terminal_output_fixture_cleanup(f)
  terminal_output_fixture_cleanup(foreign)
}

///|
test "Content startup defers the row representation even for a large checked ceiling" {
  let nested =
    #|{"version":"actql/0.1","id":"request-content-compilation","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"array","nullable":false,"items":{"type":"number","nullable":false},"max_items":2}},"rows":[{"id":[2]},{"id":[1]}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let f = request_serialization_plan_fixture(text=nested)
  let demand = prepare_request_serialization_output_limits(
    f.parent,
    f.input,
    f.compiled,
    @publication_host.client_compiled_run_serialization(f.compiled).unwrap(),
    () => Some(client_serialization_workspace_ceiling(10000, 10000000)),
  ).unwrap()
  assert_eq(demand.generation_rows, 2)
  assert_eq(demand.limits.export_limits.max_rows, 2)
  assert_true(
    @execution.execution_capacity_execution_bytes(demand.capacity) < 536870912L,
  )
  terminal_output_fixture_cleanup(f)
  let large = request_serialization_document.replace(
    old="\"max_rows\":2",
    new="\"max_rows\":2147483647",
  )
  let f = request_serialization_plan_fixture(text=large, max_rows=2147483647)
  let profile = client_serialization_workspace_ceiling(10000, 10000000)
  let selected = prepare_request_serialization_output_limits(
    f.parent,
    f.input,
    f.compiled,
    @publication_host.client_compiled_run_serialization(f.compiled).unwrap(),
    () => {
      Some({
        ..profile,
        export_limits: { ..profile.export_limits, max_rows: 2147483647, },
      })
    },
  )
  let startup = selected.unwrap()
  assert_eq(startup.generation_rows, 2147483647)
  assert_true(startup.capacity.execution_bytes < 536870912L)
  terminal_output_fixture_cleanup(f)
}

///|
test "Model output demand shares the same funded checked input projection with complete schema" {
  let f = request_serialized_model_fixture(single_capture=true)
  let demand = prepare_request_serialization_output_limits(
    f.parent,
    f.input,
    f.compiled,
    f.graph.serialization.unwrap(),
    () => Some(client_serialization_workspace_ceiling(10000, 10000000)),
  ).unwrap()
  assert_eq(demand.limits.export_limits.max_rows, 1)
  assert_eq(demand.limits.generation_bytes, 128)
  assert_true(
    @execution.execution_capacity_execution_bytes(demand.capacity) < 536870912L,
  )
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "Content output demand preserves a lower generation row ceiling and refuses its real two-row input" {
  let text = request_serialization_document.replace(
    old="\"max_rows\":2",
    new="\"max_rows\":10",
  )
  let f = request_serialization_plan_fixture(
    text~,
    max_rows=1,
    captured_document=true,
  )
  let component = @publication_host.client_compiled_run_serialization(
    f.compiled,
  ).unwrap()
  let (authored, _) = @lower.serialization_author_guards(component.barrier)
  assert_eq(authored, Some(10L))
  assert_eq(component.max_rows, 1)
  let content = Ref(None)
  let starts = Ref(0)
  let input_rows = Ref(0)
  let returns = Ref(0)
  let ports = terminal_content_test_ports(content, starts, {
    cancel: () => true,
    stopped: () => true,
    cleanup: () => {
      returns.val += 1
      Ok(true)
    },
  })
  let ports = {
    ..ports,
    retain: (step, demand) => {
      input_rows.val = step.producer
        .bind(@execution.producer_read_original_output)
        .map(@execution.completed_row_count)
        .unwrap_or(0)
      (ports.retain)(step, demand)
    },
  }
  let run = prepare_live_terminal_content_for_test(f, ports)
  let setup = open_live_terminal_content_for_test(f, run, f.request)
    .unwrap()
    .unwrap()
  let (executed, settlements, _) = drive_live_terminal_content_for_test(
    f, setup, content, "out.jsonl", 2, b"{\"id\":2}\n{\"id\":1}\n",
  )
  let failure = executed.unwrap_err()
  assert_true(
    local_values_execution_failure_issue(failure)
    is Driver(Configuration(SerializationRowLimit)),
  )
  assert_eq((input_rows.val, starts.val, settlements), (2, 1, 0))
  let (step, demand) = content.val.unwrap()
  assert_eq(demand.generation_rows, 1)
  assert_eq(demand.limits.export_limits.max_rows, 1)
  assert_true(client_local_content_byte_completion(step) is None)
  assert_true(client_local_content_step_generation(step) is None)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(returns.val, 1)
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}
