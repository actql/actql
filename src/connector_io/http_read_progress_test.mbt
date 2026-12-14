///|
test "observed original HTTP completion forbids a replay or a late send" {
  let progress = @connector_io.HttpReadProgress::new()
  assert_true(progress.end(true, false) is NotStarted)
  assert_true(progress.open_original())
  assert_true(progress.claim_original())
  assert_false(progress.claim_original())
  progress.attempt()
  progress.receive(14)
  progress.decode(29)
  assert_true(progress.close_original())
  assert_false(progress.claim_original())
  assert_false(progress.open_original())
  assert_eq(progress.usage(), (1, 14L, 29L))
  assert_true(progress.end(true, false) is Unknown)
  assert_true(progress.end(true, true) is Stopped)
  progress.lose_response()
  assert_true(progress.end(true, true) is Unknown)
}

///|
test "unresolved original HTTP authorization is not a never-started statement" {
  let progress = @connector_io.HttpReadProgress::new()
  assert_true(progress.open_original())
  assert_false(progress.close_original())
  assert_false(progress.claim_original())
  assert_true(progress.end(true, false) is Unknown)
}

///|
test "original HTTP reads admit only their supported content encodings" {
  assert_true(@connector_io.http_read_coding("IdEnTiTy") is Some(Identity))
  assert_true(@connector_io.http_read_coding("GZip") is Some(Gzip))
  assert_true(@connector_io.http_read_coding("gzip, identity") is None)
}
