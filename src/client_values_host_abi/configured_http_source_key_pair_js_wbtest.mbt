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
  #|   if (plan.privateKeyEnvironment !== 'TEST_KEY' || (plan.passphraseEnvironment ?? '') !== expected) return false;
  #|   let calls = 0;
  #|   const issue = (limit, deadline = 80000) => plan.issue(new Uint8Array([1]), 10999, deadline, limit, body => {
  #|     calls++;
  #|     return new Uint8Array([body[0]]);
  #|   });
  #|   const result = issue(4);
  #|   if (result?.kind !== 'acquired' || result.expiresAt !== 70000 ||
  #|       !(result.bytes instanceof Uint8Array) || result.bytes.join(',') !== '42,46,75,103') return false;
  #|   if (issue(4, 12000)?.expiresAt !== 12000 || issue(3) !== undefined ||
  #|       issue(1) !== undefined || issue(4, NaN) !== undefined) return false;
  #|   try { issue(4, 10999); } catch (error) {
  #|     return error instanceof TypeError && error.message === 'SourceCredentialExpired' && calls === 3;
  #|   }
  #|   return false;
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
