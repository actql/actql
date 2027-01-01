///|
test "Selected static explain enters the existing operational command scope only in Local mode" {
  let local_command = command().parse(argv=[
    "--mode", "local", "explain", "--program-file", "original.sql", "--format", "sql",
  ])
  assert_true(local_command_preparation_selected(local_command))
  assert_true(command_preparation_invocation.val is None)
  let remote = command().parse(argv=[
    "--mode", "remote", "explain", "--program-file", "original.sql", "--format",
    "sql",
  ])
  assert_false(local_command_preparation_selected(remote))
  prepare_native_command_invocation(remote)
  assert_true(command_preparation_invocation.val is None)
}

///|
async test "Explicit Local explain uses the original installation for both presentations" {
  for json_option in ["--json", "--explanation-json"] {
    let parsed = command().parse(argv=[
      "--mode", "local", "--config-file", "config.json", "--config-root", "/never-opened",
      "explain", "--format", "sql", "--program-file", "original.sql", json_option,
    ])
    assert_true(local_command_preparation_selected(parsed))
    let issue = try {
      ignore(execute_native_local(parsed))
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(issue, "ExplicitLocalConfigurationRequiresOriginalSupplier")
  }
}
