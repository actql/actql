///|
test "public approve and reject require one exact checkpoint ID and no Run alias" {
  for operation in ["approve", "reject"] {
    let parsed = command().parse(argv=[operation, "checkpoint-original"])
    let (actual, child) = parsed.subcommand.unwrap()
    assert_eq(actual, operation)
    assert_eq(required(child, "checkpoint-id"), "checkpoint-original")
    assert_true(optional(child, "ref") is None)
    assert_true(local_product_operation(operation))
    for
      argv in [
        [operation],
        [operation, "one", "two"],
        [operation, "--run-id", "run-original"],
      ] {
      let refused = try {
        ignore(command().parse(argv~))
        false
      } catch {
        _ => true
      }
      assert_true(refused)
    }
    let named = command().parse(argv=[
      operation, "checkpoint-original", "--signer", "reviewer",
    ])
    assert_eq(optional(named.subcommand.unwrap().1, "signer"), Some("reviewer"))
  }
}

///|
test "public Checkpoint flags select only original inspection before resolution supply" {
  for operation in ["approve", "reject"] {
    let parsed = command().parse(argv=[
      "--mode", "local", operation, "checkpoint-original", "--signer", "reviewer",
      "--json",
    ])
    let child = parsed.subcommand.unwrap().1
    assert_true(child.flags.get("json").unwrap_or(false))
    assert_eq(optional(child, "signer"), Some("reviewer"))
    assert_true(local_checkpoint_action_selected(parsed, operation))
    assert_true(local_command_preparation_selected(parsed))
    assert_true(
      local_command_preparation_operation_selected(parsed, operation, false),
    )
    assert_false(
      local_command_preparation_operation_selected(parsed, "status", false),
    )
  }
  let waited = command().parse(argv=[
    "--mode", "local", "approve", "checkpoint-original", "--wait", "--json",
  ])
  assert_true(waited.subcommand.unwrap().1.flags.get("wait").unwrap_or(false))
  assert_true(local_checkpoint_action_selected(waited, "approve"))
  assert_false(local_checkpoint_action_selected(waited, "reject"))
  let refused = try {
    ignore(command().parse(argv=["reject", "checkpoint-original", "--wait"]))
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}

///|
test "configured Checkpoint decisions reach the selected Project operator root" {
  for operation in ["approve", "reject"] {
    let configured = [
      "--mode", "local", "--config-root", "relative-operator", "--config-file", "operator.json",
    ]
    for
      (selection, expected) in [
        (
          [],
          if operation == "approve" {
            "LocalConfigurationRootUntrusted"
          } else {
            "LocalOperationUnavailable"
          },
        ),
        (["--config", "actql.config.json"], "LocalConfigurationRootUntrusted"),
        (
          ["--config", "actql.config.json", "--state-dir", "/other/host"],
          "ConflictingLocalInstallationSelection",
        ),
      ] {
      let args = configured.copy()
      args.append(selection)
      args.append([operation, "checkpoint-original"])
      let selected = command().parse(argv=args)
      let issue = try {
        ignore(execute_native_local(selected))
        ""
      } catch {
        ClientStop(message) => message
      }
      assert_eq(issue, expected)
    }
  }
}

///|
test "only exact explicit operator flags route a Project-free File checkpoint approval" {
  let approved = command().parse(argv=[
    "--mode", "local", "--config-root", "/operator", "--config-file", "operator.json",
    "approve", "original-checkpoint", "--wait",
  ])
  assert_true(
    local_adopted_file_checkpoint_approval_selected(approved, "approve"),
  )
  assert_false(
    local_adopted_file_checkpoint_approval_selected(approved, "reject"),
  )
  assert_false(local_project_explicit_operator_selected(approved))
  for
    args in [
      [
        "--mode", "remote", "--config-root", "/operator", "--config-file", "operator.json",
      ],
      ["--mode", "local", "--config-file", "operator.json"],
      ["--mode", "local", "--config-root", "/operator"],
      [
        "--mode", "local", "--config-root", "/operator", "--config-file", "operator.json",
        "--config", "actql.config.json",
      ],
    ] {
    args.append(["approve", "original-checkpoint"])
    let selected = command().parse(argv=args)
    assert_false(
      local_adopted_file_checkpoint_approval_selected(selected, "approve"),
    )
  }
}
