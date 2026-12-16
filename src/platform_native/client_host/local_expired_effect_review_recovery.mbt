///|
const NATIVE_EXPIRED_REVIEW_CURSOR : String = "native_expired_review_cursor"

///|
const NATIVE_STORE_MAINTENANCE_PAGE_SIZE : Int32 = 16

///|
/// Continue the public Result page from the existing Store maintenance Read.
/// The policy used for delivery does not participate in physical retention.
pub fn NativeLocalJournalCapture::recover_expired_published_results_in_original_read(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  observed_at : String,
) -> Unit {
  guard self.retain_effect_journal_route_controls() is Ok(_) else { return }
  let _ = self.with_borrowed_journal_in_original_read(
    () => Err(OriginalResourceScopePending),
    (host, _, _, borrowed) => {
      let parent = match host.session.parent.private_ownership() {
        Ok(value) => value
        Err(issue) =>
          return Err(Journal(PublicationObservation(Filesystem(issue))))
      }
      let original = match
        store.select_committed_publication_store(
          host.session.journal_installation,
          (parent.device, parent.inode),
          namespace_id,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
      store
      .recover_expired_published_results_in_original_read(
        borrowed.rows,
        original,
        namespace_id,
        observed_at,
        NATIVE_STORE_MAINTENANCE_PAGE_SIZE,
        journal_run_decode_working,
      )
      .map_err(issue => Journal(PublicationObservation(issue)))
    },
  )
}

///|
/// Continue a bounded maintenance pass while the existing private Result
/// recovery still owns the original Store and Journal.
pub fn NativeLocalJournalCapture::recover_unselected_expired_effect_reviews_in_original_read(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  now_ms : Int64,
) -> Unit {
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(now) &&
    self.retain_effect_journal_route_controls() is Ok(_) else {
    return
  }
  let _ = self.with_borrowed_journal_in_original_read(
    () => Err(OriginalResourceScopePending),
    (host, _, operations, borrowed) => {
      let (authority, device, inode) = match store.custody_location() {
        Ok(value) => value
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
      let binding = match
        installed_publication_binding(namespace_id, authority, device, inode) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let reads = operations.reads
      // Without Review ciphertext there is no expiry work. Reset any old
      // position even if its last pass ended on an exactly full page.
      let has_reviews = match
        (reads.observe_scan_body_extent)("effect_preview_custody", "") {
        Ok(_) => true
        Err(@sqlite.NotFound) => false
        Err(issue) => return Err(Journal(Physical(issue)))
      }
      let (previous, after) = match
        (reads.read_bounded)(NATIVE_EXPIRED_REVIEW_CURSOR, authority, 512L) {
        Ok(row) => {
          let key = @utf8.decode(row.body) catch {
            _ => return Err(Journal(CustodyLost))
          }
          if key.is_empty() {
            return Err(Journal(CustodyLost))
          }
          (Some(row), key)
        }
        Err(@sqlite.NotFound) => (None, "")
        Err(issue) => return Err(Journal(Physical(issue)))
      }
      let next = if has_reviews {
        host.recover_expired_effect_review_page(
          self,
          store,
          binding,
          authority,
          now,
          after,
          operations,
          borrowed.rows,
        )
      } else {
        Ok(None)
      }
      next
      .bind(next => {
        host.journal.save_expired_review_position(
          authority, previous, next, operations,
        )
      })
      .map_err(issue => Journal(issue))
    },
  )
}

///|
fn NativeLocalHostConnection::recover_expired_effect_review_page(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  binding : String,
  authority : String,
  now : String,
  after : String,
  operations : NativeClientJournalOperationAccess,
  write : @sqlite.NativeStoreWrite,
) -> Result[String?, NativeClientRunJournalIssue] {
  let reads = operations.reads
  let maximum = CHECKPOINT_ID_INDEX_BODY_BYTES.to_int64()
  let mut cursor = after
  for _ in 0..<NATIVE_STORE_MAINTENANCE_PAGE_SIZE {
    let (key, header) = match
      (reads.observe_scan_body_extent)("client_checkpoint_id_index", cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => return Ok(None)
      Err(issue) => return Err(Physical(issue))
    }
    cursor = key
    // The locator writer uses this existing ceiling. Observe the key first
    // so a damaged or oversized body cannot pin the page on its own row.
    guard header.revision == 0L &&
      header.body_bytes <= maximum &&
      (reads.read_bounded)("client_checkpoint_id_index", key, maximum)
      is Ok(row) &&
      row.revision == header.revision &&
      read_checkpoint_id_index(row.body)
      is Ok((request, checkpoint_id, checkpoint_cid)) &&
      checkpoint_id_index_key(
        @host.client_request_authority_scope_cid(request),
        checkpoint_id,
      ) ==
      key else {
      continue
    }
    // Each candidate uses its own existing Run/Checkpoint transaction. A
    // known refusal leaves that original intact, and the page still advances.
    // A fenced SQLite connection retains its original reconciliation duty.
    let _ = self.expire_original_effect_review(
      capture, store, binding, authority, request, checkpoint_id, checkpoint_cid,
      now, operations, write,
    )
    match self.journal.check_transaction_context(reads=Some(reads)) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(Some(cursor))
}

///|
fn NativeClientRunJournal::save_expired_review_position(
  self : Self,
  authority : String,
  previous : @sqlite.NativeJournalValue?,
  next : String?,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if previous is None && next is None {
    return Ok(())
  }
  self.transaction_with_reads(
    () => {
      let result = match (previous, next) {
        (Some(original), Some(key)) =>
          (operations.compare_exchange)(
            NATIVE_EXPIRED_REVIEW_CURSOR,
            authority,
            original.revision,
            @utf8.encode(key),
          ).map(_ => ())
        (Some(original), None) =>
          (operations.remove_exact)(
            NATIVE_EXPIRED_REVIEW_CURSOR,
            authority,
            original.revision,
            original.body,
          )
        (None, Some(key)) =>
          (operations.insert)(
            NATIVE_EXPIRED_REVIEW_CURSOR,
            authority,
            @utf8.encode(key),
          ).map(_ => ())
        (None, None) => Ok(())
      }
      result.map_err(issue => Physical(issue))
    },
    reads=Some(operations.reads),
  )
}
