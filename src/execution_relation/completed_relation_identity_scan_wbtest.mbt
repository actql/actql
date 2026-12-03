///|
fn identity_scan_fixture(
  source : CompletedOutput,
  work~ : Int32 = 29,
  workspace~ : Int32 = 47,
) -> CompletedRelationIdentityScan {
  // Two columns reserve 16 metadata slots and three ten-node writers.
  // The remaining slot holds one scalar/name measurement frame.
  let wire = { ..row_wire_limits(), max_nodes: 10, }
  start_completed_relation_identity_scan(
    source,
    2,
    stream_value_limits(),
    wire,
    wire,
    publication_schema_limits(),
    work,
    workspace,
  ).unwrap()
}

///|
test "identity workspace quote shares writer metadata and traversal without observing current" {
  let source = export_fixture(capture_fixture())
  let calls = Ref(0)
  let guarded = restrict_completed_output(source, () => {
    calls.val += 1
    false
  })
  let wire = { ..row_wire_limits(), max_nodes: 10, max_depth: 10, }
  // Three ten-node writers, two actual columns' eight entries each, and
  // the existing two-frames-per-level traversal envelope plus eight controls.
  assert_eq(
    completed_relation_identity_scan_workspace_slots(
      guarded,
      stream_value_limits(),
      wire,
      wire,
    ),
    Some(74),
  )
  assert_eq(
    completed_relation_identity_scan_workspace_slots(
      guarded,
      stream_value_limits(),
      wire,
      { ..wire, max_depth: 12, },
    ),
    Some(78),
  )
  assert_eq(calls.val, 0)
  assert_true(
    start_completed_relation_identity_scan(
      guarded,
      2,
      stream_value_limits(),
      wire,
      wire,
      publication_schema_limits(),
      1000,
      74,
    )
    is Err(Unavailable),
  )
  assert_true(calls.val > 0)
}

///|
test "identity workspace quote refuses fixed and composed overflow without saturation" {
  let source = export_fixture(capture_fixture())
  for nodes in [715827882, 715827870] {
    let wire = { ..row_wire_limits(), max_nodes: nodes, max_depth: 10, }
    assert_true(
      completed_relation_identity_scan_workspace_slots(
        source,
        stream_value_limits(),
        wire,
        wire,
      )
      is None,
    )
  }
  assert_true(
    completed_relation_identity_scan_workspace_slots(
      source,
      { ..stream_value_limits(), max_depth: -1, },
      row_wire_limits(),
      row_wire_limits(),
    )
    is None,
  )
}

///|
test "incremental completed identity preserves the canonical receipt and exact limits" {
  let source = export_fixture(capture_fixture())
  let (reference, _) = export_relation_all(source)
  let scan = identity_scan_fixture(source)
  let mut done = false
  for _ in 0..<29 {
    let (finished, consumed) = advance_completed_relation_identity_scan(scan, 1).unwrap()
    assert_eq(consumed, 1)
    done = finished
  }
  assert_true(done)
  assert_eq(scan.work, 29)
  assert_eq(scan.workspace.peak, 47)
  let receipt = finish_completed_relation_identity_scan(scan).unwrap()
  assert_eq(scan.workspace.live, 0)
  assert_true(completed_relation_export_matches_output(receipt, source))
  assert_eq(
    output_stream_identity(completed_relation_export_content(receipt)).0,
    "sha256:1f3a78f3ede9a4385bbcbf098a3f0fdb9b16dc3e0e8d78f05255682d9c25f3e0",
  )
  assert_eq(
    logical_relation_cid(completed_relation_export_identity(receipt)),
    "sha256:5f089a447a51c56f479c2c6258d8c3b687ec1368bf8e0bc28eda2d53efa0e5b8",
  )
  let actual = completed_relation_export_measurement(receipt)
  let previous = completed_relation_export_measurement(reference)
  assert_eq(actual.row_count, previous.row_count)
  assert_eq(actual.admission_nodes, previous.admission_nodes)
  assert_eq(actual.admission_text_bytes, previous.admission_text_bytes)
  assert_eq(actual.admission_work, previous.admission_work)
  assert_eq(actual.column_rows, previous.column_rows)
  assert_eq(actual.column_bytes, previous.column_bytes)
  assert_eq(actual.column_nodes, previous.column_nodes)
  assert_eq(actual.column_max_value_bytes, previous.column_max_value_bytes)
  assert_eq(actual.column_null_rows, previous.column_null_rows)
  assert_eq(actual.column_admitted_depths, previous.column_admitted_depths)
  for (work, workspace) in [(28, 47), (29, 46)] {
    let scan = identity_scan_fixture(source, work~, workspace~)
    let mut rejected = false
    for _ in 0..<29 {
      match advance_completed_relation_identity_scan(scan, 1) {
        Err(Admission(CaptureLimit)) => {
          rejected = true
          break
        }
        Ok((_, _)) => ()
        _ => abort("unexpected identity failure")
      }
    }
    assert_true(rejected)
    assert_true(finish_completed_relation_identity_scan(scan) is Err(Closed))
    assert_eq(scan.workspace.live, 0)
    assert_true(completed_output_available(source))
  }
}

///|
test "identity scan cancellation releases nested traversal without revoking its input" {
  let items = Array::make(500, "0").join(",")
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"payload\":{\"type\":\"array\",\"nullable\":false," +
    "\"items\":{\"type\":\"number\",\"nullable\":false}}},\"rows\":[{\"payload\":[" +
    items +
    "]}]},\"as\":\"v\"},{\"select\":[\"payload\"],\"as\":\"selected\"}]",
  )
  let source = export_fixture(owner)
  let scan = start_completed_relation_identity_scan(
    source,
    1,
    stream_value_limits(),
    row_wire_limits(),
    row_wire_limits(),
    publication_schema_limits(),
    10000,
    100000,
  ).unwrap()
  for _ in 0..<100 {
    assert_eq(
      advance_completed_relation_identity_scan(scan, 1).unwrap(),
      (false, 1),
    )
  }
  assert_true(scan.phase is MeasureCell(_))
  assert_true(cancel_completed_relation_identity_scan(scan))
  assert_true(!cancel_completed_relation_identity_scan(scan))
  assert_eq(scan.workspace.live, 0)
  assert_true(completed_output_available(source))
  assert_true(advance_completed_relation_identity_scan(scan, 1) is Err(Closed))
  assert_true(finish_completed_relation_identity_scan(scan) is Err(Closed))
}

///|
test "completed identity yields inside both long column key streams" {
  let name = String::make(256, 'k')
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"" +
    name +
    "\":{\"type\":\"number\",\"nullable\":true}},\"rows\":[{\"" +
    name +
    "\":null}]},\"as\":\"v\"},{\"select\":[\"" +
    name +
    "\"],\"as\":\"selected\"}]",
  )
  let source = export_fixture(owner)
  // Three ten-node writer envelopes and one eight-slot column summary,
  // plus one measurement/key cursor. Four name chunks and six chunks per
  // wire key add to eight other transitions: 24 total advances.
  for
    (work, workspace, accepted) in [
      (24, 39, true),
      (23, 39, false),
      (24, 38, false),
    ] {
    let scan = identity_scan_fixture(source, work~, workspace~)
    let mut done = false
    let mut failed = false
    let mut payload_keys = 0
    let mut logical_keys = 0
    for _ in 0..<24 {
      let before = @encode.writer_progress(scan.stream.unwrap().writer).0
      match advance_completed_relation_identity_scan(scan, 1) {
        Ok((finished, consumed)) => {
          assert_eq(consumed, 1)
          assert_true(
            @encode.writer_progress(scan.stream.unwrap().writer).0 - before <=
            68,
          )
          if scan.phase is EmitPayloadKey(_) {
            payload_keys += 1
          }
          if scan.phase is EmitLogicalKey(_) {
            logical_keys += 1
          }
          done = finished
          if done {
            break
          }
        }
        Err(Admission(CaptureLimit)) => {
          failed = true
          break
        }
        _ => abort("unexpected long-key identity failure")
      }
    }
    assert_eq(done, accepted)
    assert_eq(failed, !accepted)
    if accepted {
      assert_eq(scan.work, 24)
      assert_eq(scan.workspace.peak, 39)
      assert_eq(payload_keys, 6)
      assert_eq(logical_keys, 6)
      let receipt = finish_completed_relation_identity_scan(scan).unwrap()
      // Independent SHA-256 of [{"<256 k units>":null}] and the registered
      // {"sort":"relation","value":...} envelope, not execution output.
      assert_eq(
        output_stream_identity(completed_relation_export_content(receipt)).0,
        "sha256:d864ef15f2f6d814b1936a58cf852d84d66f6e3d70d14a1590dc5c26ccd8ea38",
      )
      assert_eq(
        logical_relation_cid(completed_relation_export_identity(receipt)),
        "sha256:62c52a4acd02f75317090121a9ff0dc7e2eeb11ac1176ef1e5e805bbb686476e",
      )
      assert_eq(completed_relation_export_measurement(receipt).column_bytes, [4])
    } else {
      assert_true(finish_completed_relation_identity_scan(scan) is Err(Closed))
    }
    assert_eq(scan.workspace.live, 0)
    assert_true(completed_output_available(source))
  }
  for logical in [false, true] {
    let scan = identity_scan_fixture(source, work=24, workspace=39)
    let mut reached = false
    for _ in 0..<24 {
      assert_false(advance_completed_relation_identity_scan(scan, 1).unwrap().0)
      if (logical && scan.phase is EmitLogicalKey(_)) ||
        (!logical && scan.phase is EmitPayloadKey(_)) {
        reached = true
        break
      }
    }
    assert_true(reached)
    let work = scan.work
    assert_true(cancel_completed_relation_identity_scan(scan))
    assert_eq(scan.work, work)
    assert_eq(scan.workspace.live, 0)
    assert_true(completed_output_available(source))
    assert_true(
      advance_completed_relation_identity_scan(scan, 1) is Err(Closed),
    )
    assert_true(finish_completed_relation_identity_scan(scan) is Err(Closed))
  }
}

///|
fn retained_identity_body_fixture(
  source : CompletedOutput,
  retained~ : Bool = true,
) -> CompletedRelationIdentityScan {
  start_completed_relation_identity_scan(
    source,
    2,
    stream_value_limits(),
    row_wire_limits(),
    row_wire_limits(),
    publication_schema_limits(),
    10000,
    100000,
    incremental_metadata=true,
    retain_body=retained,
  ).unwrap()
}

///|
test "retained identity body keeps exact emitted Unicode relation and its original receipt" {
  let source = export_fixture(result_export_owner())
  let (foreign, _) = export_relation_all(source)
  let scan = retained_identity_body_fixture(source)
  assert_true(completed_relation_identity_scan_body(scan, foreign) is None)
  let before = scan.work
  assert_eq(
    advance_completed_relation_identity_scan(
      scan,
      31,
      construction_capacity=Some(execution_capacity(0L, 0L).unwrap()),
    ).unwrap(),
    (false, 0),
  )
  assert_eq(scan.work, before)
  let mut done = false
  for _ in 0..<10000 {
    let next = completed_relation_identity_scan_next_construction_capacity(scan).unwrap()
    done = advance_completed_relation_identity_scan(
        scan,
        31,
        construction_capacity=Some(next),
      ).unwrap().0
    if done {
      break
    }
  }
  assert_true(done)
  let receipt = finish_completed_relation_identity_scan(scan).unwrap()
  let work = scan.work
  // Independently authored canonical logical Relation, not an expected value
  // copied from product emission. References remain ordinary typed cells.
  let expected = "{\"sort\":\"relation\",\"value\":[{\"n\":1,\"s\":\"é\"},{\"n\":2,\"s\":\"😀\"}]}"
  assert_eq(
    completed_relation_identity_scan_body(scan, receipt),
    Some(expected),
  )
  assert_true(completed_relation_identity_scan_body(scan, foreign) is None)
  assert_eq(scan.work, work)
  assert_true(completed_relation_export_matches_output(receipt, source))
  assert_true(scan.retained_body is None)
  // Existing non-retaining use still emits the same identity and stores no
  // body; it does not silently inherit the optional Native retention purpose.
  let plain = retained_identity_body_fixture(source, retained=false)
  while !advance_completed_relation_identity_scan(plain, 31).unwrap().0 {
    ()
  }
  let plain_receipt = finish_completed_relation_identity_scan(plain).unwrap()
  assert_eq(
    logical_relation_cid(completed_relation_export_identity(receipt)),
    logical_relation_cid(completed_relation_export_identity(plain_receipt)),
  )
  assert_true(
    completed_relation_identity_scan_body(plain, plain_receipt) is None,
  )
  assert_false(cancel_completed_relation_identity_scan(scan))
  assert_true(completed_relation_identity_scan_body(scan, receipt) is None)
  assert_true(completed_output_available(source))
}

///|
test "retained identity body cancellation cuts unfinished chunks without retiring the original input" {
  let source = export_fixture(result_export_owner())
  let scan = retained_identity_body_fixture(source)
  for _ in 0..<10 {
    let next = completed_relation_identity_scan_next_construction_capacity(scan).unwrap()
    assert_false(
      advance_completed_relation_identity_scan(
        scan,
        1,
        construction_capacity=Some(next),
      ).unwrap().0,
    )
  }
  assert_true(scan.retained_body is Some(_))
  assert_true(cancel_completed_relation_identity_scan(scan))
  assert_true(scan.retained_body is None)
  assert_true(scan.completed_body is None && scan.body_receipt is None)
  assert_eq(scan.retained_body_units, 0L)
  assert_true(finish_completed_relation_identity_scan(scan) is Err(Closed))
  assert_true(completed_output_available(source))
}

///|
test "completed export retained extent measures original receipt arrays without current or writer scratch" {
  let calls = Ref(0)
  let source = restrict_completed_output(
    export_fixture(result_export_owner()),
    () => {
      calls.val += 1
      true
    },
  )
  let scan = retained_identity_body_fixture(source)
  let mut done = false
  for _ in 0..<10000 {
    let next = completed_relation_identity_scan_next_construction_capacity(scan).unwrap()
    done = advance_completed_relation_identity_scan(
        scan,
        31,
        construction_capacity=Some(next),
      ).unwrap().0
    if done {
      break
    }
  }
  assert_true(done)
  let receipt = finish_completed_relation_identity_scan(scan).unwrap()
  cancel_completed_relation_identity_scan(scan) |> ignore
  let before = calls.val
  let quoted = completed_relation_export_retained_capacity(receipt).unwrap()
  assert_eq(calls.val, before)
  assert_eq(
    execution_capacity_retained_bytes(quoted),
    execution_capacity_execution_bytes(quoted),
  )
  // Independent final representation: 8 receipt/identity/summary records,
  // one original-source Some and four owned Texts; two name and six scalar
  // arrays retain wrapper/current backing only, with their actual capacities.
  let scalar_slots = receipt.measurement.column_rows.capacity().to_int64() +
    receipt.measurement.column_bytes.capacity().to_int64() +
    receipt.measurement.column_nodes.capacity().to_int64() +
    receipt.measurement.column_max_value_bytes.capacity().to_int64() +
    receipt.measurement.column_null_rows.capacity().to_int64() +
    receipt.measurement.column_admitted_depths.capacity().to_int64()
  let names = receipt.fields.capacity().to_int64() +
    receipt.schema.field_names.capacity().to_int64()
  let text = receipt.rows.content.cid.length().to_int64() +
    receipt.logical.cid.length().to_int64() +
    receipt.schema.cid.length().to_int64() +
    receipt.schema.wire.length().to_int64()
  assert_true(receipt.rows.references is None)
  let expected = (13L + 16L) * 16L +
    (28L + 8L + names) * 8L +
    (20L + 16L + scalar_slots) * 8L +
    text * 2L
  assert_eq(execution_capacity_retained_bytes(quoted), expected)
  cancel_completed_relation_export_receipt(receipt)
  assert_true(completed_relation_export_retained_capacity(receipt) is None)
  assert_eq(calls.val, before)
}
