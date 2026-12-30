///|
/// Select from the adopted task declarations before looking up a particular
/// execution. A physical transport by itself is not a Model registration.
#derive(Eq, Debug)
pub enum NativeLocalModelRoute {
  MockRoute
  OperatorRoute
  ConflictingRegistrations
}

///|
pub struct NativeLocalModelRegistrations {
  priv mock : @environment.ModelMockProfile?
  http : ArrayView[LocalModelHttpInstallationSettings]
}

///|
pub fn[T] native_local_model_registrations(
  project : (@environment.ModelMockProfile?, Array[T])?,
  http : ArrayView[LocalModelHttpInstallationSettings],
) -> NativeLocalModelRegistrations {
  let mock = match project {
    Some((profile, models)) if !models.is_empty() => profile
    _ => None
  }
  { mock, http, }
}

///|
pub fn NativeLocalJournalCapture::model_registrations(
  self : Self,
  http : ArrayView[LocalModelHttpInstallationSettings],
) -> NativeLocalModelRegistrations {
  native_local_model_registrations(
    self.original_resources
    .bind(resources => resources.mock_project)
    .map(project => (project.profile, project.models)),
    http,
  )
}

///|
pub fn NativeLocalModelRegistrations::select(
  self : Self,
  kind : @local.ClientRequestComputationKind,
) -> NativeLocalModelRoute {
  if self.mock is None {
    return OperatorRoute
  }
  if self.http.is_empty() {
    return MockRoute
  }
  if kind == @local.Effect {
    ConflictingRegistrations
  } else {
    OperatorRoute
  }
}

///|
pub fn NativeLocalModelRegistrations::pure_route(
  self : Self,
  http_available~ : Bool,
  registered_available~ : Bool,
) -> NativeLocalModelRoute? {
  match self.select(@local.Pure) {
    MockRoute => Some(MockRoute)
    OperatorRoute if (!self.http.is_empty() && http_available) ||
      registered_available => Some(OperatorRoute)
    OperatorRoute | ConflictingRegistrations => None
  }
}

///|
/// No Model is selected for an Effect that has no INFER. An absent count
/// cannot establish a conflict in a checked Program.
pub fn NativeLocalModelRegistrations::effect_route(
  self : Self,
  count : Int32?,
  http_available~ : Bool,
) -> Result[NativeLocalModelRoute?, NativeLocalEffectCompilationIssue] {
  guard count is Some(size) && size >= 0 else {
    return Err(PreparationRequired)
  }
  if size == 0 {
    return Ok(None)
  }
  match self.select(@local.Effect) {
    ConflictingRegistrations => Err(ModelRegistrationConflict)
    OperatorRoute if self.http.is_empty() || !http_available =>
      Err(ModelWorkUnavailable)
    route => Ok(Some(route))
  }
}

///|
/// Only a dispatching operator claim needs a fresh provider. Settled
/// completion uses the saved provider evidence without acquiring that claim.
fn NativeLocalModelRegistrations::resume_http(
  self : Self,
  kind : @local.ClientRequestComputationKind,
) -> Result[
  ArrayView[LocalModelHttpInstallationSettings],
  NativeSavedModelWorkIssue,
] {
  match self.select(kind) {
    OperatorRoute => Ok(self.http)
    MockRoute | ConflictingRegistrations => Err(SavedModelGraphUnavailable)
  }
}

///|
pub struct NativeStaticModelSettings {
  priv runtime : NativeLocalPackagedRuntime?
  priv registrations : NativeLocalModelRegistrations
  priv mock : (@environment.ModelTaskContract) -> @environment.ModelExecutionContract?
  priv listings : NativeLocalListingOrigins
  priv registered : ((String) -> String?)?
  priv portable : (() -> Array[NativeModelHttpConfiguration]?)?
}

///|
pub fn NativeLocalModelRegistrations::static_settings(
  self : Self,
  runtime~ : NativeLocalPackagedRuntime?,
  mock~ : (@environment.ModelTaskContract) -> @environment.ModelExecutionContract?,
  listings~ : NativeLocalListingOrigins,
  registered~ : ((String) -> String?)?,
  portable~ : (() -> Array[NativeModelHttpConfiguration]?)?,
) -> NativeStaticModelSettings {
  { registrations: self, runtime, mock, listings, registered, portable, }
}

///|
pub(all) enum NativeStaticModelIssue {
  StaticUnavailable
  StaticConflict
  StaticPortable
  StaticKeyed
  StaticBounds
  StaticRequest(NativeClientSubmittedPreparationIssue)
  StaticReturn
  StaticConfiguration(NativeClientModelHttpIssue)
  StaticOccurrence(NativeOriginalModelHttpExecutionIssue)
  StaticGraph(@local.ClientRequestProgramPlanIssue)
  StaticScope(String)
}

///|
priv struct StaticModelRead {
  journal : NativeLocalJournalCapture
  settings : NativeStaticModelSettings
  http_plan : NativeModelHttpPlan
  mut configurations : Array[NativeModelHttpConfiguration]?
}

///|
fn StaticModelRead::select(
  self : Self,
  task : @environment.ModelTaskContract,
  kind : @local.ClientRequestComputationKind,
  route : NativeLocalModelRoute,
  occurrence : @host.ClientInferOccurrence?,
) -> Result[@environment.ModelExecutionContract?, NativeStaticModelIssue] {
  let settings = self.settings
  let limits = @host.client_local_model_task_limits()
  let effect = kind == @local.Effect
  if route is ConflictingRegistrations {
    return Err(StaticConflict)
  }
  if route is MockRoute {
    guard (settings.mock)(task) is Some(execution) else {
      return Err(StaticUnavailable)
    }
    return Ok(Some(execution))
  }
  if !effect {
    match
      self.journal.select_registered_model_execution_in_original_read(
        task,
        limits,
        settings.registered,
      ) {
      Ok(Some(execution)) => return Ok(Some(execution))
      Ok(None) => ()
      Err(issue) => return Err(StaticConfiguration(issue))
    }
  }
  let configs = match self.configurations {
    Some(configs) => configs
    None => {
      let configs = if !effect && settings.portable is Some(project) {
        guard project() is Some(selected) else { return Err(StaticPortable) }
        selected
      } else {
        let described = settings.registrations.http
        guard settings.runtime is Some(runtime) &&
          (
            runtime.has_model_http_transport() ||
            runtime.command_model_http_member is Some(_)
          ) &&
          !described.is_empty() else {
          return Err(StaticUnavailable)
        }
        match
          self.journal.read_original_model_http_configurations(
            described, limits,
          ) {
          Ok(read) => read
          Err(issue) => return Err(StaticConfiguration(issue))
        }
      }
      self.configurations = Some(configs)
      configs
    }
  }
  if occurrence is Some(original) {
    return self.journal
      .select_original_model_http_execution(
        self.http_plan,
        original,
        configs,
        limits,
      )
      .map(value => Some(value.execution_contract()))
      .map_err(issue => StaticOccurrence(issue))
  }
  guard self.journal.check_original_model_http_task_in_original_read(
    task, configs, limits,
  ) else {
    return Err(StaticUnavailable)
  }
  Ok(None)
}

///|
pub fn[I] NativeLocalJournalCapture::checked_static_model_tasks(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  settings : NativeStaticModelSettings,
) -> Bool {
  let read : StaticModelRead = {
    journal: self,
    settings,
    http_plan: { configurations: None, },
    configurations: None,
  }
  @local.request_checked_model_tasks_available(
    parent,
    input,
    (task, effect) => {
      let kind = if effect { @local.Effect } else { @local.Pure }
      read.select(task, kind, settings.registrations.select(kind), None)
      is Ok(_)
    },
    lookup=effect_lookup_selection(settings.listings),
    direct_effect_sources_only=settings.registrations.select(@local.Effect)
      is OperatorRoute,
  )
}

///|
pub fn[I] borrow_static_model_occurrences(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  kind : @local.ClientRequestComputationKind,
  retain : (NativeClientSubmittedRequestBody?) -> Unit,
) -> Result[(Array[@host.ClientInferOccurrence], Bool), NativeStaticModelIssue] {
  let body = match borrow_native_client_request_plan_input(parent, input) {
    Ok(value) => value
    Err(issue) => return Err(StaticRequest(issue))
  }
  retain(Some(body))
  match body {
    Effect(borrow) if kind == @local.Effect => {
      guard @resources.preparation_body_borrow_value(borrow) is Some(prepared) &&
        @host.prepared_client_effect_infer_occurrences(prepared)
        is Some(occurrences) else {
        return Err(StaticUnavailable)
      }
      Ok((occurrences, false))
    }
    Program(borrow) if kind == @local.Pure => {
      guard @resources.preparation_body_borrow_value(borrow) is Some(prepared) &&
        @host.prepared_client_composed_infer_count(prepared) is Some(count) else {
        return Err(StaticUnavailable)
      }
      if count == 0 {
        return Ok(([], false))
      }
      borrow_original_local_model_plan(parent, input, body, prepared, retain)
      .map(value => (value, @host.prepared_client_has_checked_sources(prepared)))
      .map_err(issue => {
        match issue {
          ModelPlanBodyReturn(_) => StaticReturn
          ModelPlanRequest(issue) => StaticRequest(RequestPreparation(issue))
          ModelPlanUnavailable => StaticUnavailable
        }
      })
    }
    _ => Err(StaticUnavailable)
  }
}

///|
pub fn[I] NativeLocalJournalCapture::static_model_graphs(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  kind : @local.ClientRequestComputationKind,
  borrowed : (Array[@host.ClientInferOccurrence], Bool),
  settings : NativeStaticModelSettings,
  contracts : @local.ClientInstalledSequenceContracts,
  in_preparation : (() -> Result[Unit, NativeStaticModelIssue]) -> Result[
    Unit,
    NativeStaticModelIssue,
  ],
) -> Result[Array[@host.ClientInferPlanGraph], NativeStaticModelIssue] {
  let (occurrences, has_source) = borrowed
  let read : StaticModelRead = {
    journal: self,
    settings,
    http_plan: { configurations: None, },
    configurations: None,
  }
  let route = settings.registrations.select(kind)
  if kind == @local.Effect &&
    route is OperatorRoute &&
    !occurrences.is_empty() &&
    !@host.client_model_sources_fit_direct_capture(
      occurrences[:],
      lookup=effect_lookup_selection(settings.listings),
    ) {
    return Err(StaticKeyed)
  }
  let graphs = []
  for index, occurrence in occurrences {
    guard @host.client_infer_occurrence_original_task(occurrence) is Some(task) else {
      return Err(StaticUnavailable)
    }
    let execution = match read.select(task, kind, route, Some(occurrence)) {
      Ok(Some(execution)) => execution
      Ok(None) => return Err(StaticUnavailable)
      Err(issue) => return Err(issue)
    }
    let prepared = in_preparation(() => {
      let count = if index == 0 { occurrences.length() } else { 0 }
      if kind == @local.Pure {
        return prepare_native_model_request_graph(
            parent, input, occurrence, execution, contracts, count, has_source,
          )
          .map(pair => graphs.push(pair.0))
          .map_err(issue => {
            match issue {
              GraphPlan(issue) => StaticGraph(issue)
              _ => StaticBounds
            }
          })
      }
      let keyed_native_profile = match
        native_local_effect_keyed_model_profile(occurrence, settings.listings) {
        Ok(profile) => profile
        Err(_) => return Err(StaticKeyed)
      }
      prepare_file_effect_graph_and_bounds(
        parent, input, occurrence, execution, contracts, count, route, keyed_native_profile,
      )
      .map(pair => graphs.push(pair.0))
      .map_err(issue => {
        match issue {
          Graph(issue) => StaticGraph(issue)
          _ => StaticBounds
        }
      })
    })
    if prepared is Err(issue) {
      return Err(issue)
    }
  }
  Ok(graphs)
}
