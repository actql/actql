///|
/// Assembly of existing Client custody adapters in one private Local Host.
/// This is a connection, not an independent Run or recovery Owner. Source and
/// Effect work still require the current account's separate authorization.
struct NativeLocalHostConnection {
  session : NativeLocalAdoptionSession
  database : @sqlite.Database
  epoch : NativeClientEpochAuthority
  journal : NativeClientRunJournal
  publication_clocks : @host.ClientPublicationClockConfirmation
  adoption_body : Bytes
  adoption_cid : String
  combined_adoption : (@host.ClientLocalJournalAdoptionSelection, String)?
  ownership : @filesystem.NativeFileOwnership
  mut journal_stamp : NativeLocalJournalStamp?
  mut worker_provisioning_attempt : NativeLocalWorkerProvisioningAttempt?
  mut reviewer_signing_attempt : NativeLocalInitialResolutionSigning?
  mut host_attestation_signing_attempt : NativeLocalInitialHostAttestationSigning?
  returned_discovery_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
  mut discovery_retirement_unconfirmed : NativeClientRunJournalIssue?
  configured_https_policy : @host.ClientLocalNodeValuesInstalledPolicy?
  mut packaged_runtime : NativeLocalRuntimeBinding?
  mut compared_model_environment : NativeLocalRuntimeBinding?
  mut closed : Bool
  mut database_closed : Bool
  mut session_closed : Bool
}

///|
priv struct NativeLocalJournalStamp {
  connection : @host.ClientJournalPhysicalConnection
  generation : @host.ClientJournalFactGeneration
  mut journal_write_attempt : Int64
  mut manifest : @host.ClientJournalPointFact?
}

///|
fn local_journal_body(
  session : NativeLocalAdoptionSession,
  configuration_custody : Bytes,
  ownership : @filesystem.NativeFileOwnership,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  @host.client_local_journal_custody_record(
    session.intent_cid,
    "sha256:" + @sha.hex(configuration_custody),
    (ownership.device, ownership.inode),
  ).map_err(_ => NativeLocalAdoptionIssue::Encoding)
}

///|
priv struct NativeLocalJournalFileOriginal {
  ownership : @filesystem.NativeFileOwnership
  database_generation : @filesystem.NativeFileGeneration
  configuration_custody : Bytes
  journal_custody : Bytes
}

///|
fn NativeLocalAdoptionSession::journal_filename(
  self : NativeLocalAdoptionSession,
) -> String {
  if self.canonical_journal is Some(_) {
    @host.client_local_journal_database_filename()
  } else {
    "client.sqlite3"
  }
}

///|
fn NativeLocalAdoptionSession::prepare_journal_file_original(
  self : NativeLocalAdoptionSession,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[NativeLocalJournalFileOriginal, NativeLocalAdoptionIssue] {
  match self.stage_configuration(construction~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (configuration_custody, _) = match
    local_adoption_read(self.root, "configuration-custody.json", 8192L) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let filename = self.journal_filename()
  let existing = match self.root.inspect_generation(filename) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let (ownership, database_generation, journal_custody) = match existing {
    None if self.existing_only => return Err(CustodyLost)
    None => {
      // Retained proof with a missing DB is custody loss, never first use.
      for name in ["journal-custody.json", "journal-initializing.json"] {
        match self.root.inspect_generation(name) {
          Ok(None) => ()
          Ok(Some(_)) => return Err(CustodyLost)
          Err(issue) => return Err(Filesystem(issue))
        }
      }
      let file = match local_adoption_write(self.root, filename, b"") {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let ownership : @filesystem.NativeFileOwnership = {
        device: file.device,
        inode: file.inode,
      }
      let body = match
        local_journal_body(self, configuration_custody, ownership) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match local_adoption_write(self.root, "journal-custody.json", body) {
        Ok(_) => (ownership, file, body)
        Err(issue) => return Err(issue)
      }
    }
    Some(file) => {
      let (body, _) = match
        local_adoption_read(self.root, "journal-custody.json", 8192L) {
        Ok(value) => value
        Err(CustodyLost) => return Err(AmbiguousInitialization)
        Err(issue) => return Err(issue)
      }
      let ownership : @filesystem.NativeFileOwnership = {
        device: file.device,
        inode: file.inode,
      }
      let expected = match
        local_journal_body(self, configuration_custody, ownership) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if body != expected {
        return Err(CustodyLost)
      }
      (ownership, file, body)
    }
  }
  // stage_configuration admitted this source at entry. These trusted custody
  // reads and writes do not introduce another source-admission boundary.
  Ok({ ownership, database_generation, configuration_custody, journal_custody, })
}

///|
/// Finalize a new Host exactly once, or reopen its original adoption. The
/// retained-intent byte selection limits fresh admission only; 64 MiB is the
/// compatibility default, not a reservation of future RAM. Existing history
/// stays readable at a lower selection. The initializing marker precedes
/// every schema/key write. Missing custody after
/// that point stays unresolved and cannot regenerate keys or permissions.
pub fn NativeLocalAdoptionSession::open_journal(
  self : NativeLocalAdoptionSession,
  library : @sqlite.Library,
  crypto : @crypto.Library,
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  self.open_journal_selected(
    library,
    crypto,
    ttl_ms,
    max_records,
    max_snapshot_bytes,
    [],
    max_retained_intent_bytes~,
  )
}

///|
// The optional installer selection is not a caller-provided "first" fact.
// Only the original durable marker/DB inspection below decides capture versus
// restore. The ordinary public wrapper always supplies an empty selection.
fn NativeLocalAdoptionSession::open_journal_selected(
  self : NativeLocalAdoptionSession,
  library : @sqlite.Library,
  crypto : @crypto.Library,
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  signing : Array[NativeLocalSigningInstallationSelection],
  initial_signing~ : NativeLocalInitialSigningMaterial? = None,
  initial_policy~ : @host.ClientLocalSigningBootstrapPolicy? = None,
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  if !valid_local_journal_options(
      ttl_ms,
      max_records,
      max_snapshot_bytes,
      max_retained_intent_bytes~,
    ) {
    return Err(InvalidInput)
  }
  if self.canonical_journal is Some(_) {
    return Err(InvalidInput)
  }
  let file = match self.prepare_journal_file_original() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ownership = file.ownership
  let marker = match
    self.observe_journal_marker(ownership, file.journal_custody) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let selection = match self.select_journal_adoption(file, marker) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let first = selection is @host.InitializeOriginal(_)
  if !first && (initial_signing is Some(_) || initial_policy is Some(_)) {
    return Err(AmbiguousInitialization)
  }
  let opening = if first {
    library.initialize_owned_database(
      self.state_path + "/" + self.journal_filename(),
      ownership,
      131072L,
    )
  } else {
    library.open_existing_database(
      self.state_path + "/" + self.journal_filename(),
      131072L,
    )
  }
  let database = match opening {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  let connected = self.bind_journal(
    database,
    crypto,
    ownership,
    selection,
    ttl_ms,
    max_records,
    signing,
    initial_signing,
    initial_policy,
    max_retained_intent_bytes~,
  )
  match connected {
    Ok(value) => Ok(value)
    // Preserve the same physical handle, original refusal and cleanup duty.
    Err(issue) => Err(DatabasePending(database, issue))
  }
}

///|
fn NativeLocalAdoptionSession::bind_journal(
  self : NativeLocalAdoptionSession,
  database : @sqlite.Database,
  crypto : @crypto.Library,
  ownership : @filesystem.NativeFileOwnership,
  selection : @host.ClientLocalJournalAdoptionSelection,
  ttl_ms : Double,
  max_records : Int32,
  signing : Array[NativeLocalSigningInstallationSelection],
  initial_signing : NativeLocalInitialSigningMaterial?,
  initial_policy : @host.ClientLocalSigningBootstrapPolicy?,
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  let adoption_body = native_journal_adoption_row(selection).row.body
  let first = selection is @host.InitializeOriginal(_)
  let initial = match (initial_signing, initial_policy) {
    (None, None) => None
    (Some(material), Some(policy)) if first =>
      match
        self.prepare_initial_signing_capture(
          material, policy, crypto, adoption_body,
        ) {
        Err(issue) => return Err(issue)
        Ok(value) => Some(value)
      }
    _ => return Err(InvalidInput)
  }
  let (epoch, journal) = match
    self.bind_journal_sqlite_originals(
      database,
      crypto,
      selection,
      initial,
      ttl_ms,
      max_records,
      max_retained_intent_bytes~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let adoption_cid = match local_adoption_digest(crypto, adoption_body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The SAME physical adoption row/epoch has now acknowledged persistence.
  // Bind its actual identity to the installed profile, never a fresh record
  // fabricated by the caller or an acknowledgement before COMMIT. The Native
  // Session keeps that exact configuration and custody through current reads.
  if self.configuration.bootstrap_profile() is Some(profile) {
    if @authorization.bind_bootstrap_adoption(self.configuration, {
        record_id: adoption_cid,
        account_id: self.configuration.account_id(),
        profile,
      })
      is Err(_) {
      return Err(UninstalledBootstrapProfile)
    }
  }
  let connected = {
    session: self,
    database,
    epoch,
    journal,
    publication_clocks: @host.ClientPublicationClockConfirmation::new(),
    adoption_body,
    adoption_cid,
    combined_adoption: None,
    ownership,
    journal_stamp: None,
    closed: false,
    database_closed: false,
    session_closed: false,
    configured_https_policy: None,
    packaged_runtime: None,
    compared_model_environment: None,
    worker_provisioning_attempt: None,
    reviewer_signing_attempt: None,
    host_attestation_signing_attempt: None,
    returned_discovery_credentials: [],
    discovery_retirement_unconfirmed: None,
  }
  match connected.check_binding_sqlite_fence() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match connected.check_database_file_original() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The adoption row and epoch anchors were admitted above in this closed
  // opening sequence. Retain the selected settings once on this open; there
  // was no application callback or new source operation in between.
  match self.settings.check_retained(database) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match connected.bootstrap_signing_originals(crypto, signing, first) {
    Ok(_) => Ok(connected)
    Err(issue) => Err(issue)
  }
}

///|
fn local_adoption_row(
  database : @sqlite.Database,
  body : Bytes,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  local_adoption_original_row(database, body, reads~).map(_ => ())
}

///|
// Retain the actual admitted row for a closed opening/read operation instead
// of selecting and comparing that unchanged original again in material binding.
fn local_adoption_original_row(
  database : @sqlite.Database,
  body : Bytes,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@sqlite.NativeJournalEntry, NativeLocalAdoptionIssue] {
  guard scan_client_journal_value(database, "client_local_adoption", "", reads)
    is Ok(first) &&
    first.key == "adoption" &&
    first.revision == 0L &&
    first.body == body &&
    scan_client_journal_value(
      database, "client_local_adoption", "adoption", reads,
    )
    is Err(@sqlite.NotFound) else {
    return Err(CustodyLost)
  }
  Ok(first)
}

///|
pub fn NativeLocalHostConnection::check_binding(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  @host.check_client_journal_current(
    self,
    (),
    (host, _) => host.check_binding_read_prefix(),
    (host, _) => host.check_binding_sqlite_fence(),
    (host, _) => host.check_binding_read_original(),
    (host, _, _) => host.check_binding_sqlite_original(),
  )
}

///|
/// Returns an admitted configuration, not an allow decision or dispatch permit.
pub fn NativeLocalHostConnection::configuration(
  self : NativeLocalHostConnection,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  self.check_binding().map(_ => self.session.configuration)
}

///|
pub fn NativeLocalHostConnection::epoch_authority(
  self : NativeLocalHostConnection,
) -> Result[NativeClientEpochAuthority, NativeLocalAdoptionIssue] {
  self.check_binding().map(_ => self.epoch)
}

///|
pub fn NativeLocalHostConnection::run_journal(
  self : NativeLocalHostConnection,
) -> Result[NativeClientRunJournal, NativeLocalAdoptionIssue] {
  self.check_binding().map(_ => self.journal)
}

///|
pub fn NativeLocalHostConnection::adoption_cid(
  self : NativeLocalHostConnection,
) -> String {
  self.adoption_cid
}

///|
fn NativeLocalHostConnection::adoption_row_body(
  self : NativeLocalHostConnection,
) -> Bytes {
  match self.combined_adoption {
    Some((selection, _)) => native_journal_adoption_row(selection).row.body
    None => self.adoption_body
  }
}

///|
pub fn NativeLocalHostConnection::close(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .close_connection_resources()
  .bind(_ => self.finish_discovery_retirement())
}

///|
/// The physical close does not acknowledge an earlier retirement Write.
fn NativeLocalHostConnection::close_connection_resources(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.closed = true
  match self.close_original_signing_attempts() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match self.close_journal_database() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.close_journal_session()
}

///|
// The same Host retains both attempts before any fallible signing callback.
// Only their original physical close ACKs cut those aliases, including errors.
fn NativeLocalHostConnection::close_original_signing_attempts(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.reviewer_signing_attempt is Some(original) {
    match original.close_checked() {
      Err(issue) => return Err(Crypto(issue))
      Ok(_) => self.reviewer_signing_attempt = None
    }
  }
  if self.host_attestation_signing_attempt is Some(original) {
    match original.close_checked() {
      Err(issue) => return Err(Crypto(issue))
      Ok(_) => self.host_attestation_signing_attempt = None
    }
  }
  Ok(())
}

///|
fn NativeLocalHostConnection::close_journal_database(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.journal.replace_admitted_run(None, None)
  self.journal.admitted_adoption = None
  if !self.database_closed {
    // The existing close owns this exact SQLite scope. A returned Discovery
    // reader only lends its original grant; no fresh public Read is admitted.
    if !self.returned_discovery_credentials.is_empty() {
      let operations = standalone_journal_access(self.database)
      match
        self.journal.transaction(() => {
          self.journal.retire_returned_source_credentials_in_write(
            self.returned_discovery_credentials,
            operations,
          )
        }) {
        Err(issue) if self.journal.fenced || self.database.transaction_fenced() => {
          // The existing fence prevents another Write. Retain the uncertainty
          // separately while releasing the original DB and its descriptors.
          self.discovery_retirement_unconfirmed = Some(issue)
          self.returned_discovery_credentials.clear()
        }
        Err(issue) => return Err(Journal(issue))
        Ok(_) => self.returned_discovery_credentials.clear()
      }
    }
    match self.database.close_checked() {
      Ok(_) => self.database_closed = true
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
fn NativeLocalHostConnection::finish_discovery_retirement(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.discovery_retirement_unconfirmed {
    None => Ok(())
    Some(issue) => {
      self.discovery_retirement_unconfirmed = None
      Err(Journal(issue))
    }
  }
}

///|
fn NativeLocalHostConnection::close_journal_session(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if !self.session_closed {
    if !self.session.close() {
      return Err(CustodyLost)
    }
    self.session_closed = true
  }
  Ok(())
}

///|
fn valid_local_journal_options(
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  max_retained_intent_bytes~ : Int64 = 67108864L,
  epoch_profile~ : @host.ClientLocalProductBootstrapProfile = @host.StandardLocal,
) -> Bool {
  !(!valid_native_epoch_ttl(ttl_ms, epoch_profile) ||
  max_records < 1 ||
  max_retained_intent_bytes < 0L ||
  max_snapshot_bytes < 0L ||
  max_snapshot_bytes > 536870912L)
}

///|
const NATIVE_LOCAL_RELATED_ORIGINALS_PER_RUN : Int64 = 64L

///|
// Grant history permits at most 64 entries per selected Run. The policy
// product is Int64; the actual stored counter remains the existing Int wire.
fn local_journal_related_issuance_count(
  body : Bytes,
  revision : Int64,
  max_records : Int32,
) -> Result[Int32, NativeClientRunJournalIssue] {
  if max_records < 1 {
    return Err(CustodyLost)
  }
  let count = match @host.client_journal_issuance_count(body, 2147483647) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  if count.to_int64() >
    max_records.to_int64() * NATIVE_LOCAL_RELATED_ORIGINALS_PER_RUN ||
    revision != count.to_int64() {
    return Err(CustodyLost)
  }
  Ok(count)
}

///|
// Refuse an actual exhausted Int counter BEFORE insertion or issued CAS.
// A larger future policy product alone is not a reason to reject the policy.
fn local_journal_related_append_available(
  count : Int32,
  max_records : Int32,
) -> Bool {
  max_records > 0 &&
  count >= 0 &&
  count < 2147483647 &&
  count.to_int64() <
  max_records.to_int64() * NATIVE_LOCAL_RELATED_ORIGINALS_PER_RUN
}
