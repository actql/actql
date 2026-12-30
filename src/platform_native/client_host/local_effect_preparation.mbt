///|
/// The checked implementation and the original suppliers for this Effect.
pub(all) enum NativeLocalEffectPreparationRoute {
  RegisteredFileEffect(NativeLocalRegisteredEffectPreparation)
  ProjectFileEffect(
    NativeRegisteredEffectInputs,
    Array[LocalProjectMockWriteInstallation],
    Int32,
  )
  EffectPreflightOnly(NativeRegisteredEffectInputs)
}

///|
pub struct NativeLocalRegisteredEffectPreparation {
  priv plan : NativeRegisteredEffectPlan
  priv inputs : NativeRegisteredEffectInputs
}

///|
/// Validate the installed Runtime while the caller still owns its original
/// Read. Only its selected Plan and input data cross into the Request.
pub fn NativeLocalPackagedRuntime::registered_file_effect_route_in_original_read(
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
  models : Array[NativeLocalEffectModelInput]
  values : @local.ClientLocalValuesInstallationData?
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
/// Build and adopt the Effect under one Request entry, before any physical
/// start. Only the assembled original implementation can transfer custody.
pub fn[I] NativeLocalJournalCapture::prepare_effect_work_in_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  contracts : @local.ClientInstalledSequenceContracts,
  material : NativeLocalEffectPreparationMaterial,
  route : NativeLocalEffectPreparationRoute,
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
  let (source_inputs, writers) = match route {
    RegisteredFileEffect(original) =>
      (
        original.inputs.files(),
        SelectedEffectWriters(RegisteredEffectWriters(original.plan)),
      )
    ProjectFileEffect(original, installations, _) =>
      (
        original.files(),
        SelectedEffectWriters(ProjectEffectWriters(installations)),
      )
    EffectPreflightOnly(original) => (original.files(), NoEffectWriters)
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
          infers=material.models.map(value => value.graph),
          models=material.models,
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
    EffectPreflightOnly(_) => return Err(ImplementationUnavailable)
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
