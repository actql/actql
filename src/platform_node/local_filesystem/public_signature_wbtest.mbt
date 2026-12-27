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
  let crypto = node_local_crypto()
  let library = @signature.bind_local_crypto({
    ..crypto,
    sign_original_ed25519: Some((bytes, public_key, message) => {
      calls.val += 1
      crypto.sign_original_ed25519.unwrap()(bytes, public_key, message)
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
