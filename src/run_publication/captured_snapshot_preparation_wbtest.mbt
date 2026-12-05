///|
fn snapshot_contract(
  name : String,
  identity : String,
  wire : String,
) -> PublicationContract {
  {
    name,
    identity,
    identity_field: "fixture_identity",
    wire_usage: None,
    wire,
    value: parse_contract_wire(wire, 10000, 1000, 16).unwrap(),
  }
}

///|
fn snapshot_admission_fixture(
  wire : String,
  fields : Array[String],
  count : Int32,
  workspace~ : Int32 = 100,
) -> CapturedResultSnapshotPreparation {
  let definition = snapshot_contract(
    "result_definition", "definition", "{\"result_name\":\"answer\"}",
  )
  // Independent logical preimage; no product snapshot or writer supplies it.
  let digest = @sha.text_hex("{\"sort\":\"relation\",\"value\":" + wire + "}").unwrap()
  let artifact = snapshot_contract(
    "result_artifact",
    "artifact",
    "{\"actual_row_count\":" +
    count.to_string() +
    ",\"logical_result_cid\":\"sha256:" +
    digest +
    "\",\"result_definition_cid\":\"definition\"}",
  )
  start_captured_result_snapshot(
    definition, artifact, wire, fields, 10000, 1000, 16, workspace,
  ).unwrap()
}

///|
fn snapshot_admission_finish(
  preparation : CapturedResultSnapshotPreparation,
  quantum : Int32,
) -> Result[CapturedResultSnapshot, CapturedRunIssuanceIssue] raise {
  for _ in 0..<10000 {
    match preparation.advance(quantum) {
      Err(issue) => return Err(issue)
      Ok((done, work)) => {
        assert_true(work <= quantum)
        if done {
          return preparation.finish()
        }
        assert_true(work > 0)
      }
    }
  }
  fail("snapshot admission did not terminate")
}

///|
test "snapshot admission preserves canonical Text and exact authored field order" {
  let text = String::make(129, 'é') + "e\u0301\r\n😀"
  let wire = "[{\"n\":7,\"s\":\"" +
    String::make(129, 'é') +
    "e\u0301\\r\\n😀\"}]"
  for quantum in [1, 7, 64] {
    let preparation = snapshot_admission_fixture(wire, ["s", "n"], 1)
    assert_true(preparation.finish() is Err(CaptureIssuanceEncoding))
    let snapshot = snapshot_admission_finish(preparation, quantum).unwrap()
    assert_eq(snapshot.fields, ["s", "n"])
    assert_eq(@json.stringify_value(snapshot.rows, 10000, 1000, 16), wire)
    guard snapshot.rows is @json.Array(rows) else { fail("rows") }
    guard @json.object_field(@json.array_at(rows, 0).unwrap(), "s")
      is Some(@json.String(actual)) else {
      fail("text")
    }
    assert_eq(actual, text)
    assert_eq(preparation.live, 0)
    preparation.cancel()
    assert_eq(snapshot.fields, ["s", "n"])
    assert_true(preparation.finish() is Err(CaptureIssuanceEncoding))
  }
}

///|
test "snapshot admission rejects row, field, canonical and identity substitutions" {
  for
    (wire, fields, count, expected) in [
      ("[{\"n\":7}]", ["n", "n"], 1, CaptureIssuanceInvalidFields("answer")),
      ("[{\"n\":7}]", ["s"], 1, CaptureIssuanceInvalidFields("answer")),
      (
        "[{\"n\":7}]",
        ["n"],
        2,
        CaptureIssuanceReferenceMismatch("actual_row_count"),
      ),
      ("[ {\"n\":7}]", ["n"], 1, CaptureIssuanceInvalidRows("answer")),
      ("[7]", [], 1, CaptureIssuanceInvalidFields("answer")),
    ] {
    let preparation = snapshot_admission_fixture(wire, fields, count)
    assert_true(
      snapshot_admission_finish(preparation, 1) is Err(issue) &&
      issue == expected,
    )
    assert_eq(preparation.live, 0)
    assert_true(preparation.rows is None && preparation.wire is None)
    assert_true(preparation.fields.is_empty() && preparation.keys.is_empty())
  }
}

///|
test "snapshot admission reserves empty-row field inventory and cancels every phase" {
  // Eight owner slots, two fields with three references each, four sort slots.
  let exact = snapshot_admission_fixture("[]", ["s", "n"], 0, workspace=18)
  assert_eq(snapshot_admission_finish(exact, 1).unwrap().fields, ["s", "n"])
  assert_eq(exact.peak, 18)
  let short = snapshot_admission_fixture("[]", ["s", "n"], 0, workspace=17)
  assert_true(
    snapshot_admission_finish(short, 1) is Err(CaptureIssuanceEncoding),
  )
  assert_eq(short.peak, 14)
  assert_eq(short.live, 0)
  for cut in 0..<100 {
    let preparation = snapshot_admission_fixture("[{\"n\":7}]", ["n"], 1)
    for _ in 0..<cut {
      let (done, _) = preparation.advance(1).unwrap()
      if done {
        break
      }
    }
    preparation.cancel()
    preparation.cancel()
    assert_eq(preparation.live, 0)
    assert_true(preparation.rows is None && preparation.wire is None)
    assert_true(preparation.fields.is_empty() && preparation.keys.is_empty())
    assert_true(preparation.advance(1) is Err(CaptureIssuanceEncoding))
  }
}

///|
test "stored captured rows match the original canonical relation across windows" {
  let text = "[{\"label\":\"届いた\",\"n\":1},{\"label\":\"é\",\"n\":2}]"
  let fields = ["n", "label"]
  let (expected, _) = inspect_canonical_result_rows(text, fields, 1024, 256, 8).unwrap()
  fn inspect(
    text : String,
    size : Int32,
    count : Int64,
  ) -> Result[String, StoredPublicationReadIssue[Unit]] {
    let body = @utf8.encode(text)
    let mut offset = 0
    inspect_stored_captured_rows(
      fields,
      body.length().to_int64(),
      count,
      256,
      size,
      8,
      () => {
        if offset == body.length() {
          return Ok(None)
        }
        let end = Int32::min(body.length(), offset + size)
        let part = body[offset:end].to_owned()
        offset = end
        Ok(Some(part))
      },
      _ => (),
    )
  }
  for size in [1, 3, 11, 256] {
    assert_eq(inspect(text, size, 2L).unwrap(), expected)
    assert_eq(
      inspect(
        "[ {\"n\":1,\"label\":\"届いた\"}, {\"n\":2,\"label\":\"é\"} ]", size,
        2L,
      ).unwrap(),
      expected,
    )
    assert_true(inspect(text, size, 3L) is Err(References))
    assert_true(inspect("[{\"n\":1}]", size, 1L) is Err(References))
    assert_eq(
      inspect("[{\"n\":1,\"label\":\"a\"}]", size, 1L).unwrap(),
      inspect("[{\"label\":\"a\",\"n\":1}]", size, 1L).unwrap(),
    )
  }
}

///|
test "capture ranges identify the original envelopes and rows in one forward read" {
  let values = "[{\"label\":\"届いた [,] \\\"結果\\\"\",\"n\":1},{\"label\":\"é\",\"n\":2}]"
  let text = "\uFEFF {\"captured_run_cid\":\"original\",\"effect_context\":{\"effects\":{\"result_values\":\"lookalike\"},\"result_values\":{\"結果\":" +
    values +
    "},\"result_fields\":{\"結果\":[\"n\",\"label\"]}},\"receipt\":{}} "
  let body = @utf8.encode(text)
  let size = body.length().to_int64()
  for window in [1, 17, 128] {
    let requests = Ref(0L)
    let ranges : Result[StoredCaptureRanges, StoredPublicationReadIssue[Unit]] = observe_stored_capture_ranges(
      size,
      window,
      8,
      2,
      256,
      (offset, count) => {
        guard offset == requests.val && count <= window else { return Err(()) }
        requests.val += count.to_int64()
        Ok(
          body[offset.to_int():(offset + count.to_int64()).to_int()].to_owned(),
        )
      },
    )
    let ranges = ranges.unwrap()
    assert_eq(requests.val, size)
    assert_eq(ranges.envelope.map(item => item.0), [
      "captured_run_cid", "receipt",
    ])
    assert_eq(ranges.context.unwrap().map(item => item.0), [
      "effects", "result_fields",
    ])
    assert_eq(ranges.results.unwrap().length(), 1)
    let (name, range) = ranges.results.unwrap()[0]
    assert_eq(name, "結果")
    assert_eq(
      @utf8.decode(body[range.start.to_int():range.end.to_int()].to_owned()),
      values,
    )
  }
}
