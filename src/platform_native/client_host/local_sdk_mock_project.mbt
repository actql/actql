///|
priv struct NativeLocalSdkMockModel {
  declaration : @environment.PublicModelTaskDeclaration
  normalized : @environment.NormalizedPublicModelTask
  mut installation : @model.ModelMockInstallation?
  mut execution : (
    @environment.ModelExecutionContract,
    @model.AdmittedModelProvider,
  )?
  answers : @mock_model.ModelMockAnswers
}

///|
priv struct NativeLocalSdkMockProject {
  explicit_output_policy : Bool
  saved_only : Bool
  subjects : @authorization.LocalMockAccountSubjects
  targets : Array[(String, String)]
  sources : Array[LocalProjectMockSourceDeclaration]
  profile : @environment.ModelMockProfile?
  mut account_profile : @authorization.BootstrapProfile?
  mut model_environment : (@checked.CheckEnvironment, @checked.CheckEnvironment)?
  models : Array[NativeLocalSdkMockModel]
  mut retired : Int32
}

///|
fn NativeLocalRetainedProductOpening::fund_mock_project(
  self : Self,
  retained : Int64,
  execution : Int64,
) -> Bool {
  self.resources.prepare_account_construction({
    retained: { ..local_account_construction_zero, owned_wire_bytes: retained, },
    execution: {
      ..local_account_construction_zero,
      owned_wire_bytes: execution,
    },
  })
}

///|
fn NativeLocalRetainedProductOpening::mock_project_text(
  self : Self,
  directory : String,
  name : String,
) -> Result[String, @bounded_files.NativeBoundedTextFailure] {
  self.read_sdk_project_text(directory, name, (retained, execution) => {
    self.fund_mock_project(retained, execution)
  })
}

///|
fn NativeLocalRetainedProductOpening::read_sdk_project_text(
  self : Self,
  directory : String,
  name : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[String, @bounded_files.NativeBoundedTextFailure] {
  let result = @bounded_files.read_project_text_in_current_read(
    directory,
    name,
    self.diagnostic_ceiling,
    bytes => fund(384L + 2L * bytes, 65920L + 8L * bytes),
    primitives=self.root_primitives,
  ).map(original => original.wire())
  if result is Err(failure) {
    self.project_read_failure = Some(failure)
  }
  result
}

///|
fn NativeLocalRetainedProductOpening::prepare_sdk_mock_project(
  self : Self,
  root : String,
  clock : () -> String,
  supplied : @host.ClientProjectConfiguration?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.resources.stage(@arena.HostRead, () => {
    self.read_sdk_mock_project_in_original_read(root, clock, supplied)
  })
}

///|
fn NativeLocalRetainedProductOpening::read_sdk_mock_project_in_original_read(
  self : Self,
  root : String,
  clock : () -> String,
  supplied : @host.ClientProjectConfiguration?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let limits = @host.client_local_model_task_limits()
  let fund = (retained, execution) => {
    self.fund_mock_project(retained, execution)
  }
  try {
    let project = match supplied {
      Some(value) => value
      None => {
        guard native_local_input_file_location(
            root,
            NATIVE_REGISTERED_MODEL_PROJECT_FILE,
            ordinary_file=false,
          )
          is Some((directory, name)) else {
          return Err(MockProjectInput(InvalidPath))
        }
        let project_wire = retained_product_value(
          self.mock_project_text(directory, name).map_err(_ => CustodyLost),
        )
        guard @host.client_project_model_environment_read_inventory(
            project_wire,
          ).bind(@execution.preparation_representation_cost)
          is Some(project_extent) &&
          fund(project_extent, project_extent) else {
          return Err(ConfigurationLimit)
        }
        match native_local_select_project_metadata(project_wire, Some("mock")) {
          Ok((project, Some("mock"), _)) => project
          Err(ProjectConfiguration) =>
            return Err(MockProjectInput(InvalidConfiguration))
          _ => return Err(MockProjectInput(InvalidProfile))
        }
      }
    }
    if self.parent_path.is_empty() {
      guard native_local_project_absolute_path(root, project.state_directory())
        is Some(state) else {
        return Err(MockProjectInput(InvalidPath))
      }
      self.parent_path = state
    }
    let inputs = retained_product_value(
      read_mock_project_inputs(
        project,
        root,
        limits,
        (directory, name) => self.mock_project_text(directory, name),
        fund,
      ).map_err(issue => {
        match issue {
          ProjectRejected(refusal) => MockProjectInput(refusal)
          ProjectReadCapacity => ConfigurationLimit
          MissingTaskDocument(_) => MockProjectInput(MissingTask)
          Document(_) => CustodyLost
        }
      }),
    )
    let selected_declarations = match inputs {
      Complete(declarations) => declarations
      MissingAnswer(declarations, failure) => {
        // Only a retained Mock Host may reopen a captured Effect without the
        // author's answers. A missing body never supplies a Model installation.
        guard failure.retry_cleanup() is Ok(_) else { return Err(CustodyLost) }
        self.project_read_failure = None
        declarations
      }
    }
    let { connections, catalog, data_file: data, .. } = selected_declarations
    let declarations = Array(capacity=catalog.count())
    retained_product_value(
      prepare_native_local_mock_project_sources(
        connections,
        catalog,
        data,
        declarations,
        fund_projection=Some(fund),
        fund_ordered=Some(ordered_file_key_funder(fund)),
      ).map_err(issue => {
        match issue {
          SourceProjectionCapacity => ConfigurationLimit
          _ => MockProjectInput(InvalidBindings)
        }
      }),
    )
    let prepare = units => self.resources.prepare_account_construction(units)
    guard local_project_mock_account_subjects(
        declarations,
        selected_declarations.tasks.length(),
        prepare,
      )
      is Some(result) else {
      return Err(ConfigurationLimit)
    }
    guard result is Ok((subjects, targets)) &&
      @authorization.local_mock_control_connection_prepared(
        subjects.control_connection,
        None,
        None,
        subjects.sources,
        targets,
        prepare,
      )
      is Some(Ok(control)) &&
      control == subjects.control_connection else {
      return Err(ForeignAccount)
    }
    let profile = if selected_declarations.registry is Some(_) {
      guard @environment.install_model_mock_profile(limits) is Ok(profile) else {
        return Err(MockProjectInput(InvalidBindings))
      }
      Some(profile)
    } else {
      None
    }
    let selected : NativeLocalSdkMockProject = {
      saved_only: inputs is MissingAnswer(_, _),
      explicit_output_policy: project.mock_upstream_model_outputs_file()
      is Some(_),
      subjects,
      targets,
      sources: declarations,
      profile,
      account_profile: None,
      model_environment: None,
      models: [],
      retired: 0,
    }
    // Keep the profile and installed answer children on the opening before
    // the next fallible constructor. Their lifetime is only this opening.
    self.mock_project = Some(selected)
    if profile is Some(profile) {
      for (task, _, answer_wire, answer_path) in selected_declarations.tasks {
        guard @environment.public_model_task_normalization_construction_extent(
            task, limits,
          )
          .map(native_model_http_metadata_units)
          .bind(@execution.preparation_representation_cost)
          is Some(extent) &&
          fund(extent, extent) &&
          @environment.normalize_public_mock_model_task(task, profile, limits)
          is Ok(normalized) else {
          return Err(MockProjectInput(InvalidBindings))
        }
        let format = if answer_path.has_suffix(".json") {
          "json"
        } else {
          "yaml"
        }
        guard @environment.public_model_task_document_construction_extent(
            answer_wire, format, limits,
          )
          .map(native_model_http_metadata_units)
          .bind(@execution.preparation_representation_cost)
          is Some(answer_extent) &&
          fund(answer_extent, answer_extent) &&
          @mock_model.read_model_mock_answer_document(
            task,
            answer_wire,
            format,
            {
              document: limits.bodies,
              values: {
                max_nodes: limits.contracts.max_nodes,
                max_depth: limits.contracts.max_depth,
                max_text_bytes: limits.contracts.max_text_bytes,
              },
              max_entries: limits.bodies.max_members,
              max_work: limits.max_work,
            },
          )
          is Ok(answers) else {
          return Err(MockProjectInput(InvalidBindings))
        }
        let installation = match
          @model.install_original_model_mock(
            profile, task, normalized, answers, clock,
          ) {
          Ok(value) => value
          Err(_) => {
            ignore(@mock_model.retire_model_mock_answers(answers, task))
            return Err(CustodyLost)
          }
        }
        selected.models.push({
          declaration: task,
          normalized,
          answers,
          installation: Some(installation),
          execution: None,
        })
        add_local_mock_account_task(subjects, normalized)
      }
    }
    Ok(())
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
  }
}

///|
/// The SDK's adopted Mock entrance has already checked the saved Account
/// profile (or created its current genesis). Retain that original identity
/// when lending the Project to this Journal; never infer it at dispatch.
fn NativeLocalRetainedProductOpening::retain_sdk_mock_project(
  self : Self,
  journal : NativeLocalJournalCapture,
) -> Unit {
  guard self.mock_project is Some(project) &&
    journal.original_resources is Some(resources) &&
    journal.original_host() is Some(host) else {
    return
  }
  project.account_profile = host.session.configuration.bootstrap_profile()
  resources.mock_project = Some(project)
}

///|
fn NativeLocalRetainedProductOpening::close_sdk_mock_project(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.mock_project is None && self.project_read_failure is None {
    return Ok(())
  }
  self.resources.stage(
    @arena.HostRead,
    () => {
      if self.project_read_failure is Some(failure) {
        match failure.retry_cleanup() {
          Ok(_) => self.project_read_failure = None
          Err(issue) => return Err(Filesystem(issue))
        }
      }
      if self.mock_project is Some(project) {
        project.model_environment = None
        while project.retired < project.models.length() {
          let model = project.models[project.retired]
          model.execution = None
          if model.installation is Some(installation) {
            guard @model.retire_original_model_mock(installation) is Ok(true) else {
              return Err(OriginalResourceScopePending)
            }
            model.installation = None
          }
          if @mock_model.retire_model_mock_answers(
              model.answers,
              model.declaration,
            )
            is Err(_) {
            return Err(OriginalResourceScopePending)
          }
          project.retired += 1
        }
        if project.profile is Some(profile) &&
          !@environment.retire_model_mock_profile(profile) {
          return Err(OriginalResourceScopePending)
        }
        self.mock_project = None
      }
      Ok(())
    },
    cleanup=true,
  )
}

///|
pub fn NativeLocalJournalCapture::sdk_mock_project_selected(
  self : Self,
) -> Bool {
  self.original_resources is Some(resources) &&
  resources.mock_project is Some(_)
}

///|
/// Adopt the exact Project checker and Model executions on the installation
/// Read. Its retained metadata stays with the Host, outside each request's
/// metadata loan. Saved-only openings can still observe their old Results.
pub fn NativeLocalJournalCapture::prepare_sdk_mock_model_adoption(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  capacity_policy : Json?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.original_resources is Some(resources) &&
    resources.mock_project is Some(project) &&
    !project.saved_only &&
    !project.models.is_empty() &&
    project.model_environment is None else {
    return Ok(())
  }
  self
  .with_original_read_owned(
    _ => {
      self.prepare_sdk_mock_model_adoption_in_original_read(
        project, runtime, capacity_policy,
      )
    },
    None,
    HostInstallation,
  )
  .bind(result => result)
  .map(value => {
    let (base, checked, bound) = value
    for index, model in project.models {
      model.execution = Some(bound[index])
    }
    project.model_environment = Some((base, checked))
  })
}

///|
fn NativeLocalJournalCapture::prepare_sdk_mock_model_adoption_in_original_read(
  self : Self,
  project : NativeLocalSdkMockProject,
  runtime : NativeLocalPackagedRuntime,
  capacity_policy : Json?,
) -> Result[
  (
    @checked.CheckEnvironment,
    @checked.CheckEnvironment,
    Array[(@environment.ModelExecutionContract, @model.AdmittedModelProvider)],
  ),
  NativeLocalAdoptionIssue,
] {
  let policy = match self.bind_adopted_sdk_run_policy_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    self.bind_adopted_sdk_runtime_in_original_read(
      runtime,
      policy,
      capacity_policy~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let context = match
    self
    .adopted_sdk_request_environment_in_original_read(policy)
    .bind(context => {
      self.registered_effect_request_environment_in_original_read(
        runtime,
        context,
        policy.effect_preparation_visibility(self),
      )
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (principal, _) = policy.subjects()
  let file = NativeLocalFileRun::new()
  defer file.retire_declarations()
  let base = match
    file.prepare_input_environment(self, runtime, context, principal) {
    Ok(value) => value
    Err(Authority(issue)) => return Err(issue)
    Err(_) => return Err(CustodyLost)
  }
  let (checked, bound_account) = match
    self.admit_mock_model_task_environment_in_original_read(
      base,
      principal,
      project.models.length(),
      index => project.models.get(index).bind(model => model.installation),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard project.account_profile == Some(bound_account) &&
    project.profile is Some(profile) &&
    @checked.checking_environment_model_tasks(checked) is Some(tasks) else {
    return Err(CustodyLost)
  }
  let bounds = @host.client_local_model_task_limits()
  let bound = Array(capacity=project.models.length())
  for model in project.models {
    guard model.installation is Some(installation) &&
      prepare_original_mock_model_execution(
        tasks,
        model.declaration,
        profile,
        model.normalized,
        installation,
        bounds,
      )
      is Ok(execution) else {
      return Err(CustodyLost)
    }
    bound.push(execution)
  }
  Ok((base, checked, bound))
}

///|
fn NativeLocalJournalCapture::borrow_adopted_sdk_mock_environment(
  self : Self,
  environment : @checked.CheckEnvironment,
  principal : String,
) -> Result[@checked.CheckEnvironment, NativeLocalFilePreparationIssue] {
  guard self.original_resources is Some(resources) &&
    resources.mock_project is Some(project) &&
    !project.models.is_empty() else {
    return Ok(environment)
  }
  guard project.account_profile is Some(account_profile) &&
    original_mock_account_matches(
      self.configuration_in_original_read(),
      account_profile,
    ) else {
    return Err(Authority(ForeignAccount))
  }
  guard project.model_environment is Some((base, checked)) &&
    @checked.checking_environment_matches_retained_base(base, environment) else {
    return Err(Authority(CustodyLost))
  }
  for model in project.models {
    if self.current_original_mock_task(principal, model.installation)
      is Err(issue) {
      return Err(Authority(issue))
    }
  }
  Ok(checked)
}

///|
/// Join the checked Task to the same opening-owned Mock installation that
/// published it. The actual Model Work still makes the current Account and
/// physical start decisions on its own original Run.
pub fn NativeLocalJournalCapture::prepare_sdk_mock_model_occurrence(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
) -> Result[
  (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
  NativeClientMockModelIssue,
] {
  guard @host.client_infer_occurrence_original_task(occurrence) is Some(task) else {
    return Err(ForeignOriginal)
  }
  self.select_sdk_mock_model_task_in_original_read(task)
}

///|
/// Select the existing Mock definition without entering Model Work.
pub fn NativeLocalJournalCapture::select_sdk_mock_model_task_in_original_read(
  self : Self,
  task : @environment.ModelTaskContract,
) -> Result[
  (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
  NativeClientMockModelIssue,
] {
  guard self.original_resources is Some(resources) &&
    resources.mock_project is Some(project) &&
    project.profile is Some(profile) &&
    project.account_profile is Some(account_profile) &&
    project.retired == 0 else {
    return Err(ForeignOriginal)
  }
  select_original_mock_model_task(
    task,
    profile,
    project.models,
    model => (model.declaration, Some(model.normalized)),
    model => {
      guard model.installation is Some(installation) &&
        model.execution is Some((execution, admitted)) else {
        return None
      }
      Some((installation, execution, admitted))
    },
    self.configuration_in_original_read(),
    account_profile,
  )
}
