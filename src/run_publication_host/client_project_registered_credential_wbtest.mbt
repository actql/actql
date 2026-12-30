///|
test "a registered credential stays with the selected Task after another registration and equal wire are refused" {
  let wire =
    #|{"version":"actql-model-tasks/0.1","tasks":{"model-task:t":"original.json"},"providers":{"fixture":{"type":"fixture","api_key_env":"PROJECT_KEY"}},"default_provider":"fixture"}
  let registry = admit_client_project_model_registry(wire).unwrap()
  let task = selection_task("")
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  let credential = (registration, declaration) => {
    client_project_registered_model_credential(
      selected, registration, declaration, "fixture", "model", "PROJECT_KEY",
    )
  }
  let other = admit_client_project_model_registry(
    wire.replace(old="original.json", new="other.json"),
  ).unwrap()
  assert_eq(credential(other, task), None)
  assert_eq(
    credential(admit_client_project_model_registry(wire).unwrap(), task),
    None,
  )
  assert_eq(credential(registry, selection_task("")), None)
  assert_eq(credential(registry, task), Some(("fixture", "PROJECT_KEY")))
  assert_eq(
    client_project_registered_model_credential(
      selected, registry, task, "fixture", "model", "OTHER_KEY",
    ),
    None,
  )
}
