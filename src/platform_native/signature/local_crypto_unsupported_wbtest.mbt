///|
test "unavailable injected crypto does not borrow either physical capability" {
  let mut calls = 0
  let result = bind_local_crypto({
    random: _ => {
      calls += 1
      Ok(b"")
    },
    equal_tag: (_, _) => {
      calls += 1
      Ok(true)
    },
    verify_ed25519: None,
    ed25519_public_key_raw32: None,
    generate_ed25519_private_pem: None,
    sign_original_ed25519: None,
    project_original_ed25519: None,
    private_cipher: None,
  })
  assert_true(result is Err(UnsupportedTarget))
  assert_eq(calls, 0)
}
