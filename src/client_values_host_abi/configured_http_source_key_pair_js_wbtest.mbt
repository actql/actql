///|
extern "js" fn installed_http_js_key_pair_absent(
  plan : JsInstalledSourceKeyPair,
) -> Bool = "plan => plan === undefined"

///|
extern "js" fn installed_http_js_key_pair_shape(
  plan : JsInstalledSourceKeyPair,
  expected_password : String,
) -> Bool =
  #| (plan, expected) => {
  #|   const issue = limit => plan.issue(new Uint8Array([1]),10000,80000,limit,body => new Uint8Array([body[0]]));
  #|   const result = issue(4);
  #|   return plan.privateKeyEnvironment === 'TEST_KEY' && (plan.passphraseEnvironment ?? '') === expected &&
  #|     result?.expiresAt === 70000 && result.bytes[0] === 42 && issue(3) === undefined;
  #| }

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
      if digest == b"\x01" && issued == 10L && expires == 70L && bound > 0 {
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
