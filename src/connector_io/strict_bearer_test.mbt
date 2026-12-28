///|
test "strict Bearer distinguishes token padding from the file line ending" {
  let admit = (bytes : Bytes, from_file) => {
    @connector_io.strict_bearer_length(
      bytes,
      bytes.length(),
      (bytes, index) => bytes[index],
      from_file~,
    )
  }
  assert_eq(admit(b"Az09-._~+/==", false), Some(12))
  assert_eq(admit(b"Az09-._~+/==\n", true), Some(12))
  assert_eq(admit(b"Az09-._~+/==\n", false), None)
  for
    bytes in [
      b"", b"\n", b"=\n", b"A==A", b"A=A=", b"A B", b"A\r\n", b"A\n\n", b"A\nB",
      b"A\x00", b"\xc3\xa9",
    ] {
    assert_eq(admit(bytes, true), None)
    assert_eq(admit(bytes, false), None)
  }
}
