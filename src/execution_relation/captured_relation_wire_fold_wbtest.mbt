///|
test "capture fold measures physical wire and logical identity from the original rows" {
  let admitted = capture_values(capture_fixture(), 0, max_rows=2, {
    max_nodes: 6,
    max_text_bytes: 10,
    max_depth: 2,
    max_work: 16,
  }).unwrap()
  let limits = row_wire_limits()
  let bare = identify_captured_rows(admitted, limits).unwrap()
  let logical = identify_captured_relation(admitted, limits).unwrap()
  for allowance in [logical.bytes, logical.bytes - 1] {
    let fold = start_captured_relation_wire_fold(
      ["n", "s"],
      { ..limits, max_bytes: allowance, },
      key_workspace=0L,
    ).unwrap()
    for row in admitted.rows {
      if !append_captured_relation_wire_fold(fold, row[:]) {
        break
      }
    }
    if allowance == logical.bytes {
      let facts = finish_captured_relation_wire_fold(fold).unwrap()
      assert_eq(facts.logical.cid, logical.cid)
      assert_eq(facts.logical.bytes, logical.bytes)
      assert_eq(facts.logical.nodes, logical.nodes)
      assert_eq(facts.logical.rows, logical.rows)
      assert_eq(facts.physical_bytes, bare.bytes)
      assert_eq(facts.physical_nodes, bare.nodes)
      assert_eq(facts.physical_depth, 2)
    } else {
      assert_true(finish_captured_relation_wire_fold(fold) is Err(_))
    }
  }
}

///|
test "capture fold discards partial identity when a row cannot share its encoding" {
  let fold = start_captured_relation_wire_fold(
    ["v"],
    row_wire_limits(),
    key_workspace=0L,
  ).unwrap()
  assert_true(
    append_captured_relation_wire_fold(fold, [@admitted.signed64_value(3L)][:]),
  )
  let value = @admitted.array_value([@admitted.null_value()])
  assert_false(append_captured_relation_wire_fold(fold, [value][:]))
  assert_true(finish_captured_relation_wire_fold(fold) is Err(_))
}

///|
test "folded Source keeps the original input identity work and refusal" {
  let base = ordered_input_fixture(false)
  let limits = row_wire_limits()
  let schema = base.buffer.schema
  let input = prepare_admitted_input(base.owner, 0, 3, stream_value_limits()).unwrap()
  start_admitted_input_wire_fold(input, limits, key_workspace=0L)
  let long = String::make(63, 'a') +
    "😀é" +
    String::make(1, '"') +
    String::make(65, 'b')
  for index, row in base.buffer.rows {
    let checked = Array::makei(row.length(), column => {
      let field = @schema.field_at(schema, column).unwrap()
      let value = if index == 2 && @schema.field_reference_name(field) == "s" {
        @admitted.text_value(long, 200).unwrap()
      } else {
        row[column]
      }
      @admitted.recheck_runtime_value(value, field.contract, {
        max_nodes: 3,
        max_text_bytes: 200,
        max_depth: 3,
      }).unwrap()
    })
    append_admitted_input(input, checked).unwrap()
  }
  seal_admitted_input_wire_fold(input)
  let captured = finish_admitted_input(input).unwrap()
  assert_true(captured.wire_facts is Some(_))
  let live = Ref(true)
  let read = prepare_supplied_relation_read(input.owner, 0, captured, () => {
    live.val
  }).unwrap()
  let output = capture_supplied_source_input(
    registered_relation_contracts(),
    prepared_sequence(input.owner),
    read,
    100,
    1000,
  ).unwrap()
  let prepare = (maximum_work : Int32) => {
    let scan = start_completed_relation_identity_scan(
      output,
      3,
      stream_value_limits(),
      limits,
      limits,
      publication_schema_limits(),
      maximum_work,
      100000,
      incremental_metadata=true,
      source_input=Some(read),
    ).unwrap()
    let mut saw_growth = false
    while scan.preparation is Some(_) {
      let (held, budget) = completed_relation_identity_scan_slice_capacity(scan).unwrap()
      let (_, used) = advance_completed_relation_identity_scan_funded_slice(
        scan, budget,
      ).unwrap()
      assert_true(used > 0 && used <= budget)
      if scan.preparation is Some(_) && used < budget {
        let next = completed_relation_identity_scan_next_construction_capacity(
          scan,
        ).unwrap()
        assert_true(
          execution_capacity_retained_bytes(next) >
          execution_capacity_retained_bytes(held) ||
          execution_capacity_execution_bytes(next) >
          execution_capacity_execution_bytes(held),
        )
        saw_growth = true
      }
    }
    assert_true(saw_growth)
    assert_true(scan.phase is BeginRow)
    scan
  }
  let scan = prepare(100000)
  let foreign = prepare_supplied_relation_read(input.owner, 0, captured, () => {
    true
  }).unwrap()
  assert_true(
    completed_relation_identity_from_capture_fold(scan, foreign, limits, limits)
    is None,
  )
  let (logical, schema_id, work) = completed_relation_identity_from_capture_fold(
    scan, read, limits, limits,
  ).unwrap()
  let metadata_work = scan.work.to_int64()
  assert_true(
    completed_relation_identity_from_capture_fold(
      scan,
      read,
      { ..limits, max_bytes: 1, },
      limits,
    )
    is None,
  )
  live.val = false
  assert_true(
    completed_relation_identity_from_capture_fold(scan, read, limits, limits)
    is None,
  )
  live.val = true
  while !advance_completed_relation_identity_scan_funded_slice(scan, 16).unwrap().0 {
    ()
  }
  let receipt = finish_completed_relation_identity_scan(scan).unwrap()
  assert_eq(
    logical_relation_cid(logical),
    logical_relation_cid(receipt.logical),
  )
  assert_eq(relation_schema_cid(schema_id), relation_schema_cid(receipt.schema))
  assert_eq(metadata_work + work, scan.work.to_int64())
  let boundary = (metadata_work + work).to_int()
  let exact = prepare(boundary)
  assert_true(
    completed_relation_identity_from_capture_fold(exact, read, limits, limits)
    is Some(_),
  )
  let short = prepare(boundary - 1)
  assert_true(
    completed_relation_identity_from_capture_fold(short, read, limits, limits)
    is None,
  )
  assert_true(
    advance_completed_relation_identity_scan_funded_slice(short, boundary)
    is Err(Admission(CaptureLimit)),
  )
  assert_eq(
    supplied_relation_read_rows_bytes(read, limits).unwrap(),
    receipt.rows.content.bytes,
  )
}

///|
test "a long wire value cannot complete after the admitted input is retired" {
  let owner = input_owner()
  let limits = {
    ..stream_value_limits(),
    max_text_bytes: 400000,
    max_work: 800000,
  }
  for reenter in [false, true] {
    let input = prepare_admitted_input(owner, 0, 1, limits).unwrap()
    start_admitted_input_wire_fold(
      input,
      { ..row_wire_limits(), max_bytes: 400000, },
      key_workspace=0L,
    )
    let rows = Array::makei(@schema.field_count(input.buffer.schema), column => {
      let field = @schema.field_at(input.buffer.schema, column).unwrap()
      let value = if @schema.field_reference_name(field) == "s" {
        @admitted.text_value(String::make(160000, 'a'), 400000).unwrap()
      } else {
        @admitted.number_value(42.0).unwrap()
      }
      @admitted.recheck_runtime_value(value, field.contract, {
        max_nodes: 10,
        max_text_bytes: 400000,
        max_depth: 2,
      }).unwrap()
    })
    let observations = Ref(0)
    assert_true(
      append_admitted_input(
        input,
        rows,
        wire_current=Some(() => {
          observations.val += 1
          if reenter {
            cancel_admitted_input(input) |> ignore
            true
          } else {
            false
          }
        }),
      )
      is Err(ClosedCapture),
    )
    assert_eq(observations.val, 1)
    assert_true(input.wire_fold is None)
    assert_true(finish_admitted_input(input) is Err(ClosedCapture))
  }
}

///|
test "prepared source keys stay within the spare workspace and preserve mixed spellings" {
  let names = ["z", "b", "a\\c", "文字", "a\"d"]
  let cost = fold_key_workspace(names.length()).unwrap()
  let limits = row_wire_limits()
  let cells = Array::make(names.length(), @admitted.signed64_value(3L))
  let original = start_captured_relation_wire_fold(
    names,
    limits,
    key_workspace=cost - 1L,
  ).unwrap()
  let prepared = start_captured_relation_wire_fold(
    names,
    limits,
    key_workspace=cost,
  ).unwrap()
  assert_true(original.keys is None)
  assert_true(
    prepared.keys is Some(keys) && keys.filter(k => k is Some(_)).length() == 2,
  )
  for _ in 0..<3 {
    assert_true(append_captured_relation_wire_fold(original, cells[:]))
    assert_true(append_captured_relation_wire_fold(prepared, cells[:]))
  }
  let one = finish_captured_relation_wire_fold(original).unwrap()
  let two = finish_captured_relation_wire_fold(prepared).unwrap()
  assert_eq(one.logical.cid, two.logical.cid)
  assert_eq(one.physical_bytes, two.physical_bytes)
  assert_eq(one.steps, two.steps)
  for n in [one.logical.bytes, one.logical.bytes - 1] {
    let trial = start_captured_relation_wire_fold(
      names,
      { ..limits, max_bytes: n, },
      key_workspace=cost,
    ).unwrap()
    for _ in 0..<3 {
      if !append_captured_relation_wire_fold(trial, cells[:]) {
        break
      }
    }
    assert_eq(
      finish_captured_relation_wire_fold(trial) is Ok(_),
      n == one.logical.bytes,
    )
  }
}
