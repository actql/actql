///|
fn whole_serialization_bound_fixture(
  text : String,
) -> (
  ClientRequestPreparation[Array[Int32]],
  @publication_host.PreparedClientProgram,
  ClientInstalledSequenceContracts,
  Int32,
  @execution.GeneratedSequence,
) raise {
  let (parent, _, prepared, _) = request_whole_source_fixture(
    text~,
    reserve_plan=false,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("the checked Whole Serialization occurrence")
  }
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let original = contracts.original
  let sequence = prepare_serialization_prefix_sequence(
    prepared,
    task,
    step,
    contracts,
    original.values_body,
    original.fragment_body,
    original.ordered_body,
    true,
    true,
    None,
  ).unwrap()
  (parent, prepared, contracts, task, sequence)
}

///|
fn whole_serialization_settled_input(
  sequence : @execution.GeneratedSequence,
  port : Int32,
  count : Int32,
) -> @local.ManagedProviderInput {
  let owner = @execution.generated_sequence_owner(sequence)
  let captured = @execution.capture_input(
    owner,
    port,
    Array::makei(count, row => {
      funded_value_cursor("{\"id\":" + (row + 1).to_string() + "}")
    }),
    max_rows=count,
    {
      max_nodes: 10000,
      max_depth: 20,
      max_text_bytes: 10000,
      max_work: 100000,
    },
  ).unwrap()
  @local.managed_provider_supplied_relation_input(
    @execution.prepare_supplied_relation_read(owner, port, captured, () => true).unwrap(),
  )
}

///|
async test "Whole Serialization bounds both sides of the original 100-row UNPIVOT ceiling" {
  let text =
    #|{"version":"actql/0.1","id":"whole-unpivot","stages":[{"id":"main","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"from":"remote","derive":{"first":{"field":"id"},"second":{"field":"id"}},"as":"selected"},{"unpivot":{"columns":["first","second"],"keep":["id"],"name_column":"metric","value_column":"value"},"as":"reshaped"},{"assert_rows":{"unique_by":["id","metric"]}},{"serialize":{"format":"jsonl","fields":["id","metric","value"],"name":"rows.jsonl","order_by":[{"id":"asc"},{"metric":"asc"}],"bounds":{"max_rows":100,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let (parent, prepared, _, task, sequence) = whole_serialization_bound_fixture(
    text,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(_, step)] else {
    fail("the original serializer")
  }
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    100,
    8192,
    100000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  for (count, expected) in [(50, 100), (51, 102)] {
    let input = whole_serialization_settled_input(sequence, 0, count)
    let admitted_rows = settled_whole_serialization_row_bound(sequence, [], [
      input,
    ]).unwrap()
    assert_eq(admitted_rows, expected)
    let plan = client_local_capacity_plan(
      [sequence],
      admitted_rows,
      scalar_values=true,
      metered_rows=Some(admitted_rows),
      serialization_prefix=Some(component.barrier),
    )
    let provider = @local.local_bounded_relation_provider(
      plan.execution,
      plan.measurement,
      sequence,
    ).unwrap()
    let capacity = @local.managed_provider_capacity(provider, sequence).unwrap()
    let ledger = @resources.create_ledger({
      planning_work: 10000,
      attempts: 1,
      holdings: 0,
      transfer_bytes: 0L,
      retained_bytes: 536870912L,
      execution_bytes: 536870912L,
    }).unwrap()
    let prefix = start_serialization_prefix_provider(
      sequence,
      provider,
      capacity,
      [input],
      plan.execution,
      plan.measurement,
      ledger,
      None,
    ).unwrap()
    let mut completed = None
    for _ in 0..<1000 {
      match advance_client_serialization_prefix(prefix, 256).unwrap() {
        @local.Complete(output, ..) => {
          completed = Some(output)
          break
        }
        @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
        _ => fail("the Whole UNPIVOT prefix did not complete")
      }
    }
    let completion = completed.unwrap()
    assert_eq(@execution.completed_row_count(completion), expected)
    let encoder = @publication_host.start_client_serialization_encoder(
      component.barrier,
      max_rows=100,
      max_bytes=8192,
      max_value_nodes=4096,
      max_value_depth=16,
      max_frames=100,
    ).unwrap()
    let encoding = @publication_host.bind_client_serialization_completed_input(
      component.barrier,
      completion,
      encoder,
    )
    if count == 50 {
      let input = encoding.unwrap()
      assert_eq(@publication_host.client_serialization_input_rows(input), 100)
      let bytes : Array[Byte] = []
      let (written, _) : (
        Result[
          @publication.ContentByteCompletion,
          @publication_host.ClientSerializationWriteIssue[Unit],
        ],
        Int32,
      ) = @publication_host.write_client_serialization_input(
        input,
        100000,
        () => false,
        chunk => {
          for byte in chunk {
            bytes.push(byte)
          }
          Ok(())
        },
      )
      let expected = StringBuilder()
      for row in 1..<=50 {
        expected.write_string(
          "{\"id\":\{row},\"metric\":\"first\",\"value\":\{row}}\n",
        )
        expected.write_string(
          "{\"id\":\{row},\"metric\":\"second\",\"value\":\{row}}\n",
        )
      }
      let original = @utf8.encode(expected.to_string())
      assert_eq(Bytes::from_array(bytes), original)
      let generated = written.unwrap()
      assert_eq(generated.row_count, 100)
      assert_eq(generated.content_cid, "sha256:" + @sha.hex(original))
    } else {
      assert_true(encoding is Err(RowLimit))
    }
    @publication.cancel_content_byte_encoder(encoder)
    assert_true(cleanup_client_serialization_prefix(prefix).unwrap())
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  assert_true(
    terminal_serialization_prefix_row_bound(sequence, _ => None, 0) is None,
  )
  assert_true(
    terminal_serialization_prefix_row_bound(
      sequence,
      _ => Some(1073741824),
      1073741824,
    )
    is None,
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "Whole Serialization uses each checked JOIN producer and receiving port" {
  let text =
    #|{"version":"actql/0.1","id":"whole-join-ports","stages":[{"id":"left","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"right","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"joined","inputs":{"right":{"result":{"stage":"right","result":"rows"}},"left":{"result":{"stage":"left","result":"rows"}}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"max_output_rows":10000},"as":"selected"},{"serialize":{"format":"jsonl","fields":["id"],"name":"rows.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":100,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"joined","result":"file"}}}}
  let (parent, prepared, contracts, task, sequence) = whole_serialization_bound_fixture(
    text,
  )
  let upstream = [
    prepare_terminal_serialization_upstream(prepared, task, 1, contracts).unwrap(),
    prepare_terminal_serialization_upstream(prepared, task, 0, contracts).unwrap(),
  ]
  assert_not_eq(upstream[0].input, upstream[1].input)
  for (left, right) in [(100, 1), (1, 100)] {
    let inputs = [
      whole_serialization_settled_input(upstream[0].sequence, 0, right),
      whole_serialization_settled_input(upstream[1].sequence, 0, left),
    ]
    assert_eq(
      settled_whole_serialization_row_bound(sequence, upstream, inputs),
      Some(100),
    )
  }
  abort_request_preparation_after_cleanup(parent).unwrap()
}
