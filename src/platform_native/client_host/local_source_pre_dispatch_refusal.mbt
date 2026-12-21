///|
// A resumed submission still holds its original RunRead and submit authority.
// The Journal Write orders the existing refusal against any physical claim.
fn NativeLocalJournalCapture::recover_delegated_source_pre_dispatch_refusal(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  reference : NativeClientSubmissionReference,
  admission : NativeClientSubmittedRunAdmission,
  prepared : @host.PreparedClientProgram,
  clock : () -> String,
  selection_current : () -> Bool,
  https_write : NativeLocalConfiguredHttpsWrite?,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  guard authority.current_in_original_run_read(self) else {
    return Err(Journal(AuthorizationDenied))
  }
  self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    let journal = host.journal
    let (run, receipt) = match
      queries.with_original_journal_snapshot(reads, () => {
        journal
        .read_source_delegation_for_refusal(admission, reads)
        .map_err(issue => Journal(issue))
      }) {
      Ok((run, Some(receipt))) => (run, receipt)
      Ok((_, None)) => return Ok(false)
      Err(issue) => return Err(issue)
    }
    guard authority.current_in_original_run_read(self) else {
      return Err(Journal(AuthorizationDenied))
    }
    if !run.dispatch_reserved ||
      run.physical_start_claimed ||
      run.cancellation_requested() ||
      run.checkpoint is Some(_) {
      return Ok(true)
    }
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let current = () => {
      selection_current() &&
      authority.current_in_original_run_read(self) &&
      self.original_submit_allowed(
        host,
        material,
        authority.principal,
        authority.connection,
        authority.scope,
        https_write~,
      )
      is Ok(true)
    }
    journal
    .transaction_with_commit_policy(
      () => {
        if !current() {
          return Err(AuthorizationDenied)
        }
        journal
        .retain_delegated_source_pre_dispatch_refusal_locked(
          reference,
          admission,
          prepared,
          clock(),
          reads,
          (retained, working) => {
            guard @execution.checked_preparation_add_product(
                retained, working, 1L,
              )
              is Some(execution) else {
              return false
            }
            let raw = if @resources.has_managed_allocator_placement() {
              execution
            } else {
              0L
            }
            queries.prepare_metadata_construction(retained, execution, raw)
            is Ok(_)
          },
          plan => {
            queries
            .stage_journal_write_plan({
              ..plan,
              guards: FixedArray::from_iter(
                plan.guards.iter().concat([receipt].iter()),
              ),
            })
            .map_err(issue => {
              match issue {
                JournalStageConflict(issue) | JournalStageFailed(issue) => issue
              }
            })
          },
        )
        .bind(_ => if current() { Ok(true) } else { Err(AuthorizationDenied) })
      },
      reads=Some(reads),
      return_refused_write=true,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
fn NativeClientRunJournal::read_source_delegation_for_refusal(
  self : Self,
  admission : NativeClientSubmittedRunAdmission,
  reads : NativeClientJournalReadAccess,
) -> Result[
  (NativeClientRunRecord, @host.ClientJournalPhysicalExactRow?),
  NativeClientRunJournalIssue,
] {
  let request = admission.request
  let run = match self.retained(request, reads=Some(reads)) {
    Ok(Some(run)) => run
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard @publication.publication_contract_identity(run.definition) ==
    admission.run_definition_cid else {
    return Err(CustodyLost)
  }
  self.read_source_delegation_receipt(run, reads).map(receipt => (run, receipt))
}

///|
fn NativeClientRunJournal::read_source_delegation_receipt(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientJournalPhysicalExactRow?, NativeClientRunJournalIssue] {
  let receipt : Ref[@host.ClientJournalPhysicalExactRow?] = Ref(None)
  let read_access = Some(reads)
  let construction = run_metadata_construction(self.database, read_access)
  @host.observe_client_source_delegation_original(
    run.request,
    run.definition,
    (table, key, limit) => {
      self
      .read_bounded_journal_point(
        { key: { namespace_name: table, key, }, max_body_bytes: limit, },
        read_access,
      )
      .map(row => {
        receipt.val = row.map(original => {
          namespace_name: table,
          row: original,
        })
        row
      })
    },
    (bytes, nodes, depth) => {
      // Standalone Journals use the same bounded decoder without a scoped
      // construction callback. Installed Journals fund the active Read.
      construction
      .map(fund => {
        fund(bytes.to_int64(), nodes.to_int64(), depth.to_int64()) is Ok(_)
      })
      .unwrap_or(true)
    },
    NativeClientRunJournalIssue::CustodyLost,
  ).bind(delegated => {
    if !delegated {
      Ok(None)
    } else if receipt.val is Some(_) {
      Ok(receipt.val)
    } else {
      Err(CustodyLost)
    }
  })
}

///|
fn NativeClientRunJournal::retain_delegated_source_pre_dispatch_refusal_locked(
  self : Self,
  reference : NativeClientSubmissionReference,
  admission : NativeClientSubmittedRunAdmission,
  prepared : @host.PreparedClientProgram,
  at : String,
  reads : NativeClientJournalReadAccess,
  fund : (Int64, Int64) -> Bool,
  stage : (@host.ClientJournalPhysicalWritePlan) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ],
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.transaction_active else { return Err(CustodyLost) }
  let request = admission.request
  let selected : Ref[NativeClientRunRecord?] = Ref(None)
  let saved = match
    self.read_saved_submission_snapshot(reference, Some(reads), selected) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard selected.val is Some(run) &&
    @host.client_request_identity_relation(request, run.request) is SameRequest &&
    @publication.publication_contract_identity(run.definition) ==
    admission.run_definition_cid &&
    @host.client_saved_submission_record(saved).run_admission
    is Some((_, _, revision)) &&
    revision == admission.revision else {
    return Err(CustodyLost)
  }
  let record = @host.client_saved_submission_record(saved)
  if !run.dispatch_reserved ||
    run.physical_start_claimed ||
    run.cancellation_requested() ||
    run.checkpoint is Some(_) ||
    record.run_state_original is Some(_) {
    return Ok(())
  }
  guard run.effect_material_originals is None && run.debug_park is None else {
    return Err(CustodyLost)
  }
  match
    @host.prepare_client_adopted_source_pre_dispatch_refusal(
      saved, prepared, at, fund,
    ) {
    Ok(Some(plan)) => stage(plan)
    Err(Encoding(CapacityExceeded)) => Err(CapacityExceeded)
    _ => Err(CustodyLost)
  }
}

///|
// Only a Run with an exact delegated acquisition can have this refusal.
// Check the saved Submission inside the same Write as the physical claim.
fn NativeClientRunJournal::has_pre_dispatch_source_refusal_locked(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[Bool, NativeClientRunJournalIssue] {
  match self.read_source_delegation_receipt(run, reads) {
    Ok(None) => return Ok(false)
    Ok(Some(_)) => ()
    Err(issue) => return Err(issue)
  }
  let reads = Some(reads)
  let key = @host.client_request_caller_id(run.request)
  let row = match
    client_journal_read(self.database, "client_submitted_intents", key, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(false)
    Err(issue) => return Err(issue)
  }
  let record = match
    @host.decode_client_submitted_journal_row(
      row.body,
      before_construction=submitted_decode_construction(self.database, reads),
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard record.run_state_original is Some(_) &&
    record.run_admission is Some((request, definition, _)) &&
    @host.client_request_identity_relation(request, run.request) is SameRequest &&
    definition == @publication.publication_contract_identity(run.definition) else {
    return Ok(false)
  }
  let reference = native_submission_reference_record(record.reference)
  self
  .saved_run_state_locked(reference, request, reads~)
  .bind(pair => {
    restore_native_saved_run_state(pair.0, pair.1).map(result => {
      result.0 is Some(state) && state.is_unpublished_terminal()
    })
  })
}
