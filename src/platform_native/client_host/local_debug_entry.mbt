///|
/// The driver has paused, but no physical start has been claimed. A reservation
/// and its entry boundary become visible together in the original Run CAS.
priv struct NativeDebugEntry {
  accepted : NativeClientSubmittedIntentRecord
  boundary : @host.ClientCombinedDebugBoundary
  resume_command : @publication.RunEvidenceValue?
  epoch : NativeClientEpochAuthority
  current : () -> Bool
}

///|
fn NativeClientEpochAuthority::debug_observed_at(
  self : Self,
  reads : NativeClientJournalReadAccess,
) -> Result[String, NativeClientRunJournalIssue] {
  let floor = match self.custody(Some(reads)) {
    Ok((_, epoch, _)) => epoch.to_int64()
    Err(issue) => return Err(Epoch(issue))
  }
  guard @values.epoch_milliseconds_timestamp(
      Int64::max(floor, @env.now().reinterpret_as_int64()),
    )
    is Some(at) else {
    return Err(CustodyLost)
  }
  Ok(at)
}

///|
fn NativeClientRunJournal::read_debug_entry_original(
  self : Self,
  entry : NativeDebugEntry,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientRunRecord?, NativeClientRunJournalIssue] {
  self.invalidate_operation_submission()
  let accepted = entry.accepted
  let (submitted, run) = match
    self.retained_submission_with_run(accepted.reference, reads=Some(reads)) {
    Ok(Some((submitted, Some(run)))) => (submitted, run)
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard submitted.revision == accepted.revision &&
    @host.client_submitted_intent_cid(submitted.intent) ==
    @host.client_submitted_intent_cid(accepted.intent) &&
    submitted.run_admission is Some(_) &&
    submitted.run_state_original is None &&
    run.checkpoint is None &&
    run.physical_start_claimed == (entry.boundary.task is Some(_)) &&
    !run.cancellation_requested() &&
    (match (entry.resume_command, run.debug_park) {
      (None, None) => run.dispatch_reserved == run.physical_start_claimed
      (Some(command), Some(park)) =>
        (
          run.physical_start_claimed ||
          submitted.debug_entry_for(run, command) is Some(_)
        ) &&
        park.task == entry.boundary.task &&
        park.step_id == entry.boundary.step_id &&
        park.logical_map_cid == entry.boundary.logical_map_cid
      _ => false
    }) &&
    entry.boundary.step_id is Some(_) &&
    entry.boundary.logical_map_cid is Some(_) else {
    return Err(CustodyLost)
  }
  Ok(Some(run))
}

///|
fn NativeClientRunJournal::park_reserved_debug_entry(
  self : Self,
  reserved : NativeClientRunRecord,
  entry : NativeDebugEntry,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let observation : @host.ClientJournalDebugObservation = {
    run: reserved.journal_encoding(None),
    revision: reserved.revision,
    intent: entry.accepted.intent,
    state: None,
  }
  let deadline = match
    self.read_bounded_journal_point(observation.deadline_point(), Some(reads)) {
    Ok(Some(row)) => row
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  let at = match entry.epoch.debug_observed_at(reads) {
    Ok(at) => at
    Err(issue) => return Err(issue)
  }
  guard observation.select_park(
      entry.accepted.reference.original,
      deadline,
      entry.boundary,
      at,
    )
    is Ok(park) else {
    return Err(CustodyLost)
  }
  guard (entry.current)() else { return Err(AuthorizationDenied) }
  Ok({ ..reserved, debug_park: Some(park), })
}

///|
/// The caller owns the same transaction that reselected the Submission and
/// checked the driver's boundary. For an unstarted entry the same Write
/// must also hold the physical claim and Sample start.
fn NativeClientRunJournal::consume_debug_entry(
  self : Self,
  record : NativeClientRunRecord,
  intent : @host.ClientSubmittedIntent,
  command : @publication.RunEvidenceValue,
  at : String,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  guard record.debug_park is Some(_) else { return Err(CustodyLost) }
  let observed : @host.ClientJournalDebugObservation = {
    run: record.journal_encoding(None),
    revision: record.revision,
    intent,
    state: None,
  }
  let receipt = match observed.resume_receipt(command, at, current) {
    Ok(write) => write
    Err(CombinedDebugResumeDenied) => return Err(AuthorizationDenied)
    Err(CombinedDebugResumeEncoding(_)) => return Err(CapacityExceeded)
    Err(_) => return Err(CustodyLost)
  }
  let released = match
    self.save_with_operations({ ..record, debug_park: None, }, operations~) {
    Ok(saved) => saved
    Err(issue) => return Err(issue)
  }
  match apply_client_journal_mutation(self.database, receipt, operations) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  guard current() else { return Err(AuthorizationDenied) }
  Ok(released)
}

///|
/// Original installed source-free control profile, including its sealed CID.
/// The existing profile Owner checks the seal, map and submitted breakpoints.
let installed_source_free_debug_profile : String =
  #|{"execution":{"breakpoints":[],"default_until":"terminal","guards":null,"stop_on_entry":true},"retain":{"samples":{"capture_scope":"all_outputs","graph":{"max_edges":0,"max_nodes":0},"max_artifacts":128,"max_bytes":"4096","max_items":50,"required":false,"strategy":"execution_prefix","targets":[],"ttl_seconds":3600,"vectors":{"max_components_per_item":1}}},"self_cid":"sha256:f8cdf1df2fd3f2565070da9f518f15a1dbb7fa58df602c2bdfcfd3638e119438","version":"actql-control-profile/0.1"}

///|
fn NativeLocalRunPolicyBinding::entry_account(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity?,
) -> @authorization.AdmittedAccountConfiguration? {
  match self.https_write {
    Some(write) if request
      .map(original => {
        @host.client_request_authority_scope_cid(original) == self.scope
      })
      .unwrap_or(true) => write.authority.configured_https_write_account()
    Some(_) => None
    None => self.current_local_account_in_original_read(capture, request, true)
  }
}

///|
pub fn NativeLocalRunPolicyBinding::allows_initial_debug_control(
  self : Self,
  capture : NativeLocalJournalCapture,
  check_subject~ : NativeLocalConfiguredHttpsCheckSubject? = None,
) -> Bool {
  let selected = match check_subject {
    Some(subject) if subject.scope == self.scope &&
      subject.principal == self.principal &&
      subject.connection == self.connection => subject.account
    Some(_) => None
    None => self.entry_account(capture, None)
  }
  selected is Some(account) &&
  @local.installed_debug_control_allowed(
    account,
    self.principal,
    self.connection,
    pause=true,
  )
}

///|
fn[E] NativeLocalJournalCapture::park_values_before_start(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  run : NativeLocalValuesRunDefinition,
  accepted : NativeClientSubmittedIntentRecord,
  selection : NativeLocalValuesRunSelection,
  owner : @local.ClientInstalledManagedRun,
  input : NativeLocalValuesWorkInputs[E],
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let request = selection.request
  let { compiled, definition, .. } = run
  let (bytes, nodes, depth) = file_publication_contract_limits
  guard native_client_local_values_profile_supported(prepared) &&
    policy.current_in_original_read(self, Some(request), true) else {
    return Err(Journal(AuthorizationDenied))
  }
  guard @local.issue_program_publication_invocation(
      owner,
      prepared,
      compiled,
      definition,
      input.result_policy_cid,
      bytes,
      nodes,
      depth,
    )
    is Ok(_) &&
    @local.open_installed_managed_source_free_host(
      owner,
      prepared,
      request,
      input.installed_contracts,
      input.values_body,
      input.fragment_body,
      input.ordered_body,
      false,
    )
    is Ok(Some(setup)) else {
    return Err(CustodyLost)
  }
  let captured = @driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  defer stop_unstarted_values_setup(captured)
  guard policy.debug_resume is None else { return Err(CustodyLost) }
  let entry = match
    self.prepare_debug_driver(
      policy,
      prepared,
      request,
      compiled,
      definition,
      accepted,
      owner,
      captured,
      input.retain_work,
    ) {
    Ok((entry, _, _)) => entry
    Err(issue) => return Err(issue)
  }
  self.with_original_journal_queries((host, queries) => {
    guard physical_equal(host, policy.host) else { return Err(CustodyLost) }
    match
      host.journal.reserve_dispatch_with_operations(
        request,
        true,
        operations=queries.operation_access(),
        debug_entry=Some(entry),
      ) {
      Ok(ReserveDispatch) => Ok(())
      Ok(_) => Err(CustodyLost)
      Err(issue) => Err(Journal(issue))
    }
  })
}

///|
fn NativeLocalJournalCapture::prepare_debug_driver(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  accepted : NativeClientSubmittedIntentRecord,
  owner : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedDAG,
  retain : (Result[NativeClientValuesWork, NativeClientValuesWorkFailure]) -> Unit,
) -> Result[
  (
    NativeDebugEntry,
    @local.ClientCheckedRelationSampleProfile,
    @authorization.AdmittedAccountConfiguration,
  ),
  NativeLocalAdoptionIssue,
] {
  let (bytes, nodes, depth) = file_publication_contract_limits
  guard @local.reserve_installed_relation_sample_start(
      owner,
      prepared,
      request,
      compiled,
      definition,
      captured,
      debug_entry=true,
    )
    is Ok(_) else {
    return Err(ConfigurationLimit)
  }
  fn give_back(observation : @local.ClientLogicalObservation) -> Bool {
    // The original Run still borrows the body. Ok(false) returns this loan
    // without retiring that parent.
    let release = () => {
      @local.return_installed_logical_observation(observation) is Ok(_)
    }
    if release() {
      return true
    }
    retain(Err(local_values_work_failure(Configuration, cleanup=release)))
    false
  }
  let observation = match
    @local.prepare_installed_logical_observation(
      owner, prepared, compiled, definition, bytes, nodes, depth,
    ) {
    Ok(value) => value
    Err(issue) => {
      if @local.failed_logical_observation_cleanup(issue) is Some(pending) {
        ignore(give_back(pending))
      }
      return Err(ConfigurationLimit)
    }
  }
  let issued = @local.issue_installed_relation_sample_profile_journal_reference(
    owner,
    request,
    definition,
    observation,
    accepted.reference.wire,
    installed_source_free_debug_profile,
    bytes,
    nodes,
    depth,
    submitted_breakpoints?=if @host.client_submitted_intent_entry_breakpoint_count(
        accepted.intent,
      ) >
      0 {
      Some(accepted.intent)
    } else {
      None
    },
  )
  guard give_back(observation) && issued is Ok((profile, _, _, _, _)) else {
    return Err(CustodyLost)
  }
  let (principal, connection) = policy.subjects()
  guard policy.entry_account(self, Some(request)) is Some(account) &&
    @local.advance_installed_relation_sample_debug_entry(
      profile,
      owner,
      captured,
      account,
      principal,
      connection,
      PrepareEntry,
    )
    is Ok(_) &&
    @local.installed_relation_sample_debug_entry_boundary(
      profile, owner, captured,
    )
    is Some(boundary) else {
    return Err(Journal(AuthorizationDenied))
  }
  let entry : NativeDebugEntry = {
    accepted,
    boundary,
    resume_command: policy.debug_resume.map(debug => debug.command),
    epoch: policy.host.epoch,
    current: () => {
      policy
      .entry_account(self, Some(request))
      .map(live => live.configuration_cid() == account.configuration_cid())
      .unwrap_or(false)
    },
  }
  Ok((entry, profile, account))
}
