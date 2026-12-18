///|
/// Locators and Task settings admitted from this Local installation's original
/// Project. The retained Journal Read still owns currentness and authorization.
pub struct NativeLocalRegisteredModelProject {
  priv registry : @host.ClientProjectModelRegistry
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
fn NativeLocalJournalCapture::read_registered_project_text(
  self : Self,
  path : String,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard registered_project_installation_file(path) is Some(file) else {
    return Err(CustodyLost)
  }
  self
  .selected_configuration_in_original_read(file)
  .bind(body => {
    let text = body.length().to_int64() * 2L
    guard self.fund_saved_result_read_metadata(text, text) else {
      return Err(ConfigurationLimit)
    }
    let wire = @utf8.decode(body) catch { _ => return Err(Encoding) }
    Ok(wire)
  })
}

///|
pub fn NativeLocalJournalCapture::read_registered_model_project_in_original_read(
  self : Self,
) -> Result[NativeLocalRegisteredModelProject, NativeLocalAdoptionIssue] {
  self
  .read_registered_project_text("actql.config.json")
  .bind(wire => {
    let parse = @host.client_project_model_environment_read_inventory(wire).bind(
      @execution.preparation_representation_cost,
    )
    guard parse is Some(bytes) &&
      self.fund_saved_result_read_metadata(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
    guard @host.admit_client_project_configuration(wire) is Ok(project) &&
      project.model_tasks_file() is Some(path) else {
      return Err(CustodyLost)
    }
    self
    .read_registered_project_text(path)
    .bind(registry => {
      @host.admit_funded_client_project_model_registry(
        registry,
        units => {
          guard @execution.preparation_representation_cost(units)
            is Some(amount) &&
            self.fund_saved_result_read_metadata(amount, amount) else {
            return Err(ConfigurationLimit)
          }
          Ok(())
        },
        _ => CustodyLost,
      ).map(registry => { registry, })
    })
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
  let mut path = None
  for index in 0..<registry.task_count() {
    if registry.task_at(index) is Some((original, file)) && original == name {
      path = Some(file)
      break
    }
  }
  guard path is Some(path) else { return Err(CustodyLost) }
  capture
  .read_registered_project_text(path)
  .bind(wire => {
    let format = if path.has_suffix(".json") { "json" } else { "yaml" }
    guard @environment.public_model_task_document_construction_extent(
        wire, format, limits,
      ).bind(units => {
        @execution.preparation_representation_cost(
          native_model_http_metadata_units(units),
        )
      })
      is Some(amount) &&
      capture.fund_saved_result_read_metadata(amount, amount) else {
      return Err(ConfigurationLimit)
    }
    guard @environment.read_public_model_task_document(wire, format, limits)
      is Ok(declaration) &&
      @environment.public_model_task_declaration_identity(declaration).0 == name &&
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
