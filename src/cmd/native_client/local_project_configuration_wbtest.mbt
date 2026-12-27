///|
test "project selection consumes the Common metadata relative to its selected file" {
  let matches = command().parse(argv=[
    "--mode", "local", "--config", "actql.config.json", "connect",
  ])
  let selected = local_project_select_loaded(
    matches, "/projects/example", "{\"version\":\"actql-config/0.1\"}",
  )
  assert_eq(selected.state_directory, "/projects/example/.actql")
  assert_eq(selected.profile, None)
  local_project_require_execution_bindings(selected, "connect")
  let selected = local_project_select_loaded(
    matches, "/projects/example", "{\"version\":\"actql-config/0.1\",\"state_dir\":\"../shared/.actql\"}",
  )
  assert_eq(selected.state_directory, "/projects/shared/.actql")
  assert_eq(
    local_project_absolute_path("/", "./project/./actql.config.json"),
    "/project/actql.config.json",
  )
}

///|
test "project command flags override metadata while legacy installation selection stays explicit" {
  let matches = command().parse(argv=[
    "--mode", "local", "--config", "actql.config.json", "--state-dir", "/other/.actql",
    "--profile", "selected", "connect",
  ])
  let selected = local_project_select_loaded(
    matches, "/projects/example", "{\"version\":\"actql-config/0.1\",\"state_dir\":\"./unused\",\"profile\":\"mock\"}",
  )
  assert_eq(selected.state_directory, "/other/.actql")
  assert_eq(selected.profile, Some("selected"))
  let legacy = command().parse(argv=["--mode", "local", "connect"])
  assert_true(local_project_discovery_selected(legacy))
  let explicit_legacy = command().parse(argv=[
    "--mode", "local", "--config-file", "legacy.json", "connect",
  ])
  assert_false(local_project_discovery_selected(explicit_legacy))
  assert_true(local_project_read(explicit_legacy) is Ok(None))
  assert_eq(
    local_product_selected_location(None, Some("/home/user")).directory_name,
    ".actql-local",
  )
}

///|
test "project paths and Host fields cannot fall back into a legacy installation" {
  for
    path in [
      "",
      "../../outside",
      "./nul\u{0000}",
      "bad\\file",
      "/",
      "x".repeat(4097),
    ] {
    let rejected = try {
      ignore(local_project_absolute_path("/project", path))
      false
    } catch {
      ClientStop(reason) => reason == "InvalidProjectConfigurationPath"
    }
    assert_true(rejected)
  }
  let matches = command().parse(argv=["--mode", "local", "connect"])
  for
    wire in [
      "{\"version\":\"actql-config/0.1\",\"native\":{}}", "{\"version\":\"actql-config/0.1\",\"signers\":{}}",
      "{\"version\":\"actql-config/0.1\",\"state_dir\":null}",
    ] {
    let rejected = try {
      ignore(local_project_select_loaded(matches, "/project", wire))
      false
    } catch {
      ClientStop(reason) => reason == "InvalidProjectConfiguration"
    }
    assert_true(rejected)
  }
}

///|
test "project selection refuses Remote or conflicting legacy options before file IO" {
  for
    (argv, expected) in [
      (
        ["--mode", "remote", "--config", "never-open.json", "connect"],
        "Local project configuration is unavailable in Remote mode",
      ),
      (
        [
          "--mode", "local", "--config", "never-open.json", "--config-file", "legacy.json",
          "connect",
        ],
        "ConflictingLocalProjectSelection",
      ),
      (
        [
          "--mode", "local", "--config", "never-open.json", "--config-root", "/legacy",
          "connect",
        ],
        "ConflictingLocalProjectSelection",
      ),
      (
        [
          "--mode", "local", "--config-root", "/legacy", "--profile", "mock", "connect",
        ],
        "ProjectConfigurationRequired",
      ),
    ] {
    let parsed = command().parse(argv~)
    let rejected = try {
      ignore(local_project_read(parsed))
      false
    } catch {
      ClientStop(reason) => reason == expected
    }
    assert_true(rejected)
  }
}

///|
test "explicit Project Model task and protected operator selectors keep their state selection independent" {
  let matches = command().parse(argv=[
    "--mode", "local", "--config", "actql.config.json", "--config-root", "/operator",
    "--config-file", "operator.json", "check", "program.json",
  ])
  assert_true(local_project_requires_read(matches))
  let selected = local_project_select_loaded(
    matches, "/project", "{\"version\":\"actql-config/0.1\",\"state_dir\":\"./host\",\"model_tasks\":\"models.json\"}",
  )
  assert_eq(selected.state_directory, "/project/host")
  assert_true(local_project_explicit_operator_selected(matches))
  // State selection stays an original Project comparison beside the operator
  // bytes. It cannot replace the command's explicitly selected original.
  assert_eq(optional(matches, "state-dir"), None)
  assert_eq(required(matches, "config-root"), "/operator")
  assert_eq(required(matches, "config-file"), "operator.json")
}

///|
test "uninstalled project bindings cannot silently run live or fabricate a mock Run" {
  let matches = command().parse(argv=["--mode", "local", "connect"])
  for
    field in [
      "\"profile\":\"mock\"", "\"model_tasks\":\"tasks.json\"", "\"lock\":\"lock.json\"",
      "\"mock\":{\"catalog\":\"catalog.json\"}", "\"mock\":{\"data\":\"data.json\"}",
      "\"mock\":{\"answers\":{\"task\":\"answers.yaml\"}}",
    ] {
    let project = local_project_select_loaded(
      matches,
      "/project",
      "{\"version\":\"actql-config/0.1\"," + field + "}",
    )
    for
      operation in ["check", "explain", "run", "aql", "start", "new-submission"] {
      let rejected = try {
        local_project_require_execution_bindings(project, operation)
        false
      } catch {
        ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
      }
      assert_true(rejected)
    }
    // These operations do not require prepared execution bindings. Saved
    // operations restore the original Run policy under current authorization.
    for
      operation in [
        "adopt", "connect", "status", "read", "cancel", "lookup-submission",
      ] {
      local_project_require_execution_bindings(project, operation)
    }
  }
}

///|
test "project file read retains the existing bounded Reader failure carrier" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap_or_else(() => {
      fail("mandatory fresh project configuration fixture missing")
    },
  )
  let matches = command().parse(argv=[
    "--mode",
    "local",
    "--config",
    root + "/actql.config.json",
    "connect",
  ])
  let selected = local_project_read(matches).unwrap().unwrap()
  assert_eq(selected.state_directory, root + "/.actql")
  let missing = command().parse(argv=[
    "--mode",
    "local",
    "--config",
    root + "/missing.json",
    "connect",
  ])
  let failure = match local_project_read(missing) {
    Err(original) => original
    Ok(_) => {
      fail("missing project input admitted")
      return
    }
  }
  assert_true(failure.issue() is @files.Missing)
  failure.retry_cleanup().unwrap()
  assert_true(failure.issue() is @files.Missing)
}

///|
test "project discovery selects the nearest file and resolves paths beside that file" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap_or_else(() => {
      fail("mandatory fresh project configuration fixture missing")
    },
  )
  let matches = command().parse(argv=["--mode", "local", "connect"])
  let parent = local_project_read_from(matches, root + "/parent/child")
    .unwrap()
    .unwrap()
  assert_eq(parent.state_directory, root + "/parent/.parent-state")
  let nearest = local_project_read_from(matches, root + "/nearer/child")
    .unwrap()
    .unwrap()
  assert_eq(nearest.state_directory, root + "/nearer/.nearer-state")
  let overridden = command().parse(argv=[
    "--mode",
    "local",
    "--state-dir",
    root + "/.explicit-state",
    "--profile",
    "mock",
    "connect",
  ])
  let selected = local_project_read_from(overridden, root + "/nearer/child")
    .unwrap()
    .unwrap()
  assert_eq(selected.state_directory, root + "/.explicit-state")
  assert_eq(selected.profile, Some("mock"))
}

///|
test "project discovery cannot rescue malformed nearer metadata with a valid parent" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap_or_else(() => {
      fail("mandatory fresh project configuration fixture missing")
    },
  )
  let matches = command().parse(argv=["--mode", "local", "connect"])
  let rejected = try {
    ignore(local_project_read_from(matches, root + "/malformed/child"))
    false
  } catch {
    ClientStop(reason) => reason == "InvalidProjectConfiguration"
  }
  assert_true(rejected)
}

///|
test "project discovery preserves physical refusal instead of trying another ancestor" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap_or_else(() => {
      fail("mandatory fresh project configuration fixture missing")
    },
  )
  let matches = command().parse(argv=["--mode", "local", "connect"])
  for name in ["symlink", "oversize", "invalid-utf8", "directory"] {
    let original = match
      local_project_read_from(matches, root + "/" + name + "/child") {
      Err(original) => original
      Ok(_) => {
        fail("invalid nearest project input fell back")
        return
      }
    }
    match name {
      "oversize" => assert_true(original.issue() is @files.CapacityExceeded)
      "invalid-utf8" => assert_true(original.issue() is @files.InvalidUtf8)
      _ => assert_true(original.issue() is @files.Filesystem(_))
    }
    original.retry_cleanup().unwrap()
  }
}

///|
test "project ancestor traversal terminates at root and Remote never discovers a Local project" {
  assert_eq(@local_host.native_local_project_parent("/"), None)
  assert_eq(@local_host.native_local_project_parent("/project"), Some("/"))
  assert_eq(
    @local_host.native_local_project_parent("/project/child"),
    Some("/project"),
  )
  let remote = command().parse(argv=["--mode", "remote", "connect"])
  assert_false(local_project_discovery_selected(remote))
  assert_true(local_project_read_from(remote, "/never-opened") is Ok(None))
  let legacy_root = command().parse(argv=[
    "--mode", "local", "--config-root", "/legacy", "connect",
  ])
  assert_false(local_project_discovery_selected(legacy_root))
  assert_true(local_project_read_from(legacy_root, "/never-opened") is Ok(None))
}

///|
test "default mode selects Local only after the existing nearest project reader completes" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap()
  let matches = command().parse(argv=["connect"])
  assert_true(local_project_default_local_candidate(matches))
  assert_true(matches.sources.get("mode") is Some(@argparse.Default))
  let selected = local_project_read_from(matches, root + "/nearer/child").unwrap()
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
  local_project_apply_selection(matches, selected)
  assert_eq(required(matches, "mode"), "local")
  assert_eq(
    optional(matches, "state-dir"),
    Some(root + "/nearer/.nearer-state"),
  )
  local_project_apply_selection(matches, selected)
  assert_eq(required(matches, "mode"), "local")
}

///|
test "explicit project metadata uses the same default route without repairing an absent selected file" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap()
  let matches = command().parse(argv=[
    "--config",
    root + "/actql.config.json",
    "connect",
  ])
  let selected = local_project_read(matches).unwrap()
  assert_eq(required(matches, "mode"), "remote")
  local_project_apply_selection(matches, selected)
  assert_eq(required(matches, "mode"), "local")
  let missing = command().parse(argv=[
    "--config",
    root + "/missing.json",
    "connect",
  ])
  guard local_project_read(missing) is Err(original) else {
    fail("missing explicit metadata unexpectedly selected a Host")
  }
  assert_true(original.issue() is @files.Missing)
  original.retry_cleanup().unwrap()
  assert_eq(required(missing, "mode"), "remote")
  assert_eq(optional(missing, "state-dir"), None)
}

///|
test "missing metadata is not an implicit Local adoption or installation selection" {
  let matches = command().parse(argv=["connect"])
  local_project_apply_selection(matches, None)
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
}

///|
test "an explicit Remote route never discovers an existing Local project" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap()
  let matches = command().parse(argv=["--mode", "remote", "connect"])
  assert_false(local_project_default_local_candidate(matches))
  assert_true(
    local_project_read_from(matches, root + "/nearer/child") is Ok(None),
  )
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
}

///|
test "Remote connection and legacy configuration selectors do not become Local through a project file" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap()
  for
    name in [
      "endpoint", "connection-root", "connection-file", "token-root", "token-file",
      "http-library", "ca", "cert", "key", "config-root", "config-file",
    ] {
    let matches = command().parse(argv=[
      "--" + name,
      "original-selection",
      "connect",
    ])
    assert_false(local_project_default_local_candidate(matches))
    assert_true(
      local_project_read_from(matches, root + "/nearer/child") is Ok(None),
    )
    assert_eq(required(matches, "mode"), "remote")
    assert_eq(optional(matches, "state-dir"), None)
  }
}

///|
test "malformed or physically refused default project reads cannot switch mode or fall back" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap()
  let malformed = command().parse(argv=["connect"])
  let rejected = try {
    ignore(local_project_read_from(malformed, root + "/malformed/child"))
    false
  } catch {
    ClientStop(reason) => reason == "InvalidProjectConfiguration"
  }
  assert_true(rejected)
  assert_eq(required(malformed, "mode"), "remote")
  for name in ["symlink", "oversize", "invalid-utf8", "directory"] {
    let matches = command().parse(argv=["connect"])
    guard local_project_read_from(matches, root + "/" + name + "/child")
      is Err(original) else {
      fail("invalid nearest metadata fell back")
    }
    original.retry_cleanup().unwrap()
    assert_eq(required(matches, "mode"), "remote")
    assert_eq(optional(matches, "state-dir"), None)
  }
}

///|
test "a project profile selects no mock execution or runtime permission in default mode" {
  let matches = command().parse(argv=["check", "never-read.aql"])
  let project = local_project_select_loaded(
    matches, "/project", "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\"}",
  )
  let rejected = try {
    local_project_apply_selection(matches, Some(project))
    false
  } catch {
    ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
  }
  assert_true(rejected)
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
}

///|
test "a conflicting Remote connection never interprets an explicit project as permission to change Hosts" {
  let matches = command().parse(argv=[
    "--endpoint", "https://remote.example.invalid", "--config", "/never-opened/config.json",
    "connect",
  ])
  let rejected = try {
    ignore(local_project_read(matches))
    false
  } catch {
    ClientStop(reason) =>
      reason == "Local project configuration is unavailable in Remote mode"
  }
  assert_true(rejected)
  assert_eq(required(matches, "mode"), "remote")
}

///|
fn project_bindings_fixture(
  directory : String,
  configuration : String,
) -> LocalProjectConfiguration raise {
  local_project_select_loaded(
    command().parse(argv=["check", "never-read.aql"]),
    @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap() +
    "/" +
    directory,
    configuration,
  )
}

///|
test "explicit operator File Effect selection uses cold write declarations without Model input" {
  let configuration =
    #|{"version":"actql-config/0.1","profile":"mock","connectors":"./connectors.json","model_tasks":"../plain/model-tasks.json","mock":{"catalog":"./mock/catalog.json","data":"./mock/data.json","answers":{}}}
  for
    (operation, command_args) in [
      ("check", ["check", "file.aql"]),
      ("run", ["run", "file.aql"]),
      ("approve", ["approve", "original-checkpoint"]),
      ("reject", ["reject", "original-checkpoint"]),
      ("status", ["status", "--run-id", "original-run"]),
    ] {
    let args = [
      "--mode", "local", "--config", "actql.config.json", "--config-root", "/operator",
      "--config-file", "operator.json",
    ]
    args.append(command_args)
    let matches = command().parse(argv=args)
    assert_true(local_project_explicit_operator_selected(matches))
    let cold = operation == "approve" || operation == "reject"
    let project = project_bindings_fixture(
      if cold {
        "deal-review-approval"
      } else {
        "deal-review"
      },
      configuration,
    )
    assert_eq(
      project.selects_operator_file_effect(operation),
      operation == "status",
    )
    let selected = local_project_read_execution_bindings(
        Some(project),
        operation,
      )
      .unwrap()
      .unwrap()
    if selected.mock_declarations is Some(original) {
      defer original.retire()
      original.prepare_source_declarations().unwrap()
      assert_eq(original._retained_registry is Some(_), !cold)
      assert_true(selected.selects_operator_file_effect(operation))
      if cold {
        local_project_apply_selection(matches, Some(selected))
        assert_eq(optional(matches, "state-dir"), None)
        assert_eq(optional(matches, "config-file"), Some("operator.json"))
      }
    } else {
      assert_eq(operation, "status")
      assert_true(selected.selects_operator_file_effect(operation))
    }
  }
}

///|
test "explicit operator File Effect selection requires a retained read-side File" {
  let configuration =
    #|{"version":"actql-config/0.1","profile":"mock","connectors":"./connectors.json","model_tasks":"./model-tasks.json","mock":{"catalog":"./mock/catalog.json","data":"./mock/data.json","answers":{}}}
  for
    (directory, has_read_side) in [
      ("typed-file-effect", true),
      ("write-only-file-effect", false),
    ] {
    for operation in ["check", "run"] {
      let matches = command().parse(argv=[
        "--mode", "local", "--config", "actql.config.json", "--config-root", "/operator",
        "--config-file", "operator.json", operation, "file.aql",
      ])
      assert_true(local_project_explicit_operator_selected(matches))
      let project = project_bindings_fixture(directory, configuration)
      let selected = local_project_read_execution_bindings(
          Some(project),
          operation,
        )
        .unwrap()
        .unwrap()
      let original = selected.mock_declarations.unwrap()
      defer original.retire()
      assert_false(selected.selects_operator_file_effect(operation))
      original.prepare_source_declarations().unwrap()
      assert_eq(original._retained_registry.unwrap().task_count(), 0)
      assert_true(
        original.sources.all(source => source._retained_files.is_empty()),
      )
      assert_true(
        original.sources.any(source => {
          source._retained_rows.any(row => row.view.resource == "Opportunity") &&
          source._retained_writes.any(write => {
            write.mapping.resource == "Opportunity"
          })
        }),
      )
      assert_eq(
        original.sources.any(source => {
          source._retained_rows.any(row => row.view.resource == "files")
        }),
        has_read_side,
      )
      assert_eq(selected.selects_operator_file_effect(operation), has_read_side)
    }
  }
}

///|
test "plain project execution leaves Source selection to the adopted Store" {
  let project = project_bindings_fixture(
    "plain", "{\"version\":\"actql-config/0.1\",\"connectors\":\"connectors.json\",\"model_tasks\":\"model-tasks.json\"}",
  )
  assert_true(project.source_free_bindings is None)
  let selected = local_project_read_execution_bindings(Some(project), "check")
    .unwrap()
    .unwrap()
  let facts = selected.source_free_bindings.unwrap()
  assert_false(facts.has_connectors_file())
  assert_true(facts.has_model_tasks_file())
  assert_eq(selected.state_directory, project.state_directory)
  let matches = command().parse(argv=["check", "never-read.aql"])
  assert_eq(required(matches, "mode"), "remote")
  local_project_apply_selection(matches, Some(selected))
  assert_eq(required(matches, "mode"), "local")
  assert_eq(optional(matches, "config-file"), None)
  assert_eq(optional(matches, "config-root"), Some("."))
}

///|
test "project declaration paths use the selected project directory rather than process cwd" {
  let project = project_bindings_fixture(
    "plain", "{\"version\":\"actql-config/0.1\",\"connectors\":\"./nested/../connectors.json\"}",
  )
  let selected = local_project_read_execution_bindings(Some(project), "adopt")
    .unwrap()
    .unwrap()
  assert_eq(selected.source_adoption.unwrap().count(), 0)
  assert_true(selected.source_free_bindings is None)
}

///|
test "nonempty Model declarations cannot fall back to the packaged empty environment" {
  for directory in ["model", "provider"] {
    let project = project_bindings_fixture(
      directory, "{\"version\":\"actql-config/0.1\",\"connectors\":\"connectors.json\",\"model_tasks\":\"model-tasks.json\"}",
    )
    let matches = command().parse(argv=["check", "never-read.aql"])
    assert_true(
      try {
        ignore(local_project_read_execution_bindings(Some(project), "check"))
        false
      } catch {
        ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
      },
    )
    assert_eq(required(matches, "mode"), "remote")
    assert_eq(optional(matches, "state-dir"), None)
  }
}

///|
test "an undeclared default Model provider refuses before changing project route" {
  let project = project_bindings_fixture(
    "default-provider", "{\"version\":\"actql-config/0.1\",\"connectors\":\"connectors.json\",\"model_tasks\":\"model-tasks.json\"}",
  )
  let matches = command().parse(argv=["check", "never-read.aql"])
  let rejected = try {
    let selected = local_project_read_execution_bindings(Some(project), "check").unwrap()
    local_project_apply_selection(matches, selected)
    false
  } catch {
    ClientStop(reason) => reason == "InvalidProjectBindings"
  }
  assert_true(rejected)
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
}

///|
test "malformed and duplicate selected project declarations remain refusals" {
  for
    (directory, operation) in [
      ("bad-connectors", "adopt"),
      ("bad-model", "check"),
      ("duplicate-connectors", "adopt"),
    ] {
    let project = project_bindings_fixture(
      directory, "{\"version\":\"actql-config/0.1\",\"connectors\":\"connectors.json\",\"model_tasks\":\"model-tasks.json\"}",
    )
    assert_true(
      try {
        ignore(local_project_read_execution_bindings(Some(project), operation))
        false
      } catch {
        ClientStop(reason) => reason == "InvalidProjectBindings"
      },
    )
  }
}

///|
test "a refused declaration Reader retains original cleanup and never substitutes an empty file" {
  for
    directory in [
      "missing-bindings", "symlink-bindings", "oversize-bindings", "invalid-utf8-bindings",
      "directory-bindings",
    ] {
    let project = project_bindings_fixture(
      directory, "{\"version\":\"actql-config/0.1\",\"connectors\":\"connectors.json\"}",
    )
    guard local_project_read_execution_bindings(Some(project), "adopt")
      is Err(original) else {
      fail("declaration physical refusal became source-free facts")
    }
    match directory {
      "missing-bindings" => assert_true(original.issue() is @files.Missing)
      "oversize-bindings" =>
        assert_true(original.issue() is @files.CapacityExceeded)
      "invalid-utf8-bindings" =>
        assert_true(original.issue() is @files.InvalidUtf8)
      _ => assert_true(original.issue() is @files.Filesystem(_))
    }
    original.retry_cleanup().unwrap()
    assert_true(project.source_free_bindings is None)
  }
}

///|
test "saved operations do not read current declarations to repair original Run materials" {
  let project = project_bindings_fixture(
    "never-created", "{\"version\":\"actql-config/0.1\",\"connectors\":\"absent.json\",\"model_tasks\":\"absent.json\"}",
  )
  for operation in ["connect", "status", "read", "cancel", "lookup-submission"] {
    let selected = local_project_read_execution_bindings(
        Some(project),
        operation,
      )
      .unwrap()
      .unwrap()
    assert_true(selected.source_free_bindings is None)
    local_project_require_execution_bindings(selected, operation)
  }
  for operation in ["approve", "reject"] {
    let matches = command().parse(argv=[
      "--mode", "local", "--config", "actql.config.json", "--config-root", "/operator",
      "--config-file", "operator.json", operation, "checkpoint-original",
    ])
    let selected = local_project_read_execution_bindings(
        Some(project),
        operation,
      )
      .unwrap()
      .unwrap()
    assert_true(selected.source_free_bindings is None)
    assert_true(selected.portable_model is None)
    local_project_apply_selection(matches, Some(selected))
    assert_eq(optional(matches, "config-file"), Some("operator.json"))
    assert_eq(optional(matches, "state-dir"), None)
  }
}

///|
test "unsupported mock profile refuses before any declaration IO and retains default route" {
  let matches = command().parse(argv=["check", "never-read.aql"])
  let project = local_project_select_loaded(
    matches, "/never-created", "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\",\"connectors\":\"absent.json\",\"model_tasks\":\"absent.json\"}",
  )
  assert_true(
    try {
      ignore(local_project_read_execution_bindings(Some(project), "check"))
      false
    } catch {
      ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
    },
  )
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
}

///|
test "connector declaration facts cannot supply a selected Model declaration" {
  let project = project_bindings_fixture(
    "plain", "{\"version\":\"actql-config/0.1\",\"model_tasks\":\"model-tasks.json\"}",
  )
  let wrong = @run_host.admit_client_source_free_project_bindings(
    Some("{\"version\":\"actql-connectors/0.1\",\"connections\":{}}"),
    None,
  ).unwrap()
  assert_true(wrong.has_connectors_file())
  let selected = { ..project, source_free_bindings: Some(wrong), }
  assert_true(
    try {
      local_project_require_execution_bindings(selected, "check")
      false
    } catch {
      ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
    },
  )
}

///|
test "saved public Run operands choose the existing default Local route without a project" {
  for
    arguments in [
      ["result", "original-run"],
      ["status", "original-run"],
      ["status", "--run-id", "original-run"],
    ] {
    let matches = command().parse(argv=arguments[:], env=Map([]))
    normalize_native_status_arguments(matches)
    assert_true(local_project_default_local_candidate(matches))
    assert_true(local_project_saved_run_requested(matches))
    let original_config = optional(matches, "config-file")
    local_project_apply_selection(matches, None)
    assert_eq(required(matches, "mode"), "local")
    assert_eq(optional(matches, "state-dir"), None)
    assert_eq(optional(matches, "config-file"), original_config)
    assert_true(command_preparation_invocation.val is None)
  }
}

///|
test "saved default selection never replaces explicit Remote or reference-file routing" {
  for
    arguments in [
      ["--mode", "remote", "result", "original-run"],
      ["--endpoint", "https://example.invalid", "status", "original-run"],
      ["status", "--ref-file", "original.json"],
      ["status", "--submission-ref-file", "original.json"],
    ] {
    let matches = command().parse(argv=arguments[:], env=Map([]))
    normalize_native_status_arguments(matches)
    local_project_apply_selection(matches, None)
    assert_eq(required(matches, "mode"), "remote")
    assert_eq(optional(matches, "state-dir"), None)
    assert_true(command_preparation_invocation.val is None)
  }
}

///|
async test "project init support is implementation data and acquires no command original" {
  assert_true(local_project_binding_implementation(None, false))
  assert_true(local_project_binding_implementation(Some("mock"), true))
  assert_false(local_project_binding_implementation(Some("mock"), false))
  assert_false(local_project_binding_implementation(None, true))
  assert_false(local_project_binding_implementation(Some("other"), false))
  let matches = command().parse(argv=[
    "--config", "/never-created/config.json", "--state-dir", "/never-created/state",
    "project-init-support",
  ])
  let reply : Ref[String?] = Ref(None)
  assert_true(command_preparation_invocation.val is None)
  execute_and_write_native_reply(matches, reply)
  assert_eq(
    reply.val,
    Some(
      "{\"version\":\"actql-project-init-support/0.1\",\"explicitHostDefault\":\"source-free\",\"templates\":{\"default\":true,\"source-free\":true,\"churn-risk-mock\":true,\"deal-review-mock\":true}}",
    ),
  )
  assert_true(command_preparation_invocation.val is None)
}

///|
test "catalog-only mock metadata cannot silently select the source-free installation" {
  let matches = command().parse(argv=["check", "never-read.aql"])
  let project = local_project_select_loaded(
    matches, "/never-created", "{\"version\":\"actql-config/0.1\",\"mock\":{\"catalog\":\"never-opened.json\"},\"connectors\":\"absent.json\"}",
  )
  assert_true(
    try {
      ignore(local_project_read_execution_bindings(Some(project), "check"))
      false
    } catch {
      ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
    },
  )
  assert_eq(required(matches, "mode"), "remote")
  assert_eq(optional(matches, "state-dir"), None)
  // Saved operations do not replace original bindings from current metadata.
  assert_true(
    local_project_read_execution_bindings(Some(project), "status") is Ok(_),
  )
}

///|
test "Native Project Mock reads exact public declarations and retains same typed selection" {
  let directory = @env.get_env_var(
      "ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT",
    ).unwrap() +
    "/deal-review"
  let matches = command().parse(argv=["check", "never-read.aql"])
  let project = local_project_read_from(matches, directory).unwrap().unwrap()
  let selected = local_project_read_execution_bindings(Some(project), "check")
    .unwrap()
    .unwrap()
  let value = selected.mock_declarations.unwrap()
  defer value.retire()
  assert_true(
    physical_equal(value._retained_project.metadata, project.metadata),
  )
  assert_true(
    @run_host.client_project_profile_matches(
      value.profile,
      Some(project.metadata),
      project.profile,
    ),
  )
  assert_eq(value._retained_connections.count(), 2)
  assert_eq(value._retained_connections.at(0).unwrap().0, "salesforce")
  assert_eq(value._retained_connections.at(1).unwrap().0, "drive")
  assert_eq(value._retained_catalog.count(), 2)
  assert_eq(value._retained_registry.unwrap().task_count(), 1)
  assert_eq(value._retained_tasks.length(), 1)
  let (task, selection, answers, _path) = value._retained_tasks[0]
  assert_eq(
    @run_host.client_project_model_task_selection_for(
      selection,
      value._retained_registry.unwrap(),
      task,
    ),
    Some(("openai", None, "./model-tasks/deal-review.v1.yaml")),
  )
  let separately_read = @run_host.admit_client_project_model_registry(
    value._retained_registry.unwrap().original_wire(),
  ).unwrap()
  assert_eq(
    @run_host.client_project_model_task_selection_for(
      selection, separately_read, task,
    ),
    None,
  )
  assert_true(value._retained_data_file.has_suffix("/mock/data.json"))
  assert_true(answers.contains("006Globex"))
  // Implementation availability does not turn standalone declaration intake
  // into the SAME retained Command/Source/Model preparation.
  assert_true(local_project_binding_implementation(Some("mock"), true))
  assert_true(
    try {
      local_project_apply_selection(matches, Some(selected))
      false
    } catch {
      ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
    },
  )
}

///|
test "Native writable Mock selects its Account without a Model registry" {
  let configuration =
    #|{"version":"actql-config/0.1","profile":"mock","connectors":"./connectors.json","mock":{"catalog":"./mock/catalog.json","data":"./mock/data.json","answers":{}}}
  let project = project_bindings_fixture(
    "shared-file-empty-models", configuration,
  )
  let selected = local_project_read_execution_bindings(Some(project), "adopt")
    .unwrap()
    .unwrap()
  let original = selected.mock_declarations.unwrap()
  defer original.retire()
  assert_true(original._retained_registry is None)
  assert_true(
    original.account_subjects(_ => true) is Some(Err(ForeignOriginal)),
  )
  original.prepare_source_declarations().unwrap()
  let (subjects, targets) = original
    .account_subjects(_ => true)
    .unwrap()
    .unwrap()
  assert_eq(subjects.model_tasks, [])
  assert_eq(targets.length(), 2)
  let connection = original._retained_connections.at(0).unwrap().0
  assert_true(targets.contains((connection, "Account")))
  assert_true(targets.contains((connection, "Contact")))
  assert_false(original.model_started)
}

///|
test "Native shared-file Mock selects Tasks from configured answers" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap()
  for operation in ["adopt", "check"] {
    let args = if operation == "adopt" {
      ["adopt", "--initialize-signing"]
    } else {
      ["check", "never-read.aql"]
    }
    let matches = command().parse(argv=args)
    let project = local_project_read_from(
        matches,
        root + "/shared-file-empty-models",
      )
      .unwrap()
      .unwrap()
    let selected = local_project_read_execution_bindings(
        Some(project),
        operation,
      )
      .unwrap()
      .unwrap()
    let original = selected.mock_declarations.unwrap()
    defer original.retire()
    assert_true(
      physical_equal(project.metadata, original._retained_project.metadata),
    )
    assert_eq(original._retained_registry.unwrap().task_count(), 0)
    assert_eq(original._retained_tasks.length(), 0)
    assert_true(original._retained_data_file.has_suffix("/mock/data.json"))
    assert_false(original.sources_started)
    assert_false(original.model_started)
    original.prepare_source_declarations().unwrap()
    let mut clocks = 0
    original
    .prepare_models(
      @run_host.client_local_model_task_limits(),
      local_project_mock_answer_limits(),
      () => {
        clocks += 1
        "2026-01-01T00:00:00Z"
      },
    )
    .unwrap()
    assert_eq(clocks, 0)
    assert_eq(original.models.length(), 0)
    let (subjects, targets) = original
      .account_subjects(_ => true)
      .unwrap()
      .unwrap()
    assert_eq(subjects.model_tasks, [])
    assert_eq(targets.length(), 2)
    assert_true(targets.contains(("salesforce", "Account")))
    assert_true(targets.contains(("salesforce", "Contact")))
    let read_mode = mode => {
      local_project_read_from(matches, root + "/shared-file-" + mode)
      .unwrap()
      .unwrap()
    }
    let unselected = local_project_read_execution_bindings(
      Some(read_mode("unselected-model")),
      operation,
    )
    .unwrap()
    .unwrap().mock_declarations.unwrap()
    defer unselected.retire()
    assert_eq(unselected._retained_registry.unwrap().task_count(), 1)
    assert_eq(unselected._retained_tasks.length(), 0)
    let foreign = read_mode("foreign-answer")
    assert_true(
      try {
        ignore(local_project_read_execution_bindings(Some(foreign), operation))
        false
      } catch {
        ClientStop(reason) => reason == "InvalidProjectBindings"
      },
    )
  }
}

///|
test "Native Project Mock preserves missing Reader and rejects foreign registered Task" {
  let configuration = "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\",\"connectors\":\"./connectors.json\",\"model_tasks\":\"./model-tasks.json\",\"mock\":{\"catalog\":\"./mock/catalog.json\",\"data\":\"./mock/data.json\",\"answers\":{\"model-task:deal-review.v1\":\"./mock/deal-review.v1.answers.yaml\"}}}"
  let missing = project_bindings_fixture(
    "deal-review-missing-task", configuration,
  )
  let original = @local_host.read_native_local_mock_project_declarations(
    missing.metadata,
    missing.directory,
    @run_host.client_local_model_task_limits(),
    command_project_original_text,
    (_, _) => true,
  ).unwrap_err()
  guard original is MissingTaskDocument(reader) else {
    fail("Expected the original Task read failure")
  }
  assert_true(reader.issue() is @files.Missing)
  reader.retry_cleanup().unwrap()
  assert_true(
    try {
      ignore(
        local_project_read_mock_declarations(
          missing,
          @run_host.client_local_model_task_limits(),
        ),
      )
      false
    } catch {
      ClientStop(reason) => reason == "ProjectModelTaskMissing"
    },
  )
  let foreign = project_bindings_fixture(
    "deal-review-wrong-task", configuration,
  )
  assert_true(
    try {
      ignore(
        local_project_read_mock_declarations(
          foreign,
          @run_host.client_local_model_task_limits(),
        ),
      )
      false
    } catch {
      ClientStop(reason) => reason == "InvalidProjectBindings"
    },
  )
}

///|
fn native_project_mock_nested_original() -> @run_host.ClientProjectProfileSelection raise {
  let directory = @env.get_env_var(
      "ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT",
    ).unwrap() +
    "/deal-review-nested-registry"
  let project = local_project_read_from(
      command().parse(argv=["check", "never-read.aql"]),
      directory,
    )
    .unwrap()
    .unwrap()
  let selected = local_project_read_execution_bindings(Some(project), "check")
    .unwrap()
    .unwrap()
  let original = selected.mock_declarations.unwrap()
  defer original.retire()
  let (task, selection, answers, _path) = original._retained_tasks[0]
  assert_eq(
    @run_host.client_project_model_task_selection_for(
      selection,
      original._retained_registry.unwrap(),
      task,
    ),
    Some(("openai", None, "../model-tasks/deal-review.v1.yaml")),
  )
  // These two original paths remain Project-relative, not registry-relative.
  assert_true(original._retained_data_file.has_suffix("/mock/data.json"))
  assert_true(answers.contains("006Globex"))
  original.profile
}

///|
test "Native Project Mock nested registry keeps original path bases and retires its nominal profile" {
  let original = native_project_mock_nested_original()
  assert_true(
    original.selected_profile()
    is Err(@run_host.ClientProjectProfileIssue::Retired),
  )
}

///|
fn native_project_mock_model_fixture(
  name : String,
  operation~ : String = "check",
) -> LocalProjectMockDeclarations raise {
  let directory = @env.get_env_var(
      "ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT",
    ).unwrap() +
    "/" +
    name
  let project = local_project_read_from(
      command().parse(argv=["check", "never-read.aql"]),
      directory,
    )
    .unwrap()
    .unwrap()
  local_project_read_execution_bindings(Some(project), operation)
  .unwrap()
  .unwrap().mock_declarations.unwrap()
}

///|
test "Native Mock binds UPDATE and DELETE to one original collection" {
  let project = native_project_mock_model_fixture(
    "same-resource-mixed-delete-update",
    operation="run",
  )
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  assert_eq(project.sources.length(), 1)
  let source = project.sources[0]
  assert_eq(source._retained_rows.length(), 1)
  let installations = local_project_mock_write_installations(
    source,
    "sha256:" + "d".repeat(64),
    "sha256:" + "a".repeat(64),
  ).unwrap()
  assert_eq(installations.length(), 2)
  let update = installations[0]
  let delete = installations[1]
  assert_true(update.matches_file_operation("update"))
  assert_true(!delete.matches_file_operation("update"))
  assert_true(delete.matches_file_operation("delete"))
  assert_eq(update.binding, delete.binding)
  assert_eq(update.target, delete.target)
  assert_eq(update.write.mapping.resource, "Account")
  assert_eq(delete.write.mapping.resource, "Account")
  assert_true(
    update.write.mapping.mapping_cid != delete.write.mapping.mapping_cid,
  )
  assert_true(update.write.mapping.body.contains("salesforce:record:update"))
  assert_true(delete.write.mapping.body.contains("salesforce:record:delete"))
  assert_true(!delete.write.mapping.body.contains("salesforce:record:update"))
  project
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let (_, targets) = project.account_subjects(_ => true).unwrap().unwrap()
  assert_eq(targets, [("salesforce", "Account")])
}

///|
test "Native Mock Catalog prepares CREATE with the original nullable file schema" {
  let original =
    #|{"views":[{"resource":"Account","resource_kind":"record","data_classification":"internal","schema":{"id":{"type":"string","nullable":false},"group":{"type":"string","nullable":false},"value":{"type":"string","nullable":true}},"facts":{"relation_keys":{"candidate_keys":[["id"]]}}}],"data":[{"resource":"Account","items_path":["accounts","rows"],"key_path":["accounts","key"],"primary_identity":"id"}],"writes":[{"resource":"Account","operation":"create","primary_identity":"id","writable_fields":["group","value"],"write_null_fields":["value"],"permission":"salesforce:record:create","observe_permission":"salesforce:record:observe","aliases":["salesforce.Account"]}]}
  let entry = @json.parse(original)
  let declaration = @row_host.restore_relation_row_declaration(
    "salesforce",
    "declared_file",
    "declared_file/0.1",
    @local_host.local_project_mock_relation_input(entry).unwrap(),
    None,
  ).unwrap()
  let write = @local_host.local_project_mock_write_declarations(
      entry, declaration,
    ).unwrap()[0]
  assert_eq(write.operation, "create")
  assert_eq(write.writable_fields, ["group", "value"])
  assert_eq(write.mapping.omittable, [])
  assert_true(
    write.mapping.body.contains("\"required_fields\":[\"group\",\"value\"]"),
  )
  assert_true(
    write.mapping.body.contains(
      "\"value\":{\"field\":\"value\",\"null_behavior\":\"write_null\"}",
    ),
  )
  assert_true(
    write.mapping.body.contains(
      "\"effect_kind\":\"create\",\"permissions\":[\"salesforce:record:create\"],\"selector_class\":\"none\"",
    ),
  )
  for
    invalid in [
      original.replace(
        old="\"writable_fields\":[\"group\",\"value\"]",
        new="\"writable_fields\":[\"id\",\"value\"]",
      ),
      original.replace(
        old="\"write_null_fields\":[\"value\"]",
        new="\"update_fields\":[\"value\"]",
      ),
      original.replace(
        old="\"writable_fields\":[\"group\",\"value\"]",
        new="\"writable_fields\":[\"value\"]",
      ),
    ] {
    assert_true(
      @local_host.local_project_mock_write_declarations(
        @json.parse(invalid),
        declaration,
      )
      is Err(InvalidSpecification),
    )
  }
}

///|
test "Native Mock Catalog binds ordered write declarations to the physical key" {
  let key =
    #|{"kind":"tuple","fields":["site","serial"]}
  let original =
    #|{"views":[{"resource":"Account","resource_kind":"record","schema":{"site":{"type":"string","nullable":false},"serial":{"type":"int64","nullable":false},"label":{"type":"string","nullable":true}},"facts":{"relation_keys":{"candidate_keys":[["site","serial"]]}}}],"data":[{"resource":"Account","items_path":["accounts","rows"],"key_path":["accounts","key"],"primary_identity":@key}],"writes":[{"resource":"Account","operation":"update","primary_identity":@key,"writable_fields":["label"],"permission":"fixture:update","observe_permission":"fixture:observe-update","aliases":["accounts.Update"]},{"resource":"Account","operation":"delete","primary_identity":@key,"permission":"fixture:delete","observe_permission":"fixture:observe-delete","aliases":["accounts.Delete"]},{"resource":"Account","operation":"upsert","primary_identity":@key,"writable_fields":["label"],"write_null_fields":["label"],"permission":"fixture:upsert","observe_permission":"fixture:observe-upsert","aliases":["accounts.Upsert"]}]}
  let original = original.replace_all(old="@key", new=key)
  let entry = @json.parse(original)
  let declaration = @row_host.restore_relation_row_declaration(
    "salesforce",
    "declared_file",
    "declared_file/0.1",
    @local_host.local_project_mock_relation_input(entry).unwrap(),
    None,
  ).unwrap()
  let writes = @local_host.local_project_mock_write_declarations(
    entry, declaration,
  ).unwrap()
  assert_eq(writes.map(write => write.operation), ["update", "delete", "upsert"])
  for
    (index, operation, selector) in [
      (0, "update", "match_tuple"),
      (1, "delete", "match_tuple"),
      (2, "upsert", "key_tuple"),
    ] {
    let write = writes[index]
    assert_eq(
      write._retained_observe_permission,
      "fixture:observe-" + operation,
    )
    assert_true(
      write.mapping.body.contains("\"selector_class\":\"" + selector + "\""),
    )
    assert_true(
      write.mapping.body.contains(
        "\"permissions\":[\"fixture:" + operation + "\"]",
      ),
    )
  }
  assert_eq(writes[2].mapping.omittable, [])
  assert_true(
    writes[2].mapping.body.contains("\"null_behavior\":\"write_null\""),
  )
  let data_file = "/fixture/mock/data.json"
  assert_true(
    @local_host.local_project_mock_row_bindings(
      entry,
      declaration,
      [],
      data_file,
    )
    is Err(InvalidSpecification),
  )
  let mut forecasts = 0
  let fund = quote => {
    forecasts += 1
    @execution.execution_capacity_execution_bytes(quote) >
    @execution.execution_capacity_retained_bytes(quote)
  }
  let rows = @local_host.local_project_mock_row_bindings(
    entry,
    declaration,
    [],
    data_file,
    fund_ordered=Some(fund),
  ).unwrap()
  assert_eq(forecasts, 1)
  assert_eq(rows.length(), 1)
  assert_eq(rows[0]._retained_selection.primary_identity, "site")
  assert_true(
    @local_host.local_project_mock_row_bindings(
      entry,
      declaration,
      [],
      data_file,
      fund_ordered=Some(_ => false),
    )
    is Err(InvalidSpecification),
  )
  let foreign = original.replace(
    old="\"key_path\":[\"accounts\",\"key\"],\"primary_identity\":" + key,
    new="\"key_path\":[\"accounts\",\"key\"],\"primary_identity\":\"site\"",
  )
  let reversed = original.replace(
    old=key,
    new="{\"kind\":\"tuple\",\"fields\":[\"serial\",\"site\"]}",
  )
  assert_true(foreign != original && reversed != original)
  for invalid in [foreign, reversed] {
    assert_true(
      @local_host.local_project_mock_write_declarations(
        @json.parse(invalid),
        declaration,
      )
      is Err(_),
    )
  }
}

///|
test "Native Project Mock installs original typed answer Model once and retires its cycles" {
  let original = native_project_mock_model_fixture("deal-review")
  defer original.retire()
  let mut clocks = 0
  let now = fn() {
    clocks += 1
    "2026-01-01T00:00:00Z"
  }
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    now,
  )
  .unwrap()
  assert_eq(clocks, 0)
  assert_eq(original.models.length(), 1)
  let entry = original.models[0]
  let answers = entry.answers.unwrap()
  let profile = original.model_profile.unwrap()
  let normalized = entry.normalized.unwrap()
  let installation = entry.installation.unwrap()
  assert_eq(
    @mock_model.model_mock_answer_count(answers, entry.declaration),
    Ok(2),
  )
  assert_true(
    @compiler_environment.normalized_public_mock_model_task_original_for(
      normalized,
      entry.declaration,
      profile,
    ),
  )
  let provider = @model.original_model_mock_provider(installation).unwrap()
  assert_true(
    physical_equal(
      provider,
      @model.original_model_mock_provider(installation).unwrap(),
    ),
  )
  assert_true(
    original.prepare_models(
      @run_host.client_local_model_task_limits(),
      local_project_mock_answer_limits(),
      now,
    )
    is Err(AlreadyPreparing),
  )
  assert_eq(clocks, 0)
  assert_eq(original.retire_originals().unwrap(), true)
  assert_eq(original.retire_originals().unwrap(), true)
  assert_true(
    @model.original_model_mock_provider(installation)
    is Err(@model.ModelMockInstallationIssue::Retired),
  )
  assert_true(
    @mock_model.model_mock_answer_count(answers, entry.declaration)
    is Err(@mock_model.ModelMockAnswerIssue::Retired),
  )
  assert_false(@compiler_environment.model_mock_profile_current(profile))
}

///|
test "Native Project Mock preserves partial typed answer failure without reinstalling" {
  let original = native_project_mock_model_fixture("deal-review-wrong-answer")
  defer original.retire()
  let mut clocks = 0
  let now = fn() {
    clocks += 1
    "2026-01-01T00:00:00Z"
  }
  assert_true(
    original.prepare_models(
      @run_host.client_local_model_task_limits(),
      local_project_mock_answer_limits(),
      now,
    )
    is Err(Answers(@mock_model.ModelMockAnswerIssue::OutputValue)),
  )
  assert_true(original.model_profile is Some(_))
  assert_eq(original.models.length(), 1)
  assert_true(original.models[0].answers is None)
  assert_true(original.models[0].installation is None)
  assert_true(
    original.prepare_models(
      @run_host.client_local_model_task_limits(),
      local_project_mock_answer_limits(),
      now,
    )
    is Err(Answers(@mock_model.ModelMockAnswerIssue::OutputValue)),
  )
  assert_eq(original.models.length(), 1)
  assert_eq(clocks, 0)
  assert_eq(original.retire_originals().unwrap(), true)
  assert_true(original.model_profile is None)
}

///|
test "Native Project Mock does not open Source data as a bounded declaration before Request" {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  assert_true(
    original._retained_data_file.has_suffix(
      "/deal-review-missing/mock/data.json",
    ),
  )
  assert_eq(original._retained_tasks.length(), 1)
  // A locator is neither an admitted Source snapshot nor missing-file ACK.
  // Its actual source Owner must open it later under the checked Request.
  assert_true(original.model_profile is None)
}

///|
test "Mock initial adoption refuses incomplete declarations before document IO" {
  let matches = command().parse(argv=["adopt"])
  for
    wire in [
      "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\"}", "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\",\"connectors\":\"not-read.json\",\"model_tasks\":\"not-read-tasks.json\"}",
    ] {
    let project = local_project_select_loaded(
      matches, "/never-created-mock", wire,
    )
    let refused = try {
      ignore(local_project_read_execution_bindings(Some(project), "adopt"))
      false
    } catch {
      ClientStop(reason) => reason == "LocalProjectBindingsUnavailable"
    }
    assert_true(refused)
  }
}

///|
// Pure first-adoption DATA correspondence, not Host/Account/runtime admission.
// Explicit policy and retained Intent paths never call the default projector.
test "Native default Model policy retains original assets and explicit lower environments" {
  let assets = @run_host.client_local_product_assets()
  let originals = @run_host.client_local_product_finite_originals(
    "/operator/native-model-policy", "/product/sqlite.dylib", "/product/crypto.dylib",
    "2026-11-09T00:00:00.000Z", assets,
  ).unwrap()
  let text = fn(values : Array[(String, Bytes)], name : String) -> String {
    @utf8.decode(values.iter().find_first(pair => pair.0 == name).unwrap().1) catch {
      _ => abort("invalid original policy bytes")
    }
  }
  let capacity_field = fn(value : String, field : String) -> Json? {
    guard (@json.parse(value) catch { _ => abort("invalid policy JSON") })
      is Object(body) &&
      body.get("host_policy_profile") is Some(Object(host)) &&
      host.get("capacity") is Some(Object(capacity)) else {
      abort("missing original capacity")
    }
    capacity.get(field)
  }
  let ceiling = value => {
    capacity_field(value, "max_model_request_bytes_per_item").unwrap()
  }
  let environment = text(originals, "environment.json")
  let config = text(originals, "config.json")
  assert_eq(ceiling(environment), Json::number(1000))
  let explicit = local_product_policy_originals(originals, None)
  assert_true(physical_equal(explicit, originals))
  assert_eq(text(explicit, "environment.json"), environment)
  assert_eq(text(explicit, "config.json"), config)
  let selected = local_product_policy_originals(
    originals,
    Some(@local_values.client_local_resource_policy()),
    ordinary=true,
  )
  let selected_environment = text(selected, "environment.json")
  assert_eq(ceiling(selected_environment), Json::number(65536))
  assert_eq(capacity_field(selected_environment, "max_artifact_rows"), None)
  assert_eq(
    capacity_field(environment, "max_artifact_rows"),
    Some(Json::number(1000)),
  )
  assert_eq(
    capacity_field(selected_environment, "max_artifact_bytes"),
    capacity_field(environment, "max_artifact_bytes"),
  )
  assert_eq(ceiling(assets.environment), Json::number(1000))
  assert_eq(text(originals, "environment.json"), environment)
  assert_eq(text(originals, "config.json"), config)
  for (name, bytes) in originals {
    if name != "environment.json" && name != "config.json" {
      assert_eq(
        selected.iter().find_first(pair => pair.0 == name).unwrap().1,
        bytes,
      )
    }
  }
  let (file, cid) = local_configuration(text(selected, "config.json"))
  assert_eq(file, "environment.json")
  assert_true(
    local_admitted_check_environment(selected_environment, cid) is Some(_),
  )
  // A retained installation restores its exact selected tuple; it does not
  // regenerate a default under the current Resource/Model policy.
  let retained = local_product_policy_originals(selected, None)
  assert_true(physical_equal(retained, selected))
  assert_eq(text(retained, "environment.json"), selected_environment)
}

///|
// Constructor DATA only. Physical Store reservations and currentness remain
// with the existing Store; restoring old bytes cannot select a new default.
test "Native finite Store profile retains explicit and legacy object quotas" {
  let assets = @run_host.client_local_product_assets()
  let finite = @run_host.client_local_product_finite_originals(
    "/operator/native-store-policy", "/product/sqlite.dylib", "/product/crypto.dylib",
    "2026-11-09T00:00:00.000Z", assets,
  ).unwrap()
  let legacy = @run_host.client_local_product_originals(
    "/operator/native-store-policy", "/product/sqlite.dylib", "/product/crypto.dylib",
    "2026-11-09T00:00:00.000Z", assets,
  ).unwrap()
  let run_bytes = fn(values : Array[(String, Bytes)]) -> Bytes {
    values.iter().find_first(pair => pair.0 == "run.json").unwrap().1
  }
  let text = fn(bytes : Bytes) -> String {
    @utf8.decode(bytes) catch {
      _ => abort("invalid Store policy bytes")
    }
  }
  let original = local_command_run_installation_original(
    "run.json",
    text(run_bytes(legacy)),
  )
  let selected = local_run_installation(text(run_bytes(finite)))
  assert_eq(selected.store_objects, 100000L)
  // The byte/item/Result ceilings are independent of the object inventory.
  assert_eq(selected.store_capacity_bytes, 1048576L)
  assert_eq(selected.store_record_bytes, 1048576L)
  assert_eq(selected.result_payload_bytes, 65536L)
  assert_eq(original.installation.store_objects, 8L)
  assert_eq(
    original.select("run.json", run_bytes(legacy)).unwrap().store_objects,
    8L,
  )
  assert_true(original.select("run.json", run_bytes(finite)) is None)
  // No default Store selection rewrites the packaged Environment or policy.
  for name in ["environment.json", "store.json"] {
    assert_eq(
      finite.iter().find_first(pair => pair.0 == name).unwrap().1,
      legacy.iter().find_first(pair => pair.0 == name).unwrap().1,
    )
  }
}

///|
// Actual bounded Project declaration readers, with only the three original
// metadata documents present. No Host, Run, Account, payload read or IO grant.
test "Native saved Effect operations select original metadata without reopening Model or Source payload" {
  for operation in ["approve", "reject", "reconcile"] {
    let directory = @env.get_env_var(
        "ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT",
      ).unwrap() +
      "/deal-review-approval"
    let args = if operation == "reconcile" {
      [operation, "--ref-file", "original-run.json"]
    } else {
      [operation, "original-checkpoint"]
    }
    let project = local_project_read_from(command().parse(argv=args), directory)
      .unwrap()
      .unwrap()
    let selected = local_project_read_execution_bindings(
        Some(project),
        operation,
      )
      .unwrap()
      .unwrap()
    guard selected.mock_declarations is Some(original) else {
      fail(operation + " must retain its actual declaration metadata")
    }
    defer original.retire()
    assert_true(
      physical_equal(project.metadata, original._retained_project.metadata),
    )
    assert_eq(original._retained_tasks.length(), 0)
    assert_true(original.model_profile is None)
    assert_false(original.model_started)
    original.prepare_source_declarations().unwrap()
    guard original.sources
      .iter()
      .find_first(source => source._retained_connection == "salesforce")
      is Some(source) else {
      fail("original Salesforce declaration required")
    }
    assert_eq(source._retained_writes.length(), 1)
    assert_true(source._retained_rows.length() > 0)
    assert_true(
      source._retained_writes[0].mapping.write_fields.contains("StageName"),
    )
    assert_true(
      source._retained_writes[0].mapping.write_fields.contains("NextStep"),
    )
    assert_false(
      source._retained_writes[0]._retained_observe_permission.is_empty(),
    )
    let mut clocks = 0
    assert_true(
      original.prepare_models(
        @run_host.client_local_model_task_limits(),
        local_project_mock_answer_limits(),
        () => {
          clocks += 1
          "2026-01-01T00:00:00Z"
        },
      )
      is Err(ForeignOriginal),
    )
    assert_eq(clocks, 0)
    assert_false(original.model_started)
    assert_true(original.model_profile is None)
    assert_eq(original.models.length(), 0)
  }
}

///|
// Static Source correspondence for the F9 query. No file rows, ResourceRef,
// Run or permission are issued by this fixture.
test "Native Mock readonly JOIN has a record source and a typed listing source" {
  let original = native_project_mock_model_fixture(
    "deal-review",
    operation="run",
  )
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  let drive = original.sources
    .iter()
    .find_first(value => value._retained_connection == "drive")
    .unwrap()
  assert_true(
    @local_host.native_local_file_listing(
      original.file_sources,
      "drive",
      "files",
    )
    is None,
  )
  original.file_sources = Some([
    @local_host.local_project_mock_file_source(
      drive,
      "sha256:" + "8".repeat(64),
    ).unwrap(),
  ])
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let source_environment = original
    .prepare_source_environment(explain_fixture_environment())
    .unwrap()
  let environment = original
    .prepare_model_environment(source_environment)
    .unwrap()
  let (_, publication) = original
    .prepare_source_publication(environment)
    .unwrap()
  let context = @source_publication.bind_published_query_context(
    environment,
    publication,
    None,
  ).unwrap()
  let text = "SELECT o.id AS id, o.StageName, f.name AS file_name FROM salesforce.opportunities AS o JOIN drive.files AS f ON f.name = o.name |> RESULT main"
  let query = @frontend.lower(text, @frontend.Text, Some(context)).unwrap().program.unwrap()
  let prepared = @run_host.prepare_parsed_effect_free_client_program(
    query,
    environment,
    None,
    @run_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let request = @run_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "native-mock-readonly-join",
  ).unwrap()
  let occurrences = @run_host.select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(
    @run_host.client_direct_acquisition_occurrence_count(occurrences),
    2,
  )
  let observed = []
  for index in 0..<2 {
    let (stage, input_index, _) = @run_host.client_direct_acquisition_occurrence_at(
      occurrences, index,
    ).unwrap()
    guard @local_values.select_installed_source_input(
        prepared, request, stage, input_index,
      ).unwrap()
      is @sourceviews.WholeInputRoute(source) else {
      fail("Both checked inputs must remain on their original Whole route")
    }
    let target = @sourceviews.declaration(
      @sourceviews.mode_input(@sourceviews.source_acquisition_mode(source)),
    )
    let declaration = original.sources
      .iter()
      .find_first(value => value._retained_connection == target.connector)
      .unwrap()
    observed.push(
      (
        target.connector,
        target.resource,
        declaration._retained_rows.any(row => {
          row.view.resource == target.resource
        }),
        declaration._retained_files.any(file => {
          file.listing.resource == target.resource
        }),
      ),
    )
  }
  assert_true(observed.contains(("salesforce", "Opportunity", true, false)))
  assert_true(observed.contains(("drive", "files", false, true)))
  let (declaration, provider, binding) = @local_host.native_local_file_listing(
    original.file_sources,
    "drive",
    "files",
  ).unwrap()
  assert_true(physical_equal(declaration, drive))
  assert_true(
    provider.matches_original(
      drive._retained_declaration,
      "files",
      binding._retained_provider,
    ),
  )
  assert_false(
    provider.matches_original(
      drive._retained_declaration,
      "contents",
      binding._retained_provider,
    ),
  )
  assert_true(
    @local_host.native_local_file_listing(
      original.file_sources,
      "salesforce",
      "files",
    )
    is None,
  )
  let listings = original.file_sources
  listings.unwrap()[0].retire()
  assert_true(
    @local_host.native_local_file_listing(listings, "drive", "files") is None,
  )
}

///|
test "project command selects flag then environment then named default" {
  let previous = @env.get_env_var("ACTQL_PROFILE")
  defer (match previous {
    Some(value) => @env.set_env_var("ACTQL_PROFILE", value)
    None => @env.unset_env_var("ACTQL_PROFILE")
  })
  let wire = "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\",\"profiles\":{\"mock\":{\"state_dir\":\"./mock-state\"},\"dev\":{\"state_dir\":\"./dev-state\"},\"prod\":{\"state_dir\":\"./prod-state\"}}}"
  let project = command().parse(argv=[
    "--mode", "local", "--config", "actql.config.json", "connect",
  ])
  let explicit = command().parse(argv=[
    "--mode", "local", "--config", "actql.config.json", "--profile", "dev", "connect",
  ])
  @env.set_env_var("ACTQL_PROFILE", "prod")
  let selected = local_project_select_loaded(explicit, "/project", wire)
  assert_eq(selected.profile, Some("dev"))
  assert_eq(selected.state_directory, "/project/dev-state")
  let selected = local_project_select_loaded(project, "/project", wire)
  assert_eq(selected.profile, Some("prod"))
  assert_eq(selected.state_directory, "/project/prod-state")
  for operation in ["status", "result", "adopt", "run"] {
    let refused = try {
      ignore(local_project_read_execution_bindings(Some(selected), operation))
      false
    } catch {
      ClientStop(issue) => issue == "LocalProjectBindingsUnavailable"
    }
    assert_true(refused)
  }
  let unrelated_remote = command().parse(argv=["--mode", "remote", "connect"])
  assert_true(local_project_read(unrelated_remote) is Ok(None))
  @env.unset_env_var("ACTQL_PROFILE")
  let selected = local_project_select_loaded(project, "/project", wire)
  assert_eq(selected.profile, Some("mock"))
  assert_eq(selected.state_directory, "/project/mock-state")
  @env.set_env_var("ACTQL_PROFILE", "missing")
  let rejected = try {
    ignore(local_project_select_loaded(project, "/project", wire))
    false
  } catch {
    ClientStop(issue) => issue == "InvalidProjectProfile"
  }
  assert_true(rejected)
}

///|
test "check and explain report drift from the adopted connections input" {
  assert_eq(local_project_source_change_notice(NoSourceFile, None), None)
  assert_eq(
    local_project_source_change_notice(
      SourceFileRead("original"),
      Some("original"),
    ),
    None,
  )
  assert_true(
    local_project_source_change_notice(
      SourceFileRead("replacement"),
      Some("original"),
    )
    .unwrap()
    .contains("Run actql adopt"),
  )
  assert_true(
    local_project_source_change_notice(SourceFileRead("unadopted"), None)
    .unwrap()
    .contains("has not been adopted"),
  )
  assert_true(
    local_project_source_change_notice(SourceFileMissing, Some("original"))
    .unwrap()
    .contains("is missing"),
  )
  assert_true(
    local_project_source_change_notice(NoSourceFile, Some("original"))
    .unwrap()
    .contains("No connections file"),
  )
}
