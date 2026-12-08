///|
/// With the original writer lock held, reclaim only generations whose
/// durable attempt belongs to this cancelled Run. The caller checks the
/// accepted original cancellation before calling this physical operation.
pub fn Store::reclaim_cancelled_save(
  self : Store,
  namespace_id : String,
  scope_cid : String,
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
      match
        load_publication_contract(
          read, self, "publication_attempt", attempt_cid,
        ) {
        // Payloads without the durable attempt witness are never selected.
        Err(Database(@sqlite.NotFound)) => continue
        Err(issue) => return Err(issue)
        Ok(attempt) =>
          if @publication.publication_attempt_run_definition(attempt) !=
            Some(definition_cid) {
            continue
          }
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
