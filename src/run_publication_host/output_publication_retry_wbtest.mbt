///|
fn retry_export(
  document~ : String = run_materials_document,
  max_batch_bytes~ : Int32 = 10000,
  max_payload_bytes~ : Int32 = 100000,
) -> PublicationOutputExport {
  let prepared = input_result_prepared(document)
  let contracts = @execution.admit_relation_registry(
    parse_plan_identity_value(
      compiler_registered_body_wire(),
      1000000,
      100000,
      100,
    ).unwrap(),
    parse_plan_identity_value(
      compiler_registered_values_wire(),
      1000000,
      100000,
      100,
    ).unwrap(),
    { max_body_bytes: 1000000, max_body_nodes: 100000, max_body_depth: 100, },
  ).unwrap()
  let sequence = prepare_client_task_sequence(
    prepared,
    0,
    contracts,
    [],
    run_materials_limits().sequence,
    10000,
    10000,
  ).unwrap()
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  let completed = @execution.execute_generated_sequence(sequence, [], {
    rows: {
      max_rows: 100,
      metadata_entries: 10000,
      retained_entries: 10000,
      operation_entries: 10000,
      input_values: values,
      output_values: values,
    },
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let output = @execution.completed_output(completed, @pipeline.Step(0)).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let limits : PublicationOutputExportLimits = {
    max_result_fields: 10,
    max_result_mapping_work: 10000,
    max_result_order_work: 10000,
    max_result_workspace_entries: 100,
    max_rows: 100,
    values,
    payload_wire: { ..wire, max_bytes: max_payload_bytes, },
    logical_wire: wire,
    schema: {
      max_fields: 10,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 10,
    },
    max_batch_bytes,
  }
  let selection = prepare_client_result_transformation(
    prepared, 0, 100000, 10000, 100,
  ).unwrap()
  let transformation = start_client_result_transformation(
    selection, output, limits,
  ).unwrap()
  while !transformation.advance(64).unwrap().0 {

  }
  transformation.finish().unwrap()
}

///|
test "the completed Result owns the measurements of its exact exported rows" {
  for
    (rows, count, null_count) in [
      ("[]", 0, 0),
      ("[{\"id\":7},{\"id\":null},{\"id\":7}]", 3, 1),
    ] {
    let document = run_materials_document
      .replace(old="\"nullable\":false", new="\"nullable\":true")
      .replace(old="[{\"id\":1},{\"id\":2}]", new=rows)
    let output = retry_export(document~, max_batch_bytes=32)
    assert_true(output.measurement() is Err(InvalidState))
    assert_true(output.fixed_measurement() is Err(InvalidState))
    let wire = StringBuilder()
    while output.next(batch=true).unwrap() is Some(chunk) {
      wire.write_string(chunk)
    }
    assert_true(output.measurement() is Err(InvalidState))
    wire.write_string(output.finish().unwrap())
    assert_eq(wire.to_string(), rows)
    let measurement = output.measurement().unwrap()
    assert_eq(output.row_count().unwrap(), count)
    assert_eq(measurement.row_count, count)
    assert_eq(measurement.column_rows, [count])
    assert_eq(measurement.column_null_rows, [null_count])
    measurement.column_rows[0] = -1
    assert_eq(output.measurement().unwrap().column_rows, [count])
    let fixed = output.fixed_measurement().unwrap()
    assert_eq(fixed.row_count, count)
    assert_eq(fixed.column_rows, FixedArray::from_array([count]))
    assert_eq(fixed.column_null_rows, FixedArray::from_array([null_count]))
    output.cancel()
    assert_true(output.measurement() is Err(InvalidState))
    assert_true(output.fixed_measurement() is Err(InvalidState))
  }
}

///|
test "staged Result digest requires the completed canonical handoff" {
  let output = retry_export()
  output.start_logical_mirror().unwrap()
  let wire = StringBuilder()
  let mut accepted = 0L
  while true {
    let (progress, _, _, issue) = output.advance_whole_rows(32, 16)
    assert_true(issue is None)
    let progress = progress.unwrap()
    if progress.batch is Some(part) {
      let bytes = output.take_mirrored_payload().unwrap()
      assert_eq(bytes, @utf8.encode(part))
      accepted += bytes.length().to_int64()
      wire.write_string(part)
    }
    if progress.complete {
      break
    }
  }
  let tail = output.finish().unwrap()
  let bytes = output.take_mirrored_payload().unwrap()
  assert_eq(bytes, @utf8.encode(tail))
  accepted += bytes.length().to_int64()
  wire.write_string(tail)
  let count = output.row_count().unwrap().to_int64()
  let logical = output.logical_relation_cid().unwrap()
  let domain = "{\"sort\":\"relation\",\"value\":" + wire.to_string() + "}"
  assert_eq(logical, "sha256:" + @sha.hex(@utf8.encode(domain)))
  let cid = fn(char : String) { "sha256:" + char.repeat(64) }
  let request = (rows, relation) => {
    @payload.prepare_publication_payload_request(
      cid("1"),
      cid("2"),
      cid("3"),
      cid("4"),
      relation,
      cid("5"),
      cid("6"),
      cid("7"),
      accepted,
      rows,
    ).unwrap()
  }
  let original = request(count, logical)
  assert_eq(
    output.staged_payload_digest(original, accepted, 1).unwrap(),
    "sha256:" + @sha.hex(@utf8.encode(wire.to_string())),
  )
  assert_true(
    output.staged_payload_digest(original, accepted - 1L, 64)
    is Err(InvalidState),
  )
  assert_true(
    output.staged_payload_digest(request(count + 1L, logical), accepted, 64)
    is Err(InvalidState),
  )
  assert_true(
    output.staged_payload_digest(request(count, cid("8")), accepted, 64)
    is Err(InvalidState),
  )
  assert_true(
    output.staged_payload_digest(original, accepted, 0) is Err(InvalidState),
  )
  output.cancel()
}

///|
test "failed mirrored Result handoffs cannot expose either digest" {
  for failure in ["write", "limit", "cancel"] {
    let output = retry_export(
      max_batch_bytes=9,
      max_payload_bytes=if failure == "limit" { 10 } else { 100000 },
    )
    output.start_logical_mirror().unwrap()
    // A physical fragment can precede row completion, and the final bytes
    // can drain after it. Keep the same work and row budget across polls.
    let handoff = fn(expected : String) -> Unit raise {
      let mut remaining = 128
      let mut rows = 0
      let mut received = ""
      while received.length() < expected.length() {
        assert_true(remaining > 0)
        let (progress, used, advanced, issue) = output.advance_whole_rows(
          remaining, 1,
        )
        assert_true(issue is None)
        assert_true(used >= 0 && used <= remaining)
        remaining -= used
        rows += advanced
        let part = progress.unwrap().batch
        assert_true(used > 0 || part is Some(_))
        assert_true(output.content_cid() is Err(InvalidState))
        assert_true(output.logical_relation_cid() is Err(InvalidState))
        if part is Some(chunk) {
          let bytes = @utf8.encode(chunk)
          assert_true(bytes.length() > 0 && bytes.length() <= 9)
          received += chunk
          if failure == "cancel" && received == expected {
            break
          }
          assert_eq(output.take_mirrored_payload(), Some(bytes))
          assert_true(output.take_mirrored_payload() is None)
        }
      }
      assert_eq(received, expected)
      assert_eq(rows, 1)
    }
    handoff("[{\"id\":1}")
    if failure != "cancel" {
      if failure == "limit" {
        let (second, _, rows, issue) = output.advance_whole_rows(128, 1)
        assert_true(second is None)
        assert_eq(rows, 0)
        assert_true(issue is Some(Output(_)))
        assert_true(output.byte_refusal() is Some({ limit: 10, .. }))
      } else {
        handoff(",{\"id\":2}")
        assert_true(output.rows_complete().unwrap())
        // The sink refuses the final write after the export has finished.
        // The save owner cancels this provisional handoff before publication.
        assert_eq(output.finish().unwrap(), "]")
        assert_eq(output.take_mirrored_payload(), Some(b"]"))
      }
    }
    output.cancel()
    assert_true(output.take_mirrored_payload() is None)
    assert_true(output.finish() is Err(_))
    assert_true(output.content_cid() is Err(InvalidState))
    assert_true(output.logical_relation_cid() is Err(InvalidState))
  }
}

///|
test "publication retry counterexample preserves the parent after one work and cancel" {
  let parent = retry_export()
  while parent.next().unwrap() is Some(_) {

  }
  parent.finish().unwrap() |> ignore
  let cid = fn(ch : String) { "sha256:" + ch.repeat(64) }
  let issue = fn() {
    parent.issue_result_evidence(
      cid("1"),
      [cid("2")],
      cid("3"),
      cid("4"),
      cid("5"),
      100000,
      10000,
      100,
    )
  }
  issue().unwrap()
  let invocation = @publication.seal_publication_contract(
    "run_invocation",
    "{\"version\":\"actql-run-invocation/0.1\",\"invocation_template_cid\":\"" +
    cid("6") +
    "\",\"observation_set_cid\":\"" +
    cid("7") +
    "\"}",
    100000,
    10000,
    100,
  ).unwrap()
  let retention = @publication.seal_publication_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\",\"retention_contract_cid\":\"" +
    cid("8") +
    "\",\"effective_data_policy_cid\":\"" +
    cid("4") +
    "\",\"available_until\":\"2099-01-01T00:00:00.000Z\",\"delete_by\":\"2099-01-02T00:00:00.000Z\",\"extension_ceiling_at\":\"2099-01-03T00:00:00.000Z\",\"metadata_retention_policy_cid\":\"" +
    cid("9") +
    "\",\"metadata_delete_by\":\"2099-01-04T00:00:00.000Z\",\"clock_contract_cid\":\"" +
    cid("a") +
    "\"}",
    100000,
    10000,
    100,
  ).unwrap()
  let artifact = parent
    .issue_artifact(invocation, retention, 100000, 10000, 100)
    .unwrap()
  let receipt = parent.receipt.unwrap()
  let before = parent.content_identity().unwrap()
  let snapshot = parent.start_captured_snapshot(100000, 10000, 100).unwrap()
  assert_eq(snapshot.advance(1).unwrap(), (false, 1))
  snapshot.cancel()
  snapshot.cancel()
  assert_true(@execution.completed_relation_export_receipt_live(receipt))
  assert_true(physical_equal(parent.receipt.unwrap(), receipt))
  assert_true(physical_equal(parent.artifact.unwrap(), artifact))
  assert_eq(parent.content_identity().unwrap(), before)
  // The completed parent is live. Its already-issued evidence is one-shot:
  // a new adapter handle must borrow the issued projection, not issue again.
  let second_issue = issue()
  assert_true(second_issue is Err(InvalidState))
  assert_true(
    parent.issue_artifact(invocation, retention, 100000, 10000, 100)
    is Err(InvalidState),
  )
  println("publication retry: parent_live=true; repeated_evidence=InvalidState")
  let replay = parent.replay().unwrap()
  let mut bytes = ""
  let mut complete = false
  let mut work = 0
  let mut chunks = 0
  for _ in 0..<1000 {
    let (value, used, rows, issue) = replay.advance_whole_rows(1, 1)
    assert_true(issue is None)
    assert_true(rows <= 1)
    assert_true(used >= 0 && used <= 1)
    work += used
    let progress = value.unwrap()
    if progress.batch is Some(chunk) {
      chunks += 1
      bytes += chunk
    }
    if progress.complete {
      complete = true
      break
    }
  }
  assert_true(complete && work > 0)
  assert_eq(chunks, 1)
  assert_true(replay.rows_complete().unwrap())
  bytes += replay.finish().unwrap()
  assert_eq(bytes, "[{\"id\":1},{\"id\":2}]")
  parent.cancel()
  assert_false(@execution.completed_relation_export_receipt_live(receipt))
}
