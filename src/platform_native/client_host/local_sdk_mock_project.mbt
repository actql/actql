///|
priv struct NativeLocalSdkMockModel {
  declaration : @environment.PublicModelTaskDeclaration
  normalized : @environment.NormalizedPublicModelTask
  mut installation : @model.ModelMockInstallation?
  answers : @mock_model.ModelMockAnswers
}

///|
priv struct NativeLocalSdkMockProject {
  subjects : @authorization.LocalMockAccountSubjects
  targets : Array[(String, String)]
  sources : Array[LocalProjectMockSourceDeclaration]
  profile : @environment.ModelMockProfile?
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
  root : String,
  path : String,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard native_local_input_file_location(root, path, ordinary_file=false)
    is Some((directory, name)) else {
    return Err(InvalidInput)
  }
  match
    @bounded_files.read_project_text_in_current_read(
      directory,
      name,
      self.diagnostic_ceiling,
      bytes => self.fund_mock_project(384L + 2L * bytes, 65920L + 8L * bytes),
      primitives=self.root_primitives,
    ) {
    Ok(original) => Ok(original.wire())
    Err(issue) => {
      self.mock_project_read_failure = Some(issue)
      Err(CustodyLost)
    }
  }
}

///|
fn NativeLocalRetainedProductOpening::prepare_sdk_mock_project(
  self : Self,
  root : String,
  clock : () -> String,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.resources.stage(@arena.HostRead, () => {
    self.read_sdk_mock_project_in_original_read(root, clock)
  })
}

///|
fn NativeLocalRetainedProductOpening::read_sdk_mock_project_in_original_read(
  self : Self,
  root : String,
  clock : () -> String,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let limits = @host.client_local_model_task_limits()
  let fund = (retained, execution) => {
    self.fund_mock_project(retained, execution)
  }
  try {
    let project_wire = retained_product_value(
      self.mock_project_text(root, NATIVE_REGISTERED_MODEL_PROJECT_FILE),
    )
    guard @host.client_project_model_environment_read_inventory(project_wire).bind(
        @execution.preparation_representation_cost,
      )
      is Some(project_extent) &&
      fund(project_extent, project_extent) else {
      return Err(ConfigurationLimit)
    }
    guard native_local_select_project_metadata(project_wire, Some("mock"))
      is Ok((project, Some("mock"), _)) &&
      project.lock_file() is None &&
      project.connectors_file() is Some(connectors_name) &&
      project.mock_catalog_file() is Some(catalog_name) &&
      project.mock_data_file() is Some(data_name) &&
      native_local_project_absolute_path(root, data_name) is Some(data) else {
      return Err(UninstalledBootstrapProfile)
    }
    if self.parent_path.is_empty() {
      guard native_local_project_absolute_path(root, project.state_directory())
        is Some(state) else {
        return Err(InvalidInput)
      }
      self.parent_path = state
    }
    let connectors = retained_product_value(
      self.mock_project_text(root, connectors_name),
    )
    let catalog = retained_product_value(
      self.mock_project_text(root, catalog_name),
    )
    guard @host.client_project_connections_admission_construction_inventory(
        connectors,
      ).bind(@execution.preparation_representation_cost)
      is Some(connectors_extent) &&
      @host.client_project_catalog_admission_construction_inventory(catalog).bind(
        @execution.preparation_representation_cost,
      )
      is Some(catalog_extent) &&
      fund(
        connectors_extent + catalog_extent,
        connectors_extent + catalog_extent,
      ) else {
      return Err(ConfigurationLimit)
    }
    guard @host.admit_client_project_connections(connectors) is Ok(connections) &&
      @host.admit_client_project_catalog(catalog) is Ok(catalog) &&
      connections.count() == catalog.count() else {
      return Err(InvalidInput)
    }
    let declarations = Array(capacity=catalog.count())
    let reads = []
    let targets = []
    for index in 0..<catalog.count() {
      guard catalog.mock_source_at(connections, index)
        is Some((connection, provider, wire)) &&
        @rows.relation_public_projection_construction_inventory(wire).bind(
          @execution.preparation_representation_cost,
        )
        is Some(extent) &&
        fund(extent, extent) else {
        return Err(ConfigurationLimit)
      }
      guard prepare_local_project_file_declaration(
          connection,
          provider,
          catalog.original_wire(),
          wire,
          data,
          previous_writable_sources=Some(declarations),
          fund_ordered=Some(cost => {
            fund(
              @execution.execution_capacity_retained_bytes(cost),
              @execution.execution_capacity_execution_bytes(cost),
            )
          }),
        )
        is Ok(source) else {
        return Err(InvalidInput)
      }
      declarations.push(source)
      for view in source._retained_declaration.views {
        let subject = (connection, view.resource)
        if !reads.contains(subject) {
          reads.push(subject)
        }
      }
      for write in source._retained_writes {
        let subject = (connection, write.mapping.resource)
        if !targets.contains(subject) {
          targets.push(subject)
        }
      }
    }
    let (principal, preferred) = @host.client_local_product_default_control()
    let prepare = units => self.resources.prepare_account_construction(units)
    guard @authorization.local_mock_control_connection_prepared(
        preferred,
        None,
        None,
        reads,
        targets,
        prepare,
      )
      is Some(Ok(control_connection)) &&
      control_connection == preferred else {
      return Err(ForeignAccount)
    }
    let task_subjects = []
    let profile = match project.model_tasks_file() {
      None => {
        if project.mock_answer_count() != 0 {
          return Err(InvalidInput)
        }
        None
      }
      Some(_) => {
        guard @environment.install_model_mock_profile(limits) is Ok(profile) else {
          return Err(InvalidInput)
        }
        Some(profile)
      }
    }
    let selected : NativeLocalSdkMockProject = {
      subjects: {
        account_id: principal,
        principal,
        control_connection,
        sources: reads,
        model_tasks: task_subjects,
        request_target: None,
        update_target: None,
        signing_key_resource: None,
      },
      targets,
      sources: declarations,
      profile,
      models: [],
      retired: 0,
    }
    // Keep the profile and installed answer children on the opening before
    // the next fallible constructor. Their lifetime is only this opening.
    self.mock_project = Some(selected)
    if project.model_tasks_file() is Some(registry_name) &&
      profile is Some(profile) {
      let registry_wire = retained_product_value(
        self.mock_project_text(root, registry_name),
      )
      let registry = retained_product_value(
        @host.admit_funded_client_project_model_registry(
          registry_wire,
          units => {
            guard @execution.preparation_representation_cost(units)
              is Some(bytes) &&
              fund(bytes, bytes) else {
              return Err(ConfigurationLimit)
            }
            Ok(())
          },
          _ => NativeLocalAdoptionIssue::InvalidInput,
        ),
      )
      guard registry.task_count() == project.mock_answer_count() &&
        native_local_input_file_location(
          root,
          registry_name,
          ordinary_file=false,
        )
        is Some((registry_root, _)) else {
        return Err(InvalidInput)
      }
      for index in 0..<registry.task_count() {
        guard registry.task_at(index) is Some((name, path)) else {
          return Err(InvalidInput)
        }
        let mut answer_path = None
        for answer in 0..<project.mock_answer_count() {
          if project.mock_answer_at(answer) is Some((selector, file)) &&
            selector == name {
            answer_path = Some(file)
          }
        }
        guard answer_path is Some(answer_path) else { return Err(InvalidInput) }
        let wire = retained_product_value(
          self.mock_project_text(registry_root, path),
        )
        let task = retained_product_value(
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
                Err(ConfigurationLimit)
              }
            },
            InvalidInput,
            ConfigurationLimit,
          ),
        )
        guard @environment.public_model_task_declaration_identity(task).0 ==
          name &&
          @host.select_client_project_model_task(
            registry,
            task,
            limits.max_work,
          )
          is Ok(_) &&
          @environment.public_model_task_normalization_construction_extent(
            task, limits,
          )
          .map(native_model_http_metadata_units)
          .bind(@execution.preparation_representation_cost)
          is Some(extent) &&
          fund(extent, extent) &&
          @environment.normalize_public_mock_model_task(task, profile, limits)
          is Ok(normalized) else {
          return Err(InvalidInput)
        }
        let answer_wire = retained_product_value(
          self.mock_project_text(root, answer_path),
        )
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
          return Err(InvalidInput)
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
        })
        task_subjects.push(
          @environment.normalized_public_model_task_materials(normalized).1,
        )
      }
    }
    Ok(())
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
  }
}

///|
fn NativeLocalRetainedProductOpening::close_sdk_mock_project(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.mock_project is None && self.mock_project_read_failure is None {
    return Ok(())
  }
  self.resources.stage(
    @arena.HostRead,
    () => {
      if self.mock_project_read_failure is Some(failure) {
        match failure.retry_cleanup() {
          Ok(_) => self.mock_project_read_failure = None
          Err(issue) => return Err(Filesystem(issue))
        }
      }
      if self.mock_project is Some(project) {
        while project.retired < project.models.length() {
          let model = project.models[project.retired]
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
/// Join the checked Task to the same opening-owned Mock installation that
/// published it. The actual Model Work still makes the current Account and
/// physical start decisions on its own original Run.
pub fn NativeLocalJournalCapture::prepare_sdk_mock_model_occurrence(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
) -> Result[
  (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
  NativeClientMockModelIssue,
] {
  guard self.original_resources is Some(resources) &&
    resources.mock_project is Some(project) &&
    project.profile is Some(profile) &&
    @host.client_infer_occurrence_original_task(occurrence) is Some(task) &&
    self.configuration_in_original_read() is Ok(account) &&
    account.bootstrap_profile() ==
    Some(@authorization.local_mock_profile_identity()) &&
    project.models
    .iter()
    .find_first(model => {
      @environment.normalized_public_mock_model_task_matches_task(
        model.normalized,
        model.declaration,
        profile,
        task,
      )
    })
    is Some(model) &&
    model.installation is Some(installation) else {
    return Err(ForeignOriginal)
  }
  guard @environment.model_mock_execution_materials(
      profile,
      model.normalized,
      limits,
    )
    is Ok((wire, cid, retry, _, backoff, _)) &&
    @environment.read_model_execution_contract(
      task,
      @utf8.encode(wire),
      cid,
      limits.bodies,
      limits.max_work,
    )
    is Ok(execution) &&
    @environment.model_mock_execution_matches(
      profile,
      model.normalized,
      execution,
    ) else {
    return Err(ForeignOriginal)
  }
  let (_, _, prompt, _) = @environment.normalized_public_model_task_materials(
    model.normalized,
  )
  guard @model.read_original_model_mock_dependencies(
      installation,
      execution,
      Some(@utf8.encode(prompt)),
      Some(@utf8.encode(retry)),
      Some(@utf8.encode(backoff)),
      limits.bodies,
      limits.max_work,
    )
    is Ok(dependencies) &&
    @model.admit_original_model_mock_provider(
      installation, execution, dependencies,
    )
    is Ok(admitted) &&
    @model.admitted_model_provider_for(admitted, execution) is Some(provider) else {
    return Err(ForeignOriginal)
  }
  Ok((execution, MockModel(profile, provider)))
}
