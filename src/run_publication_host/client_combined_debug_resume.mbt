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
  if saved.snapshot.state_original is Some(state) &&
    @checkpoint.run_outcome_terminal(state.original.status) {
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
/// Persist the currently owned boundary and its original lookup deadline.
/// The exact originals are checked by the same Journal Write that parks.
pub fn prepare_client_combined_debug_park(
  saved : ClientLocalSavedRunOriginal,
  park : ClientDebugPark,
  deadline : ClientJournalPhysicalRow,
  expected_revision : Int32,
  current : () -> Bool,
  fund_run : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientJournalPhysicalWritePlan, ClientCombinedDebugResumeIssue] {
  guard current() else { return Err(CombinedDebugResumeDenied) }
  let during_task = park.task is Some(_)
  guard combined_debug_run(saved, during_task) is Some((row, run)) &&
    row.revision == expected_revision.to_int64() &&
    row.revision < (if during_task { 2147483646L } else { 2147483645L }) &&
    run.debug_park is None &&
    deadline.key == row.key &&
    deadline.revision == 0L &&
    deadline.body.length() == CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES &&
    park.valid() &&
    client_request_lookup_deadline_expiry(
      saved.snapshot.record.reference,
      @publication.publication_contract_identity(run.definition),
      deadline,
    )
    is Some(lookup_expires) &&
    @publication.run_definition_lifetime(run.definition)
    is Some((_, valid_until)) &&
    park.expires_at <= lookup_expires &&
    park.expires_at <= valid_until else {
    return Err(CombinedDebugResumeChanged)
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
  Ok({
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
  })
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
) -> Result[ClientJournalPhysicalWritePlan, ClientCombinedDebugResumeIssue] {
  guard current() else { return Err(CombinedDebugResumeDenied) }
  guard saved.original.run.debug_park is Some(park) &&
    combined_debug_run(saved, park.task is Some(_)) is Some((row, run)) &&
    row.revision > 0L else {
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
    park.receipt_boundary(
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
      run.definition,
      scope,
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
  Ok({
    guards: [replacement.original, combined_debug_submission_guard(saved)],
    mutations: [receipt_write],
    exact_replacement: Some(replacement),
  })
}
