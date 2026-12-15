///|
test "Journal admits native constructors and the Host in order" {
  let startup = @initial_control_bootstrap.create_node_startup()
  inspect(startup.admit_journal_namespace(true), content="false")
  inspect(startup.declare_journal(() => true), content="true")
  inspect(
    startup.declare_journal(() => abort("declared again")),
    content="false",
  )
  inspect(
    startup.admit_journal_native(false, () => abort("foreign service observed")),
    content="false",
  )
  inspect(startup.admit_journal_native(true, () => false), content="false")
  inspect(startup.admit_journal_namespace(true), content="false")
  inspect(startup.admit_journal_native(true, () => true), content="true")
  startup.journal_native_bound()
  inspect(startup.admit_journal_namespace(true), content="true")
  inspect(
    startup.journal_current(() => abort("Host not bound")),
    content="false",
  )
  startup.journal_bound()
  inspect(startup.journal_current(() => true), content="true")
  inspect(startup.journal_current(() => false), content="false")
  startup.retire_journal()
  inspect(
    startup.journal_current(() => abort("retiring Host observed")),
    content="false",
  )
}

///|
test "a failed synchronous bind cannot readmit Journal or Local Mock Model" {
  let startup = @initial_control_bootstrap.create_node_startup()
  inspect(startup.declare_journal(() => true), content="true")
  startup.journal_native_bound()
  inspect(startup.admit_mock_model(() => true), content="true")
  startup.declare_mock_model()
  inspect(startup.admit_mock_model_namespace(false), content="false")
  startup.fail_startup()
  inspect(startup.admit_journal_namespace(true), content="false")
  inspect(startup.admit_mock_model_namespace(true), content="false")
  inspect(
    startup.admit_mock_model(() => abort("failed Model reopened")),
    content="false",
  )
}

///|
test "Local Mock Model binds without a native phase and retires on its own" {
  let startup = @initial_control_bootstrap.create_node_startup()
  inspect(startup.declare_journal(() => true), content="true")
  startup.journal_native_bound()
  startup.journal_bound()
  inspect(startup.admit_mock_model(() => true), content="true")
  startup.declare_mock_model()
  inspect(startup.admit_mock_model_namespace(true), content="true")
  startup.mock_model_bound()
  inspect(startup.mock_model_current(() => true), content="true")
  startup.retire_mock_model()
  inspect(
    startup.mock_model_current(() => abort("retiring Model observed")),
    content="false",
  )
  inspect(startup.journal_current(() => true), content="true")
}
