///|
/// Intake limits for the original Local Project's Model declarations. These
/// bounds cover document reading and parsing before provider admission.
pub fn client_local_model_task_limits() -> @environment.ModelTaskLimits {
  {
    bodies: {
      max_bytes: 65536,
      max_nodes: 4096,
      max_depth: 16,
      max_members: 4096,
    },
    contracts: { max_nodes: 4096, max_depth: 16, max_text_bytes: 65536, },
    max_work: 1000000,
  }
}

///|
/// Original project/Task DATA correspondence. Provider installation/currentness
/// and physical policy/funding remain with their existing Owners.
struct ClientProjectModelTaskSelection {
  registry : ClientProjectModelRegistry
  task : @environment.PublicModelTaskDeclaration
  task_file : String
  provider : String
  provider_kind : String
  credential_environment : String?
  model : String?
  work : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ClientProjectModelTaskSelectionIssue {
  InvalidLimits
  WorkLimit
  TaskUnavailable
  ProviderUnavailable
  ForeignOriginal
  InvalidDefaults(@environment.ModelProviderDefaultsResolutionIssue)
}

///|
/// Select the complete explicit pair or the original registry's default.
/// Check the registered task name and provider in the same retained registry;
/// no credential, configuration alias, filesystem or Provider is consulted.
pub fn select_client_project_model_task(
  registry : ClientProjectModelRegistry,
  task : @environment.PublicModelTaskDeclaration,
  max_work : Int32,
) -> Result[
  ClientProjectModelTaskSelection,
  ClientProjectModelTaskSelectionIssue,
] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let name = @environment.public_model_task_declaration_identity(task).0
  let mut work = 0
  let mut task_file = None
  for (candidate, file) in registry.tasks {
    for amount in [1, candidate.length(), name.length()] {
      if amount > max_work - work {
        return Err(WorkLimit)
      }
      work += amount
    }
    if candidate == name {
      task_file = Some(file)
      break
    }
  }
  guard task_file is Some(task_file) else { return Err(TaskUnavailable) }
  let (provider, model) = match
    @environment.public_model_task_declaration_model(task) {
    Some((provider, model)) => (provider, Some(model))
    None =>
      match registry.default_provider {
        Some(provider) => (provider, None)
        None => return Err(ProviderUnavailable)
      }
  }
  for (candidate, provider_kind, credential_environment) in registry.providers {
    for amount in [1, candidate.length(), provider.length()] {
      if amount > max_work - work {
        return Err(WorkLimit)
      }
      work += amount
    }
    if candidate == provider {
      return Ok({
        registry,
        task,
        task_file,
        provider,
        provider_kind,
        credential_environment,
        model,
        work,
      })
    }
  }
  Err(ProviderUnavailable)
}

///|
/// Project only through the exact originally checked pair. Equal separately
/// decoded registry/Task DATA does not replace these nominal originals.
pub fn client_project_model_task_selection_for(
  value : ClientProjectModelTaskSelection,
  registry : ClientProjectModelRegistry,
  task : @environment.PublicModelTaskDeclaration,
) -> (String, String?, String)? {
  if !physical_equal(value.registry, registry) ||
    !physical_equal(value.task, task) {
    None
  } else {
    Some((value.provider, value.model, value.task_file))
  }
}

///|
/// Lend the selected Project credential reference to this exact registered
/// route. Registration metadata can only agree with the Project reference.
pub fn client_project_registered_model_credential(
  selection : ClientProjectModelTaskSelection,
  registry : ClientProjectModelRegistry,
  task : @environment.PublicModelTaskDeclaration,
  provider : String,
  model : String,
  registered_reference : String,
) -> (String, String)? {
  guard client_project_model_task_selection_for(selection, registry, task)
    is Some((chosen_provider, chosen_model, _)) &&
    chosen_provider == provider &&
    (chosen_model is None || chosen_model == Some(model)) &&
    selection.credential_environment is Some(reference) &&
    @http.valid_model_http_credential_environment(reference) &&
    reference == registered_reference else {
    return None
  }
  Some((selection.provider_kind, reference))
}

///|
pub fn client_project_model_task_selection_usage(
  value : ClientProjectModelTaskSelection,
) -> Int32 {
  value.work
}

///|
/// Bind resolved generation to the same original registry/Task and provider
/// configuration. This is still DATA, never installation or dispatch authority.
pub fn resolve_client_project_model_task_defaults(
  selection : ClientProjectModelTaskSelection,
  registry : ClientProjectModelRegistry,
  task : @environment.PublicModelTaskDeclaration,
  defaults : ClientModelProviderDefaults,
  max_work : Int32,
) -> Result[
  @environment.ResolvedModelProviderDefaults,
  ClientProjectModelTaskSelectionIssue,
] {
  if !physical_equal(selection.registry, registry) ||
    !physical_equal(selection.task, task) ||
    selection.provider != defaults.provider_id {
    return Err(ForeignOriginal)
  }
  let tokens = @environment.public_model_task_declaration_limits(task).1
  resolve_client_model_provider_defaults(
    defaults,
    selection.model,
    tokens,
    max_work,
  ).map_err(issue => {
    ClientProjectModelTaskSelectionIssue::InvalidDefaults(issue)
  })
}

///|
/// The same original selection and installed configuration DATA supply all
/// normalization inputs. A Host cannot splice a different provider's profile
/// or re-resolve a current registry while emitting the saved Task materials.
pub fn normalize_client_project_model_task(
  selection : ClientProjectModelTaskSelection,
  registry : ClientProjectModelRegistry,
  task : @environment.PublicModelTaskDeclaration,
  defaults : ClientModelProviderDefaults,
  limits : @environment.ModelTaskLimits,
) -> Result[@environment.NormalizedPublicModelTask, @environment.ModelTaskIssue] {
  let root = @environment.public_model_task_declaration_original(task)
  let resolved = match
    resolve_client_project_model_task_defaults(
      selection,
      registry,
      task,
      defaults,
      limits.max_work,
    ) {
    Ok(value) => value
    // Public declarations admit only positive safe integers. With the exact
    // registry and Task above, only the selected model ceiling can reject one.
    Err(InvalidDefaults(InvalidTaskOutputTokens)) if defaults.profile
      is Some(profile) &&
      @environment.public_model_task_output_limit_cid(
        task,
        profile,
        selection.provider,
        limits,
      )
      is Some(cid) =>
      return Err({
        kind: @environment.SelectedModelOutputLimit(cid),
        source: Some(root),
      })
    Err(_) =>
      return Err({ kind: @environment.ReferenceMismatch, source: Some(root), })
  }
  guard defaults.profile is Some(profile) else {
    return Err({ kind: @environment.ReferenceMismatch, source: Some(root), })
  }
  let work = @environment.resolved_model_provider_defaults_work(resolved)
  let remaining = { ..limits, max_work: limits.max_work - work, }
  @environment.normalize_public_model_task(
    task,
    profile,
    resolved,
    selection.provider,
    remaining,
  )
}
