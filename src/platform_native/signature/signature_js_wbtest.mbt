///|
fn test_crypto_primitives(
  random : (Int32) -> Bytes?,
  compare : (Bytes, Bytes) -> Bool?,
) -> LocalCryptoPrimitives {
  {
    random: count => {
      match random(count) {
        Some(bytes) => Ok(bytes)
        None => Err(Verification("secure random generation failed"))
      }
    },
    equal_tag: (left, right) => {
      match compare(left, right) {
        Some(equal) => Ok(equal)
        None => Err(Verification("secure comparison failed"))
      }
    },
    verify_ed25519: None,
    ed25519_public_key_raw32: None,
    generate_ed25519_private_pem: None,
    sign_original_ed25519: None,
    project_original_ed25519: None,
    private_cipher: None,
  }
}

///|
#module("node:crypto")
extern "js" fn test_random_bytes(count : Int32) -> Bytes = "randomBytes"

///|
#module("node:crypto")
extern "js" fn test_timing_safe_equal(left : Bytes, right : Bytes) -> Bool = "timingSafeEqual"

///|
test "managed Host crypto uses the original primitives and authenticates exact bytes" {
  let library = bind_local_crypto(
    test_crypto_primitives(count => Some(test_random_bytes(count)), (
      left,
      right,
    ) => Some(test_timing_safe_equal(left, right))),
  ).unwrap()
  assert_eq(library.random_bytes(32).unwrap().length(), 32)
  assert_true(library.generate_ed25519_key_pair() is Err(UnsupportedTarget))
  assert_true(
    library.seal_private_evidence(
      Bytes::make(32, 0),
      "continuation_record",
      "sha256:" + "0".repeat(64),
      b"unavailable without the installed cipher",
    )
    is Err(UnsupportedTarget),
  )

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

///|
extern "js" fn test_verify_ed25519(
  pem : String,
  message : Bytes,
  signature : Bytes,
) -> Bool =
  #| (pem, message, signature) =>
  #|   process.getBuiltinModule('node:crypto').verify(null, message, pem, signature)

///|
test "managed Ed25519 verifies only the exact canonical signature and original public key" {
  // RFC 8032 section 7.1 test 1, also used by the Native verification test.
  let pem = "-----BEGIN PUBLIC KEY-----\n" +
    "MCowBQYDK2VwAyEA11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=\n" +
    "-----END PUBLIC KEY-----\n"
  let signature = "5VZDAMNgrHKQhuLMgG6CioSHfx645dl02HPgZSJJAVVfuIIVkKM7rMYeOXAc-" +
    "bRr0lv18FlbviRlUUFDjnoQCw"
  let raw = @base64.decode("11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=")
  let verified = Ref(0)
  let projected = Ref(0)
  let library = bind_local_crypto({
    random: _ => Err(UnsupportedTarget),
    equal_tag: (_, _) => Err(UnsupportedTarget),
    verify_ed25519: Some((key, message, bytes) => {
      verified.val += 1
      if key != pem {
        Err(InvalidPublicKey("public key decode failed"))
      } else {
        Ok(test_verify_ed25519(key, message, bytes))
      }
    }),
    ed25519_public_key_raw32: Some(key => {
      projected.val += 1
      if key != pem {
        Err(InvalidPublicKey("public key decode failed"))
      } else {
        Ok(raw)
      }
    }),
    generate_ed25519_private_pem: None,
    sign_original_ed25519: None,
    project_original_ed25519: None,
    private_cipher: None,
  }).unwrap()
  assert_eq(library.verify_ed25519(pem, b"", signature), Ok(true))
  assert_eq(library.verify_ed25519(pem, b"changed", signature), Ok(false))
  assert_true(
    library.verify_ed25519("wrong key", b"", signature)
    is Err(InvalidPublicKey(_)),
  )
  let noncanonical = signature[:85].to_owned() + "x"
  for invalid in [signature + "=", noncanonical, "+" + signature[1:].to_owned()] {
    assert_true(library.verify_ed25519(pem, b"", invalid) is Err(InvalidInput))
  }
  assert_true(
    library.verify_ed25519(pem, Bytes::make(1048577, b'0'), signature)
    is Err(InvalidInput),
  )
  assert_eq(verified.val, 3)

  assert_eq(library.ed25519_public_key_raw32(pem), Ok(raw))
  assert_true(
    library.ed25519_public_key_raw32("wrong key") is Err(InvalidPublicKey(_)),
  )
  assert_true(
    library.ed25519_public_key_raw32(pem + "\u{0}") is Err(InvalidInput),
  )
  assert_eq(projected.val, 2)
  library.close_checked().unwrap()
  assert_true(library.verify_ed25519(pem, b"", signature) is Err(InvalidInput))
  assert_true(library.ed25519_public_key_raw32(pem) is Err(InvalidInput))
  assert_eq(verified.val, 3)
  assert_eq(projected.val, 2)
}

///|
test "physical entropy and comparison failures never authenticate a tag" {
  let library = bind_local_crypto(
    test_crypto_primitives(_ => None, (_, _) => None),
  ).unwrap()
  assert_true(library.random_bytes(32) is Err(Verification(_)))
  let key = Bytes::make(32, 1)
  let tag = library.hmac_sha256(key, b"original").unwrap()
  assert_true(
    library.verify_hmac_sha256(key, b"original", tag) is Err(Verification(_)),
  )
  library.close_checked().unwrap()
}
