///|
/// The checked implementation and the original suppliers for this Effect.
priv enum NativeLocalEffectPreparationRoute {
  RegisteredFileEffect(NativeLocalRegisteredEffectPreparation)
  ProjectFileEffect(
    NativeRegisteredEffectInputs,
    Array[LocalProjectMockWriteInstallation],
    Int32,
  )
}

///|
priv struct NativeLocalRegisteredEffectPreparation {
  plan : NativeRegisteredEffectPlan
  inputs : NativeRegisteredEffectInputs
}

///|
/// Validate the installed Runtime while the caller still owns its original
/// Read. Only its selected Plan and input data cross into the Request.
fn NativeLocalPackagedRuntime::registered_file_effect_route_in_original_read(
  self : Self,
  plan : NativeRegisteredEffectPlan,
  inputs : NativeRegisteredEffectInputs,
) -> Result[
  NativeLocalEffectPreparationRoute,
  NativeLocalEffectPreparationIssue,
] {
  guard self.installed_assets() is Ok(_) else { return Err(Runtime) }
  Ok(RegisteredFileEffect({ plan, inputs, }))
}

///|
pub(all) struct NativeLocalEffectPreparationMaterial {
  preparation : NativeClientSubmittedPreparation
  request : @host.ClientRequestIdentity
  configuration_cid : String
  namespace_id : String
  issued_at : String
  valid_until : String
  values : @local.ClientLocalValuesInstallationData?
}

///|
/// Installation facts projected from the caller's original Read. The Model
/// HTTP port can be absent even when the Runtime can prepare a registered
/// Effect. Opening-owned Mock providers are resolved only for selected tasks.
pub(all) struct NativeLocalFileEffectEnvironment[E] {
  runtime : NativeLocalPackagedRuntime?
  registrations : NativeLocalModelRegistrations
  mock : ((@host.ClientInferOccurrence) -> Result[
    (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
    E,
  ])?
  project_writes : (Array[LocalProjectMockWriteInstallation], Int64)?
  listings : NativeLocalListingOrigins
}

///|
/// The two physical owners retain the exact returned resources even if
/// returning their Request scope later fails.
pub(all) struct NativeLocalEffectPreparationCustody {
  model_work : Array[NativeClientMockModelWork]
  retain_work : (NativeLocalFileEffectWork) -> Unit
  return_body : () -> Unit
  retain_run : (@local.ClientInstalledManagedRun) -> Unit
  live : () -> Bool
}

///|
pub(all) enum NativeLocalEffectPreparationIssue {
  Original
  Runtime
  ImplementationUnavailable
  SourceSelection(NativeLocalRegisteredEffectSelectionIssue)
  SourceBinding(@local.ClientInstalledManagedRunIssue)
  Compilation(NativeLocalEffectCompilationIssue)
  ModelWork(NativeClientMockModelIssue)
  Construction(NativeLocalFileEffectPlanIssue)
  RegisteredPlan(@local.ClientInstalledManagedRunIssue)
  Adoption(NativeLocalFileEffectAdoptionIssue)
}

///|
/// Preserve the individual failure stages for each caller's existing reply.
pub(all) enum NativeLocalFileEffectPreparationFailure {
  EffectPlanPreparation(NativeLocalEffectPreparationIssue)
  EffectModelPlanPreparation(NativeLocalModelRoute, NativeLocalFileEffectModelPlanIssue)
  MockInstallationUnavailable
  ProjectEffectRecordCodecUnavailable
}

///|
/// Select and prepare an Effect and its Models from one set of original
/// installation facts. Only graph construction and adoption enter the
/// Request preparation scope; provider selection uses the original Read.
pub fn[I, E] NativeLocalJournalCapture::prepare_file_effect_in_original_read(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  contracts : @local.ClientInstalledSequenceContracts,
  material : NativeLocalEffectPreparationMaterial,
  environment : NativeLocalFileEffectEnvironment[E],
  registered : NativeRegisteredEffectPlan?,
  source_inputs : NativeRegisteredEffectInputs,
  custody : NativeLocalEffectPreparationCustody,
  principal : String,
  clock : () -> String,
  in_preparation : (() -> Result[Unit, E]) -> Result[Unit, E],
  refuse : (NativeLocalFileEffectPreparationFailure) -> E,
) -> Result[Unit, E] {
  guard native_client_submitted_preparation(material.preparation)
    is EffectComputation(prepared) else {
    return Err(refuse(EffectPlanPreparation(Original)))
  }
  let refuse_effect = issue => refuse(EffectPlanPreparation(issue))
  let (route, selected_writers) = match registered {
    Some(plan) => {
      guard environment.runtime is Some(runtime) else {
        return Err(refuse_effect(Runtime))
      }
      match
        runtime.registered_file_effect_route_in_original_read(plan, source_inputs) {
        Ok(route) => (route, RegisteredEffectWriters(plan))
        Err(issue) => return Err(refuse_effect(issue))
      }
    }
    None => {
      guard environment.project_writes is Some((writes, record_bytes)) else {
        return Err(refuse_effect(ImplementationUnavailable))
      }
      guard record_bytes > 0L && record_bytes <= 2147483647L else {
        return Err(refuse(ProjectEffectRecordCodecUnavailable))
      }
      (
        ProjectFileEffect(source_inputs, writes, record_bytes.to_int()),
        ProjectEffectWriters(writes),
      )
    }
  }
  let writers = select_native_local_effect_writers(material.preparation, selected_writers)
  guard writers is SelectedEffectWriters(_) else {
    return Err(refuse_effect(ImplementationUnavailable))
  }
  let model_route = environment.registrations.effect_route(
    @host.prepared_client_effect_infer_count(prepared),
    http_available=environment.runtime is Some(runtime) &&
      runtime.has_model_http_transport(),
  )
  let models = match model_route {
    Ok(None) => []
    Ok(Some(OperatorRoute)) => {
      guard environment.runtime is Some(runtime) else {
        return Err(refuse_effect(Compilation(ModelWorkUnavailable)))
      }
      match
        self.prepare_file_effect_http_models(
          runtime,
          environment.registrations.http,
          prepared,
          parent,
          input,
          contracts,
          in_preparation,
          issue => refuse(EffectModelPlanPreparation(OperatorRoute, issue)),
          registered~,
          listings=environment.listings,
        ) {
        Ok(models) => models
        Err(issue) => return Err(issue)
      }
    }
    Ok(Some(MockRoute)) => {
      guard environment.mock is Some(select) else {
        return Err(refuse(MockInstallationUnavailable))
      }
      match
        prepare_native_local_file_effect_mock_models(
          prepared,
          registered,
          environment.listings,
          parent,
          input,
          contracts,
          select,
          in_preparation,
          issue => refuse(EffectModelPlanPreparation(MockRoute, issue)),
        ) {
        Ok(models) => models
        Err(issue) => return Err(issue)
      }
    }
    Ok(Some(ConflictingRegistrations)) =>
      return Err(refuse_effect(Compilation(ModelRegistrationConflict)))
    Err(issue) => return Err(refuse_effect(Compilation(issue)))
  }
  if model_route is Ok(Some(model_route)) {
    try {
      // The first Model reservation already funds its selected Graph vector.
      // The dependency scratch returns on this original Read before adoption.
      let graphs = models.map(model => model.graph)
      @local.check_effect_model_approval_source_plan(
        prepared,
        graphs[:],
        bytes => self.fund_saved_result_read_metadata(bytes, bytes, retain_output=false),
      )
    } catch {
      issue => return Err(refuse(EffectModelPlanPreparation(model_route, Graph(issue))))
    }
  }
  in_preparation(() => {
    self
    .prepare_effect_work_in_request(
      parent, input, body, contracts, material, route, writers, models, custody, principal,
      clock,
    )
    .map_err(refuse_effect)
  })
}

///|
/// Build and adopt the Effect under one Request entry, before any physical
/// start. Only the assembled original implementation can transfer custody.
fn[I] NativeLocalJournalCapture::prepare_effect_work_in_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  contracts : @local.ClientInstalledSequenceContracts,
  material : NativeLocalEffectPreparationMaterial,
  route : NativeLocalEffectPreparationRoute,
  writers : NativeLocalEffectWriters,
  models : Array[NativeLocalEffectModelInput],
  custody : NativeLocalEffectPreparationCustody,
  principal : String,
  clock : () -> String,
) -> Result[Unit, NativeLocalEffectPreparationIssue] {
  guard native_client_submitted_preparation(material.preparation)
    is EffectComputation(prepared) &&
    @resources.preparation_body_borrow_value(body) is Some(original) &&
    physical_equal(original, prepared) else {
    return Err(Original)
  }
  let request = material.request
  let source_inputs = match route {
    RegisteredFileEffect(original) => original.inputs.files()
    ProjectFileEffect(original, _, _) => original.files()
  }
  let compiled = @local.construct_request_effect_materials(
    parent,
    input,
    prepared,
    fund => {
      Ok(
        compile_native_local_effect(
          material.preparation,
          @host.client_request_authority_scope_cid(request),
          material.configuration_cid,
          material.namespace_id,
          @host.client_request_caller_id(request),
          material.issued_at,
          material.valid_until,
          before_body=fund,
          request=Some(request),
          infers=models.map(value => value.graph),
          models=models,
          source_inputs~,
          writers~,
          values=material.values,
        ),
      )
    },
  ) catch {
    issue => Err(MaterialPreparation(issue))
  }
  let first = match compiled {
    Ok(value) => value
    Err(issue) => return Err(Compilation(issue))
  }
  if first.prepare_mock_effect_model_works(
      self,
      custody.model_work,
      principal,
      material.namespace_id,
      clock,
    )
    is Err(issue) {
    return Err(ModelWork(issue))
  }
  let adopted = match route {
    RegisteredFileEffect(original) =>
      original.plan.adopt_work(
        first,
        parent,
        input,
        body,
        original.inputs,
        contracts,
        custody.retain_work,
        custody.return_body,
        values=material.values,
        model_work=custody.model_work,
        live=custody.live,
      )
    ProjectFileEffect(selected, writes, record_bytes) => {
      let result = first.adopt_file_effect_work(
        parent,
        input,
        body,
        selected,
        writes,
        contracts,
        record_bytes,
        custody.retain_work,
        custody.return_body,
        custody.live,
        values=material.values,
        model_work=custody.model_work,
      ) catch {
        issue => return Err(Construction(issue))
      }
      result.map_err(issue => Adoption(issue))
    }
  }
  adopted.map(pair => (custody.retain_run)(pair.1))
}

///|
/// Definitive preparation problems are saved only for a current submission.
/// A return failure or an already started Run does not use this transition.
pub(all) enum NativeLocalEffectPreparationSubmission {
  OriginalEffectSubmission(NativeClientSubmittedIntentRecord)
  RetainedEffectRun
}

///|
fn NativeLocalEffectPreparationIssue::submission_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    SourceSelection(SourceOccurrence(UnsupportedShape)) =>
      confirmed_compilation_failure()
    SourceSelection(SourceOccurrence(WorkLimit)) => source_preparation_limit()
    Compilation(issue) => issue.submission_refusal()
    ImplementationUnavailable => unsupported_source_plan()
    Construction(Managed(issue))
    | RegisteredPlan(issue)
    | SourceBinding(issue) => managed_source_plan_refusal(issue)
    Construction(
      CapacityUnavailable
      | ModelDemand(PublicationCapacity | ExecutionCapacity),
    ) => source_preparation_limit()
    _ => None
  }
}

///|
pub fn NativeLocalJournalCapture::record_effect_preparation_refusal(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  origin : NativeLocalEffectPreparationSubmission,
  issue : NativeLocalEffectPreparationIssue,
  clock : () -> Double,
) -> Result[NativeClientSubmittedIntentRecord?, NativeLocalAdoptionIssue] {
  guard origin is OriginalEffectSubmission(original) &&
    issue.submission_refusal() is Some(problem) else {
    return Ok(None)
  }
  if policy.debug_resume is Some(_) {
    return Ok(Some(original))
  }
  self
  .record_local_preparation_refusal_in_original_read(
    policy,
    original,
    problem,
    clock,
    unclaimed=None,
  )
  .map(record => Some(record))
}
