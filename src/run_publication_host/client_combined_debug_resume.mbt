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
fn ClientLocalSavedRunOriginal::debug_observation(
  self : Self,
) -> ClientJournalDebugObservation {
  let (row, run) = self.run()
  {
    run,
    revision: row.revision,
    intent: self.snapshot.record.intent,
    state: self.snapshot.state_original.map(state => state.original),
  }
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
fn combined_debug_run_successor(
  saved : ClientLocalSavedRunOriginal,
  row : ClientJournalPhysicalRow,
  changed : ClientRunJournalEncoding,
  fund_run : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  ClientJournalPhysicalExactReplacement,
  ClientCombinedDebugResumeIssue,
] {
  let body = match
    client_run_journal_row_body(
      changed,
      local_run_policy_originals=Some(saved.run_policy_wire),
      run_observation_originals=Some(saved.run_observation_wire),
      before_construction=Some(fund_run),
    ) {
    Ok(body) if body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES => body
    Ok(_) => return Err(CombinedDebugResumeEncoding(CapacityExceeded))
    Err(issue) => return Err(CombinedDebugResumeEncoding(issue))
  }
  Ok({
    original: { namespace_name: "client_runs", row, },
    revision: row.revision + 1L,
    body,
  })
}

///|
fn combined_debug_submission_guard(
  saved : ClientLocalSavedRunOriginal,
) -> ClientJournalPhysicalExactRow {
  {
    namespace_name: "client_submitted_intents",
    row: client_saved_submission_row(saved.snapshot),
  }
}

///|
/// The Run's existing lookup deadline point. Its exact body is part of the
/// guarded park Write.
pub fn client_combined_debug_deadline_point(
  saved : ClientLocalSavedRunOriginal,
) -> ClientJournalPhysicalBodyTarget {
  saved.debug_observation().deadline_point()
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
/// Observe only a current and unexpired park on the exact authorized Run.
pub fn read_client_combined_debug_park(
  saved : ClientLocalSavedRunOriginal,
  observed_at : String,
  current : () -> Bool,
  refuse_expired~ : Bool = false,
) -> Result[(Int32, ClientDebugPark)?, ClientCombinedDebugResumeIssue] {
  saved.debug_observation().read_park(observed_at, current, refuse_expired~)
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
/// Project the authorized park using the existing Inspect envelope. The
/// continuation owner, not the persisted bytes, decides resume availability.
pub fn inspect_client_combined_debug_park(
  saved : ClientLocalSavedRunOriginal,
  observe_clock : () -> Int64,
  clock_floor : () -> Int64,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  can_resume~ : Bool = false,
  live_task~ : Bool = false,
) -> Result[String?, ClientCombinedDebugResumeIssue] {
  saved
  .debug_observation()
  .inspect_park(observe_clock, clock_floor, current, fund, during_task => {
    can_resume &&
    (if during_task {
      live_task
    } else {
      client_local_saved_debug_entry_resume(saved) is Some(_)
    })
  })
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
/// Persist the currently owned boundary and its original lookup deadline.
/// The exact originals are checked by the same Journal Write that parks.
pub fn prepare_client_combined_debug_park(
  saved : ClientLocalSavedRunOriginal,
  deadline : ClientJournalPhysicalRow,
  boundary : ClientCombinedDebugBoundary,
  observed_at : String,
  expected_revision : Int32,
  current : () -> Bool,
  fund_run : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  (ClientJournalPhysicalWritePlan, ClientDebugPark),
  ClientCombinedDebugResumeIssue,
] {
  guard current() else { return Err(CombinedDebugResumeDenied) }
  let (row, run) = saved.run()
  guard row.key == client_request_scope_cid(run.request) &&
    row.revision == expected_revision.to_int64() else {
    return Err(CombinedDebugResumeChanged)
  }
  let park = match
    saved
    .debug_observation()
    .select_park(
      saved.snapshot.record.reference,
      deadline,
      boundary,
      observed_at,
    ) {
    Ok(park) => park
    Err(issue) => return Err(issue)
  }
  let replacement = match
    combined_debug_run_successor(
      saved,
      row,
      { ..run, debug_park: Some(park), },
      fund_run,
    ) {
    Ok(replacement) => replacement
    Err(issue) => return Err(issue)
  }
  guard current() else { return Err(CombinedDebugResumeDenied) }
  let plan = {
    guards: [
      replacement.original,
      combined_debug_submission_guard(saved),
      {
        namespace_name: CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
        row: deadline,
      },
    ],
    mutations: [],
    exact_replacement: Some(replacement),
  }
  Ok((plan, park))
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

///|
/// Prepare one acceptance Write under the existing physical owner. The plan
/// consumes the park and inserts its receipt together. A caller may start
/// the continuation only after it has acknowledged this exact Write.
/// The caller holds the funded command and receipt construction workspace.
pub fn prepare_client_combined_debug_resume(
  saved : ClientLocalSavedRunOriginal,
  command : @publication.RunEvidenceValue,
  accepted_at : String,
  current : () -> Bool,
  fund_run : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  (ClientJournalPhysicalWritePlan, ClientCombinedDebugAcceptedEntry?),
  ClientCombinedDebugResumeIssue,
] {
  let receipt_write = match
    saved.debug_observation().resume_receipt(command, accepted_at, current) {
    Ok(write) => write
    Err(issue) => return Err(issue)
  }
  let (row, run) = saved.run()
  guard run.debug_park is Some(park) else {
    return Err(CombinedDebugResumeChanged)
  }
  let replacement = match
    combined_debug_run_successor(
      saved,
      row,
      { ..run, debug_park: None, },
      fund_run,
    ) {
    Ok(replacement) => replacement
    Err(issue) => return Err(issue)
  }
  guard current() else { return Err(CombinedDebugResumeDenied) }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [replacement.original, combined_debug_submission_guard(saved)],
    mutations: [receipt_write],
    exact_replacement: Some(replacement),
  }
  let entry = if park.task is None {
    Some({
      run: replacement,
      receipt: {
        namespace_name: receipt_write.target.namespace_name,
        row: {
          key: receipt_write.target.key,
          revision: 0L,
          body: receipt_write.body,
        },
      },
    })
  } else {
    None
  }
  Ok((plan, entry))
}

///|
/// The original physical owner advances this proof only after an acknowledged
/// task park or resume. A cold observer cannot construct a live stop right.
struct ClientCombinedDebugTaskBoundary {
  start_revision : Int32
  replacement : ClientJournalPhysicalExactReplacement
}

///|
pub fn client_combined_debug_task_boundary(
  boundary : ClientCombinedDebugBoundary,
  replacement : ClientJournalPhysicalExactReplacement,
) -> ClientCombinedDebugTaskBoundary? {
  boundary.task.map(task => {
    start_revision: task.start_revision,
    replacement,
  })
}

///|
pub fn client_combined_debug_resumed_task(
  saved : ClientLocalSavedRunOriginal,
  replacement : ClientJournalPhysicalExactReplacement,
) -> ClientCombinedDebugTaskBoundary? {
  saved.original.run.debug_park.bind(park => {
    park.task.map(task => { start_revision: task.start_revision, replacement, })
  })
}

///|
/// The accepted entry authorizes one physical start with its original
/// dispatch. A resumed task already owns its physical start.
struct ClientCombinedDebugAcceptedEntry {
  run : ClientJournalPhysicalExactReplacement
  receipt : ClientJournalPhysicalExactRow
}

///|
fn ClientCombinedDebugAcceptedEntry::matches_dispatch(
  self : Self,
  dispatch : ClientJournalPhysicalRow,
  reopened~ : Bool = false,
) -> Bool {
  if reopened {
    let parked = self.run.original.row
    return parked.key == dispatch.key &&
      parked.revision == dispatch.revision &&
      parked.body == dispatch.body &&
      self.run.revision == parked.revision + 1L
  }
  self.run.original.row.key == dispatch.key &&
  self.run.original.row.revision == dispatch.revision + 1L &&
  self.run.revision == dispatch.revision + 2L &&
  self.run.body == dispatch.body
}

///|
/// Only an unstarted entry park can be rebuilt for a cold resume.
pub fn client_local_saved_debug_entry_resume(
  saved : ClientLocalSavedRunOriginal,
) -> (
  @publication.PublicationContract,
  @publication.PublicationContract,
  ClientDebugPark,
  ClientSubmittedIntent,
  ClientRequestIdentity,
  String,
)? {
  let observed = saved.debug_observation()
  guard observed.unstarted_entry() is Some(park) && saved.support() is None else {
    return None
  }
  let run = observed.run
  Some(
    (
      run.definition,
      saved.policy.retention,
      park,
      saved.snapshot.record.intent,
      run.request,
      client_submission_reference_record_wire(saved.snapshot.record.reference),
    ),
  )
}
