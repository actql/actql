///|
extern "js" fn installed_http_js_key_pair_absent(
  plan : JsInstalledSourceKeyPair,
) -> Bool = "plan => plan === undefined"

///|
extern "js" fn installed_http_js_key_pair_shape(
  plan : JsInstalledSourceKeyPair,
  expected_password : String,
) -> Bool =
  #| (plan, expected) => plan.privateKeyEnvironment === 'TEST_KEY' &&
  #|   (plan.passphraseEnvironment ?? '') === expected &&
  #|   plan.lifetimeSeconds === 60 &&
  #|   plan.unsigned(new Uint8Array([1]), 10, 70, 2)?.[0] === 42 &&
  #|   plan.unsigned(new Uint8Array([1]), 10, 70, 0) === undefined

///|
test "the HTTP Source key pair port receives a native JS value or undefined" {
  assert_true(
    installed_http_js_key_pair_absent(js_installed_source_key_pair(None)),
  )
  let original : @client.InstalledHttpSourceKeyPair = {
    private_key_environment: "TEST_KEY",
    passphrase_environment: None,
    lifetime_seconds: 60L,
    unsigned: (digest, issued, expires, bound) => {
      if digest == b"\x01" && issued == 10L && expires == 70L && bound == 2 {
        Some(b"*")
      } else {
        None
      }
    },
  }
  assert_true(
    installed_http_js_key_pair_shape(
      js_installed_source_key_pair(Some(original)),
      "",
    ),
  )
  assert_true(
    installed_http_js_key_pair_shape(
      js_installed_source_key_pair(
        Some({ ..original, passphrase_environment: Some("TEST_PASS"), }),
      ),
      "TEST_PASS",
    ),
  )
}
