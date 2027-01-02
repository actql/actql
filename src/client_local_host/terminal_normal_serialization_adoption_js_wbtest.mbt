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
  for (count, refuse_memory) in [(10000, false), (10001, false), (10001, true)] {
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
    let text = request_serialization_document
      .replace(old="{\"id\":2},{\"id\":1}", new=rows.to_string())
      .replace(old="\"max_rows\":2", new="\"max_rows\":10001")
      .replace(old="\"max_bytes\":128", new="\"max_bytes\":200000")
    let f = request_serialization_plan_fixture(
      text~,
      max_rows=10001,
      max_bytes=200000,
      environment=Some(environment),
      captured_document=true,
    )
    let selected = prepare_request_terminal_serialization_plan(
      f.parent,
      f.input,
      f.request,
      f.compiled,
      f.definition,
    ).unwrap()
    assert_eq(selected.terminal_output.unwrap().generation_rows, 10001)
    assert_eq(selected.execution.rows.max_rows, count)
    complete_request_serialization_preparation(f.parent, f.input, selected).unwrap()
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    let run = begin_request_content_managed_run(f.parent, f.request).unwrap()
    if refuse_memory {
      let ledger = f.parent.ledger
      let usage = @resources.ledger_usage(ledger)
      let available = @resources.ledger_limits(ledger).execution_bytes -
        usage.reserved_execution_bytes
      let blocker = @resources.reserve_capacity(
        ledger,
        0L,
        available - selected.limits.execution_bytes + 1L,
      ).unwrap()
      assert_true(
        start_installed_managed_serialization_prefix(run, f.prepared, selected)
        is Err(SerializationPrefix(Physical(ExecutionLimit))),
      )
      assert_true(run.serialization_prefix is None)
      @resources.settle_capacity(ledger, blocker).unwrap()
      retire_installed_managed_run(run).unwrap()
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
      continue
    }
    let demand = selected.terminal_output.unwrap()
    let prefix = start_installed_managed_serialization_prefix(
      run,
      f.prepared,
      selected,
    ).unwrap()
    let mut completed = None
    for _ in 0..<1000 {
      match advance_client_serialization_prefix(prefix, 1024).unwrap() {
        @local.Complete(result, ..) => {
          completed = Some(result)
          break
        }
        @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
        @local.Failed(@connector.Execution(issue), progress~, ..) =>
          match issue {
            @execution.InputLimit =>
              fail("terminal prefix InputLimit after \{progress} rows")
            @execution.Capture(_, @execution.CaptureLimit) =>
              fail("terminal prefix CaptureLimit after \{progress} rows")
            @execution.Rows(_, @execution.RowLimit) =>
              fail("terminal prefix RowLimit after \{progress} rows")
            _ =>
              fail("terminal prefix rejected execution after \{progress} rows")
          }
        _ => fail("original terminal prefix did not complete")
      }
    }
    let graph = @publication_host.client_compiled_run_serialization(f.compiled).unwrap()
    let output = completed.unwrap()
    let read = @execution.prepare_serialization_input_read(
      graph.barrier,
      output,
    ).unwrap()
    let limits = terminal_test_measured_limits(
      graph.barrier,
      read,
      demand.limits,
    )
    assert_eq(limits.export_limits.max_rows, count)
    let encoder = @publication_host.start_client_serialization_encoder(
      graph.barrier,
      max_rows=demand.generation_rows,
      max_bytes=limits.generation_bytes,
      max_value_nodes=limits.generation_nodes,
      max_value_depth=limits.generation_depth,
      max_frames=limits.generation_frames,
    ).unwrap()
    let input = @publication_host.bind_client_serialization_input_read(
      graph.barrier,
      read,
      encoder,
      None,
    ).unwrap()
    assert_eq(@publication_host.client_serialization_input_rows(input), count)
    let scan = @publication_host.start_client_serialization_input_identity(
      input,
      limits.export_limits.values,
      limits.export_limits.payload_wire,
      limits.export_limits.logical_wire,
      limits.export_limits.schema,
      selected.execution.max_work,
      limits.identity_slots,
    ).unwrap()
    let mut scanned = false
    for _ in 0..<1000 {
      if @execution.advance_completed_relation_identity_scan(scan, 1024).unwrap().0 {
        scanned = true
        break
      }
    }
    assert_true(scanned)
    let receipt = @execution.finish_completed_relation_identity_scan(scan).unwrap()
    @publication_host.bind_client_serialization_input_identity(
      f.compiled,
      input,
      receipt,
      limits.contract_bytes,
      limits.contract_nodes,
      limits.contract_depth,
    ).unwrap()
    |> ignore
    @execution.cancel_completed_relation_export_receipt(receipt)
    @execution.cancel_completed_relation_identity_scan(scan) |> ignore
    let expected = expected.to_string()
    let (encoded, oversized) = terminal_test_bytes(encoder, input, count)
    assert_false(oversized)
    assert_eq(encoded, expected)
    assert_eq(
      @publication.finish_content_bytes(encoder).unwrap().row_count,
      count,
    )
    @publication.cancel_content_byte_encoder(encoder)
    if count == 10001 {
      let encoder = @publication_host.start_client_serialization_encoder(
        graph.barrier,
        max_rows=demand.generation_rows,
        max_bytes=expected.length() - 1,
        max_value_nodes=limits.generation_nodes,
        max_value_depth=limits.generation_depth,
        max_frames=limits.generation_frames,
      ).unwrap()
      let input = @publication_host.bind_client_serialization_input_read(
        graph.barrier,
        read,
        encoder,
        None,
      ).unwrap()
      assert_true(terminal_test_bytes(encoder, input, count).1)
      @publication.cancel_content_byte_encoder(encoder)
    }
    assert_true(
      cleanup_installed_managed_serialization_prefix(run, selected).unwrap(),
    )
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
}

///|
fn terminal_test_measured_limits(
  barrier : @lower.PreparedSerialization,
  input : @execution.SerializationInputRead,
  limits : ClientSerializationWorkspaceLimits,
) -> ClientSerializationWorkspaceLimits raise {
  let cursor = input.measure(limits.export_limits.values).unwrap()
  for _ in 0..<1000 {
    let (result, work) = @execution.advance_completed_serialization_measure(
      cursor, 1024,
    )
    assert_true(work >= 0 && work <= 1024)
    if result.unwrap() is Some(geometry) {
      let (usage, nodes) = input.geometry_usage(geometry).unwrap()
      let other = @execution.prepare_serialization_input_read(
        barrier,
        input.output(),
      ).unwrap()
      assert_true(other.geometry_usage(geometry) is None)
      let measured = size_measured_serialization_workspace(
        barrier,
        input.row_count().unwrap(),
        limits,
        usage,
        nodes,
      ).unwrap()
      assert_eq(measured.generation_bytes, limits.generation_bytes)
      assert_true(
        measured.export_limits.payload_wire.max_bytes <=
        limits.export_limits.payload_wire.max_bytes,
      )
      assert_true(
        measured.export_limits.payload_wire.max_nodes <=
        limits.export_limits.payload_wire.max_nodes,
      )
      break measured
    }
  } nobreak {
    fail("the completed Relation must supply its original dimensions")
  }
}

///|
fn terminal_test_bytes(
  encoder : @publication.ContentByteEncoder,
  input : @publication_host.ClientSerializationInput,
  rows : Int32,
) -> (String, Bool) raise {
  let result = StringBuilder()
  for phase in 0..<=rows {
    if phase > 0 {
      @publication_host.start_client_serialization_input_row(input, phase - 1).unwrap()
    }
    let mut ready = false
    for _ in 0..<1000 {
      match @publication.advance_content_bytes(encoder, 32) {
        ContentBytesContinue(piece, ..) => result.write_string(piece)
        ContentBytesReady(piece, ..) => {
          result.write_string(piece)
          ready = true
          break
        }
        ContentBytesFailed(ContentByteLimit, ..) =>
          return (result.to_string(), true)
        ContentBytesFailed(issue, ..) => fail(@debug.to_string(issue))
      }
    }
    assert_true(ready)
  }
  (result.to_string(), false)
}

///|
test "Content output demand exact and one-short fund the constructor before any projection" {
  // Independent fixed carrier census, not product-produced expected bytes.
  let retained = 13L * 16L + (16L + 70L) * 8L
  let levels = client_local_value_node_proof_depth().to_int64() + 2L
  let execution = (82L + 4L * levels) * 16L +
    (83L + 325L + (10L + 14L) * levels) * 8L
  for retention in [true, false] {
    for short in [false, true] {
      let f = request_serialization_plan_fixture()
      let capacity = f.parent.program_capacity.unwrap()
      let before = @resources.preparation_capacity_working_extents(
        capacity,
        f.input,
      ).unwrap()
      let ceiling = @resources.ledger_limits(f.parent.ledger)
      let blocker = @resources.reserve_capacity(
        f.parent.ledger,
        if retention {
          ceiling.retained_bytes -
          before.0 -
          retained +
          (if short { 1L } else { 0L })
        } else {
          0L
        },
        if retention {
          0L
        } else {
          ceiling.execution_bytes -
          before.1 -
          execution +
          (if short { 1L } else { 0L })
        },
      ).unwrap()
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
      @resources.settle_capacity(f.parent.ledger, blocker).unwrap()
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
