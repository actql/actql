///|
/// Reconstruct a historical Source identity from an already checked, original
/// envelope. Callers must first prove the matching dispatch cannot start.
fn resident_original_source_admission(
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  rebuilt : @host.ClientRunMaterials,
) -> Result[ResidentRunAdmission, @resident.ResidentDispatchRefusal] {
  if admission.source is Some(_) {
    return Ok(admission)
  }
  guard rebuilt.compilation is @host.Tasks(compilation) else {
    return Ok(admission)
  }
  let source = match resident_retained_task_index(rebuilt, request) {
    Some((_, selected)) => selected.source
    None => {
      guard bind_resident_source_dispatch(rebuilt, compilation, request)
        is Ok(bound) else {
        return Err(@resident.UnsupportedTask)
      }
      match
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
    }
  }
  Ok({
    ..admission,
    source: Some((source.source_ref, source.source_contract_cid)),
  })
}

///|
/// Lend the selected saved Source only to observers of a nonstartable attempt.
/// This reconstructs checked context. It admits no new dispatch or physical port.
pub fn resident_saved_source_admission(
  journal : @journal.Journal,
  admission : ResidentRunAdmission,
  attempt : String,
) -> Result[ResidentRunAdmission, ResidentHostIssue] {
  if admission.source is Some(_) {
    return Ok(admission)
  }
  let dispatch = match read_resident_saved_task_dispatch(journal, attempt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  resident_saved_dispatch_source_admission(admission, dispatch, record)
}

///|
fn resident_saved_dispatch_source_admission(
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  record : @remote.DispatchRecord,
) -> Result[ResidentRunAdmission, ResidentHostIssue] {
  if admission.source is Some(_) ||
    @remote.remote_runtime_record_startable(record) {
    return Ok(admission)
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(EnvelopeMissing)
  }
  let rebuilt = match rebuild_materials(admission, request, body) {
    Ok(value) => value
    Err(issue) => return Err(Refused(issue))
  }
  resident_original_source_admission(
    admission,
    request,
    @remote.remote_poll_dispatch_input_binding(dispatch),
    rebuilt,
  ).map_err(issue => Refused(issue))
}
