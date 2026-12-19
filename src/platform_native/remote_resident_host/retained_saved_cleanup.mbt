///|
fn read_resident_saved_task_dispatch(
  journal : @journal.Journal,
  attempt : String,
) -> Result[@remote.RemotePollDispatch, ResidentHostIssue] {
  let body = match journal.dispatch_envelope(attempt) {
    Ok(Some(value)) => value
    Ok(None) => return Err(EnvelopeMissing)
    Err(issue) => return Err(Journal(issue))
  }
  guard @remote.admit_remote_poll_dispatch_json(body) is Ok(dispatch) &&
    @remote.dispatch_request_attempt_identity(
      @remote.remote_poll_dispatch_request(dispatch),
    ) ==
    Ok(attempt) else {
    return Err(EnvelopeMissing)
  }
  Ok(dispatch)
}

///|
// This projection restores only an incoming cleanup responsibility. An
// otherwise expired Run may still return its exact physical holding.
fn admit_resident_saved_task_input(
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  max_referenced_bytes : Int64,
) -> Result[@host.ClientRetainedTaskRoute?, ResidentHostIssue] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) else {
    return Err(EnvelopeMissing)
  }
  let rebuilt = match rebuild_materials(admission, request, materials) {
    Ok(value) => value
    Err(issue) => return Err(Refused(issue))
  }
  if resident_saved_values_binding(rebuilt, request, binding) {
    return Ok(None)
  }
  if rebuilt.compilation is @host.Tasks(compilation) &&
    bind_resident_source_dispatch(rebuilt, compilation, request) is Ok(source) {
    return admit_resident_acquisition_binding(
        rebuilt.prepared,
        source.task,
        request,
        binding,
      )
      .map(_ => None)
      .map_err(_ => Refused(@resident.ForeignSource))
  }
  guard resident_linear_task_index(rebuilt, request) is Some(task) && task > 0 else {
    return Err(Refused(@resident.UnsupportedTask))
  }
  resident_retained_task_route_at(
    rebuilt, request, binding, task, max_referenced_bytes,
  ).map(route => Some(route))
}

///|
/// Recover only the original incoming cleanup responsibility. No reader is
/// acquired, revived, or treated as current use authority. The actual holder
/// slot/Site owner must authorize each cleanup attempt, including after expiry.
pub fn prepare_resident_saved_input_cleanup(
  journal : @journal.Journal,
  transfer_journal : @transfer_journal.Journal,
  retained_root : @filesystem.Root?,
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  max_referenced_bytes : Int64,
  cleanup_current : () -> Bool,
  recorded_source~ : @publication.RecordedRunPublication? = None,
) -> Result[(() -> Bool)?, ResidentHostIssue] {
  guard @remote.dispatch_request_attempt_identity(request) is Ok(attempt) else {
    return Err(EnvelopeMissing)
  }
  let dispatch = match read_resident_saved_task_dispatch(journal, attempt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @remote.dispatch_request_identity(
      @remote.remote_poll_dispatch_request(dispatch),
    ) !=
    @remote.dispatch_request_identity(request) {
    return Err(EnvelopeMissing)
  }
  if recorded_source is Some(original) {
    // The checked Source has no incoming holding. Output files, process
    // stop and bundle cleanup remain with the existing physical owners.
    return resident_saved_recorded_source_cleanup(admission, dispatch, original).map(_ => {
        None
      },
    )
  }
  let route = match
    admit_resident_saved_task_input(admission, dispatch, max_referenced_bytes) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  guard retained_root is Some(root) else {
    return Err(Refused(@resident.UnsupportedTask))
  }
  let producer = @host.client_retained_task_route_producer_dispatch(route)
  let consumer_record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if @remote.dispatch_request_execution_scope(producer)[0] !=
    @remote.dispatch_request_execution_scope(request)[0] {
    let cleanup = match
      @host.prepare_client_placed_retained_input_cleanup(route, consumer_record) {
      Ok(value) => value
      Err(_) => return Err(Refused(@resident.ForeignSource))
    }
    return prepare_resident_retained_input_cleanup_retry(
        cleanup,
        transfer_journal,
        root,
        cleanup_current,
        allow_unborrowed=true,
      )
      .map_err(_ => ResidentHostIssue::Refused(@resident.NotCurrent))
      .map(retry => Some(() => retry() is Ok(_)))
  }
  let observation = match journal.observation(producer) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  guard @journal.recovered_site_dispatch_evidence(observation) is Some(evidence) &&
    @journal.recovered_site_dispatch_subject(observation) is Some(subject) &&
    @journal.recovered_site_dispatch_measurement(observation)
    is Some(measurement) else {
    return Err(Runtime(@runtime.CompletedRestorationPending))
  }
  let cleanup = match
    @host.prepare_client_retained_input_cleanup_for_route(
      route,
      @journal.recovered_site_dispatch_record(observation),
      evidence,
      subject,
      measurement,
      consumer_record,
    ) {
    Ok(value) => value
    Err(_) => return Err(Refused(@resident.ForeignSource))
  }
  let retry = match
    prepare_resident_retained_input_cleanup_retry(
      cleanup,
      transfer_journal,
      root,
      cleanup_current,
      allow_unborrowed=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(Refused(@resident.NotCurrent))
  }
  Ok(Some(() => retry() is Ok(_)))
}

///|
/// Historical role projection for exact component custody. This does not
/// authorize execution and deliberately does not require unexpired use grants.
pub fn resident_holder_process_hold_identity(
  journal : @journal.Journal,
  admission : ResidentRunAdmission,
  attempt_identity : String,
  claimant : String,
  recorded_source~ : @publication.RecordedRunPublication? = None,
) -> Result[String, ResidentHostIssue] {
  let dispatch = match
    read_resident_saved_task_dispatch(journal, attempt_identity) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  if recorded_source is Some(original) {
    match
      resident_saved_recorded_source_cleanup(admission, dispatch, original) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let original_claim = match journal.start_claimant(request) {
      Ok(Some(value)) => value
      _ => return Err(Refused(@resident.NotCurrent))
    }
    if claimant == "" || original_claim != claimant {
      return Err(Refused(@resident.NotCurrent))
    }
    return Ok("runtime-process:resident-holder:" + claimant)
  }
  let route = match
    admit_resident_saved_task_input(admission, dispatch, 9223372036854775807L) {
    Ok(Some(value)) => value
    Ok(None) => return Ok("runtime-process:resident-holder:" + claimant)
    Err(issue) => return Err(issue)
  }
  let producer = @host.client_retained_task_route_producer_dispatch(route)
  if @remote.dispatch_request_execution_scope(producer)[0] ==
    @remote.dispatch_request_execution_scope(request)[0] {
    return Ok("consumer:" + @remote.dispatch_request_identity(request))
  }
  match journal.start_claimant(request) {
    Ok(Some(original)) if original == claimant && claimant != "" =>
      Ok("runtime-process:resident-holder:" + claimant)
    Err(issue) => Err(Journal(issue))
    _ => Err(Refused(@resident.NotCurrent))
  }
}

///|
/// Admit only the saved original Source cleanup role. A failure never
/// falls back to current executable materials or another authority.
fn resident_saved_recorded_source_cleanup(
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  recorded : @publication.RecordedRunPublication,
) -> Result[Unit, ResidentHostIssue] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) &&
    admission.source is Some((source_ref, source_contract)) else {
    return Err(EnvelopeMissing)
  }
  let (run, _) = @remote.dispatch_request_task_scope(request)
  let graph = match
    @host.admit_recorded_client_source_cleanup_graph(
      materials,
      run,
      recorded,
      admission.expressions,
      admission.operations,
      admission.limits,
      source_ref,
      source_contract,
    ) {
    Ok(value) => value
    Err(_) => return Err(Refused(@resident.ForeignSource))
  }
  if !@host.recorded_client_source_cleanup_matches_producer(
      graph,
      request,
      @remote.remote_poll_dispatch_input_binding(dispatch),
      source_ref,
      source_contract,
    ) {
    return Err(Refused(@resident.ForeignSource))
  }
  Ok(())
}

///|
fn resident_saved_values_binding(
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
) -> Bool {
  guard materials.compilation is @host.Values(compilation) &&
    @host.bind_source_free_client_values_run(
      materials.prepared,
      compilation,
      materials.admission,
      materials.run_definition,
    )
    is Ok(checked) else {
    return false
  }
  @remote.remote_input_binding_body(binding) == "{}" &&
  @remote.remote_input_binding_matches_dispatch(binding, request) &&
  @remote.dispatch_request_task_scope(request) ==
  (
    @host.client_values_run_binding_definition_cid(checked),
    @host.client_values_run_binding_task_key(checked),
  )
}
