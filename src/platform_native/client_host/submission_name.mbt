///|
/// A committed name is occupied even when its original intent was retired.
/// These observations do not authorize preparation, execution or a retry.
pub enum NativeClientNamedSubmissionLookup {
  UnresolvedName
  UnresolvedNamedSubmissionHistory
  NamedSubmission(Bool, NativeClientSubmittedIntentRecord)
}

///|
fn named_submission_index(
  key : @host.ClientSubmittedNameKey,
) -> Result[String, NativeClientRunJournalIssue] {
  // Generic SQLite journal keys are at most 512 bytes. Hash only the three
  // original index coordinates, then compare all retained coordinates too.
  // This is a private physical locator, not a new CID or release authority.
  @host.client_submitted_name_index_input(key)
  .map(input => @sha.hex(@utf8.encode(input)))
  .map_err(issue => NamedSubmission(issue))
}

///|
fn NativeClientRunJournal::authenticated_name_row(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  index : String,
  body : Bytes,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@host.ClientSubmittedNameRow, NativeClientRunJournalIssue] {
  let row = match @host.decode_client_submitted_name_row(body) {
    Ok(value) => value
    Err(issue) => return Err(NamedSubmission(issue))
  }
  let (key, _, _, _) = @host.client_submitted_name_binding_fields(row.binding)
  let expected_index = match named_submission_index(key) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if expected_index != index {
    return Err(CustodyLost)
  }
  let (secret, _, _) = match read_epoch_custody(self.database, reads~) {
    Ok(value) => value
    Err(issue) => return Err(Epoch(issue))
  }
  let original = match
    @host.client_submitted_name_authentication_input(row.binding, 8192) {
    Ok(value) => value
    Err(issue) => return Err(NamedSubmission(issue))
  }
  match
    authority.crypto.verify_hmac_sha256(
      secret,
      @utf8.encode(original),
      row.authenticator,
    ) {
    Ok(true) => Ok(row)
    Ok(false) => Err(CustodyLost)
    Err(issue) => Err(Epoch(Crypto(issue)))
  }
}

///|
fn NativeClientRunJournal::submitted_name_custody(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[(Int32, Int64), NativeClientRunJournalIssue] {
  if !physical_equal(self.database, authority.database) {
    return Err(InvalidSubmission)
  }
  self.submitted_name_control(reads~)
}

///|
fn native_client_submitted_name_index(
  namespace_id : String,
  actor : String,
  name : String,
  authority_scope_cid : String,
) -> Result[(@host.ClientSubmittedNameKey, String), NativeClientRunJournalIssue] {
  let key = match
    @host.prepare_client_submitted_name_key(
      namespace_id, actor, name, authority_scope_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(NamedSubmission(issue))
  }
  let index = match named_submission_index(key) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok((key, index))
}

///|
/// Resolve before considering a candidate reference. A retained name always
/// authenticates its original epoch without renewing it. None is lookup-only
/// and does not issue a new nonce or start a Run.
/// The trusted Host caller retains current callbacks and terminal fences.
pub fn NativeClientRunJournal::resolve_or_bind_submitted_name(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  namespace_id : String,
  actor : String,
  name : String,
  intent : @host.ClientSubmittedIntent,
  candidate : NativeClientSubmissionReference?,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
) -> Result[NativeClientNamedSubmissionLookup, NativeClientRunJournalIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, authority.database) {
    return Err(InvalidSubmission)
  }
  let (key, index) = match
    native_client_submitted_name_index(
      namespace_id, actor, name, authority_scope_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let operations = standalone_journal_access(self.database)
  self.resolve_submitted_name(
    authority,
    key,
    index,
    intent,
    candidate,
    authority_scope_cid,
    now,
    () => current_authorization,
    operations,
  )
}

///|
fn NativeClientRunJournal::resolve_submitted_name(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  key : @host.ClientSubmittedNameKey,
  index : String,
  intent : @host.ClientSubmittedIntent,
  candidate : NativeClientSubmissionReference?,
  scope : String,
  now : Double,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  preparing_attempt~ : (String, String)? = None,
) -> Result[NativeClientNamedSubmissionLookup, NativeClientRunJournalIssue] {
  // The independent epoch watermark and subsequent name Write are fenced
  // separately. Neither an uncertain COMMIT nor a denied Read is absence.
  match authority.clock(now, operations~) {
    Ok(_) => ()
    Err(issue) => return Err(Epoch(issue))
  }
  self.transaction_with_reads(
    () => {
      if !current() {
        return Err(AuthorizationDenied)
      }
      let selected = self.resolve_submitted_name_locked(
        authority,
        key,
        index,
        intent,
        candidate,
        scope,
        true,
        operations,
        preparing_attempt~,
      )
      if !current() {
        return Err(AuthorizationDenied)
      }
      selected
    },
    reads=Some(operations.reads),
  )
}

///|
// Same original transaction body. The public legacy adapter and the trusted
// Host entry share this work; neither changes the inherited custody validator.
fn NativeClientRunJournal::resolve_submitted_name_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  key : @host.ClientSubmittedNameKey,
  index : String,
  intent : @host.ClientSubmittedIntent,
  candidate : NativeClientSubmissionReference?,
  authority_scope_cid : String,
  current_authorization : Bool,
  operations : NativeClientJournalOperationAccess,
  preparing_attempt~ : (String, String)? = None,
) -> Result[NativeClientNamedSubmissionLookup, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let (count, revision) = match self.submitted_name_custody(authority, reads~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    client_journal_issuance_anchor(
      self.database,
      "client_submitted_intent_custody",
      self.max_records,
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let retained = match
    read_client_journal_value(
      self.database,
      "client_submission_names",
      index,
      reads,
    ) {
    Ok(row) => Some(row)
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(Physical(issue))
  }
  if retained is Some(retained) {
    let row = match
      self.authenticated_name_row(authority, index, retained.body, reads~) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let (original_key, scope, submission_id, expected_intent) = @host.client_submitted_name_binding_fields(
      row.binding,
    )
    if original_key != key {
      return Err(CustodyLost)
    }
    // Preserve conflict priority even when the original intent was retired.
    if scope != authority_scope_cid ||
      expected_intent != @host.client_submitted_intent_cid(intent) {
      return Err(ChangedIntent)
    }
    let selected_run = Ref(None)
    let mut epoch = None
    let snapshot = match
      @host.read_named_client_saved_submission(
        submission_id,
        (namespace_name, key) => {
          client_journal_read(self.database, namespace_name, key, reads~)
        },
        physical => {
          self.inspect_saved_submission_run(physical, reads, selected_run)
        },
        saved => {
          let original = match
            @host.inspect_client_named_submitted_original(
              key,
              authority_scope_cid,
              intent,
              row.binding,
              Some(saved.reference),
              Some(saved.intent),
            ) {
            Ok(value) => native_submission_reference_record(value)
            Err(@host.ChangedIntent) => return Err(ChangedIntent)
            Err(issue) => return Err(NamedSubmission(issue))
          }
          self
          .verify_submission_locked(
            authority,
            original,
            authority_scope_cid,
            current_authorization,
            reads~,
          )
          .map(value => epoch = Some(value))
        },
        CustodyLost,
        before_construction=submitted_decode_construction(self.database, reads),
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(UnresolvedNamedSubmissionHistory)
      Err(issue) => return Err(issue)
    }
    guard epoch is Some(epoch) else { return Err(CustodyLost) }
    return self
      .restore_saved_submission_snapshot(snapshot, selected_run.val, reads)
      .map(record => {
        NamedSubmission(false, record.with_current_recovery_epoch(epoch))
      })
  }
  guard candidate is Some(candidate) else { return Ok(UnresolvedName) }
  if count >= self.max_records {
    return Err(CapacityExceeded)
  }
  match
    self.verify_submission_locked(
      authority,
      candidate,
      authority_scope_cid,
      current_authorization,
      reads~,
    ) {
    Ok(@scope.Admissible) => ()
    Ok(value) => return Err(SubmissionEpochRejected(value))
    Err(issue) => return Err(issue)
  }
  // Naming an already used nonce would retroactively change its identity.
  match
    read_client_journal_value(
      self.database,
      "client_submitted_intents",
      candidate.request_id,
      reads,
    ) {
    Ok(_) => return Err(SubmissionReferenceUsed)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Physical(issue))
  }
  let binding = match
    @host.prepare_client_submitted_name_binding(
      key,
      authority_scope_cid,
      candidate.request_id,
      @host.client_submitted_intent_cid(intent),
    ) {
    Ok(value) => value
    Err(issue) => return Err(NamedSubmission(issue))
  }
  let original = match
    @host.client_submitted_name_authentication_input(binding, 8192) {
    Ok(value) => value
    Err(issue) => return Err(NamedSubmission(issue))
  }
  let (secret, _, _) = match read_epoch_custody(self.database, reads~) {
    Ok(value) => value
    Err(issue) => return Err(Epoch(issue))
  }
  let authenticator = match
    authority.crypto.hmac_sha256(secret, @utf8.encode(original)) {
    Ok(value) => value
    Err(issue) => return Err(Epoch(Crypto(issue)))
  }
  let body = match
    @host.client_submitted_name_row_body({ binding, authenticator, }) {
    Ok(value) => value
    Err(issue) => return Err(NamedSubmission(issue))
  }
  let record = match
    self.record_submitted_intent_locked(
      authority,
      candidate,
      intent,
      authority_scope_cid,
      current_authorization,
      operations~,
      preparing_attempt~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    insert_client_journal_value(
      self.database,
      "client_submission_names",
      index,
      body,
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  match
    compare_exchange_client_journal_value(
      self.database,
      "client_submission_name_custody",
      "issued",
      revision,
      @utf8.encode((count + 1).to_string()),
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  match self.submitted_name_custody(authority, reads~) {
    Ok(_) => Ok(NamedSubmission(true, record))
    Err(issue) => Err(issue)
  }
}
