///|
/// Read the admitted Submission and its exact Run through the current captured
/// Journal. Only the value returned after the physical scope can enter Common.
pub fn NativeLocalJournalCapture::read_saved_submission_original_in_original_read(
  self : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  now : Double,
) -> Result[
  Result[@host.ClientSavedSubmissionSnapshot?, NativeClientRunJournalIssue],
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_original_run_read(self) &&
    original.scope == authority.scope else {
    return Ok(Err(ForeignRun))
  }
  if !valid_epoch_clock(now) {
    return Ok(Err(Epoch(InvalidInput)))
  }
  self.with_original_journal_queries((host, queries) => {
    let access = queries.access()
    let reads = Some(access)
    queries.with_original_journal_snapshot(access, () => {
      let selected = host.journal
        .verify_submission_locked(
          host.epoch,
          original.reference,
          authority.scope,
          true,
          reads~,
        )
        .bind(_ => {
          client_journal_issuance_anchor(
            host.database,
            "client_submitted_intent_custody",
            host.journal.max_records,
            reads~,
          )
        })
        .bind(_ => {
          if host.journal.operation_active {
            native_timing_count(39)
          }
          let selected_run : Ref[NativeClientRunRecord?] = Ref(None)
          match
            host.journal.read_saved_submission_snapshot(
              original.reference,
              reads,
              selected_run,
            ) {
            Ok(Some(snapshot)) => {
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
            other => other
          }
        })
      if selected is Err(issue) && issue.requires_transaction_reconciliation() {
        return Err(Journal(issue))
      }
      Ok(selected)
    })
  })
}

///|
/// Select only a retained original through this capture's current Read and
/// actual Database operations. The inner Result preserves the saved-state
/// Owner's refusal; the outer Result preserves original scope/return failure.
/// Neither result issues a Run, permission or a replacement observation.
pub fn NativeLocalJournalCapture::lookup_submitted_run_original_by_id_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  run_id : String,
) -> Result[
  Result[NativeClientOriginalRunSelection, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    Ok(
      host.lookup_submitted_run_original_by_id_with_operations(
        self.crypto,
        principal,
        connection,
        run_id,
        operations~,
        capture=Some(self),
      ),
    )
  })
}

///|
/// Authenticate the supplied Submission in the same bounded RunRead route as
/// selection by ID. The resulting identity does not supply a saved state or
/// authorize disclosure of that state before the caller checks its RunRef.
pub fn NativeLocalJournalCapture::lookup_submitted_run_original_by_reference_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  scope : String,
  reference : NativeClientSubmissionReference,
) -> Result[
  Result[NativeClientOriginalRunSelection, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let allowed = () => {
      self.original_run_operation_allowed(
        host, material, principal, connection, scope, "read",
      )
      is Ok(true)
    }
    let reads = Some(operations.reads)
    let selected = host.journal.transaction_with_reads(
      () => {
        if !allowed() {
          return Err(AuthorizationDenied)
        }
        let selected = host.journal.run_reference_original_locked(
          host.epoch,
          reference,
          scope,
          reads~,
        )
        if !allowed() {
          return Err(AuthorizationDenied)
        }
        selected
      },
      reads~,
    )
    Ok(
      match selected {
        Ok(Some((reference, request, definition))) =>
          Ok({ reference, request, definition, scope, selected_rows: None, })
        Ok(None) => Err(Unavailable)
        Err(issue) => Err(Journal(issue))
      },
    )
  })
}

///|
/// Select the SDK's exact Run reference through the existing definition
/// locator and original Run validator. The snapshot authenticates the
/// retained Submission and exposes neither execution nor Result permission.
pub fn NativeLocalJournalCapture::lookup_retained_sdk_run_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[(NativeClientOriginalRunSelection, Int64), NativeLocalAdoptionIssue] {
  self.lookup_retained_sdk_run_for_operation(
    policy, namespace_id, scope, definition_cid, "read",
  )
}

///|
fn NativeLocalJournalCapture::lookup_retained_sdk_run_for_operation(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  operation : String,
) -> Result[(NativeClientOriginalRunSelection, Int64), NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard physical_equal(host, policy.host) &&
      policy.sdk_publication_store() is Some(installation) else {
      return Err(CustodyLost)
    }
    guard installation.namespace_id == namespace_id else {
      return Err(Journal(ForeignRun))
    }
    let (principal, connection) = policy.subjects()
    let authorize = () => {
      self
      .original_run_operation_allowed(
        host,
        material,
        principal,
        connection,
        scope,
        operation,
        observed_run=Some(definition_cid),
      )
      .bind(allowed => {
        if allowed {
          Ok(())
        } else {
          Err(Journal(AuthorizationDenied))
        }
      })
    }
    let access = queries.access()
    let reads = Some(access)
    let journal = host.journal
    match journal.check_transaction_context(reads~) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    let selected = queries.with_original_journal_snapshot(access, () => {
      authorize().bind(_ => {
        host
        .read_retained_run_reference_locked(
          namespace_id, scope, definition_cid, reads,
        )
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        .bind(value => authorize().map(_ => value))
      })
    })
    match selected {
      Err(Journal(AuthorizationDenied)) =>
        // A confirmed refusal ends this observation, not the suspended Work.
        journal.invalidate_operation_observations()
      Err(_) => journal.invalidate_operation_record()
      Ok(_) => ()
    }
    selected
  })
}

///|
/// Resolve configured HTTPS references through the original Journal Read.
pub fn NativeLocalJournalCapture::lookup_configured_https_run_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[(NativeClientOriginalRunSelection, Int64), NativeLocalAdoptionIssue] {
  guard authority.purpose is ReadRunMaterials else {
    return Err(Journal(AuthorizationDenied))
  }
  self.lookup_configured_https_reference_in_original_read(
    authority, namespace_id, scope, definition_cid,
  )
}

///|
/// Select the exact retained Run using its admitted RunRead authority and the
/// same journal locator as the SDK.
pub fn NativeLocalJournalCapture::lookup_retained_local_run_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[(NativeClientOriginalRunSelection, Int64), NativeLocalAdoptionIssue] {
  guard authority.belongs_to_original_run_read(self) else {
    return Err(Journal(AuthorizationDenied))
  }
  self.lookup_authorized_local_reference_in_original_read(
    authority, namespace_id, scope, definition_cid,
  )
}

///|
pub fn NativeLocalJournalCapture::lookup_configured_https_result_run_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[NativeClientOriginalRunSelection, NativeLocalAdoptionIssue] {
  guard authority.purpose is ReadResultPolicy(_) else {
    return Err(Journal(AuthorizationDenied))
  }
  self
  .lookup_configured_https_reference_in_original_read(
    authority, namespace_id, scope, definition_cid,
  )
  .map(selected => selected.0)
}

///|
fn NativeLocalJournalCapture::lookup_configured_https_reference_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[(NativeClientOriginalRunSelection, Int64), NativeLocalAdoptionIssue] {
  guard authority.configured_read_account is Some(_) &&
    authority.belongs_to_original_read(self) else {
    return Err(Journal(AuthorizationDenied))
  }
  self.lookup_authorized_local_reference_in_original_read(
    authority, namespace_id, scope, definition_cid,
  )
}

///|
fn NativeLocalJournalCapture::lookup_authorized_local_reference_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[(NativeClientOriginalRunSelection, Int64), NativeLocalAdoptionIssue] {
  match self.check_current_in_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard scope == authority.scope else { return Err(Journal(ForeignRun)) }
  if authority.transfer is Some(read) && read.subject != definition_cid {
    return Err(Journal(AuthorizationDenied))
  }
  self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    match host.journal.check_transaction_context(reads=Some(reads)) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    queries.with_original_journal_snapshot(reads, () => {
      host
      .read_retained_run_reference_locked(
        namespace_id,
        scope,
        definition_cid,
        Some(reads),
      )
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .bind(selected => {
        self
        .check_current_in_original_read()
        .bind(_ => {
          if authority.belongs_to_original_read(self) {
            Ok(selected)
          } else {
            Err(Journal(AuthorizationDenied))
          }
        })
      })
    })
  })
}

///|
fn NativeLocalHostConnection::read_retained_run_reference_locked(
  self : Self,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[
  (NativeClientOriginalRunSelection, Int64),
  NativeClientRunJournalIssue,
] {
  let journal = self.journal
  match
    client_journal_issuance_anchor(
      self.database,
      "client_submitted_intent_custody",
      journal.max_records,
      reads~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let selected_revision : Ref[Int64?] = Ref(None)
  let selected_rows = Ref(0)
  let started = Ref(false)
  let snapshot = match
    @host.read_client_saved_run_reference(
      namespace_id,
      scope,
      definition_cid,
      (table_name, key) => {
        client_journal_read(self.database, table_name, key, reads~)
      },
      row => {
        journal
        .admit_retained_record(
          row.key,
          { body: row.body, revision: row.revision, },
          reads~,
        )
        .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
        .bind(record => {
          confirm_effect_ledger_custody(self.database, record, reads~).map(_ => {
            selected_revision.val = Some(row.revision)
            selected_rows.val += 1
            started.val = record.initial_compute_claimed() &&
              record.task_materials_cid is Some(_)
            {
              request: record.request,
              definition: record.definition,
              checkpoint: record.checkpoint.map(value => value.effect_ledger),
              cancellation_head: record.cancellation_head,
              task_materials_cid: record.task_materials_cid,
            }
          })
        })
      },
      CustodyLost,
      before_construction=submitted_decode_construction(self.database, reads),
      missing_locator=Some(ForeignRun),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let saved = @host.client_saved_submission_record(snapshot)
  let reference = native_submission_reference_record(saved.reference)
  match
    journal.verify_submission_locked(self.epoch, reference, scope, true, reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard saved.run_admission is Some(_) &&
    selected_revision.val is Some(control_revision) &&
    control_revision <= 9007199254740991L &&
    @host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) else {
    return Err(CustodyLost)
  }
  Ok(
    (
      {
        reference,
        request,
        definition,
        scope,
        selected_rows: Some({
          count: selected_rows.val,
          unpublished_start: started.val && saved.run_state_original is None,
        }),
      },
      control_revision,
    ),
  )
}

///|
/// Restore the exact saved observation under independently current RunRead.
/// Full retained-row and effect-ledger custody, ambiguity refusal and the
/// original transaction fence remain mandatory. Missing state stays missing.
pub fn NativeLocalJournalCapture::lookup_submitted_run_state_by_id_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  run_id : String,
) -> Result[
  Result[NativeClientSavedRunStateSelection, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  if self.check_current_in_original_read() is Err(issue) {
    return Err(issue)
  }
  let authority = match
    self.admit_run_read_in_original_read(principal, connection) {
    Ok(value) => value
    Err(RunReadDenied) => return Ok(Err(Journal(AuthorizationDenied)))
    Err(issue) => return Err(installed_run_read_admission_issue(issue))
  }
  let original = match
    self.select_saved_run_original_in_original_read(
      authority,
      ReadRunId(run_id),
    ) {
    Ok(Ok(value)) => value
    Ok(Err(issue)) => return Ok(Err(issue))
    Err(issue) => return Err(issue)
  }
  let result = self.with_original_journal_queries((host, queries) => {
    // A retained reply does not take the status recovery writer.
    host
    .read_saved_run_observation_snapshot(
      queries,
      authority,
      original,
      reconcile_start=false,
      explicitly_reconciled=false,
    )
    .map(pair => pair.0)
  })
  match result {
    Ok(Ok(state)) => {
      if !authority.current_in_original_run_read(self) {
        return Ok(Err(Journal(AuthorizationDenied)))
      }
      Ok(Ok({ original, state, }))
    }
    Ok(Err(issue)) => Ok(Err(issue))
    Err(issue) => Err(issue)
  }
}

///|
/// Read saved state for this already authenticated original without resolving
/// its Run ID again. State is read afresh under current RunRead and the same
/// original Database operations; the selection is neither permission nor a
/// substitute for the saved-state custody, epoch, revision and return checks.
/// ModelProofRequired carries no state. The caller may activate the selected
/// original observation Store after this Journal transaction has returned.
pub fn NativeLocalJournalCapture::lookup_submitted_run_state_for_original_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  original : NativeClientOriginalRunSelection,
  now : Double,
  model_store~ : (@publication_store.Store, String, NativeLocalStoreOperation)? = None,
) -> Result[
  Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    Ok(
      host.lookup_submitted_run_state_with_operations(
        self.crypto,
        principal,
        connection,
        original.reference,
        original.request,
        now,
        operations~,
        capture=Some(self),
        model_store~,
      ),
    )
  })
}

///|
/// Observe committed names from the same original Store. Store custody and
/// Run binding are compared by their original Owners; SQL metadata, a scope
/// CID and these names grant no payload read or delivery permission.
pub fn NativeLocalJournalCapture::lookup_original_result_names_json_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
) -> Result[
  Result[String?, NativeClientRunJournalIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_borrowed_journal_in_original_read(
    () => Ok(Err(PublicationObservation(InvalidConfiguration))),
    (host, _, operations, write) => {
      Ok(
        host.lookup_original_result_names_json_with_operations(
          self.crypto,
          principal,
          connection,
          original,
          store,
          namespace_id,
          write.manifest_read(store),
          operations~,
          capture=Some(self),
        ),
      )
    },
  )
}

///|
/// Exact checkpoint selection through the same adopted Host's current Read and
/// original SQL route. The ID selects retained metadata, never a signing use,
/// approval, Run creation, scan fallback or continuation.
pub fn NativeLocalJournalCapture::lookup_original_checkpoint_by_id_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  id : String,
  now : Double,
) -> Result[
  Result[NativeLocalCheckpointSelection?, NativeClientRunJournalIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    let result = host.lookup_original_checkpoint_by_id_with_operations(
      self.crypto,
      principal,
      connection,
      id,
      now,
      operations~,
      capture=Some(self),
    )
    match result {
      Err(issue) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      _ => Ok(result)
    }
  })
}

///|
pub fn NativeLocalJournalCapture::select_configured_https_saved_run_in_original_read(
  self : Self,
  principal : String,
  account : Bytes,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Result[
  (NativeLocalPolicyAuthority, NativeClientOriginalRunSelection, Int64),
  NativeLocalAdoptionIssue,
] {
  let authority = match
    self.admit_configured_https_run_read_in_original_read(principal, account) {
    Ok(value) => value
    Err(issue) => return Err(https_run_read_issue(issue))
  }
  self
  .lookup_configured_https_run_in_original_read(
    authority, namespace_id, scope, definition_cid,
  )
  .map(value => (authority, value.0, value.1))
}

///|
pub fn NativeLocalJournalCapture::select_configured_https_result_run_in_original_read(
  self : Self,
  principal : String,
  account : Bytes,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  name : String,
) -> Result[
  (
    NativeLocalRunPolicyBinding,
    @local.ClientLocalRunInstallationData,
    NativeClientOriginalRunSelection,
    NativeLocalPolicyAuthority?,
  ),
  NativeLocalAdoptionIssue,
] {
  let authority = match
    self.admit_configured_https_result_read_in_original_read(
      principal, account, name,
    ) {
    Ok(value) => value
    Err(issue) => return Err(https_run_read_issue(issue))
  }
  self
  .lookup_configured_https_result_run_in_original_read(
    authority, namespace_id, scope, definition_cid,
  )
  .bind(original => {
    self
    .bind_configured_https_read_policy_in_original_read(authority)
    .bind(policy => {
      guard policy.sdk_publication_store() is Some(installation) else {
        return Err(CustodyLost)
      }
      Ok((policy, installation, original, Some(authority)))
    })
  })
}
