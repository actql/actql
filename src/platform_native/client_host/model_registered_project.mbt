///|
/// Locators and Task settings admitted from this Local installation's original
/// Project. The retained Journal Read still owns currentness and authorization.
pub struct NativeLocalRegisteredModelProject {
  priv registry : @host.ClientProjectModelRegistry
  priv registry_file : String
}

///|
pub struct NativeLocalRegisteredProjectTask {
  priv registry : @host.ClientProjectModelRegistry
  priv declaration : @environment.PublicModelTaskDeclaration
  priv selection : @host.ClientProjectModelTaskSelection
}

///|
fn registered_project_installation_file(locator : String) -> String? {
  let file = if locator.has_prefix("./") {
    locator[2:].to_owned()
  } else {
    locator
  }
  if local_adoption_name(file) {
    Some(file)
  } else {
    None
  }
}

///|
const NATIVE_REGISTERED_MODEL_PROJECT_FILE = "actql.config.json"

///|
fn registered_project_text(
  body : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[String, NativeLocalAdoptionIssue] {
  let text = body.length().to_int64() * 2L
  guard fund(text, text) else { return Err(ConfigurationLimit) }
  let wire = @utf8.decode(body) catch { _ => return Err(Encoding) }
  Ok(wire)
}

///|
fn read_native_registered_model_project(
  read : (String) -> Result[String, NativeLocalAdoptionIssue],
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeLocalRegisteredModelProject, NativeLocalAdoptionIssue] {
  read(NATIVE_REGISTERED_MODEL_PROJECT_FILE).bind(wire => {
    let parse = @host.client_project_model_environment_read_inventory(wire).bind(
      @execution.preparation_representation_cost,
    )
    guard parse is Some(bytes) && fund(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
    guard @host.admit_client_project_configuration(wire) is Ok(project) &&
      project.model_tasks_file().bind(registered_project_installation_file)
      is Some(registry_file) else {
      return Err(CustodyLost)
    }
    read(registry_file).bind(body => {
      @host.admit_funded_client_project_model_registry(
        body,
        units => {
          guard @execution.preparation_representation_cost(units)
            is Some(amount) &&
            fund(amount, amount) else {
            return Err(ConfigurationLimit)
          }
          Ok(())
        },
        _ => CustodyLost,
      ).map(registry => { registry, registry_file, })
    })
  })
}

///|
pub fn NativeLocalJournalCapture::read_registered_model_project_in_original_read(
  self : Self,
) -> Result[NativeLocalRegisteredModelProject, NativeLocalAdoptionIssue] {
  let fund = (retained, execution) => {
    self.fund_saved_result_read_metadata(retained, execution)
  }
  read_native_registered_model_project(
    name => {
      self
      .selected_configuration_in_original_read(name)
      .bind(body => registered_project_text(body, fund))
    },
    fund,
  )
}

///|
fn NativeLocalRegisteredModelProject::registered_task_file(
  self : Self,
  name : String,
) -> String? {
  for index in 0..<self.registry.task_count() {
    if self.registry.task_at(index) is Some((original, file)) &&
      original == name {
      return registered_project_installation_file(file)
    }
  }
  None
}

///|
/// Admit the full constructor peak in the caller's working window. Only the
/// parsed Task and its checked contracts contribute to the retained quota.
pub fn[E] read_funded_native_model_task_document(
  wire : String,
  format : String,
  limits : @environment.ModelTaskLimits,
  fund : (Int64, Int64) -> Result[Unit, E],
  invalid : E,
  capacity : E,
) -> Result[@environment.PublicModelTaskDeclaration, E] {
  guard @environment.public_model_task_document_construction_extent(
      wire, format, limits,
    ).bind(extent => {
      @execution.preparation_representation_cost(
        native_model_http_metadata_units(extent),
      )
    })
    is Some(peak) else {
    return Err(capacity)
  }
  fund(0L, peak).bind(_ => {
    guard @environment.read_public_model_task_document(wire, format, limits)
      is Ok(original) else {
      return Err(invalid)
    }
    guard @environment.public_model_task_declaration_retained_extent(original).bind(extent => {
          @execution.preparation_representation_cost(
            native_model_http_metadata_units(extent),
          )
        },
      )
      is Some(retained) &&
      retained <= peak else {
      return Err(capacity)
    }
    fund(retained, retained).map(_ => original)
  })
}

///|
pub fn NativeLocalRegisteredModelProject::select_task_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  name : String,
  limits : @environment.ModelTaskLimits,
) -> Result[NativeLocalRegisteredProjectTask, NativeLocalAdoptionIssue] {
  let registry = self.registry
  guard self.registered_task_file(name) is Some(path) else {
    return Err(CustodyLost)
  }
  capture
  .selected_configuration_in_original_read(path)
  .bind(body => {
    registered_project_text(body, (retained, execution) => {
      capture.fund_saved_result_read_metadata(retained, execution)
    })
  })
  .bind(wire => {
    let format = if path.has_suffix(".json") { "json" } else { "yaml" }
    read_funded_native_model_task_document(
      wire,
      format,
      limits,
      (retained, working) => {
        if capture.fund_saved_result_read_metadata(retained, working) {
          Ok(())
        } else {
          Err(ConfigurationLimit)
        }
      },
      CustodyLost,
      ConfigurationLimit,
    )
  })
  .bind(declaration => {
    guard @environment.public_model_task_declaration_identity(declaration).0 ==
      name &&
      @host.select_client_project_model_task(
        registry,
        declaration,
        limits.max_work,
      )
      is Ok(selection) else {
      return Err(CustodyLost)
    }
    Ok({ registry, declaration, selection, })
  })
}

///|
pub fn NativeLocalRegisteredProjectTask::route(
  self : Self,
) -> (String, String?)? {
  @host.client_project_model_task_selection_for(
    self.selection,
    self.registry,
    self.declaration,
  ).map(selection => (selection.0, selection.1))
}

///|
pub fn NativeLocalRegisteredProjectTask::credential(
  self : Self,
  provider : String,
  selector : String,
  reference : String,
) -> (String, String)? {
  @host.client_project_registered_model_credential(
    self.selection,
    self.registry,
    self.declaration,
    provider,
    selector,
    reference,
  )
}

///|
pub fn NativeLocalRegisteredProjectTask::normalize(
  self : Self,
  defaults : @host.ClientModelProviderDefaults,
  limits : @environment.ModelTaskLimits,
) -> Result[@environment.NormalizedPublicModelTask, @environment.ModelTaskIssue] {
  @host.normalize_client_project_model_task(
    self.selection,
    self.registry,
    self.declaration,
    defaults,
    limits,
  )
}

///|
/// Selected from the current adopted Project and the original checked Task.
pub struct NativeLocalRegisteredModelMaterials {
  task : @environment.ModelTaskContract
  response : @environment.ModelResponseProfile
  execution : @environment.ModelExecutionContract
  dependencies : @environment.SingleAttemptModelDependencies
  policy_file : String
}

///|
/// Select the funded profile and execution files for the exact Task and provider.
pub fn NativeLocalJournalCapture::read_registered_model_materials_in_original_read(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
  saved~ : @environment.ModelExecutionContract? = None,
) -> Result[NativeLocalRegisteredModelMaterials?, NativeClientModelHttpIssue] {
  guard @host.client_infer_occurrence_original_task(occurrence) is Some(task) else {
    return Err(ForeignOriginal)
  }
  let (task_id, _, _) = @environment.model_task_identity(task)
  let provider = @environment.model_task_connector(task)
  self
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    guard host.session.retained_product is Some(owner) &&
      owner.operator_registered_model_installations() is Some(models) &&
      models
      .iter()
      .find_first(model => {
        model.task_id == task_id && model.provider_id == provider
      })
      is Some(model) else {
      return Ok(Ok(None))
    }
    let files = host.session.settings.files
    guard files.iter().find_first(file => file.name == model.response_profile)
      is Some(response_file) &&
      files.iter().find_first(file => file.name == model.execution_file)
      is Some(materials) else {
      return Err(CustodyLost)
    }
    let policy_file = model.policy_file
    let response = match
      read_original_model_response_profile(
        response_file,
        model.response_profile_cid,
        limits,
        operations,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    read_original_model_execution_materials(
      materials, occurrence, limits, operations, saved,
    ).map(result => {
      result.map(pair => {
        let (execution, dependencies) = pair
        Some({ task, response, execution, dependencies, policy_file, })
      })
    })
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(result => result)
}
