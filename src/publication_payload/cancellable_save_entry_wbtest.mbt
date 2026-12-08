///|
test "cancellable save entry retains the original attempt and exact Run binding" {
  let attempt = "sha256:" + "a".repeat(64)
  let binding = "original Run"
  let body = cancellable_save_entry_body(attempt, binding).unwrap()
  assert_eq(body, @utf8.encode(attempt + "\noriginal Run"))
  assert_eq(cancellable_save_entry_attempt(body, binding), Some(attempt))
  assert_eq(cancellable_save_entry_attempt(body, "foreign Run"), None)
  assert_eq(cancellable_save_entry_body(attempt, "embedded\nline"), None)
  assert_eq(cancellable_save_entry_body(attempt, "a".repeat(4097)), None)
  assert_eq(
    cancellable_save_entry_body(attempt, "a".repeat(4096)).unwrap().length(),
    4168,
  )
  assert_eq(cancellable_save_entry_body("foreign", binding), None)
}
