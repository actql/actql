///|
// Independent version-first vectors include control escaping and non-ASCII text.
test "installed Local execution context retains the version-first UTF-8 preimage" {
  for
    (scope, expected) in [
      (
        "sha256:" + "a".repeat(64),
        "sha256:07953ce07ccd85df1f66784cbe7a64a4d79de796a8287ab2921f17d10d35411d",
      ),
      (
        "sha256:" + "b".repeat(64),
        "sha256:cc222f47c8db8eac1fa87d36fc41f405be105128704a40c8bcc6ae36d0537dde",
      ),
      (
        "scope\"\n日本語", "sha256:21409ec9e507e1af73be22e601ccd9d8ed773932f21a736c6611aa178584ad15",
      ),
    ] {
    assert_eq(
      client_installed_local_execution_context_cid(scope, @sha.digest),
      expected,
    )
  }
}
