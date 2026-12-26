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
// A single transaction borrows the working index exclusively. Discarding
// this loan on any failure also discards every tentative in-memory append.
priv struct NativeEffectLedgerWrite {
  previous : NativeEffectLedgerTip?
  locator : String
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
  match (self.read_data_version)() {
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
// A shared connection's mutation counter covers same-handle writes. SQLite's
// data version covers another connection, including a changed middle slot
// under an otherwise byte-identical Run. A miss goes through full admission.
fn NativeEffectLedgerWrite::reuse_prefix(
  self : Self,
  key : String,
  row : @sqlite.NativeJournalValue,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientRunRecord?, NativeClientRunJournalIssue] {
  self.original = Some(row)
  guard self.previous is Some(tip) &&
    tip.record.revision == row.revision &&
    tip.body == row.body &&
    @host.client_request_scope_cid(tip.record.request) == key &&
    tip.record.checkpoint is Some(checkpoint) else {
    return Ok(None)
  }
  match reads.effect_version() {
    Ok(version) if version == Some(tip.version) => ()
    Ok(_) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  match
    tip.progress.confirm_heads(
      self.locator,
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
    ) {
    Ok(_) => {
      self.progress = Some(tip.progress)
      Ok(Some(tip.record))
    }
    Err(issue) => Err(issue)
  }
}
