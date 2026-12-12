///|
test "charged writer prefix remains observable after original typed refusal without output authority" {
  let out = hashing_writer(1, 10, 10)
  begin_array(out)
  let failed = try {
    null_value(out)
    false
  } catch {
    OutputLimit => true
    _ => false
  }
  assert_true(failed)
  assert_true(out.is_closed())
  assert_eq(observed_writer_usage(out), (1, 2, 1))
  let again = observed_writer_usage(out)
  assert_eq(again, (1, 2, 1))
  let finalized = try {
    let _ = finish_hash_usage(out)
    false
  } catch {
    _ => true
  }
  assert_true(finalized)
  assert_true(out.is_closed())
  assert_eq(observed_writer_usage(out), again)
  cancel_writer(out)
  assert_eq(
    observed_writer_byte_refusal(out),
    Some({ requested: 4, available: 0, limit: 1, }),
  )
  let bounded_nodes = hashing_writer(64, 1, 8)
  begin_array(bounded_nodes)
  let refused = try {
    null_value(bounded_nodes)
    false
  } catch {
    OutputLimit => true
    _ => false
  }
  assert_true(refused)
  assert_true(observed_writer_byte_refusal(bounded_nodes) is None)
}

///|
test "integer measurement retains the refused byte request and available budget" {
  let out = measuring_writer(3, 8, 4)
  begin_array(out)
  let refused = try {
    number_value(out, -999999.0)
    false
  } catch {
    OutputLimit => true
    _ => false
  }
  assert_true(refused)
  assert_eq(observed_writer_usage(out), (1, 2, 1))
  assert_eq(
    observed_writer_byte_refusal(out),
    Some({ requested: 7, available: 2, limit: 3, }),
  )
}
