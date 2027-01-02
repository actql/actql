///|
test "same checked Content input shape selects original row and column demand before prefix construction" {
  let text =
    #|{"version":"actql/0.1","id":"three-column-terminal-content","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"label":{"type":"string","nullable":false},"qty":{"type":"number","nullable":false}},"rows":[{"id":2,"label":"original","qty":4}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":128}},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let f = request_serialization_plan_fixture(
    text~,
    captured_document=true,
    max_rows=1,
  )
  let component = @publication_host.client_compiled_run_serialization(
    f.compiled,
  ).unwrap()
  let schema = @pipeline.serialization_input_schema(
    @lower.serialization_checked(component.barrier),
  )
  // The byte encoder selects just id, but the original retained input has
  // all three checked fields before projection.
  assert_eq(@schema.field_count(schema), 3)
  assert_eq(component.max_rows, 1)
  let content = Ref(None)
  let starts = Ref(0)
  let actual_row : Ref[String?] = Ref(None)
  let ports = terminal_content_test_ports(content, starts, {
    cancel: () => true,
    stopped: () => true,
    cleanup: () => Ok(true),
  })
  let ports = {
    ..ports,
    retain: (step, demand) => {
      actual_row.val = step.producer
        .bind(@execution.producer_read_original_output)
        .bind(output => {
          @execution.completed_output_row_wire(output, 0, 10000, 1000, 100).to_option()
        })
      (ports.retain)(step, demand)
    },
  }
  let run = prepare_live_terminal_content_for_test(f, ports)
  assert_eq(starts.val, 0)
  let setup = open_live_terminal_content_for_test(f, run, f.request)
    .unwrap()
    .unwrap()
  let (executed, settlements, _) = drive_live_terminal_content_for_test(
    f, setup, content, "out.jsonl", 1, b"{\"id\":2}\n",
  )
  assert_eq((starts.val, settlements), (1, 1))
  assert_eq(actual_row.val, Some("{\"id\":2,\"label\":\"original\",\"qty\":4}"))
  let (_, demand) = content.val.unwrap()
  let output_limits = demand.limits.export_limits
  assert_eq(demand.generation_rows, 1)
  assert_eq(demand.limits.generation_bytes, 128)
  assert_eq(output_limits.max_rows, 1)
  assert_eq(
    output_limits.logical_wire.max_nodes,
    output_limits.payload_wire.max_nodes + 3,
  )
  // The ledger holds the pre-read constructor, not the full writer shape.
  // Reproduce the actual input-independent control reservation from this
  // checked demand; the scheduler funds the measured Relation separately.
  assert_true(
    @execution.execution_capacity_execution_bytes(demand.capacity) <
    @execution.execution_capacity_execution_bytes(
      client_serialization_workspace_capacity(demand.limits).unwrap(),
    ),
  )
  assert_true(demand.result_limits is Some(_))
  let ordinary = client_local_preparation_initial_limits(
    client_local_resource_policy(),
  ).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(demand.capacity) <
    ordinary.execution_bytes,
  )
  assert_true(executed.unwrap().close())
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}
