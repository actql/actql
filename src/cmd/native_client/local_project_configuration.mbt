///|
// Project input metadata stays separate from authenticated installation
// originals. It cannot issue an Account decision, capture, grant or Run.
priv struct LocalProjectConfiguration {
  metadata : @run_host.ClientProjectConfiguration
  directory : String
  source_free_bindings : @run_host.ClientSourceFreeProjectBindings?
  source_adoption : @run_host.ClientProjectConnections?
  source_observation : LocalProjectSourceInput?
  portable_model : LocalProjectPortableModel?
  mock_declarations : LocalProjectMockDeclarations?
  state_directory : String
  profile : String?
  named_profile : Bool
}

///|
fn local_project_absolute_path(
  directory : String,
  selected : String,
  ordinary_file~ : Bool = false,
  ordinary_directory~ : Bool = false,
) -> String raise ClientStop {
  @local_host.native_local_project_absolute_path(
    directory,
    selected,
    ordinary_file~,
    ordinary_directory~,
  ).unwrap_or_else(() => stop("InvalidProjectConfigurationPath"))
}

///|
fn local_project_profile_override(
  matches : @argparse.Matches,
) -> String? raise ClientStop {
  match optional(matches, "profile") {
    Some(_) as explicit => explicit
    None => @env.get_env_var("ACTQL_PROFILE")
  }
}

///|
fn local_project_select_loaded(
  matches : @argparse.Matches,
  directory : String,
  wire : String,
) -> LocalProjectConfiguration raise ClientStop {
  let (metadata, profile, named_profile) = match
    @local_host.native_local_select_project_metadata(
      wire,
      local_project_profile_override(matches),
    ) {
    Ok(selection) => selection
    Err(ProjectConfiguration) => stop("InvalidProjectConfiguration")
    Err(ProjectProfile) => stop("InvalidProjectProfile")
  }
  let state_directory = match optional(matches, "state-dir") {
    Some(explicit) => {
      // Preserve the existing flag's explicit absolute installation contract.
      ignore(local_product_selected_location(Some(explicit), None))
      explicit
    }
    None => local_project_absolute_path(directory, metadata.state_directory())
  }
  ignore(local_product_selected_location(Some(state_directory), None))
  {
    metadata,
    directory,
    source_free_bindings: None,
    source_adoption: None,
    source_observation: None,
    portable_model: None,
    mock_declarations: None,
    state_directory,
    profile,
    named_profile,
  }
}

///|
// This chooses a frontend route only. A project cannot create adoption,
// authority or a saved Run. Explicit Remote and legacy roots stay explicit.
fn local_project_default_local_candidate(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  if !(matches.sources.get("mode") is Some(@argparse.Default)) ||
    required(matches, "mode") != "remote" ||
    matches.sources.get("config-file") is Some(@argparse.Argv) ||
    matches.sources.get("config-root") is Some(@argparse.Argv) {
    return false
  }
  for
    name in [
      "endpoint", "connection-root", "connection-file", "token-root", "token-file",
      "http-library", "ca", "cert", "key",
    ] {
    if optional(matches, name) is Some(_) {
      return false
    }
  }
  true
}

///|
// Saved public operands select only an existing Local installation. The
// original Run/Account/Store lookup remains authoritative; no ref file is
// inferred and this selection never authorizes initialization or a new Run.
fn local_project_saved_run_requested(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  guard matches.subcommand is Some((operation, child)) &&
    optional(child, "ref-file") is None &&
    optional(child, "submission-ref-file") is None else {
    return false
  }
  if operation == "result" || operation == "cancel" || operation == "reconcile" {
    optional(child, "run") is Some(_)
  } else if operation == "status" {
    optional(child, "run") is Some(_) || optional(child, "run-id") is Some(_)
  } else {
    false
  }
}

///|
fn local_project_discovery_selected(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  optional(matches, "config") is None &&
  (
    required(matches, "mode") == "local" ||
    local_project_default_local_candidate(matches)
  ) &&
  !(matches.sources.get("config-file") is Some(@argparse.Argv)) &&
  !(matches.sources.get("config-root") is Some(@argparse.Argv))
}

///|
// A Project supplies declarations. For the configured Model path a fully
// explicit operator selection supplies an independently adopted Host.
fn local_project_explicit_operator_selected(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  optional(matches, "config") is Some(_) &&
  optional(matches, "state-dir") is None &&
  matches.sources.get("mode") is Some(@argparse.Argv) &&
  required(matches, "mode") == "local" &&
  matches.sources.get("config-file") is Some(@argparse.Argv) &&
  matches.sources.get("config-root") is Some(@argparse.Argv) &&
  matches.subcommand
  is Some(
    (
      "check"
      | "run"
      | "result"
      | "status"
      | "attach"
      | "wait"
      | "approve"
      | "reject",
      _,
    ),
  )
}

///|
fn local_project_requires_read(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  let explicit = optional(matches, "config")
  let discover = local_project_discovery_selected(matches)
  if explicit is None && !discover && optional(matches, "profile") is None {
    return false
  }
  if required(matches, "mode") != "local" &&
    !local_project_default_local_candidate(matches) {
    stop("Local project configuration is unavailable in Remote mode")
  }
  if explicit is Some(_) &&
    (
      matches.sources.get("config-file") is Some(@argparse.Argv) ||
      matches.sources.get("config-root") is Some(@argparse.Argv)
    ) &&
    !local_project_explicit_operator_selected(matches) {
    stop("ConflictingLocalProjectSelection")
  }
  if explicit is None && !discover {
    stop("ProjectConfigurationRequired")
  }
  true
}

///|
fn local_project_read_from(
  matches : @argparse.Matches,
  starting_directory : String,
) -> Result[LocalProjectConfiguration?, @files.NativeBoundedTextFailure] raise ClientStop {
  if !local_project_requires_read(matches) {
    return Ok(None)
  }
  let explicit = optional(matches, "config")
  let discover = local_project_discovery_selected(matches)
  let selected = explicit.unwrap_or("actql.config.json")
  if selected.has_suffix("/") {
    stop("InvalidProjectConfigurationPath")
  }
  let absolute = local_project_absolute_path(starting_directory, selected)
  let initial = local_product_selected_location(Some(absolute), None)
  let mut directory = initial.parent_path
  while true {
    // One exact generation at a time. The existing Reader retains rejected
    // constructor/close custody; only acknowledged absence may advance to a
    // parent. Malformed, unreadable or changed nearer files never fall back.
    match command_project_original_text(directory, initial.directory_name) {
      Ok(wire) =>
        return Ok(Some(local_project_select_loaded(matches, directory, wire)))
      Err(original) => {
        if !discover || !(original.issue() is @files.Missing) {
          return Err(original)
        }
        if original.retry_cleanup() is Err(_) {
          return Err(original)
        }
        if command_preparation_invocation.val is Some(owner) &&
          owner.read_failure is Some(retained) &&
          physical_equal(retained, original) {
          owner.read_failure = None
        }
        match @local_host.native_local_project_parent(directory) {
          Some(parent) => directory = parent
          None => {
            if local_project_profile_override(matches) is Some(_) {
              stop("ProjectConfigurationRequired")
            }
            return Ok(None)
          }
        }
      }
    }
  } nobreak {
    stop("ProjectConfigurationDirectoryUnavailable")
  }
}

///|
fn local_project_read(
  matches : @argparse.Matches,
) -> Result[LocalProjectConfiguration?, @files.NativeBoundedTextFailure] raise ClientStop {
  native_timing_begin(11)
  defer native_timing_end(11)
  // Explicit Remote/legacy choices never probe project files. A default-mode
  // candidate remains unchanged until a complete metadata read has succeeded.
  if !local_project_requires_read(matches) {
    return Ok(None)
  }
  let cwd = @env.current_dir().unwrap_or_else(() => {
    stop("ProjectConfigurationDirectoryUnavailable")
  })
  local_project_read_from(matches, cwd)
}

///|
fn local_project_execution_operation(operation : String) -> Bool {
  ["check", "explain", "run", "sql", "aql", "start", "new-submission"].contains(
    operation,
  )
}

///|
// Implementation availability, never an installed binding or permission.
// Keep discovery and project admission on the same Native owner predicate.
fn local_project_binding_implementation(
  profile : String?,
  mock_inputs : Bool,
) -> Bool {
  (profile is None && !mock_inputs) || (profile == Some("mock") && mock_inputs)
}

///|
fn local_project_init_support() -> String {
  let plain = local_project_binding_implementation(None, false)
  let mock = local_project_binding_implementation(Some("mock"), true)
  "{\"version\":\"actql-project-init-support/0.1\",\"explicitHostDefault\":\"source-free\",\"templates\":{" +
  "\"default\":\{mock},\"source-free\":\{plain},\"churn-risk-mock\":\{mock},\"deal-review-mock\":\{mock}}}"
}

///|
fn local_project_require_supported_profile(
  selected : LocalProjectConfiguration,
  operation : String,
) -> Unit raise ClientStop {
  if !local_project_execution_operation(operation) {
    return
  }
  let metadata = selected.metadata
  if metadata.lock_file() is Some(_) {
    stop("LocalProjectBindingsUnavailable")
  }
  if selected.profile == Some("mock") {
    // Availability DATA is not a selected installation. Only the exact closed
    // declaration original may reach the existing Command's Mock assembler.
    guard selected.mock_declarations is Some(mock) &&
      !mock.closing &&
      !mock.retired &&
      @run_host.client_project_profile_matches(
        mock.profile,
        Some(metadata),
        selected.profile,
      ) else {
      stop("LocalProjectBindingsUnavailable")
    }
    return
  }
  if !local_project_binding_implementation(
      selected.profile,
      metadata.mock_catalog_file() is Some(_) ||
      metadata.mock_data_file() is Some(_) ||
      metadata.mock_answer_count() != 0,
    ) {
    stop("LocalProjectBindingsUnavailable")
  }
}

///|
fn local_project_require_execution_bindings(
  selected : LocalProjectConfiguration,
  operation : String,
) -> Unit raise ClientStop {
  // Connection and saved operations retain their original installation. No
  // current project file can repair/recompile a saved Run or refresh policy.
  local_project_require_supported_profile(selected, operation)
  if !local_project_execution_operation(operation) {
    return
  }
  let metadata = selected.metadata
  if selected.profile == Some("mock") {
    // prepare_project_input already retained these SAME declarations before
    // their fallible Source/Model construction. No standalone intake, equal
    // copy or availability reply may stand in for that live Command Read.
    guard selected.mock_declarations is Some(mock) &&
      mock.sources_started &&
      mock.model_started &&
      mock.model_failure is None &&
      mock.model_profile is Some(_) &&
      command_preparation_invocation.val is Some(original) &&
      !original.closing &&
      !original.closed &&
      original.primary is None &&
      original.project is Some(retained) &&
      retained.mock_declarations is Some(retained_mock) &&
      physical_equal(mock, retained_mock) &&
      physical_equal(metadata, retained.metadata) &&
      original.host is Some(host) &&
      original.read is Some(read) else {
      stop("LocalProjectBindingsUnavailable")
    }
    match local_project_input_read_current(host, read, original.pair) {
      Ok(_) => ()
      Err(issue) => {
        original.retain_primary(issue)
        stop("LocalProjectBindingsUnavailable")
      }
    }
    return
  }
  if selected.portable_model is Some(_) {
    guard command_preparation_invocation.val is Some(original) &&
      original.project is Some(retained) &&
      physical_equal(retained, selected) &&
      !original.closing &&
      !original.closed else {
      stop("LocalProjectBindingsUnavailable")
    }
    return
  }
  if metadata.model_tasks_file() is Some(_) {
    guard selected.source_free_bindings is Some(bindings) &&
      bindings.has_model_tasks_file() else {
      stop("LocalProjectBindingsUnavailable")
    }
  }
}

///|
fn local_project_read_declaration(
  selected : LocalProjectConfiguration,
  name : String?,
) -> Result[String?, @files.NativeBoundedTextFailure] raise ClientStop {
  guard name is Some(name) else { return Ok(None) }
  guard @local_host.native_local_input_file_location(
      selected.directory,
      name,
      ordinary_file=false,
    )
    is Some((directory, name)) else {
    stop("InvalidProjectConfigurationPath")
  }
  // The same bounded Reader owns constructor/next/close custody. Missing,
  // malformed or physically refused declarations never become empty defaults.
  command_project_original_text(directory, name).map(wire => Some(wire))
}

///|
fn local_project_read_execution_bindings(
  selected : LocalProjectConfiguration?,
  operation : String,
) -> Result[LocalProjectConfiguration?, @files.NativeBoundedTextFailure] raise ClientStop {
  // A registered name does not install a Native Host. Until named live
  // installations acquire their own originals, they may not borrow the
  // default Store (including during status, result and adoption).
  if selected is Some(project) &&
    project.named_profile &&
    project.profile != Some("mock") {
    stop("LocalProjectBindingsUnavailable")
  }
  let saved_effect_metadata_only = operation == "approve" ||
    operation == "reject" ||
    operation == "reconcile"
  guard selected is Some(project) &&
    (
      local_project_execution_operation(operation) ||
      operation == "adopt" ||
      saved_effect_metadata_only
    ) else {
    return Ok(selected)
  }
  // Intake the exact public Mock documents independently of installation.
  // The later execution gate requires the same retained Command and prepared
  // Source/Model originals; declaration DATA cannot select a live installation.
  // An explicitly selected registry can have zero Tasks. The declaration
  // reader matches every registered Task against its original answer file.
  let metadata = project.metadata
  if project.profile == Some("mock") &&
    metadata.lock_file() is None &&
    metadata.connectors_file() is Some(_) &&
    metadata.mock_catalog_file() is Some(_) &&
    metadata.mock_data_file() is Some(_) &&
    (
      operation == "adopt" ||
      saved_effect_metadata_only ||
      metadata.model_tasks_file() is Some(_)
    ) {
    return match
      local_project_read_mock_declarations(
        project,
        @run_host.client_local_model_task_limits(),
        include_models=!saved_effect_metadata_only,
      ) {
      Ok(original) =>
        Ok(Some({ ..project, mock_declarations: Some(original), }))
      Err(original) => Err(original)
    }
  }
  // Saved Effect operations reverify the original Request policy with current
  // declarations. Approval and reconciliation bind the write implementation
  // for the same Saved Program, Task and Result.
  if saved_effect_metadata_only {
    if project.profile == Some("mock") {
      stop("LocalProjectBindingsUnavailable")
    }
    return Ok(selected)
  }
  if operation == "adopt" {
    if project.profile == Some("mock") {
      stop("LocalProjectBindingsUnavailable")
    }
    let wire = match
      local_project_read_declaration(project, metadata.connectors_file()) {
      Ok(None) => return Ok(selected)
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    guard @run_host.client_project_connections_admission_construction_inventory(
        wire,
      ).bind(@execution.preparation_representation_cost)
      is Some(bytes) else {
      stop("InvalidProjectBindings")
    }
    local_host_metadata_prepare(bytes, bytes)
    let connections = @run_host.admit_client_project_connections(wire).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      },
    )
    return Ok(Some({ ..project, source_adoption: Some(connections), }))
  }
  // Other unsupported profiles still refuse before declaration IO.
  local_project_require_supported_profile(project, operation)
  // HTTP connections come from the admitted Store selection.
  let model_tasks = match
    local_project_read_declaration(project, project.metadata.model_tasks_file()) {
    Ok(value) => value
    Err(original) => return Err(original)
  }
  let registry = match (command_preparation_invocation.val, model_tasks) {
    (Some(owner), Some(wire)) =>
      Some(local_project_read_funded_model_registry(owner, wire))
    _ => None
  }
  let bindings = match
    @run_host.admit_client_source_free_project_bindings(
      None,
      if registry is None {
        model_tasks
      } else {
        None
      },
      model_registry=registry,
    ) {
    Ok(value) => value
    Err(@run_host.BindingsUnavailable) => {
      guard metadata.model_tasks_file() is Some(path) &&
        registry is Some(original) else {
        stop("LocalProjectBindingsUnavailable")
      }
      return local_project_read_portable_model(project, path, original).map(model => {
        Some({ ..project, portable_model: Some(model), })
      })
    }
    Err(@run_host.InvalidBindings) => stop("InvalidProjectBindings")
  }
  // These facts only rule out uninstalled declarations. Actual check/run still
  // restores the selected Host's saved environment through its original Owner;
  // it never assembles replacement environment/policy from project metadata.
  Ok(Some({ ..project, source_free_bindings: Some(bindings), }))
}

///|
fn local_project_apply_selection(
  matches : @argparse.Matches,
  selected : LocalProjectConfiguration?,
) -> Unit raise ClientStop {
  if selected is Some(project) {
    let (operation, _) = matches.subcommand.unwrap_or_else(() => {
      stop("LocalOperationUnavailable")
    })
    local_project_require_execution_bindings(project, operation)
    if local_project_default_local_candidate(matches) {
      matches.values["mode"] = ["local"]
    }
    if local_project_explicit_operator_selected(matches) {
      let model_project = project.profile is None &&
        project.metadata.model_tasks_file() is Some(_) &&
        (
          !local_project_execution_operation(operation) ||
          project.portable_model is Some(_)
        )
      guard model_project || project.selects_operator_file_effect(operation) else {
        stop("ConflictingLocalProjectSelection")
      }
    } else {
      matches.values["state-dir"] = [project.state_directory]
    }
  } else if local_project_default_local_candidate(matches) &&
    matches.subcommand is Some((operation, child)) &&
    (
      local_quick_query_requested(operation, child) ||
      local_project_saved_run_requested(matches)
    ) {
    // Literal queries may initialize only under their existing first-use rule.
    // Saved operands only restore that original Host. Explicit Remote and
    // connection choices never enter this branch.
    matches.values["mode"] = ["local"]
  }
}

///|
// The Project supplies only existing File declarations. Protected Model
// selection and every Account decision remain with the adopted operator Host.
fn LocalProjectConfiguration::selects_operator_file_effect(
  self : Self,
  operation : String,
) -> Bool {
  let metadata = self.metadata
  guard self.profile == Some("mock") &&
    metadata.lock_file() is None &&
    metadata.connectors_file() is Some(_) &&
    metadata.mock_catalog_file() is Some(_) &&
    metadata.mock_data_file() is Some(_) &&
    metadata.mock_answer_count() == 0 else {
    return false
  }
  match operation {
    // Historical observation keeps the current read path and never loads
    // Project Source or Model declarations for this result.
    "result" | "status" | "attach" | "wait" => true
    _ => {
      guard self.mock_declarations is Some(file) &&
        file.sources.any(source => !source._retained_writes.is_empty()) else {
        return false
      }
      match operation {
        "approve" | "reject" => file._retained_registry is None
        "check" | "run" =>
          file._retained_registry is Some(registry) &&
          registry.task_count() == 0 &&
          file.sources.any(source => {
            // Typed File rows use their authenticated Relation selector.
            // A write target alone does not supply the read-side original.
            !source._retained_files.is_empty() ||
            source._retained_rows.any(row => {
              !source._retained_writes.any(write => {
                write.mapping.resource == row.view.resource
              })
            })
          })
        _ => false
      }
    }
  }
}

///|
fn local_project_report_profile(fields : Map[String, Json]) -> Unit {
  if command_diagnostic_json.val {
    return
  }
  let bytes = @utf8.encode("ACTQL_PROFILE " + Json::object(fields).stringify())
  report_failure_ffi(bytes, bytes.length())
}

///|
fn local_project_report_selection(project : LocalProjectConfiguration) -> Unit {
  if project.profile is Some(name) {
    local_project_report_profile({
      "profile": Json::string(name),
      "mode": Json::string(if name == "mock" { "MOCK" } else { "LOCAL" }),
    })
  }
}

///|
fn local_project_report_connection(
  profile : String?,
  mode : String,
  connection : String,
  connector~ : String? = None,
) -> Unit {
  let fields = {
    "profile": profile.map(Json::string).unwrap_or(Json::null()),
    "mode": Json::string(mode),
    "connection": Json::string(connection),
  }
  if connector is Some(name) {
    fields["connector"] = Json::string(name)
  }
  local_project_report_profile(fields)
}

///|
fn local_project_report_connections(
  project : LocalProjectConfiguration,
) -> Unit {
  guard project.profile is Some(name) &&
    project.mock_declarations is Some(original) else {
    return
  }
  let connections = original._retained_connections
  for index in 0..<connections.count() {
    if connections.at(index) is Some((connection, connector, _)) {
      local_project_report_connection(
        Some(name),
        "MOCK",
        connection,
        connector=Some(connector),
      )
    }
  }
}

///|
priv enum LocalProjectSourceInput {
  NoSourceFile
  SourceFileMissing
  SourceFileRead(String)
}

///|
fn local_project_source_change_notice(
  observed : LocalProjectSourceInput,
  adopted : String?,
) -> String? {
  match (observed, adopted) {
    (NoSourceFile, None) => None
    (NoSourceFile, Some(_)) =>
      Some(
        "No connections file is selected. Select a connections file and run actql adopt.",
      )
    (SourceFileMissing, _) =>
      Some("The connections file is missing. Restore it and run actql adopt.")
    (SourceFileRead(wire), Some(original)) if wire == original => None
    (SourceFileRead(_), None) =>
      Some("The connections file has not been adopted. Run actql adopt.")
    (SourceFileRead(_), Some(_)) =>
      Some(
        "The connections file has changed. Run actql adopt to use the changes.",
      )
  }
}

///|
fn local_project_observe_source_input(
  project : LocalProjectConfiguration,
) -> Result[LocalProjectSourceInput, @files.NativeBoundedTextFailure] raise ClientStop {
  match
    local_project_read_declaration(project, project.metadata.connectors_file()) {
    Ok(None) => Ok(NoSourceFile)
    Ok(Some(wire)) => Ok(SourceFileRead(wire))
    Err(failure) =>
      if failure.issue() is @files.Missing && failure.retry_cleanup() is Ok(_) {
        if command_preparation_invocation.val is Some(owner) &&
          owner.read_failure is Some(pending) &&
          physical_equal(pending, failure) {
          owner.read_failure = None
        }
        Ok(SourceFileMissing)
      } else {
        Err(failure)
      }
  }
}

///|
async fn execute_native_project_selection(
  matches : @argparse.Matches,
) -> Result[String, @files.NativeBoundedTextFailure] raise ClientStop {
  normalize_native_query_arguments(matches)
  normalize_native_program_arguments(matches)
  if required(matches, "mode") == "local" ||
    local_project_default_local_candidate(matches) {
    normalize_native_status_arguments(matches)
  }
  let selected = match local_project_read(matches) {
    Ok(value) => value
    Err(original) => return Err(original)
  }
  let (operation, child) = matches.subcommand.unwrap_or_else(() => {
    stop("LocalOperationUnavailable")
  })
  if selected is Some(project) && local_project_execution_operation(operation) {
    local_project_report_selection(project)
  }
  let selected = match
    local_project_read_execution_bindings(selected, operation) {
    Ok(value) => value
    Err(original) => return Err(original)
  }
  let selected = if selected is Some(project) &&
    project.profile is None &&
    (
      operation == "check" ||
      (operation == "explain" && optional(child, "run") is None)
    ) {
    match local_project_observe_source_input(project) {
      Ok(observed) => Some({ ..project, source_observation: Some(observed), })
      Err(original) => return Err(original)
    }
  } else {
    selected
  }
  // Retain the original Project in the existing command BEFORE assembling
  // cyclic Model originals. Pending retirement remains on that same carrier.
  let retained = match command_preparation_invocation.val {
    Some(original) => {
      match original.prepare_project_input(selected) {
        Ok(_) => ()
        Err(issue) => {
          original.retain_primary(issue)
          stop("InvalidProjectBindings")
        }
      }
      true
    }
    None => false
  }
  // The standalone Reader component has no command carrier or Model users.
  defer (if !retained &&
    selected is Some(project) &&
    project.mock_declarations is Some(original) {
    original.retire()
  })
  local_project_apply_selection(matches, selected)
  if selected is Some(project) && local_project_execution_operation(operation) {
    local_project_report_connections(project)
  }
  Ok(execute(matches))
}

///|
// The same command retains this Project before any Model original is made.
// Its current physical Read is required; metadata/Bool/capacity DATA cannot
// substitute for that live scope. No Host, Request or Ledger is created here.
fn local_project_input_read_current(
  host : @initial_arena.InstalledArenaHost,
  read : @initial_arena.InstalledArenaOriginalRead,
  pair : @initial_arena.InstalledArenaLocalHostResources?,
) -> Result[Unit, LocalCommandPreparationIssue] {
  match pair {
    None =>
      host
      .require_domain_original_read_current(read)
      .map_err(issue => CommandRead(issue))
    Some(pair) =>
      // The actual Command has spent its available-read claim. Match this
      // SAME consuming pair/read and its entered physical allocation scope.
      // Standalone declaration readers keep the original available-read port.
      match host.observe_local_host_consuming_read_scope(pair, read) {
        Ok(ReadEntered) => Ok(())
        Ok(ReadUnentered) => Err(CommandUnavailable)
        Err(issue) => Err(CommandPair(issue))
      }
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_project_input(
  self : LocalCommandPreparationOriginal,
  selected : LocalProjectConfiguration?,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard !self.closing &&
    !self.closed &&
    self.primary is None &&
    self.project is None &&
    self.host is Some(host) &&
    self.read is Some(read) else {
    return Err(CommandUnavailable)
  }
  match local_project_input_read_current(host, read, self.pair) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.project = selected
  if selected is Some(project) && project.mock_declarations is Some(mock) {
    let fund_ordered = quote => {
      match
        self.prepare_host_metadata(
          @execution.execution_capacity_retained_bytes(quote),
          @execution.execution_capacity_execution_bytes(quote),
        ) {
        Ok(_) => true
        Err(issue) => {
          self.retain_primary(issue)
          false
        }
      }
    }
    match mock.prepare_source_declarations(fund_ordered=Some(fund_ordered)) {
      Ok(_) => ()
      Err(issue) =>
        return Err(self.primary.unwrap_or(CommandProjectMock(issue)))
    }
    if mock._retained_registry is Some(_) {
      match
        mock.prepare_models(
          @run_host.client_local_model_task_limits(),
          local_project_mock_answer_limits(),
          local_utc_now,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(CommandProjectMock(issue))
      }
    }
  }
  Ok(())
}
