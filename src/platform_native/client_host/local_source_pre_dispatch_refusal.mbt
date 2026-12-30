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
    if !run.dispatch_reserved ||
      run.physical_start_claimed ||
      run.cancellation_requested() ||
      run.checkpoint is Some(_) {
      return if authority.current_in_original_run_read(self) {
        Ok(true)
      } else {
        Err(Journal(AuthorizationDenied))
      }
    }
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let current = () => {
      // The configured HTTPS write checks this same Read before consulting
      // its live Account. Keep the independent RunRead ownership fence.
      selection_current() &&
      authority.belongs_to_original_run_read(self) &&
      (https_write is Some(_) || self.check_current_in_original_read() is Ok(_)) &&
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
        .retain_unstarted_pre_dispatch_refusal_locked(
          reference,
          admission,
          prepared,
          clock(),
          queries,
          DelegatedAcquisition(receipt),
          None,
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
  let read_access = Some(reads)
  let construction = run_metadata_construction(self.database, read_access)
  @host.read_client_source_delegation_original(
    run.request,
    run.definition,
    (table, key, limit) => {
      self.read_bounded_journal_point(
        { key: { namespace_name: table, key, }, max_body_bytes: limit, },
        read_access,
      )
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
  )
}

///|
priv enum NativeUnstartedRunProof {
  DelegatedAcquisition(@host.ClientJournalPhysicalExactRow)
  ReturnedWorkPreparation(Int64, String)
}

///|
fn NativeClientRunJournal::retain_unstarted_pre_dispatch_refusal_locked(
  self : Self,
  reference : NativeClientSubmissionReference,
  admission : NativeClientSubmittedRunAdmission,
  prepared : @host.PreparedClientProgram,
  at : String,
  queries : NativeLocalJournalReadQueries,
  proof : NativeUnstartedRunProof,
  diagnostic : (String, String)?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = queries.access()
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
  if run.physical_start_claimed ||
    run.cancellation_requested() ||
    run.checkpoint is Some(_) ||
    record.run_state_original is Some(_) {
    return match proof {
      DelegatedAcquisition(_) => Ok(())
      ReturnedWorkPreparation(_, _) => Err(CustodyLost)
    }
  }
  guard run.debug_park is None else { return Err(CustodyLost) }
  match proof {
    DelegatedAcquisition(_) => {
      if !run.dispatch_reserved {
        return Ok(())
      }
      guard run.effect_material_originals is None else {
        return Err(CustodyLost)
      }
    }
    ReturnedWorkPreparation(revision, binding) => {
      guard run.revision == revision && run.publication_binding == Some(binding) else {
        return Err(CustodyLost)
      }
    }
  }
  let plan = match
    @host.prepare_client_pre_dispatch_refusal(saved, prepared, at, diagnostic, (
      retained,
      working,
    ) => {
      guard @execution.checked_preparation_add_product(retained, working, 1L)
        is Some(execution) else {
        return false
      }
      queries.fund_read_metadata(retained, execution) is Ok(_)
    }) {
    Ok(Some(plan)) => plan
    Err(Encoding(CapacityExceeded)) => return Err(CapacityExceeded)
    _ => return Err(CustodyLost)
  }
  let guarded = match proof {
    DelegatedAcquisition(receipt) =>
      {
        ..plan,
        guards: FixedArray::from_iter(
          plan.guards.iter().concat([receipt].iter()),
        ),
      }
    ReturnedWorkPreparation(_, _) => plan
  }
  queries
  .stage_journal_write_plan(guarded)
  .map_err(issue => {
    match issue {
      JournalStageConflict(issue) | JournalStageFailed(issue) => issue
    }
  })
}

///|
fn NativeClientRunJournal::submitted_run_reference(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
  require_observation : Bool,
) -> Result[NativeClientSubmissionReference?, NativeClientRunJournalIssue] {
  let reads = Some(reads)
  let key = @host.client_request_caller_id(run.request)
  let row = match
    client_journal_read(self.database, "client_submitted_intents", key, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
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
  guard (!require_observation || record.run_state_original is Some(_)) &&
    record.run_admission is Some((request, definition, _)) &&
    @host.client_request_identity_relation(request, run.request) is SameRequest &&
    definition == @publication.publication_contract_identity(run.definition) else {
    return Ok(None)
  }

  Ok(Some(native_submission_reference_record(record.reference)))
}

///|
// The returned Work or Source Write and the physical claim are ordered by
// the same Journal. A retained terminal is already fenced from dispatch.
fn NativeClientRunJournal::has_pre_dispatch_refusal_locked(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[Bool, NativeClientRunJournalIssue] {
  // A preparation refusal needs a bound Store; the older delegation proof
  // needs its retained receipt. Ordinary starts with neither have no
  // Submission observation to consult at this boundary.
  if run.publication_binding is None {
    match self.read_source_delegation_receipt(run, reads) {
      Ok(None) => return Ok(false)
      Ok(Some(_)) => ()
      Err(issue) => return Err(issue)
    }
  }
  self
  .submitted_run_reference(run, reads, true)
  .bind(reference => {
    guard reference is Some(reference) else { return Ok(false) }
    self
    .saved_run_state_locked(reference, run.request, reads=Some(reads))
    .bind(pair => {
      restore_native_saved_run_state(pair.0, pair.1, reads).map(result => {
        result.0 is Some(state) && state.is_unpublished_terminal()
      })
    })
  })
}

///|
// Only the original Store owner can defer this terminal Write. Cleanup of
// the Work and Request must acknowledge return before the callback runs.
fn NativeLocalStoreOperation::defer_unstarted_work_refusal(
  self : Self,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  store : @publication_store.Store,
  principal : String,
  connection : String,
  namespace_id : String,
  clock : () -> String,
  diagnostic : (String, String),
  https_write : NativeLocalConfiguredHttpsWrite?,
) -> Unit {
  let receiver = self.receiver
  let capture = receiver.capture
  guard receiver.run_stop_after_return is None &&
    self.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) &&
    run_observation_store_binding(store, namespace_id) is Ok(binding) else {
    return
  }
  let original_run = capture.with_local_effect_start_authority(
    request,
    principal,
    connection,
    () => true,
    None,
    (journal, queries, current) => {
      let reads = queries.access()
      journal
      .require_unstarted_model_work_run(
        request,
        definition,
        binding,
        compiled.compilation is @host.Effects(_),
        reads,
        current,
      )
      .bind(_ => {
        guard journal.retained(request, reads=Some(reads)) is Ok(Some(run)) &&
          !run.physical_start_claimed else {
          return Err(CustodyLost)
        }
        journal
        .submitted_run_reference(run, reads, false)
        .bind(reference => {
          guard reference is Some(reference) else { return Err(CustodyLost) }
          journal
          .saved_run_state_locked(reference, request, reads=Some(reads))
          .bind(pair => {
            guard pair.0.run_admission is Some(admission) &&
              pair.0.run_state_observation == Some((0L, None)) &&
              pair.0.run_state_original is None &&
              pair.1.revision == run.revision else {
              return Err(CustodyLost)
            }
            Ok((reference, admission, run.revision))
          })
        })
      })
      .map_err(issue => Journal(issue))
    },
    https_write~,
  )
  guard original_run is Ok((reference, admission, revision)) else { return }
  let mut unknown = None
  receiver.run_stop_after_return = Some(() => {
    if unknown is Some(issue) {
      return Err(issue)
    }
    let saved = capture
      .with_original_read(_ => {
        capture.with_local_effect_start_authority(
          request,
          principal,
          connection,
          () => true,
          None,
          (journal, queries, current) => {
            journal
            .transaction_with_commit_policy(
              () => {
                guard current() else { return Err(AuthorizationDenied) }
                journal
                .retain_unstarted_pre_dispatch_refusal_locked(
                  reference,
                  admission,
                  compiled.owner,
                  clock(),
                  queries,
                  ReturnedWorkPreparation(revision, binding),
                  Some(diagnostic),
                )
                .bind(_ => {
                  if current() {
                    Ok(())
                  } else {
                    Err(AuthorizationDenied)
                  }
                })
              },
              reads=Some(queries.access()),
              return_refused_write=true,
            )
            .map_err(issue => Journal(issue))
          },
          https_write~,
        )
      })
      .bind(result => result)
    if saved is Err(issue) && issue.requires_transaction_reconciliation() {
      unknown = Some(issue)
    }
    saved.map(_ => None)
  })
}
