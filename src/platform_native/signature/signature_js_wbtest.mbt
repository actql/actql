///|
#module("node:crypto")
extern "js" fn test_random_bytes(count : Int32) -> Bytes = "randomBytes"

///|
#module("node:crypto")
extern "js" fn test_timing_safe_equal(left : Bytes, right : Bytes) -> Bool = "timingSafeEqual"

///|
test "managed Host crypto uses the original primitives and authenticates exact bytes" {
  let library = bind_local_crypto({
    random: count => Ok(test_random_bytes(count)),
    equal_tag: (left, right) => Ok(test_timing_safe_equal(left, right)),
  }).unwrap()
  assert_eq(library.random_bytes(32).unwrap().length(), 32)

  let key = Bytes::make(20, b'\x0b')
  let tag = library.hmac_sha256(key, b"Hi There").unwrap()
  assert_eq(
    @sha.hex_bytes(tag),
    "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7",
  )
  assert_true(library.verify_hmac_sha256(key, b"Hi There", tag).unwrap())
  assert_false(library.verify_hmac_sha256(key, b"changed", tag).unwrap())

  let hash = library.sha256_hasher().unwrap()
  hash.update(b"abc").unwrap()
  assert_true(library.close_checked() is Err(CleanupPending))
  assert_eq(hash.finish_hex().unwrap(), @sha.hex(b"abc"))
  library.close_checked().unwrap()
  assert_true(library.random_bytes(32) is Err(InvalidInput))
}
