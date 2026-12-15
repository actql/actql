///|
fn measurement_fixture(w : Writer) -> Unit raise EncodeFailure {
  begin_object(w)
  key(w, "é😀")
  begin_array(w)
  string_value(w, "e\u0301\r\n\u0000\"\\😀")
  number_value(w, 1.0e-11)
  null_value(w)
  bool_value(w, true)
  end_array(w)
  end_object(w)
}

///|
test "measurement usage retains exact nodes and embedded peak depth" {
  let text = writer(1000, 20, 5)
  measurement_fixture(text)
  let document = finish_document(text)
  let out = measuring_writer(1000, 20, 5)
  begin_array(out)
  emit_document(out, document)
  emit_document(out, document)
  end_array(out)
  assert_eq(
    finish_measurement_usage(out),
    (document_bytes(document) * 2 + 3, 13, 3),
  )
  try finish_measurement_usage(out) catch {
    ClosedWriter => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
  let wrong = writer(4, 1, 0)
  null_value(wrong)
  try finish_measurement_usage(wrong) catch {
    InvalidStructure => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
  try finish(wrong) catch {
    ClosedWriter => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
}

///|
test "measurement shares exact emitted byte node depth admission" {
  let emitted = writer(10000, 100, 8)
  measurement_fixture(emitted)
  let document = finish_document(emitted)
  let size = document_bytes(document)
  for cap in [size - 1, size, size + 1] {
    for nodes in [1, 5, 6, 100] {
      for depth in [0, 1, 2, 8] {
        let rendered = try {
          let w = writer(cap, nodes, depth)
          measurement_fixture(w)
          Some(document_bytes(finish_document(w)))
        } catch {
          _ => None
        }
        let measured = try {
          let w = measuring_writer(cap, nodes, depth)
          measurement_fixture(w)
          Some(finish_measurement(w))
        } catch {
          _ => None
        }
        assert_eq(measured, rendered)
      }
    }
  }
  let measured = measuring_writer(size, 100, 8)
  emit_document(measured, document)
  assert_eq(finish_measurement(measured), size)
  assert_true(measured.output is MeasureOutput)
}

///|
test "measured small integers use the emitted decimal length and byte limit" {
  for
    value in [
      -1000000.0, -999999.0, -100000.0, -10000.0, -1000.0, -100.0, -10.0, -9.0, -1.25,
      -0.25, 0.0, 9.0, 10.0, 100.0, 1000.0, 10000.0, 100000.0, 999999.0, 1000000.0,
    ] {
    let emitted = writer(32, 1, 0)
    number_value(emitted, value)
    let bytes = finish(emitted).length()
    if value >= -999999.0 &&
      value <= 999999.0 &&
      value.to_int().to_double() == value {
      assert_eq(canonical_small_integer_byte_count(value), Some(bytes))
    } else {
      assert_eq(canonical_small_integer_byte_count(value), None)
    }
    let exact = measuring_writer(bytes, 1, 0)
    number_value(exact, value)
    assert_eq(finish_measurement_usage(exact), (bytes, 1, 0))
    let short = measuring_writer(bytes - 1, 1, 0)
    try number_value(short, value) catch {
      OutputLimit => assert_true(short.is_closed())
      _ => abort("unexpected measurement error")
    } noraise {
      _ => abort("measured value exceeded its byte limit")
    }
  }
  assert_eq(canonical_small_integer_byte_count(-0.0), None)
}

///|
test "measurement cannot forge encoded text and is single-use" {
  let measured = measuring_writer(16, 10, 4)
  null_value(measured)
  try finish_document(measured) catch {
    InvalidStructure => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
  try finish_measurement(measured) catch {
    ClosedWriter => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
  let complete = measuring_writer(4, 1, 0)
  null_value(complete)
  assert_eq(finish_measurement(complete), 4)
  try finish_measurement(complete) catch {
    ClosedWriter => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
}

///|
fn measurement_invalid_case(measured : Bool, case_ : Int32) -> String {
  try {
    let w = if measured {
      measuring_writer(1000, 100, 8)
    } else {
      writer(1000, 100, 8)
    }
    match case_ {
      0 => ()
      1 => begin_array(w)
      2 => {
        begin_object(w)
        key(w, "missing")
      }
      3 => {
        begin_object(w)
        key(w, "same")
        null_value(w)
        key(w, "same")
      }
      4 => number_value(w, -0.0)
      5 => number_value(w, 0.0 / 0.0)
      6 => number_value(w, 1.0 / 0.0)
      7 => string_value(w, "😀".unsafe_substring(start=0, end=1))
      8 => {
        null_value(w)
        null_value(w)
      }
      _ => {
        begin_array(w)
        end_object(w)
      }
    }
    if measured {
      ignore(finish_measurement(w))
    } else {
      ignore(finish(w))
    }
    "accepted"
  } catch {
    InvalidStructure => "structure"
    InvalidUnicode => "unicode"
    InvalidNumber => "number"
    OutputLimit => "limit"
    ClosedWriter => "closed"
  }
}

///|
test "measurement rejects the same malformed emissions as text output" {
  for case_ = 0; case_ < 10; case_ = case_ + 1 {
    let baseline = measurement_invalid_case(false, case_)
    assert_true(baseline != "accepted")
    assert_eq(measurement_invalid_case(true, case_), baseline)
  }
  let text = writer(4, 1, 0)
  null_value(text)
  try finish_measurement(text) catch {
    InvalidStructure => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
  try finish(text) catch {
    ClosedWriter => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
}

///|
test "subtree measurement composes exact parent punctuation nodes and depth" {
  let child = writer(1000, 20, 5)
  measurement_fixture(child)
  let document = finish_document(child)
  let child_measure = measuring_writer(1000, 20, 5)
  measurement_fixture(child_measure)
  let measurement = finish_measurement_usage(child_measure)
  let total = document_bytes(document) * 2 + 13
  for bytes in [total - 1, total, total + 1] {
    for nodes in [13, 14, 15] {
      for depth in [3, 4, 5] {
        let actual = try {
          let out = writer(bytes, nodes, depth)
          begin_object(out)
          key(out, "items")
          begin_array(out)
          emit_document(out, document)
          emit_document(out, document)
          end_array(out)
          end_object(out)
          Some(document_bytes(finish_document(out)))
        } catch {
          _ => None
        }
        let composed = try {
          let out = measuring_writer(bytes, nodes, depth)
          begin_object(out)
          key(out, "items")
          begin_array(out)
          emit_measurement(out, measurement)
          emit_measurement(out, measurement)
          end_array(out)
          end_object(out)
          Some(finish_measurement_usage(out))
        } catch {
          _ => None
        }
        if bytes >= total && nodes >= 14 && depth >= 4 {
          assert_eq(actual, Some(total))
          assert_eq(composed, Some((total, 14, 4)))
        } else {
          assert_eq(actual, None)
          assert_eq(composed, None)
        }
      }
    }
  }
}

///|
test "subtree measurement cannot become encoded text hash or comparison evidence" {
  let outputs = [
    writer(100, 10, 5),
    hashing_writer(100, 10, 5),
    comparing_writer("null", 100, 10, 5),
    buffered_writer(100, 10, 5, 100),
    buffered_hashing_writer(100, 10, 5, 100),
  ]
  for out in outputs {
    try emit_measurement(out, (4, 1, 0)) catch {
      InvalidStructure => ()
      _ => assert_true(false)
    } noraise {
      _ => assert_true(false)
    }
    try null_value(out) catch {
      ClosedWriter => ()
      _ => assert_true(false)
    } noraise {
      _ => assert_true(false)
    }
  }
  for invalid in [(0, 1, 0), (1, 0, 0), (1, 1, -1), (1, 1, 2)] {
    let out = measuring_writer(100, 10, 5)
    try emit_measurement(out, invalid) catch {
      InvalidStructure => ()
      _ => assert_true(false)
    } noraise {
      _ => assert_true(false)
    }
  }
  let object = measuring_writer(100, 10, 5)
  begin_object(object)
  try emit_measurement(object, (4, 1, 0)) catch {
    InvalidStructure => ()
    _ => assert_true(false)
  } noraise {
    _ => assert_true(false)
  }
}

///|
test "row measurement limits decoded text including a Unicode key and escaped value" {
  // The key takes two UTF-8 bytes; emoji and newline take four and one.
  for (text_limit, expected) in [(7, Some((15, 2, 7))), (6, None)] {
    let measured = try {
      let row = measuring_row_writer(15, 2, 1, text_limit)
      begin_ordered_object(row)
      ordered_key(row, "é")
      string_value(row, "😀\n")
      end_object(row)
      Some(finish_row_measurement_usage(row))
    } catch {
      OutputLimit => None
      issue => raise issue
    }
    assert_eq(measured, expected)
  }
}

///|
test "ordered row scratch restores limits and key state after success refusal and cancellation" {
  let scratch = ordered_row_measurer(15, 2, 1, 7)
  let row = begin_ordered_row_measurement(scratch)
  ordered_key(row, "é")
  string_value(row, "😀\n")
  assert_eq(finish_ordered_row_measurement(scratch), (15, 2, 7))
  let partial = begin_ordered_row_measurement(scratch)
  ordered_key(partial, "z")
  try begin_ordered_row_measurement(scratch) catch {
    InvalidStructure => ()
    issue => raise issue
  } noraise {
    _ => assert_true(false)
  }
  cancel_ordered_row_measurement(scratch)
  let refused = begin_ordered_row_measurement(scratch)
  ordered_key(refused, "a")
  try string_value(refused, "1234567") catch {
    OutputLimit => ()
    issue => raise issue
  } noraise {
    _ => assert_true(false)
  }
  cancel_ordered_row_measurement(scratch)
  let again = begin_ordered_row_measurement(scratch)
  ordered_key(again, "a")
  null_value(again)
  assert_eq(finish_ordered_row_measurement(scratch), (10, 2, 1))
}
