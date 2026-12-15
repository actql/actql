///|
test "mirror hashes shared UTF-8 batches with each original framing" {
  for shape in 0..<3 {
    let physical = buffered_hashing_writer(100, 10, 4, 100)
    let logical = hashing_writer(128, 12, 5)
    begin_array(physical)
    begin_ordered_object(logical)
    ordered_key(logical, "sort")
    string_value(logical, "relation")
    ordered_key(logical, "value")
    begin_array(logical)
    let mirror = start_array_hash_mirror(physical, logical)
    let parts : Array[String] = []
    if shape != 0 {
      let text = "é😀\n"
      string_value(physical, text)
      if shape == 2 {
        let part = drain_array_hash_mirror(mirror)
        parts.push(part)
        assert_eq(mirror.take_payload(), Some(@utf8.encode(part)))
        assert_eq(mirror.take_payload(), None)
      }
      number_value(physical, 42.0)
    }
    end_array(physical)
    let part = drain_array_hash_mirror(mirror)
    parts.push(part)
    assert_eq(mirror.take_payload(), Some(@utf8.encode(part)))
    end_array(logical)
    end_object(logical)
    let expected = if shape == 0 { "[]" } else { "[\"é😀\\n\",42]" }
    let domain = "{\"sort\":\"relation\",\"value\":" + expected + "}"
    assert_eq(parts.join(""), expected)
    assert_eq(finish_hash(physical), @sha256.text_hex(expected).unwrap())
    assert_eq(finish_hash(logical), @sha256.text_hex(domain).unwrap())
  }
}

///|
test "borrowed physical hashing cannot be drained outside its mirror" {
  let physical = buffered_hashing_writer(100, 10, 4, 100)
  let logical = hashing_writer(128, 12, 5)
  begin_array(physical)
  begin_array(logical)
  let mirror = start_array_hash_mirror(physical, logical)
  string_value(physical, "private")
  let refused = try {
    drain_hash_output(physical) |> ignore
    false
  } catch {
    InvalidStructure => true
    _ => false
  }
  assert_true(refused)
  assert_true(physical.is_closed())
  assert_eq(mirror.take_payload(), None)
}
