///|
test "identity metadata is advanced before the shared row traversal" {
  let source = export_fixture(capture_fixture())
  let wire = { ..row_wire_limits(), max_nodes: 10, }
  let scan = start_completed_relation_identity_scan(
    source,
    2,
    stream_value_limits(),
    wire,
    wire,
    publication_schema_limits(),
    10000,
    47,
    incremental_metadata=true,
  ).unwrap()
  assert_true(scan.stream is None)
  let preparation = scan.preparation.unwrap()
  assert_true(preparation.schema_cursor is None)
  assert_eq(preparation.column, 0)
  assert_eq(preparation.names.length(), 0)
  let mut metadata_steps = 0
  while scan.preparation is Some(_) {
    assert_eq(
      advance_completed_relation_identity_scan(scan, 1).unwrap(),
      (false, 1),
    )
    metadata_steps += 1
  }
  assert_true(metadata_steps > 1)
  assert_true(preparation.closed)
  let mut row_steps = 0
  while true {
    let (done, used) = advance_completed_relation_identity_scan(scan, 1).unwrap()
    row_steps += used
    if done {
      break
    }
  }
  assert_eq(row_steps, 19)
  assert_eq(
    completed_relation_identity_scan_work(scan),
    (metadata_steps + row_steps).to_int64(),
  )
  let receipt = finish_completed_relation_identity_scan(scan).unwrap()
  assert_eq(
    logical_relation_cid(completed_relation_export_identity(receipt)),
    "sha256:5f089a447a51c56f479c2c6258d8c3b687ec1368bf8e0bc28eda2d53efa0e5b8",
  )
  assert_true(completed_relation_export_matches_output(receipt, source))
}

///|
test "identity metadata stop and work refusal retain original completed source" {
  for stop in [false, true] {
    let available = Ref(true)
    let original = export_fixture(capture_fixture())
    let source = restrict_completed_output(original, () => available.val)
    let wire = { ..row_wire_limits(), max_nodes: 10, }
    let scan = start_completed_relation_identity_scan(
      source,
      2,
      stream_value_limits(),
      wire,
      wire,
      publication_schema_limits(),
      1,
      47,
      incremental_metadata=true,
    ).unwrap()
    let preparation = scan.preparation.unwrap()
    assert_eq(
      advance_completed_relation_identity_scan(scan, 1).unwrap(),
      (false, 1),
    )
    if stop {
      available.val = false
    }
    if stop {
      assert_true(
        advance_completed_relation_identity_scan(scan, 1) is Err(Unavailable),
      )
    } else {
      assert_true(
        advance_completed_relation_identity_scan(scan, 1)
        is Err(Admission(CaptureLimit)),
      )
    }
    assert_true(preparation.closed)
    assert_true(scan.preparation is None)
    assert_true(scan.stream is None)
    assert_eq(scan.workspace.live, 0)
    assert_eq(completed_relation_identity_scan_work(scan), 1L)
    assert_true(completed_output_available(original))
    assert_true(finish_completed_relation_identity_scan(scan) is Err(Closed))
  }
}

///|
test "identity held-capacity yield samples Source once and fences reentry before construction" {
  let original = export_fixture(capture_fixture())
  let calls = Ref(0)
  let available = Ref(true)
  let entering = Ref(false)
  let selected : Ref[CompletedRelationIdentityScan?] = Ref(None)
  let source = restrict_completed_output(original, () => {
    calls.val += 1
    if !entering.val && selected.val is Some(scan) {
      entering.val = true
      if !(advance_completed_relation_identity_scan(scan, 1) is Err(Closed)) {
        abort("reentered identity scan")
      }
      entering.val = false
    }
    available.val
  })
  let wire = { ..row_wire_limits(), max_nodes: 10, }
  let scan = start_completed_relation_identity_scan(
    source,
    2,
    stream_value_limits(),
    wire,
    wire,
    publication_schema_limits(),
    10000,
    47,
    incremental_metadata=true,
  ).unwrap()
  selected.val = Some(scan)
  calls.val = 0
  let zero = execution_capacity(0L, 0L).unwrap()
  assert_eq(
    advance_completed_relation_identity_scan(
      scan,
      31,
      construction_capacity=Some(zero),
    ).unwrap(),
    (false, 0),
  )
  assert_eq(calls.val, 1)
  assert_eq(scan.work, 0)
  let quote = completed_relation_identity_scan_next_construction_capacity(scan).unwrap()
  let (_, used) = advance_completed_relation_identity_scan(
    scan,
    31,
    construction_capacity=Some(quote),
  ).unwrap()
  assert_true(used > 0 && used <= 31)
  assert_eq(calls.val, 2)
  let spent = scan.work
  available.val = false
  assert_true(
    advance_completed_relation_identity_scan(
      scan,
      31,
      construction_capacity=Some(quote),
    )
    is Err(Unavailable),
  )
  assert_eq(calls.val, 3)
  assert_eq(scan.work, spent)
  assert_true(scan.closed)
  assert_true(completed_output_available(original))
}

///|
test "funded schema slices cover every independent single-step inventory" {
  let wire = { ..row_wire_limits(), max_nodes: 10, }
  let start = () => {
    start_completed_relation_identity_scan(
      export_fixture(capture_fixture()),
      2,
      stream_value_limits(),
      wire,
      wire,
      publication_schema_limits(),
      10000,
      47,
      incremental_metadata=true,
    ).unwrap()
  }
  let fast = start()
  let single = start()
  let mut enlarged = false
  while fast.preparation is Some(_) {
    let (held, budget) = completed_relation_identity_scan_slice_capacity(fast).unwrap()
    let (_, used) = advance_completed_relation_identity_scan_funded_slice(
      fast, budget,
    ).unwrap()
    assert_true(used > 0 && used <= budget)
    for i in 0..<used {
      let needed = completed_relation_identity_scan_next_construction_capacity(
        single,
      ).unwrap()
      let r = execution_capacity_retained_bytes(needed)
      let e = execution_capacity_execution_bytes(needed)
      assert_true(r <= execution_capacity_retained_bytes(held))
      assert_true(e <= execution_capacity_execution_bytes(held))
      if i == 0 && r < execution_capacity_retained_bytes(held) {
        enlarged = true
        assert_true(
          single.preparation.unwrap().schema_cursor.unwrap().pass == 1,
        )
      }
      assert_eq(
        advance_completed_relation_identity_scan(
          single,
          1,
          construction_capacity=Some(held),
        ).unwrap(),
        (false, 1),
      )
    }
    assert_eq(single.work, fast.work)
  }
  assert_true(enlarged)
  assert_true(single.preparation is None)
  assert_true(cancel_completed_relation_identity_scan(single))
  assert_true(cancel_completed_relation_identity_scan(fast))
}
