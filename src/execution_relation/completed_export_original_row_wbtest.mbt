///|
fn original_export_row_owner() -> @lower.BoundPrepared {
  bound_pipeline(
    (
      #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"day":{"type":"date","nullable":false},"plain":{"type":"string","nullable":false},"whole":{"type":"int64","nullable":false},"amount":{"type":"decimal","precision":20,"scale":2,"nullable":false}},"rows":[{"id":1,"day":"2026-10-20","plain":"2026-10-20","whole":"9223372036854775807","amount":"9007199254740993.01"},{"id":2,"day":"2026-10-21","plain":"2026-10-21","whole":"-9223372036854775808","amount":"-9007199254740993.01"}]},"as":"v"},{"select":["plain","day","whole","amount","id"],"as":"selected"}]
    ),
  )
}

///|
fn original_export_row_preparation(
  source : CompletedOutput,
  occurrence : ManagedResultOccurrence,
) -> (CompletedResultRelationExportPreparation, CompletedOutputExport) {
  let preparation = start_completed_result_relation_export(
    source,
    occurrence,
    result_view_limits(),
    2,
    stream_value_limits(),
    row_wire_limits(),
    row_wire_limits(),
    publication_schema_limits(),
    4096,
  ).unwrap()
  while !advance_completed_result_relation_export(preparation, 100).unwrap().0 {
    ()
  }
  (
    preparation,
    finish_completed_result_relation_export_preparation(preparation).unwrap(),
  )
}

///|
fn original_export_row_field(
  row : CompletedOutputExportOriginalRow,
  name : String,
) -> @admitted.CheckedValue {
  completed_output_export_original_row_checked_field(row, name, 10, 1000, {
    max_nodes: 100,
    max_depth: 10,
    max_text_bytes: 100,
  }).unwrap()
}

///|
test "two receiving ports use the exact retained orders of same-schema Results" {
  let owner = result_export_owner()
  let source = export_fixture(owner)
  let ascending = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["s","n"],"order_by":[{"n":"asc"}]}}
    ),
  )
  let descending = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["s","n"],"order_by":[{"n":"desc"}]}}
    ),
  )
  let finish = (occurrence : ManagedResultOccurrence) => {
    let (preparation, stream) = original_export_row_preparation(
      source, occurrence,
    )
    while next_completed_output_export(stream).unwrap() is Some(_) {
      ()
    }
    (preparation, stream, finish_completed_relation_export(stream).unwrap().0)
  }
  let (asc, asc_stream, asc_receipt) = finish(ascending)
  let (desc, desc_stream, desc_receipt) = finish(descending)
  let live = Ref(true)
  let retained = () => live.val
  assert_true(
    borrow_completed_result_export_input(asc, desc_receipt, source, retained)
    is None,
  )
  let first = borrow_completed_result_export_input(
    asc, asc_receipt, source, retained,
  ).unwrap()
  let second = borrow_completed_result_export_input(
    desc, desc_receipt, source, retained,
  ).unwrap()
  let bind = (view : CompletedOutput) => {
    let receiver = typed_receiver(owner, "[{\"select\":[\"n\"]}]")
    let binding = bind_completed_input(receiver, 0, owner, view).unwrap()
    (receiver, prepare_producer_read(receiver, binding, 1000, 1000).unwrap())
  }
  let (first_owner, first_read) = bind(first)
  let (second_owner, second_read) = bind(second)
  let (_, sibling) = bind(second)
  let original = completed_output_original_occurrence(source)
  let foreign = completed_output_original_occurrence(export_fixture(owner))
  assert_false(producer_read_matches_lent_output(first_read, second, original))
  assert_false(producer_read_matches_lent_output(second_read, first, original))
  assert_false(producer_read_matches_lent_output(first_read, source, original))
  assert_false(producer_read_matches_lent_output(first_read, first, foreign))
  let first_view = completed_output_original_occurrence(first)
  assert_true(completed_output_matches_lent_result(first, first_view, original))
  assert_false(
    completed_output_matches_lent_result(second, first_view, original),
  )
  assert_false(completed_output_matches_lent_result(first, first_view, foreign))
  assert_false(completed_output_occurrence_matches_original(original, first))
  for
    (view, stream, receiver, read, ids) in [
      (first, asc_stream, first_owner, first_read, [1.0, 2.0]),
      (second, desc_stream, second_owner, second_read, [2.0, 1.0]),
    ] {
    guard view.table is Some(ResultOrderTable(_, order, _)) &&
      stream.rows.rows is Some(original_order) else {
      fail("receiver did not borrow the original order index")
    }
    assert_true(physical_equal(order, original_order))
    assert_true(producer_read_matches_lent_output(read, view, original))
    let completed = execute_fixed_producer_input(
      compute_test_sequence(receiver),
      read,
      compute_test_limits(),
    ).unwrap()
    let output = completed_output(completed, Step(0)).unwrap()
    for row, expected in ids {
      assert_true(
        completed_cell(output, row, 0) is Some(Number(actual)) &&
        actual == expected,
      )
    }
  }
  assert_true(
    rebind_producer_representation(second_read, first)
    is Err(ForeignRepresentation),
  )
  assert_true(
    rebind_producer_representation(second_read, source)
    is Err(ForeignRepresentation),
  )
  assert_true(producer_read_available(sibling))
  cancel_completed_relation_export_receipt(desc_receipt)
  assert_false(producer_read_available(second_read))
  assert_false(producer_read_available(sibling))
  assert_true(producer_read_available(first_read))
  live.val = false
  assert_false(producer_read_available(first_read))
  assert_true(completed_output_available(source))
}

///|
test "Result export funds metadata before creation and preserves the captured row" {
  let owner = original_export_row_owner()
  let source = export_fixture(owner)
  let occurrence = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["plain","day","whole","amount"],"order_by":[{"id":"desc"}]}}
    ),
  )
  for accept in [false, true] {
    let preparation = start_completed_result_relation_export(
      source,
      occurrence,
      result_view_limits(),
      2,
      stream_value_limits(),
      row_wire_limits(),
      row_wire_limits(),
      publication_schema_limits(),
      4096,
    ).unwrap()
    let mut visits = 0
    let mut saw_schema = false
    let mut saw_stream_start = false
    let mut valid_quote = true
    let fund = fn(capacity) {
      let size = execution_capacity_execution_bytes(capacity)
      visits += 1
      if visits == 1 {
        valid_quote = preparation.metadata is None && preparation.stream is None
        // Initial 55H/108R/155W plus three slots for each co-held name.
        let expected = 2984L +
          24L * preparation.rows.names.capacity().to_int64()
        valid_quote = valid_quote && size == expected
        return size <= expected - (if accept { 0L } else { 1L })
      }
      let metadata = preparation.metadata.unwrap()
      if metadata.phase == 3 {
        saw_schema = true
      }
      if metadata.phase == 4 {
        saw_stream_start = true
        valid_quote = valid_quote && metadata.stream is None
      }
      valid_quote = valid_quote && size > 0L
      true
    }
    let finished = while true {
      match
        advance_completed_result_relation_export(
          preparation,
          31,
          before_metadata=Some(fund),
        ) {
        Ok((false, _)) => continue
        value => break value
      }
    } nobreak {
      Err(Closed)
    }
    assert_true(valid_quote)
    if accept {
      assert_true(finished is Ok((true, _)) && saw_schema && saw_stream_start)
      let stream = finish_completed_result_relation_export_preparation(
        preparation,
      ).unwrap()
      let (_, row) = next_completed_output_export_original_row(
          stream, 100, 10, 4096,
        )
        .unwrap()
        .unwrap()
      assert_true(
        completed_result_export_preparation_matches_original_row(
          preparation, row,
        ),
      )
      assert_true(
        original_export_row_field(row, "whole").value
        is @admitted.Signed64(-9223372036854775808L),
      )
      retire_completed_output_export_original_row(row)
      cancel_completed_output_export(stream)
    } else {
      assert_true(
        finished is Err(Admission(CaptureLimit)) && preparation.closed,
      )
      assert_eq(visits, 1)
      assert_true(preparation.metadata is None && preparation.stream is None)
    }
    assert_true(completed_output_available(source))
  }
}

///|
test "Result export metadata cancellation cannot publish an open stream" {
  let owner = original_export_row_owner()
  let source = export_fixture(owner)
  let occurrence = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["day","whole"]}}
    ),
  )
  let preparation = start_completed_result_relation_export(
    source,
    occurrence,
    result_view_limits(),
    2,
    stream_value_limits(),
    row_wire_limits(),
    row_wire_limits(),
    publication_schema_limits(),
    4096,
  ).unwrap()
  let mut cancelled = false
  let mut reentry_refused = true
  let mut schema_was_owned = false
  let fund = fn(_) {
    reentry_refused = reentry_refused &&
      advance_completed_result_relation_export(preparation, 1) is Err(Closed)
    if preparation.metadata is Some(metadata) && metadata.phase == 3 {
      schema_was_owned = metadata.schema_cursor is Some(_)
      cancelled = cancel_completed_result_relation_export(preparation)
    }
    true
  }
  let finished = while true {
    match
      advance_completed_result_relation_export(
        preparation,
        31,
        before_metadata=Some(fund),
      ) {
      Ok((false, _)) => continue
      value => break value
    }
  } nobreak {
    Ok((false, 0))
  }
  assert_true(finished is Err(Closed) && reentry_refused && schema_was_owned)
  assert_true(cancelled && preparation.closed && preparation.stream is None)
  assert_true(
    finish_completed_result_relation_export_preparation(preparation)
    is Err(Closed),
  )
  assert_true(completed_output_available(source))
}

///|
fn prepared_export_keys_extent(stream : CompletedOutputExport) -> Int64 {
  // The prepared key array adds one reference to the stream. A key slot
  // covers its array reference, Option, key record and escaped fragment.
  let owner = 56L + 8L
  let slot = 8L + 3L * 16L + 3L * 8L + 68L * 2L
  owner + slot * stream.ascii_keys.capacity().to_int64()
}

///|
test "Result export retains the original receipt and closed stream metadata once" {
  let owner = original_export_row_owner()
  let source = export_fixture(owner)
  let occurrence = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["plain","day","whole","amount"],"order_by":[{"id":"desc"}]}}
    ),
  )
  let finish = fn(stream : CompletedOutputExport) {
    while next_completed_output_export_canonical_row(stream, 100, 10, 4096).unwrap()
          is Some(_) {
      ()
    }
    finish_completed_relation_export(stream).unwrap().0
  }
  let (original, stream) = original_export_row_preparation(source, occurrence)
  let (_, other_stream) = original_export_row_preparation(source, occurrence)
  let receipt = finish(stream)
  let other = finish(other_stream)
  assert_eq(receipt.rows.content.cid, other.rows.content.cid)
  assert_true(receipt.rows.references is None)
  assert_true(
    completed_result_export_retained_metadata_capacity(original, other) is None,
  )
  let retained = completed_result_export_retained_metadata_capacity(
    original, receipt,
  ).unwrap()
  let receipt_only = completed_relation_export_retained_capacity(receipt).unwrap()
  // The closed stream retains the spare_row reference slot with no cursor.
  assert_true(stream.spare_row is None)
  // The fixed controls contain 24 headers, 74 references, and 80 scalar words.
  // Include 15 array wrappers and four order tuples. The receipt already
  // counts both shared name arrays.
  let fixed = 24L * 16L + (74L + 80L) * 8L + 15L * 56L + 4L * 32L
  let extra = fixed +
    8L *
    (
      stream.order.columns.capacity().to_int64() +
      stream.rows.columns.unwrap().capacity().to_int64()
    )
  let bytes = execution_capacity_retained_bytes(receipt_only) +
    extra +
    prepared_export_keys_extent(stream)
  assert_eq(execution_capacity_retained_bytes(retained), bytes)
  assert_eq(execution_capacity_execution_bytes(retained), bytes)
  cancel_completed_relation_export_receipt(receipt)
  assert_true(
    completed_result_export_retained_metadata_capacity(original, receipt)
    is None,
  )
  cancel_completed_relation_export_receipt(other)
  assert_true(completed_output_available(source))
}

///|
test "original export row keeps typed cells and exact selected projection order" {
  let owner = original_export_row_owner()
  let source = export_fixture(owner)
  let occurrence = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["plain","day","whole","amount"],"order_by":[{"id":"desc"}]}}
    ),
  )
  let (preparation, stream) = original_export_row_preparation(
    source, occurrence,
  )
  let (_, foreign_stream) = original_export_row_preparation(source, occurrence)
  let (_, row) = next_completed_output_export_original_row(
      stream, 100, 10, 4096,
    )
    .unwrap()
    .unwrap()
  assert_eq(completed_output_export_original_row_index(row), 0)
  assert_true(
    completed_result_export_preparation_matches_original_row(preparation, row),
  )
  let (_, foreign) = next_completed_output_export_original_row(
      foreign_stream, 100, 10, 4096,
    )
    .unwrap()
    .unwrap()
  assert_false(
    completed_result_export_preparation_matches_original_row(
      preparation, foreign,
    ),
  )
  let day = original_export_row_field(row, "day")
  let plain = original_export_row_field(row, "plain")
  assert_true(day.value is @admitted.Date("2026-10-21"))
  assert_true(plain.value is @admitted.Text("2026-10-21"))
  assert_true(
    original_export_row_field(row, "whole").value
    is @admitted.Signed64(-9223372036854775808L),
  )
  assert_eq(
    @admitted.canonical_scalar_text(
      original_export_row_field(row, "amount"),
      1000,
    ),
    Some("-9007199254740993.01"),
  )
  assert_true(
    physical_equal(
      day.contract,
      @schema.lookup_reference(stream.rows.schema, "day").unwrap().contract,
    ),
  )
  let canonical = completed_output_export_original_row_canonical(row).unwrap()
  assert_eq(
    @identity.stringify_value(
      @identity.object_field(canonical, "day").unwrap(),
      100,
      10,
      3,
    ),
    @identity.stringify_value(
      @identity.object_field(canonical, "plain").unwrap(),
      100,
      10,
      3,
    ),
  )
  // Equal JSON strings never replace the two distinct checked domains.
  cancel_completed_output_export(stream)
  cancel_completed_output_export(foreign_stream)
  retire_completed_output_export_original_row(row)
  retire_completed_output_export_original_row(foreign)
}

///|
test "original export row refuses a progressed closed or explicitly retired traversal" {
  let source = export_fixture(result_export_owner())
  let stream = prepare_completed_output_export(
    source,
    2,
    stream_value_limits(),
    row_wire_limits(),
    4096,
  ).unwrap()
  let (_, row) = next_completed_output_export_original_row(
      stream, 100, 10, 4096,
    )
    .unwrap()
    .unwrap()
  assert_true(completed_output_export_original_row_available(row))
  let slots = completed_output_export_workspace_slots(
    stream_value_limits(),
    row_wire_limits(),
  ).unwrap()
  advance_completed_output_export(stream, 1, slots).unwrap() |> ignore
  assert_false(completed_output_export_original_row_available(row))
  assert_true(
    completed_output_export_original_row_checked_field(row, "s", 10, 1000, {
      max_nodes: 10,
      max_depth: 10,
      max_text_bytes: 100,
    })
    is Err(Unavailable),
  )
  cancel_completed_output_export(stream)
  retire_completed_output_export_original_row(row)
  assert_true(row.stream is None)
  assert_true(row.canonical is None)
}

///|
test "original export row preserves missing field and independent limits without NULL fallback" {
  let stream = prepare_completed_output_export(
    export_fixture(result_export_owner()),
    2,
    stream_value_limits(),
    row_wire_limits(),
    4096,
  ).unwrap()
  let (_, row) = next_completed_output_export_original_row(
      stream, 100, 10, 4096,
    )
    .unwrap()
    .unwrap()
  let limits : @admitted.Limits = {
    max_nodes: 10,
    max_depth: 10,
    max_text_bytes: 100,
  }
  assert_true(
    completed_output_export_original_row_checked_field(
      row, "absent", 10, 1000, limits,
    )
    is Err(MissingField),
  )
  assert_true(
    completed_output_export_original_row_checked_field(
      row, "s", 0, 1000, limits,
    )
    is Err(FieldLimit),
  )
  assert_true(
    completed_output_export_original_row_checked_field(row, "s", 10, 0, limits)
    is Err(WorkLimit),
  )
  assert_true(
    completed_output_export_original_row_checked_field(row, "s", 10, 1000, {
      ..limits,
      max_text_bytes: 0,
    })
    is Err(InvalidValue),
  )
  assert_true(
    completed_output_export_original_row_checked_field(row, "s", 10, 1000, {
      ..limits,
      max_nodes: 0,
    })
    is Err(InvalidLimits),
  )
  cancel_completed_output_export(stream)
  retire_completed_output_export_original_row(row)
}

///|
test "original export row fences cancellation performed by physical availability" {
  let armed = Ref(false)
  let stream_ref : Ref[CompletedOutputExport?] = Ref(None)
  let source = restrict_completed_output(
    export_fixture(result_export_owner()),
    fn() {
      if armed.val && stream_ref.val is Some(stream) {
        cancel_completed_output_export(stream)
      }
      true
    },
  )
  let stream = prepare_completed_output_export(
    source,
    2,
    stream_value_limits(),
    row_wire_limits(),
    4096,
  ).unwrap()
  stream_ref.val = Some(stream)
  let (_, row) = next_completed_output_export_original_row(
      stream, 100, 10, 4096,
    )
    .unwrap()
    .unwrap()
  armed.val = true
  assert_true(
    completed_output_export_original_row_checked_field(row, "s", 10, 1000, {
      max_nodes: 10,
      max_depth: 10,
      max_text_bytes: 100,
    })
    is Err(Unavailable),
  )
  assert_false(completed_output_export_original_row_available(row))
  retire_completed_output_export_original_row(row)
}

///|
test "Result export admits the original row measurement before allocating its cursor" {
  let owner = original_export_row_owner()
  let source = export_fixture(owner)
  let occurrence = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["plain","day","whole","amount"],"order_by":[{"id":"desc"}]}}
    ),
  )
  let (first_preparation, first) = original_export_row_preparation(
    source, occurrence,
  )
  let (other_preparation, other) = original_export_row_preparation(
    source, occurrence,
  )
  assert_true(
    completed_result_export_open_metadata_capacity(first_preparation, other)
    is None,
  )
  let live_bytes = execution_capacity_execution_bytes(
    completed_result_export_open_metadata_capacity(first_preparation, first).unwrap(),
  )
  let schema = first.schema.unwrap()
  // The unread stream also carries an empty spare_row slot.
  assert_true(first.spare_row is None)
  // The fixed controls contain 26 headers, 76 references, and 85 scalar words.
  // Include 15 array wrappers and four order tuples.
  let fixed = 26L * 16L + (76L + 85L) * 8L + 15L * 56L + 4L * 32L
  let scalar_slots = first.column_rows.capacity() +
    first.column_bytes.capacity() +
    first.column_nodes.capacity() +
    first.column_max_value_bytes.capacity() +
    first.column_null_rows.capacity() +
    first.column_admitted_depths.capacity() +
    first.rows.columns.unwrap().capacity()
  let reference_slots = first.order.columns.capacity() +
    first.rows.names.capacity() +
    schema.field_names.capacity()
  assert_eq(
    live_bytes,
    fixed +
    prepared_export_keys_extent(first) +
    8L * (scalar_slots + reference_slots).to_int64() +
    2L * (schema.cid.length() + schema.wire.length()).to_int64(),
  )
  let exact = Ref(0L)
  for
    (accept, preparation, stream) in [
      (true, first_preparation, first),
      (false, other_preparation, other),
    ] {
    assert_eq(
      execution_capacity_execution_bytes(
        completed_result_export_open_metadata_capacity(preparation, stream).unwrap(),
      ),
      live_bytes,
    )
    let mut starts = 0
    let mut emits = 0
    let mut before_cursor = false
    let mut reentry_closed = false
    let fund = fn(capacity) {
      starts += 1
      before_cursor = stream.pending_row is None &&
        stream.row == 0 &&
        completed_output_export_poll_steps(stream) == 0
      reentry_closed = next_completed_output_export_canonical_row(
          stream, 100, 10, 4096,
        )
        is Err(Closed)
      let quote = execution_capacity_execution_bytes(capacity) + live_bytes
      if accept {
        exact.val = quote
      }
      quote <= exact.val - (if accept { 0L } else { 1L })
    }
    let result = next_completed_output_export_canonical_row(
      stream,
      100,
      10,
      4096,
      before_measure=Some(fund),
      before_emit=Some(_ => {
        emits += 1
        true
      }),
    )
    assert_eq(starts, 1)
    assert_true(before_cursor && reentry_closed)
    if accept {
      assert_true(result is Ok(Some((0, _, _))))
      assert_eq(emits, 1)
      cancel_completed_output_export(stream)
    } else {
      assert_true(result is Err(Admission(CaptureLimit)))
      assert_eq(emits, 0)
      assert_eq(completed_output_export_poll_steps(stream), 0)
      assert_true(stream.pending_row is None && stream.row == 0)
    }
    assert_true(
      completed_result_export_open_metadata_capacity(preparation, stream)
      is None,
    )
    assert_true(completed_output_available(source))
  }
}

///|
test "Result export funds the original final receipt beside both open writers" {
  let owner = original_export_row_owner()
  let source = export_fixture(owner)
  let occurrence = result_export_occurrence(
    owner,
    "answer",
    (
      #|{"answer":{"from":"selected","fields":["day","whole"]}}
    ),
  )
  let exact = Ref(0L)
  for accept in [true, false] {
    let (_, stream) = original_export_row_preparation(source, occurrence)
    let mut visits = 0
    let mut reentry_closed = false
    let reserve = fn(capacity) {
      visits += 1
      // Receipt cannot start on a reentrant request or after the wrong row.
      reentry_closed = finish_completed_relation_export(stream) is Err(Closed)
      let quote = execution_capacity_execution_bytes(capacity)
      if accept {
        exact.val = quote
      }
      quote <= exact.val - (if accept { 0L } else { 1L })
    }
    assert_true(
      finish_completed_relation_export(stream, before_finish=Some(reserve))
      is Err(NotFinished),
    )
    assert_eq(visits, 0)
    while next_completed_output_export(stream).unwrap() is Some(_) {
      ()
    }
    let result = finish_completed_relation_export(
      stream,
      before_finish=Some(reserve),
    )
    assert_eq(visits, 1)
    assert_true(reentry_closed && exact.val > 0L)
    if accept {
      let (receipt, tail) = result.unwrap()
      assert_eq(tail, "]")
      assert_eq(receipt.measurement.row_count, 2)
      assert_true(stream.source is None)
      cancel_completed_relation_export_receipt(receipt)
    } else {
      assert_true(result is Err(Admission(CaptureLimit)))
      assert_true(stream.source is Some(_))
      assert_eq(stream.column_rows, [2, 2])
      assert_eq(stream.row, 2)
      cancel_completed_output_export(stream)
    }
    assert_true(completed_output_available(source))
  }
}
