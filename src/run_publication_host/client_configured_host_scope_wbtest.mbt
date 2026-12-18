///|
test "configured Host scope preserves the original public policy identities" {
  let directory = "/private/tmp/phase2/scope/"
  let principal = "operator"
  let capacity = Some("sha256:" + "a".repeat(64))
  let lookup = Some("sha256:" + "b".repeat(64))
  assert_eq(
    client_configured_host_scope_cid(directory, principal, None, None),
    "sha256:0224dbdeb47901542c2e13cdb0a95a64b1f531e4c0f5932b9967971812140f63",
  )
  assert_eq(
    client_configured_host_scope_cid(directory, principal, capacity, None),
    "sha256:98a642470db923c521bfee09c6b23e0dba30c74ade2271c65f5d918ffe602b90",
  )
  assert_eq(
    client_configured_host_scope_cid(directory, principal, None, lookup),
    "sha256:a64f85145798cd04499d39582220bc2bd32376e7a5e0baf09cb4528f60477c88",
  )
  assert_eq(
    client_configured_host_scope_cid(directory, principal, capacity, lookup),
    "sha256:11e7040e442cbcac79a95bddf45cb8d3bfd325403e83d71bcdc830e08f853c8e",
  )
  assert_eq(
    client_configured_host_scope_cid(
      "/var/tmp/e\u{0301}/\"\\🌎", "operator\u{2028}JP", capacity, lookup,
    ),
    "sha256:b3acb3d5a8431bab9866ce20452c416a62dd7c2bbe6eb57d7b9240be472bee2b",
  )
  assert_eq(
    client_configured_host_scope_cid(
      "/tmp/back\u{0008}form\u{000c}feed\nreturn\rtab\tlow\u{001a}/",
      "op",
      None,
      None,
    ),
    "sha256:29e2342c09c9f0366de8f3d9764490833f39cce54f8e5a93371e79fb6c3c7a7f",
  )
}
