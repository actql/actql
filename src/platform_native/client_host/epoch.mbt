///|
/// Physical custody for the existing SubmissionEpoch identity law. The caller
/// must admit the journal format before opening SQLite and retain its cleanup
/// owner; this adapter neither creates a directory nor opens a missing DB.
struct NativeClientEpochAuthority {
  database : @sqlite.Database
  crypto : @crypto.Library
  ttl_ms : Double
  profile : @host.ClientLocalProductBootstrapProfile
  mut fenced : Bool
  // Authentication facts belong only to the existing closed command. They
  // carry no Account decision, physical lifetime or cleanup acknowledgement.
  mut operation : @host.ClientJournalEpochOperation[NativeClientEpochIssue]
  mut observed_custody : (Bytes, Double, Int64)?
  authenticated_epochs : Map[String, (Bytes, Bool)]
}

///|
pub(all) enum NativeClientEpochIssue {
  InvalidInput
  Encoding
  AlreadyInitialized
  CustodyLost
  AuthorizationDenied
  Unverifiable
  ScopeMismatch
  Fenced
  JournalStepFailed(NativeClientJournalStepFailure, NativeClientEpochIssue?)
  Physical(@sqlite.NativeSqliteIssue)
  Crypto(@crypto.NativeSignatureIssue)
  Identity(@scope.SubmissionIdentityIssue)
}

///|
pub fn NativeClientEpochIssue::requires_transaction_reconciliation(
  self : Self,
) -> Bool {
  match self {
    JournalStepFailed(step, _) => step.requires_reconciliation()
    _ => false
  }
}

///|
struct NativeClientSubmissionEpoch {
  body : @scope.SubmissionEpoch
  authority_scope_cid : String
  tag : Bytes
  wire : String
}

///|
fn valid_epoch_clock(now : Double) -> Bool {
  !now.is_nan() &&
  !now.is_inf() &&
  now >= 0.0 &&
  now <= 9007199254740991.0 - 86400000.0 &&
  now.trunc() == now &&
  !(now == 0.0 && 1.0 / now < 0.0)
}

///|
fn valid_native_epoch_ttl(
  ttl_ms : Double,
  profile : @host.ClientLocalProductBootstrapProfile,
) -> Bool {
  guard valid_epoch_clock(ttl_ms) && ttl_ms >= 1.0 else { return false }
  match profile {
    @host.ConfiguredHttpsHost =>
      @host.client_node_submission_epoch_ttl_accepts(ttl_ms.to_int64())
    @host.StandardLocal | @host.ConfiguredHost => ttl_ms <= 86400000.0
  }
}

///|
fn epoch_hex(bytes : Bytes) -> String {
  let out = StringBuilder(capacity=bytes.length() * 2)
  for byte in bytes {
    let text = byte.to_hex()
    if text.length() == 1 {
      out.write_char('0')
    }
    out.write_string(text)
  }
  out.to_string()
}

///|
fn epoch_hex_bytes(text : String) -> Bytes? {
  if text.length() != 64 {
    return None
  }
  let out : Array[Byte] = []
  for i in 0..<32 {
    let digit = fn(unit : UInt16) {
      let ch = unit.to_int()
      if ch >= 48 && ch <= 57 {
        Some(ch - 48)
      } else if ch >= 97 && ch <= 102 {
        Some(ch - 87)
      } else {
        None
      }
    }
    guard digit(text[i * 2]) is Some(a) && digit(text[i * 2 + 1]) is Some(b) else {
      return None
    }
    out.push((a * 16 + b).to_byte())
  }
  Some(Bytes::makei(32, i => out[i]))
}

///|
fn epoch_text(object : @decode.ObjectView, key : String) -> String? {
  @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
}

///|
fn epoch_custody_body(
  key : Bytes,
  now : Double,
) -> Result[Bytes, NativeClientEpochIssue] {
  if !valid_epoch_clock(now) {
    return Err(Encoding)
  }
  @host.encode_client_submission_epoch_custody(key, now.to_int64()).map_err(_ => {
    Encoding
  })
}

///|
fn read_epoch_custody(
  database : @sqlite.Database,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[(Bytes, Double, Int64), NativeClientEpochIssue] {
  match
    scan_client_journal_value(database, "client_submission_epoch", "", reads) {
    Ok(entry) if entry.key == "authority" => ()
    Ok(_) | Err(@sqlite.NotFound) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  match
    scan_client_journal_value(
      database, "client_submission_epoch", "authority", reads,
    ) {
    Err(@sqlite.NotFound) => ()
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  let row = match
    read_client_journal_value(
      database, "client_submission_epoch", "authority", reads,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  match @host.admit_client_submission_epoch_custody(row.body) {
    Ok(original) => {
      let (key, observed_at) = @host.client_submission_epoch_custody_originals(
        original,
      )
      Ok((key, observed_at.to_double(), row.revision))
    }
    Err(@host.CustodyLost) => Err(CustodyLost)
    Err(@host.Encoding) => Err(Encoding)
  }
}

///|
/// Establish custody only in an explicitly admitted fresh journal. A caller
/// must not call this to repair a missing record in an existing journal.
// The standalone fresh-journal initializer is exercised by epoch/journal WBs.
// Installed initialization uses the atomic *_in_transaction entry instead.
#warnings("-unused_value")
fn initialize_native_client_epoch_authority(
  database : @sqlite.Database,
  crypto : @crypto.Library,
) -> Result[Unit, NativeClientEpochIssue] {
  if database.transaction_fenced() {
    return Err(Fenced)
  }
  match client_journal_transaction_operation(database, JournalBegin, None) {
    Ok(_) => ()
    Err(failure) => {
      if failure.requires_reconciliation() {
        database.fence_transactions()
      }
      return Err(JournalStepFailed(failure, None))
    }
  }
  let result = initialize_native_client_epoch_in_transaction(database, crypto)
  match result {
    Ok(_) =>
      match
        client_journal_transaction_operation(database, JournalCommit, None) {
        Ok(_) => Ok(())
        Err(failure) => {
          database.fence_transactions()
          Err(JournalStepFailed(failure, None))
        }
      }
    Err(issue) =>
      match
        client_journal_transaction_operation(database, JournalRollback, None) {
        Ok(_) => Err(issue)
        Err(failure) => {
          database.fence_transactions()
          Err(JournalStepFailed(failure, Some(issue)))
        }
      }
  }
}

///|
// Caller holds the existing SQLite transaction. This lets trusted Local
// assembly finalize the epoch key and other Client custody atomically.
fn initialize_native_client_epoch_in_transaction(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  bootstrap~ : NativeClientJournalBootstrapAccess? = None,
) -> Result[Unit, NativeClientEpochIssue] {
  if client_journal_transaction_fenced(
      database,
      bootstrap_journal_reads(bootstrap),
    ) {
    return Err(Fenced)
  }
  match
    scan_client_journal_value(
      database,
      "client_submission_epoch",
      "",
      bootstrap_journal_reads(bootstrap),
    ) {
    Ok(_) => Err(AlreadyInitialized)
    Err(@sqlite.NotFound) =>
      match crypto.random_bytes(32) {
        Err(issue) => Err(Crypto(issue))
        Ok(key) =>
          match @host.client_journal_genesis_epoch_write(key) {
            Err(_) => Err(Encoding)
            Ok(write) =>
              insert_bootstrap_journal_value(
                database,
                write.target.namespace_name,
                write.target.key,
                write.body,
                bootstrap,
              )
              .map(_ => ())
              .map_err(issue => Physical(issue))
          }
      }
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn open_native_client_epoch_authority(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  ttl_ms : Double,
) -> Result[NativeClientEpochAuthority, NativeClientEpochIssue] {
  open_native_client_epoch_authority_with_reads(database, crypto, ttl_ms)
}

///|
fn open_native_client_epoch_authority_with_reads(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  ttl_ms : Double,
  reads~ : NativeClientJournalReadAccess? = None,
  profile~ : @host.ClientLocalProductBootstrapProfile = @host.StandardLocal,
) -> Result[NativeClientEpochAuthority, NativeClientEpochIssue] {
  if client_journal_transaction_fenced(database, reads) {
    return Err(Fenced)
  }
  if !valid_native_epoch_ttl(ttl_ms, profile) {
    return Err(InvalidInput)
  }
  match read_epoch_custody(database, reads~) {
    Ok(custody) =>
      Ok({
        database,
        crypto,
        ttl_ms,
        profile,
        fenced: false,
        operation: @host.EpochOutside,
        observed_custody: Some(custody),
        authenticated_epochs: {},
      })
    Err(issue) => Err(issue)
  }
}

///|
// Only the captured command calls these boundaries. A newly opened authority
// retains its just-observed original; a new operation on an existing one must
// observe current custody again. Neither path carries authentication across
// public operations or manufactures a current Account decision.
fn NativeClientEpochAuthority::begin_operation(
  self : NativeClientEpochAuthority,
  opened_here : Bool,
) -> Unit {
  self.operation = @host.EpochCurrent
  self.authenticated_epochs.clear()
  self.observed_custody = @host.client_journal_epoch_opening_observation(
    opened_here,
    self.observed_custody,
  )
}

///|
fn NativeClientEpochAuthority::end_operation(
  self : NativeClientEpochAuthority,
) -> Unit {
  self.operation = @host.EpochOutside
  self.observed_custody = None
  self.authenticated_epochs.clear()
}

///|
// A relevant row mutation invalidates the observation, not a previously
// authenticated token under its exact original key. A different observed key
// cannot hit that authentication entry. Failure cuts both below.
fn NativeClientEpochAuthority::invalidate_custody(
  self : NativeClientEpochAuthority,
) -> Unit {
  self.observed_custody = None
}

///|
fn NativeClientEpochAuthority::fail_operation(
  self : NativeClientEpochAuthority,
  issue : NativeClientEpochIssue,
) -> NativeClientEpochIssue {
  self.observed_custody = None
  self.authenticated_epochs.clear()
  self.operation = self.operation.latch_failure(issue)
  match self.operation {
    @host.EpochFailed(first) => first
    _ => issue
  }
}

///|
fn NativeClientEpochAuthority::require_operation_current(
  self : NativeClientEpochAuthority,
  reads : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientEpochIssue] {
  if self.operation is @host.EpochFailed(issue) {
    return Err(issue)
  }
  // This observes the actual original SQL scope/Library, not durable row or
  // configuration admission. It cannot release or revive a failed original.
  if self.fenced || client_journal_transaction_fenced(self.database, reads) {
    return Err(self.fail_operation(Fenced))
  }
  Ok(())
}

///|
fn NativeClientEpochAuthority::custody(
  self : NativeClientEpochAuthority,
  reads : NativeClientJournalReadAccess?,
) -> Result[(Bytes, Double, Int64), NativeClientEpochIssue] {
  if self.operation.may_reuse() && self.observed_custody is Some(original) {
    return Ok(original)
  }
  match read_epoch_custody(self.database, reads~) {
    Err(issue) => Err(self.fail_operation(issue))
    Ok(original) => {
      if self.operation.may_reuse() {
        self.observed_custody = Some(original)
      }
      Ok(original)
    }
  }
}

///|
// The existing operation owns this custody observation, not a MAC result or
// an Account decision. Every control packet still performs actual HMAC work.
// The trusted caller separately supplies its same active signing Read.
fn NativeClientEpochAuthority::verify_control_payload_in_operation(
  self : NativeClientEpochAuthority,
  payload : Bytes,
  tag : Bytes,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Bool, NativeClientEpochIssue] {
  if !self.operation.is_entered() ||
    payload.length() > 2048 ||
    tag.length() != 32 {
    return Err(ScopeMismatch)
  }
  match self.require_operation_current(reads) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (key, _, _) = match self.custody(reads) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  match self.crypto.verify_hmac_sha256(key, payload, tag) {
    Ok(valid) => Ok(valid)
    Err(issue) => Err(self.fail_operation(Crypto(issue)))
  }
}

///|
/// The watermark commits even when subsequent admission is refused. Within
/// this command an already acknowledged watermark needs no new transaction;
/// advancing it still performs the original revision CAS and real COMMIT.
fn NativeClientEpochAuthority::clock(
  self : NativeClientEpochAuthority,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[(Bytes, Double), NativeClientEpochIssue] {
  let reads = Some(operations.reads)
  if !self.operation.is_entered() {
    self.observed_custody = None
  }
  match self.require_operation_current(reads) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !valid_epoch_clock(now) {
    return Err(InvalidInput)
  }
  if self.operation.retained_watermark(self.observed_custody, now)
    is Some((key, clock, _)) {
    return Ok((key, clock))
  }
  match
    client_journal_transaction_operation(self.database, JournalBegin, reads) {
    Ok(_) => ()
    Err(failure) => {
      if failure.requires_reconciliation() {
        self.fenced = true
        fence_client_journal_transactions(self.database, reads)
      }
      return Err(self.fail_operation(JournalStepFailed(failure, None)))
    }
  }
  let result = self.clock_in_current_transaction(now, operations)
  match result {
    Ok((key, clock, revision)) =>
      match
        client_journal_transaction_operation(
          self.database,
          JournalCommit,
          reads,
        ) {
        Ok(_) => {
          // The mutation hook has dropped the old row. Publish this observed
          // successor only after its actual COMMIT acknowledgement.
          if self.operation.may_reuse() {
            self.observed_custody = Some((key, clock, revision))
          }
          Ok((key, clock))
        }
        Err(failure) => {
          self.fenced = true
          fence_client_journal_transactions(self.database, reads)
          Err(self.fail_operation(JournalStepFailed(failure, None)))
        }
      }
    Err(issue) =>
      match
        client_journal_transaction_operation(
          self.database,
          JournalRollback,
          reads,
        ) {
        Ok(_) => Err(self.fail_operation(issue))
        Err(failure) => {
          self.fenced = true
          fence_client_journal_transactions(self.database, reads)
          Err(self.fail_operation(JournalStepFailed(failure, Some(issue))))
        }
      }
  }
}

///|
// Shared clock mutation only. The caller owns the existing SQLite transaction;
// this body never begins/commits it or publishes an uncommitted clock cache.
fn NativeClientEpochAuthority::clock_in_current_transaction(
  self : Self,
  now : Double,
  operations : NativeClientJournalOperationAccess,
) -> Result[(Bytes, Double, Int64), NativeClientEpochIssue] {
  let reads = Some(operations.reads)
  let custody = match self.observed_custody {
    Some((key, retained, _)) if self.operation.may_reuse() && now > retained =>
      // Another connection can advance the watermark after our previous
      // COMMIT. Use the current transaction's row as the basis for this update.
      read_epoch_custody(self.database, reads~).bind(current => {
        if current.0 == key {
          Ok(current)
        } else {
          Err(CustodyLost)
        }
      })
    _ => self.custody(reads)
  }
  match custody {
    Err(issue) => Err(issue)
    Ok((key, retained, revision)) => {
      let clock = if now > retained { now } else { retained }
      if clock == retained {
        Ok((key, clock, revision))
      } else {
        match epoch_custody_body(key, clock) {
          Err(issue) => Err(issue)
          Ok(body) =>
            compare_exchange_client_journal_value(
              self.database,
              "client_submission_epoch",
              "authority",
              revision,
              body,
              operations,
            )
            .map(next_revision => (key, clock, next_revision))
            .map_err(issue => Physical(issue))
        }
      }
    }
  }
}

///|
// Only the SAME Journal's active transaction can borrow the original epoch.
// Advance/authenticate at actual current time without a nested BEGIN or an
// early COMMIT. The outer original transaction alone owns commit/rollback.
fn NativeClientEpochAuthority::verify_epoch_in_journal_transaction(
  self : Self,
  journal : NativeClientRunJournal,
  epoch : NativeClientSubmissionEpoch,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations : NativeClientJournalOperationAccess,
  publication~ : NativeLocalPublisherBinding? = None,
) -> Result[@scope.SubmissionEpochValidity, NativeClientEpochIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, journal.database) ||
    !journal.transaction_active ||
    (
      journal.publication_read_locked &&
      !(publication is Some(original) &&
      original.matches_owned_journal(journal, authority_scope_cid))
    ) ||
    journal.fenced ||
    client_journal_transaction_fenced(self.database, Some(operations.reads)) {
    return Err(CustodyLost)
  }
  if !valid_epoch_clock(now) {
    return Err(InvalidInput)
  }
  let reads = Some(operations.reads)
  match self.require_operation_current(reads) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !journal.transaction_active ||
    (
      journal.publication_read_locked &&
      !(publication is Some(original) &&
      original.matches_owned_journal(journal, authority_scope_cid))
    ) ||
    journal.fenced ||
    self.fenced {
    return Err(CustodyLost)
  }
  let (key, clock, _) = match
    self.clock_in_current_transaction(now, operations) {
    Ok(value) => value
    Err(issue) => return Err(self.fail_operation(issue))
  }
  // No successor is reusable before the outer transaction acknowledges COMMIT.
  self.invalidate_custody()
  self.verify_epoch_with_custody(epoch, authority_scope_cid, key, clock)
}

///|
pub fn NativeClientEpochAuthority::issue_epoch(
  self : NativeClientEpochAuthority,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
) -> Result[NativeClientSubmissionEpoch, NativeClientEpochIssue] {
  self.issue_epoch_with_operations(
    authority_scope_cid,
    current_authorization,
    now,
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeClientEpochAuthority::issue_epoch_with_operations(
  self : NativeClientEpochAuthority,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeClientSubmissionEpoch, NativeClientEpochIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if self.profile is @host.ConfiguredHttpsHost &&
    !@host.client_node_submission_epoch_clock_accepts(now) {
    return Err(InvalidInput)
  }
  let (key, clock) = match self.clock(now, operations~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if self.profile is @host.ConfiguredHttpsHost &&
    !@host.client_node_submission_epoch_clock_accepts(clock) {
    return Err(Encoding)
  }
  let nonce = match self.crypto.random_bytes(32) {
    Ok(value) => epoch_hex(value)
    Err(issue) => return Err(Crypto(issue))
  }
  let body = match
    @scope.prepare_submission_epoch(
      authority_scope_cid,
      nonce,
      clock,
      clock + self.ttl_ms,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Identity(issue))
  }
  let tag = match
    self.crypto.hmac_sha256(
      key,
      @utf8.encode(@scope.submission_epoch_wire(body)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Crypto(issue))
  }
  let writer = @encode.writer(4096, 16, 4) catch { _ => return Err(Encoding) }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "authenticator")
    @encode.string_value(writer, epoch_hex(tag))
    @encode.key(writer, "authorityScopeCid")
    @encode.string_value(writer, authority_scope_cid)
    @encode.key(writer, "epochNonce")
    @encode.string_value(writer, nonce)
    @encode.key(writer, "expiresAt")
    @encode.number_value(writer, clock + self.ttl_ms)
    @encode.key(writer, "notBefore")
    @encode.number_value(writer, clock)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-submission-epoch/0.1")
    @encode.end_object(writer)
    let epoch = {
      body,
      authority_scope_cid,
      tag,
      wire: @encode.finish(writer),
    }
    // This exact token was just authenticated by the successful original
    // signing call. Its later pure identity lookup needs no second MAC.
    self.operation.remember_authentication(
      self.authenticated_epochs,
      epoch.wire,
      key,
      true,
    )
    Ok(epoch)
  } catch {
    _ => Err(Encoding)
  }
}

///|
pub fn native_client_submission_epoch_wire(
  epoch : NativeClientSubmissionEpoch,
) -> String {
  epoch.wire
}

///|
/// Shape and common identity admission are not authentication or read rights.
pub fn admit_native_client_submission_epoch(
  wire : String,
) -> Result[NativeClientSubmissionEpoch, NativeClientEpochIssue] {
  @host.admit_client_submission_epoch_token(wire)
  .map(value => {
    body: @host.client_submission_epoch_token_body(value),
    authority_scope_cid: @host.client_submission_epoch_token_authority_scope_cid(
      value,
    ),
    tag: @host.client_submission_epoch_token_tag(value),
    wire: @host.client_submission_epoch_token_wire(value),
  })
  .map_err(issue => {
    match issue {
      @host.Unverifiable => Unverifiable
      @host.Identity(issue) => Identity(issue)
    }
  })
}

///|
/// Expired authentication can still identify an original lookup. This returns
/// identity validity only, never a new acceptance or physical-start permit.
fn NativeClientEpochAuthority::verify_epoch_with_operations(
  self : NativeClientEpochAuthority,
  epoch : NativeClientSubmissionEpoch,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[@scope.SubmissionEpochValidity, NativeClientEpochIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  let (key, clock) = match self.clock(now, operations~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // clock() just observed this original and acknowledged its watermark. No
  // application callback or reentry separates these two synchronous steps.
  self.verify_epoch_with_custody(epoch, authority_scope_cid, key, clock)
}

///|
// An authenticated epoch for a different scope cannot select a Submission.
// Only that refusal can finish before lookup advances the durable watermark.
fn NativeClientEpochAuthority::verify_epoch_for_lookup(
  self : Self,
  epoch : NativeClientSubmissionEpoch,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations : NativeClientJournalOperationAccess,
) -> Result[@scope.SubmissionEpochValidity, NativeClientEpochIssue] {
  let reads = Some(operations.reads)
  if current_authorization &&
    valid_epoch_clock(now) &&
    epoch.authority_scope_cid != authority_scope_cid &&
    self.require_operation_current(reads) is Ok(_) &&
    self.custody(reads) is Ok((key, _, _)) &&
    self.authenticate_epoch_scope(epoch, authority_scope_cid, key)
    is Err(ScopeMismatch) {
    return Err(ScopeMismatch)
  }
  self.verify_epoch_with_operations(
    epoch,
    authority_scope_cid,
    current_authorization,
    now,
    operations~,
  )
}

///|
/// Use the original key and monotonic watermark inside the caller's existing
/// SQLite transaction. The command reuses unchanged custody; standalone calls
/// observe it afresh. The caller must advance clock() first and
/// share this exact physical handle; this does not begin or commit a nested
/// transaction and does not confer an admission purpose.
fn NativeClientEpochAuthority::verify_epoch_locked(
  self : NativeClientEpochAuthority,
  epoch : NativeClientSubmissionEpoch,
  authority_scope_cid : String,
  current_authorization : Bool,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@scope.SubmissionEpochValidity, NativeClientEpochIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  match self.require_operation_current(reads) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (key, clock, _) = match self.custody(reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.verify_epoch_with_custody(epoch, authority_scope_cid, key, clock)
}

///|
// Only actual custody or its unchanged command observation reaches this
// private helper. Authentication reuse is never an Account Allow or an ACK.
fn NativeClientEpochAuthority::verify_epoch_with_custody(
  self : NativeClientEpochAuthority,
  epoch : NativeClientSubmissionEpoch,
  authority_scope_cid : String,
  key : Bytes,
  clock : Double,
) -> Result[@scope.SubmissionEpochValidity, NativeClientEpochIssue] {
  self
  .authenticate_epoch_scope(epoch, authority_scope_cid, key)
  .bind(_ => {
    @scope.submission_epoch_validity(epoch.body, clock).map_err(issue => {
      Identity(issue)
    })
  })
}

///|
fn NativeClientEpochAuthority::authenticate_epoch_scope(
  self : Self,
  epoch : NativeClientSubmissionEpoch,
  authority_scope_cid : String,
  key : Bytes,
) -> Result[Unit, NativeClientEpochIssue] {
  if self.fenced {
    return Err(Fenced)
  }
  let authenticated = if self.operation.retained_authentication(
      self.authenticated_epochs,
      epoch.wire,
      key,
    )
    is Some((_, valid)) {
    // A cached MAC cannot outlive the actual Library/component/read original,
    // including a close requested while a child context still owns cleanup.
    match self.crypto.require_current() {
      Err(issue) => return Err(self.fail_operation(Crypto(issue)))
      Ok(_) => ()
    }
    valid
  } else {
    // Counts actual authentication calls, not entries or cache hits.
    native_timing_count(38)
    let valid = match
      self.crypto.verify_hmac_sha256(
        key,
        @utf8.encode(@scope.submission_epoch_wire(epoch.body)),
        epoch.tag,
      ) {
      Ok(valid) => valid
      Err(issue) => return Err(self.fail_operation(Crypto(issue)))
    }
    self.operation.remember_authentication(
      self.authenticated_epochs,
      epoch.wire,
      key,
      valid,
    )
    valid
  }
  if !authenticated {
    return Err(Unverifiable)
  }
  if epoch.authority_scope_cid != authority_scope_cid {
    return Err(ScopeMismatch)
  }
  Ok(())
}
