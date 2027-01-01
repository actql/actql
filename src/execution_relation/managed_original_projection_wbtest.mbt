///|
test "managed full completed projection preserves original output through publication bridge" {
  let owner = row_owner("")
  let raw = completed_output(
    evaluate_sequence_components(
      registered_relation_contracts(),
      prepared_sequence(owner),
      [],
      ["values_0"],
      run_limits(),
      { remaining: 10000, max_frames: 100, },
    ).unwrap(),
    Step(0),
  ).unwrap()
  let original_live = Ref(true)
  let table = raw.table.unwrap()
  assert_eq(RelationRows::field_names(table), ["a", "b"])
  // Authored physical order differs from the receiving canonical schema.
  let original = restrict_completed_output(
    {
      ..raw,
      table: Some(
        ColumnTable({
          owner,
          id: "values_0",
          names: ["b", "a"],
          columns: [
            [
              IndexedRows::read_cell(table, 0, 1),
              IndexedRows::read_cell(table, 1, 1),
            ],
            [
              IndexedRows::read_cell(table, 0, 0),
              IndexedRows::read_cell(table, 1, 0),
            ],
          ],
          count: 2,
          selection: None,
        }),
      ),
    },
    () => original_live.val,
  )
  let values = prepare_managed_output_values(
    owner,
    Step(0),
    2,
    stream_value_limits(),
    4096,
    managed_test_measure_limits(),
  ).unwrap()
  let live = Ref(true)
  let retention = prepare_managed_output_retention_port(values, (
    receipt : ManagedOutputValueReceipt,
  ) => Some((receipt, 7, 128L, () => live.val))).unwrap()
  for row in 0..<2 {
    match append_completed_projection_managed_values(values, original, row) {
      Ok(_) => ()
      Err(Admission(InvalidCheckedRow)) =>
        append_completed_projection_managed_wire(
          values,
          original,
          row,
          {
            max_columns: 2,
            max_order_work: 100,
            max_bytes: 4096,
            max_nodes: 100,
            max_depth: 10,
          },
          retained_row_test_limits(),
        ).unwrap()
      Err(_) => abort("the original completed projection must copy")
    }
  }
  let material = retain_managed_output(
    retention,
    finish_managed_output_values(values).unwrap(),
  ).unwrap()
  let prepared = prepare_completion(
    registered_relation_contracts(),
    prepared_sequence(owner),
    ["values_0"],
    10000,
    1000,
  ).unwrap()
  let port = prepare_managed_completion_port(
    selected_managed_execution_profile(),
    prepared,
    Step(0),
    1000,
    10000,
    (_ : Unit) => Some(material),
  ).unwrap()
  let completed = complete_managed_output(port, ()).unwrap()
  // This original's UTF-8, decoded-key, node and depth charges are the
  // same as the legacy row codec, including exact-cap acceptance.
  let receiver = typed_receiver(
    owner,
    "[{\"select\":[\"a\",\"b\"]}]",
    target=Step(0),
  )
  let input = prepare_managed_producer_read(
    receiver, 0, owner, completed, 1000, 10000,
  ).unwrap()
  let typed = prepare_managed_producer_bridge(
    input,
    2,
    stream_value_limits(),
    1000,
    10000,
  ).unwrap()
  let limits : RetainedRowDecodeLimits = {
    max_bytes: 13,
    max_nodes: 3,
    max_depth: 1,
    max_text_bytes: 2,
  }
  for
    short in [
      { ..limits, max_bytes: 12, },
      { ..limits, max_nodes: 2, },
      { ..limits, max_depth: 0, },
      { ..limits, max_text_bytes: 1, },
    ] {
    let limited = prepare_managed_producer_bridge(
      input,
      2,
      stream_value_limits(),
      1000,
      10000,
    ).unwrap()
    assert_true(
      bind_managed_producer_typed_rows(limited, original, short, _ => true),
    )
    assert_true(measure_managed_producer_typed_row(limited, 0) is None)
    close_managed_producer_bridge(limited)
  }
  let foreign = managed_projection_original(owner)
  assert_false(
    bind_managed_producer_typed_rows(typed, foreign, limits, _ => true),
  )
  assert_false(
    bind_managed_producer_typed_rows(typed, original, limits, _ => false),
  )
  let reservations : Array[Int64] = []
  assert_true(
    bind_managed_producer_typed_rows(typed, original, limits, bytes => {
      reservations.push(bytes)
      true
    }),
  )
  assert_eq(typed.typed_rows.unwrap().positions.unwrap()[0], 1)
  assert_false(
    bind_managed_producer_typed_rows(typed, original, limits, _ => true),
  )
  assert_true(measure_managed_producer_typed_row(typed, 1) is None)
  for row in 0..<2 {
    let measured = measure_managed_producer_typed_row(typed, row).unwrap()
    let wire = completed_output_row_wire(original, row, 13, 3, 1).unwrap()
    let (bytes, nodes, _, scratch) = measured_managed_producer_row_usage(
      measured,
    )
    assert_eq(bytes, wire.length().to_int64())
    assert_eq(nodes, 3L)
    assert_true(scratch > 0L)
    append_managed_producer_typed_row(measured).unwrap()
  }
  assert_eq(reservations.length(), 1)
  assert_true(reservations[0] > 0L)
  let read = finish_managed_producer_bridge(typed, 1000, 10000).unwrap()
  assert_eq(producer_read_row_count(read), 2)
  assert_true(producer_read_cell(read, 0, 0) is Some(Number(1.0)))
  let converted = producer_read_original_output(read).unwrap()
  assert_true(completed_output_same_occurrence(original, converted))
  assert_false(completed_output_same_occurrence(foreign, converted))
  close_managed_producer_bridge(typed)
  assert_false(producer_read_available(read))
  let revoked = prepare_managed_producer_bridge(
    input,
    2,
    stream_value_limits(),
    1000,
    10000,
  ).unwrap()
  assert_true(
    bind_managed_producer_typed_rows(revoked, original, limits, _ => true),
  )
  let measured = measure_managed_producer_typed_row(revoked, 0).unwrap()
  original_live.val = false
  assert_true(append_managed_producer_typed_row(measured) is Err(Unavailable))
  original_live.val = true
  let geometry = managed_publication_bridge_import_geometry(
    completed, material, 1000, 10000,
  ).unwrap()
  assert_eq(geometry.max_rows, 2)
  assert_true(geometry.values.max_nodes < stream_value_limits().max_nodes)
  assert_true(geometry.row.max_bytes < 10000)
  assert_true(
    managed_publication_bridge_import_geometry(completed, material, 1, 10000)
    is None,
  )
  let bridge = prepare_managed_publication_bridge(
    completed,
    material,
    2,
    stream_value_limits(),
    1000,
    10000,
  ).unwrap()
  for wire in ["{\"a\":1,\"b\":0}", "{\"a\":0,\"b\":1}"] {
    append_managed_publication_bridge_wire(
      bridge,
      wire,
      retained_row_test_limits(),
    ).unwrap()
  }
  let converted = finish_managed_publication_bridge(bridge).unwrap()
  let receipt = content_borrow_export(converted)
  assert_true(
    physical_equal(
      completed_relation_export_original_source(receipt).unwrap(),
      converted,
    ),
  )
  let foreign = managed_projection_original(owner)
  assert_eq(completed_row_count(foreign), completed_row_count(converted))
  assert_false(completed_relation_export_matches_output(receipt, foreign))
  assert_eq(completed_row_count(converted), 2)
  assert_false(converted.completion.readmitted)
  assert_true(completed_output_same_occurrence(original, converted))
  original_live.val = false
  assert_false(completed_output_same_occurrence(original, converted))
  assert_true(completed_output_available(converted))
  original_live.val = true
  live.val = false
  assert_true(completed_relation_export_original_source(receipt) is None)
  assert_false(completed_output_available(converted))
  assert_false(completed_output_same_occurrence(original, converted))
  live.val = true
  assert_true(
    physical_equal(
      completed_relation_export_original_source(receipt).unwrap(),
      converted,
    ),
  )
  let released = content_borrow_export(converted)
  cancel_completed_relation_export_receipt(released)
  assert_true(completed_relation_export_original_source(released) is None)
  close_managed_publication_bridge(bridge)
  assert_true(completed_relation_export_original_source(receipt) is None)
  assert_false(completed_output_available(converted))
  assert_true(completed_output_available(original))
  material.receipt.reference_rows.clear()
  let reference_free = prepare_managed_producer_bridge(
    input,
    2,
    stream_value_limits(),
    1000,
    10000,
  ).unwrap()
  assert_true(reference_free.references is ReferenceFree)
  assert_true(
    bind_managed_producer_typed_rows(reference_free, original, limits, _ => true),
  )
  let measured = measure_managed_producer_typed_row(reference_free, 0).unwrap()
  let (bytes, nodes, text, _) = measured_managed_producer_row_usage(measured)
  assert_eq((bytes, nodes, text), (13L, 3L, 2L))
  append_managed_producer_typed_row(measured).unwrap()
  append_managed_producer_typed_row(
    measure_managed_producer_typed_row(reference_free, 1).unwrap(),
  ).unwrap()
  let budget = reference_free.admitted.buffer.budget
  let imported = finish_managed_producer_bridge(reference_free, 1000, 10000).unwrap()
  guard imported.bound.output.table is Some(AdmittedTable(table)) else {
    fail("expected independently admitted typed rows")
  }
  let projection = table.projection_measure.unwrap()
  guard projection.funding is ProjectionImported(bytes) else {
    fail("expected funding to require the admitted bytes")
  }
  assert_eq(
    Some(bytes),
    measured_output_retention_bytes(budget, budget.nodes, budget.text),
  )
  close_managed_producer_bridge(reference_free)
  assert_false(producer_read_available(imported))
}

///|
fn managed_projection_original(
  owner : @lower.BoundPrepared,
) -> CompletedOutput raise {
  completed_output(
    evaluate_sequence_components(
      registered_relation_contracts(),
      prepared_sequence(owner),
      [],
      ["values_0"],
      run_limits(),
      { remaining: 10000, max_frames: 100, },
    ).unwrap(),
    Step(0),
  ).unwrap()
}

///|
fn managed_projection_stream(
  owner : @lower.BoundPrepared,
  original : CompletedOutput,
) -> ManagedOutputValues {
  prepare_managed_output_values(
    owner,
    Step(0),
    2,
    stream_value_limits(),
    4096,
    managed_test_measure_limits(),
    completed_projection=Some(original),
  ).unwrap()
}

///|
fn managed_projection_copy(
  values : ManagedOutputValues,
  original : CompletedOutput,
  row : Int32,
) -> Result[Unit, ManagedOutputValueIssue] {
  append_completed_projection_managed_wire(
    values,
    original,
    row,
    {
      max_columns: 2,
      max_order_work: 100,
      max_bytes: 4096,
      max_nodes: 100,
      max_depth: 10,
    },
    retained_row_test_limits(),
  )
}

///|
test "managed bridge keeps the staged producer occurrence at the same live operation port" {
  let operations =
    #|,{"from":"seed","select":["a","b"],"as":"first"},{"from":"seed","select":["a","b"],"as":"second"}
  let owner = row_owner(operations)
  let original_live = Ref(true)
  let original = restrict_completed_output(managed_projection_original(owner), () => {
    original_live.val
  })
  let stage_read = (receiver, step, output) => {
    prepare_producer_read(
      receiver,
      bind_completed_operation_input(receiver, step, 0, receiver, output).unwrap(),
      1000,
      10000,
    ).unwrap()
  }
  let staged = stage_read(owner, 1, original)
  let other_operation = stage_read(owner, 2, original)
  let equal_rows = stage_read(owner, 1, managed_projection_original(owner))
  let other_owner = row_owner(operations)
  let foreign = stage_read(
    other_owner,
    1,
    managed_projection_original(other_owner),
  )
  assert_true(
    bind_completed_operation_input(other_owner, 1, 0, owner, original)
    is Err(ProducerBindingMismatch),
  )
  let values = managed_projection_stream(owner, original)
  let retention = prepare_managed_output_retention_port(values, receipt => {
    Some((receipt, 7, 128L, () => true))
  }).unwrap()
  for row in 0..<2 {
    managed_projection_copy(values, original, row).unwrap()
  }
  let material = retain_managed_output(
    retention,
    finish_managed_output_values(values).unwrap(),
  ).unwrap()
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let selected = select_generated_sequence_step(generated, 0).unwrap()
  let output_port = prepare_managed_completion_port(
    selected_managed_execution_profile(),
    generated_completion_preparation(selected),
    Step(0),
    1000,
    10000,
    (_ : Unit) => Some(material),
  ).unwrap()
  let managed = complete_managed_output(output_port, ()).unwrap()
  let input = prepare_managed_operation_read(owner, 1, 0, owner, managed, 1000).unwrap()
  let bridge = prepare_managed_producer_bridge(
    input,
    2,
    stream_value_limits(),
    1000,
    10000,
  ).unwrap()
  for row in 0..<2 {
    let wire = completed_output_row_wire(original, row, 13, 3, 1).unwrap()
    append_managed_producer_bridge_wire(
      bridge,
      wire,
      retained_row_test_limits(),
    ).unwrap()
  }
  let actual = finish_managed_producer_bridge(bridge, 1000, 10000).unwrap()
  assert_false(physical_equal(staged, actual))
  assert_true(producer_read_matches_original_operation(actual, staged))
  assert_false(
    producer_read_matches_original_operation(actual, other_operation),
  )
  assert_false(producer_read_matches_original_operation(actual, equal_rows))
  assert_false(producer_read_matches_original_operation(actual, foreign))
  original_live.val = false
  assert_false(producer_read_matches_original_operation(actual, staged))
  original_live.val = true
  close_managed_producer_bridge(bridge)
  assert_false(producer_read_matches_original_operation(actual, staged))
}

///|
test "managed completed projection refuses partial and reordered copy provenance" {
  let owner = row_owner("")
  let original = managed_projection_original(owner)
  let partial = managed_projection_stream(owner, original)
  managed_projection_copy(partial, original, 0).unwrap()
  assert_true(
    finish_managed_output_values(partial).unwrap().completed_projection is None,
  )
  let reordered = managed_projection_stream(owner, original)
  managed_projection_copy(reordered, original, 1).unwrap()
  managed_projection_copy(reordered, original, 0).unwrap()
  assert_true(
    finish_managed_output_values(reordered).unwrap().completed_projection
    is None,
  )
}

///|
test "managed completed projection refuses equal-valued foreign source mixing" {
  let owner = row_owner("")
  let original = managed_projection_original(owner)
  let foreign = managed_projection_original(owner)
  assert_false(completed_output_same_occurrence(original, foreign))
  let mixed = managed_projection_stream(owner, original)
  managed_projection_copy(mixed, original, 0).unwrap()
  managed_projection_copy(mixed, foreign, 1).unwrap()
  assert_true(
    finish_managed_output_values(mixed).unwrap().completed_projection is None,
  )
  let other = managed_projection_stream(owner, original)
  managed_projection_copy(other, foreign, 0).unwrap()
  managed_projection_copy(other, foreign, 1).unwrap()
  assert_true(
    finish_managed_output_values(other).unwrap().completed_projection is None,
  )
}

///|
test "managed completed projection does not authenticate manual equal row admission" {
  let owner = row_owner("")
  let original = managed_projection_original(owner)
  let values = managed_projection_stream(owner, original)
  for wire in ["{\"a\":1,\"b\":0}", "{\"a\":0,\"b\":1}"] {
    let cells = decode_retained_row(
      values.buffer.schema,
      wire,
      retained_row_test_limits(),
    ).unwrap()
    append_managed_output_values(values, cells.length(), column => {
      cells.get(column)
    }).unwrap()
  }
  assert_true(
    finish_managed_output_values(values).unwrap().completed_projection is None,
  )
}

///|
test "managed completed projection rejects a foreign receiving owner" {
  let owner = row_owner("")
  let foreign = row_owner("")
  let original = managed_projection_original(owner)
  assert_true(
    prepare_managed_output_values(
      foreign,
      Step(0),
      2,
      stream_value_limits(),
      4096,
      managed_test_measure_limits(),
      completed_projection=Some(original),
    )
    is Err(Admission(InvalidCheckedRow)),
  )
}

///|
test "managed completed projection cancellation and expired source cannot seal a copy" {
  let owner = row_owner("")
  let original = managed_projection_original(owner)
  let cancelled = managed_projection_stream(owner, original)
  managed_projection_copy(cancelled, original, 0).unwrap()
  assert_true(cancel_managed_output_values(cancelled))
  assert_true(finish_managed_output_values(cancelled) is Err(Closed))
  assert_true(cancelled.completed_projection is None)
  let live = Ref(true)
  let restricted = restrict_completed_output(original, () => live.val)
  let expired = managed_projection_stream(owner, restricted)
  live.val = false
  assert_true(managed_projection_copy(expired, restricted, 0) is Err(_))
  match finish_managed_output_values(expired) {
    Ok(receipt) => assert_true(receipt.completed_projection is None)
    Err(_) => ()
  }
}

///|
test "managed completed projection keeps dense checked value conversion provenance" {
  let owner = capture_fixture()
  let (source, _) = retained_fixture(owner, Ref(true))
  let importing = prepare_completed_output_import(
    source,
    2,
    stream_value_limits(),
    row_wire_limits(),
    64,
  ).unwrap()
  for row in 0..<2 {
    append_completed_output_import(importing, output_fixture_row(owner, row)).unwrap()
  }
  let original = finish_completed_output_import(importing).unwrap()
  let values = prepare_managed_output_values(
    owner,
    Step(1),
    2,
    stream_value_limits(),
    4096,
    managed_test_measure_limits(),
    completed_projection=Some(original),
  ).unwrap()
  for row in 0..<2 {
    append_completed_projection_managed_values(values, original, row).unwrap()
  }
  let receipt = finish_managed_output_values(values).unwrap()
  guard receipt.completed_projection is Some((identity, target)) else {
    abort("the complete dense copy must preserve its original occurrence")
  }
  assert_true(physical_equal(identity, original.completion.result_identity))
  assert_eq(target, Step(1))
}

///|
test "managed completed projection preserves an exact empty original without row work" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"a\":{\"type\":\"number\",\"nullable\":false},\"b\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[]},\"as\":\"seed\"}]",
  )
  let original = managed_projection_original(owner)
  assert_eq(completed_row_count(original), 0)
  let values = managed_projection_stream(owner, original)
  let live = Ref(true)
  let retention = prepare_managed_output_retention_port(values, (
    receipt : ManagedOutputValueReceipt,
  ) => Some((receipt, 7, 128L, () => live.val))).unwrap()
  let receipt = finish_managed_output_values(values).unwrap()
  guard receipt.completed_projection is Some((identity, target)) else {
    abort("the exact completed empty copy has no missing rows")
  }
  assert_eq(receipt.rows, 0)
  assert_true(physical_equal(identity, original.completion.result_identity))
  assert_eq(target, original.target)
  let material = retain_managed_output(retention, receipt).unwrap()
  let generated = prepare_completion(
    registered_relation_contracts(),
    prepared_sequence(owner),
    ["values_0"],
    10000,
    1000,
  ).unwrap()
  let port = prepare_managed_completion_port(
    selected_managed_execution_profile(),
    generated,
    target,
    1000,
    10000,
    (_ : Unit) => Some(material),
  ).unwrap()
  let output = complete_managed_output(port, ()).unwrap()
  let geometry = managed_publication_bridge_import_geometry(
    output, material, 2, 3,
  ).unwrap()
  assert_eq(geometry.max_rows, 0)
  assert_eq(geometry.row.max_bytes, 3)
  // "values_0" is verified twice and both original schema names once.
  assert_eq(geometry.name_bytes, 18)
  assert_true(
    prepare_managed_publication_bridge(
      output,
      material,
      geometry.max_rows,
      geometry.values,
      geometry.entries,
      geometry.name_bytes - 1,
    )
    is Err(Completion(Limit)),
  )
  let bridge = prepare_managed_publication_bridge(
    output,
    material,
    geometry.max_rows,
    geometry.values,
    geometry.entries,
    geometry.name_bytes,
  ).unwrap()
  let converted = finish_managed_publication_bridge(bridge).unwrap()
  assert_eq(completed_row_count(converted), 0)
  assert_true(completed_output_same_occurrence(original, converted))
  live.val = false
  assert_false(completed_output_available(converted))
  close_managed_publication_bridge(bridge)
}

///|
test "managed completed projection retains the original output row refusal boundary" {
  let owner = row_owner("")
  let original = managed_projection_original(owner)
  let values = prepare_managed_output_values(
    owner,
    Step(0),
    1,
    stream_value_limits(),
    4096,
    managed_test_measure_limits(),
    completed_projection=Some(original),
  ).unwrap()
  managed_projection_copy(values, original, 0).unwrap()
  assert_true(
    managed_projection_copy(values, original, 1) is Err(Admission(CaptureLimit)),
  )
  assert_true(finish_managed_output_values(values) is Err(Closed))
  assert_true(values.completed_projection is None)
}

///|
test "managed publication import quotes actual long text separately from syntax nodes" {
  let owner = capture_fixture()
  let generated = prepare_completion(
    registered_relation_contracts(),
    prepared_sequence(owner),
    ["select_1"],
    10000,
    1000,
  ).unwrap()
  let values = prepare_managed_output_values(
    owner,
    Step(1),
    2,
    stream_value_limits(),
    5000,
    { max_work: 20000, max_bytes: 20000, max_nodes: 1000, max_depth: 10, },
  ).unwrap()
  let retention = prepare_managed_output_retention_port(values, (
    receipt : ManagedOutputValueReceipt,
  ) => Some((receipt, 7, 9000L, () => true))).unwrap()
  for row in 0..<2 {
    let schema = @pipeline.schema_at(
      @lower.pipeline(@lower.bound_preparation(owner)),
      Step(1),
    ).unwrap()
    let cells = Array::makei(@schema.field_count(schema), column => {
      let field = @schema.field_at(schema, column).unwrap()
      let text = if @schema.reference_name(field.name) == "n" {
        (row + 1).to_string()
      } else {
        "\"" + "x".repeat(4096) + "\""
      }
      @admitted.admit(field.contract, input_cursor(text), {
        max_nodes: 10,
        max_text_bytes: 5000,
        max_depth: 2,
      }).unwrap()
    })
    append_managed_output_values(values, cells.length(), column => {
      cells.get(column)
    }).unwrap()
  }
  let receipt = finish_managed_output_values(values).unwrap()
  let material = retain_managed_output(retention, receipt).unwrap()
  let port = prepare_managed_completion_port(
    managed_test_profile(),
    generated,
    Step(1),
    1000,
    10000,
    (_ : Unit) => Some(material),
  ).unwrap()
  let output = complete_managed_output(port, ()).unwrap()
  let geometry = managed_publication_bridge_import_geometry(
    output, material, 2, 20000,
  ).unwrap()
  assert_eq(geometry.max_rows, 2)
  assert_eq(geometry.values.max_nodes, receipt.usage.nodes)
  assert_true(geometry.row.max_bytes > 4096)
  assert_true(geometry.row.max_nodes < 100)
  assert_true(geometry.row.max_nodes < geometry.row.max_bytes)
}

///|
test "original publication proves decimal and timestamp scalar wire bounds" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"d\":{\"type\":\"decimal\",\"precision\":4,\"scale\":2,\"nullable\":true},\"t\":{\"type\":\"timestamp\",\"nullable\":true}},\"rows\":[{\"d\":\"1.20\",\"t\":\"2000-02-29T12:30:00.000Z\"}]},\"as\":\"values_0\"}]",
  )
  let preparation = prepare_completion(
    registered_relation_contracts(),
    prepared_sequence(owner),
    ["values_0"],
    10000,
    1000,
  ).unwrap()
  let admitted = prepare_admitted_output(
    owner,
    Step(0),
    1,
    stream_value_limits(),
  ).unwrap()
  append_admitted_output_wire(
    admitted,
    "{\"d\":\"1.20\",\"t\":\"2000-02-29T12:30:00.000Z\"}",
    retained_row_test_limits(),
  ).unwrap()
  let rows = finish_admitted_output(admitted).unwrap()
  let port = prepare_trusted_output_port(preparation, Step(0), 1000, 10000, (
    _ : Unit,
  ) => Some(rows)).unwrap()
  let original = complete_trusted_output(port, ()).unwrap()
  let values = prepare_managed_output_values(
    owner,
    Step(0),
    1,
    stream_value_limits(),
    4096,
    { ..managed_test_measure_limits(), max_depth: 100, },
  ).unwrap()
  let live = Ref(true)
  let retention = prepare_managed_output_retention_port(values, (
    receipt : ManagedOutputValueReceipt,
  ) => Some((receipt, 7, 128L, () => live.val))).unwrap()
  append_completed_projection_managed_values(values, original, 0).unwrap()
  let material = retain_managed_output(
    retention,
    finish_managed_output_values(values).unwrap(),
  ).unwrap()
  let port = prepare_managed_completion_port(
    selected_managed_execution_profile(),
    preparation,
    Step(0),
    1000,
    10000,
    (_ : Unit) => Some(material),
  ).unwrap()
  let completed = complete_managed_output(port, ()).unwrap()
  assert_eq(material.receipt.measured_depth, 100)
  let bytes = managed_output_value_row_wire_bound(
    material.receipt,
    None,
    10,
    1000,
  ).unwrap()
  let limits : RetainedRowDecodeLimits = {
    max_bytes: bytes,
    max_nodes: 5,
    max_depth: 1,
    max_text_bytes: bytes,
  }
  assert_true(
    managed_publication_original_fits_row_limits(
      completed, material, limits, 10, bytes,
    ),
  )
  for
    narrow in [
      { ..limits, max_bytes: bytes - 1, },
      { ..limits, max_text_bytes: bytes - 1, },
      { ..limits, max_nodes: 4, },
      { ..limits, max_depth: 0, },
    ] {
    assert_false(
      managed_publication_original_fits_row_limits(
        completed, material, narrow, 10, bytes,
      ),
    )
  }
  live.val = false
  assert_false(
    managed_publication_original_fits_row_limits(
      completed, material, limits, 10, bytes,
    ),
  )
}

///|
test "shared typed backing preserves independent accounting and cleanup" {
  let owner = row_owner("")
  let preparation = prepare_completion(
    registered_relation_contracts(),
    prepared_sequence(owner),
    ["values_0"],
    10000,
    1000,
  ).unwrap()
  let admitted = prepare_admitted_output(
    owner,
    Step(0),
    2,
    stream_value_limits(),
  ).unwrap()
  for wire in ["{\"a\":1,\"b\":0}", "{\"a\":0,\"b\":1}"] {
    append_admitted_output_wire(admitted, wire, retained_row_test_limits()).unwrap()
  }
  let rows = finish_admitted_output(admitted).unwrap()
  let rows = {
    ..rows,
    projection_measure: Some(projection_storage_measure(rows, None)),
  }
  let backing = rows.rows
  let port = prepare_trusted_output_port(preparation, Step(0), 1000, 10000, (
    _ : Unit,
  ) => Some(rows)).unwrap()
  let original = complete_trusted_output(port, ()).unwrap()
  let issue_output = fn(short : Int64) {
    let values = managed_projection_stream(owner, original)
    let retention = prepare_managed_output_retention_port(values, receipt => {
      Some(
        (
          receipt,
          7,
          managed_output_value_storage_bytes(receipt).unwrap() - short,
          () => true,
        ),
      )
    }).unwrap()
    for row in 0..<2 {
      append_completed_projection_managed_values(values, original, row).unwrap()
    }
    let receipt = finish_managed_output_values(values).unwrap()
    // The funded flat lane omits the empty per-row reference lists.
    // This unbudgeted Number fixture builds them before sealing.
    receipt.reference_rows.clear()
    let material = retain_managed_output(retention, receipt).unwrap()
    let port = prepare_managed_completion_port(
      selected_managed_execution_profile(),
      preparation,
      Step(0),
      1000,
      10000,
      (_ : Unit) => Some(material),
    ).unwrap()
    complete_managed_output(port, ()).unwrap()
  }
  let output = issue_output(0L)
  let receiver = typed_receiver(
    owner,
    "[{\"select\":[\"a\",\"b\"]}]",
    target=Step(0),
  )
  let prepare_for = fn(output, limits) {
    let input = prepare_managed_producer_read(
      receiver, 0, owner, output, 1000, 10000,
    ).unwrap()

    let bridge = prepare_managed_producer_bridge(
      input,
      2,
      stream_value_limits(),
      1000,
      10000,
      deferred_reclamation=true,
    ).unwrap()
    guard bind_managed_producer_typed_rows(bridge, original, limits, _ => true) else {
      abort("the nominal producer must bind before sharing")
    }
    bridge
  }

  let limits = retained_row_test_limits()
  let prepare = limits => prepare_for(output, limits)
  let underfunded = prepare_for(issue_output(1L), limits)
  assert_false(
    share_managed_producer_typed_rows(underfunded, () => true, (_, _, _, _) => {
      abort("an uncovered backing cannot be borrowed")
    }).unwrap(),
  )
  assert_eq(underfunded.imported_rows, 0)
  assert_true(advance_close_managed_producer_bridge(underfunded, 1))
  let legacy = prepare(limits)
  let mut transfer_bytes = 0L
  for row in 0..<2 {
    let measured = measure_managed_producer_typed_row(legacy, row).unwrap()
    let (bytes, _, _, _) = measured_managed_producer_row_usage(measured)
    assert_eq(bytes, 13L)
    transfer_bytes += bytes
    append_managed_producer_typed_row(measured).unwrap()
  }
  let legacy_usage = managed_producer_bridge_import_usage(legacy).unwrap()
  assert_eq(legacy_usage, rows.usage)
  let legacy_read = finish_managed_producer_bridge(legacy, 1000, 10000).unwrap()
  let legacy_projection = legacy.rows.val.unwrap().projection_measure.unwrap()
  guard legacy_projection.funding is ProjectionImported(bytes) else {
    fail("expected the copied rows to fund their exact backing")
  }
  let backing_bytes = bytes
  assert_eq(managed_completed_output_storage_bytes(output), Some(backing_bytes))
  assert_true(
    managed_output_value_row_wire_bound(
      output.material.receipt,
      None,
      2,
      limits.max_bytes,
    ).unwrap() >=
    13,
  )
  // The receiver pays the same descriptor even for a tiny original whose
  // calibrated DATA cost differs between the JS and Native targets.
  let paid = fn(count, usage, view, transfer) {
    count == 2 &&
    usage == legacy_usage &&
    view == 328L &&
    transfer == transfer_bytes &&
    transfer == 26L
  }
  let check_original = fn() {
    guard backing.length() == 2 &&
      backing[0].length() == 2 &&
      backing[1].length() == 2 &&
      backing[0][0] is @admitted.Number(1.0) &&
      backing[1][1] is @admitted.Number(1.0) else {
      abort("the shared source backing was changed")
    }
  }

  let limited = prepare({ ..limits, max_text_bytes: 1, })
  assert_false(
    share_managed_producer_typed_rows(limited, () => true, paid).unwrap(),
  )
  assert_true(measure_managed_producer_typed_row(limited, 0) is None)
  assert_true(advance_close_managed_producer_bridge(limited, 1))

  let rejected = prepare(limits)
  assert_true(
    share_managed_producer_typed_rows(rejected, () => true, (_, _, view, _) => {
      view <= 327L
    })
    is Err(Admission(CaptureLimit)),
  )
  assert_eq(rejected.imported_rows, 0)
  assert_true(rejected.rows.val is None)
  assert_true(advance_close_managed_producer_bridge(rejected, 1))
  check_original()

  let revoked = prepare(limits)
  let current = Ref(true)
  assert_true(
    share_managed_producer_typed_rows(revoked, () => current.val, (_, _, _, _) => {
      current.val = false
      true
    })
    is Err(Unavailable),
  )
  assert_eq(revoked.imported_rows, 0)
  assert_true(revoked.rows.val is None)
  assert_true(revoked.live.val)
  assert_true(managed_completed_output_available(output))
  assert_true(advance_close_managed_producer_bridge(revoked, 1))
  check_original()

  let stopped = prepare(limits)
  assert_true(
    share_managed_producer_typed_rows(stopped, () => true, (_, _, _, _) => {
      close_managed_producer_bridge(stopped)
      true
    })
    is Err(Unavailable),
  )
  assert_eq(stopped.imported_rows, 0)
  assert_true(stopped.rows.val is None)
  assert_true(advance_close_managed_producer_bridge(stopped, 1))
  check_original()

  let prepared = prepare(limits)
  let refused_port = { ..prepared.port, verify: (_ : Unit) => None, }
  let failed = { ..prepared, port: refused_port, }
  assert_true(
    share_managed_producer_typed_rows(failed, () => true, paid).unwrap(),
  )
  assert_true(failed.admitted.buffer.rows.is_empty())
  assert_true(
    finish_managed_producer_bridge(failed, 1000, 10000)
    is Err(Completion(Unverified)),
  )
  assert_false(failed.admitted.buffer.open)
  assert_true(failed.handed_off is None)
  assert_true(advance_close_managed_producer_bridge(failed, 1))
  assert_true(failed.rows.val is None)
  check_original()

  let shared = prepare(limits)
  let observations = Ref(0)
  assert_true(
    share_managed_producer_typed_rows(
      shared,
      () => {
        observations.val += 1
        true
      },
      paid,
    ).unwrap(),
  )
  assert_eq(observations.val, 2)
  assert_eq(shared.imported_rows, 2)
  assert_eq(managed_producer_bridge_import_usage(shared), Some(legacy_usage))
  assert_true(shared.admitted.buffer.rows.is_empty())
  let read = finish_managed_producer_bridge(shared, 1000, 10000).unwrap()
  let shared_rows = shared.rows.val.unwrap()
  assert_true(
    shared_rows.projection_measure
    is Some({ funding: ProjectionImported(bytes), .. }) &&
    bytes == backing_bytes,
  )
  assert_true(physical_equal(shared_rows.rows, backing))
  assert_true(physical_equal(shared_rows.owner, shared.admitted.owner))
  assert_true(physical_equal(shared_rows.schema, shared.admitted.buffer.schema))
  assert_eq(producer_read_row_count(read), producer_read_row_count(legacy_read))
  assert_true(producer_read_cell(read, 0, 0) is Some(Number(1.0)))
  assert_true(producer_read_cell(read, 1, 1) is Some(Number(1.0)))
  assert_true(advance_close_managed_producer_bridge(shared, 1))
  assert_false(producer_read_available(read))
  assert_true(admitted_output_cell(shared_rows, 1, 1) is Some(Number(1.0)))
  // Dropping the bridge slot does not clear the already sealed rows.
  shared.rows.val = None
  guard read.bound.output.table is Some(AdmittedTable(handed_off)) else {
    fail("expected the sealed admitted table")
  }
  assert_true(physical_equal(handed_off.rows, backing))
  assert_true(handed_off.rows[1][1] is @admitted.Number(1.0))
  assert_false(producer_read_available(read))
  assert_true(managed_completed_output_available(output))
  check_original()

  let source_first = prepare(limits)
  assert_true(
    share_managed_producer_typed_rows(source_first, () => true, paid).unwrap(),
  )
  let source_first_read = finish_managed_producer_bridge(
    source_first, 1000, 10000,
  ).unwrap()
  let source_first_rows = source_first.rows.val.unwrap()
  close_consumed_managed_output(output)
  assert_false(producer_read_available(source_first_read))
  assert_true(advance_close_managed_producer_bridge(source_first, 1))
  assert_true(
    admitted_output_cell(source_first_rows, 0, 0) is Some(Number(1.0)),
  )
  check_original()
}
