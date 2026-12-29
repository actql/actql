///|
test "Node returns the same SHA-256 bytes for one-shot and split input" {
  let expected = b"\xba\x78\x16\xbf\x8f\x01\xcf\xea\x41\x41\x40\xde\x5d\xae\x22\x23\xb0\x03\x61\xa3\x96\x17\x7a\x9c\xb4\x10\xff\x61\xf2\x00\x15\xad"
  assert_eq(@unkeyed_crypto.sha256(b"abc"), expected)
  let hasher = @unkeyed_crypto.sha256_hasher()
  hasher.update(b"a")
  hasher.update(b"")
  hasher.update(b"bc")
  assert_eq(hasher.finish(), expected)
}
