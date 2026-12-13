///|
test "HTTP reply classification is independent of the backend" {
  assert_true(@connector_io.http_response_fits_limit(4L, 4L))
  assert_false(@connector_io.http_response_fits_limit(5L, 4L))
  assert_true(
    @connector_io.decode_http_200_body(200, () => b"test"[:]) is Ok("test"),
  )
  let malformed = b"\xff"
  assert_true(
    @connector_io.decode_http_200_body(200, () => malformed[:])
    is Err(InvalidUtf8),
  )
  assert_true(
    @connector_io.decode_http_200_body(202, () => malformed[:])
    is Err(Rejected(202)),
  )
  assert_true(
    @connector_io.classify_http_completion(Interrupted, false) is Err(Cancelled),
  )
  assert_true(
    @connector_io.classify_http_completion(Expired, false)
    is Err(DeadlineExpired),
  )
  assert_true(
    @connector_io.classify_http_completion(Failed, false)
    is Err(TransportFailed),
  )
  assert_true(
    @connector_io.classify_http_completion(Failed, true)
    is Err(CapacityExceeded),
  )
  assert_true(@connector_io.classify_http_completion(Complete, false) is Ok(_))
  assert_true(@connector_io.http_transfer_sizes_are_complete(599, 4L, 3L, 4L))
  assert_false(@connector_io.http_transfer_sizes_are_complete(199, 4L, 3L, 4L))
  assert_false(@connector_io.http_transfer_sizes_are_complete(200, 4L, -1L, 4L))
  assert_false(@connector_io.http_transfer_sizes_are_complete(200, 4L, 3L, 3L))
}

///|
test "HTTP observed reads charge at most one byte beyond capacity" {
  assert_eq(@connector_io.http_response_next_read_size(0L, 9L, 4), 4)
  assert_eq(@connector_io.http_response_next_read_size(8L, 9L, 4), 2)
  assert_eq(@connector_io.http_response_next_read_size(9L, 9L, 4), 1)
  assert_eq(@connector_io.http_response_next_read_size(10L, 9L, 4), 0)
}

///|
test "credential HTTP accepts exact success and declared partial responses" {
  assert_true(
    @connector_io.accepted_credential_http_status(true, () => 200.0, false),
  )
  assert_false(
    @connector_io.accepted_credential_http_status(true, () => 201.0, false),
  )
  assert_false(
    @connector_io.accepted_credential_http_status(true, () => 206.0, false),
  )
  assert_true(
    @connector_io.accepted_credential_http_status(true, () => 206.0, true),
  )
  assert_false(
    @connector_io.accepted_credential_http_status(true, () => 404.0, true),
  )
  assert_false(
    @connector_io.accepted_credential_http_status(
      false,
      () => abort("a refused credential must not read status"),
      true,
    ),
  )
}
