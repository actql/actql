///|
test "comment binding preserves the original repository domains and NFC text without folding line endings" {
  let binding : CommentSiteBinding = {
    context_cid: "sha256:" + "a".repeat(64),
    origin: "https://api.github.test",
    repository_node_id: "R_original",
    repository_id: 9007199254740991L,
    owner: "cafe\u{301}",
    repo: "hello",
    site_key: "published",
    site_generation: 17L,
    namespace_id: "\u{e9}\r\n東京",
    environment: "prod",
    credential_authority_id: "authority",
    credential_key_id: "key",
  }
  assert_eq(
    comment_binding_cids(binding),
    Some(
      (
        "sha256:d7262d5af48aaa1cb07eb4ae60807a5e50c1975596967d1c9de44dd6c8e1b37e",
        "sha256:bcaaca2fc2d66cdc2893699b7bdf1175427c7dd29a8713e0b9fbeefd87b6b175",
      ),
    ),
  )
  assert_eq(
    comment_binding_cids({ ..binding, owner: "caf\u{e9}", }),
    comment_binding_cids(binding),
  )
}
