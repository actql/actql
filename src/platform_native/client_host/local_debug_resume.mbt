///|
/// Rebind the submitted program without re-entering ingress. This selection
/// authorizes no start. The driver and the parked revision must still match
/// in the acceptance Write.
priv struct NativeLocalDebugResume {
  session : NativeLocalDebugSession
  submitted : NativeClientSubmittedIntentRecord
  namespace_id : String
  attempt : String
  revision : Int64
  command : @publication.RunEvidenceValue
}

///|
fn NativeLocalDebugResume::matches_submission(
  self : Self,
  input : NativeLocalPreparedSubmission,
) -> Bool {
  self.submitted.reference.original.wire == input.reference.original.wire &&
  self.submitted.run_admission is Some(admission) &&
  input.scope == @host.client_request_authority_scope_cid(admission.request) &&
  input.preparing_attempt == (self.namespace_id, self.attempt) &&
  @host.client_submitted_intent_wire(self.submitted.intent) ==
  @host.client_submitted_intent_wire(input.intent) &&
  input.preparation.intent_cid ==
  @host.client_submitted_intent_cid(input.intent) &&
  native_client_submitted_preparation(input.preparation)
  is Computation(prepared) &&
  !@host.prepared_client_has_checked_sources(prepared) &&
  @host.prepared_client_composed_infer_count(prepared) == Some(0) &&
  @host.prepared_client_serialization_occurrences(prepared).is_empty()
}

///|
fn NativeClientSubmittedIntentRecord::debug_entry_for(
  self : Self,
  run : NativeClientRunRecord,
  command : @publication.RunEvidenceValue,
) -> @host.ClientDebugPark? {
  guard self.run_admission is Some(admission) &&
    admission.run_definition_cid ==
    @publication.publication_contract_identity(run.definition) &&
    self.run_state_original is None &&
    self.run_state_observation == Some((0L, None)) &&
    !self.cancelled_before_admission &&
    run.checkpoint is None else {
    return None
  }
  let observation : @host.ClientJournalDebugObservation = {
    run: run.journal_encoding(None),
    revision: run.revision,
    intent: self.intent,
    state: None,
  }
  guard observation.matches_resume(command) else { return None }
  observation.unstarted_entry()
}

///|
fn NativeLocalDebugResume::matches_run(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
) -> Bool {
  self.revision == run.revision &&
  self.submitted.reference.original.wire == submitted.reference.original.wire &&
  self.submitted.revision == submitted.revision &&
  @host.client_submitted_intent_cid(self.submitted.intent) ==
  @host.client_submitted_intent_cid(submitted.intent) &&
  submitted.debug_entry_for(run, self.command) is Some(_)
}

///|
pub fn NativeLocalRunPolicyBinding::select_debug_entry_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  original : NativeClientOriginalRunSelection,
  namespace_id : String,
  command : @publication.RunEvidenceValue,
  session : NativeLocalDebugSession,
) -> Result[
  Result[
    (NativeLocalRunPolicyBinding, NativeClientSubmittedIntentRecord, String),
    @host.ClientCombinedDebugResumeIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  guard self.scope == original.scope &&
    @publication.run_definition_namespace(original.definition) ==
    Some(namespace_id) &&
    self.preparation_claim is None &&
    self.debug_resume is None &&
    self.entry_account(capture, Some(original.request)) is Some(account) &&
    @local.installed_debug_control_allowed(
      account,
      self.principal,
      self.connection,
      pause=false,
    ) else {
    return Err(Journal(AuthorizationDenied))
  }
  capture.with_original_journal_queries((host, queries) => {
    guard physical_equal(host, self.host) else { return Err(CustodyLost) }
    let reads = queries.operation_access().reads
    queries.with_original_journal_snapshot(reads, () => {
      let (submitted, run) = match
        host.journal.read_selected_saved_run_locked(host.epoch, original, reads) {
        Ok(pair) => pair
        Err(issue) => return Err(Journal(issue))
      }
      guard @publication.publication_contract_identity(run.definition) ==
        @publication.publication_contract_identity(original.definition) else {
        return Err(Journal(ForeignRun))
      }
      guard submitted.debug_entry_for(run, command) is Some(_) else {
        return Ok(Err(CombinedDebugResumeChanged))
      }
      let at = match host.epoch.debug_observed_at(reads) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let observed : @host.ClientJournalDebugObservation = {
        run: run.journal_encoding(None),
        revision: run.revision,
        intent: submitted.intent,
        state: None,
      }
      match
        observed.read_park(
          at,
          () => {
            self.current_in_original_read(capture, Some(original.request), true)
          },
          refuse_expired=true,
        ) {
        Ok(Some(_)) => ()
        Ok(None) => return Ok(Err(CombinedDebugResumeChanged))
        Err(issue) => return Ok(Err(issue))
      }
      let attempt = match
        @host.read_client_submission_preparing_attempt(
          namespace_id,
          submitted.reference.original,
          submitted.intent,
          (namespace_name, key, max_body_bytes) => {
            host.journal.read_bounded_journal_point(
              { key: { namespace_name, key, }, max_body_bytes, },
              Some(reads),
            )
          },
          NativeClientRunJournalIssue::CustodyLost,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(Journal(issue))
      }
      let requested : NativeLocalDebugResume = {
        session,
        submitted,
        namespace_id,
        attempt,
        revision: run.revision,
        command,
      }
      Ok(Ok(({ ..self, debug_resume: Some(requested), }, submitted, attempt)))
    })
  })
}

///|
/// The checked driver is prepared on the actual Work ledger. It cannot be
/// substituted for a second driver after the start revision is acknowledged.
struct NativeLocalDebugStart {
  mut live : NativeDebugTask?
  policy : NativeLocalRunPolicyBinding
  requested : NativeLocalDebugResume
  result_policy_cid : String
  retain : (Result[NativeClientValuesWork, NativeClientValuesWorkFailure]) -> Unit
}

///|
fn NativeLocalDebugStart::claim(
  self : Self,
  access : NativeLocalValuesOriginalAccess,
  owner : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captured : @strategy.CapturedDAG,
) -> Result[
  (
    NativeClientWorkFirstStart,
    (@publication.RunEvidenceValue, @publication.PublicationContract),
  ),
  NativeClientValuesWorkIssue,
] {
  let policy = self.policy
  let request = access.request
  guard physical_equal(access.host, policy.host) &&
    debug_step_command(self.requested.command) is Some(stepping) else {
    return Err(Configuration)
  }
  let (bytes, nodes, depth) = file_publication_contract_limits
  guard @local.issue_program_publication_invocation(
      owner,
      prepared,
      compiled,
      definition,
      self.result_policy_cid,
      bytes,
      nodes,
      depth,
    )
    is Ok(invocation) else {
    return Err(Configuration)
  }
  let capture = access.operation.receiver.capture
  access.in_original_read((operations, current) => {
    if current() is Err(issue) {
      return Err(issue)
    }
    let (entry, profile, account) = match
      capture.prepare_debug_driver(
        policy,
        prepared,
        request,
        compiled,
        definition,
        self.requested.submitted,
        owner,
        captured,
        self.retain,
      ) {
      Ok(value) => value
      Err(Journal(AuthorizationDenied)) => return Err(AuthorizationDenied)
      Err(_) => return Err(Configuration)
    }
    let (principal, connection) = policy.subjects()
    guard entry.resume_command is Some(_) &&
      @local.installed_relation_sample_debug_resume_allowed(
        profile, owner, captured, account, principal, connection,
      ) else {
      return Err(AuthorizationDenied)
    }
    guard access.fund_debug_receipt() else { return Err(Configuration) }
    let (control, resolved, program, plan, _) = @local.installed_relation_sample_profile_start_original(
      profile,
    )
    let expected = self.requested.revision + 2L
    guard physical_equal(prepared, program) &&
      physical_equal(compiled, plan) &&
      @host.client_relation_sample_start_write(
        request,
        definition,
        entry.accepted.intent,
        expected,
        control,
        resolved,
        (size, count, level) => access.fund_debug_projection(size, count, level),
      )
      is Some(sample) else {
      return Err(Configuration)
    }
    let start = match
      claim_native_client_retained_work_first_start_with_operations(
        access.host.journal,
        request,
        () => current().map_err(issue => OriginalOperation(issue)),
        NoPendingSourceInventory,
        operations~,
        debug_start=Some((entry, expected, sample)),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue.values_start_issue())
    }
    guard start.first_physical_start_revision() is Some(revision) &&
      revision == expected &&
      revision <= 2147483647L &&
      (entry.current)() &&
      @local.acknowledge_installed_relation_sample_start(
        owner,
        prepared,
        request,
        compiled,
        definition,
        captured,
        revision.to_int(),
      )
      is Ok(_) &&
      @local.advance_installed_relation_sample_debug_entry(
        profile,
        owner,
        captured,
        account,
        principal,
        connection,
        if stepping {
          ResumeEntryStep(revision.to_int())
        } else {
          ResumeEntryTerminal(revision.to_int())
        },
      )
      is Ok(_) else {
      return Err(Start(NeedsOriginalReconciliation))
    }
    self.live = Some({
      stepping,
      pending: None,
      refused: false,
      start,
      entry,
      access,
      owner,
      run: captured,
      profile,
      start_revision: revision.to_int(),
      account,
    })
    Ok((start, invocation))
  })
}

///|
fn NativeLocalValuesOriginalAccess::fund_debug_receipt(self : Self) -> Bool {
  let (size, count, level) = @publication.local_debug_control_evidence_limits()
  self.fund_debug_projection(size, count, level)
}

///|
fn NativeLocalValuesOriginalAccess::fund_debug_projection(
  self : Self,
  size : Int32,
  count : Int32,
  level : Int32,
) -> Bool {
  self.operation.receiver.capture.with_original_journal_queries((host, queries) => {
    guard physical_equal(host, self.host) &&
      queries.fund_control_projection(size, count, level, issuing=true) else {
      return Err(ConfigurationLimit)
    }
    Ok(())
  })
  is Ok(_)
}
