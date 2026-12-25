///|
test "comment binding preserves the original provider write boundary" {
  assert_eq(
    comment_boundary_cid(
      "https://api.github.test", "R_original", 9007199254740991L,
    ),
    Some(
      "sha256:bcaaca2fc2d66cdc2893699b7bdf1175427c7dd29a8713e0b9fbeefd87b6b175",
    ),
  )
}

///|
test "comment provider binding normalizes its own identifiers" {
  let context = "sha256:" + "a".repeat(64)
  let binding = owner => {
    let (fields, boundary) = installed_comment_provider_binding(
      context, "https://api.github.test", "R_original", 9007199254740991L, owner,
      "hello",
    ).unwrap()
    assert_false(fields.contains("credentialAuthorityId"))
    assert_false(fields.contains("credentialKeyId"))
    (
      @installed_effect.installed_http_effect_value_cid(Json::object(fields)),
      boundary,
    )
  }
  assert_eq(binding("cafe\u{301}"), binding("caf\u{e9}"))
}
