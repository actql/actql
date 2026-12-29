///|
test "Graph stores all 101 received node rows" {
  let number = @contract.primitive(@contract.NumberType, nullable=false)
  let props = @carrier.rows(
    [],
    field_set=@carrier.Closed,
    max_fields=1,
    max_name_bytes=20,
  ).unwrap()
  let node = @carrier.graph_node_definition(
    "N",
    [number],
    props,
    ["Node"],
    max_fields=1,
    max_name_bytes=20,
  ).unwrap()
  let graph = @carrier.graph(
    "sha256:" + "0".repeat(64),
    [node],
    [],
    max_definitions=1,
    max_contract_work=1000,
  ).unwrap()
  let limits = selected_graph_limits(
    carrier_budget(@execution.execution_capacity(262144L, 524288L).unwrap()),
  )
  let builder = @graph_storage.prepare(graph, DeclaredNodes, limits).unwrap()
  for i in 0..<101 {
    let id = @value.checked_number_value(i.to_double(), number).unwrap()
    @graph_storage.append_node(builder, 0, [id], []).unwrap()
  }
  let stored = @graph_storage.finish(builder).unwrap()
  assert_eq(@graph_storage.node_count(stored), 101)
  let measured = @graph_storage.measured_input_value_bytes(stored)
  assert_true(measured > 10000)
  for row_short in [true, false] {
    let bounded = if row_short {
      { ..limits, max_input_rows: 100, }
    } else {
      selected_graph_limits(
        carrier_budget(
          @execution.execution_capacity(measured.to_int64() - 1L, 524288L).unwrap(),
        ),
      )
    }
    let refused = @graph_storage.prepare(graph, DeclaredNodes, bounded).unwrap()
    for i in 0..<100 {
      @graph_storage.append_node(
        refused,
        0,
        [@value.checked_number_value(i.to_double(), number).unwrap()],
        [],
      ).unwrap()
    }
    let issue = @graph_storage.append_node(
      refused,
      0,
      [@value.checked_number_value(100.0, number).unwrap()],
      [],
    )
    if row_short {
      assert_true(issue is Err(InputRowLimit))
    } else {
      assert_true(issue is Err(ValueLimit))
    }
    assert_true(@graph_storage.cancel(refused))
    assert_eq(@graph_storage.builder_retained_value_bytes(refused), 0)
    assert_false(@graph_storage.cancel(refused))
  }
  @graph_storage.discard(stored)
  assert_false(@graph_storage.available(stored))
}

///|
test "Events store all 101 received records" {
  let number = @contract.primitive(@contract.NumberType, nullable=false)
  let id = @schema.Unqualified("id")
  let time = @schema.Unqualified("time")
  let limits = selected_record_limits(
    carrier_budget(@execution.execution_capacity(262144L, 524288L).unwrap()),
  )
  let fields = [(id, Some(number)), (time, Some(number))]
  let pair = @carrier.rows(
    fields,
    field_set=@carrier.Closed,
    max_fields=2,
    max_name_bytes=20,
  ).unwrap()
  let simple = @record_storage.prepare(
    @carrier.events(pair, id~, time~).unwrap(),
    limits,
  ).unwrap()
  for i in 0..<101 {
    let value = @value.checked_number_value(i.to_double(), number).unwrap()
    @record_storage.append(simple, [(id, value), (time, value)]).unwrap()
  }
  let original = @record_storage.finish(simple).unwrap()
  assert_eq(@record_storage.record_count(original), 101)
  @record_storage.discard(original)
  assert_eq(@record_storage.record_count(original), 0)
  let text = @contract.primitive(@contract.StringType, nullable=false)
  let payload = @schema.Unqualified("payload")
  let rows = @carrier.rows(
    [(id, Some(number)), (time, Some(number)), (payload, Some(text))],
    field_set=@carrier.Closed,
    max_fields=3,
    max_name_bytes=32,
  ).unwrap()
  let events = @carrier.events(rows, id~, time~).unwrap()
  let data = @value.checked_text_value("z".repeat(1100), text).unwrap()
  let fields = (i : Int32) => {
    let key = @value.checked_number_value(i.to_double(), number).unwrap()
    [(id, key), (time, key), (payload, data)]
  }
  let builder = @record_storage.prepare(events, limits).unwrap()
  for i in 0..<101 {
    @record_storage.append(builder, fields(i)).unwrap()
  }
  let stored = @record_storage.finish(builder).unwrap()
  assert_eq(@record_storage.record_count(stored), 101)
  let measured = @record_storage.measured_input_value_bytes(stored)
  assert_true(measured > 100000)
  for row_short in [true, false] {
    let bounded = if row_short {
      { ..limits, max_input_records: 100, }
    } else {
      selected_record_limits(
        carrier_budget(
          @execution.execution_capacity(measured.to_int64() - 1L, 524288L).unwrap(),
        ),
      )
    }
    let refused = @record_storage.prepare(events, bounded).unwrap()
    for i in 0..<100 {
      @record_storage.append(refused, fields(i)).unwrap()
    }
    let issue = @record_storage.append(refused, fields(100))
    if row_short {
      assert_true(issue is Err(InputRecordLimit))
    } else {
      assert_true(issue is Err(ValueLimit))
    }
    assert_true(@record_storage.cancel(refused))
    assert_eq(@record_storage.builder_retained_value_bytes(refused), 0)
    assert_false(@record_storage.cancel(refused))
  }
  @record_storage.discard(stored)
  assert_eq(@record_storage.record_count(stored), 0)
}

///|
test "Vectors share record admission for 101 distinct identities" {
  let number = @contract.primitive(@contract.NumberType, nullable=false)
  let vector = @contract.vector_contract(2, nullable=false).unwrap()
  let id = @schema.Unqualified("id")
  let components = @schema.Unqualified("v")
  let rows = @carrier.rows(
    [(id, Some(number)), (components, Some(vector))],
    field_set=@carrier.Closed,
    max_fields=2,
    max_name_bytes=20,
  ).unwrap()
  let vectors = @carrier.vectors(
    rows,
    ids=[id],
    components~,
    max_identity_fields=1,
  ).unwrap()
  let limits = selected_record_limits(
    carrier_budget(@execution.execution_capacity(262144L, 524288L).unwrap()),
  )
  let builder = @record_storage.prepare(vectors, limits).unwrap()
  for i in 0..<101 {
    let key = @value.checked_number_value(i.to_double(), number).unwrap()
    let pair = @value.prepare_vector_value(2).unwrap()
    assert_true(@value.append_vector_component(pair, i.to_double()))
    assert_true(@value.append_vector_component(pair, 1.0))
    let value = @value.finish_checked_vector_value(pair, vector).unwrap()
    @record_storage.append(builder, [(id, key), (components, value)]).unwrap()
  }
  let stored = @record_storage.finish(builder).unwrap()
  assert_eq(@record_storage.record_count(stored), 101)
  @record_storage.discard(stored)
  assert_eq(@record_storage.record_count(stored), 0)
}
