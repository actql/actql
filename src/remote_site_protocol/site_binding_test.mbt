///|
test "Site journal binding changes with generation and runtime authority" {
  let revision_a = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let revision_b = "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let first = @site.create_site("site-a", 1, revision_a, 1, 1, 1024L, 1024L).unwrap()
  let journal = @remote_site_protocol.create_site_dispatch_journal(
    first, "actql-remote-site/0.1",
  ).unwrap()
  let original = @remote_site_protocol.site_dispatch_binding_json(journal).unwrap()
  assert_eq(
    original,
    "{\"protocol_version\":\"actql-remote-site/0.1\"," +
    "\"runtime_revision\":\"" +
    revision_a +
    "\",\"site_generation\":1,\"site_key\":\"site-a\"," +
    "\"version\":\"actql-remote-site-binding/0.1\"}",
  )
  let replacement = @site.create_site(
    "site-a", 2, revision_b, 1, 1, 1024L, 1024L,
  ).unwrap()
  let restart = @remote_site_protocol.prepare_site_generation_restart(
    journal, replacement,
  ).unwrap()
  let restarted = @remote_site_protocol.site_restart_next_binding_json(restart).unwrap()
  assert_eq(
    restarted,
    "{\"protocol_version\":\"actql-remote-site/0.1\"," +
    "\"runtime_revision\":\"" +
    revision_b +
    "\",\"site_generation\":2,\"site_key\":\"site-a\"," +
    "\"version\":\"actql-remote-site-binding/0.1\"}",
  )
  let first = @remote_site_protocol.admit_site_journal_binding_json(original).unwrap()
  let current = @remote_site_protocol.admit_site_journal_binding_json(restarted).unwrap()
  assert_eq(first.site_generation, 1)
  assert_eq(current.site_generation, 2)
  assert_eq(current.site_key, first.site_key)
  assert_eq(current.runtime_revision, revision_b)
  assert_true(
    @remote_site_protocol.admit_site_journal_binding_json(
      restarted.replace_all(old="binding/0.1", new="binding/0.2"),
    )
    is Err(InvalidJournal),
  )
}
