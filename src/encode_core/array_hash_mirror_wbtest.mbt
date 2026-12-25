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

///|
test "streaming mirror shares escaped Unicode and nested values" {
  let expected = "[{\"name\":[\"é😀\\n\",42]}]"
  let domain = "{\"sort\":\"relation\",\"value\":" + expected + "}"
  let physical = buffered_hashing_writer(
    @utf8.encode(expected).length(),
    5,
    3,
    128,
  )
  let logical = hashing_writer(@utf8.encode(domain).length(), 7, 4)
  begin_array(physical)
  begin_ordered_object(logical)
  ordered_key(logical, "sort")
  string_value(logical, "relation")
  ordered_key(logical, "value")
  begin_array(logical)
  start_streaming_array_hash_mirror(physical, logical)
  begin_ordered_object(physical)
  ordered_key(physical, "name")
  begin_array(physical)
  string_value(physical, "é😀\n")
  let head = drain_hash_output(physical)
  number_value(physical, 42.0)
  end_array(physical)
  end_object(physical)
  end_streaming_array_hash_mirror(physical)
  end_array(physical)
  end_array(logical)
  end_object(logical)
  assert_eq(head + drain_hash_output(physical), expected)
  assert_eq(
    finish_hash_metrics(physical),
    (@sha256.text_hex(expected).unwrap(), @utf8.encode(expected).length(), 5, 3),
  )
  assert_eq(
    finish_hash_metrics(logical),
    (@sha256.text_hex(domain).unwrap(), @utf8.encode(domain).length(), 7, 4),
  )
}

///|
test "streaming mirror checks logical bytes nodes and depth independently" {
  for dimension in 0..<3 {
    let physical = buffered_hashing_writer(100, 10, 4, 100)
    let logical = hashing_writer(
      if dimension == 0 {
        2
      } else {
        100
      },
      if dimension == 1 {
        1
      } else {
        10
      },
      if dimension == 2 {
        1
      } else {
        4
      },
    )
    begin_array(physical)
    begin_array(logical)
    start_streaming_array_hash_mirror(physical, logical)
    let refused = try {
      if dimension == 2 {
        begin_array(physical)
      } else {
        string_value(physical, "value")
      }
      false
    } catch {
      OutputLimit => true
      _ => false
    }
    assert_true(refused)
    cancel_writer(physical)
    cancel_writer(logical)
  }
}
