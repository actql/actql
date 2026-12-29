///|
// Only this resume handle can reuse its last acknowledged prefix. The Run
// and its independent witness remain authoritative on every transaction.
priv struct NativeEffectLedgerTip {
  record : NativeClientRunRecord
  body : Bytes
  progress : @host.ClientEffectLedgerProgress
  version : (UInt32, Int64)
}

///|
// A resume owner lends only acknowledged evidence. The current Read still
// admits the Submission, Account and original SQLite rows independently.
priv struct NativeEffectApprovalHistory {
  journal : NativeClientRunJournal
  slot : Ref[NativeEffectLedgerTip?]
  locator : String?
}

///|
// A single transaction borrows the working index exclusively. Discarding
// this loan on any failure also discards every tentative in-memory append.
priv struct NativeEffectLedgerWrite {
  previous : NativeEffectLedgerTip?
  locator : String?
  mut original : @sqlite.NativeJournalValue?
  mut custody : @sqlite.NativeJournalValue?
  mut count : Int32
  mut progress : @host.ClientEffectLedgerProgress?
  mut staged : (NativeClientRunRecord, Bytes)?
}

///|
fn NativeClientJournalReadAccess::effect_version(
  self : Self,
) -> Result[(UInt32, Int64)?, NativeClientRunJournalIssue] {
  match (self.read_effect_data_version)() {
    Ok((raw, attempt)) if attempt >= 0L && attempt < 9223372036854775807L =>
      Ok(
        @host.client_journal_physical_data_version(raw).map(version => {
          (version, attempt)
        }),
      )
    Ok(_) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn[T] NativeClientRunJournal::with_effect_ledger_write(
  self : Self,
  slot : Ref[NativeEffectLedgerTip?],
  locator : String,
  operations : NativeClientJournalOperationAccess,
  work : (NativeEffectLedgerWrite) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeClientRunJournalIssue] {
  self.with_effect_ledger_transaction(slot, Some(locator), operations, work)
}

///|
/// A resume claim has no row of its own. Only a committed transaction can
/// return the verified prefix to this claim, including across preflight.
fn[T] NativeClientRunJournal::with_effect_ledger_transaction(
  self : Self,
  slot : Ref[NativeEffectLedgerTip?],
  locator : String?,
  operations : NativeClientJournalOperationAccess,
  work : (NativeEffectLedgerWrite) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeClientRunJournalIssue] {
  let write : NativeEffectLedgerWrite = {
    previous: slot.val,
    locator,
    original: None,
    custody: None,
    count: 0,
    progress: None,
    staged: None,
  }
  slot.val = None
  let mut confirmed = None
  let result = self.transaction_with_reads(
    () => {
      self.invalidate_operation_record()
      self.effect_ledger_operation = Some((slot, write.previous))
      defer {
        self.effect_ledger_operation = None
      }
      let value = match work(write) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if write.staged is Some((record, body)) &&
        write.progress is Some(progress) {
        match operations.reads.effect_version() {
          Ok(Some(version)) =>
            confirmed = Some({ record, body, progress, version, })
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
      }
      Ok(value)
    },
    reads=Some(operations.reads),
  )
  if result is Ok(_) {
    slot.val = confirmed
  }
  result
}

///|
// The same handle observes Effect mutations independently of acknowledged
// epoch advances. SQLite's data version still observes another connection,
// including a changed middle slot under an otherwise byte-identical Run.
// A miss goes through full admission.
fn NativeEffectLedgerWrite::reuse_prefix(
  self : Self,
  key : String,
  row : @sqlite.NativeJournalValue,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientRunRecord?, NativeClientRunJournalIssue] {
  self.original = Some(row)
  guard self.previous is Some(tip) && tip.matches_run(key, row) else {
    return Ok(None)
  }
  match reads.effect_version() {
    Ok(version) if version == Some(tip.version) => ()
    Ok(_) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  tip
  .confirm_heads(key, self.locator, reads)
  .map(matched => {
    if matched {
      self.progress = Some(tip.progress)
      Some(tip.record)
    } else {
      None
    }
  })
}

///|
fn NativeEffectLedgerTip::matches_run(
  self : Self,
  key : String,
  row : @sqlite.NativeJournalValue,
) -> Bool {
  self.record.revision == row.revision &&
  self.body == row.body &&
  @host.client_request_scope_cid(self.record.request) == key &&
  self.record.checkpoint is Some(_)
}

///|
// The latest row is also the global head. A row-specific operation
// additionally checks its own head when the two are different.
fn NativeEffectLedgerTip::confirm_heads(
  self : Self,
  key : String,
  locator : String?,
  reads : NativeClientJournalReadAccess,
) -> Result[Bool, NativeClientRunJournalIssue] {
  guard self.record.checkpoint is Some(checkpoint) else { return Ok(false) }
  let locator = match locator {
    Some(row) => row
    None => {
      guard checkpoint.effect_ledger.last() is Some(last) else {
        return Ok(false)
      }
      last.logical_item_locator_cid
    }
  }
  self.progress
  .confirm_heads(
    locator,
    previous => {
      read_native_client_effect_ledger_entry(
        reads.database,
        key,
        checkpoint.artifact.checkpoint_cid,
        previous,
        Some(reads),
      )
    },
    CustodyLost,
  )
  .map(_ => true)
}

///|
fn NativeClientRunJournal::read_approval_effect_prefix(
  self : Self,
  history : NativeEffectApprovalHistory,
  key : String,
  row : @sqlite.NativeJournalValue,
  reads : NativeClientJournalReadAccess?,
) -> Result[NativeClientRunRecord?, NativeClientRunJournalIssue] {
  guard self.transaction_active &&
    physical_equal(history.journal, self) &&
    reads is Some(access) &&
    physical_equal(access.database, self.database) else {
    return Ok(None)
  }
  // The Write takes the slot while it is active. Only its original owner
  // can observe the acknowledged prefix, never its tentative successor.
  let acknowledged = match self.effect_ledger_operation {
    Some((slot, previous)) if physical_equal(slot, history.slot) => previous
    Some(_) => None
    None => history.slot.val
  }
  guard acknowledged is Some(tip) &&
    tip.matches_run(key, row) &&
    access.effect_version() is Ok(Some(version)) &&
    version == tip.version else {
    return Ok(None)
  }
  match tip.confirm_heads(key, history.locator, access) {
    Ok(true) => ()
    Ok(false) | Err(CustodyLost) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  match
    confirm_effect_ledger_custody(
      self.database,
      tip.record,
      reads~,
      observed_progress=Some(tip.progress),
    ) {
    Ok(_) => Ok(Some(tip.record))
    Err(CustodyLost) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
// Fund a new index at cold admission and only its newly retained slots
// on an append. Parsed entry wires and the original Run are funded by
// their own readers. The detached array borrows those entry objects.
// Map/array growth includes the overlap between the old and new backing.
fn prepare_native_effect_ledger_progress(
  reserve : ((Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue])?,
  prior : Int32,
  entries : Int32,
  responses : Int32,
  opening~ : Bool = false,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard reserve is Some(before) else { return Ok(()) }
  let slots = entries.to_int64()
  let replies = responses.to_int64()
  let total = prior.to_int64() + slots
  let create = if opening { 1L } else { 0L }
  guard prior >= 0 &&
    entries >= 0 &&
    responses >= 0 &&
    @host.client_effect_history_work_fits(total) &&
    replies <= total &&
    @execution.preparation_layout_units(
      [
        // Progress, tip and their optional version and bundle fields.
        Records(create, headers=6L, references=18L, words=8L),
        ReferenceArrays(1L, arrays=create, items=slots),
        ScalarArrays(1L, arrays=create, items=slots),
        Maps(1L, maps=2L * create, entries=slots + replies),
        // The immutable metadata digest and its borrowed dispatch.
        Records(replies, headers=2L, references=2L, words=0L),
      ],
      [OwnedText(64L, copies=replies)],
    )
    is Some(layout) &&
    @execution.preparation_representation_cost(layout) is Some(retained) &&
    // A growth can move the complete existing backing in one allocation,
    // even when the retained increment is just a single item.
    @resources.managed_text_reference_placement(
      71L,
      reference_slots=Int64::max(18L, 4L * total),
    )
    is Some(raw) else {
    return Err(CapacityExceeded)
  }
  before(retained, retained, raw)
}
