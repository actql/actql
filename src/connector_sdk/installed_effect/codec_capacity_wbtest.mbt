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
  let declared = codec_capacity(
    StringValue(19),
    receive=[Indexed(31, 3, 2)],
    transform=[StringValue(8)],
    write=[TextCopies(19, 3, 2, copies=2, held=1), Digest(0, 0)],
  ).unwrap()
  let expected = @execution.preparation_storage_capacity(quote).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(declared),
    @execution.execution_capacity_retained_bytes(expected),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(declared),
    @execution.execution_capacity_execution_bytes(expected),
  )
  assert_true(codec_storage(held, receive=[Literal(1, 0, 1)]) is None)
  assert_true(
    codec_storage(held, write=[TextCopies(1, 2, 1, copies=1, held=2)]) is None,
  )
  assert_true(codec_storage(held, write=[Digest(-1, 2)]) is None)
}

///|
test "declared codec layouts keep overlapping text and wire storage and refuse invalid dimensions" {
  let retained : CodecLayout = Layout(
    [Records(1L, headers=2L, references=3L, words=1L)],
    [OwnedText(8L, copies=1L)],
  )
  let work = copies => {
    CodecLayout::Layout([Records(3L, headers=2L, references=1L, words=2L)], [
      OwnedWire(11L, copies~),
    ])
  }
  let once = codec_capacity(retained, transform=[work(1L)]).unwrap()
  let twice = codec_capacity(retained, transform=[work(2L)]).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(once),
    @execution.execution_capacity_retained_bytes(twice),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(once) + 11L,
    @execution.execution_capacity_execution_bytes(twice),
  )
  assert_true(codec_capacity(StringValue(-1)) is None)
  assert_true(
    codec_capacity(retained, transform=[IndexedChildren(copies=-1)]) is None,
  )
  assert_true(codec_capacity(retained, transform=[NormalizedText(-1)]) is None)
  assert_true(
    codec_capacity(retained, transform=[ObjectFields(-1, 1, emission_nodes=1)])
    is None,
  )
  assert_true(codec_capacity(retained, transform=[work(-1L)]) is None)
  assert_true(
    codec_capacity(retained, transform=[work(9223372036854775807L)]) is None,
  )
  assert_true(codec_capacity(retained, receive=[Literal(1, 0, 1)]) is None)
  assert_true(
    codec_capacity(retained, write=[TextCopies(1, 2, 1, copies=1, held=2)])
    is None,
  )
}

///|
test "a later codec can reuse the prior workspace without retaining its original" {
  let original = codec_capacity(Layout([], [OwnedWire(100L, copies=1L)]), transform=[
    Layout([], [OwnedWire(11L, copies=1L)]),
  ]).unwrap()
  let marked = codec_capacity(
    Layout([], [OwnedWire(5L, copies=1L)]),
    workspace_of=original,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(marked), 5L)
  assert_eq(@execution.execution_capacity_execution_bytes(marked), 16L)
}

///|
test "one document counts each emitted node once and retains each raw tree copy" {
  let quote = parts => {
    codec_capacity(Layout([], []), write=[DataJson(128, 3, parts~, backing=[])])
  }
  let single = quote([(3, 1)]).unwrap()
  let split = quote([(1, 1), (2, 1)]).unwrap()
  let copies = quote([(1, 1), (2, 2)]).unwrap()
  assert_eq(
    @execution.execution_capacity_execution_bytes(single),
    @execution.execution_capacity_execution_bytes(split),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(copies) >
    @execution.execution_capacity_execution_bytes(split),
  )
  assert_true(quote([(0, 1)]) is None)
  assert_true(quote([(1, 0)]) is None)
  assert_true(quote([(2147483647, 1), (1, 1)]) is None)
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
}

///|
test "observed input restricts parsing without shrinking a referenced catalog" {
  let limits : CatalogLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_fields: 2,
    max_name_units: 64,
  }
  let full = referenced_observation_inventory(limits, 4096, 10, 4).unwrap()
  let observed = referenced_observation_inventory(
    limits,
    4096,
    10,
    4,
    source_nodes=Some(6),
  ).unwrap()
  assert_true(full.retained == observed.retained)
  // The binding and resource names need six bytes per UTF-16 unit in the
  // worst case. The encoded response is independent of those names.
  assert_eq(observed.retained.owned_utf16_units, 4320L)
  assert_true(
    @execution.preparation_representation_cost(full.workspace).unwrap() >
    @execution.preparation_representation_cost(observed.workspace).unwrap(),
  )
  assert_true(
    referenced_observation_inventory(limits, 4096, 10, 4, source_nodes=Some(0))
    is None,
  )
  assert_true(
    referenced_observation_inventory({ ..limits, max_fields: 0, }, 4096, 10, 4)
    is None,
  )
}

///|
test "catalog emission refuses inconsistent resource and field counts" {
  let original : CatalogLimits = {
    max_bytes: 512,
    max_nodes: 32,
    max_depth: 8,
    max_fields: 4,
    max_name_units: 128,
  }
  let output : @source.ParseLimits = {
    max_input_bytes: 2048,
    max_nodes: 128,
    max_depth: 8,
  }
  let measure = counts => {
    referenced_catalog_capacity(
      [128, 128],
      [12, 12],
      0,
      64,
      [4, 8],
      5,
      4,
      8,
      original,
      512,
      output,
      phase=Declaration(counts),
    )
  }
  let complete = measure([2, 4]).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(complete) >
    @execution.execution_capacity_retained_bytes(complete),
  )
  for invalid in [[4], [4, 4, 1], [4, -1], [5, 2]] {
    assert_true(measure(invalid) is None)
  }
}

///|
test "nested JSON bounds include escaped backslashes and fixed quotes" {
  let (inner, outer) = nested_json_text_bounds(
    "{\"k\":\"\"}",
    "",
    "{\"body\":\"\"}",
    key_units=1U,
    value_characters=1U,
  )
  let text = ({ "k": "\u0001\u0002" } : Json).stringify()
  assert_eq(inner, text.length().to_int64())
  assert_eq(
    outer,
    ({ "body": Json(text) } : Json).stringify().length().to_int64(),
  )
}

///|
test "codec export includes both escaping and serialized text before narrowing" {
  let exact = codec_export_limits(
    3,
    1,
    fixed=[(1L, 1L)],
    serialized_units=2L,
    escaped_units=357913940L,
  ).unwrap()
  assert_eq(exact.max_input_bytes, 2147483647)
  assert_eq(exact.max_nodes, 3)
  assert_eq(exact.max_depth, 1)
  assert_true(
    codec_export_limits(
      3,
      1,
      fixed=[(2L, 1L)],
      serialized_units=2L,
      escaped_units=357913940L,
    )
    is None,
  )
  assert_true(
    codec_export_limits(3, 1, serialized_units=9223372036854775807L) is None,
  )
  assert_true(
    codec_export_limits(3, 1, serialized_units=5L, escaped_units=-1L) is None,
  )
}

///|
test "a live observation and its conditional request share each backing once" {
  let observation = codec_layout_storage(
    Layout([], [OwnedText(7L, copies=1L)]),
    transform=[Layout([], [OwnedWire(11L, copies=1L)])],
  ).unwrap()
  let combined = codec_layout_storage(
    Layout([], [OwnedWire(13L, copies=1L)]),
    transform=[Layout([], [OwnedText(17L, copies=2L)])],
    base=observation,
  ).unwrap()
  assert_eq(combined.retained.owned_utf16_units, 7L)
  assert_eq(combined.retained.owned_wire_bytes, 13L)
  assert_eq(combined.workspace.owned_utf16_units, 34L)
  assert_eq(combined.workspace.owned_wire_bytes, 11L)
  let large = Layout([], [OwnedText(9223372036854775807L, copies=1L)])
  assert_true(codec_layout_storage(large, base=observation) is None)
  assert_true(
    codec_layout_storage(
      Layout([], []),
      transform=[Layout([], [OwnedWire(9223372036854775807L, copies=1L)])],
      base=observation,
    )
    is None,
  )
}
