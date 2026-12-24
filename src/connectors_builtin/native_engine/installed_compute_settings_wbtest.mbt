///|
fn registered_rate_test_cursor(wire : String) -> @decode.Cursor raise {
  @decode.admit_raw_json(
    @json.parse(wire),
    {
      start_byte: 0,
      end_byte: wire.length(),
      start_line: 1,
      start_column: 1,
      end_line: 1,
      end_column: wire.length() + 1,
      source_path: "<registered-engine-rates>",
    },
    {
      max_nodes: 512,
      max_depth: 8,
      max_string_bytes: 128,
      max_total_string_bytes: 4096,
    },
  ).unwrap()
}

///|
test "registered engine retains seventeen rates with original slot and coefficient rules" {
  let profile = "{\"work_slots\":[0],\"fixed_ms\":1}"
  let wire = "[" + Array::make(17, profile).join(",") + "]"
  let rates = source_rates(registered_rate_test_cursor(wire))
  assert_eq(rates.length(), 17)
  for rate in rates {
    assert_eq(rate.work_slots, [0])
    assert_eq(rate.fixed_ms, Some(1L))
    assert_eq(rate.per_row_ms, None)
  }
  for slots in ["[8]", "[0,0]"] {
    let wire = "[{\"work_slots\":" + slots + "}]"
    let cursor = registered_rate_test_cursor(wire)
    let result = Ok(source_rates(cursor)) catch { issue => Err(issue) }
    assert_true(result is Err(InvalidInstallation))
  }
}

///|
test "registered engine keeps the complete estimate inventory" {
  let profile =
    #|{"local_rates":[],"native_rates":[],"native_capacity":{"transfer_bytes":0,"retained_bytes":0,"execution_bytes":0}}
  let wire = "[" + Array::make(33, profile).join(",") + "]"
  assert_eq(
    source_dispatch_estimates(registered_rate_test_cursor(wire)).length(),
    33,
  )
}
