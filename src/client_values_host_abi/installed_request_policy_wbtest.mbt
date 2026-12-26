///|
extern "js" fn installed_request_policy_fixture(
  mode : String,
) -> InstalledLocalOptions =
  #| mode => ({mode:'local', installation: {verifyRequestValuePolicy: async (subject, options) => {
  #|   if (subject.origins.id.parameter !== 'identifier' || subject.request.id !== 7 ||
  #|       !('signal' in options)) throw new Error('foreign subject');
  #|   await Promise.resolve();
  #|   if (mode === 'reject') throw new Error('unavailable');
  #|   if (mode === 'invalid') return true;
  #|   if (mode === 'decline') return undefined;
  #|   return 'sha256:' + '2'.repeat(64);
  #| }}})

///|
async test "installed request verifier preserves checked contributors and distinguishes decline from failure" {
  let subject =
    #|{"origins":{"id":{"origin":"supplied","parameter":"identifier"}},"request":{"id":7}}
  for mode in ["answer", "decline", "reject", "invalid"] {
    guard client_admit_installed_local_options(
        installed_request_policy_fixture(mode),
      )
      is Ok({ verify_request: Some(callback), .. }) else {
      abort("missing verifier")
    }
    let result = installed_request_policy_answer(callback, subject, None)
    match mode {
      "answer" => assert_eq(result.unwrap(), Some("sha256:" + "2".repeat(64)))
      "decline" => assert_true(result is Ok(None))
      _ => assert_true(result is Err(_))
    }
  }
  assert_true(
    client_admit_installed_local_options(
      local_options_fixture(
        "{\"mode\":\"local\",\"installation\":{\"verifyRequestValuePolicy\":true}}",
      ),
    )
    is Err(_),
  )
}
