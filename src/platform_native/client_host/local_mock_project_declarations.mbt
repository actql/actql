///|
pub(all) enum NativeLocalMockProjectRefusal {
  InvalidConfiguration
  InvalidProfile
  InvalidBindings
  InvalidPath
  MissingTask
}

///|
pub fn NativeLocalMockProjectRefusal::code(self : Self) -> String {
  match self {
    InvalidConfiguration => "InvalidProjectConfiguration"
    InvalidProfile => "InvalidProjectProfile"
    InvalidBindings => "InvalidProjectBindings"
    InvalidPath => "InvalidProjectConfigurationPath"
    MissingTask => "ProjectModelTaskMissing"
  }
}

///|
pub(all) enum NativeLocalMockProjectReadIssue {
  ProjectRejected(NativeLocalMockProjectRefusal)
  Document(@bounded_files.NativeBoundedTextFailure)
  MissingTaskDocument(@bounded_files.NativeBoundedTextFailure)
  ProjectReadCapacity
}

///|
/// Bounded declarations from the caller's current Project Read.
pub(all) struct NativeLocalMockProjectDeclarations {
  connections : @host.ClientProjectConnections
  catalog : @host.ClientProjectCatalog
  data_file : String
  registry : @host.ClientProjectModelRegistry?
  tasks : Array[
    (
      @environment.PublicModelTaskDeclaration,
      @host.ClientProjectModelTaskSelection,
      String,
      String,
    ),
  ]
}

///|
fn read_native_local_mock_project_document(
  root : String,
  path : String,
  read : (String, String) -> Result[
    String,
    @bounded_files.NativeBoundedTextFailure,
  ] raise?,
  task~ : Bool = false,
) -> Result[String, NativeLocalMockProjectReadIssue] raise? {
  guard native_local_input_file_location(root, path, ordinary_file=false)
    is Some((directory, basename)) else {
    return Err(ProjectRejected(InvalidPath))
  }
  read(directory, basename).map_err(original => {
    if task && original.issue() is @bounded_files.Missing {
      MissingTaskDocument(original)
    } else {
      Document(original)
    }
  })
}

///|
/// Read one selected Mock Project through the caller's original Reader and
/// capacity owner. Task paths are relative to the registry. Answer paths are
/// relative to the Project. The payload file is only a locator at this stage.
pub fn read_native_local_mock_project_declarations(
  project : @host.ClientProjectConfiguration,
  root : String,
  limits : @environment.ModelTaskLimits,
  read : (String, String) -> Result[
    String,
    @bounded_files.NativeBoundedTextFailure,
  ] raise?,
  fund : (Int64, Int64) -> Bool,
  include_models~ : Bool = true,
) -> Result[NativeLocalMockProjectDeclarations, NativeLocalMockProjectReadIssue] raise? {
  match
    read_mock_project_inputs(project, root, limits, read, fund, include_models~) {
    Ok(Complete(declarations)) => Ok(declarations)
    Ok(MissingAnswer(_, failure)) => Err(Document(failure))
    Err(issue) => Err(issue)
  }
}

///|
priv enum MockProjectInputs {
  Complete(NativeLocalMockProjectDeclarations)
  MissingAnswer(
    NativeLocalMockProjectDeclarations,
    @bounded_files.NativeBoundedTextFailure,
  )
}

///|
fn read_mock_project_inputs(
  project : @host.ClientProjectConfiguration,
  root : String,
  limits : @environment.ModelTaskLimits,
  read : (String, String) -> Result[
    String,
    @bounded_files.NativeBoundedTextFailure,
  ] raise?,
  fund : (Int64, Int64) -> Bool,
  include_models~ : Bool = true,
) -> Result[MockProjectInputs, NativeLocalMockProjectReadIssue] raise? {
  guard project.lock_file() is None &&
    project.connectors_file() is Some(connectors_name) &&
    project.mock_catalog_file() is Some(catalog_name) &&
    project.mock_data_file() is Some(data_name) else {
    return Err(ProjectRejected(InvalidBindings))
  }
  guard !data_name.has_suffix("/") &&
    native_local_project_absolute_path(root, data_name) is Some(data_file) else {
    return Err(ProjectRejected(InvalidPath))
  }
  let bindings = match
    read_native_local_mock_project_document(root, connectors_name, read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let catalog_wire = match
    read_native_local_mock_project_document(root, catalog_name, read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @host.client_project_connections_admission_construction_inventory(
      bindings,
    ).bind(@execution.preparation_representation_cost)
    is Some(connections_extent) &&
    @host.client_project_catalog_admission_construction_inventory(catalog_wire).bind(
      @execution.preparation_representation_cost,
    )
    is Some(catalog_extent) &&
    @execution.checked_preparation_add_product(
      connections_extent, catalog_extent, 1L,
    )
    is Some(bytes) &&
    fund(bytes, bytes) else {
    return Err(ProjectReadCapacity)
  }
  guard @host.admit_client_project_connections(bindings) is Ok(connections) &&
    @host.admit_client_project_catalog(catalog_wire) is Ok(catalog) else {
    return Err(ProjectRejected(InvalidBindings))
  }
  let declarations : NativeLocalMockProjectDeclarations = {
    connections,
    catalog,
    data_file,
    registry: None,
    tasks: [],
  }
  if !include_models {
    return Ok(Complete(declarations))
  }
  guard project.model_tasks_file() is Some(registry_name) else {
    return if project.mock_answer_count() == 0 {
      Ok(Complete(declarations))
    } else {
      Err(ProjectRejected(InvalidBindings))
    }
  }
  let registry_wire = match
    read_native_local_mock_project_document(root, registry_name, read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let registry = match
    @host.admit_funded_client_project_model_registry(
      registry_wire,
      units => {
        guard @execution.preparation_representation_cost(units) is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(ProjectReadCapacity)
        }
        Ok(())
      },
      _ => ProjectRejected(InvalidBindings),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard native_local_input_file_location(
      root,
      registry_name,
      ordinary_file=false,
    )
    is Some((registry_root, _)) else {
    return Err(ProjectRejected(InvalidPath))
  }
  for index in 0..<registry.task_count() {
    guard registry.task_at(index) is Some((name, path)) else {
      return Err(ProjectRejected(InvalidBindings))
    }
    let mut answer_path = None
    for answer in 0..<project.mock_answer_count() {
      if project.mock_answer_at(answer) is Some((selector, file)) &&
        selector == name {
        answer_path = Some(file)
        break
      }
    }
    // A registry entry may carry metadata for a task this Mock installation
    // does not select. Only configured answers lend a task document.
    guard answer_path is Some(answer_path) else { continue }
    let wire = match
      read_native_local_mock_project_document(
        registry_root,
        path,
        read,
        task=true,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let task = match
      read_funded_native_model_task_document(
        wire,
        if path.has_suffix(".json") {
          "json"
        } else {
          "yaml"
        },
        limits,
        (retained, execution) => {
          if fund(retained, execution) {
            Ok(())
          } else {
            Err(ProjectReadCapacity)
          }
        },
        ProjectRejected(InvalidBindings),
        ProjectReadCapacity,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @environment.public_model_task_declaration_identity(task).0 == name &&
      @host.select_client_project_model_task(registry, task, limits.max_work)
      is Ok(selection) else {
      return Err(ProjectRejected(InvalidBindings))
    }
    let answers = match
      read_native_local_mock_project_document(root, answer_path, read) {
      Ok(value) => value
      Err(Document(failure)) if failure.issue() is @bounded_files.Missing =>
        // Never install a prefix of a multi-Task registry.
        return Ok(MissingAnswer({ ..declarations, tasks: [], }, failure))
      Err(issue) => return Err(issue)
    }
    declarations.tasks.push((task, selection, answers, answer_path))
  }
  guard declarations.tasks.length() == project.mock_answer_count() else {
    return Err(ProjectRejected(InvalidBindings))
  }
  Ok(Complete({ ..declarations, registry: Some(registry), }))
}

///|
pub(all) enum NativeLocalMockProjectSourceIssue {
  InvalidBindings
  SourceProjectionCapacity
  Declaration(NativeLocalFileSourceDeclarationIssue)
}

///|
/// Prepare the Source declarations on the caller's existing owner. Each
/// write collection is checked against the already retained declarations.
pub fn prepare_native_local_mock_project_sources(
  connections : @host.ClientProjectConnections,
  catalog : @host.ClientProjectCatalog,
  data_file : String,
  sources : Array[LocalProjectMockSourceDeclaration],
  fund_projection~ : ((Int64, Int64) -> Bool)? = None,
  fund_ordered~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[Unit, NativeLocalMockProjectSourceIssue] {
  guard connections.count() == catalog.count() else {
    return Err(InvalidBindings)
  }
  for index in 0..<catalog.count() {
    guard catalog.mock_source_at(connections, index)
      is Some((connection, provider, wire)) else {
      return Err(InvalidBindings)
    }
    if fund_projection is Some(fund) {
      guard @rows.relation_public_projection_construction_inventory(wire).bind(
          @execution.preparation_representation_cost,
        )
        is Some(extent) &&
        fund(extent, extent) else {
        return Err(SourceProjectionCapacity)
      }
    }
    match
      prepare_local_project_file_declaration(
        connection,
        provider,
        catalog.original_wire(),
        wire,
        data_file,
        previous_writable_sources=Some(sources),
        fund_ordered~,
      ) {
      Ok(source) => sources.push(source)
      Err(issue) => return Err(Declaration(issue))
    }
  }
  Ok(())
}
