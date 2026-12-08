///|
/// With the original writer lock held, reclaim only generations whose
/// durable attempt belongs to this cancelled Run. The caller checks the
/// accepted original cancellation before calling this physical operation.
pub fn Store::reclaim_cancelled_save(
  self : Store,
  namespace_id : String,
  scope_cid : String,
  original_run_id : String,
  definition_cid : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[Int32, NativePublicationStoreIssue] {
  self.with_write(write => {
    let read = write.read_access()
    if !self.canonical_publication ||
      !self.active_writers.is_empty() ||
      !self.pending_writers.is_empty() ||
      !self.pending_allocations.is_empty() {
      return Err(CleanupPending)
    }
    match
      self.inspect_committed_publication_in_scope(
        read,
        namespace_id,
        scope_cid,
        definition_cid,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      ) {
      Ok(None) => ()
      Ok(Some(_)) => return Err(ExistingPayload)
      Err(issue) => return Err(issue)
    }
    let mut cursor = ""
    let mut selected = 0
    while true {
      let entry = match
        read.scan_after(@payload.PUBLICATION_PAYLOAD_NAMESPACE, cursor) {
        Ok(value) => value
        Err(@sqlite.NotFound) => break
        Err(issue) => return Err(Database(issue))
      }
      cursor = entry.key
      let durable = match
        admit_observed_payload_record(entry.key, entry.revision, entry.body) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let request = @payload.durable_publication_payload_record_request(durable)
      let attempt_cid = @payload.publication_payload_request_attempt(request)
      let attempt = match
        load_publication_contract(
          read, self, "publication_attempt", attempt_cid,
        ) {
        Ok(attempt) => attempt
        // An unrelated payload can lack a Run witness. It is never selected.
        Err(Database(@sqlite.NotFound)) => continue
        Err(issue) => return Err(issue)
      }
      guard @publication.publication_attempt_run_definition(attempt)
        is Some(run_cid) else {
        return Err(StateCollision)
      }
      let run = match
        load_publication_contract(read, self, "run_definition", run_cid) {
        Ok(run) => run
        Err(issue) => return Err(issue)
      }
      // The durable Run ID and namespace select the original owner. The
      // definition CID also binds its exact definition and authority.
      if @publication.run_definition_run_id(run) != Ok(original_run_id) ||
        @publication.publication_contract_run_definition_scope(run) !=
        Some(namespace_id) {
        continue
      }
      if run_cid != definition_cid {
        return Err(StateCollision)
      }
      let record = match
        protocol(@payload.restore_durable_publication_payload_record(durable)) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match reclaim_record(write, self, record) {
        Ok(_) => selected += 1
        Err(issue) => return Err(issue)
      }
    }
    Ok(selected)
  })
}

///|
const CANCELLABLE_SAVE_NAMESPACE = "client_cancellable_save"

///|
// The original binding is already canonical and bounded by its issuer. The
// preceding line is the CID of the existing publication_attempt contract.
const CANCELLABLE_SAVE_MAX_BYTES = 4168L

///|
fn read_cancellable_save_entry(
  read : @sqlite.NativeStoreRead,
  run_cid : String,
) -> Result[@sqlite.NativeJournalValue?, NativePublicationStoreIssue] {
  match
    read.read_with_body_limit(
      CANCELLABLE_SAVE_NAMESPACE,
      run_cid,
      CANCELLABLE_SAVE_MAX_BYTES,
    ) {
    Ok(row) if row.revision == 0L || row.revision == 1L => Ok(Some(row))
    Ok(_) => Err(StateCollision)
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn verify_cancellable_save_entry(
  store : Store,
  read : @sqlite.NativeStoreRead,
  run_cid : String,
  row : @sqlite.NativeJournalValue,
  binding : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  let body = @utf8.decode(row.body) catch { _ => return Err(StateCollision) }
  guard body.find("\n") is Some(71) &&
    body.unsafe_substring(start=72, end=body.length()) == binding else {
    return Err(StateCollision)
  }
  load_publication_contract(
    read,
    store,
    "publication_attempt",
    body.unsafe_substring(start=0, end=71),
  ).bind(attempt => {
    if @publication.publication_attempt_run_definition(attempt) == Some(run_cid) {
      Ok(())
    } else {
      Err(StateCollision)
    }
  })
}

///|
/// Retain the combined Journal's original save boundary before any output
/// traversal. The entry and its original publication attempt commit together.
pub fn Store::retain_cancellable_save_entry(
  self : Store,
  run : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  binding : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  let run_cid = @publication.publication_contract_identity(run)
  let attempt_cid = @publication.publication_contract_identity(attempt)
  guard self.uses_combined_publication() &&
    @publication.publication_attempt_run_definition(attempt) == Some(run_cid) &&
    !binding.is_empty() &&
    !binding.contains("\n") else {
    return Err(InvalidConfiguration)
  }
  self.with_write(write => {
    let read = write.read_access()
    read_cancellable_save_entry(read, run_cid).bind(existing => {
      if existing is Some(row) {
        return verify_cancellable_save_entry(self, read, run_cid, row, binding)
      }
      self.with_payload_admission_transaction(() => {
        put_publication_contract(write, run)
        .bind(_ => put_publication_contract(write, attempt))
        .bind(_ => {
          let body = @utf8.encode(attempt_cid + "\n" + binding)
          if body.length().to_int64() > CANCELLABLE_SAVE_MAX_BYTES {
            return Err(InvalidConfiguration)
          }
          write
          .insert(CANCELLABLE_SAVE_NAMESPACE, run_cid, body)
          .map_err(issue => Database(issue))
          .bind(revision => {
            if revision == 0L {
              Ok(())
            } else {
              Err(StateCollision)
            }
          })
        })
      })
    })
  })
}

///|
// Once any allocation is durable for this Run, a matching entry can no
// longer be evidence of a save that never allocated. The payload reservation
// transaction promotes the entry even if the first allocation reply is lost.
fn mark_cancellable_save_allocated(
  write : @sqlite.NativeStoreWrite,
  run : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  let key = @publication.publication_contract_identity(run)
  read_cancellable_save_entry(write.read_access(), key).bind(entry => {
    guard entry is Some({ revision: 0L, body, }) else { return Ok(()) }
    write
    .compare_exchange(CANCELLABLE_SAVE_NAMESPACE, key, 0L, body)
    .map_err(issue => Database(issue))
    .bind(revision => if revision == 1L { Ok(()) } else { Err(StateCollision) })
  })
}

///|
/// The caller holds the original writer lock and has already proved that
/// reclamation found zero allocations for this Run.
pub fn Store::confirm_cancelled_save_before_allocation(
  self : Store,
  run_cid : String,
  binding : String,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard self.uses_combined_publication() else {
    return Err(InvalidConfiguration)
  }
  self.with_write(write => {
    let read = write.read_access()
    read_cancellable_save_entry(read, run_cid).bind(entry => {
      guard entry is Some({ revision: 0L, .. } as row) else { return Ok(false) }
      verify_cancellable_save_entry(self, read, run_cid, row, binding).map(_ => {
        true
      })
    })
  })
}
