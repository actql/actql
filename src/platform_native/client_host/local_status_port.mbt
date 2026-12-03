///|
pub(all) enum NativeClientStatusCause {
  StatusAdoption(NativeLocalAdoptionIssue)
  StatusSavedState(NativeClientSavedRunStateIssue)
}

///|
struct NativeClientStatusEvidence {
  prior : NativeClientSavedRunState
  binding : String?
}

///|
pub fn NativeClientStatusEvidence::prior(
  self : NativeClientStatusEvidence,
) -> NativeClientSavedRunState {
  self.prior
}

///|
/// Compare only physical Store custody. Journal authorization and exact row
/// currentness are checked independently by the associated status request.
pub fn NativeClientStatusEvidence::check_store(
  self : NativeClientStatusEvidence,
  store : @publication_store.Store,
  namespace_id : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match self.binding {
    None => Ok(())
    Some(expected) =>
      match run_observation_store_binding(store, namespace_id) {
        Ok(current) if current == expected => Ok(())
        Ok(_) => Err(CustodyLost)
        Err(issue) => Err(issue)
      }
  }
}

///|
/// The paired-reference profile and unpublished Model states return their
/// already restored Native original. No availability write is selected.
pub fn native_status_retained_observation(
  prior : NativeClientSavedRunState,
) -> Result[
  @host.ClientStatusObservation[NativeClientStatusEvidence],
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  Ok({
    value: prior.wire(),
    manifest: None,
    evidence: { prior, binding: None, },
  })
}

///|
fn native_status_journal_issue(
  issue : NativeClientRunJournalIssue,
) -> @host.ClientStatusIssue[NativeClientStatusCause] {
  match issue {
    AuthorizationDenied => @host.StatusAccessDenied
    ForeignRun | ChangedIntent => @host.StatusForeignOriginal
    _ => @host.StatusJournalFailure(StatusSavedState(Journal(issue)))
  }
}

///|
/// Derive this status operation's RunRead decision from the already entered
/// original Read. Later Reads revalidate the same capture and adopted inputs.
pub fn NativeLocalJournalCapture::admit_status_authority(
  self : Self,
  principal : String,
  connection : String,
) -> Result[
  NativeLocalPolicyAuthority,
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  guard self.read_operation.may_reuse() && self.opening is JournalAcquired(host) else {
    return Err(@host.StatusOriginalUnavailable)
  }
  let account = host.session.configuration
  native_timing_count(35)
  if !(@authorization.evaluate_account(account, {
      principal,
      connection,
      resource: "run",
      operation: "read",
    })
    is @authorization.Allow(_)) {
    return Err(@host.StatusAccessDenied)
  }
  @host.client_local_authority_scope_body(
    account,
    host.adoption_cid,
    principal,
    connection,
  )
  .map_err(issue => {
    @host.StatusJournalFailure(
      StatusAdoption(local_current_material_issue(@host.Scope(issue))),
    )
  })
  .map(body => {
    (
      {
        host,
        crypto: self.crypto,
        principal,
        connection,
        scope: "sha256:" + @sha.hex(body),
        purpose: ReadRunMaterials,
        capture: Some(self),
        material: None,
      } : NativeLocalPolicyAuthority)
  })
}

///|
pub fn NativeLocalPolicyAuthority::status_scope(self : Self) -> String {
  self.scope
}

///|
pub fn NativeLocalPolicyAuthority::belongs_to_status_capture(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  self.material is None &&
  self.capture is Some(original) &&
  physical_equal(original, capture) &&
  capture.opening is JournalAcquired(host) &&
  physical_equal(self.host, host)
}

///|
pub(all) enum NativeClientStatusSelector {
  StatusRunId(String)
  StatusSubmissionReference(NativeClientSubmissionReference)
}

///|
pub fn NativeLocalJournalCapture::select_status_original_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  selector : NativeClientStatusSelector,
) -> Result[
  Result[NativeClientOriginalRunSelection, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_status_capture(self) else {
    return Err(CustodyLost)
  }
  self.with_original_journal_queries((host, queries) => {
    let reads = Some(queries.access())
    let scope = authority.scope
    let selected = host.journal.transaction_with_reads(
      () => {
        match selector {
          StatusRunId(id) =>
            host.journal.select_saved_state_run_id_locked(
              host.epoch,
              scope,
              id,
              reads~,
            )
          StatusSubmissionReference(reference) =>
            host.journal.run_reference_original_locked(
              host.epoch,
              reference,
              scope,
              reads~,
            )
        }
      },
      reads~,
    )
    Ok(
      match selected {
        Ok(Some((reference, request, definition))) =>
          Ok({ reference, request, definition, scope, })
        Ok(None) => Err(Unavailable)
        Err(issue) => Err(Journal(issue))
      },
    )
  })
}

///|
pub fn NativeLocalJournalCapture::restore_status_original_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  now : Double,
  model_store~ : (@publication_store.Store, String, NativeLocalStoreOperation)? = None,
) -> Result[
  Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_status_capture(self) &&
    original.scope == authority.scope else {
    return Err(CustodyLost)
  }
  self.with_original_journal_queries((host, queries) => {
    Ok(
      host.lookup_submitted_run_state_with_authority(
        original.reference,
        original.request,
        now,
        authority,
        operations=Some(queries.operation_access()),
        model_store~,
      ),
    )
  })
}

///|
/// Read the admitted Submission and its exact Run through the current captured
/// Journal. Only the value returned after the physical scope can enter Common.
pub fn NativeLocalJournalCapture::read_status_original_in_original_read(
  self : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  now : Double,
) -> Result[
  @host.ClientStatusJournalRead[@host.ClientSavedSubmissionSnapshot],
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  guard authority.belongs_to_status_capture(self) &&
    original.scope == authority.scope else {
    return Err(@host.StatusForeignOriginal)
  }
  self
  .with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let selected = host.journal.with_submitted_intent_lookup(
      host.epoch,
      original.reference,
      authority.scope,
      true,
      now,
      (reads, in_transaction) => {
        let read = fn() -> Result[
          @host.ClientSavedSubmissionSnapshot?,
          NativeClientRunJournalIssue,
        ] {
          if !in_transaction {
            match
              client_journal_issuance_anchor(
                host.database,
                "client_submitted_intent_custody",
                host.journal.max_records,
                reads~,
              ) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          if host.journal.operation_active {
            native_timing_count(39)
          }
          let selected_run : Ref[NativeClientRunRecord?] = Ref(None)
          let snapshot = match
            host.journal.read_saved_submission_snapshot(
              original.reference,
              reads,
              selected_run,
            ) {
            Ok(Some(value)) => value
            Ok(None) => return Ok(None)
            Err(issue) => return Err(issue)
          }
          guard @host.client_saved_submission_record(snapshot).run_admission
            is Some(_) else {
            return Ok(None)
          }
          guard selected_run.val is Some(run) &&
            @host.client_request_identity_relation(
              run.request,
              original.request,
            )
            is @host.SameRequest &&
            @publication.publication_contract_identity(run.definition) ==
            @publication.publication_contract_identity(original.definition) else {
            return Err(ForeignRun)
          }
          Ok(Some(snapshot))
        }
        if in_transaction {
          read()
        } else {
          host.journal.transaction_with_reads(read, reads~)
        }
      },
      operations=Some(operations),
    )
    match selected {
      Err(issue) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      Err(issue) => Ok(Err(native_status_journal_issue(issue)))
      Ok(None) => Ok(Err(@host.StatusOriginalUnavailable))
      Ok(Some(snapshot)) =>
        Ok(
          Ok(
            (
              { original: snapshot, stamp: None, } :
              @host.ClientStatusJournalRead[@host.ClientSavedSubmissionSnapshot]),
          ),
        )
    }
  })
  .map_err(issue => @host.StatusJournalFailure(StatusAdoption(issue)))
  .bind(value => value)
}

///|
/// Observe the existing installed availability profile in a returned scope.
/// The observation opens no delivery and cannot write the saved state.
pub fn NativeLocalJournalCapture::observe_status_original_in_original_read(
  self : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  operation : NativeLocalStoreOperation,
  sample : Int64,
) -> Result[
  @host.ClientStatusObservation[NativeClientStatusEvidence],
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  guard @values.epoch_milliseconds_timestamp(sample) is Some(at) else {
    return Err(@host.StatusClockFailure(StatusSavedState(Unavailable)))
  }
  guard authority.belongs_to_status_capture(self) &&
    original.scope == authority.scope else {
    return Err(@host.StatusForeignOriginal)
  }
  let result = self.with_original_journal_queries((host, queries) => {
    match
      host.observe_original_run_availability(
        self,
        authority,
        original,
        store,
        namespace_id,
        operation,
        at,
        sample.to_double(),
        queries.operation_access(),
      ) {
      Err(Journal(issue)) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      other => Ok(other)
    }
  })
  let (prior, observed) = match result {
    Err(issue) =>
      return Err(@host.StatusObservationFailure(StatusAdoption(issue)))
    Ok(Err(Journal(issue))) => return Err(native_status_journal_issue(issue))
    Ok(Err(issue)) =>
      return Err(@host.StatusObservationFailure(StatusSavedState(issue)))
    Ok(Ok(value)) => value
  }
  let (wire, manifest, binding) = match observed {
    Some((manifest, wire, binding)) => (wire, Some(manifest), Some(binding))
    None => (prior.wire(), None, None)
  }
  Ok({ value: wire, manifest, evidence: { prior, binding, }, })
}

///|
/// Native keeps the original transaction fence on a lost COMMIT. This Write
/// owns only exact guards and the existing Submitted state CAS.
pub fn NativeLocalJournalCapture::write_status_original_in_original_read(
  self : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
  mutations : FixedArray[@host.ClientJournalPhysicalMutation],
  current_store : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  @host.ClientStatusCommitObservation[Unit, NativeClientStatusCause],
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  guard authority.belongs_to_status_capture(self) &&
    original.scope == authority.scope else {
    return Err(@host.StatusForeignOriginal)
  }
  let committed = Ref(false)
  let result : Result[
    Result[
      @host.ClientStatusCommitObservation[Unit, NativeClientStatusCause],
      @host.ClientStatusIssue[NativeClientStatusCause],
    ],
    NativeLocalAdoptionIssue,
  ] = self.with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let reads = Some(operations.reads)
    let updated = host.journal.transaction_with_reads(
      () => {
        if current_store() is Err(issue) {
          return Err(issue)
        }
        if mutations.length() != 1 {
          return Err(CustodyLost)
        }
        for guard_row in guards {
          match
            client_journal_read(
              host.database,
              guard_row.namespace_name,
              guard_row.row.key,
              reads~,
            ) {
            Err(issue) => return Err(issue)
            Ok(Some(row)) if row.key == guard_row.row.key &&
              row.revision == guard_row.row.revision &&
              row.body == guard_row.row.body => ()
            Ok(_) => return Err(CustodyLost)
          }
        }
        let mutation = mutations[0]
        guard mutation.target.namespace_name == "client_submitted_intents" &&
          mutation.target.key == original.reference.request_id &&
          mutation.expected_revision is Some(revision) else {
          return Err(CustodyLost)
        }
        host.journal.invalidate_operation_submission()
        match
          compare_exchange_client_journal_value(
            host.database,
            mutation.target.namespace_name,
            mutation.target.key,
            revision,
            mutation.body,
            Some(operations),
          ) {
          Ok(_) => current_store()
          Err(issue) => Err(Physical(issue))
        }
      },
      reads~,
    )
    match updated {
      Ok(_) => {
        committed.val = true
        Ok(
          Ok({
            reply: @host.ReturnedSuccess,
            state: Some(@host.NoActiveTransaction),
            stamp: None,
            attempt: None,
            cause: None,
          }),
        )
      }
      Err(
        JournalStepFailed(
          SqlStep(@sqlite.Commit, _)
          | ScopeStep(@sqlite.Commit, _, _),
          _,
        ) as issue,
      ) => {
        // Keep the old physical fence and cause; Native has no same-attempt witness.
        committed.val = true
        Ok(
          Ok({
            reply: @host.ScopeUnavailable,
            state: None,
            stamp: None,
            attempt: None,
            cause: Some(StatusSavedState(Journal(issue))),
          }),
        )
      }
      Err(issue) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      Err(issue) => Ok(Err(native_status_journal_issue(issue)))
    }
  })
  match result {
    Ok(value) => value
    Err(issue) if committed.val =>
      Ok({
        reply: @host.ScopeUnavailable,
        state: None,
        stamp: None,
        attempt: None,
        cause: Some(StatusAdoption(issue)),
      })
    Err(issue) => Err(@host.StatusJournalFailure(StatusAdoption(issue)))
  }
}
