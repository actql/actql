///|
fn physical_batch_fixture(cap : Int32) -> CompletedOutputExport raise {
  prepare_completed_output_export(
    export_fixture(capture_fixture()),
    2,
    { ..stream_value_limits(), max_work: 16, },
    row_wire_limits(),
    cap,
  ).unwrap()
}

///|
test "physical export batches retain exact wire digest work and bounded backing across quanta" {
  for quantum in [1, 7, 64] {
    let stream = physical_batch_fixture(128)
    let text = StringBuilder()
    let mut batches = 0
    let mut work = 0
    let mut complete = false
    for _ in 0..<100 {
      let next = advance_completed_output_export(stream, quantum, 3, batch=true).unwrap()
      work += next.steps
      assert_eq(completed_output_export_poll_steps(stream), next.steps)
      assert_true(next.steps <= quantum)
      let held = @encode.observed_writer_usage(stream.writer).0 -
        stream.drained_bytes
      assert_true(held >= 0 && held <= 128)
      if next.batch is Some(part) {
        assert_true(@utf8.encode(part).length() <= 128)
        text.write_string(part)
        batches += 1
      }
      if next.complete {
        complete = true
        break
      }
    }
    assert_true(complete)
    assert_eq((batches, work), (1, 32))
    assert_eq(
      (stream.budget.nodes, stream.budget.text, stream.budget.work),
      (6, 10, 16),
    )
    let (receipt, tail) = finish_completed_output_export(stream).unwrap()
    assert_eq(tail, "]")
    text.write_string(tail)
    assert_eq(
      text.to_string(),
      "[{\"n\":1,\"s\":\"é\"},{\"n\":2,\"s\":\"😀\"}]",
    )
    assert_eq(
      receipt.content.cid,
      "sha256:1f3a78f3ede9a4385bbcbf098a3f0fdb9b16dc3e0e8d78f05255682d9c25f3e0",
    )
    cancel_completed_export_receipt(receipt)
  }
}

///|
test "conservative physical row bound only drains earlier and preserves exact Unicode row limits" {
  for cap in [20, 32] {
    let stream = physical_batch_fixture(cap)
    let parts : Array[String] = []
    while next_completed_output_export(stream, batch=true).unwrap()
          is Some(part) {
      assert_true(@utf8.encode(part).length() <= cap)
      parts.push(part)
    }
    assert_eq(parts, ["[{\"n\":1,\"s\":\"é\"}", ",{\"n\":2,\"s\":\"😀\"}"])
    let (receipt, tail) = finish_completed_output_export(stream).unwrap()
    assert_eq(tail, "]")
    assert_eq(
      receipt.content.cid,
      "sha256:1f3a78f3ede9a4385bbcbf098a3f0fdb9b16dc3e0e8d78f05255682d9c25f3e0",
    )
    cancel_completed_export_receipt(receipt)
  }
  let whole_row = physical_batch_fixture(16)
  assert_true(
    next_completed_output_export(whole_row)
    is Err(Wire(Encoding(@encode.OutputLimit))),
  )
  assert_true(whole_row.source is None && whole_row.pending_row is None)
  assert_true(finish_completed_output_export(whole_row) is Err(Closed))
  // Physical batch mode bounds fragments, not the size of a logical row.
  // The ordinary complete-row entrance above retains its original refusal.
  let fragments = physical_batch_fixture(16)
  let text = StringBuilder()
  while next_completed_output_export(fragments, batch=true).unwrap()
        is Some(part) {
    assert_true(!part.is_empty() && @utf8.encode(part).length() <= 16)
    text.write_string(part)
  }
  let (receipt, tail) = finish_completed_output_export(fragments).unwrap()
  text.write_string(tail)
  assert_eq(
    text.to_string(),
    "[{\"n\":1,\"s\":\"é\"},{\"n\":2,\"s\":\"😀\"}]",
  )
  assert_eq(
    receipt.content.cid,
    "sha256:1f3a78f3ede9a4385bbcbf098a3f0fdb9b16dc3e0e8d78f05255682d9c25f3e0",
  )
  cancel_completed_export_receipt(receipt)
}

///|
test "physical export conservative key bound preserves escaped Unicode rows that actually fit" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"é\\\"\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"é\\\"\":\"\\n\"},{\"é\\\"\":\"\\\\\\\"\"}]},\"as\":\"v\"},{\"select\":[\"é\\\"\"]}]",
  )
  for batched in [false, true] {
    let stream = prepare_completed_output_export(
      export_fixture(owner),
      2,
      stream_value_limits(),
      row_wire_limits(),
      20,
    ).unwrap()
    let text = StringBuilder()
    while next_completed_output_export(stream, batch=batched).unwrap()
          is Some(part) {
      assert_true(@utf8.encode(part).length() <= 20)
      text.write_string(part)
    }
    let (receipt, tail) = finish_completed_output_export(stream).unwrap()
    text.write_string(tail)
    assert_eq(
      text.to_string(),
      "[{\"é\\\"\":\"\\n\"},{\"é\\\"\":\"\\\\\\\"\"}]",
    )
    cancel_completed_export_receipt(receipt)
  }
}

///|
test "physical export cannot switch the existing canonical row reader mode" {
  let row = physical_batch_fixture(128)
  let first = next_completed_output_export_canonical_row(row, 100, 10, 100)
    .unwrap()
    .unwrap()
  assert_eq(first.0, 0)
  assert_eq(first.1, "[{\"n\":1,\"s\":\"é\"}")
  assert_true(next_completed_output_export(row, batch=true) is Err(Closed))
  let batched = physical_batch_fixture(128)
  advance_completed_output_export(batched, 1, 3, batch=true).unwrap() |> ignore
  assert_true(
    next_completed_output_export_canonical_row(batched, 100, 10, 100)
    is Err(Closed),
  )
}

///|
test "physical export keeps row availability before the next row inside one batch" {
  let source = export_fixture(capture_fixture())
  let original : Ref[CompletedOutputExport?] = Ref(None)
  let restricted = restrict_completed_output(source, fn() {
    original.val.map(stream => stream.row == 0).unwrap_or(true)
  })
  let stream = prepare_completed_output_export(
    restricted,
    2,
    stream_value_limits(),
    row_wire_limits(),
    128,
  ).unwrap()
  original.val = Some(stream)
  assert_true(
    advance_completed_output_export(stream, 64, 3, batch=true)
    is Err(Unavailable),
  )
  assert_true(stream.source is None && stream.pending_row is None)
  assert_true(completed_output_available(source))
}

///|
test "physical export preserves workspace work failure and cancellation without finalization" {
  for (work, slots) in [(15, 3), (16, 2)] {
    let source = export_fixture(capture_fixture())
    let stream = prepare_completed_output_export(
      source,
      2,
      { ..stream_value_limits(), max_work: work, },
      row_wire_limits(),
      128,
    ).unwrap()
    let mut failed = false
    for _ in 0..<100 {
      match advance_completed_output_export(stream, 7, slots, batch=true) {
        Err(Admission(CaptureLimit)) => {
          failed = true
          break
        }
        Err(_) => fail("original work or workspace refusal")
        Ok(next) => assert_false(next.complete)
      }
    }
    assert_true(failed)
    assert_true(stream.source is None && stream.pending_row is None)
    assert_true(finish_completed_output_export(stream) is Err(Closed))
    assert_true(completed_output_available(source))
  }
  let stream = physical_batch_fixture(128)
  advance_completed_output_export(stream, 7, 3, batch=true).unwrap() |> ignore
  cancel_completed_output_export(stream)
  assert_true(stream.pending_row is None)
  assert_true(finish_completed_output_export(stream) is Err(Closed))
}

///|
test "batched whole rows retain the single-row limit and exact canonical stream" {
  for cap in [24, 128] {
    let stream = physical_batch_fixture(cap)
    let parts : Array[String] = []
    let (first, first_rows) = advance_completed_output_export_whole_rows(
      stream, 64, 3, 1,
    ).unwrap()
    assert_eq(first_rows, 1)
    assert_true(first.batch is None)
    assert_false(first.complete)
    for _ in 0..<100 {
      let (next, rows) = advance_completed_output_export_whole_rows(
        stream, 64, 3, 1,
      ).unwrap()
      assert_true(rows <= 1)
      if next.batch is Some(part) {
        parts.push(part)
      }
      if next.complete {
        break
      }
    }
    let expected = if cap == 24 {
      ["[{\"n\":1,\"s\":\"é\"}", ",{\"n\":2,\"s\":\"😀\"}"]
    } else {
      ["[{\"n\":1,\"s\":\"é\"},{\"n\":2,\"s\":\"😀\"}"]
    }
    let (receipt, tail) = finish_completed_output_export(stream).unwrap()
    assert_eq(parts, expected)
    assert_eq(tail, "]")
    assert_eq(
      receipt.content.cid,
      "sha256:1f3a78f3ede9a4385bbcbf098a3f0fdb9b16dc3e0e8d78f05255682d9c25f3e0",
    )
    cancel_completed_export_receipt(receipt)
  }

  let narrow = physical_batch_fixture(16)
  assert_true(
    advance_completed_output_export_whole_rows(narrow, 64, 3, 1)
    is Err(Wire(Encoding(@encode.OutputLimit))),
  )
  assert_true(finish_completed_output_export(narrow) is Err(Closed))
}

///|
fn save_identity_fixture(
  schema : String,
  rows : String,
) -> CompletedOutput raise {
  export_fixture(
    bound_pipeline(
      "[{\"values\":{\"schema\":" +
      schema +
      ",\"rows\":" +
      rows +
      "},\"as\":\"v\"},{\"select\":" +
      (if schema.contains("payload") {
        "[\"n\",\"payload\"]"
      } else {
        "[\"n\"]"
      }) +
      "}]",
    ),
  )
}

///|
fn save_identity_stream(
  source : CompletedOutput,
  cap : Int32,
) -> CompletedOutputExport {
  prepare_completed_relation_export(
    source,
    3,
    stream_value_limits(),
    row_wire_limits(),
    row_wire_limits(),
    publication_schema_limits(),
    cap,
  ).unwrap()
}

///|
test "Native save identity and batched replay match single-row bytes and both digests at the boundaries" {
  let numeric = "{\"n\":{\"type\":\"number\",\"nullable\":true}}"
  let mixed =
    #|{"n":{"type":"number","nullable":true},"payload":{"type":"object","nullable":true,"fields":{"nested":{"type":"number","nullable":true}}}}
  let mixed_rows =
    #|[{"n":1.25,"payload":{"nested":null}},{"n":null,"payload":{"nested":-2}},{"n":0,"payload":null}]
  for
    (schema, rows, cap, expected) in [
      (numeric, "[]", 2, "[]"),
      (numeric, "[{\"n\":1}]", 8, "[{\"n\":1}]"),
      (numeric, "[{\"n\":1},{\"n\":2}]", 16, "[{\"n\":1},{\"n\":2}]"),
      (mixed, mixed_rows, 128, mixed_rows),
    ] {
    let source = save_identity_fixture(schema, rows)
    let original = save_identity_stream(source, cap)
    let old_text = StringBuilder()
    while next_completed_output_export(original).unwrap() is Some(part) {
      old_text.write_string(part)
    }
    let (baseline, old_tail) = finish_completed_relation_export(original).unwrap()
    old_text.write_string(old_tail)
    assert_eq(old_text.to_string(), expected)
    let identity = save_identity_stream(source, cap)
    start_completed_output_hash_only(identity).unwrap()
    let replay = save_identity_stream(source, cap)
    let new_text = StringBuilder()
    for stream in [identity, replay] {
      let mut finished = false
      for _ in 0..<400 {
        let (progress, _) = advance_completed_output_export_whole_rows(
          stream, 7, 80, 2,
        ).unwrap()
        if progress.batch is Some(part) {
          if physical_equal(stream, identity) {
            assert_eq(part, "")
          } else {
            assert_true(@utf8.encode(part).length() <= cap)
            new_text.write_string(part)
          }
        }
        if progress.complete {
          finished = true
          break
        }
      }
      assert_true(finished)
      let (receipt, tail) = finish_completed_relation_export(stream).unwrap()
      if physical_equal(stream, identity) {
        assert_eq(tail, "")
      } else {
        new_text.write_string(tail)
      }
      let physical = output_stream_identity(
        completed_relation_export_content(receipt),
      )
      assert_eq(
        physical,
        output_stream_identity(completed_relation_export_content(baseline)),
      )
      assert_eq(physical.0, "sha256:" + @sha.text_hex(expected).unwrap())
      assert_eq(physical.1, @utf8.encode(expected).length())
      assert_eq(
        completed_relation_export_identity(receipt).cid,
        completed_relation_export_identity(baseline).cid,
      )
      cancel_completed_export_receipt(receipt.rows)
    }
    assert_eq(new_text.to_string(), expected)
    cancel_completed_export_receipt(baseline.rows)
  }
}

///|
test "independent Result encodings preserve canonical bytes and logical CID" {
  let wire =
    #|[{"values":{"schema":{"flag":{"type":"boolean","nullable":true},"n":{"type":"number","nullable":true},"text":{"type":"string","nullable":true},"wide":{"type":"int64","nullable":true},"fixed":{"type":"decimal","precision":20,"scale":2,"nullable":true}},"rows":[{"flag":true,"n":-1.25e100,"text":"\u65e5\u672c\u8a9e\n\ud83d\ude00","wide":"9223372036854775807","fixed":"9007199254740993.01"},{"flag":false,"n":0,"text":"","wide":"-9223372036854775808","fixed":"-9007199254740993.01"},{"flag":null,"n":null,"text":null,"wide":null,"fixed":null}]},"as":"v"},{"select":["flag","n","text","wide","fixed"]}]
  let owner = bound_pipeline(wire)
  let source = export_fixture(owner)
  let encode = (work, rows, mirrored) => {
    let stream = save_identity_stream(source, 192)
    if mirrored {
      start_completed_output_logical_mirror(stream).unwrap()
    }
    let text = StringBuilder()
    while true {
      let (progress, _) = advance_completed_output_export_whole_rows(
        stream, work, 80, rows,
      ).unwrap()
      if progress.batch is Some(part) {
        if mirrored {
          assert_eq(
            take_completed_output_mirrored_payload(stream),
            Some(@utf8.encode(part)),
          )
          assert_eq(take_completed_output_mirrored_payload(stream), None)
        }
        text.write_string(part)
      }
      if progress.complete {
        break
      }
    }
    let (receipt, tail) = finish_completed_relation_export(stream).unwrap()
    if mirrored {
      assert_eq(
        take_completed_output_mirrored_payload(stream),
        Some(@utf8.encode(tail)),
      )
    }
    text.write_string(tail)
    let cid = completed_relation_export_identity(receipt).cid
    let physical = output_stream_identity(
        completed_relation_export_content(receipt),
      ).0
    let measurement = completed_relation_export_measurement(receipt)
    for column, (field, _) in stream.order.columns {
      if field == "flag" {
        assert_eq(measurement.column_rows[column], 3)
        assert_eq(measurement.column_bytes[column], 13)
        assert_eq(measurement.column_nodes[column], 3)
        assert_eq(measurement.column_max_value_bytes[column], 5)
        assert_eq(measurement.column_null_rows[column], 1)
        assert_eq(measurement.column_admitted_depths[column], 0)
      }
    }
    cancel_completed_export_receipt(receipt.rows)
    (text.to_string(), cid, physical)
  }
  let (text, cid, digest) = encode(7, 1, false)
  let (second, second_cid, second_digest) = encode(64, 3, true)
  assert_eq(@utf8.encode(text), @utf8.encode(second))
  assert_eq(cid, second_cid)
  assert_eq(digest, second_digest)
  assert_eq(digest, "sha256:" + @sha.text_hex(text).unwrap())
  assert_eq(
    cid,
    "sha256:" +
    @sha.text_hex("{\"sort\":\"relation\",\"value\":" + text + "}").unwrap(),
  )
}

///|
test "mirrored Save fragments an oversized physical batch before counting its original row" {
  let expected = "[{\"n\":\"" + String::make(2048, 'a') + "é😀\"}]"
  let source = save_identity_fixture(
    "{\"n\":{\"type\":\"string\",\"nullable\":false}}", expected,
  )
  let batch_bytes = 1024
  let stream = save_identity_stream(source, batch_bytes)
  start_completed_output_logical_mirror(stream).unwrap()
  let seen = StringBuilder()
  let mut rows = 0
  let mut partial_row = false
  let mut complete = false
  for _ in 0..<1000 {
    let (progress, advance) = advance_completed_output_export_whole_rows(
      stream, 32, 80, 1,
    ).unwrap()
    rows += advance
    if progress.batch is Some(part) {
      let bytes = @utf8.encode(part)
      assert_true(!part.is_empty() && bytes.length() <= batch_bytes)
      assert_eq(take_completed_output_mirrored_payload(stream), Some(bytes))
      assert_eq(take_completed_output_mirrored_payload(stream), None)
      seen.write_string(part)
      partial_row = partial_row || (rows == 0 && part != "[")
    }
    if progress.complete {
      complete = true
      break
    }
  }
  assert_true(complete && partial_row)
  assert_eq(rows, 1)
  let (receipt, tail) = finish_completed_relation_export(stream).unwrap()
  assert_eq(
    take_completed_output_mirrored_payload(stream),
    Some(@utf8.encode(tail)),
  )
  seen.write_string(tail)
  assert_eq(seen.to_string(), expected)
  let (physical_cid, physical_bytes, _, _) = output_stream_identity(
    completed_relation_export_content(receipt),
  )
  assert_eq(physical_cid, "sha256:" + @sha.text_hex(expected).unwrap())
  assert_eq(physical_bytes, @utf8.encode(expected).length())
  assert_eq(
    completed_relation_export_identity(receipt).cid,
    "sha256:" +
    @sha.text_hex("{\"sort\":\"relation\",\"value\":" + expected + "}").unwrap(),
  )
  cancel_completed_export_receipt(receipt.rows)
}

///|
test "mirroring preserves independent logical byte and depth limits" {
  let source = save_identity_fixture(
    "{\"n\":{\"type\":\"number\",\"nullable\":false}}", "[{\"n\":15}]",
  )
  let wire = row_wire_limits()
  for logical in [{ ..wire, max_bytes: 28, }, { ..wire, max_depth: 2, }] {
    for mirrored in [false, true] {
      let stream = prepare_completed_relation_export(
        source,
        3,
        stream_value_limits(),
        wire,
        logical,
        publication_schema_limits(),
        64,
      ).unwrap()
      if mirrored {
        start_completed_output_logical_mirror(stream).unwrap()
      }
      assert_true(
        advance_completed_output_export_whole_rows(stream, 512, 80, 3)
        is Err(Wire(Encoding(@encode.OutputLimit))),
      )
      assert_eq(
        completed_output_export_byte_refusal(stream) is Some(_),
        logical.max_bytes == 28,
      )
    }
  }
}

///|
test "a mirrored empty payload transfers its two array delimiters once" {
  let source = save_identity_fixture(
    "{\"n\":{\"type\":\"number\",\"nullable\":true}}", "[]",
  )
  let stream = save_identity_stream(source, 8)
  start_completed_output_logical_mirror(stream).unwrap()
  let (progress, rows) = advance_completed_output_export_whole_rows(
    stream, 8, 80, 3,
  ).unwrap()
  assert_true(progress.complete)
  assert_eq(rows, 0)
  let (receipt, tail) = finish_completed_relation_export(stream).unwrap()
  assert_eq(tail, "[]")
  assert_eq(take_completed_output_mirrored_payload(stream), Some(b"[]"))
  assert_eq(take_completed_output_mirrored_payload(stream), None)
  assert_eq(
    completed_relation_export_identity(receipt).cid,
    "sha256:" + @sha.text_hex("{\"sort\":\"relation\",\"value\":[]}").unwrap(),
  )
  cancel_completed_export_receipt(receipt.rows)
}

///|
test "Native save identity still refuses an oversized row behind pending complete rows" {
  let schema = "{\"n\":{\"type\":\"number\",\"nullable\":true}}"
  let source = save_identity_fixture(schema, "[{\"n\":1},{\"n\":123456789}]")
  let original = save_identity_stream(source, 12)
  assert_eq(next_completed_output_export(original).unwrap(), Some("[{\"n\":1}"))
  assert_true(
    next_completed_output_export(original)
    is Err(Wire(Encoding(@encode.OutputLimit))),
  )
  for identity in [false, true] {
    let stream = save_identity_stream(source, 12)
    if identity {
      start_completed_output_hash_only(stream).unwrap()
    }
    let (first, rows) = advance_completed_output_export_whole_rows(
      stream, 64, 80, 3,
    ).unwrap()
    assert_eq(rows, 1)
    assert_eq(first.batch, Some(if identity { "" } else { "[{\"n\":1}" }))
    assert_true(
      advance_completed_output_export_whole_rows(stream, 64, 80, 3)
      is Err(Wire(Encoding(@encode.OutputLimit))),
    )
    assert_true(finish_completed_relation_export(stream) is Err(Closed))
  }
}

///|
test "one oversized cell keeps its original measurement refusal before payload emission" {
  let rows = "[{\"n\":42,\"payload\":\"" + String::make(2048, 'x') + "\"}]"
  let source = save_identity_fixture(
    (
      #|{"n":{"type":"number","nullable":false},"payload":{"type":"string","nullable":false}}
    ),
    rows,
  )
  for mirrored in [false, true] {
    let wire = { ..row_wire_limits(), max_bytes: 1024, }
    let stream = prepare_completed_relation_export(
      source,
      1,
      stream_value_limits(),
      wire,
      wire,
      publication_schema_limits(),
      1024,
    ).unwrap()
    if mirrored {
      start_completed_output_logical_mirror(stream).unwrap()
    }
    let before = completed_output_export_emitted_bytes(stream)
    let mut refused = false
    for _ in 0..<1000 {
      match advance_completed_output_export_whole_rows(stream, 32, 80, 1) {
        Ok((progress, advanced)) => {
          assert_false(progress.complete)
          assert_true(progress.batch is None)
          assert_eq(advanced, 0)
        }
        Err(Wire(Encoding(@encode.OutputLimit))) => {
          refused = true
          break
        }
        Err(_) => fail("unexpected export failure")
      }
    }
    assert_true(refused)
    assert_eq(completed_output_export_emitted_bytes(stream), before)
    assert_true(stream.source is None && stream.pending_row is None)
    assert_true(@encode.observed_writer_byte_refusal(stream.writer) is None)
    assert_true(
      @encode.observed_writer_byte_refusal(stream.logical_writer.unwrap())
      is None,
    )
    cancel_completed_output_export(stream)
    assert_eq(
      completed_output_export_byte_refusal(stream),
      Some({ requested: 64, available: 63, limit: 1024, }),
    )
  }
}

///|
test "aggregate payload accepts exact bytes and keeps the final delimiter refusal" {
  let rows = "[{\"n\":15},{\"n\":23}]"
  let source = save_identity_fixture(
    "{\"n\":{\"type\":\"number\",\"nullable\":false}}", rows,
  )
  let exact = @utf8.encode(rows).length()
  for limit in [exact, exact - 1] {
    let stream = prepare_completed_relation_export(
      source,
      2,
      stream_value_limits(),
      { ..row_wire_limits(), max_bytes: limit, },
      row_wire_limits(),
      publication_schema_limits(),
      64,
    ).unwrap()
    start_completed_output_logical_mirror(stream).unwrap()
    let (progress, advanced) = advance_completed_output_export_whole_rows(
      stream, 512, 80, 2,
    ).unwrap()
    assert_eq(advanced, 2)
    assert_true(completed_output_export_byte_refusal(stream) is None)
    let result = finish_completed_relation_export(stream)
    if limit == exact {
      let (receipt, tail) = result.unwrap()
      assert_eq(progress.batch.unwrap() + tail, rows)
      assert_true(completed_output_export_byte_refusal(stream) is None)
      cancel_completed_export_receipt(receipt.rows)
    } else {
      assert_true(result is Err(Wire(Encoding(@encode.OutputLimit))))
      assert_eq(
        completed_output_export_byte_refusal(stream),
        Some({ requested: 1, available: 0, limit, }),
      )
    }
  }
}
