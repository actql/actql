///|
/// The Submission marker and the scoped locator belong to the same read.
/// Re-select even on a Submission cache hit. An answer changes the locator
/// before the first Run is admitted, without rewriting the submitted input.
fn NativeClientRunJournal::held_preparation_locked(
  self : Self,
  original : NativeClientSubmittedIntentRecord,
  cid : String,
  reads : NativeClientJournalReadAccess?,
  namespace_id~ : String? = None,
) -> Result[@host.ClientPreparationCheckpoint, NativeClientRunJournalIssue] {
  let admission = original.run_admission.map(value => {
    (value.request, value.run_definition_cid)
  })
  if original.preparation_problem is Some(_) ||
    original.preparation_checkpoint_cid !=
    (if admission is None { Some(cid) } else { None }) {
    return Err(CustodyLost)
  }
  let prepare = run_metadata_construction(self.database, reads)
  let exhausted = Ref(false)
  @host.read_client_held_preparation(
    original.reference.original,
    original.intent,
    original.revision,
    cid,
    (namespace_name, key, max_body_bytes) => {
      self.read_bounded_journal_point(
        { key: { namespace_name, key, }, max_body_bytes, },
        reads,
      )
    },
    NativeClientRunJournalIssue::CustodyLost,
    (bytes, nodes, depth) => {
      guard prepare is Some(reserve) else { return reads is None }
      guard journal_row_construction_working(bytes, nodes, depth)
        is Some((retained, peak, raw)) &&
        reserve(retained, peak, raw) is Ok(_) else {
        exhausted.val = true
        return false
      }
      true
    },
    namespace_id~,
    admission~,
  ).map_err(issue => if exhausted.val { CapacityExceeded } else { issue })
}

///|
pub fn NativeClientSubmittedIntentRecord::held_request(
  self : Self,
  durability~ : @host.ClientJournalDurability = Durable,
) -> Json? {
  guard self.preparation_checkpoint is Some(record) &&
    self.preparation_checkpoint_cid == Some(record.artifact.checkpoint_cid) &&
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) else {
    return None
  }
  // The public held outcome is correlated by nonce. Only the scoped Journal
  // and Checkpoint use the derived request CID.
  record.held_request(
    at,
    self.cancelled_before_admission,
    lookup_id=self.reference.original.nonce,
    durability~,
  )
}

///|
fn NativeClientRunJournal::read_preparation_original_locked(
  self : Self,
  namespace_id : String,
  scope : String,
  checkpoint_id : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[@host.ClientPreparationOriginal?, NativeClientRunJournalIssue] {
  let prepare = run_metadata_construction(self.database, reads)
  @host.read_client_preparation_original(
    namespace_id,
    scope,
    checkpoint_id,
    (table, key) => client_journal_read(self.database, table, key, reads~),
    NativeClientRunJournalIssue::CustodyLost,
    (bytes, nodes, depth) => {
      guard prepare is Some(reserve) else {
        return if reads is None { Ok(()) } else { Err(CapacityExceeded) }
      }
      guard journal_row_construction_working(bytes, nodes, depth)
        is Some((retained, peak, raw)) else {
        return Err(CapacityExceeded)
      }
      reserve(retained, peak, raw).map_err(_ => CapacityExceeded)
    },
    before_submission=submitted_decode_construction(self.database, reads),
  )
}
