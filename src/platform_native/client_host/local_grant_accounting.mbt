///|
const LOCAL_GRANT_ACCOUNTING : String = "client_local_grant_accounting"

///|
const LOCAL_GRANT_ACCOUNTING_TOTAL : String = "total"

///|
#derive(Eq)
priv struct NativeLocalGrantBalance {
  originals : Int64
  companions : Int64
  bytes : Int64
  scopes : Int64
  charged_bytes : Int64
}

///|
fn native_empty_grant_balance() -> NativeLocalGrantBalance {
  { originals: 0L, companions: 0L, bytes: 0L, scopes: 0L, charged_bytes: 0L, }
}

///|
priv struct NativeLocalGrantDebit {
  scope : String
  scoped : (Int64, NativeLocalGrantBalance)?
  total : (Int64, NativeLocalGrantBalance)
}

///|
fn local_grant_balance_packet(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  key : String,
  revision : Int64,
  balance : NativeLocalGrantBalance,
  reads : NativeClientJournalReadAccess?,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  local_adoption_record([
    ("version", "actql-native-local-grant-accounting/0.1"),
    ("key", key),
    ("revision", revision.to_string()),
    ("originals", balance.originals.to_string()),
    ("companions", balance.companions.to_string()),
    ("bytes", balance.bytes.to_string()),
    ("scopes", balance.scopes.to_string()),
    ("charged_bytes", balance.charged_bytes.to_string()),
  ]).bind(payload => {
    local_installation_packet_in_transaction(database, crypto, payload, reads~)
  })
}

///|
fn local_grant_accounting_balance(
  host : NativeLocalHostConnection,
  key : String,
  row : @sqlite.NativeJournalValue,
  reads : NativeClientJournalReadAccess?,
) -> Result[NativeLocalGrantBalance, NativeClientRunJournalIssue] {
  let body = match
    read_local_installation_authenticated_payload(host, row.body, reads~) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard local_adoption_fields(body, [
      "version", "key", "revision", "originals", "companions", "bytes", "scopes",
      "charged_bytes",
    ])
    is Ok(fields) &&
    fields[0] == "actql-native-local-grant-accounting/0.1" &&
    fields[1] == key &&
    fields[2] == row.revision.to_string() else {
    return Err(CustodyLost)
  }
  let values = try {
    let values : Array[Int64] = []
    for index in 3..<fields.length() {
      values.push(@string.parse_int64(fields[index]))
    }
    values
  } catch {
    _ => return Err(CustodyLost)
  }
  for index, value in values {
    if value < 0L || fields[index + 3] != value.to_string() {
      return Err(CustodyLost)
    }
  }
  let balance : NativeLocalGrantBalance = {
    originals: values[0],
    companions: values[1],
    bytes: values[2],
    scopes: values[3],
    charged_bytes: values[4],
  }
  let max_scopes = host.journal.max_records.to_int64()
  guard balance.originals <= max_scopes * 64L &&
    balance.companions <= balance.originals * 3L &&
    balance.scopes <= max_scopes &&
    balance.scopes <= balance.originals &&
    balance.charged_bytes <= max_scopes * NATIVE_GRANT_RESERVATION_MIN_BYTES &&
    balance.charged_bytes >= balance.bytes &&
    balance.charged_bytes >= balance.scopes * NATIVE_GRANT_RESERVATION_MIN_BYTES &&
    (balance.originals == 0L) == (balance == native_empty_grant_balance()) &&
    (
      key == LOCAL_GRANT_ACCOUNTING_TOTAL ||
      (
        balance.scopes == 1L &&
        balance.charged_bytes == native_grant_reservation_bytes(balance.bytes)
      )
    ) else {
    return Err(CustodyLost)
  }
  Ok(balance)
}

///|
fn NativeLocalHostConnection::verify_local_grant_balances(
  self : NativeLocalHostConnection,
  computed : Map[String, (Int32, Int32, Int64)],
  reserved_bytes : Int64,
  reads : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let mut cursor = ""
  let mut scopes = 0L
  let mut originals = 0L
  let mut companions = 0L
  let mut bytes = 0L
  let mut total = None
  while true {
    let row = match
      scan_client_journal_value(
        self.database,
        LOCAL_GRANT_ACCOUNTING,
        cursor,
        reads,
      ) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Physical(issue))
    }
    let balance = match
      local_grant_accounting_balance(
        self,
        row.key,
        { body: row.body, revision: row.revision, },
        reads,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if row.key == LOCAL_GRANT_ACCOUNTING_TOTAL {
      total = Some(balance)
    } else {
      guard computed.get(row.key) is Some((count, related, used)) &&
        balance.originals == count.to_int64() &&
        balance.companions == related.to_int64() &&
        balance.bytes == used else {
        return Err(CustodyLost)
      }
      scopes += 1L
      originals += balance.originals
      companions += balance.companions
      bytes += balance.bytes
    }
    cursor = row.key
  }
  guard scopes == computed.length().to_int64() &&
    total ==
    Some({
      originals,
      companions,
      bytes,
      scopes,
      charged_bytes: reserved_bytes,
    }) else {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
fn NativeLocalHostConnection::read_local_grant_balance(
  self : NativeLocalHostConnection,
  key : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[(Int64, NativeLocalGrantBalance)?, NativeClientRunJournalIssue] {
  match
    read_client_journal_value(self.database, LOCAL_GRANT_ACCOUNTING, key, reads) {
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
    Ok(row) =>
      local_grant_accounting_balance(self, key, row, reads).map(balance => {
        Some((row.revision, balance))
      })
  }
}

///|
/// Both a debit and a replay must see the same accounting and physical row.
fn NativeLocalHostConnection::read_scoped_local_grant_reservation(
  self : Self,
  scope : String,
  operations : NativeClientJournalOperationAccess,
) -> Result[(Int64, NativeLocalGrantBalance)?, NativeClientRunJournalIssue] {
  self
  .read_local_grant_balance(scope, Some(operations.reads))
  .bind(scoped => {
    match
      (
        scoped,
        read_client_journal_capacity(
          self.database,
          "client_local_grant_originals",
          scope,
          operations,
        ),
      ) {
      (None, Err(@sqlite.NotFound)) => Ok(None)
      (Some((_, balance)), Ok(value)) if value.reserved_bytes ==
        balance.charged_bytes &&
        value.reserved_objects == 1L => Ok(scoped)
      (_, Err(issue)) if !(issue is @sqlite.NotFound) => Err(Physical(issue))
      _ => Err(CustodyLost)
    }
  })
}

///|
fn NativeLocalHostConnection::read_local_grant_debit_locked(
  self : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  issued_count : Int32,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeLocalGrantDebit, NativeClientRunJournalIssue] {
  guard self.journal.transaction_active && !self.journal.fenced else {
    return Err(Fenced)
  }
  let reads = Some(operations.reads)
  let scope = local_original_grant_reservation_scope(original)
  let total = match
    self.read_local_grant_balance(LOCAL_GRANT_ACCOUNTING_TOTAL, reads) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard total.1.originals == issued_count.to_int64() else {
    return Err(CustodyLost)
  }
  match
    client_journal_capacity_usage(
      self.database,
      "client_local_grant_originals",
      operations,
    ) {
    Ok(value) if value.reserved_bytes == total.1.charged_bytes &&
      value.reserved_objects == total.1.scopes => ()
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  let scoped = match
    self.read_scoped_local_grant_reservation(scope, operations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if scoped is Some((_, balance)) {
    guard balance.originals <= total.1.originals &&
      balance.companions <= total.1.companions &&
      balance.bytes <= total.1.bytes else {
      return Err(CustodyLost)
    }
    let limit = self.journal.max_records.to_int64()
    match
      reserve_client_journal_capacity(
        self.database,
        "client_local_grant_originals",
        scope,
        balance.charged_bytes,
        1L,
        limit * NATIVE_GRANT_RESERVATION_MIN_BYTES,
        limit,
        operations,
      ) {
      Ok(false) => ()
      Ok(true) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok({ scope, scoped, total, })
}

///|
fn NativeLocalHostConnection::read_existing_local_grant_debit_locked(
  self : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  original_bytes : Int64,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeLocalGrantDebit, NativeClientRunJournalIssue] {
  let (issued, _) = match self.local_grant_issuance(Some(operations.reads)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let debit = match
    self.read_local_grant_debit_locked(original, issued, operations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard debit.scoped is Some((_, scope)) && scope.bytes >= original_bytes else {
    return Err(CustodyLost)
  }
  Ok(debit)
}

///|
// Grant preparation and signing results occupy the same physical reservation.
// Grow only its measured byte deficit in the caller's existing transaction.
fn NativeLocalHostConnection::grow_local_grant_debit_locked(
  self : Self,
  debit : NativeLocalGrantDebit,
  appended_bytes : Int64,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.journal.transaction_active && !self.journal.fenced else {
    return Err(Fenced)
  }
  let bytes = debit.scoped.map(entry => entry.1.bytes).unwrap_or(0L)
  guard @execution.checked_preparation_add_product(bytes, appended_bytes, 1L)
    is Some(next_bytes) else {
    return Err(CapacityExceeded)
  }
  let previous = native_grant_reservation_bytes(bytes)
  let needed = native_grant_reservation_bytes(next_bytes) - previous
  if needed == 0L {
    return Ok(())
  }
  let max_objects = self.journal.max_records.to_int64()
  match
    (operations.grow_capacity)(
      false,
      "client_local_grant_originals",
      debit.scope,
      { reserved_bytes: previous, reserved_objects: 1L, },
      needed,
      0L,
      max_objects * NATIVE_GRANT_RESERVATION_MIN_BYTES,
      max_objects,
    ) {
    Ok(_) => Ok(())
    Err(@sqlite.CapacityExceeded) => Err(CapacityExceeded)
    Err(@sqlite.Collision) => Err(CustodyLost)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn NativeLocalHostConnection::write_local_grant_balance_locked(
  self : NativeLocalHostConnection,
  key : String,
  previous : Int64?,
  next : NativeLocalGrantBalance,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let revision = previous.map(value => value + 1L).unwrap_or(0L)
  let packet = match
    local_grant_balance_packet(
      self.database,
      self.epoch.crypto,
      key,
      revision,
      next,
      Some(operations.reads),
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let written = match previous {
    None =>
      insert_client_journal_value(
        self.database,
        LOCAL_GRANT_ACCOUNTING,
        key,
        packet,
        operations,
      )
    Some(value) =>
      compare_exchange_client_journal_value(
        self.database,
        LOCAL_GRANT_ACCOUNTING,
        key,
        value,
        packet,
        operations,
      )
  }
  match written {
    Ok(value) if value == revision => Ok(())
    Ok(_) => Err(CustodyLost)
    Err(issue) => Err(Physical(issue))
  }
}

///|
// Both immutable writers supply the physical packet extents for this original.
// The successor commits with the grant or signing outcome in the caller's Write.
fn NativeLocalHostConnection::commit_local_grant_debit_locked(
  self : NativeLocalHostConnection,
  debit : NativeLocalGrantDebit,
  originals : Int64,
  companions : Int64,
  bytes : Int64,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.journal.transaction_active && !self.journal.fenced else {
    return Err(Fenced)
  }
  let scoped = debit.scoped
    .map(value => value.1)
    .unwrap_or(native_empty_grant_balance())
  let (total_revision, total) = debit.total
  let next_bytes = scoped.bytes + bytes
  let charge = native_grant_reservation_bytes(next_bytes)
  let scope_capacity = self.journal.max_records.to_int64()
  let next_total : NativeLocalGrantBalance = {
    originals: total.originals + originals,
    companions: total.companions + companions,
    bytes: total.bytes + bytes,
    scopes: total.scopes - scoped.scopes + 1L,
    charged_bytes: total.charged_bytes - scoped.charged_bytes + charge,
  }
  guard next_total.scopes <= scope_capacity &&
    next_total.charged_bytes <=
    scope_capacity * NATIVE_GRANT_RESERVATION_MIN_BYTES else {
    return Err(CapacityExceeded)
  }
  let next_scope : NativeLocalGrantBalance = {
    originals: scoped.originals + originals,
    companions: scoped.companions + companions,
    bytes: next_bytes,
    scopes: 1L,
    charged_bytes: charge,
  }
  self
  .write_local_grant_balance_locked(
    debit.scope,
    debit.scoped.map(value => value.0),
    next_scope,
    operations,
  )
  .bind(_ => {
    self.write_local_grant_balance_locked(
      LOCAL_GRANT_ACCOUNTING_TOTAL,
      Some(total_revision),
      next_total,
      operations,
    )
  })
}
