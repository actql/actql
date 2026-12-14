///|
#external
pub type NodeEffectResumeReference

///|
#external
pub type NodeEffectResumeLiveRun

///|
#external
pub type NodeEffectResumeDefinition

///|
#external
pub type NodeEffectResumePrepared

///|
#external
pub type NodeEffectResumeMaterial

///|
#external
pub type NodeEffectResumedPreparation

///|
priv suberror NodeEffectRestoreFailure {
  NodeEffectRestoreHostFailure(@node_journal.HostError)
}

///|
priv enum NodeEffectPreparationRetirementState {
  NoPreparation
  RetainPreparation(NodeEffectResumePrepared)
  FinishPreparation(() -> Unit)
  RetiredPreparation
}

///|
pub struct NodeEffectPreparationRetirement {
  priv mut state : NodeEffectPreparationRetirementState
}

///|
#export_name("clientOwnNodeEffectRestoration")
pub fn client_own_node_effect_restoration() -> NodeEffectPreparationRetirement {
  { state: NoPreparation, }
}

///|
/// The finish callback may fail while the original child is still retained.
/// A retry calls that same callback rather than starting another retirement.
fn retire_node_effect_preparation(
  custody : NodeEffectPreparationRetirement?,
  begin : (NodeEffectResumePrepared) -> () -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  guard custody is Some(custody) else { return Ok(()) }
  let finish = match custody.state {
    NoPreparation | RetiredPreparation => return Ok(())
    RetainPreparation(prepared) => {
      let finish = match @node_journal.attempt(() => begin(prepared)) {
        Ok(finish) => finish
        Err(cause) => return Err(cause)
      }
      custody.state = FinishPreparation(finish)
      finish
    }
    FinishPreparation(finish) => finish
  }
  @node_journal.attempt(finish).map(_ => custody.state = RetiredPreparation)
}

///|
extern "js" fn throw_effect_restoration_failure(
  cause : @node_journal.HostError,
) -> Unit = "cause => { throw cause; }"

///|
#export_name("clientRetireNodeEffectPreparation")
pub fn client_retire_node_effect_preparation(
  custody : NodeEffectPreparationRetirement?,
  begin : (NodeEffectResumePrepared) -> () -> Unit,
) -> Unit {
  match retire_node_effect_preparation(custody, begin) {
    Ok(_) => ()
    Err(cause) => throw_effect_restoration_failure(cause)
  }
}

///|
extern "js" fn reject_effect_restoration(
  cause : @node_journal.HostError,
) -> NodeEffectResumedPreparation = "cause => Promise.reject(cause)"

///|
extern "js" fn no_effect_resume_query_time() -> NodeEffectResumeReference = "() => ({})"

///|
pub(all) struct NodeEffectResumeRestorePorts {
  live_runs : () -> NodeEffectResumeReference
  runtime : NodeEffectResumeReference
  check_live : (NodeEffectResumeLiveRun) -> NodeEffectResumeLiveRun
  has_live : (NodeEffectResumeLiveRun) -> Bool
  read_live_material : (NodeEffectResumePrepared) -> NodeEffectResumeMaterial
  describe_definition : (@publication.PublicationContract) -> NodeEffectResumeDefinition
  assert_current : () -> Unit
  assert_not_aborted : () -> Unit
  compiler_available : Bool
  retain_input : (NodeEffectResumeReference) -> NodeEffectResumeReference
  prepare : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumePrepared,
  ]
  bind_source_request : (NodeEffectResumeReference, NodeEffectResumePrepared) -> Unit
  assert_submitted_intent : (NodeEffectResumePrepared) -> Unit
  prepared_kind : (NodeEffectResumePrepared) -> String
  infer_occurrences : (NodeEffectResumePrepared) -> FixedArray[
    NodeEffectResumeReference,
  ]
  prepare_one_infer : (NodeEffectResumePrepared, NodeEffectResumeReference) -> Unit
  prepare_multiple_infers : (
    NodeEffectResumePrepared,
    FixedArray[NodeEffectResumeReference],
  ) -> Unit
  acquisition_count : (NodeEffectResumePrepared) -> Int32
  has_model_selection : (NodeEffectResumePrepared) -> Bool
  serialization_count : (NodeEffectResumePrepared) -> Int32
  compile : (NodeEffectResumePrepared, NodeEffectResumeReference) -> NodeEffectResumeReference
  restore_materials : (
    NodeEffectResumePrepared,
    NodeEffectResumeReference,
    NodeEffectResumeDefinition,
  ) -> NodeEffectResumeMaterial
  query_time_required : (NodeEffectResumePrepared) -> Bool
  restore_query_time : (
    NodeEffectResumePrepared,
    NodeEffectResumeReference,
    @publication.PublicationContract,
    @publication_host.ClientRequestIdentity,
  ) -> NodeEffectResumeReference
  adopt_model_compilation : (
    NodeEffectResumeReference,
    NodeEffectResumeDefinition,
    NodeEffectResumeReference,
  ) -> NodeEffectResumeReference
  prepare_definition : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  prepare_content_definition : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  retain_material : (
    NodeEffectResumePrepared,
    String,
    NodeEffectResumeReference,
    NodeEffectResumeReference,
  ) -> Unit
  read_prepared : (
    NodeEffectResumePrepared,
    @publication_host.ClientRequestIdentity,
  ) -> NodeEffectResumeLiveRun
}

///|
extern "js" fn next_live_effect_resume_run(
  runs : NodeEffectResumeReference,
) -> NodeEffectResumeLiveRun = "runs => runs?.next().value"

///|
extern "js" fn NodeEffectResumeLiveRun::absent(self : Self) -> Bool = "run => run === undefined"

///|
extern "js" fn NodeEffectResumeLiveRun::belongs_to_effect_runtime(
  self : Self,
  runtime : NodeEffectResumeReference,
) -> Bool = "(run, runtime) => run.preparationKind === 'effect-plan' && !run.closed && run.runtime === runtime"

///|
extern "js" fn NodeEffectResumeLiveRun::has_failure(self : Self) -> Bool = "run => Object.hasOwn(run, 'failure')"

///|
extern "js" fn NodeEffectResumeLiveRun::failure(
  self : Self,
) -> @node_journal.HostError = "run => run.failure"

///|
extern "js" fn NodeEffectResumeLiveRun::request(
  self : Self,
) -> @publication_host.ClientRequestIdentity = "run => run.request"

///|
extern "js" fn NodeEffectResumeLiveRun::prepared(
  self : Self,
) -> NodeEffectResumePrepared = "run => run.prepared"

///|
extern "js" fn NodeEffectResumeLiveRun::definition(
  self : Self,
) -> @publication.PublicationContract? = "run => run.definitionOriginal?.definition"

///|
extern "js" fn NodeEffectResumeLiveRun::compilation(
  self : Self,
) -> NodeEffectResumeReference = "run => run.definitionOriginal.compilation"

///|
extern "js" fn NodeEffectResumeLiveRun::allowed(
  self : Self,
) -> NodeEffectResumeReference = "run => run.definitionOriginal.allowed"

///|
extern "js" fn NodeEffectResumeLiveRun::same(self : Self, other : Self) -> Bool = "(run, other) => run === other"

///|
extern "js" fn NodeEffectResumeLiveRun::closed(self : Self) -> Bool = "run => !!run.closed"

///|
extern "js" fn NodeEffectResumeDefinition::identity(self : Self) -> String = "run => run.identity"

///|
extern "js" fn NodeEffectResumeDefinition::wire(self : Self) -> String = "run => run.wire"

///|
extern "js" fn NodeEffectResumeMaterial::cid(self : Self) -> String = "material => material.cid"

///|
extern "js" fn NodeEffectResumeMaterial::absent(self : Self) -> Bool = "material => material === undefined"

///|
extern "js" fn NodeEffectResumeMaterial::allowed(
  self : Self,
) -> NodeEffectResumeReference = "material => material.allowed"

///|
extern "js" fn NodeEffectResumeMaterial::definition(
  self : Self,
) -> @publication.PublicationContract = "material => material.definition"

///|
extern "js" fn NodeEffectResumeMaterial::compilation(
  self : Self,
) -> NodeEffectResumeReference = "material => material.compilation"

///|
extern "js" fn NodeEffectResumeMaterial::prepared(
  self : Self,
) -> NodeEffectResumePrepared = "material => material.prepared"

///|
extern "js" fn NodeEffectResumeMaterial::material(
  self : Self,
) -> NodeEffectResumeReference = "material => material.materials"

///|
extern "js" fn NodeEffectResumeMaterial::publication_capacity(
  self : Self,
) -> NodeEffectResumeReference = "material => material.publicationCapacity"

///|
extern "js" fn NodeEffectResumeReference::publication_capacity(
  self : Self,
) -> NodeEffectResumeReference = "result => result.publicationCapacity"

///|
extern "js" fn NodeEffectResumeReference::absent(self : Self) -> Bool = "ref => ref === undefined"

///|
extern "js" fn no_effect_resume_reference() -> NodeEffectResumeReference = "() => undefined"

///|
extern "js" fn effect_resume_submission(
  intent : @publication_host.ClientSubmittedIntent,
  reference_wire : String,
  assert_current : () -> Unit,
) -> NodeEffectResumeReference =
  #|(intent, referenceWire, assertCurrent) => ({intent, referenceWire, assertCurrent})

///|
extern "js" fn effect_resume_policy(
  cid : String,
  wire : String,
) -> NodeEffectResumeReference =
  #|(cid, wire) => ({kind: 'data_policy', cid, wire})

///|
extern "js" fn effect_resume_preparation_request(
  caller : String,
  signal : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "(requestId, signal) => ({requestId, signal})"

///|
extern "js" fn finish_effect_resume_input(
  input : NodeEffectResumeReference,
  terminal : String,
) -> Unit = "(input, terminal) => input.finish(terminal)"

///|
extern "js" fn effect_resume_definition_input(
  prepared : NodeEffectResumePrepared,
  identity : @publication_host.ClientRequestIdentity,
  compilation : NodeEffectResumeReference,
  allowed : NodeEffectResumeReference,
  definition : @publication.PublicationContract,
  run_definition : NodeEffectResumeDefinition,
  policy : NodeEffectResumeReference,
  model : NodeEffectResumeReference,
  time : NodeEffectResumeReference,
) -> NodeEffectResumeReference =
  #|(prepared, identity, compilation, allowed, definition, runDefinition, resultPolicyOriginal, modelCompiled, time) =>
  #|  Object.freeze({prepared, identity, compilation, allowed, definition, runDefinition, resultPolicyOriginal,
  #|    modelCompiled, queryTime: time.queryTime, queryTimePreparation: time.queryTimePreparation})

///|
extern "js" fn restored_effect_preparation(
  managed : NodeEffectResumeLiveRun,
  identity : @publication_host.ClientRequestIdentity,
  run_definition : NodeEffectResumeDefinition,
  submitted : NodeEffectResumeReference,
  policy : NodeEffectResumeReference,
  time : NodeEffectResumeReference,
  publication_capacity : NodeEffectResumeReference,
  material : NodeEffectResumeReference,
  prepared : NodeEffectResumePrepared,
  compilation : NodeEffectResumeReference,
  allowed : NodeEffectResumeReference,
  definition : @publication.PublicationContract,
  prior : NodeEffectPreparationRetirement?,
) -> NodeEffectResumedPreparation =
  #|(managed, identity, runDefinition, originalSubmittedIntent, resultPolicyOriginal, time, publicationCapacity,
  #|    materials, prepared, compilation, allowed, definition, priorModelPreparation) =>
  #|  ({managed, identity, runDefinition, originalSubmittedIntent, resultPolicyOriginal, queryTime: time.queryTime,
  #|    queryTimePreparation: time.queryTimePreparation, publicationCapacity, materials, prepared, compilation,
  #|    allowed, definition, priorModelPreparation})

///|
fn[T] restore_effect_port(action : () -> T) -> T raise NodeEffectRestoreFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeEffectRestoreHostFailure(cause)
  }
}

///|
async fn[T] await_effect_restore_port(
  action : () -> @js_async.Promise[T],
) -> T raise NodeEffectRestoreFailure {
  let outcome : Result[T, NodeEffectRestoreFailure] = @node_journal.await_value(
    action,
    cause => NodeEffectRestoreHostFailure(cause),
    effect_restore_unavailable("EffectRecoveryOriginalSelectionUnavailable"),
  ) catch {
    _ =>
      raise effect_restore_unavailable(
        "EffectRecoveryOriginalSelectionUnavailable",
      )
  }
  match outcome {
    Ok(value) => value
    Err(issue) => raise issue
  }
}

///|
fn effect_restore_unavailable(code : String) -> NodeEffectRestoreFailure {
  NodeEffectRestoreHostFailure(@node_journal.coded_error(code))
}

///|
fn select_live_effect_resume(
  original : @publication_host.ClientEffectResumeSubmission,
  run_definition : NodeEffectResumeDefinition,
  ports : NodeEffectResumeRestorePorts,
) -> NodeEffectResumeLiveRun? raise NodeEffectRestoreFailure {
  let runs = restore_effect_port(ports.live_runs)
  let mut selected = None
  while true {
    let run = next_live_effect_resume_run(runs)
    if run.absent() {
      break
    }
    if !run.belongs_to_effect_runtime(ports.runtime) ||
      !(@publication_host.client_request_identity_relation(
        run.request(),
        original.request,
      )
      is SameRequest) {
      continue
    }
    if run.has_failure() {
      raise NodeEffectRestoreHostFailure(run.failure())
    }
    guard run.definition() is Some(definition) &&
      @publication.publication_contract_identity(definition) ==
      run_definition.identity() &&
      selected is None else {
      raise effect_restore_unavailable("ForeignInstalledEffectManagedRun")
    }
    selected = Some(run)
  }
  guard selected is Some(run) else { return None }
  let current = restore_effect_port(() => (ports.check_live)(run))
  guard current.same(run) &&
    !run.closed() &&
    restore_effect_port(() => (ports.has_live)(run)) else {
    raise effect_restore_unavailable("ForeignInstalledEffectManagedRun")
  }
  Some(current)
}

///|
fn retained_effect_resume_policy(
  original : @publication_host.ClientEffectResumeSubmission,
  prepared : NodeEffectResumePrepared,
  ports : NodeEffectResumeRestorePorts,
) -> NodeEffectResumeReference raise NodeEffectRestoreFailure {
  if restore_effect_port(() => (ports.acquisition_count)(prepared)) != 0 ||
    (
      !restore_effect_port(() => (ports.has_model_selection)(prepared)) &&
      restore_effect_port(() => (ports.serialization_count)(prepared)) == 0
    ) {
    return no_effect_resume_reference()
  }
  guard original.result_policy is Some(policy) else {
    raise effect_restore_unavailable(
      "EffectRecoveryOriginalSelectionUnavailable",
    )
  }
  effect_resume_policy(policy.cid, policy.wire)
}

///|
fn restore_effect_original_query_time(
  prepared : NodeEffectResumePrepared,
  allowed : NodeEffectResumeReference,
  definition : @publication.PublicationContract,
  identity : @publication_host.ClientRequestIdentity,
  ports : NodeEffectResumeRestorePorts,
) -> NodeEffectResumeReference raise NodeEffectRestoreFailure {
  if restore_effect_port(() => (ports.query_time_required)(prepared)) {
    restore_effect_port(() => {
      (ports.restore_query_time)(prepared, allowed, definition, identity)
    })
  } else {
    no_effect_resume_query_time()
  }
}

///|
async fn restore_durable_effect_preparation(
  original : @publication_host.ClientEffectResumeSubmission,
  run_definition : NodeEffectResumeDefinition,
  submitted : NodeEffectResumeReference,
  signal : NodeEffectResumeReference,
  prior : NodeEffectPreparationRetirement?,
  custody : NodeEffectPreparationRetirement?,
  ports : NodeEffectResumeRestorePorts,
) -> NodeEffectResumedPreparation raise NodeEffectRestoreFailure {
  guard ports.compiler_available else {
    raise effect_restore_unavailable("ClientProgramUnsupported")
  }
  restore_effect_port(ports.assert_not_aborted)
  let request = effect_resume_preparation_request(
    client_request_caller_id(original.request),
    signal,
  )
  let input = restore_effect_port(() => (ports.retain_input)(request))
  let result = {
    errdefer ignore(
      @node_journal.attempt(() => finish_effect_resume_input(input, "failed")),
    )
    let prepared = await_effect_restore_port(() => (ports.prepare)(request))
    restore_effect_port(() => (ports.bind_source_request)(request, prepared))
    restore_effect_port(() => (ports.assert_submitted_intent)(prepared))
    guard restore_effect_port(() => (ports.prepared_kind)(prepared)) ==
      "effectful" else {
      raise effect_restore_unavailable(
        "EffectRecoveryOriginalSelectionUnavailable",
      )
    }
    let occurrences = restore_effect_port(() => {
      (ports.infer_occurrences)(prepared)
    })
    if occurrences.length() > 1 {
      restore_effect_port(() => {
        (ports.prepare_multiple_infers)(prepared, occurrences)
      })
    } else if occurrences.length() == 1 {
      restore_effect_port(() => {
        (ports.prepare_one_infer)(prepared, occurrences[0])
      })
    }
    if custody is Some(owner) {
      owner.state = RetainPreparation(prepared)
    }
    let policy = retained_effect_resume_policy(original, prepared, ports)
    let compilation = restore_effect_port(() => {
      (ports.compile)(prepared, policy)
    })
    let restored = restore_effect_port(() => {
      (ports.restore_materials)(prepared, compilation, run_definition)
    })
    let allowed = restored.allowed()
    let definition = restored.definition()
    let query_time = restore_effect_original_query_time(
      prepared,
      allowed,
      definition,
      original.request,
      ports,
    )
    let model = if restore_effect_port(() => {
        (ports.has_model_selection)(prepared)
      }) {
      restore_effect_port(() => {
        (ports.adopt_model_compilation)(allowed, run_definition, policy)
      })
    } else {
      no_effect_resume_reference()
    }
    restore_effect_port(ports.assert_current)
    let facts = effect_resume_definition_input(
      prepared,
      original.request,
      restored.compilation(),
      allowed,
      definition,
      run_definition,
      policy,
      model,
      query_time,
    )
    let prepare_definition = if restore_effect_port(() => {
        (ports.serialization_count)(prepared)
      }) ==
      0 {
      ports.prepare_definition
    } else {
      ports.prepare_content_definition
    }
    let capacity = await_effect_restore_port(() => prepare_definition(facts)).publication_capacity()
    if !capacity.absent() {
      restore_effect_port(() => {
        (ports.retain_material)(
          prepared,
          original.materials.materials_cid,
          restored.material(),
          capacity,
        )
      })
    }
    let managed = restore_effect_port(() => {
      (ports.read_prepared)(prepared, original.request)
    })
    let result = restored_effect_preparation(
      managed,
      original.request,
      run_definition,
      submitted,
      policy,
      query_time,
      capacity,
      restored.material(),
      restored.prepared(),
      restored.compilation(),
      allowed,
      definition,
      prior,
    )
    restore_effect_port(ports.assert_not_aborted)
    result
  }
  restore_effect_port(() => finish_effect_resume_input(input, "returned"))
  result
}

///|
#export_name("clientRestoreNodeApprovedEffect")
pub fn client_restore_node_approved_effect(
  original : @publication_host.ClientEffectResumeSubmission,
  mode : String,
  catalog : Bool,
  signal : NodeEffectResumeReference,
  custody : NodeEffectPreparationRetirement?,
  ports : NodeEffectResumeRestorePorts,
) -> @js_async.Promise[NodeEffectResumedPreparation] {
  @js_async.Promise::from_async(() => {
    try {
      let run_definition = restore_effect_port(() => {
        (ports.describe_definition)(original.definition)
      })
      let submitted = effect_resume_submission(
        original.intent,
        original.materials.submission_reference,
        ports.assert_current,
      )
      let reuse_live = match mode {
        "approved" => true
        "recorded" => catalog
        "fixed-model-input" => false
        _ =>
          raise effect_restore_unavailable(
            "EffectRecoveryOriginalSelectionUnavailable",
          )
      }
      let live = if reuse_live || mode == "fixed-model-input" {
        select_live_effect_resume(original, run_definition, ports)
      } else {
        None
      }
      if reuse_live && live is Some(live) {
        let prepared = live.prepared()
        let materials = restore_effect_port(() => {
          (ports.read_live_material)(prepared)
        })
        guard !materials.absent() &&
          materials.cid() == original.materials.materials_cid &&
          live.definition() is Some(definition) &&
          @publication.publication_contract_json(definition) ==
          run_definition.wire() else {
          raise effect_restore_unavailable("ForeignInstalledEffectManagedRun")
        }
        let allowed = live.allowed()
        let compilation = live.compilation()
        let time = restore_effect_original_query_time(
          prepared,
          allowed,
          definition,
          original.request,
          ports,
        )
        let policy = retained_effect_resume_policy(original, prepared, ports)
        restored_effect_preparation(
          live,
          live.request(),
          run_definition,
          submitted,
          policy,
          time,
          materials.publication_capacity(),
          materials.material(),
          prepared,
          compilation,
          allowed,
          definition,
          None,
        )
      } else {
        let prior : NodeEffectPreparationRetirement? = live.map(run => {
          state: RetainPreparation(run.prepared()),
        })
        restore_durable_effect_preparation(
          original, run_definition, submitted, signal, prior, custody, ports,
        )
      }
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_effect_restoration(cause)
    }
  })
}
