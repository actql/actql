///|
test "scalar name capacity charges UTF8 names per admitted row at exact and one-short boundaries" {
  for width in [1, 2, 4] {
    let fields = []
    for index in 0..<width {
      fields.push(
        (
          @schema.Unqualified("列" + index.to_string()),
          @contract.primitive(NumberType, nullable=true),
        ),
      )
    }
    let schema = @schema.from_fields(
      fields,
      max_fields=100,
      max_name_bytes=1000,
    ).unwrap()
    let names = @schema.field_reference_name_bytes(schema)
    assert_eq(names, 4 * width)
    for rows in [0, 1, 25, 26, 49, 50, 51, 99, 100] {
      let exact = names * rows
      for ceiling in [exact, if exact == 0 { 0 } else { exact - 1 }] {
        let budget = value_budget({
          max_nodes: (width + 1) * rows,
          max_text_bytes: ceiling,
          max_depth: 10,
          max_work: 100000,
        }).unwrap()
        let input : AdmittedRowBuffer = {
          schema,
          max_rows: rows,
          budget,
          rows: [],
          presence_rows: [],
          open: true,
          reading: false,
          reclaiming: false,
          columns: Some(prepare_admitted_columns(schema)),
          deferred_reclamation: false,
        }
        let mut accepted = true
        for _ in 0..<rows {
          if append_admitted_buffer_values(
              input,
              schema,
              Array::make(width, @admitted.null_value()),
            )
            is Err(_) {
            accepted = false
            break
          }
        }
        assert_eq(accepted, ceiling == exact)
        if accepted {
          assert_eq(budget.text, exact)
        }
        cancel_admitted_buffer(input) |> ignore
        assert_true(input.rows.is_empty())
      }
    }
  }
}

///|
test "cached column debit matches accounted text at work and text boundaries" {
  for work in [3, 4, 5] {
    for text in [3, 4, 5] {
      let limits = {
        max_nodes: 8,
        max_text_bytes: text,
        max_depth: 4,
        max_work: work,
      }
      let before = value_budget(limits).unwrap()
      let after = value_budget(limits).unwrap()
      assert_eq(
        charge_text(before, "列0", accounted=true),
        charge_admitted_name(after, 4),
      )
      assert_eq(before.text, after.text)
      assert_eq(before.storage_text, after.storage_text)
      assert_eq(before.storage_bytes, after.storage_bytes)
      assert_eq(before.work, after.work)
    }
  }
}

///|
test "funded layout matches exact schema contracts at installed and declaration widths" {
  for width in [100, 1024] {
    let fields = Array::makei(width, i => {
      (
        @schema.Unqualified("列" + i.to_string()),
        @contract.primitive(NumberType, nullable=true),
      )
    })
    let schema = @schema.from_fields(
      fields,
      max_fields=width,
      max_name_bytes=10000,
    ).unwrap()
    let columns = prepare_admitted_columns(schema)
    assert_eq(columns.length(), width)
    let mut bytes = 0
    for i in 0..<width {
      let field = @schema.field_at(schema, i).unwrap()
      assert_true(physical_equal(columns[i].0, field.contract))
      bytes += columns[i].1
    }
    assert_eq(bytes, @schema.field_reference_name_bytes(schema))
  }
}

///|
test "column layout is explicit and detached at cancellation, seal and sliced completion" {
  let owner = input_owner()
  let plain = prepare_admitted_input(owner, 0, 3, stream_value_limits()).unwrap()
  assert_true(plain.buffer.columns is None)
  for mode in 0..<3 {
    let input = prepare_admitted_input(
      owner,
      0,
      3,
      stream_value_limits(),
      funded_columns=true,
    ).unwrap()
    let buffer = input.buffer
    let layout = buffer.columns.unwrap()
    let row = Array::makei(layout.length(), i => {
      let field = @schema.field_at(buffer.schema, i).unwrap()
      let wire = if @schema.reference_name(field.name) == "n" {
        "1"
      } else {
        "\"é\""
      }
      @admitted.admit(field.contract, input_cursor(wire), {
        max_nodes: 10,
        max_text_bytes: 100,
        max_depth: 2,
      }).unwrap()
    })
    append_admitted_input(input, row).unwrap()
    append_admitted_input(input, row).unwrap()
    assert_true(physical_equal(layout, buffer.columns.unwrap()))
    if mode == 0 {
      assert_true(cancel_admitted_buffer(buffer))
    } else if mode == 1 {
      finish_admitted_input(input).unwrap() |> ignore
    } else {
      buffer.deferred_reclamation = true
      revoke_admitted_buffer(buffer)
      assert_eq(
        advance_admitted_buffer_reclamation_counted(buffer, 0),
        (false, 0),
      )
      assert_eq(
        advance_admitted_buffer_reclamation_counted(buffer, 1),
        (false, 1),
      )
      assert_true(buffer.columns is Some(_))
      assert_eq(
        advance_admitted_buffer_reclamation_counted(buffer, 64),
        (true, 2 * (layout.length() + 1) - 1),
      )
      assert_eq(
        advance_admitted_buffer_reclamation_counted(buffer, 1),
        (true, 0),
      )
    }
    assert_true(buffer.columns is None)
  }
}
