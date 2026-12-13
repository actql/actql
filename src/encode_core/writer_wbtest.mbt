///|
test "exact writer preserves text and emits a single structural document" {
  let w = writer(128, 10, 3)
  begin_object(w)
  key(w, "values")
  begin_array(w)
  string_value(w, "e\u0301\r\n😀\"\\")
  number_value(w, 1.0)
  bool_value(w, false)
  null_value(w)
  end_array(w)
  end_object(w)
  assert_eq(
    finish(w),
    "{\"values\":[\"e\u0301\\r\\n😀\\\"\\\\\",1,false,null]}",
  )
  let closed = try {
    ignore(finish(w))
    false
  } catch {
    ClosedWriter => true
    _ => false
  }
  assert_true(closed)
}

///|
test "text finalization reports usage from the same traversal" {
  let output = writer(100, 10, 4)
  begin_array(output)
  number_value(output, 1.0)
  begin_object(output)
  key(output, "x")
  string_value(output, "é")
  end_object(output)
  end_array(output)
  assert_eq(finish_text_usage(output), ("[1,{\"x\":\"é\"}]", 14, 4, 2))
}

///|
test "UTF8 and escaped bytes are bounded and failure poisons output" {
  for sample in [("😀", 6), ("é", 4), ("\n", 4), ("\u0001", 8), ("", 2)] {
    let (text, size) = sample
    let exact = writer(size, 1, 0)
    string_value(exact, text)
    ignore(finish(exact))
    let short = writer(size - 1, 1, 0)
    let failed = try {
      string_value(short, text)
      false
    } catch {
      OutputLimit => true
      _ => false
    }
    assert_true(failed)
    let closed = try {
      ignore(finish(short))
      false
    } catch {
      ClosedWriter => true
      _ => false
    }
    assert_true(closed)
  }
}

///|
test "structural misuse cannot expose partial JSON" {
  let missing = writer(100, 10, 2)
  begin_object(missing)
  key(missing, "a")
  let rejected = try {
    end_object(missing)
    false
  } catch {
    InvalidStructure => true
    _ => false
  }
  assert_true(rejected)
  let duplicate = writer(100, 10, 2)
  begin_object(duplicate)
  key(duplicate, "a")
  null_value(duplicate)
  let rejected = try {
    key(duplicate, "a")
    false
  } catch {
    InvalidStructure => true
    _ => false
  }
  assert_true(rejected)
  let incomplete = writer(100, 10, 2)
  begin_array(incomplete)
  let rejected = try {
    ignore(finish(incomplete))
    false
  } catch {
    InvalidStructure => true
    _ => false
  }
  assert_true(rejected)
  let second = writer(100, 10, 2)
  null_value(second)
  let rejected = try {
    null_value(second)
    false
  } catch {
    InvalidStructure => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "node depth and numeric validity apply before successful finish" {
  let nodes = writer(100, 1, 2)
  begin_array(nodes)
  let rejected = try {
    null_value(nodes)
    false
  } catch {
    OutputLimit => true
    _ => false
  }
  assert_true(rejected)
  let depth = writer(100, 10, 1)
  begin_array(depth)
  let rejected = try {
    begin_array(depth)
    false
  } catch {
    OutputLimit => true
    _ => false
  }
  assert_true(rejected)
  for value in [0.0 / 0.0, 1.0 / 0.0, -0.0] {
    let w = writer(100, 1, 0)
    let rejected = try {
      number_value(w, value)
      false
    } catch {
      InvalidNumber => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "small integer hashing and buffering preserve the canonical spelling and limits" {
  for
    value in [
      -1000000.0, -999999.0, -100001.0, -1000.0, -9.0, 0.0, 1.0, 9.0, 10.0, 100.0,
      1001.0, 100000.0, 999999.0, 1000000.0, 999999.5, 0.125,
    ] {
    let expected = value.to_string()
    let size = expected.length()
    let hash = "sha256:" + @sha256.text_hex(expected).unwrap()
    let stream = buffered_hashing_writer(size, 1, 1, size)
    number_value(stream, value)
    assert_eq(drain_hash_output(stream), expected)
    assert_eq("sha256:" + finish_hash(stream), hash)
    let identity = hashing_writer(size, 1, 1)
    number_value(identity, value)
    assert_eq("sha256:" + finish_hash(identity), hash)
    let measure = measuring_writer(size, 1, 1)
    number_value(measure, value)
    assert_eq(finish_measurement_usage(measure).0, size)
    if size > 1 {
      let narrow = buffered_hashing_writer(size, 1, 1, size - 1)
      let refused = try number_value(narrow, value) catch {
        OutputLimit => true
        _ => false
      } noraise {
        _ => false
      }
      assert_true(refused)
    }
  }
}

///|
test "decimal text is written as the same JSON number" {
  for
    text in [
      "0", "12", "-12", "12.50", "0.001", "-0.10", "123456789012345.000", "99999999999999999999999999999999999999",
    ] {
    let w = writer(100, 10, 2)
    decimal_number_value(w, text)
    assert_eq(finish(w), text)
  }
  for
    text in [
      "", "-", "+1", "01", "-0", "-0.00", "1.", ".5", "1e3", "1.2E3", "1,5", " 1",
      "NaN",
    ] {
    let w = writer(100, 10, 2)
    let refused = try decimal_number_value(w, text) catch {
      InvalidNumber => true
      _ => false
    } noraise {
      _ => false
    }
    assert_true(refused, msg=text)
  }
}
