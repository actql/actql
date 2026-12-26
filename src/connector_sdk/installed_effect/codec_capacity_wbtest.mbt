///|
test "codec response and output backing coexist with the preserved input" {
  let input = @execution.preparation_indexed_json_parse_units(31, 3, 2, false).unwrap()
  let body = @execution.preparation_string_units(8L)
  let writer = @execution.preparation_json_writer_units(19, 3, 2).unwrap()
  let hash = @execution.preparation_hash_writer_units(0, 0).unwrap()
  let held = @execution.preparation_string_units(19L)
  let quote = codec_storage(
    held,
    receive=[Indexed(31, 3, 2)],
    transform=[body],
    write=[TextCopies(19, 3, 2, copies=2, held=1), Digest(0, 0)],
  ).unwrap()
  assert_true(quote.retained == held)
  let scratch = @execution.compose_preparation_representation([
    input, body, writer, writer, hash,
  ]).unwrap()
  assert_true(
    quote.workspace ==
    { ..scratch, owned_utf16_units: scratch.owned_utf16_units - 19L, },
  )
  assert_true(codec_storage(held, receive=[Literal(1, 0, 1)]) is None)
  assert_true(
    codec_storage(held, write=[TextCopies(1, 2, 1, copies=1, held=2)]) is None,
  )
  assert_true(codec_storage(held, write=[Digest(-1, 2)]) is None)
}

///|
test "the original maximum and the observed prefix bound the same record reply" {
  let output : @source.ParseLimits = {
    max_input_bytes: 128,
    max_nodes: 64,
    max_depth: 8,
  }
  for
    kind in [
      InstalledRecordReply::Written(keyed=false),
      Written(keyed=true),
      Removed(outcome_bytes=31),
    ] {
    let full = record_reply_storage(kind, 3, 128, 8, output).unwrap()
    let observed = record_reply_storage(kind, 3, 4, 8, output).unwrap()
    assert_true(
      full.workspace.record_headers > observed.workspace.record_headers,
    )
    assert_true(
      full.workspace.reference_slots > observed.workspace.reference_slots,
    )
    assert_true(record_reply_storage(kind, 3, 129, 8, output) is None)
    assert_true(record_reply_storage(kind, 3, -1, 8, output) is None)
    assert_true(record_reply_storage(kind, -1, 4, 8, output) is None)
  }
  assert_true(
    conditional_target_capacity(
      2147483647,
      2147483647,
      1,
      2,
      1,
      1,
      envelope_nodes=36,
    )
    is None,
  )
}
