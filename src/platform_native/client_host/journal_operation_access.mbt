///|
priv enum NativeJournalConstruction {
  StandaloneConstruction
  OriginalConstruction(
    (Int32, Int32, Int32) -> Result[Unit, @host.ClientJournalEncodingIssue],
  )
}

///|
// Private routing of an already authorized operation on the same Journal.
// This retains the existing transaction and physical Database, not another
// Journal, permission, initialization route or acknowledgement.
priv struct NativeClientJournalOperationAccess {
  reads : NativeClientJournalReadAccess
  queries : NativeLocalJournalReadQueries?
  publication_read : @publication_store.NativePublicationReadEntry
  terminal_source_owner : (NativeTerminalSourceOwner, @sqlite.NativeStoreWrite?)?
  lookup_claim : (String, String) -> Result[Int64?, @sqlite.NativeSqliteIssue]
  construction : NativeJournalConstruction
  apply_read_evidence_charge : (@host.ClientPublicationReadEvidenceReservation) -> Result[
    Unit,
    @sqlite.NativeSqliteIssue,
  ]
  read_evidence_usage : (String, Int64, Int64) -> Result[
    (Int64, Int64),
    @sqlite.NativeSqliteIssue,
  ]
  install_run_definition_schema : (Int64) -> Result[
    Unit,
    @sqlite.NativeSqliteIssue,
  ]
  install_read_evidence_schema : (Int64) -> Result[
    Unit,
    @sqlite.NativeSqliteIssue,
  ]
  insert : (String, String, Bytes) -> Result[Int64, @sqlite.NativeSqliteIssue]
  matches_row : (String, @host.ClientJournalPhysicalRow) -> Result[
    Bool,
    @sqlite.NativeSqliteIssue,
  ]
  compare_exchange : (String, String, Int64, Bytes) -> Result[
    Int64,
    @sqlite.NativeSqliteIssue,
  ]
  remove_exact : (String, String, Int64, Bytes) -> Result[
    Unit,
    @sqlite.NativeSqliteIssue,
  ]
  capacity_usage : (String) -> Result[
    @sqlite.NativeCapacityUsage,
    @sqlite.NativeSqliteIssue,
  ]
  read_capacity : (String, String) -> Result[
    @sqlite.NativeCapacityUsage,
    @sqlite.NativeSqliteIssue,
  ]
  reserve_capacity : (String, String, Int64, Int64, Int64, Int64) -> Result[
    Bool,
    @sqlite.NativeSqliteIssue,
  ]
  grow_capacity : (
    Bool,
    String,
    String,
    @sqlite.NativeCapacityUsage,
    Int64,
    Int64,
    Int64,
    Int64,
  ) -> Result[Unit, @sqlite.NativeSqliteIssue]
}

///|
fn standalone_journal_access(
  database : @sqlite.Database,
) -> NativeClientJournalOperationAccess {
  {
    queries: None,
    reads: {
      before_metadata_construction: None,
      try_metadata_construction: None,
      database,
      before_submitted_decode: None,
      run_read_ownership: Standalone,
      before_run_decode: None,
      run_definition_schema: () => database.client_run_definition_schema(),
      run_definition_key: cid => database.client_run_definition_key(cid),
      read_evidence_schema: () => database.client_read_evidence_schema(),
      fenced: () => database.transaction_fenced(),
      fence: () => database.fence_transactions(),
      schema: () => database.submitted_name_schema(),
      read_effect_data_version: () => database.read_effect_data_version(),
      _observed_census: () => database.submitted_name_census(),
      transaction: operation => operation.observe(database),
      read: (table, key) => database.read(table, key),
      read_bounded: (table, key, size) => {
        database.read_with_body_limit(table, key, size)
      },
      match_run_row: None,
      observe_scan_body_extent: (table, key) => {
        database.observe_scan_body_extent(table, key)
      },
      scan: (table, key) => database.scan_after(table, key),
    },
    publication_read: @publication_store.standalone_publication_read_entry(),
    terminal_source_owner: None,
    matches_row: (table, row) => {
      match database.read(table, row.key) {
        Ok(current) =>
          Ok(current.revision == row.revision && current.body == row.body)
        Err(@sqlite.NotFound) => Ok(false)
        Err(issue) => Err(issue)
      }
    },
    lookup_claim: (table, key) => database.lookup_claim_ordinal(table, key),
    construction: StandaloneConstruction,
    apply_read_evidence_charge: plan => {
      database.apply_read_evidence_charge(plan)
    },
    read_evidence_usage: (wire, rows, bytes) => {
      database.client_read_evidence_usage(wire, rows, bytes)
    },
    install_run_definition_schema: rows => {
      database.install_client_run_definition_schema(rows)
    },
    install_read_evidence_schema: rows => {
      database.install_client_read_evidence_schema(rows)
    },
    insert: (table, key, body) => database.insert(table, key, body),
    compare_exchange: (table, key, version, body) => {
      database.compare_exchange(table, key, version, body)
    },
    remove_exact: (table, key, version, body) => {
      database.remove_exact(table, key, version, body)
    },
    capacity_usage: table => database.capacity_usage(table),
    read_capacity: (table, key) => database.read_capacity(table, key),
    reserve_capacity: (table, key, bytes, objects, max_bytes, max_objects) => {
      database.reserve_capacity_in_transaction(
        table, key, bytes, objects, max_bytes, max_objects,
      )
    },
    grow_capacity: (
      key_scoped,
      table,
      key,
      previous,
      bytes,
      objects,
      max_bytes,
      max_objects,
    ) => {
      if key_scoped {
        database.grow_key_capacity_in_transaction(
          table, key, previous, bytes, objects, max_bytes, max_objects,
        )
      } else {
        grow_journal_capacity_in_transaction(
          database, table, key, previous, bytes, objects, max_bytes, max_objects,
        )
      }
    },
  }
}

///|
// Replace only the exact previous metadata reservation in the caller's
// transaction. Bytes may grow on the same object; no physical holding, Model attempt or
// consumed work is released. The caller must roll back the entire transaction
// on failure and retain its original Unknown if that rollback is unobserved.
fn grow_journal_capacity_in_transaction(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  previous : @sqlite.NativeCapacityUsage,
  bytes : Int64,
  objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  if database.grow_pinned_capacity(
      @host.SharedNamespace,
      { namespace_name: table_name, key, },
      {
        reserved_bytes: previous.reserved_bytes,
        reserved_objects: previous.reserved_objects,
      },
      { reserved_bytes: bytes, reserved_objects: objects, },
      { reserved_bytes: max_bytes, reserved_objects: max_objects, },
    )
    is Some(result) {
    return result
  }
  let original = (previous.reserved_bytes, previous.reserved_objects)
  guard bytes > 0L &&
    @arithmetic.journal_reservation_fits(
      original,
      (bytes, objects),
      (max_bytes, max_objects),
    ) else {
    return Err(@sqlite.CapacityExceeded)
  }
  let next_bytes = original.0 + bytes
  let next_objects = original.1 + objects
  if previous.reserved_bytes != 0L || previous.reserved_objects != 0L {
    match
      database.release_capacity_in_transaction(
        table_name,
        key,
        previous.reserved_bytes,
        previous.reserved_objects,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(@sqlite.Collision)
      Err(issue) => return Err(issue)
    }
  }
  match
    database.reserve_capacity_in_transaction(
      table_name, key, next_bytes, next_objects, max_bytes, max_objects,
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(@sqlite.Collision)
    Err(issue) => Err(issue)
  }
}

///|
// Per-Run Model invocation or keyed batch-plan accounting, retained for the
// same history lifetime. This does not release physical memory or grant work.
fn grow_client_journal_key_capacity(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  previous : @sqlite.NativeCapacityUsage,
  bytes : Int64,
  objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
  access : NativeClientJournalOperationAccess,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.grow_capacity)(
    true, table_name, key, previous, bytes, objects, max_bytes, max_objects,
  )
}

///|
fn install_journal_run_definition_schema(
  database : @sqlite.Database,
  max_inspect_rows : Int64,
  access : NativeClientJournalOperationAccess,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.install_run_definition_schema)(max_inspect_rows)
}

///|
fn client_journal_capacity_usage(
  database : @sqlite.Database,
  table_name : String,
  access : NativeClientJournalOperationAccess,
) -> Result[@sqlite.NativeCapacityUsage, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.capacity_usage)(table_name)
}

///|
// This performs only the existing same-transaction metadata reservation.
// Bounds and reservation rows do not issue physical backing or permission.
fn reserve_client_journal_capacity(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  bytes : Int64,
  objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
  access : NativeClientJournalOperationAccess,
) -> Result[Bool, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.reserve_capacity)(
    table_name, key, bytes, objects, max_bytes, max_objects,
  )
}

///|
fn compare_exchange_client_journal_value(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
  access : NativeClientJournalOperationAccess,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.compare_exchange)(table_name, key, revision, body)
}

///|
fn insert_client_journal_value(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  body : Bytes,
  access : NativeClientJournalOperationAccess,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.insert)(table_name, key, body)
}

///|
fn apply_client_journal_mutation(
  database : @sqlite.Database,
  mutation : @host.ClientJournalPhysicalMutation,
  access : NativeClientJournalOperationAccess,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  let { target: { namespace_name, key, }, expected_revision, body, } = mutation
  match expected_revision {
    None =>
      insert_client_journal_value(database, namespace_name, key, body, access)
    Some(revision) =>
      compare_exchange_client_journal_value(
        database, namespace_name, key, revision, body, access,
      )
  }
}

///|
fn remove_exact_client_journal_value(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
  access : NativeClientJournalOperationAccess,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.remove_exact)(table_name, key, revision, body)
}

///|
// Read the existing exact reservation through the same physical SQL route.
// Absence cannot create, reserve, release or acknowledge another holding.
fn read_client_journal_capacity(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  access : NativeClientJournalOperationAccess,
) -> Result[@sqlite.NativeCapacityUsage, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.read_capacity)(table_name, key)
}

///|
fn install_journal_read_evidence_schema(
  database : @sqlite.Database,
  max_inspect_rows : Int64,
  access : NativeClientJournalOperationAccess,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.install_read_evidence_schema)(max_inspect_rows)
}

///|
fn read_client_journal_evidence_usage(
  database : @sqlite.Database,
  request_wire : String,
  max_entries : Int64,
  max_bytes : Int64,
  access : NativeClientJournalOperationAccess,
) -> Result[(Int64, Int64), @sqlite.NativeSqliteIssue] {
  guard physical_equal(database, access.reads.database) else {
    return Err(@sqlite.Collision)
  }
  (access.read_evidence_usage)(request_wire, max_entries, max_bytes)
}

///|
// The same entered Read pays every emission of its original submitted row,
// including admission and saved-state CAS. Without an operation, keep the
// legacy finite codec; a foreign Database cannot lend this reservation.
fn submitted_encode_construction(
  database : @sqlite.Database,
  access : NativeClientJournalOperationAccess,
) -> ((Int32, Int32, Int32) -> Result[Unit, @host.ClientJournalEncodingIssue])? {
  if physical_equal(database, access.reads.database) {
    match access.construction {
      StandaloneConstruction => None
      OriginalConstruction(prepare) => Some(prepare)
    }
  } else {
    Some((_, _, _) => Err(@host.ClientJournalEncodingIssue::Encoding))
  }
}

///|
priv struct NativeJournalPublicationConfirmation {
  expected : @publication.CommittedPublicationConfirmation
  verify : (@host.ClientJournalPhysicalExactRow?) -> Result[
    Unit,
    @publication_store.NativePublicationStoreIssue,
  ]
}

///|
priv struct NativeClientBorrowedJournalWrite {
  rows : @sqlite.NativeStoreWrite
  mut publication_confirmation : Ref[NativeJournalPublicationConfirmation?]?
}

///|
// Kept by the physical owner. Ordinary operations receive only a Read entry;
// a borrower body receives its required Write directly.
priv enum NativeClientJournalLoan {
  IndependentJournalRead
  BorrowedJournalWrite(NativeClientBorrowedJournalWrite)
}

///|
fn NativeClientJournalLoan::read_entry(
  self : Self,
  database : @sqlite.Database,
) -> @publication_store.NativePublicationReadEntry {
  match self {
    IndependentJournalRead =>
      @publication_store.standalone_publication_read_entry()
    BorrowedJournalWrite(write) =>
      @publication_store.journal_publication_read_entry(
        database,
        write.rows.read_access(),
      )
  }
}
