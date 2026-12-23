///|
test "installed Chat mode retains the default and explicit provider modes" {
  for mode in ["anthropic-messages", "gemini-generate-content"] {
    assert_eq(
      client_program_normalize_installed_chat_mode(Some(mode)),
      Some(mode),
    )
  }
  assert_eq(
    client_program_normalize_installed_chat_mode(None),
    Some("chat-completions"),
  )
  assert_eq(client_program_normalize_installed_chat_mode(Some("")), None)
}
