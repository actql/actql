// Registered physical-provider diagnostics. Transfer bytes are fixed by the
// manifest; these fixtures do not claim Native I/O or public Cloud execution.

///|
fn ordered_transfer_source_input(
  chunks : Array[Bytes],
  rows : Array[Int32],
  codec_cid~ : String = @execution.ordered_rows_canonical_contract_cid(),
) -> NativeRemoteStandardTransferInput {
  let total = chunks.fold(init=0L, (sum, chunk) => {
    sum + chunk.length().to_int64()
  })
  let physical = @manifest.admit(
    "actql-managed-physical-manifest/0.1",
    standard_transfer_input_cid("1"),
    standard_transfer_input_cid("2"),
    codec_cid,
    rows.fold(init=0, (sum, row) => sum + row),
    chunks.map(chunk => "sha256:" + @sha.hex(chunk)),
    chunks.map(chunk => chunk.length().to_int64()),
    rows,
    Int32::max(10, chunks.length()),
    262144,
    total,
  ).unwrap()
  let request = @transfer.prepare_request(
    "coordinator-a",
    "ordered-transfer",
    @transfer.TransferStore,
    "source-a",
    1,
    "destination-a",
    1,
    "ordered-material",
    physical,
    total,
    4102444800000L,
    standard_transfer_input_cid("4"),
    standard_transfer_input_cid("5"),
    standard_transfer_input_cid("6"),
  ).unwrap()
  let receipt = @transfer.prepare_destination_receipt(
    request,
    standard_transfer_input_cid("7"),
  ).unwrap()
  prepare_native_remote_standard_transfer_input(
    request,
    "ordered-use",
    @transfer.destination_receipt_cid(receipt),
    262144,
  ).unwrap()
}

///|
test "retained transfer metadata admits 1000 rows and rejects one more before opening bytes" {
  let original = retained_source_limits()
  let limits = { ..original, max_rows: original.max_wire_bytes, }
  let codec_cid = @execution.ordered_rows_canonical_contract_cid()
  let codec = register_native_remote_standard_row_codec(
    standard_transfer_input_cid("1"),
    standard_transfer_input_cid("2"),
    codec_cid,
  ).unwrap()
  let (prepared, _, _, _) = retained_transfer_run()
  let (sequence, program) = retained_source_sequence(prepared)
  for rows in [1000, 1001] {
    // At metadata admission only: decode validates the actual row framing
    // separately, and the next test uses valid ordered-array bytes.
    let input = ordered_transfer_source_input(
      Array::make(rows, b"0"),
      Array::make(rows, 1),
    )
    let reads = Ref(0)
    let physical = register_native_remote_standard_physical_source(
      input,
      () => true,
      (_, _) => {
        reads.val += 1
        Err("unexpected-read")
      },
      () => true,
    )
    let admitted = prepare_native_remote_standard_physical_admission(
      input, physical, codec, sequence, program, limits,
    )
    let stopped = if rows == 1000 {
      cancel_native_remote_standard_physical_admission(admitted.unwrap())
    } else {
      let failure = admitted.unwrap_err()
      assert_eq(
        native_remote_standard_input_failure_code(failure),
        "transfer-input-limit",
      )
      failure
    }
    assert_true(retry_native_remote_standard_input_failure_cleanup(stopped))
    assert_eq(reads.val, 0)
  }
}

///|
fn stream_ordered_test_chunks(
  chunks : Array[Bytes],
  max_bytes : Int32,
  emit : (Int32, Bytes) -> Result[Unit, String],
) -> Result[Unit, String] {
  for index, chunk in chunks {
    let mut offset = 0
    while offset < chunk.length() {
      let count = Int32::min(max_bytes, chunk.length() - offset)
      match emit(index, chunk[offset:offset + count].to_owned()) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      offset += count
    }
  }
  Ok(())
}

///|
fn ordered_transfer_source_capture(
  chunks : Array[Bytes],
  rows : Array[Int32],
  cleanup_ready : Ref[Bool],
  releases : Ref[Int32],
  codec_cid~ : String = @execution.ordered_rows_canonical_contract_cid(),
  limits~ : NativeRemoteStandardTransferSourceLimits = retained_source_limits(),
) -> Result[
  NativeRemoteStandardTransferSource,
  NativeRemoteStandardInputFailure,
] {
  let input = ordered_transfer_source_input(chunks, rows, codec_cid~)
  let physical = register_native_remote_standard_physical_source(
    input,
    () => true,
    (max_bytes, emit) => stream_ordered_test_chunks(chunks, max_bytes, emit),
    () => {
      releases.val += 1
      cleanup_ready.val
    },
  )
  let codec = register_native_remote_standard_row_codec(
    standard_transfer_input_cid("1"),
    standard_transfer_input_cid("2"),
    codec_cid,
  ).unwrap()
  let (prepared, _, _, _) = retained_transfer_run()
  let (sequence, program) = retained_source_sequence(prepared)
  acquire_native_remote_standard_physical_source(
    input, physical, codec, sequence, program, limits,
  )
}

///|
test "ordered retained transfer admits the last whole row in its original byte envelope" {
  let original = native_remote_placed_file_decoder_limits(112, 1000)
  let decoder = native_remote_standard_transfer_source_capacity(original).unwrap()
  let budget = @remote.prepare_remote_dispatch_budget(
    decoder.retained_bytes,
    decoder.execution_bytes,
  ).unwrap()
  let limits = native_remote_retained_compute_limits(Some(112), 112, budget).unwrap().decoder
  assert_eq(limits.max_rows, 112)
  // The shortest fixture row takes nine bytes with its opening delimiter;
  // the final bracket makes 111 rows exactly 1,000 bytes.
  let rows = Array::makei(111, index => {
    if index == 0 {
      b"[{\"id\":1}"
    } else if index == 110 {
      b",{\"id\":1}]"
    } else {
      b",{\"id\":1}"
    }
  })
  let capture = ordered_transfer_source_capture(
    rows,
    Array::make(111, 1),
    Ref(true),
    Ref(0),
    limits~,
  ).unwrap()
  assert_eq(
    @query.captured_source_row_count(
      native_remote_standard_transfer_captured_source(capture),
    ),
    Some(111),
  )
  assert_true(finish_native_remote_standard_transfer_source(capture))

  rows[110] = b",{\"id\":1}"
  rows.push(b",{\"id\":1}]")
  let releases = Ref(0)
  let failure = ordered_transfer_source_capture(
    rows,
    Array::make(112, 1),
    Ref(true),
    releases,
    limits~,
  ).unwrap_err()
  assert_eq(
    native_remote_standard_input_failure_code(failure),
    "transfer-input-limit",
  )
  assert_true(retry_native_remote_standard_input_failure_cleanup(failure))
  assert_eq(releases.val, 1)

  let larger = native_remote_standard_transfer_source_capacity(
    native_remote_placed_file_decoder_limits(112, 1009),
  ).unwrap()
  let budget = @remote.prepare_remote_dispatch_budget(
    larger.retained_bytes,
    larger.execution_bytes,
  ).unwrap()
  let enlarged = native_remote_retained_compute_limits(None, 112, budget).unwrap().decoder
  let capture = ordered_transfer_source_capture(
    rows,
    Array::make(112, 1),
    Ref(true),
    releases,
    limits=enlarged,
  ).unwrap()
  assert_eq(
    @query.captured_source_row_count(
      native_remote_standard_transfer_captured_source(capture),
    ),
    Some(112),
  )
  assert_true(finish_native_remote_standard_transfer_source(capture))
  assert_eq(releases.val, 2)
}

///|
test "ordered export Transfer admits exact fragmented first middle and last chunks" {
  let releases = Ref(0)
  let source = ordered_transfer_source_capture(
    [b"[{\"id\":3}", b",{\"id\":1}", b",{\"id\":2}]"],
    [1, 1, 1],
    Ref(true),
    releases,
  ).unwrap()
  let captured = native_remote_standard_transfer_captured_source(source)
  assert_eq(@query.captured_source_row_count(captured), Some(3))
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 100,
    max_bytes: 1000,
    max_nodes: 100,
    max_depth: 10,
  }
  let output = @query.prepare_captured_source_relation_export(
    captured,
    10,
    retained_source_limits().values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 1000, max_nodes: 100, max_depth: 10, },
    1000,
  ).unwrap()
  let text = Ref("")
  while true {
    match @execution.next_completed_output_export(output) {
      Ok(Some(row)) => text.val += row
      Ok(None) => break
      Err(_) => abort("ordered export failed")
    }
  }
  let (receipt, tail) = @execution.finish_completed_output_export(output).unwrap()
  text.val += tail
  assert_eq(text.val, "[{\"id\":3},{\"id\":1},{\"id\":2}]")
  @execution.cancel_completed_export_receipt(receipt)
  assert_true(finish_native_remote_standard_transfer_source(source))
  assert_true(finish_native_remote_standard_transfer_source(source))
  assert_eq(releases.val, 1)
}

///|
test "published task output uses the retained ordered decoder without a Source binding" {
  let chunks = [b"[{\"id\":3}", b",{\"id\":1}", b",{\"id\":2}]"]
  let input = ordered_transfer_source_input(chunks, [1, 1, 1])
  let (prepared, _, _, _) = retained_transfer_run()
  let (sequence, _) = retained_source_sequence(prepared)
  let preparation = @execution.generated_completion_preparation(
    @query.query_generated_sequence(sequence),
  )
  let released = Ref(0)
  let retained = read_native_remote_standard_published_task_output(
    input.request,
    preparation,
    @pipeline.Step(1),
    retained_source_limits(),
    () => true,
    (max_bytes, emit) => stream_ordered_test_chunks(chunks, max_bytes, emit),
    () => {
      released.val += 1
      true
    },
  ).unwrap()
  let output = native_remote_retained_task_output(retained)
  let row = @execution.prepare_completed_output_row_wire_reader(output, 100, 10).unwrap()
  assert_eq(row(0, 100).unwrap(), "{\"id\":3}")
  assert_eq(row(1, 100).unwrap(), "{\"id\":1}")
  assert_eq(row(2, 100).unwrap(), "{\"id\":2}")
  assert_true(finish_native_remote_retained_task_output(retained))
  assert_true(row(1, 100) is Err(_))
  assert_eq(released.val, 1)
}

///|
test "ordered export Transfer admits several rows in one fragmented chunk" {
  let releases = Ref(0)
  let source = ordered_transfer_source_capture(
    [b"[{\"id\":3},{\"id\":1}", b",{\"id\":2}]"],
    [2, 1],
    Ref(true),
    releases,
  ).unwrap()
  assert_eq(
    @query.captured_source_row_count(
      native_remote_standard_transfer_captured_source(source),
    ),
    Some(3),
  )
  assert_true(finish_native_remote_standard_transfer_source(source))
  assert_eq(releases.val, 1)
}

///|
test "ordered export Transfer requires the exact empty array chunk" {
  let source = ordered_transfer_source_capture([b"[]"], [0], Ref(true), Ref(0)).unwrap()
  assert_eq(
    @query.captured_source_row_count(
      native_remote_standard_transfer_captured_source(source),
    ),
    Some(0),
  )
  assert_true(finish_native_remote_standard_transfer_source(source))
  for (chunks, rows) in [([], []), ([b"{}"], [0]), ([b"[ ]"], [0])] {
    let failure = ordered_transfer_source_capture(
      chunks,
      rows,
      Ref(true),
      Ref(0),
    ).unwrap_err()
    assert_true(retry_native_remote_standard_input_failure_cleanup(failure))
  }
}

///|
test "ordered export Transfer rejects missing separators and tails without a codec fallback" {
  for
    chunks in [
      [b"{\"id\":3}"],
      [b"[{\"id\":3}"],
      [b"[{\"id\":3}}"],
      [b"[{\"id\":3}", b"[{\"id\":1}]"],
      [b"[{\"id\":3}]", b",{\"id\":1}]"],
      [b"[{\"id\":3},{\"id\":1}]"],
    ] {
    let ready = Ref(false)
    let releases = Ref(0)
    let failure = ordered_transfer_source_capture(
      chunks,
      Array::make(chunks.length(), 1),
      ready,
      releases,
    ).unwrap_err()
    assert_false(retry_native_remote_standard_input_failure_cleanup(failure))
    assert_true(native_remote_standard_input_failure_cleanup_pending(failure))
    ready.val = true
    assert_true(retry_native_remote_standard_input_failure_cleanup(failure))
    assert_true(retry_native_remote_standard_input_failure_cleanup(failure))
    assert_eq(releases.val, 2)
  }
  let failure = ordered_transfer_source_capture(
    [b"[{\"id\":3}]"],
    [1],
    Ref(true),
    Ref(0),
    codec_cid=standard_transfer_input_cid("8"),
  ).unwrap_err()
  assert_true(retry_native_remote_standard_input_failure_cleanup(failure))
}

///|
test "ordered export Transfer keeps physical frame limits and partial cleanup ownership" {
  let input = ordered_transfer_source_input([b"[{\"id\":3}]"], [1])
  let ready = Ref(false)
  let releases = Ref(0)
  let pin = () => {
    register_native_remote_standard_physical_source(
      input,
      () => true,
      (_, _) => Err("incremental-only"),
      () => {
        releases.val += 1
        ready.val
      },
    )
  }
  let codec = register_native_remote_standard_row_codec(
    standard_transfer_input_cid("1"),
    standard_transfer_input_cid("2"),
    @execution.ordered_rows_canonical_contract_cid(),
  ).unwrap()
  let (prepared, _, _, _) = retained_transfer_run()
  let (sequence, program) = retained_source_sequence(prepared)
  let limits = retained_source_limits()
  let failure = prepare_native_remote_standard_physical_admission(
    input,
    pin(),
    codec,
    sequence,
    program,
    { ..limits, wire: { ..limits.wire, max_bytes: 8, }, },
  ).unwrap_err()
  assert_false(retry_native_remote_standard_input_failure_cleanup(failure))
  let admission = prepare_native_remote_standard_physical_admission(
    input,
    pin(),
    codec,
    sequence,
    program,
    limits,
  ).unwrap()
  assert_true(
    feed_native_remote_standard_physical_admission(admission, 0, b"[{\"i")
    is Err(InvalidProfile),
  )
  feed_native_remote_standard_physical_admission(admission, 0, b"[{").unwrap()
  let partial = cancel_native_remote_standard_physical_admission(admission)
  assert_false(retry_native_remote_standard_input_failure_cleanup(partial))
  ready.val = true
  assert_true(retry_native_remote_standard_input_failure_cleanup(failure))
  assert_true(retry_native_remote_standard_input_failure_cleanup(partial))
  assert_true(retry_native_remote_standard_input_failure_cleanup(partial))
  assert_eq(releases.val, 4)
}
