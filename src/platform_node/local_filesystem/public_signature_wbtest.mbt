///|
extern "js" fn generate_public_pem(type_ : String) -> String =
  #| type => process.getBuiltinModule('node:crypto').generateKeyPairSync(type)
  #|   .publicKey.export({ format: 'pem', type: 'spki' })

///|
test "Node Local issues a fresh Ed25519 pair from the current Library and its exact writer bytes" {
  let primitives = node_local_crypto()
  let calls = Ref(0)
  let library = @signature.bind_local_crypto({
    ..primitives,
    generate_ed25519_private_pem: Some(() => {
      calls.val += 1
      primitives.generate_ed25519_private_pem.unwrap()()
    }),
  }).unwrap()
  assert_eq(calls.val, 0)
  let (pem, public_key) = library.generate_ed25519_key_pair().unwrap()
  assert_eq(pem.length(), 119)
  assert_eq(public_key.length(), 113)
  let raw = library.ed25519_public_key_raw32(public_key).unwrap()
  let message = b"local-source-grant"
  let signed = sign_node_original_ed25519(pem, raw, message).unwrap()
  let signature = @base64.encode(signed, padding=false, url_safe=true)
  assert_eq(library.verify_ed25519(public_key, message, signature), Ok(true))
  let (_, other) = library.generate_ed25519_key_pair().unwrap()
  assert_true(other != public_key)
  assert_eq(library.verify_ed25519(other, message, signature), Ok(false))
  assert_true(library.sign_ed25519(pem, message) is Err(UnsupportedTarget))
  library.close_checked().unwrap()
  assert_true(library.generate_ed25519_key_pair() is Err(InvalidInput))
  assert_eq(calls.val, 2)
}

///|
test "Node Local refuses a missing projection before generation and malformed private material" {
  let calls = Ref(0)
  let primitives = {
    ..node_local_crypto(),
    generate_ed25519_private_pem: Some(() => {
      calls.val += 1
      Ok(Bytes::make(119, 0))
    }),
  }
  let incomplete = @signature.bind_local_crypto({
    ..primitives,
    project_original_ed25519: None,
  }).unwrap()
  assert_true(incomplete.generate_ed25519_key_pair() is Err(UnsupportedTarget))
  incomplete.close_checked().unwrap()
  assert_eq(calls.val, 0)
  let library = @signature.bind_local_crypto(primitives).unwrap()
  assert_true(library.generate_ed25519_key_pair() is Err(InvalidPrivateKey(_)))
  library.close_checked().unwrap()
  assert_eq(calls.val, 1)
}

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
  let expected = @base64.decode(signature, url_safe=true)
  let n = @utf8.encode(private_key)
  assert_eq(sign_node_original_ed25519(n, raw, b""), Ok(expected))
  assert_true(
    sign_node_original_ed25519(n, Bytes::make(32, 0), b"")
    is Err(InvalidPrivateKey(_)),
  )
  assert_true(
    sign_node_original_ed25519(@utf8.encode(public_key), raw, b"")
    is Err(InvalidPrivateKey(_)),
  )
  assert_true(
    library.verify_ed25519(other, b"", signature) is Err(UnsupportedKey(_)),
  )
  library.close_checked().unwrap()
}

///|
test "Node Local signs once from the restored private file and refuses its replacement" {
  let path = new_root()
  defer remove_root(path)
  let primitives = node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()
  let pem = @utf8.encode(
    "-----BEGIN PRIVATE KEY-----\n" +
    "MC4CAQAwBQYDK2VwBCIEIJ1hsZ3v/VpguoRK9JLsLMREScVpezJpGXA7rAMcrn9g\n" +
    "-----END PRIVATE KEY-----\n",
  )
  let raw = @base64.decode("11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=")
  let signature = "5VZDAMNgrHKQhuLMgG6CioSHfx645dl02HPgZSJJAVVfuIIVkKM7rMYeOXAc-" +
    "bRr0lv18FlbviRlUUFDjnoQCw"
  let file = path + "/signing.key"
  let install = () => {
    let descriptor = (primitives.create_exclusive)(file, 0o600U).unwrap()
    assert_eq(
      (primitives.write_at)(descriptor, 0L, pem, 0, pem.length()).unwrap(),
      pem.length(),
    )
    (primitives.close)(descriptor).unwrap()
  }
  install()
  let original = root
    .adopt_private_file_projection("signing.key")
    .unwrap()
    .export_original()
    .unwrap()
  let key = root.restore_private_file_projection(original).unwrap()
  let calls = Ref(0)
  let library = @signature.bind_local_crypto({
    ..node_local_crypto(),
    sign_original_ed25519: Some((bytes, public_key, message) => {
      calls.val += 1
      sign_node_original_ed25519(bytes, public_key, message)
    }),
  }).unwrap()
  // RFC 8032 tests 1 and 2 are independent public identities.
  let public_one = "-----BEGIN PUBLIC KEY-----\n" +
    "MCowBQYDK2VwAyEA11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=\n" +
    "-----END PUBLIC KEY-----\n"
  let public_two = "-----BEGIN PUBLIC KEY-----\n" +
    "MCowBQYDK2VwAyEAPUAXw+hDiVqStwqnTRt+vJyYLM8uxJaMwM1V8Sr0Zgw=\n" +
    "-----END PUBLIC KEY-----\n"
  let pending = Ref(0)
  let retain_pending = _ => pending.val += 1
  assert_eq(
    library.project_original_ed25519_public_spki(key, None, retain_pending),
    Ok(public_one),
  )
  assert_eq(
    library.project_original_ed25519_public_spki(
      key,
      Some(public_one),
      retain_pending,
    ),
    Ok(public_one),
  )
  assert_true(
    library.project_original_ed25519_public_spki(
      key,
      Some(public_two),
      retain_pending,
    )
    is Err(InvalidPrivateKey(_)),
  )
  assert_eq(calls.val, 0)
  let signed = library
    .prepare_original_key_signing_attempt(key, raw, b"")
    .unwrap()
  assert_true(signed.original_signature() is Err(Signing(_)))
  assert_eq(signed.sign_once(), Ok(signature))
  assert_eq(signed.original_signature(), Ok(signature))
  assert_true(signed.sign_once() is Err(Signing(_)))
  signed.close_checked().unwrap()
  assert_true(signed.original_signature() is Err(Signing(_)))

  let replaced = library
    .prepare_original_key_signing_attempt(key, raw, b"")
    .unwrap()
  (primitives.unlink)(file).unwrap()
  install()
  assert_true(
    library.project_original_ed25519_public_spki(key, None, retain_pending)
    is Err(Signing(_)),
  )
  assert_true(replaced.sign_once() is Err(Signing(_)))
  assert_true(replaced.primary_issue() is Some(Signing(_)))
  assert_true(replaced.sign_once() is Err(Signing(_)))
  assert_eq(pending.val, 0)
  assert_eq(calls.val, 1)
  assert_true(library.close_checked() is Err(CleanupPending))
  replaced.close_checked().unwrap()
  library.close_checked().unwrap()
}
