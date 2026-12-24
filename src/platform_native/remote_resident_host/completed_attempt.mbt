///|
/// One caller around the original Runtime responsibility, not another ledger.
/// Keep this exact value on Pending; creating another value is not a retry.
pub struct ResidentCompletedAttempt {
  runtime : @runtime.NativeRemoteRuntime
  request : @remote.DispatchRequest
  binding : @remote.RemoteInputBinding
  result_definition_cid : String?
  root : String
  max_bytes : Int64
  current : () -> Bool
  cleanup_current : () -> Bool
  release_input : () -> Bool
}

///|
pub(all) enum ResidentCompletedRestoration {
  ResidentCompletedReady(ResidentExecuted)
  ResidentCompletedPending(ResidentHostIssue)
  ResidentCompletedRefused(ResidentHostIssue)
}

///|
priv struct ResidentCompletedDispatch {
  request : @remote.DispatchRequest
  binding : @remote.RemoteInputBinding
  materials : @host.ClientRunMaterials
  task : Int32
  retained_input : Bool
}

///|
/// Admission of the saved envelope precedes native registry selection and I/O.
fn admit_resident_completed_envelope(
  admission : ResidentRunAdmission,
  delegation : @resident.ResidentSiteDelegation,
  site_generation : Int32,
  attempt_identity : String,
  envelope : String,
  at : String,
) -> Result[ResidentCompletedDispatch, ResidentHostIssue] {
  let dispatch = match @remote.admit_remote_poll_dispatch_json(envelope) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.dispatch_request_attempt_identity(request) ==
    Ok(attempt_identity) &&
    @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(EnvelopeMissing)
  }
  match
    @resident.check_resident_dispatch_delegation(
      delegation, request, site_generation,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Refused(issue))
  }
  let (materials, route) = match
    admit_resident_chain_materials(admission, request, body, binding, at) {
    Ok(value) => value
    Err(issue) => return Err(Refused(issue))
  }
  let (_, task_key) = @remote.dispatch_request_task_scope(request)
  guard materials.compilation is @host.Tasks(_) &&
    @host.prepared_client_task_index_for_node(materials.prepared, task_key)
    is Some(task) else {
    return Err(Refused(@resident.UnsupportedTask))
  }
  let retained_input = route is Some(_)
  if !retained_input &&
    @strategy.graph_task_count(@host.prepared_client_graph(materials.prepared)) ==
    1 {
    return Err(Refused(@resident.UnsupportedTask))
  }
  Ok({ request, binding, materials, task, retained_input, })
}

///|
pub struct ResidentCompletedHolderSelection {
  admission : ResidentRunAdmission
  claimant : String?
}

///|
/// Select the saved start claimant for an original completed holder before
/// acquiring its runtime component. The caller must already hold the actual
/// exclusive slot. This does not release a holding or create another claim.
pub fn resident_completed_holder_selection(
  journal : @journal.Journal,
  admission : ResidentRunAdmission,
  delegation : @resident.ResidentSiteDelegation,
  site_generation : Int32,
  attempt_identity : String,
  at : String,
) -> Result[ResidentCompletedHolderSelection, ResidentHostIssue] {
  let envelope = match journal.dispatch_envelope(attempt_identity) {
    Ok(Some(value)) => value
    Ok(None) => return Err(EnvelopeMissing)
    Err(issue) => return Err(Journal(issue))
  }
  let dispatch = match @remote.admit_remote_poll_dispatch_json(envelope) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  if @remote.dispatch_request_attempt_identity(request) != Ok(attempt_identity) {
    return Err(EnvelopeMissing)
  }
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if @remote.dispatch_record_state_codes(record)[0] != 3 {
    return Ok({ admission, claimant: None, })
  }
  let admission = match
    resident_saved_dispatch_source_admission(admission, dispatch, record) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    admit_resident_completed_envelope(
      admission, delegation, site_generation, attempt_identity, envelope, at,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !(journal.cancellation_requested(request) is Ok(false)) {
    return Err(Refused(@resident.NotCurrent))
  }
  let saved = match journal.observation(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  guard @journal.recovered_site_dispatch_evidence(saved) is Some(evidence) &&
    @journal.recovered_site_dispatch_subject(saved) is Some(subject) &&
    @journal.recovered_site_dispatch_measurement(saved) is Some(measurement) &&
    @journal.recovered_site_dispatch_file_custody(saved) is Some(_) else {
    return Err(Runtime(@runtime.CompletedRestorationPending))
  }
  match
    @remote.restore_remote_runtime_completed_custody(
      record, evidence, subject, measurement,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Protocol(issue))
  }
  match journal.start_claimant(request) {
    Ok(Some(value)) => Ok({ admission, claimant: Some(value), })
    Ok(None) => Err(Runtime(@runtime.CompletedRestorationPending))
    Err(issue) => Err(Journal(issue))
  }
}

///|
/// Rebuild the original checked producer from its saved envelope. The trusted
/// holder port must inspect its actual exclusive slot; stored generation alone
/// is not authority. Installation performs no Source I/O or executor entry.
pub fn prepare_resident_completed_attempt(
  journal : @journal.Journal,
  execution : ResidentExecution,
  admission : ResidentRunAdmission,
  delegation : @resident.ResidentSiteDelegation,
  attempt_identity : String,
  current_time : () -> String,
  exclusive_current : () -> Bool,
  retained_output_root~ : String? = None,
  retained_cleanup~ : (@transfer_journal.Journal, @filesystem.Root?, Int64)? = None,
) -> Result[ResidentCompletedAttempt, ResidentExecutionFailure] {
  if !exclusive_current() {
    return Err(failed(Refused(@resident.NotCurrent)))
  }
  let envelope = match journal.dispatch_envelope(attempt_identity) {
    Ok(Some(value)) => value
    Ok(None) => return Err(failed(EnvelopeMissing))
    Err(issue) => return Err(failed(Journal(issue)))
  }
  let admission = match
    resident_saved_source_admission(journal, admission, attempt_identity) {
    Ok(value) => value
    Err(issue) => return Err(failed(issue))
  }
  let completed = match
    admit_resident_completed_envelope(
      admission,
      delegation,
      @site.site_generation(execution.site),
      attempt_identity,
      envelope,
      current_time(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(failed(issue))
  }
  let { request, binding, materials, .. } = completed
  let root = match execution.source {
    Some(source) => source.configuration.retained_output_root
    None => retained_output_root
  }
  guard root is Some(root) else {
    return Err(failed(Source(UnsupportedSource)))
  }
  // Cleanup custody survives Run expiry/cancellation and use-authority loss.
  // The exact Site generation/runtime and actual exclusive slot still bind it.
  let scope = @remote.dispatch_request_execution_scope(request)
  let cleanup_current = () => {
    exclusive_current() &&
    @site.site_key(execution.site) == scope[0] &&
    @site.site_generation(execution.site).to_string() == scope[1] &&
    @site.site_runtime_revision(execution.site) == scope[2]
  }
  let current = () => {
    cleanup_current() &&
    @site.site_key(execution.site) == delegation.site_key &&
    @site.site_binding_current(
      execution.site,
      @site.site_generation(execution.site),
      delegation.runtime_bundle_cid,
    ) &&
    @resident.check_resident_dispatch_delegation(
      delegation,
      request,
      @site.site_generation(execution.site),
    )
    is Ok(_) &&
    @resident.check_resident_materials_current(materials, current_time())
    is Ok(_) &&
    journal.cancellation_requested(request) is Ok(false)
  }
  if !current() {
    return Err(failed(Refused(@resident.NotCurrent)))
  }
  let saved = match journal.observation(request) {
    Ok(value) => value
    Err(issue) => return Err(failed(Journal(issue)))
  }
  guard @journal.recovered_site_dispatch_evidence(saved) is Some(evidence) &&
    @journal.recovered_site_dispatch_subject(saved) is Some(subject) &&
    @journal.recovered_site_dispatch_measurement(saved) is Some(measurement) &&
    @journal.recovered_site_dispatch_file_custody(saved) is Some(_) else {
    return Err(failed(Runtime(@runtime.CompletedRestorationPending)))
  }
  if @remote.restore_remote_runtime_completed_custody(
      @journal.recovered_site_dispatch_record(saved),
      evidence,
      subject,
      measurement,
    )
    is Err(issue) {
    return Err(failed(Protocol(issue)))
  }
  let release_input = if completed.retained_input {
    guard retained_cleanup is Some((transfers, input_root, input_max_bytes)) else {
      return Err(failed(Refused(@resident.UnsupportedTask)))
    }
    match
      prepare_resident_saved_input_cleanup(
        journal, transfers, input_root, admission, request, input_max_bytes, cleanup_current,
      ) {
      Ok(Some(cleanup)) => cleanup
      _ => return Err(failed(Refused(@resident.ForeignSource)))
    }
  } else {
    () => true
  }
  let (runtime, result_definition_cid) = match
    open_resident_completed_runtime(
      journal,
      execution,
      completed,
      retained_cleanup.map(value => value.2).unwrap_or(0L),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    runtime,
    request,
    binding,
    result_definition_cid,
    root,
    max_bytes: execution.limits.output.max_retained_bytes,
    current,
    cleanup_current,
    release_input,
  })
}

///|
/// Retry the original Runtime acquisition, never preparation or execution.
/// Pending retains the same physical cleanup/reservation responsibility.
pub fn ResidentCompletedAttempt::advance(
  self : ResidentCompletedAttempt,
) -> ResidentCompletedRestoration {
  match
    @output.restore_native_remote_standard_runtime_output(
      self.runtime,
      self.request,
      self.binding,
      self.root,
      self.max_bytes,
      self.current,
      cleanup_current=Some(self.cleanup_current),
      release_input=self.release_input,
    ) {
    @runtime.CompletedRuntimeReady(completion) =>
      ResidentCompletedReady({
        runtime: self.runtime,
        completion,
        request: self.request,
        result_definition_cid: self.result_definition_cid,
      })
    @runtime.CompletedRuntimePending(issue) =>
      ResidentCompletedPending(Runtime(issue))
    @runtime.CompletedRuntimeRefused(issue) =>
      ResidentCompletedRefused(Runtime(issue))
  }
}

///|
/// Transfer only this existing cleanup responsibility to the caller. It must
/// retain Runtime on failure and must not prepare another restoration value.
pub fn ResidentCompletedAttempt::runtime(
  self : ResidentCompletedAttempt,
) -> @runtime.NativeRemoteRuntime {
  self.runtime
}

///|
/// Project the producer of an exact saved completed consumer through its
/// checked retained-input route. This grants no execution or cleanup authority:
/// the caller must acquire the actual slot and use completed restoration to
/// admit current delegation and reconstruct original output custody.
pub fn resident_completed_consumer_producer_identity(
  journal : @journal.Journal,
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  at : String,
) -> Result[String, ResidentHostIssue] {
  let attempt = match @remote.dispatch_request_attempt_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let envelope = match journal.dispatch_envelope(attempt) {
    Ok(Some(value)) => value
    Ok(None) => return Err(EnvelopeMissing)
    Err(issue) => return Err(Journal(issue))
  }
  let dispatch = match @remote.admit_remote_poll_dispatch_json(envelope) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  if @remote.dispatch_request_identity(
      @remote.remote_poll_dispatch_request(dispatch),
    ) !=
    @remote.dispatch_request_identity(request) {
    return Err(Protocol(@remote.DispatchIdentityMismatch))
  }
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if @remote.dispatch_record_state_codes(record)[0] != 3 {
    return Err(Runtime(@runtime.CompletedRestorationPending))
  }
  resident_retained_consumer_producer_identity(admission, dispatch, at)
}
