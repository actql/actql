///|
fn PinnedJournal::observe_header(
  self : PinnedJournal,
  target : @host.ClientJournalPhysicalReadTarget,
) -> Result[@host.ClientJournalPhysicalHeader, NativeSqliteIssue] {
  (self.connection.observe_header)(target).bind(header => {
    match header {
      Some(value) => Ok(value)
      None => Err(NotFound)
    }
  })
}

///|
fn PinnedJournal::observe_scan_header(
  self : PinnedJournal,
  scope : String,
  after_key : String,
) -> Result[@host.ClientJournalPhysicalHeader, NativeSqliteIssue] {
  guard valid_name(@utf8.encode(scope)) &&
    @utf8.encode(after_key).length() <= 512 else {
    return Err(InvalidName)
  }
  self.observe_header(
    @host.ReadAfter({ namespace_name: scope, key: after_key, }),
  )
}

///|
fn PinnedJournal::read_body(
  self : PinnedJournal,
  target : @host.ClientJournalPhysicalReadTarget,
  limit : Int64?,
) -> Result[@host.ClientJournalPhysicalRow, NativeSqliteIssue] {
  let maximum = self.max_body_bytes.min(limit.unwrap_or(self.max_body_bytes))
  (self.connection.read_row)(target, maximum, limit is None).bind(observed => {
    match observed {
      Some(row) => Ok(row)
      None => Err(NotFound)
    }
  })
}

///|
fn PinnedJournal::read_original(
  self : PinnedJournal,
  target : @host.ClientJournalPhysicalReadTarget,
  original : @host.ClientJournalPhysicalHeader,
) -> Result[@host.ClientJournalPhysicalRow, NativeSqliteIssue] {
  (self.connection.read_exact_body)(target, original)
}

///|
fn Database::read_point(
  self : Database,
  scope : String,
  key : String,
  read : @batch.PointRead,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    return journal
      .observe_header(@host.ReadKey({ namespace_name: scope, key, }))
      .map(header => {
        revision: header.revision,
        body_bytes: header.body_bytes,
      })
  }
  self.legacy_read_point(scope, key, read)
}

///|
fn Database::read_point_value(
  self : Database,
  scope : String,
  key : String,
  read : @batch.PointRead,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    let target = @host.ReadKey({ namespace_name: scope, key, })
    let observed = match read {
      @batch.PointBody(limit) => journal.read_body(target, limit)
      @batch.PointOriginal(revision, body_bytes) =>
        journal.read_original(target, { key, revision, body_bytes, })
      _ => Err(Physical("journal copy requires a body selection"))
    }
    return observed.map(row => { revision: row.revision, body: row.body, })
  }
  self.legacy_read_point_value(scope, key, read)
}

///|
pub fn Database::read(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.read_point_value(scope, key, @batch.PointBody(None))
  })
}

///|
/// Observe a row's revision and length within the original database ceiling.
pub fn Database::read_header(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.read_point(scope, key, @batch.PointHeader)
  })
}

///|
/// Apply the caller's ceiling before the copies. The database's own ceiling
/// still applies, and the caller remains responsible for SQLite's backing.
pub fn Database::read_with_body_limit(
  self : Database,
  scope : String,
  key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    guard max_body_bytes >= 0L else { return Err(InvalidLimit) }
    self.read_point_value(scope, key, @batch.PointBody(Some(max_body_bytes)))
  })
}

///|
/// Observe the next copy's required extent without copying its body. The
/// observation supplies neither backing nor authority.
pub fn Database::observe_body_extent(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.read_point(scope, key, @batch.PointExtent)
  })
}

///|
/// The copied row must still match the observed revision, storage type and
/// extent. Its caller owns both copies and the original SQLite backing.
pub fn Database::read_exact_body_extent(
  self : Database,
  scope : String,
  key : String,
  original : NativeJournalHeader,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  guard original.revision >= 0L &&
    original.body_bytes >= 0L &&
    original.body_bytes <= 2147483647L else {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(true, () => {
    self.read_point_value(
      scope,
      key,
      @batch.PointOriginal(original.revision, original.body_bytes),
    )
  })
}

///|
fn Database::scan_record(
  self : Database,
  scope : String,
  after_key : String,
  expected_key : String?,
  scan : @batch.Scan,
) -> Result[(String, NativeJournalHeader), NativeSqliteIssue] {
  if self is Pinned(journal) {
    let original = journal.observe_scan_header(scope, after_key)
    return original.map(header => {
      (
        header.key,
        { revision: header.revision, body_bytes: header.body_bytes, },
      )
    })
  }
  self.legacy_scan_record(scope, after_key, expected_key, scan)
}

///|
fn Database::scan_entry(
  self : Database,
  scope : String,
  after_key : String,
  expected_key : String?,
  scan : @batch.Scan,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) &&
      @utf8.encode(after_key).length() <= 512 else {
      return Err(InvalidName)
    }
    let target = @host.ReadAfter({ namespace_name: scope, key: after_key, })
    let observed = match scan {
      @batch.Read(limit) => journal.read_body(target, limit)
      @batch.CopyOriginal(revision, body_bytes) =>
        match expected_key {
          Some(key) if valid_name(@utf8.encode(key)) =>
            journal.read_original(target, { key, revision, body_bytes, })
          _ => Err(InvalidName)
        }
      @batch.Observe => Err(Physical("scanned copy requires a body selection"))
    }
    return observed.map(row => {
      key: row.key,
      revision: row.revision,
      body: row.body,
    })
  }
  self.legacy_scan_entry(scope, after_key, expected_key, scan)
}

///|
/// Returns the next record in binary key order. An empty cursor starts at
/// the first record and a refused row never advances the cursor.
pub fn Database::scan_after(
  self : Database,
  scope : String,
  after_key : String,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.scan_entry(scope, after_key, None, @batch.Read(None))
  })
}

///|
/// An exhausted journal is distinct from an unreadable record.
pub fn Database::next_journal_entry(
  self : Database,
  scope : String,
  after_key : String,
) -> Result[NativeJournalEntry?, NativeSqliteIssue] {
  match self.scan_after(scope, after_key) {
    Ok(entry) => Ok(Some(entry))
    Err(NotFound) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
/// Apply an additional ceiling before either readback copy. This neither
/// reserves backing nor authorizes access to the original.
pub fn Database::scan_after_with_body_limit(
  self : Database,
  scope : String,
  after_key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    guard max_body_bytes >= 0L else { return Err(InvalidLimit) }
    self.scan_entry(scope, after_key, None, @batch.Read(Some(max_body_bytes)))
  })
}

///|
/// Observe only the next key and row extent, without copying its body.
pub fn Database::observe_scan_body_extent(
  self : Database,
  scope : String,
  after_key : String,
) -> Result[(String, NativeJournalHeader), NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.scan_record(scope, after_key, None, @batch.Observe)
  })
}

///|
/// The original Read must fund both body copies before use. Revalidate the
/// ordered first row rather than reading the previously observed key directly.
pub fn Database::scan_exact_body_extent(
  self : Database,
  scope : String,
  after_key : String,
  expected_key : String,
  original : NativeJournalHeader,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  guard original.revision >= 0L &&
    original.body_bytes >= 0L &&
    original.body_bytes <= 2147483647L else {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(true, () => {
    self.scan_entry(
      scope,
      after_key,
      Some(expected_key),
      @batch.CopyOriginal(original.revision, original.body_bytes),
    )
  })
}

///|
/// Match the original rows without returning their stored bodies.
pub fn Database::match_original_journal_rows(
  self : Database,
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Result[Bool, NativeSqliteIssue] {
  guard guards.length() <= @batch.BATCH_SLOTS else { return Err(InvalidLimit) }
  for item in guards {
    guard valid_name(@utf8.encode(item.namespace_name)) &&
      valid_name(@utf8.encode(item.row.key)) else {
      return Err(InvalidName)
    }
  }
  if self is Pinned(journal) {
    return (journal.connection.match_exact_rows)(guards)
  }
  self.legacy_match_original_journal_rows(guards)
}

///|
/// Execute one ordered, physically scoped SQLite SELECT. Selection, input
/// funding and response geometry are supplied by the caller. SQLite's actual
/// finalizer and scope return must both succeed before a result is usable.
pub fn Database::read_original_journal_batch(
  self : Database,
  targets : Array[NativeJournalBatchTarget],
  guards : Array[NativeJournalBatchGuard],
  maximum : Int64,
  base_bytes : Int64,
  slot_bytes : Int64,
) -> Result[NativeJournalBatchResult, NativeSqliteIssue] {
  if targets.length() > @batch.BATCH_SLOTS ||
    guards.length() > @batch.BATCH_SLOTS ||
    maximum < 0L ||
    base_bytes < 0L ||
    base_bytes > 2147483647L ||
    slot_bytes < 0L ||
    slot_bytes > 2147483647L {
    return Err(InvalidLimit)
  }
  if self is Pinned(journal) {
    for target in targets {
      guard valid_name(@utf8.encode(target.namespace_name)) &&
        valid_name(@utf8.encode(target.key)) else {
        return Err(InvalidName)
      }
    }
    for guard_row in guards {
      guard valid_name(@utf8.encode(guard_row.namespace_name)) &&
        valid_name(@utf8.encode(guard_row.key)) else {
        return Err(InvalidName)
      }
    }
    let exact : FixedArray[@host.ClientJournalPhysicalExactRow] = FixedArray::makei(
      guards.length(),
      index => {
        let { namespace_name, key, revision, body, } = guards[index]
        { namespace_name, row: { key, revision, body, }, }
      },
    )
    let selected : FixedArray[@host.ClientJournalPhysicalBodyTarget] = FixedArray::makei(
      targets.length(),
      index => {
        let { namespace_name, key, max_body_bytes, } = targets[index]
        { key: { namespace_name, key, }, max_body_bytes, }
      },
    )
    return (journal.connection.read_body_batch)({
      exact,
      targets: selected,
      max_response_bytes: maximum,
    }).bind(result => {
      match result {
        @host.BodyRows(rows) =>
          Ok(
            NativeJournalBatchRows(
              Array::makei(rows.length(), index => {
                let row = rows[index]
                row.map(value => {
                  value.map(item => {
                    revision: item.revision,
                    body: item.body,
                  })
                })
              }),
            ),
          )
        @host.ResponseTooSmall(required) =>
          Ok(NativeJournalBatchResponseTooSmall(required))
        @host.ExactRowsChanged => Ok(NativeJournalBatchExactRowsChanged)
        @host.BodyWindowUnfunded => Err(BodyTooLarge)
      }
    })
  }
  self.legacy_read_original_journal_batch(
    targets, guards, maximum, base_bytes, slot_bytes,
  )
}
