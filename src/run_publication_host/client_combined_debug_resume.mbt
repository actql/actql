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
fn combined_debug_park_superseded(saved : ClientLocalSavedRunOriginal) -> Bool {
  guard saved.snapshot.state_original is Some(state) else { return false }
  let status = state.original.status
  @checkpoint.run_outcome_terminal(status) ||
  status is @publication.NeedsReconciliation
}

///|
fn combined_debug_run(
  saved : ClientLocalSavedRunOriginal,
  during_task : Bool,
) -> (ClientJournalPhysicalRow, ClientRunJournalEncoding)? {
  let (row, run) = saved.run()
  guard !run.cancellation_requested() &&
    run.dispatch_reserved &&
    run.physical_start_claimed == during_task &&
    run.checkpoint is None &&
    run.effect_material_originals is None &&
    client_submitted_intent_execution_profile(saved.snapshot.record.intent) ==
    Debug &&
    row.revision < 2147483647L else {
    return None
  }
  if combined_debug_park_superseded(saved) {
    return None
  }
  Some((row, run))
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
  let (row, _) = saved.run()
  {
    key: {
      namespace_name: CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
      key: row.key,
    },
    max_body_bytes: CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES.to_int64(),
  }
}

///|
/// The driver supplies the checked boundary it currently owns.
pub(all) struct ClientCombinedDebugBoundary {
  step_id : String?
  logical_map_cid : String?
  task : ClientDebugTaskPark?
}

///|
/// Quote the same lifetime as the admitted Run and Submission. This supplies
/// the proposed park only, not authority to write or continue the Run.
fn select_client_combined_debug_park(
  saved : ClientLocalSavedRunOriginal,
  deadline : ClientJournalPhysicalRow,
  boundary : ClientCombinedDebugBoundary,
  observed_at : String,
) -> Result[ClientDebugPark, ClientCombinedDebugResumeIssue] {
  let (row, run) = saved.run()
  guard deadline.key == row.key &&
    deadline.revision == 0L &&
    deadline.body.length() == CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES &&
    client_request_lookup_deadline_expiry(
      saved.snapshot.record.reference,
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
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard saved.original.run.debug_park is Some(park) else { return Ok(None) }
  // A published stop supersedes the parked boundary in read-only views.
  if !refuse_expired && combined_debug_park_superseded(saved) {
    return Ok(None)
  }
  guard combined_debug_run(saved, park.task is Some(_)) is Some((row, _)) &&
    row.revision > 0L &&
    client_debug_park_timestamp(observed_at) is Some(at) &&
    client_debug_park_timestamp(park.expires_at) is Some(expires) else {
    return Err(CombinedDebugResumeChanged)
  }
  guard current() else { return Err(CombinedDebugResumeDenied) }
  if at < expires {
    Ok(Some((row.revision.to_int(), park)))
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
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard saved.original.run.debug_park is Some(_) else { return Ok(None) }
  guard @values.epoch_milliseconds_timestamp(
      Int64::max(observe_clock(), clock_floor()),
    )
    is Some(at) else {
    return Err(CombinedDebugResumeChanged)
  }
  let (revision, park) = match
    read_client_combined_debug_park(saved, at, current) {
    Ok(Some(retained)) => retained
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let (_, run) = saved.run()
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
      resume_available=can_resume &&
        (if park.task is Some(_) {
          live_task
        } else {
          client_local_saved_debug_entry_resume(saved) is Some(_)
        }),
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
  let during_task = boundary.task is Some(_)
  guard combined_debug_run(saved, during_task) is Some((row, run)) &&
    row.revision == expected_revision.to_int64() &&
    row.revision < (if during_task { 2147483646L } else { 2147483645L }) &&
    run.debug_park is None else {
    return Err(CombinedDebugResumeChanged)
  }
  let park = match
    select_client_combined_debug_park(saved, deadline, boundary, observed_at) {
    Ok(park) => park
    Err(issue) => return Err(issue)
  }
  if park.task is Some(task) {
    guard task.start_revision.to_int64() <= row.revision &&
      task.control_revision >= 2 &&
      task.control_revision % 2 == 0 else {
      return Err(CombinedDebugResumeChanged)
    }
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
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard saved.original.run.debug_park is Some(park) &&
    combined_debug_run(saved, park.task is Some(_)) is Some((row, run)) &&
    row.revision > 0L &&
    combined_control_revision(
      @publication.run_evidence_value_data(command),
      "expected_control_revision",
    ) ==
    Some(row.revision) else {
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
      row.revision,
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
      row.revision.to_int() + 1,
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
      row.key,
      row.revision.to_int(),
      receipt,
    ) {
    Ok(mutation) => mutation
    Err(issue) => return Err(CombinedDebugResumeEncoding(issue))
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
  guard combined_debug_run(saved, false) is Some((_, run)) &&
    run.debug_park is Some(park) &&
    park.task is None &&
    saved.support() is None &&
    run.task_materials_cid is None &&
    client_request_input_cid(run.request) ==
    source_free_caller_input_intent_cid() else {
    return None
  }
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
