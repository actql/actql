///|
test "selected HTTP Source CA has to preserve its bounded ASCII PEM bytes" {
  let pem = b"-----BEGIN CERTIFICATE-----\r\nQQ==\n-----END CERTIFICATE-----\n"
  assert_true(admit_http_source_ca(pem))
  assert_false(admit_http_source_ca(b""))
  assert_false(admit_http_source_ca(b"-----BEGIN CERTIFICATE-----\nQQ=="))
  assert_false(
    admit_http_source_ca(
      b"-----BEGIN CERTIFICATE-----\n\x00\n-----END CERTIFICATE-----",
    ),
  )
  assert_false(
    admit_http_source_ca(
      b"-----BEGIN CERTIFICATE-----\n\xff\n-----END CERTIFICATE-----",
    ),
  )
}
