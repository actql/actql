///|
test "stored capture reservation uses measured shape and retains the unknown fallback" {
  let wire = "{\"data\":[" +
    "{\"x\":1},".repeat(2047) +
    "{\"x\":1}],\"metadata\":{\"list\":[{\"a\":0,\"b\":1,\"c\":2}]}}"
  let bytes = wire.length()
  let (measured, width) = preflight_stored_capture(wire, bytes, bytes, 64).unwrap()
  assert_eq(width, Some(3))
  assert_eq(measured.fields, 2054)
  let known = stored_capture_capacity(measured, width, bytes).unwrap()
  let unknown = stored_capture_capacity(measured, None, bytes).unwrap()
  // One field per object cannot cover the fields observed in this same wire.
  let understated = stored_capture_capacity(measured, Some(1), bytes).unwrap()
  assert_true(understated.estimate is None)
  assert_eq(understated.for_reservation(), unknown.for_reservation())
  assert_true(unknown.estimate is None)
  assert_eq(
    known.upper_bound.reference_slots,
    unknown.for_reservation().reference_slots,
  )
  let estimate = known.for_reservation()
  assert_true(estimate.reference_slots < known.upper_bound.reference_slots)
  assert_true(estimate.scalar_words < known.upper_bound.scalar_words)

  // The parser and complete canonical tree coexist during conversion. The
  // reservation must cover both live trees and the ancestor key maps.
  let parser = @source.json_shaped_construction_extent(
    bytes,
    measured.node_upper,
    measured.depth_upper,
    measured.fields + 1,
    measured.objects + measured.arrays,
    measured.objects,
    4,
    Int32::min(measured.node_upper, measured.quoted_tokens),
    normalize_keys=false,
  ).unwrap()
  let canonical = @json.source_conversion_construction_extent(
    measured.node_upper,
    measured.fields,
    measured.objects,
    measured.arrays,
    measured.depth_upper,
    0,
    largest_object_width=width,
  ).unwrap()
  let unshaped = @json.source_conversion_construction_extent(
    measured.node_upper,
    measured.fields,
    measured.objects,
    measured.arrays,
    measured.depth_upper,
    0,
  ).unwrap()
  assert_true(
    estimate.reference_slots <
    parser.reference_slots +
    unshaped.retained.reference_slots +
    unshaped.scratch.reference_slots,
  )
  assert_true(
    estimate.record_headers >=
    parser.record_headers +
    canonical.retained.record_headers +
    canonical.scratch.record_headers,
  )
  assert_true(
    estimate.reference_slots >=
    parser.reference_slots +
    canonical.retained.reference_slots +
    canonical.scratch.reference_slots,
  )
  assert_true(
    estimate.scalar_words >=
    parser.scalar_words +
    canonical.retained.scalar_words +
    canonical.scratch.scalar_words,
  )
}

///|
test "stored capture preflight ignores quoted punctuation and handles sibling widths" {
  let wire =
    #|{"a":{"x":1,"y":2},"b":["{\"z\":1}",{"a":0,"b":1,"c":2,"d":3}]}
  let (shape, width) = preflight_stored_capture(
    wire,
    wire.length(),
    wire.length(),
    64,
  ).unwrap()
  assert_eq(width, Some(4))
  assert_eq(shape.fields, 8)
  // Over-depth input retains the original limit refusal. A width frame is
  // never read beyond the storage funded for this preflight.
  assert_true(
    preflight_stored_capture(wire, wire.length(), wire.length(), 2) is None,
  )
}

///|
test "stored capture preflight bounds wide input by UTF-8 bytes and preserves narrower limits" {
  let wire = "{\"values\":[" + "1,".repeat(10000) + "1],\"label\":\"数値\"}"
  let bytes = @utf8.encode(wire).length()
  assert_true(bytes > wire.length())
  let (shape, width) = preflight_stored_capture(wire, bytes, bytes, 64).unwrap()
  assert_true(shape.node_upper > 10000)
  assert_eq(width, Some(2))
  assert_true(stored_capture_capacity(shape, width, bytes) is Some(_))
  assert_true(preflight_stored_capture(wire, bytes - 1, bytes, 64) is None)
  assert_true(preflight_stored_capture(wire, bytes, 10000, 64) is None)
  assert_true(preflight_stored_capture(wire, bytes, bytes, 1) is None)

  let malformed = wire.replace(old=",\"label\":", new=",\"label\"")
  let malformed_bytes = @utf8.encode(malformed).length()
  // Preflight budgets the parser. Only admission validates the JSON grammar.
  assert_true(
    admit_stored_publication_contract(
      "captured_run",
      "sha256:" + "0".repeat(64),
      malformed,
      malformed_bytes,
      bytes,
      64,
    )
    is Err(InvalidWire),
  )
}

///|
// Count the parsed nodes and direct Field collections independently of the
// lexical observation. Quoted tokens are decoded keys plus string leaves.
fn parsed_capture_shape(
  node : @source.Node,
) -> (Int32, Int32, Int32, Int32, Int32) {
  let mut fields = 0
  let mut objects = 0
  let mut largest = 0
  let mut quotes = 0
  let mut arrays = 0
  fn visit(node : @source.Node) -> Unit {
    match node.value {
      @source.Object(entries) => {
        objects += 1
        fields += entries.length()
        quotes += entries.length()
        largest = Int32::max(largest, entries.length())
        for entry in entries {
          visit(entry.value)
        }
      }
      @source.Array(items) => {
        arrays += 1
        for item in items {
          visit(item)
        }
      }
      @source.String(_) => quotes += 1
      _ => ()
    }
  }
  visit(node)
  (fields, objects, largest, quotes, arrays)
}

///|
test "stored capture preflight matches independently counted parsed containers and tokens" {
  for
    wire in [
      (
        #|{"":[],"quote\"":{"escaped\u003a":"{\"a\":[]}","more":"😀","x":null},"pair":[[3],{"foo":{},"bar":[]}]}
      ),
      (
        #|{"top":[{"a":1,"bb":2},{"c":0,"d":[{"e":"f","g":[true]}],"h":null}],"empty":{}}
      ),
      (
        #|{"a":[{},[],[["\\"]]]}
      ),
    ] {
    let bytes = @utf8.encode(wire)
    let (shape, width) = preflight_stored_capture(
      wire,
      bytes.length(),
      bytes.length(),
      64,
    ).unwrap()
    let node = @source.parse_json_bytes_preserving(bytes, {
      max_input_bytes: bytes.length(),
      max_nodes: shape.node_upper,
      max_depth: shape.depth_upper,
    }).unwrap()
    let (fields, objects, largest, quotes, arrays) = parsed_capture_shape(node)
    assert_eq(shape.fields, fields)
    assert_eq(shape.objects, objects)
    assert_eq(width, Some(largest))
    assert_eq(shape.quoted_tokens, quotes)
    assert_eq(shape.arrays, arrays)
  }
}
