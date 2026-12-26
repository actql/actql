///|
/// Keep the physical namespace separate from the key. SQLite's BINARY text
/// order is lexicographic on UTF-8 bytes, including unequal length keys.
#derive(Eq)
priv struct RowKey {
  namespace_name : String
  bytes : Bytes
}

///|
impl Compare for RowKey with fn compare(self, other) {
  let group = self.namespace_name.compare(other.namespace_name)
  if group == 0 {
    self.bytes.lexical_compare(other.bytes)
  } else {
    group
  }
}

///|
fn row_key(namespace_name : String, key : String) -> RowKey {
  { namespace_name, bytes: @utf8.encode(key), }
}

///|
fn State::range(
  self : State,
  namespace_name : String,
  after~ : String = "",
) -> Iter2[RowKey, @host.ClientJournalPhysicalRow] {
  self.rows.range(
    low=row_key(namespace_name, after),
    high=row_key(namespace_name + "\u0000", ""),
  )
}

///|
fn State::lookup(
  self : State,
  target : @host.ClientJournalPhysicalReadTarget,
  recovery~ : Bool = false,
) -> @host.ClientJournalPhysicalRow? {
  match target {
    ReadKey(key) => self.rows.get(row_key(key.namespace_name, key.key))
    ReadAfter(key) => {
      for k, row in self.range(key.namespace_name, after=key.key) {
        if k.namespace_name != key.namespace_name {
          break
        }
        if row.key == key.key {
          continue
        }
        if recovery &&
          key.namespace_name == "effect_result_payload_owner" &&
          row.revision == 1L &&
          row.body == b"retired" {
          continue
        }
        return Some(row)
      }
      None
    }
  }
}

///|
fn State::matches(
  self : State,
  original : @host.ClientJournalPhysicalExactRow,
) -> Bool {
  let row = original.row
  self.rows.get(row_key(original.namespace_name, row.key)) is Some(found) &&
  found.revision == row.revision &&
  found.body == row.body
}

///|
fn header(
  row : @host.ClientJournalPhysicalRow,
) -> @host.ClientJournalPhysicalHeader {
  {
    key: row.key,
    revision: row.revision,
    body_bytes: row.body.length().to_int64(),
  }
}

///|
fn Connection::read_row(
  self : Connection,
  target : @host.ClientJournalPhysicalReadTarget,
  limit : Int64,
  recovery : Bool,
) -> Result[@host.ClientJournalPhysicalRow?, @sqlite.NativeSqliteIssue] {
  self
  .read()
  .bind(state => {
    let original = state.lookup(target, recovery~)
    if original is Some(row) && row.body.length().to_int64() > limit {
      Err(BodyTooLarge)
    } else {
      Ok(original)
    }
  })
}

///|
fn Connection::exact_body(
  self : Connection,
  target : @host.ClientJournalPhysicalReadTarget,
  observed : @host.ClientJournalPhysicalHeader,
) -> Result[@host.ClientJournalPhysicalRow, @sqlite.NativeSqliteIssue] {
  self
  .read()
  .bind(state => {
    guard state.lookup(target) is Some(row) && header(row) == observed else {
      return Err(Collision)
    }
    Ok(row)
  })
}

///|
/// Observe the exact prefix in one snapshot. Only successful positions carry
/// key and body bytes. Never return a prefix after a short response envelope.
fn Connection::batch(
  self : Connection,
  request : @host.ClientJournalPhysicalBodyBatch,
) -> Result[
  @host.ClientJournalPhysicalBodyBatchResult[@sqlite.NativeSqliteIssue],
  @sqlite.NativeSqliteIssue,
] {
  guard request.max_response_bytes >= 0L &&
    request.targets.all(t => t.max_body_bytes >= 0L) else {
    return Err(InvalidLimit)
  }
  let state = match self.read() {
    Ok(state) => state
    Err(issue) => return Err(issue)
  }
  guard request.exact.all(original => state.matches(original)) else {
    return Ok(ExactRowsChanged)
  }
  let mut keys = 0L
  let mut bytes = 0L
  let mut count = 0
  for target in request.targets {
    count += 1
    let k = row_key(target.key.namespace_name, target.key.key)
    if state.rows.get(k) is Some(row) {
      let length = row.body.length().to_int64()
      if length > target.max_body_bytes {
        break
      }
      bytes += length
      keys += k.bytes.length().to_int64()
    }
  }
  guard @host.client_journal_physical_body_response_extent(count, keys, bytes)
    is Some(required) else {
    return Err(CapacityExceeded)
  }
  if required > request.max_response_bytes {
    return Ok(ResponseTooSmall(required))
  }
  Ok(
    BodyRows(
      FixedArray::makei(count, index => {
        let target = request.targets[index]
        let found = state.lookup(ReadKey(target.key))
        if found is Some(row) &&
          row.body.length().to_int64() > target.max_body_bytes {
          Err(BodyTooLarge)
        } else {
          Ok(found)
        }
      }),
    ),
  )
}

///|
fn State::change(
  self : State,
  mutation : @batch.RecordMutation,
  target : @host.ClientJournalPhysicalKey,
  body : Bytes,
  limit : Int64,
  exact? : @host.ClientJournalPhysicalExactReplacement,
) -> Result[(State, Int64), @sqlite.NativeSqliteIssue] {
  match mutation.admit(limit, body.length().to_int64()) {
    Err(MutationBodyTooLarge) => return Err(BodyTooLarge)
    Err(_) => return Err(Collision)
    Ok(_) => ()
  }
  let key = row_key(target.namespace_name, target.key)
  let prior = self.rows.get(key)
  let revision = match (mutation, prior) {
    (InsertRecord, None) => mutation.acknowledged_revision()
    (ReplaceRecord(expected), Some(row)) if row.revision == expected =>
      match exact {
        Some(change) if row.body == change.original.row.body &&
          change.revision > expected => change.revision
        Some(_) => return Err(Collision)
        None => mutation.acknowledged_revision()
      }
    (RemoveRecord(expected), Some(row)) if row.revision == expected &&
      row.body == body => mutation.acknowledged_revision()
    _ => return Err(Collision)
  }
  let next : @host.ClientJournalPhysicalRow? = if mutation is RemoveRecord(_) {
    None
  } else {
    Some({ key: target.key, revision, body, })
  }
  let indexed = match self.index_change(target, prior, next) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let rows = match next {
    None => indexed.rows.remove(key)
    Some(row) => indexed.rows.insert(key, row)
  }
  let size = (row : @host.ClientJournalPhysicalRow?) => {
    row.map(v => v.body.length().to_int64()).unwrap_or(0L)
  }
  Ok(
    (
      {
        ..indexed,
        rows,
        body_bytes: indexed.body_bytes - size(prior) + size(next),
      },
      revision,
    ),
  )
}

///|
fn Connection::mutate(
  self : Connection,
  mutation : @batch.RecordMutation,
  target : @host.ClientJournalPhysicalKey,
  body : Bytes,
  limit : Int64,
  exact? : @host.ClientJournalPhysicalExactReplacement,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  if self.transaction is None && exact is None && !(mutation is RemoveRecord(_)) {
    // The pinned Host can also issue a single implicit insert or CAS.
    if self.begin(true) is Err(issue) {
      return Err(issue)
    }
    let result = self.mutate(mutation, target, body, limit)
    if self.finish(result is Ok(_)) is Err(failure) {
      return Err(failure.cause)
    }
    return result
  }
  self
  .write()
  .bind(state => {
    state
    .change(mutation, target, body, limit, exact?)
    .map(pair => {
      self.transaction = Some(pair.0)
      pair.1
    })
  })
}
