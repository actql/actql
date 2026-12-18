///|
const MODEL_RESUME_RECOVERY_PAGE_SIZE : Int32 = 16

///|
/// One owned target from the durable checkpoint index. When a page is full,
/// the caller continues after its last key even if no target is ready yet.
pub struct NativeModelResumeRecoveryPage {
  target : NativeLocalCheckpointSelection?
  next : String?
  next_ready_at_ms : Int64?
}

///|
/// Find the next ready Model without allocating a separate queue. This reads
/// only the existing original Journal. The returned target carries no lease
/// or send permission and enters the same claim path as a just-answered Run.
pub fn NativeLocalJournalCapture::read_model_resume_recovery_page_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  namespace_id : String,
  scope : String,
  after : String,
  now : Double,
) -> Result[NativeModelResumeRecoveryPage, NativeLocalAdoptionIssue] {
  let now_ms = now.to_int64()
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(_) &&
    (after.is_empty() || after.length() == 64) else {
    return Err(InvalidInput)
  }
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    let current = () => {
      saved_run_selection_current(
        host,
        self.crypto,
        principal,
        connection,
        scope,
        capture=Some(self),
      )
    }
    let reads = operations.reads
    let (candidate, next, next_ready_at_ms) = match
      host.journal.transaction_with_reads(
        () => {
          if !current() {
            return Err(AuthorizationDenied)
          }
          host.journal.scan_model_resume_recovery_page(
            reads, namespace_id, scope, after, now_ms,
          )
        },
        reads=Some(reads),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    guard current() else { return Err(Journal(AuthorizationDenied)) }
    guard candidate is Some((id, cid, request)) else {
      return Ok({ target: None, next, next_ready_at_ms, })
    }
    match
      host.lookup_original_checkpoint_by_id_with_operations(
        self.crypto,
        principal,
        connection,
        id,
        now,
        operations~,
        capture=Some(self),
      ) {
      Ok(Some(target)) if target.checkpoint_cid() == cid &&
        @host.client_request_identity_relation(target.request(), request)
        is @host.SameRequest &&
        current() => Ok({ target: Some(target), next, next_ready_at_ms, })
      // Keep the cursor on the original page if the selected row cannot be
      // authenticated. A caller has not acquired ownership of this target.
      Ok(_) => Err(Journal(CustodyLost))
      Err(issue) => Err(Journal(issue))
    }
  })
}

///|
fn NativeClientRunJournal::scan_model_resume_recovery_page(
  self : Self,
  reads : NativeClientJournalReadAccess,
  namespace_id : String,
  scope : String,
  after : String,
  now_ms : Int64,
) -> Result[
  ((String, String, @host.ClientRequestIdentity)?, String?, Int64?),
  NativeClientRunJournalIssue,
] {
  let table = "client_checkpoint_id_index"
  let maximum = @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64()
  let mut cursor = after
  let mut next_ready_at_ms = None
  for _ in 0..<MODEL_RESUME_RECOVERY_PAGE_SIZE {
    let (key, header) = match (reads.observe_scan_body_extent)(table, cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => return Ok((None, None, next_ready_at_ms))
      Err(issue) => return Err(Physical(issue))
    }
    cursor = key
    if header.revision != 0L || header.body_bytes > maximum {
      continue
    }
    let row = match (reads.read_bounded)(table, key, maximum) {
      Ok(value) => value
      Err(issue) => return Err(Physical(issue))
    }
    guard row.revision == header.revision &&
      row.body.length().to_int64() == header.body_bytes else {
      return Err(CustodyLost)
    }
    // The common Model writer always issued the active locator with a
    // revision. An older Effect-only row does not select Model recovery.
    let original = match
      @host.decode_client_checkpoint_locator({
        key,
        revision: row.revision,
        body: row.body,
      }) {
      Ok(value) => value
      Err(_) => continue
    }
    guard original.state is @host.ActiveCheckpointLocator &&
      @host.client_request_authority_scope_cid(original.request) == scope else {
      continue
    }
    let request = match
      self.checkpoint_request_by_id_locked(
        scope,
        original.checkpoint_id,
        reads=Some(reads),
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    let run = match self.retained(request, reads=Some(reads)) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    guard @publication.run_definition_namespace(run.definition) ==
      Some(namespace_id) &&
      run.checkpoint is Some(checkpoint) &&
      checkpoint.recoverable_model_resume() is Some((_, ready_at)) else {
      continue
    }
    if ready_at <= now_ms {
      return Ok(
        (
          Some((original.checkpoint_id, original.checkpoint_cid, request)),
          Some(cursor),
          next_ready_at_ms,
        ),
      )
    }
    next_ready_at_ms = Some(
      Int64::min(next_ready_at_ms.unwrap_or(ready_at), ready_at),
    )
  }
  Ok((None, Some(cursor), next_ready_at_ms))
}
