///|
fn snapshot_finish(
  preparation : CompletedRelationSnapshotPreparation,
  quantum : Int32,
) -> Result[(String, Array[String]), CompletedExportIssue] raise {
  for _ in 0..<10000 {
    match preparation.advance(quantum) {
      Err(issue) => return Err(issue)
      Ok((done, used)) => {
        assert_true(used >= 0 && used <= quantum)
        if done {
          return preparation.finish()
        }
        assert_true(used > 0)
      }
    }
  }
  abort("snapshot preparation did not terminate")
}

///|
test "snapshot original extent observes exact completed writer and refuses equal foreign receipt" {
  let source = export_fixture(capture_fixture())
  let (stream, receipt) = snapshot_export_fixture(source)
  let (other, equal) = snapshot_export_fixture(source)
  // Existing independent rows are37 UTF-8 bytes,7 value nodes,2 rows,depth2;
  // logical wrapper adds28 bytes,2 nodes and one container, not policy depth20.
  assert_eq(
    completed_relation_export_snapshot_extent(stream, receipt).unwrap(),
    (65, 9, 2, 3),
  )
  assert_eq(
    completed_relation_export_snapshot_extent(other, equal).unwrap(),
    (65, 9, 2, 3),
  )
  assert_true(
    completed_relation_export_snapshot_extent(stream, equal)
    is Err(ForeignMaterial),
  )
  assert_true(
    completed_relation_export_snapshot_extent(other, receipt)
    is Err(ForeignMaterial),
  )
  cancel_completed_relation_export_receipt(receipt)
  assert_true(
    completed_relation_export_snapshot_extent(stream, receipt)
    is Err(NotFinished),
  )
  cancel_completed_relation_export_receipt(equal)
}

///|
test "snapshot preparation preserves exact wire and fields across quanta" {
  let source = export_fixture(capture_fixture())
  let (stream, receipt) = snapshot_export_fixture(source)
  for (bytes, nodes, depth) in [(-1, 7, 2), (37, -1, 2), (37, 7, -1)] {
    assert_true(
      start_completed_relation_export_snapshot(
        stream, receipt, bytes, nodes, depth, 100,
      )
      is Err(Wire(InvalidLimits)),
    )
    assert_true(completed_relation_export_matches_output(receipt, source))
  }
  for quantum in [1, 7, 64] {
    let preparation = start_completed_relation_export_snapshot(
      stream, receipt, 37, 7, 2, 100,
    ).unwrap()
    assert_true(preparation.finish() is Err(NotFinished))
    assert_eq(
      snapshot_finish(preparation, quantum).unwrap(),
      ("[{\"n\":1,\"s\":\"é\"},{\"n\":2,\"s\":\"😀\"}]", ["s", "n"]),
    )
    assert_eq(preparation.workspace.live, 0)
    assert_true(preparation.finish() is Err(Closed))
    preparation.cancel()
    preparation.cancel()
    assert_true(completed_output_available(source))
  }
  // Independent payload cost: 37 UTF-8 bytes, seven nodes, two containers.
  for (bytes, nodes, depth) in [(36, 7, 2), (37, 6, 2), (37, 7, 1)] {
    let preparation = start_completed_relation_export_snapshot(
      stream, receipt, bytes, nodes, depth, 100,
    ).unwrap()
    assert_true(
      snapshot_finish(preparation, 1) is Err(Wire(Encoding(OutputLimit))),
    )
    assert_eq(preparation.workspace.live, 0)
    assert_true(preparation.rows is None && preparation.receipt is None)
  }
  assert_true(completed_relation_export_matches_output(receipt, source))
  cancel_completed_relation_export_receipt(receipt)
}

///|
test "snapshot preparation bounds its field inventory before append" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"n\":{\"type\":\"number\",\"nullable\":false},\"s\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[]},\"as\":\"v\"},{\"select\":[\"s\",\"n\"]}]",
  )
  let source = export_fixture(owner)
  let (stream, receipt) = snapshot_export_fixture(source)
  // Four fixed custody entries and two field-name references; no cell frames.
  let exact = start_completed_relation_export_snapshot(
    stream, receipt, 2, 1, 1, 6,
  ).unwrap()
  assert_eq(snapshot_finish(exact, 1).unwrap(), ("[]", ["s", "n"]))
  assert_eq(exact.workspace.peak, 6)
  assert_eq(exact.workspace.live, 0)
  let short = start_completed_relation_export_snapshot(
    stream, receipt, 2, 1, 1, 5,
  ).unwrap()
  assert_true(snapshot_finish(short, 1) is Err(Admission(CaptureLimit)))
  assert_eq(short.workspace.peak, 5)
  assert_eq(short.workspace.live, 0)
  assert_true(short.fields.is_empty())
  cancel_completed_relation_export_receipt(receipt)
}

///|
test "snapshot cancellation returns private custody without revoking its receipt" {
  let source = export_fixture(capture_fixture())
  let (stream, receipt) = snapshot_export_fixture(source)
  for stop in 0..<40 {
    let preparation = start_completed_relation_export_snapshot(
      stream, receipt, 1000, 100, 20, 100,
    ).unwrap()
    for _ in 0..<stop {
      if preparation.advance(1).unwrap().0 {
        break
      }
    }
    preparation.cancel()
    preparation.cancel()
    assert_true(preparation.advance(1) is Err(Closed))
    assert_true(preparation.finish() is Err(Closed))
    assert_true(preparation.rows is None && preparation.order is None)
    assert_true(preparation.receipt is None && preparation.wire is None)
    assert_eq(preparation.workspace.live, 0)
    assert_true(completed_relation_export_matches_output(receipt, source))
  }
  let revoked = start_completed_relation_export_snapshot(
    stream, receipt, 1000, 100, 20, 100,
  ).unwrap()
  assert_false(revoked.advance(1).unwrap().0)
  cancel_completed_relation_export_receipt(receipt)
  assert_true(revoked.advance(1) is Err(Closed))
  assert_eq(revoked.workspace.live, 0)
  assert_true(
    start_completed_relation_export_snapshot(
      stream, receipt, 1000, 100, 20, 100,
    )
    is Err(Closed),
  )
}

///|
test "snapshot yields inside a long Text cell and rejects a foreign receipt" {
  let text = String::make(129, 'é')
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"n\":{\"type\":\"number\",\"nullable\":false},\"s\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"n\":1,\"s\":\"" +
    text +
    "\"}]},\"as\":\"v\"},{\"select\":[\"s\",\"n\"]}]",
  )
  let source = export_fixture(owner)
  // The synchronous fixture export's batch must hold its complete Text cell;
  // the snapshot being tested still advances one bounded child step per poll.
  let (stream, receipt) = snapshot_export_fixture(source, max_batch_bytes=1024)
  let (_, foreign) = snapshot_export_fixture(source, max_batch_bytes=1024)
  assert_true(
    start_completed_relation_export_snapshot(
      stream, foreign, 1000, 100, 20, 100,
    )
    is Err(ForeignMaterial),
  )
  let preparation = start_completed_relation_export_snapshot(
    stream, receipt, 1000, 100, 20, 100,
  ).unwrap()
  let mut cells = 0
  for _ in 0..<1000 {
    let (done, used) = preparation.advance(1).unwrap()
    assert_true(used <= 1)
    if preparation.phase is Cell(_) {
      cells += 1
    }
    if done {
      break
    }
  }
  assert_true(cells >= 3)
  assert_eq(
    preparation.finish().unwrap(),
    ("[{\"n\":1,\"s\":\"" + text + "\"}]", ["s", "n"]),
  )
  cancel_completed_relation_export_receipt(receipt)
  cancel_completed_relation_export_receipt(foreign)
}

///|
test "canonical snapshot counts long and Unicode row keys from the original export" {
  let long = "k" + String::make(70, 'x')
  let names = ["a", "price", "名", long, "count", "flag", "value"]
  let schema = names
    .map(name => "\"" + name + "\":{\"type\":\"number\",\"nullable\":false}")
    .join(",")
  let row = names.map(name => "\"" + name + "\":1").join(",")
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{" +
    schema +
    "},\"rows\":[{" +
    row +
    "},{" +
    row +
    "}]},\"as\":\"v\"},{\"select\":[" +
    names.map(name => "\"" + name + "\"").join(",") +
    "]}]",
  )
  let (stream, receipt) = snapshot_export_fixture(
    export_fixture(owner),
    max_batch_bytes=1024,
  )
  // Independent UTF-8 oracle: 1+5+3+71+5+4+5 per row, plus the wrapper keys.
  assert_eq(
    completed_relation_export_snapshot_key_extent(stream, receipt).unwrap(),
    (197, 71),
  )
  let original = start_completed_relation_export_snapshot(
    stream,
    receipt,
    1000,
    100,
    20,
    100,
    logical_body=true,
  ).unwrap()
  let (wire, _) = snapshot_finish(original, 1).unwrap()
  assert_eq(
    @source.observe_json_wire_structure(@utf8.encode(wire), 20).key_bytes,
    197,
  )
  cancel_completed_relation_export_receipt(receipt)
  assert_true(
    completed_relation_export_snapshot_key_extent(stream, receipt)
    is Err(NotFinished),
  )
}

///|
test "snapshot key extent covers escaped nested keys without charging scalar text as keys" {
  let schema =
    #|{"n":{"type":"string","nullable":false},"payload":{"type":"object","nullable":false,"fields":{"名\"":{"type":"number","nullable":false}}}}
  let rows =
    #|[{"payload":{"名\"":7},"n":"a long string with an escaped \" and ordinary text"}]
  let (stream, receipt) = snapshot_export_fixture(
    save_identity_fixture(schema, rows),
    max_batch_bytes=1024,
  )
  let (wire_bytes, _, _, _) = completed_relation_export_snapshot_extent(
    stream, receipt,
  ).unwrap()
  let (keys, largest) = completed_relation_export_snapshot_key_extent(
    stream, receipt,
  ).unwrap()
  let snapshot = start_completed_relation_export_snapshot(
    stream,
    receipt,
    1000,
    100,
    20,
    100,
    logical_body=true,
  ).unwrap()
  let (wire, _) = snapshot_finish(snapshot, 1).unwrap()
  let actual = @source.observe_json_wire_structure(@utf8.encode(wire), 20)
  assert_true(actual.key_bytes <= keys && keys < wire_bytes)
  assert_true(actual.largest_key_bytes <= largest)
  cancel_completed_relation_export_receipt(receipt)
}
