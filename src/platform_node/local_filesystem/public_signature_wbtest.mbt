///|
extern "js" fn generate_public_pem(type_ : String) -> String =
  #| type => process.getBuiltinModule('node:crypto').generateKeyPairSync(type)
  #|   .publicKey.export({ format: 'pem', type: 'spki' })

///|
test "Node Local verifies and projects the persisted Ed25519 public identity" {
  let library = @signature.bind_local_crypto(node_local_crypto()).unwrap()
  // RFC 8032 section 7.1 test 1.
  let public_key = "-----BEGIN PUBLIC KEY-----\n" +
    "MCowBQYDK2VwAyEA11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=\n" +
    "-----END PUBLIC KEY-----\n"
  let signature = "5VZDAMNgrHKQhuLMgG6CioSHfx645dl02HPgZSJJAVVfuIIVkKM7rMYeOXAc-" +
    "bRr0lv18FlbviRlUUFDjnoQCw"
  let raw = b"\xd7\x5a\x98\x01\x82\xb1\x0a\xb7\xd5\x4b\xfe\xd3\xc9\x64\x07\x3a\x0e\xe1\x72\xf3\xda\xa6\x23\x25\xaf\x02\x1a\x68\xf7\x07\x51\x1a"
  assert_eq(library.verify_ed25519(public_key, b"", signature), Ok(true))
  assert_eq(
    library.verify_ed25519(public_key, b"changed", signature),
    Ok(false),
  )
  assert_eq(library.ed25519_public_key_raw32(public_key), Ok(raw))
  // The private RFC test vector must not be treated as a public registration.
  let private_key = "-----BEGIN PRIVATE KEY-----\n" +
    "MC4CAQAwBQYDK2VwBCIEIJ1hsZ3v/VpguoRK9JLsLMREScVpezJpGXA7rAMcrn9g\n" +
    "-----END PRIVATE KEY-----\n"
  assert_true(
    library.verify_ed25519(private_key, b"", signature)
    is Err(InvalidPublicKey(_)),
  )
  assert_true(
    library.ed25519_public_key_raw32(private_key) is Err(InvalidPublicKey(_)),
  )
  let mislabeled = private_key.replace_all(old="PRIVATE KEY", new="PUBLIC KEY")
  assert_true(
    library.ed25519_public_key_raw32(mislabeled) is Err(InvalidPublicKey(_)),
  )
  let other = generate_public_pem("x25519")
  assert_true(library.ed25519_public_key_raw32(other) is Err(UnsupportedKey(_)))
  assert_true(
    library.verify_ed25519(other, b"", signature) is Err(UnsupportedKey(_)),
  )
  library.close_checked().unwrap()
}
