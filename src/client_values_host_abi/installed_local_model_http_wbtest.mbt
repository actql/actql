///|
test "adopted Model funds the original public and credential headers together" {
  let public_headers = [("x", "青")]
  let credential = ("y", "Bearer a")
  assert_true(installed_model_http_headers_fit(public_headers, credential, 13))
  assert_false(installed_model_http_headers_fit(public_headers, credential, 12))
  assert_true(
    installed_model_http_headers_fit(Array::make(31, ("x", "")), credential, 40),
  )
  assert_false(
    installed_model_http_headers_fit(Array::make(32, ("x", "")), credential, 41),
  )
}

///|
test "adopted Model reads and returns the original credential at the file boundary" {
  let ports = @filesystem_memory.new_filesystem(effective_user=42U, read_effective_account=_ => {
    0
  }).unwrap()
  (ports.mkdir)("/credentials", 0o700U).unwrap()
  let root = @local_filesystem.open_root_in_current_read_context_with_custody(
    "/credentials",
    128,
    private_root=true,
    primitives=ports,
  ).unwrap()
  let accepted = Bytes::makei(4096, index => {
    if index == 4095 {
      b'\n'
    } else {
      b'A'
    }
  })
  let overlong = Bytes::makei(4097, index => {
    if index == 4096 {
      b'\n'
    } else {
      b'A'
    }
  })
  for
    (name, body) in [
      ("exact", accepted),
      ("oversized", overlong),
      ("extra-lf", b"token\n\n"),
      ("embedded-padding", b"tok=en\n"),
    ] {
    let descriptor = (ports.create_exclusive)("/credentials/" + name, 0o600U).unwrap()
    assert_eq(
      (ports.write_at)(descriptor, 0L, body, 0, body.length()).unwrap(),
      body.length(),
    )
    (ports.close)(descriptor).unwrap()
    let projection = root.adopt_private_file_projection(name).unwrap()
    let reader = projection.open_reader_with_custody().unwrap()
    let admitted = read_installed_model_credential(projection, reader)
    reader.close().unwrap()
    assert_true(reader.next(1) is Err(ReaderClosed))
    match name {
      "exact" => assert_eq(admitted.unwrap().length(), 4095)
      "oversized" => assert_true(admitted is Err(CapacityExceeded))
      _ => assert_true(admitted is Err(Read(_)))
    }
  }
  root.close().unwrap()
}
