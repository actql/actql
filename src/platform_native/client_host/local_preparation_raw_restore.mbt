///|
pub(all) enum NativeLocalPreparationRawReadIssue {
  UnavailableOriginalGrant
  UnavailableOriginalTarget
  Preparation(NativeLocalPreparationIssue)
  Journal(NativeClientRunJournalIssue)
  Resource(@credential_resource.NativeCredentialResourceIssue)
}

///|
// A borrowed authorization/custody connection, not a new recovery Owner.
// No live Work, grant issuer, HTTP client or secret installation is retained.
priv struct NativeLocalPreparationRawReadBinding {
  host : NativeLocalHostConnection
  capture : NativeLocalJournalCapture?
  crypto : @crypto.Library
  principal : String
  connection : String
  reference : NativeLocalPreparationGrantReference
  target : NativeLocalPreparationOriginalTarget
  store : @publication_store.Store
  namespace_id : String
  store_binding : String
}

///|
struct NativeLocalPreparationRawReader {
  binding : NativeLocalPreparationRawReadBinding
  lookup : @credential_resource.NativeLocalPreparationRawLookup
}

///|
// Caller holds the existing original journal transaction. Current Account
// authorization is separate from the saved grant's identity or issue rights.
fn NativeLocalHostConnection::original_preparation_raw_target_locked(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
  capture~ : NativeLocalJournalCapture? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[
  NativeLocalPreparationOriginalTarget,
  NativeLocalPreparationRawReadIssue,
] {
  match
    self.preparation_grant_lookup_current(
      crypto,
      principal,
      connection,
      reference,
      capture~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Preparation(issue))
  }
  match
    self.lookup_local_grant_original_locked(
      crypto,
      reference.original,
      capture~,
      operations~,
    ) {
    Ok(Some(_)) => ()
    Ok(None) => return Err(UnavailableOriginalGrant)
    Err(issue) => return Err(Journal(issue))
  }
  let target = match
    self.lookup_preparation_target_original_locked(
      crypto,
      reference.original,
      capture~,
      operations~,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(UnavailableOriginalTarget)
    Err(issue) => return Err(Journal(issue))
  }
  let allowed = match capture {
    Some(original) =>
      original.authorize_preparation_observation_in_original_read(
        principal,
        connection,
        @host.client_request_authority_scope_cid(reference.original.request),
        target.resource,
      )
      is Ok(true)
    None =>
      self.authorize({
        principal,
        connection,
        resource: target.resource,
        operation: "read",
      })
      is Ok(@authorization.Allow(_))
  }
  if !allowed {
    return Err(Preparation(AuthorizationDenied))
  }
  // Authorization can observe changing policy. Recheck original Host/config
  // custody and the original Run read after that independent observation.
  self
  .preparation_grant_lookup_current(
    crypto,
    principal,
    connection,
    reference,
    capture~,
  )
  .map(_ => target)
  .map_err(issue => Preparation(issue))
}

///|
fn NativeLocalPreparationRawReadBinding::require_current_locked(
  self : NativeLocalPreparationRawReadBinding,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeLocalPreparationRawReadIssue] {
  let target = match
    self.host.original_preparation_raw_target_locked(
      self.crypto,
      self.principal,
      self.connection,
      self.reference,
      capture=self.capture,
      operations~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if target.resource != self.target.resource ||
    target.provider_file_name != self.target.provider_file_name ||
    target.provider_selection_cid != self.target.provider_selection_cid {
    return Err(Journal(ChangedIntent))
  }
  let reads = Some(operations.reads)
  let record = match
    self.host.journal.retained(self.reference.original.request, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(UnavailableOriginalGrant)
    Err(issue) => return Err(Journal(issue))
  }
  let (authority, device, inode) = match self.store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  let binding = match
    installed_publication_binding(self.namespace_id, authority, device, inode) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if binding != self.store_binding ||
    record.publication_binding != Some(binding) {
    return Err(Journal(ForeignRun))
  }
  self.host
  .preparation_grant_lookup_current(
    self.crypto,
    self.principal,
    self.connection,
    self.reference,
    capture=self.capture,
  )
  .map_err(issue => Preparation(issue))
}

///|
fn[T] NativeLocalHostConnection::preparation_raw_read_transaction(
  self : NativeLocalHostConnection,
  action : () -> Result[T, NativeLocalPreparationRawReadIssue],
  operations~ : NativeClientJournalOperationAccess,
) -> Result[T, NativeLocalPreparationRawReadIssue] {
  let mut read_issue : NativeLocalPreparationRawReadIssue? = None
  let reads = Some(operations.reads)
  let result = self.journal.transaction_with_reads(
    () => {
      match action() {
        Ok(value) => Ok(value)
        Err(issue) => {
          read_issue = Some(issue)
          Err(AuthorizationDenied)
        }
      }
    },
    reads~,
  )
  // A lost transaction ACK dominates a callback refusal, not the reverse.
  match result {
    Ok(value) => Ok(value)
    Err(issue) if issue.requires_transaction_reconciliation() =>
      Err(Journal(issue))
    Err(issue) => Err(read_issue.unwrap_or(Journal(issue)))
  }
}

///|
fn NativeLocalPreparationRawReadBinding::require_current(
  self : NativeLocalPreparationRawReadBinding,
) -> Result[Unit, NativeLocalPreparationRawReadIssue] {
  self.host.with_preparation_raw_journal(self.capture, operations => {
    self.host.preparation_raw_read_transaction(
      () => self.require_current_locked(operations~),
      operations~,
    )
  })
}

///|
fn[T] NativeLocalHostConnection::with_preparation_raw_journal(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture?,
  action : (NativeClientJournalOperationAccess) -> Result[
    T,
    NativeLocalPreparationRawReadIssue,
  ],
) -> Result[T, NativeLocalPreparationRawReadIssue] {
  match capture {
    None => action(standalone_journal_access(self.database))
    Some(original) =>
      original
      .with_current_adoption_material_in_original_read((host, _, operations) => {
        if !physical_equal(self, host) {
          return Err(CustodyLost)
        }
        Ok(action(operations))
      })
      .map_err(issue => {
        NativeLocalPreparationRawReadIssue::Preparation(Adoption(issue))
      })
      .bind(value => value)
  }
}

///|
fn[T] NativeLocalJournalCapture::route_preparation_raw_sql(
  self : NativeLocalJournalCapture,
  database : @sqlite.Database,
  action : (NativeClientJournalOperationAccess) -> Result[
    T,
    @sqlite.NativeSqliteIssue,
  ],
) -> Result[T, @sqlite.NativeSqliteIssue] {
  self
  .with_current_adoption_material_in_original_read((host, _, access) => {
    if !physical_equal(host.database, database) {
      return Err(CustodyLost)
    }
    Ok(action(access))
  })
  .map_err(_ => @sqlite.Busy)
  .bind(result => result)
}

///|
// The typed credential callback verifies the original request facts only after
// the current original Run/target/Store checks. It grants no issue/send rights.
fn NativeLocalPreparationRawReadBinding::authorize(
  self : NativeLocalPreparationRawReadBinding,
  facts : @credential_resource.NativeLocalPreparationCredentialAuthorization,
) -> Bool {
  guard self.reference.original.grant is PreparationGrant(grant) else {
    return false
  }
  self.require_current() is Ok(_) &&
  local_preparation_raw_request_matches(grant, facts) &&
  self.require_current() is Ok(_)
}

///|
/// Reconnect original raw observations after Work/process closure using the
/// existing credential read-only seam. Missing target is unavailable; this
/// does not install a transport, acquire a secret, issue a grant or open a send.
pub fn NativeLocalHostConnection::restore_preparation_raw_reader(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
  store : @publication_store.Store,
  namespace_id : String,
) -> Result[NativeLocalPreparationRawReader, NativeLocalPreparationRawReadIssue] {
  self.restore_preparation_raw_reader_with_journal(
    crypto, principal, connection, reference, store, namespace_id,
  )
}

///|
pub fn NativeLocalJournalCapture::restore_preparation_raw_reader_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
  store : @publication_store.Store,
  namespace_id : String,
) -> Result[NativeLocalPreparationRawReader, NativeLocalPreparationRawReadIssue] {
  guard self.opening is JournalAcquired(host) else {
    return Err(Preparation(Adoption(CustodyLost)))
  }
  host.restore_preparation_raw_reader_with_journal(
    self.crypto,
    principal,
    connection,
    reference,
    store,
    namespace_id,
    capture=Some(self),
  )
}

///|
fn NativeLocalHostConnection::restore_preparation_raw_reader_with_journal(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
  store : @publication_store.Store,
  namespace_id : String,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[NativeLocalPreparationRawReader, NativeLocalPreparationRawReadIssue] {
  let admitted = self.with_preparation_raw_journal(capture, operations => {
    self.prepare_preparation_raw_read_binding(
      crypto,
      principal,
      connection,
      reference,
      store,
      namespace_id,
      capture~,
      operations~,
    )
  })
  let (binding, key) = match admitted {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard reference.original.grant is PreparationGrant(grant) else {
    return Err(Journal(ForeignRun))
  }
  let raw = match
    @credential_resource.bind_native_local_preparation_raw_store(
      store, crypto, key,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Resource(issue))
  }
  let database = self.database
  let access : @trusted_clock.NativeTrustedClockJournalAccess? = capture.map(original => {
    database,
    read: (table, key) => {
      original.route_preparation_raw_sql(database, operations => {
        (operations.reads.read_bounded)(table, key, 131072L)
      })
    },
    insert: (table, key, body) => {
      original.route_preparation_raw_sql(database, operations => {
        (operations.insert)(table, key, body)
      })
    },
    compare_exchange: (table, key, revision, body) => {
      original.route_preparation_raw_sql(database, operations => {
        (operations.compare_exchange)(table, key, revision, body)
      })
    },
  })
  let lookup = match
    @credential_resource.bind_native_local_preparation_raw_lookup(
      database,
      raw,
      grant,
      @credential.local_preparation_credential_grant_scope(grant),
      facts => binding.authorize(facts),
      () => binding.require_current() is Ok(_),
      registered_operation=@http_effects.installed_effect_preparation_observation,
      access~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Resource(issue))
  }
  binding.require_current().map(_ => { binding, lookup, })
}

///|
fn NativeLocalHostConnection::prepare_preparation_raw_read_binding(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
  store : @publication_store.Store,
  namespace_id : String,
  capture~ : NativeLocalJournalCapture? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[
  (NativeLocalPreparationRawReadBinding, Bytes),
  NativeLocalPreparationRawReadIssue,
] {
  self.preparation_raw_read_transaction(
    () => {
      let target = match
        self.original_preparation_raw_target_locked(
          crypto,
          principal,
          connection,
          reference,
          capture~,
          operations~,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (authority, device, inode) = match store.custody_location() {
        Ok(value) => value
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
      let binding = match
        installed_publication_binding(namespace_id, authority, device, inode) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let context : NativeLocalPreparationRawReadBinding = {
        host: self,
        capture,
        crypto,
        principal,
        connection,
        reference,
        target,
        store,
        namespace_id,
        store_binding: binding,
      }
      match context.require_current_locked(operations~) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let key = match
        local_preparation_raw_key_preimage(self.adoption_cid, binding) {
        Ok(value) => value
        Err(_) => return Err(Journal(Encoding))
      }
      let reads = Some(operations.reads)
      let (epoch_key, _, _) = match read_epoch_custody(self.database, reads~) {
        Ok(value) => value
        Err(issue) => return Err(Journal(Epoch(issue)))
      }
      self.epoch.crypto
      .hmac_sha256(epoch_key, key)
      .map(key => (context, key))
      .map_err(issue => Journal(Epoch(Crypto(issue))))
    },
    operations~,
  )
}

///|
/// Repeated lookup consumes no grant use or Provider call and does not convert
/// a claimed/unknown use into success. The original credential/Store Owner
/// verifies use, outcome, raw descriptor/body, revocation and retention.
pub fn NativeLocalPreparationRawReader::lookup(
  self : NativeLocalPreparationRawReader,
  use_id : String,
) -> Result[
  @credential_resource.NativeLocalPreparationRawRecovery,
  NativeLocalPreparationRawReadIssue,
] {
  match self.binding.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let result = match self.lookup.lookup(use_id) {
    Ok(value) => value
    Err(issue) => return Err(Resource(issue))
  }
  self.binding.require_current().map(_ => result)
}

///|
/// Authorize only this original metadata reference before opening a Store or
/// after caller cleanup. Matching reference bytes do not grant read authority.
pub fn NativeLocalHostConnection::authorize_preparation_raw_reference(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
) -> Result[Unit, NativeLocalPreparationRawReadIssue] {
  self.authorize_preparation_raw_reference_with_journal(
    crypto, principal, connection, reference,
  )
}

///|
pub fn NativeLocalJournalCapture::authorize_preparation_raw_reference_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
) -> Result[Unit, NativeLocalPreparationRawReadIssue] {
  guard self.opening is JournalAcquired(host) else {
    return Err(Preparation(Adoption(CustodyLost)))
  }
  host.authorize_preparation_raw_reference_with_journal(
    self.crypto,
    principal,
    connection,
    reference,
    capture=Some(self),
  )
}

///|
fn NativeLocalHostConnection::authorize_preparation_raw_reference_with_journal(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeLocalPreparationGrantReference,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[Unit, NativeLocalPreparationRawReadIssue] {
  self.with_preparation_raw_journal(capture, operations => {
    self.preparation_raw_read_transaction(
      () => {
        self
        .original_preparation_raw_target_locked(
          crypto,
          principal,
          connection,
          reference,
          capture~,
          operations~,
        )
        .map(_ => ())
      },
      operations~,
    )
  })
}

///|
/// Recheck the existing credential read-return fence after caller cleanup,
/// without restoring raw bytes or opening another Store payload. This neither
/// changes the original outcome nor permits another send or grant use.
pub fn NativeLocalPreparationRawReader::authorize_return(
  self : NativeLocalPreparationRawReader,
  use_id : String,
) -> Result[Unit, NativeLocalPreparationRawReadIssue] {
  match self.binding.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.lookup.authorize_return(use_id) {
    Ok(_) => ()
    Err(issue) => return Err(Resource(issue))
  }
  self.binding.require_current()
}
