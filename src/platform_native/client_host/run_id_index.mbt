///|
// Physical adaptation only. Common supplies the typed namespace, key and
// bounded extent; the active original SQLite reader owns the actual loan.
fn NativeClientRunJournal::read_saved_run_id_point(
  self : NativeClientRunJournal,
  target : @host.ClientJournalPhysicalBodyTarget,
  reads : NativeClientJournalReadAccess?,
) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
  let namespace_name = target.key.namespace_name
  let key = target.key.key
  let value = match reads {
    None =>
      self.database.read_with_body_limit(
        namespace_name,
        key,
        target.max_body_bytes,
      )
    Some(original) if physical_equal(self.database, original.database) =>
      (original.read_bounded)(namespace_name, key, target.max_body_bytes)
    Some(_) => Err(@sqlite.Collision)
  }
  match value {
    Ok(row) => Ok(Some({ key, revision: row.revision, body: row.body, }))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn NativeClientRunJournal::inspect_saved_run_id_reference(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : @host.ClientSubmissionReferenceRecord,
  scope : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[
  (@host.ClientRequestIdentity, @publication.PublicationContract),
  NativeClientRunJournalIssue,
] {
  match
    self.run_reference_original_locked(
      authority,
      native_submission_reference_record(reference),
      scope,
      reads~,
    ) {
    Ok(Some((_, request, definition))) => Ok((request, definition))
    Ok(None) => Err(CustodyLost)
    Err(issue) => Err(issue)
  }
}

///|
fn NativeClientRunJournal::index_run_id_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  run : NativeClientRunRecord,
  operations? : NativeClientJournalOperationAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.transaction_active ||
    !physical_equal(self.database, authority.database) {
    return Err(CustodyLost)
  }
  let reads = operations.map(value => value.reads)
  let scope = @host.client_request_authority_scope_cid(run.request)
  let plan = match
    @host.prepare_client_saved_run_id_locator(
      reference.original,
      run.request,
      run.definition,
      point => self.read_saved_run_id_point(point, reads),
      original => {
        self.inspect_saved_run_id_reference(authority, original, scope, reads)
      },
    ) {
    Ok(value) => value
    Err(@host.Observation(issue)) => return Err(issue)
    Err(_) => return Err(CustodyLost)
  }
  match @host.client_saved_run_id_locator_mutation(plan) {
    None => Ok(())
    Some(mutation) => {
      let target = mutation.target
      let applied = match mutation.expected_revision {
        None =>
          insert_client_journal_value(
            self.database,
            target.namespace_name,
            target.key,
            mutation.body,
            operations,
          )
        Some(revision) =>
          compare_exchange_client_journal_value(
            self.database,
            target.namespace_name,
            target.key,
            revision,
            mutation.body,
            operations,
          )
      }
      applied.map(_ => ()).map_err(issue => Physical(issue))
    }
  }
}

///|
fn read_run_reference_index_reference(
  body : Bytes,
) -> Result[NativeClientSubmissionReference, NativeClientRunJournalIssue] {
  let wire = @utf8.decode(body) catch { _ => return Err(CustodyLost) }
  @host.admit_client_submission_reference_record(wire)
  .map(native_submission_reference_record)
  .map_err(_ => CustodyLost)
}

///|
fn NativeClientRunJournal::run_id_original_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  scope : String,
  id : String,
  reads? : NativeClientJournalReadAccess? = None,
) -> Result[
  (
    NativeClientSubmissionReference,
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  )?,
  NativeClientRunJournalIssue,
] {
  self
  .run_reference_original_locked(authority, reference, scope, reads~)
  .map(selected => {
    match selected {
      Some((_, _, definition)) if @publication.run_definition_run_id(definition)
        is Ok(original_id) &&
        original_id == id => selected
      _ => None
    }
  })
}

///|
fn NativeClientRunJournal::run_reference_original_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  scope : String,
  reads? : NativeClientJournalReadAccess? = None,
) -> Result[
  (
    NativeClientSubmissionReference,
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  )?,
  NativeClientRunJournalIssue,
] {
  match
    self.verify_submission_locked(authority, reference, scope, true, reads~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (submission, selected) = match
    self.retained_submission_with_run(reference, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard submission.run_admission is Some(admission) && selected is Some(run) else {
    return Ok(None)
  }
  if @host.client_request_authority_scope_cid(admission.request) != scope {
    return Ok(None)
  }
  Ok(Some((reference, run.request, run.definition)))
}

///|
// The explicit migration supplies only originals admitted in its one bounded
// inventory. The caller owns current RunRead and the same transaction.
fn NativeClientRunJournal::index_admitted_run_ids_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  scope : String,
  issuance : (Int, Int64),
  originals : Array[(NativeClientSubmissionReference, NativeClientRunRecord)],
  operations? : NativeClientJournalOperationAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.transaction_active ||
    !physical_equal(self.database, authority.database) {
    return Err(CustodyLost)
  }
  let reads = operations.map(value => value.reads)
  for (reference, run) in originals {
    if @host.client_request_authority_scope_cid(run.request) != scope {
      continue
    }
    match
      self.verify_submission_locked(authority, reference, scope, true, reads~) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    match self.index_run_id_locked(authority, reference, run, operations~) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    match
      self.index_saved_run_reference_locked(
        authority,
        reference,
        run,
        operations~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let body = @utf8.encode(issuance.0.to_string() + ":" + issuance.1.to_string())
  match
    read_client_journal_value(
      self.database,
      "client_run_id_index_coverage",
      scope,
      reads,
    ) {
    Err(@sqlite.NotFound) =>
      insert_client_journal_value(
        self.database,
        "client_run_id_index_coverage",
        scope,
        body,
        operations,
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    Err(issue) => Err(Physical(issue))
    Ok(original) if original.body == body => Ok(())
    Ok(original) =>
      compare_exchange_client_journal_value(
        self.database,
        "client_run_id_index_coverage",
        scope,
        original.revision,
        body,
        operations,
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
  }
}

///|
// Missing coverage is not evidence that an arbitrary historical Run is absent.
fn NativeClientRunJournal::run_id_absence_locked(
  self : NativeClientRunJournal,
  scope : String,
  issuance : (Int, Int64),
  reads? : NativeClientJournalReadAccess? = None,
) -> Result[
  (
    NativeClientSubmissionReference,
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  )?,
  NativeClientRunJournalIssue,
] {
  if issuance.0 == 0 {
    return Ok(None)
  }
  let expected = @utf8.encode(
    issuance.0.to_string() + ":" + issuance.1.to_string(),
  )
  match
    read_client_journal_value(
      self.database,
      "client_run_id_index_coverage",
      scope,
      reads,
    ) {
    Ok(original) if original.body == expected => Ok(None)
    Ok(_) | Err(@sqlite.NotFound) => Err(RunIdIndexIncomplete)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn NativeClientRunJournal::index_saved_run_reference_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  run : NativeClientRunRecord,
  operations? : NativeClientJournalOperationAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.transaction_active ||
    !physical_equal(self.database, authority.database) {
    return Err(CustodyLost)
  }
  let original = reference.original
  let (key, body) = match
    @host.client_saved_run_reference_locator(
      original,
      run.request,
      run.definition,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let reads = operations.map(value => value.reads)
  match
    read_client_journal_value(
      self.database,
      "client_run_reference_index",
      key,
      reads,
    ) {
    Err(@sqlite.NotFound) =>
      insert_client_journal_value(
        self.database,
        "client_run_reference_index",
        key,
        body,
        operations,
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    Err(issue) => Err(Physical(issue))
    Ok(existing) => {
      if existing.body == body || existing.body == b"ambiguous" {
        return Ok(())
      }
      let earlier = match read_run_reference_index_reference(existing.body) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let id = match @publication.run_definition_run_id(run.definition) {
        Ok(value) => value
        Err(_) => return Err(CustodyLost)
      }
      let (old_reference, old_request, old_definition) = match
        self.run_id_original_locked(
          authority,
          earlier,
          @host.client_request_authority_scope_cid(run.request),
          id,
          reads~,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let old_original = old_reference.original
      match
        @host.client_saved_run_reference_locator(
          old_original, old_request, old_definition,
        ) {
        Ok((old_key, old_body)) if old_key == key && old_body == existing.body =>
          ()
        _ => return Err(CustodyLost)
      }
      compare_exchange_client_journal_value(
        self.database,
        "client_run_reference_index",
        key,
        existing.revision,
        b"ambiguous",
        operations,
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    }
  }
}
