///|
#derive(Eq, Debug)
pub(all) enum ClientCombinedDebugResumeIssue {
  CombinedDebugResumeDenied
  CombinedDebugResumeChanged
  CombinedDebugResumeExpired
  CombinedDebugResumeReceipt(@publication.RunControlReadIssue)
  CombinedDebugResumeEncoding(ClientJournalEncodingIssue)
}

///|
/// Borrowed from the Run and Submission selected together in one snapshot.
pub(all) struct ClientJournalDebugObservation {
  run : ClientRunJournalEncoding
  revision : Int64
  intent : ClientSubmittedIntent
  state : ClientRunStateOriginal?
}

///|
fn ClientJournalDebugObservation::superseded(self : Self) -> Bool {
  guard self.state is Some(state) else { return false }
  @checkpoint.run_outcome_terminal(state.status) ||
  state.status is @publication.NeedsReconciliation
}

///|
fn ClientJournalDebugObservation::matches_boundary(
  self : Self,
  during_task : Bool,
) -> Bool {
  let run = self.run
  !run.cancellation_requested() &&
  run.dispatch_reserved &&
  run.physical_start_claimed == during_task &&
  run.checkpoint is None &&
  run.effect_material_originals is None &&
  client_submitted_intent_execution_profile(self.intent) == Debug &&
  self.revision < 2147483647L
}

///|
/// Only a retained source-free entry can be recompiled by another owner.
/// A live task or a saved terminal state never grants a new start.
pub fn ClientJournalDebugObservation::unstarted_entry(
  self : Self,
) -> ClientDebugPark? {
  guard self.matches_boundary(false) &&
    !self.superseded() &&
    self.run.debug_park is Some(park) &&
    park.task is None &&
    self.run.task_materials_cid is None &&
    client_request_input_cid(self.run.request) ==
    source_free_caller_input_intent_cid() else {
    return None
  }
  Some(park)
}

///|
pub fn ClientJournalDebugObservation::deadline_point(
  self : Self,
) -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
      key: client_request_scope_cid(self.run.request),
    },
    max_body_bytes: CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES.to_int64(),
  }
}

///|
/// The driver supplies the checked boundary it currently owns.
#derive(Eq)
pub(all) struct ClientCombinedDebugBoundary {
  step_id : String?
  logical_map_cid : String?
  task : ClientDebugTaskPark?
}

///|
/// Quote the same lifetime as the admitted Run and Submission. This supplies
/// the proposed park only, not authority to write or continue the Run.
pub fn ClientJournalDebugObservation::select_park(
  self : Self,
  reference : ClientSubmissionReferenceRecord,
  deadline : ClientJournalPhysicalRow,
  boundary : ClientCombinedDebugBoundary,
  observed_at : String,
) -> Result[ClientDebugPark, ClientCombinedDebugResumeIssue] {
  let run = self.run
  let during_task = boundary.task is Some(_)
  guard self.matches_boundary(during_task) &&
    !self.superseded() &&
    self.revision >= 0L &&
    self.revision < (if during_task { 2147483646L } else { 2147483645L }) &&
    run.debug_park is None &&
    deadline.key == client_request_scope_cid(run.request) &&
    deadline.revision == 0L &&
    deadline.body.length() == CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES &&
    client_request_lookup_deadline_expiry(
      reference,
      @publication.publication_contract_identity(run.definition),
      deadline,
    )
    is Some(lookup_expires) &&
    @publication.run_definition_lifetime(run.definition)
    is Some((_, valid_until)) &&
    client_debug_park_timestamp(observed_at) is Some(at) else {
    return Err(CombinedDebugResumeChanged)
  }
  let expires_at = if lookup_expires <= valid_until {
    lookup_expires
  } else {
    valid_until
  }
  guard client_debug_park_timestamp(expires_at) is Some(expires) else {
    return Err(CombinedDebugResumeChanged)
  }
  if at >= expires {
    return Err(CombinedDebugResumeExpired)
  }
  let park : ClientDebugPark = {
    paused_at: observed_at,
    expires_at,
    step_id: boundary.step_id,
    logical_map_cid: boundary.logical_map_cid,
    task: boundary.task,
  }
  if park.task is Some(task) {
    guard task.start_revision.to_int64() <= self.revision &&
      task.control_revision >= 2 &&
      task.control_revision % 2 == 0 else {
      return Err(CombinedDebugResumeChanged)
    }
  }
  if park.valid() {
    Ok(park)
  } else {
    Err(CombinedDebugResumeChanged)
  }
}

///|
pub fn ClientJournalDebugObservation::read_park(
  self : Self,
  observed_at : String,
  current : () -> Bool,
  refuse_expired~ : Bool = false,
) -> Result[(Int32, ClientDebugPark)?, ClientCombinedDebugResumeIssue] {
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard self.run.debug_park is Some(park) else { return Ok(None) }
  // A published stop supersedes the parked boundary in read-only views.
  if self.superseded() {
    return if refuse_expired {
      Err(CombinedDebugResumeChanged)
    } else {
      Ok(None)
    }
  }
  guard self.matches_boundary(park.task is Some(_)) &&
    self.revision > 0L &&
    client_debug_park_timestamp(observed_at) is Some(at) &&
    client_debug_park_timestamp(park.expires_at) is Some(expires) else {
    return Err(CombinedDebugResumeChanged)
  }
  guard current() else { return Err(CombinedDebugResumeDenied) }
  if at < expires {
    Ok(Some((self.revision.to_int(), park)))
  } else if refuse_expired {
    Err(CombinedDebugResumeExpired)
  } else {
    Ok(None)
  }
}

///|
pub fn ClientJournalDebugObservation::inspect_park(
  self : Self,
  observe_clock : () -> Int64,
  clock_floor : () -> Int64,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  resumable : (Bool) -> Bool,
) -> Result[String?, ClientCombinedDebugResumeIssue] {
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard self.run.debug_park is Some(_) else { return Ok(None) }
  guard @values.epoch_milliseconds_timestamp(
      Int64::max(observe_clock(), clock_floor()),
    )
    is Some(at) else {
    return Err(CombinedDebugResumeChanged)
  }
  let (revision, park) = match self.read_park(at, current) {
    Ok(Some(retained)) => retained
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let run = self.run
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard fund(bytes, nodes, depth) else {
    return Err(CombinedDebugResumeEncoding(CapacityExceeded))
  }
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard @publication.run_definition_namespace(run.definition)
    is Some(run_namespace) &&
    park.boundary_wire(
      run_namespace,
      client_request_authority_scope_cid(run.request),
      @publication.publication_contract_identity(run.definition),
      revision.to_int64(),
      bytes,
      nodes,
      depth,
      inspect=true,
      resume_available=resumable(park.task is Some(_)),
    )
    is Some(wire) else {
    return Err(CombinedDebugResumeChanged)
  }
  guard current() else { return Err(CombinedDebugResumeDenied) }
  Ok(Some(wire))
}

///|
/// Check the sealed command before lending a compiler the retained intent.
/// The accepting Write must repeat this against its own current snapshot.
pub fn ClientJournalDebugObservation::matches_resume(
  self : Self,
  command : @publication.RunEvidenceValue,
) -> Bool {
  let value = @publication.run_evidence_value_data(command)
  @publication.run_evidence_value_name(command) == "control_command" &&
  combined_control_text(value, "operation") == Some("resume") &&
  self.revision > 0L &&
  combined_control_revision(value, "expected_control_revision") ==
  Some(self.revision) &&
  combined_control_reference_matches(
    value,
    self.run.definition,
    client_request_authority_scope_cid(self.run.request),
  )
}

///|
/// Select the receipt from the observed Run. Only the atomic Write consuming
/// that same park and inserting this receipt can authorize continuation.
pub fn ClientJournalDebugObservation::resume_receipt(
  self : Self,
  command : @publication.RunEvidenceValue,
  accepted_at : String,
  current : () -> Bool,
) -> Result[ClientJournalPhysicalMutation, ClientCombinedDebugResumeIssue] {
  guard current() else { return Err(CombinedDebugResumeDenied) }
  let run = self.run
  guard run.debug_park is Some(park) &&
    self.matches_boundary(park.task is Some(_)) &&
    !self.superseded() &&
    self.matches_resume(command) else {
    return Err(CombinedDebugResumeChanged)
  }
  guard client_debug_park_timestamp(accepted_at) is Some(at) &&
    client_debug_park_timestamp(park.paused_at) is Some(paused) &&
    client_debug_park_timestamp(park.expires_at) is Some(expires) &&
    at >= paused else {
    return Err(CombinedDebugResumeChanged)
  }
  if at >= expires {
    return Err(CombinedDebugResumeExpired)
  }
  let (max_bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard current() else { return Err(CombinedDebugResumeDenied) }
  let scope = client_request_authority_scope_cid(run.request)
  guard @publication.run_definition_namespace(run.definition)
    is Some(run_namespace) &&
    park.boundary_wire(
      run_namespace,
      scope,
      @publication.publication_contract_identity(run.definition),
      self.revision,
      max_bytes,
      nodes,
      depth,
    )
    is Some(boundary) else {
    return Err(CombinedDebugResumeChanged)
  }
  let receipt = match
    @publication.issue_local_debug_resume_receipt(
      run.definition,
      command,
      boundary,
      self.revision.to_int() + 1,
      accepted_at,
      max_bytes,
      nodes,
      depth,
    ) {
    Ok(receipt) => receipt
    Err(issue) => return Err(CombinedDebugResumeReceipt(issue))
  }
  let receipt_write = match
    client_combined_control_receipt_mutation(
      client_request_scope_cid(run.request),
      self.revision.to_int(),
      receipt,
    ) {
    Ok(mutation) => mutation
    Err(issue) => return Err(CombinedDebugResumeEncoding(issue))
  }
  Ok(receipt_write)
}
