///|
/// The already admitted Model scopes and their original read and output
/// loans. Both entry points keep this owner until Work and settlement retire.
pub struct NativeLocalModelReadOwnership {
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  graphs : Array[@host.ClientInferPlanGraph]
  scopes : Array[@host.ClientModelReadScope]
  reads : Array[@host.ClientModelReadPreparation?]
  completions : Array[@infer.OutputUse?]
  mut returned : Bool
}

///|
pub fn native_local_model_read_ownership(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graphs : Array[@host.ClientInferPlanGraph],
  scopes : Array[@host.ClientModelReadScope],
) -> NativeLocalModelReadOwnership {
  {
    compiled,
    definition,
    graphs,
    scopes,
    reads: Array::make(scopes.length(), None),
    completions: Array::make(scopes.length(), None),
    returned: false,
  }
}

///|
pub fn NativeLocalModelReadOwnership::graphs(
  self : Self,
) -> Array[@host.ClientInferPlanGraph] {
  self.graphs
}

///|
pub fn NativeLocalModelReadOwnership::compiled(
  self : Self,
) -> @host.ClientCompiledRun {
  self.compiled
}

///|
pub fn NativeLocalModelReadOwnership::definition(
  self : Self,
) -> @publication.PublicationContract {
  self.definition
}

///|
pub fn NativeLocalModelReadOwnership::scope(
  self : Self,
  index : Int32,
) -> @host.ClientModelReadScope? {
  self.scopes.get(index)
}

///|
pub fn NativeLocalModelReadOwnership::completions(
  self : Self,
) -> Array[@infer.OutputUse?] {
  self.completions
}

///|
pub fn NativeLocalModelReadOwnership::open(
  self : Self,
  index : Int32,
  work : NativeClientMockModelWork,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  inputs : Array[@compute_local.ManagedProviderInput],
  sources~ : @host.ClientInferComposedSources? = None,
) -> Result[@infer.Execution, NativeClientMockModelIssue] {
  guard self.scopes.get(index) is Some(scope) && self.reads[index] is None else {
    return Err(ForeignOriginal)
  }
  work.open_with_original_model_scope(
    scope,
    prefix,
    suffix,
    inputs,
    read => self.reads[index] = Some(read),
    sources~,
  )
}

///|
pub fn NativeLocalModelReadOwnership::retain_completed(
  self : Self,
  index : Int32,
  active : @infer.Execution,
) -> Bool {
  guard self.completions.get(index) is Some(None) &&
    @infer.acquire_output(active) is Some(held) else {
    return false
  }
  self.completions[index] = Some(held)
  true
}

///|
pub fn NativeLocalModelReadOwnership::release_completions(self : Self) -> Unit {
  for index, held in self.completions {
    if held is Some(held) {
      ignore(@infer.release_output(held))
      self.completions[index] = None
    }
  }
}

///|
pub fn NativeLocalModelReadOwnership::close(
  self : Self,
) -> Result[Bool, @host.ClientModelReadPreparationIssue] {
  if self.returned {
    return Ok(true)
  }
  @host.finish_client_model_work_reads(
    self.compiled,
    self.definition,
    self.graphs,
    self.scopes,
    self.reads,
    true,
  ).map(returned => {
    self.returned = returned
    returned
  })
}

///|
/// Bind the selected checked Model occurrence to its original task.
pub fn NativeLocalModelReadOwnership::scheduled_driver(
  self : Self,
  bind : (Int32) -> @local.LocalScheduledModelDriver?,
) -> @local.LocalScheduledModelDriver {
  (task, operations) => {
    let mut selected = None
    for index, graph in self.graphs {
      if @host.client_infer_occurrence_coordinates(graph.occurrence).0 == task {
        if selected is Some(_) {
          return Some(_ => Err(UnsupportedGraph))
        }
        selected = Some(index)
      }
    }
    guard selected is Some(index) else { return None }
    guard bind(index) is Some(driver) else {
      return Some(_ => Err(UnsupportedGraph))
    }
    driver(task, operations)
  }
}

///|
/// Open the Model Read scopes under the same checked Request and keep the
/// single and grouped cases on their original admission methods.
pub fn[Input] prepare_original_model_read_ownership(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  plan : @local.ClientInstalledManagedModelPlan,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graphs : Array[@host.ClientInferPlanGraph],
  quantities : @resources.QuantityAmounts,
) -> Result[
  NativeLocalModelReadOwnership,
  @local.ClientInstalledManagedRunIssue,
] {
  let scopes = if graphs.length() == 1 {
    @local.prepare_request_model_read_scope(
      parent,
      input,
      plan,
      quantity_limits=Some(quantities),
    ).map(scope => [scope])
  } else {
    @local.prepare_request_models_read_scopes(
      parent,
      input,
      plan,
      quantity_limits=Some(quantities),
    )
  }
  scopes.map(scopes => {
    native_local_model_read_ownership(compiled, definition, graphs, scopes)
  })
}

///|
pub fn[Input] NativeLocalModelReadOwnership::begin_managed_run(
  self : Self,
  parent : @local.ClientRequestPreparation[Input],
  request : @host.ClientRequestIdentity,
) -> Result[
  @local.ClientInstalledManagedRun,
  @local.ClientInstalledManagedRunIssue,
] {
  guard self.scopes.get(0) is Some(first) else { return Err(ForeignOriginal) }
  @local.begin_request_model_managed_run(
    parent,
    request,
    first,
    scopes=if self.scopes.length() == 1 { None } else { Some(self.scopes) },
  )
}
