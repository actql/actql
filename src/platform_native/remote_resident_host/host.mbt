///|
/// How this Site rebuilds and admits run materials: the check-environment
/// profiles it supports, the compiler manifests it trusts and the bounds of
/// every body. Site configuration, never taken from a dispatch.
pub(all) struct ResidentRunAdmission {
  expressions : @context.ExpressionProfiles
  operations : @context.PureOperationProfiles
  manifests : @host.ClientCompilationManifests
  limits : @host.ClientValuesRunMaterialsLimits
  source : (String, String)?
}

///|
pub(all) enum ResidentHostIssue {
  Journal(@journal.NativeRemoteJournalIssue)
  Client(@client.NativeRemoteClientIssue)
  Protocol(@remote.DispatchIssue)
  /// The kept envelope is missing or no longer admits.
  EnvelopeMissing
  Refused(@resident.ResidentDispatchRefusal)
  Values(@values.NativeRemoteValuesHostIssue)
  Source(ResidentSourceIssue)
  Runtime(@runtime.NativeRemoteRuntimeIssue)
}

///|
/// The outcome of offering one polled dispatch to the resident Site.
pub(all) enum ResidentAcceptance {
  /// Durable and acknowledged to the Coordinator. The ordinary caller queues
  /// the attempt; a retained consumer stays in its existing producer holder.
  Accepted(String, @remote.DispatchRequest)
  /// Refused before acceptance: nothing was written and nothing starts.
  Refused(@resident.ResidentDispatchRefusal)
  /// An exact redelivery of an attempt that already left Accepted. Its
  /// current durable record was reported; it is never queued again.
  AlreadyStarted(String)
}

///|
fn rebuild_materials(
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  materials : String,
) -> Result[@host.ClientRunMaterials, @resident.ResidentDispatchRefusal] {
  let (run_definition_cid, _) = @remote.dispatch_request_task_scope(request)
  match
    @host.admit_client_run_materials(
      materials,
      run_definition_cid,
      admission.expressions,
      admission.operations,
      admission.manifests,
      admission.limits,
    ) {
    Ok(value) => Ok(value)
    Err(@host.ClientRunMaterialsIssue::Values(issue)) =>
      Err(MaterialsRejected(issue))
    Err(@host.ClientRunMaterialsIssue::Tasks(issue)) =>
      Err(TaskMaterialsRejected(issue))
  }
}

///|
fn admit_materials(
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  materials : String,
  binding : @remote.RemoteInputBinding,
  now : String,
) -> Result[@host.ClientRunMaterials, @resident.ResidentDispatchRefusal] {
  rebuild_materials(admission, request, materials).bind(rebuilt => {
    admit_rebuilt_resident_materials(admission, request, rebuilt, binding, now)
  })
}

///|
fn admit_rebuilt_resident_materials(
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  rebuilt : @host.ClientRunMaterials,
  binding : @remote.RemoteInputBinding,
  now : String,
) -> Result[@host.ClientRunMaterials, @resident.ResidentDispatchRefusal] {
  if rebuilt.compilation is @host.Tasks(compilation) {
    // The producer dispatch must name its original checked task. A dependent
    // consumer needs the retained-input connection and remains refused here.
    guard bind_resident_source_dispatch(rebuilt, compilation, request)
      is Ok(bound) else {
      return Err(@resident.UnsupportedTask)
    }
    guard admission.source is Some(configured) else {
      return Err(@resident.ForeignSource)
    }
    let expected = match
      admit_resident_acquisition_binding(
        rebuilt.prepared,
        bound.task,
        request,
        binding,
      ) {
      Ok(value) => value
      Err(ForeignInput) => return Err(@resident.ForeignSource)
      Err(_) => return Err(@resident.UnsupportedTask)
    }
    if configured != (expected.source_ref, expected.source_contract_cid) {
      return Err(@resident.ForeignSource)
    }
  }
  match @resident.check_resident_materials_current(rebuilt, now) {
    Ok(_) => Ok(rebuilt)
    Err(refusal) => Err(refusal)
  }
}

///|
/// Offer one polled dispatch to the resident Site (parent process). In order:
/// the Site's own delegation, the rebuilt Run, its lifetime at the Site's
/// clock, room in the bounded accepted queue. Only then is the exact envelope
/// kept, the dispatch accepted durably and the acceptance acknowledged. The
/// executor is never started here.
pub fn accept_resident_dispatch(
  journal : @journal.Journal,
  client : @http.Client,
  observation_url : String,
  delegation : @resident.ResidentSiteDelegation,
  site_generation : Int32,
  queue : @resident.ResidentAcceptedQueue,
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  now : String,
  placed_input_installed~ : Bool = false,
  source_installation_issue? : ResidentSourceIssue,
) -> Result[ResidentAcceptance, ResidentHostIssue] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) else {
    return Ok(Refused(MaterialsMissing))
  }
  match
    @resident.check_resident_dispatch_delegation(
      delegation, request, site_generation,
    ) {
    Ok(_) => ()
    Err(refusal) => return Ok(Refused(refusal))
  }
  let admitted = match source_installation_issue {
    None => admit_materials(admission, request, materials, binding, now)
    Some(issue) => {
      let rebuilt = match rebuild_materials(admission, request, materials) {
        Ok(value) => value
        Err(refusal) => return Ok(Refused(refusal))
      }
      let configured = if rebuilt.compilation is @host.Tasks(_) {
        // Current configuration is needed to grant any new acquisition.
        // Only an exact journaled envelope of a nonstartable attempt can report.
        let saved = match journal.require(request) {
          Ok(value) => value
          Err(MissingDispatch) => return Err(Source(issue))
          Err(other) => return Err(Journal(other))
        }
        if @remote.remote_runtime_record_startable(saved) {
          return Err(Source(issue))
        }
        let attempt = match @remote.dispatch_request_attempt_identity(request) {
          Ok(value) => value
          Err(other) => return Err(Protocol(other))
        }
        let wire = match
          @remote.remote_poll_dispatch_materials_json(
            request, binding, materials,
          ) {
          Ok(value) => value
          Err(other) => return Err(Protocol(other))
        }
        match journal.dispatch_envelope(attempt) {
          Ok(Some(original)) if original == wire => ()
          Ok(_) => return Err(EnvelopeMissing)
          Err(other) => return Err(Journal(other))
        }
        match
          resident_original_source_admission(
            admission, request, binding, rebuilt,
          ) {
          Ok(value) => value
          Err(refusal) => return Ok(Refused(refusal))
        }
      } else {
        admission
      }
      admit_rebuilt_resident_materials(
        configured, request, rebuilt, binding, now,
      )
    }
  }
  match admitted {
    Ok(_) => ()
    Err(refusal) =>
      if !placed_input_installed ||
        !(resident_placed_retained_route(
          admission, request, materials, binding, now,
        )
        is Ok(Some(_))) {
        return Ok(Refused(refusal))
      }
  }
  accept_resident_checked_dispatch(
    journal, client, observation_url, queue, request, binding, materials,
  )
}

///|
/// Select the original syntactic material family before semantic admission.
/// This creates no Run, start claim, acquisition, acceptance or reservation.
pub fn resident_dispatch_execution_family(
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
) -> Result[@host.ClientRunExecutionFamily, ResidentHostIssue] {
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) else {
    return Err(EnvelopeMissing)
  }
  @host.inspect_client_run_materials_execution_family(
    materials,
    admission.expressions,
    admission.operations,
    admission.limits.preparation,
  ).map_err(issue => Refused(@resident.MaterialsRejected(issue)))
}

///|
/// Effect producer admission shares the exact original Site journal/queue/ACK
/// boundary. Source checking is configuration-only and occurs before queue
/// reservation and physical I/O. No Preview or Effect write is authorized.
pub fn accept_resident_effect_source_dispatch(
  journal : @journal.Journal,
  client : @http.Client,
  observation_url : String,
  delegation : @resident.ResidentSiteDelegation,
  site_generation : Int32,
  queue : @resident.ResidentAcceptedQueue,
  admission : ResidentRunAdmission,
  effect_limits : @host.ClientEffectComputationLimits,
  dispatch : @remote.RemotePollDispatch,
  now : String,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String,
  max_rows~ : Int32,
) -> Result[ResidentAcceptance, ResidentEffectProducerExecutionIssue] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) else {
    return Ok(Refused(@resident.MaterialsMissing))
  }
  match
    admit_resident_effect_source_dispatch_owned(
      admission,
      effect_limits,
      delegation,
      site_generation,
      request,
      materials,
      binding,
      now,
      installed_contracts,
      values_body,
      fragment_body,
      max_rows~,
    ) {
    Ok(_) => ()
    Err(Refused(issue)) => return Ok(Refused(issue))
    Err(issue) => return Err(Dispatch(issue))
  }
  accept_resident_checked_dispatch(
    journal, client, observation_url, queue, request, binding, materials,
  ).map_err(issue => ResidentEffectProducerExecutionIssue::Host(issue))
}

///|
fn accept_resident_checked_dispatch(
  journal : @journal.Journal,
  client : @http.Client,
  observation_url : String,
  queue : @resident.ResidentAcceptedQueue,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  materials : String,
) -> Result[ResidentAcceptance, ResidentHostIssue] {
  let attempt = match @remote.dispatch_request_attempt_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  // Only a reservation made by this call is undone on a later failure; an
  // attempt already waiting keeps its place.
  let reserved = !queue.contains(attempt)
  match queue.reserve(attempt) {
    Ok(_) => ()
    Err(refusal) => return Ok(Refused(refusal))
  }
  let release = () => if reserved { ignore(queue.remove(attempt)) }
  let result = retain_and_acknowledge_resident_dispatch(
    journal,
    client,
    observation_url,
    request,
    binding,
    materials,
    () => ignore(queue.remove(attempt)),
  )
  match result {
    Ok(Accepted(_, _)) => ()
    Ok(AlreadyStarted(_)) => ignore(queue.remove(attempt))
    _ => release()
  }
  result
}

///|
/// Both queue and retained-holder admission use this existing Site journal
/// boundary. An unconfirmed save/ACK never permits execution. No caller may
/// substitute a synthetic Accepted record for this result.
fn retain_and_acknowledge_resident_dispatch(
  journal : @journal.Journal,
  client : @http.Client,
  observation_url : String,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  materials : String,
  nonstartable : () -> Unit,
  initial_catalog_use~ : (
    @resources.Ledger,
    @journal.NativeInitialCatalogUseEnvelope,
    Ref[@journal.NativeInitialCatalogUseCustody?],
  )? = None,
) -> Result[ResidentAcceptance, ResidentHostIssue] {
  let attempt = match @remote.dispatch_request_attempt_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let envelope = match
    @remote.remote_poll_dispatch_materials_json(request, binding, materials) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match journal.retain_dispatch_envelope(request, envelope) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  let accepted = match initial_catalog_use {
    None =>
      match journal.accept(request) {
        Ok((_, record)) => record
        Err(issue) => return Err(Journal(issue))
      }
    Some((ledger, envelope, retained)) =>
      match
        journal.accept_with_initial_catalog_use(
          request,
          ledger,
          envelope,
          original_custody=retained.val,
        ) {
        Ok((_, record, custody)) => {
          if custody is Some(_) {
            retained.val = custody
          }
          record
        }
        Err(failure) => {
          if failure.custody is Some(_) {
            retained.val = failure.custody
          }
          return match failure.issue {
            Journal(issue) => Err(Journal(issue))
            Capacity(_) =>
              Err(Journal(@journal.Physical(@sqlite.CapacityExceeded)))
          }
        }
      }
  }
  if !@remote.remote_runtime_record_startable(accepted) {
    nonstartable()
    // Exact redelivery reports the same durable attempt, never a new start.
    return match
      @client.acknowledge_acceptance(journal, client, observation_url, request) {
      Ok(_) => Ok(AlreadyStarted(attempt))
      Err(@client.HttpStatus(404)) =>
        match
          @client.acknowledge_status(journal, client, observation_url, request) {
          Ok(_) => Ok(AlreadyStarted(attempt))
          Err(issue) => Err(Client(issue))
        }
      Err(issue) => Err(Client(issue))
    }
  }
  match
    @client.acknowledge_acceptance(journal, client, observation_url, request) {
    Ok(record) =>
      if @remote.dispatch_record_matches_request(record, request) {
        Ok(Accepted(attempt, request))
      } else {
        Err(Protocol(@remote.DispatchIdentityMismatch))
      }
    Err(issue) => Err(Client(issue))
  }
}

///|
/// What the executing process (the slot holder) needs to run one attempt.
pub(all) struct ResidentExecution {
  site : @site.ExecutionSite
  active_runtime : @bundle.NativeActiveRuntimeBinding
  operation_capability_cid : String
  issuer_capability_cid : String
  bundles : @bundle.NativeRuntimeBundleStore
  budgets : Array[@remote.RemoteDispatchBudget]
  installed_contracts : @local.ClientInstalledSequenceContracts
  values_body : String
  fixed_ms : Int64
  per_row_ms : Int64
  per_wire_byte_ms : Int64
  per_pair_ms : Int64
  limits : @values.NativeRemoteValuesTaskLimits
  source : ResidentQuerySource?
}

///|
/// One executed attempt whose output the holder's runtime owns.
pub(all) struct ResidentExecuted {
  runtime : @runtime.NativeRemoteRuntime
  completion : @runtime.NativeRemoteRuntimeCompletion
  request : @remote.DispatchRequest
  /// Internal producer output has no public Named Result definition.
  result_definition_cid : String?
}

///|
/// A failed execution with its primary cause. `pending_runtime` is set when
/// the runtime existed and its cleanup is not confirmed: the caller keeps it,
/// retries only `close` until that succeeds, and never starts it again.
pub(all) struct ResidentExecutionFailure {
  issue : ResidentHostIssue
  pending_runtime : @runtime.NativeRemoteRuntime?
}

///|
fn failed(issue : ResidentHostIssue) -> ResidentExecutionFailure {
  { issue, pending_runtime: None, }
}

///|
fn failed_after_runtime(
  runtime : @runtime.NativeRemoteRuntime,
  issue : ResidentHostIssue,
) -> Result[ResidentExecuted, ResidentExecutionFailure] {
  match runtime.close() {
    Ok(_) => Err({ issue, pending_runtime: None, })
    Err(_) => Err({ issue, pending_runtime: Some(runtime), })
  }
}

///|
/// Install the checked executor and Runtime before the exclusive start claim.
fn open_resident_attempt_runtime(
  journal : @journal.Journal,
  execution : ResidentExecution,
  rebuilt : @host.ClientRunMaterials,
  binding : @remote.RemoteInputBinding,
  request : @remote.DispatchRequest,
  current_time : () -> String,
  source_observe : ((ResidentSourceComputeEvent) -> Bool)?,
) -> Result[(@runtime.NativeRemoteRuntime, String?), ResidentExecutionFailure] {
  Ok(
    match rebuilt.compilation {
      // This resident transport installs read-only task/Values executors.
      // An enclosing Effect Run needs the installed Effect owner instead.
      @host.Effects(_) => return Err(failed(Refused(@resident.UnsupportedTask)))
      @host.Tasks(compilation) => {
        let (executor, result_definition_cid) = match
          install_resident_source_executor(
            rebuilt,
            compilation,
            binding,
            request,
            execution,
            current_time,
            observe=event => {
              match source_observe {
                Some(observer) => observer(event)
                None => true
              }
            },
          ) {
          Ok(value) => value
          Err(issue) => return Err(failed(Source(issue)))
        }
        let runtime = match
          @output.open_native_remote_standard_site_runtime(
            execution.site,
            execution.active_runtime,
            execution.operation_capability_cid,
            execution.issuer_capability_cid,
            [executor],
            journal,
            execution.bundles,
            execution.budgets,
          ) {
          Ok(value) => value
          Err(issue) => return Err(failed(Source(Standard(issue))))
        }
        (runtime, result_definition_cid)
      }
      @host.Values(compilation) => {
        let executor = match
          @values.install_native_remote_values_task_executor(
            rebuilt.prepared,
            compilation,
            rebuilt.admission,
            rebuilt.run_definition,
            binding,
            execution.installed_contracts,
            execution.values_body,
            execution.fixed_ms,
            execution.per_row_ms,
            execution.per_wire_byte_ms,
            execution.per_pair_ms,
            execution.limits,
          ) {
          Ok(value) => value
          Err(issue) => return Err(failed(Values(issue)))
        }
        let runtime = match
          @values.open_native_remote_values_site_runtime(
            execution.site,
            execution.active_runtime,
            execution.operation_capability_cid,
            execution.issuer_capability_cid,
            executor,
            journal,
            execution.bundles,
            execution.budgets,
          ) {
          Ok(value) => value
          Err(issue) => return Err(failed(Values(issue)))
        }
        (runtime, Some(executor.result_definition_cid()))
      }
    },
  )
}

///|
/// Run one accepted attempt in the executing process. The kept envelope is
/// read back and the Run rebuilt again from its materials, its lifetime is
/// checked at the Site's clock, and the start is an exclusive claim by
/// `claimant`: a holder that does not win the claim writes nothing and does
/// not execute. The returned runtime owns the output until it is released.
pub fn execute_resident_attempt(
  journal : @journal.Journal,
  execution : ResidentExecution,
  admission : ResidentRunAdmission,
  attempt_identity : String,
  claimant : String,
  current_time : () -> String,
  executor_entry : ((String) -> Bool)?,
  source_observe? : (ResidentSourceComputeEvent) -> Bool,
) -> Result[ResidentExecuted, ResidentExecutionFailure] {
  let envelope = match journal.dispatch_envelope(attempt_identity) {
    Ok(Some(value)) => value
    Ok(None) => return Err(failed(EnvelopeMissing))
    Err(issue) => return Err(failed(Journal(issue)))
  }
  let dispatch = match @remote.admit_remote_poll_dispatch_json(envelope) {
    Ok(value) => value
    Err(_) => return Err(failed(EnvelopeMissing))
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) &&
    @remote.dispatch_request_attempt_identity(request) is Ok(identity) &&
    identity == attempt_identity else {
    return Err(failed(EnvelopeMissing))
  }
  let rebuilt = match rebuild_materials(admission, request, materials) {
    Ok(value) => value
    Err(refusal) => return Err(failed(Refused(refusal)))
  }
  // Receipt already accepted this exact Run. A lifetime refusal here must
  // acquire the existing exclusive start claim and terminate through the
  // runtime owner; returning while still Accepted would indefinitely retry
  // the queue head. No physical call is permitted by this claim.
  let accepted_run_current = @resident.check_resident_materials_current(
      rebuilt,
      current_time(),
    )
    is Ok(_)
  let (runtime, result_definition_cid) = match
    open_resident_attempt_runtime(
      journal, execution, rebuilt, binding, request, current_time, source_observe,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // From here the runtime may own cleanup: every failure keeps it until its
  // close is confirmed.
  match
    runtime.guard_executor_start(() => {
      let current = @resident.check_resident_materials_current(
        rebuilt,
        current_time(),
      )
      accepted_run_current && current is Ok(_)
    }) {
    Ok(_) => ()
    Err(issue) => return failed_after_runtime(runtime, Runtime(issue))
  }
  match runtime.claim_starts_as(claimant) {
    Ok(_) => ()
    Err(issue) => return failed_after_runtime(runtime, Runtime(issue))
  }
  match executor_entry {
    Some(observer) =>
      match runtime.observe_executor_entry(observer) {
        Ok(_) => ()
        Err(issue) => return failed_after_runtime(runtime, Runtime(issue))
      }
    None => ()
  }
  match runtime.start(request, binding) {
    Ok(completion) =>
      Ok({ runtime, completion, request, result_definition_cid, })
    Err(@runtime.StartAuthorizationRejected) =>
      failed_after_runtime(runtime, Refused(@resident.NotCurrent))
    Err(issue) => failed_after_runtime(runtime, Runtime(issue))
  }
}
