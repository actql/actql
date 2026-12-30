///|
/// Observe only original Submission custody under the same captured Read.
/// Missing history grants neither nonacceptance proof nor another submission.
pub fn NativeLocalJournalCapture::lookup_submitted_intent_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  reference : NativeClientSubmissionReference,
  now : Double,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
  namespace_id~ : String? = None,
  run_read_policy~ : NativeLocalRunPolicyBinding? = None,
) -> Result[NativeClientSubmittedIntentLookup, NativeLocalAdoptionIssue] {
  if self.read_transfer is Some(read) &&
    !read.matches(reference.request_id, None) {
    return Err(Journal(AuthorizationDenied))
  }
  let before_run = run_read_policy.map(policy => {
    () => {
      self
      .require_submitted_run_read_in_original_read(policy, expected_scope)
      .map_err(issue => {
        match issue {
          Journal(AuthorizationDenied) =>
            NativeClientRunJournalIssue::AuthorizationDenied
          _ => CustodyLost
        }
      })
    }
  })
  let observed = self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    match
      self.original_submit_allowed(
        host,
        material,
        principal,
        connection,
        expected_scope,
        https_write~,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
    let observed = match
      host.journal.lookup_submitted_intent_with_operations(
        host.epoch,
        reference,
        expected_scope,
        true,
        now,
        operations~,
        before_run~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    // The durable clock and Journal transaction may change current originals.
    match
      self.original_submit_allowed(
        host,
        material,
        principal,
        connection,
        expected_scope,
        https_write~,
      ) {
      Ok(true) => Ok(observed)
      Ok(false) => Err(Journal(AuthorizationDenied))
      Err(issue) => Err(issue)
    }
  })
  observed.bind(value => {
    guard value is Submitted(record) else { return Ok(value) }
    self
    .confirm_initial_submission_attempt(record, namespace_id)
    .map(_ => value)
  })
}

///|
/// Initial refusal custody joins the selected row to its original attempt.
/// Keep the selected row from either lookup, without replaying its query.
fn NativeLocalJournalCapture::confirm_initial_submission_attempt(
  self : Self,
  record : NativeClientSubmittedIntentRecord,
  namespace_id : String?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard record.revision == 0L && record.preparation_problem is Some(_) else {
    return Ok(())
  }
  let selected_namespace = match namespace_id {
    Some(name) => Ok(name)
    None =>
      self
      .bind_adopted_sdk_run_policy_in_original_read()
      .bind(policy => {
        guard policy.sdk_publication_store() is Some(store) else {
          return Err(CustodyLost)
        }
        Ok(store.namespace_id)
      })
  }
  selected_namespace.bind(name => {
    self.with_original_journal_queries((host, queries) => {
      @host.read_client_submission_preparing_attempt(
        name,
        record.reference.original,
        record.intent,
        (namespace_name, key, max_body_bytes) => {
          host.journal.read_bounded_journal_point(
            { key: { namespace_name, key, }, max_body_bytes, },
            Some(queries.operation_access().reads),
          )
        },
        CustodyLost,
      )
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .bind(attempt => {
        guard attempt is Some(_) else { return Err(CustodyLost) }
        Ok(())
      })
    })
  })
}

///|
/// The request-ID selector has already checked the current RunRead and Submit.
pub struct NativeLocalRequestLookupRead {
  record : NativeClientSubmittedIntentRecord
  refusal : NativeLocalSavedPreparationRefusal?
}

///|
/// Preserve the exact already-checked row selected by original request ID.
/// The selector independently checks RunRead; the reply still requires Submit.
/// Do not discard the row and repeat its clock, selection or full admission.
pub fn NativeLocalJournalCapture::lookup_submitted_intent_by_request_id_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  request_id : String,
  now : Double,
  namespace_id~ : String? = None,
) -> Result[NativeLocalRequestLookupRead?, NativeLocalAdoptionIssue] {
  let selected = self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    match
      self.original_submit_allowed(
        host, material, principal, connection, expected_scope,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
    let selected = match
      host.lookup_submitted_record_by_request_id_with_operations(
        self.crypto,
        principal,
        connection,
        request_id,
        now,
        operations~,
        capture=Some(self),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    match
      self.original_submit_allowed(
        host, material, principal, connection, expected_scope,
      ) {
      Ok(true) => Ok(selected)
      Ok(false) => Err(Journal(AuthorizationDenied))
      Err(issue) => Err(issue)
    }
  })
  selected.bind(value => {
    guard value is Some(record) else { return Ok(None) }
    self
    .confirm_initial_submission_attempt(record, namespace_id)
    .bind(_ => {
      if native_local_submission_record_phase(record)
        is PreparationRefused(_, _) {
        // The attempt custody check followed the request-ID selection fence.
        // Disclose through current RunRead, using the already selected row.
        self
        .read_saved_preparation_refusal_in_original_read(
          record,
          expected_scope,
          principal,
          connection,
          None,
        )
        .map(refusal => Some({ record, refusal: Some(refusal), }))
      } else {
        Ok(Some({ record, refusal: None, }))
      }
    })
  })
}

///|
/// Resolve the same retained Run after its original Submission was admitted.
/// The existing Journal reuses only its unchanged selected row; no current
/// Program, compilation, new Run or caller Boolean supplies that binding.
pub fn NativeLocalJournalCapture::lookup_submitted_run_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  admission : NativeClientSubmittedRunAdmission,
) -> Result[NativeClientRunRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    match
      self.original_submit_allowed(
        host, material, principal, connection, expected_scope,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
    let run = match
      host.journal.lookup_submitted_admission_with_reads(
        admission,
        expected_scope,
        reads=Some(operations.reads),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    match
      self.original_submit_allowed(
        host, material, principal, connection, expected_scope,
      ) {
      Ok(true) => Ok(run)
      Ok(false) => Err(Journal(AuthorizationDenied))
      Err(issue) => Err(issue)
    }
  })
}

///|
// One original Submission-to-Run join, shared by current Submit and Cancel
// callers. Permission is checked independently by each captured operation.
fn NativeClientRunJournal::lookup_submitted_admission_with_reads(
  self : NativeClientRunJournal,
  admission : NativeClientSubmittedRunAdmission,
  expected_scope : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if @host.client_request_authority_scope_cid(admission.request) !=
    expected_scope {
    return Err(ChangedIntent)
  }
  let run = match self.lookup_with_reads(admission.request, true, reads~) {
    Ok(Retained(value)) => value
    Ok(UnresolvedHistory) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  if @publication.publication_contract_identity(run.definition) !=
    admission.run_definition_cid {
    return Err(CustodyLost)
  }
  Ok(run)
}
