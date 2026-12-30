///|
test "key pair issuance shares the original deadline and exact signed byte limit" {
  let plan : InstalledHttpSourceKeyPair = {
    private_key_environment: "TEST_KEY",
    passphrase_environment: None,
    lifetime_seconds: 60L,
    unsigned: (digest, issued, expires, _) => {
      if digest == b"fp" && issued == 10L && expires == 70L {
        Some(b"*")
      } else {
        None
      }
    },
  }
  let calls = Ref(0)
  let issue = (limit, deadline) => {
    plan.issue(
      10999L,
      limit,
      () => Some(b"fp"),
      body => {
        calls.val += 1
        Some(body)
      },
      deadline~,
    )
  }
  assert_true(issue(4, None) is Ok((b"*.Kg", 70000L)))
  assert_true(issue(4, Some(12000L)) is Ok((b"*.Kg", 12000L)))
  assert_true(issue(3, None) is Err(KeyPairUnavailable))
  assert_true(issue(1, None) is Err(KeyPairUnavailable))
  assert_true(issue(4, Some(10999L)) is Err(KeyPairDeadline))
  assert_eq(calls.val, 3)
}
