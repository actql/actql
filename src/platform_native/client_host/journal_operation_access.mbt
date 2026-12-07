///|
// Private routing of an already authorized operation on the same Journal.
// This retains the existing transaction and physical Database, not another
// Journal, permission, initialization route or acknowledgement.
priv struct NativeClientJournalOperationAccess {
  reads : NativeClientJournalReadAccess
  publication_route : @publication_store.NativePublicationStoreRoute
  lookup_claim : (String, String) -> Result[Int64?, @sqlite.NativeSqliteIssue]
  before_construction : ((Int32, Int32, Int32) -> Result[
    Unit,
    @host.ClientJournalEncodingIssue,
  ])?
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
fn NativeClientJournalOperationAccess::standalone(
  database : @sqlite.Database,
) -> NativeClientJournalOperationAccess {
  {
    reads: {
      before_metadata_construction: None,
      database,
      before_submitted_decode: None,
      before_run_decode: None,
      run_definition_schema: () => database.client_run_definition_schema(),
      run_definition_key: cid => database.client_run_definition_key(cid),
      read_evidence_schema: () => database.client_read_evidence_schema(),
      fenced: () => database.transaction_fenced(),
      fence: () => database.fence_transactions(),
      schema: () => submission_name_schema_ffi(database),
      _observed_census: () => submission_name_census_ffi(database),
      transaction: operation => operation.observe(database),
      read: (table, key) => database.read(table, key),
      read_bounded: (table, key, size) => {
        database.read_with_body_limit(table, key, size)
      },
      observe_scan_body_extent: (table, key) => {
        database.observe_scan_body_extent(table, key)
      },
      scan: (table, key) => database.scan_after(table, key),
    },
    publication_route: EnterPublicationStore,
    lookup_claim: (table, key) => database.lookup_claim_ordinal(table, key),
    before_construction: None,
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
fn NativeClientJournalOperationAccess::for_database(
  database : @sqlite.Database,
  entered : NativeClientJournalOperationAccess?,
) -> NativeClientJournalOperationAccess {
  match entered {
    Some(access) => access
    None => NativeClientJournalOperationAccess::standalone(database)
  }
}

///|
// Replace only the exact previous metadata reservation in the caller's
// transaction. Both counters grow; no physical holding, Model attempt or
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
  let next_bytes = @arithmetic.checked_bounded_capacity_growth(
    previous.reserved_bytes,
    bytes,
    max_bytes,
  )
  let next_objects = @arithmetic.checked_bounded_capacity_growth(
    previous.reserved_objects,
    objects,
    max_objects,
  )
  if next_bytes < 0L || next_objects < 0L {
    return Err(@sqlite.CapacityExceeded)
  }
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
  access : NativeClientJournalOperationAccess?,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  match access {
    None =>
      database.grow_key_capacity_in_transaction(
        table_name, key, previous, bytes, objects, max_bytes, max_objects,
      )
    Some(original) if physical_equal(database, original.reads.database) =>
      (original.grow_capacity)(
        true, table_name, key, previous, bytes, objects, max_bytes, max_objects,
      )
    _ => Err(@sqlite.Collision)
  }
}

///|
fn install_journal_run_definition_schema(
  database : @sqlite.Database,
  max_inspect_rows : Int64,
  access : NativeClientJournalOperationAccess?,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.install_client_run_definition_schema(max_inspect_rows)
    Some(original) if physical_equal(database, original.reads.database) =>
      (original.install_run_definition_schema)(max_inspect_rows)
    _ => Err(@sqlite.Collision)
  }
}

///|
fn client_journal_capacity_usage(
  database : @sqlite.Database,
  table_name : String,
  access : NativeClientJournalOperationAccess?,
) -> Result[@sqlite.NativeCapacityUsage, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.capacity_usage(table_name)
    Some(original) => {
      if !physical_equal(database, original.reads.database) {
        return Err(@sqlite.Collision)
      }
      (original.capacity_usage)(table_name)
    }
  }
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
  access : NativeClientJournalOperationAccess?,
) -> Result[Bool, @sqlite.NativeSqliteIssue] {
  match access {
    None =>
      database.reserve_capacity_in_transaction(
        table_name, key, bytes, objects, max_bytes, max_objects,
      )
    Some(original) => {
      if !physical_equal(database, original.reads.database) {
        return Err(@sqlite.Collision)
      }
      (original.reserve_capacity)(
        table_name, key, bytes, objects, max_bytes, max_objects,
      )
    }
  }
}

///|
fn compare_exchange_client_journal_value(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
  access : NativeClientJournalOperationAccess?,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.compare_exchange(table_name, key, revision, body)
    Some(original) => {
      if !physical_equal(database, original.reads.database) {
        return Err(@sqlite.Collision)
      }
      (original.compare_exchange)(table_name, key, revision, body)
    }
  }
}

///|
fn insert_client_journal_value(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  body : Bytes,
  access : NativeClientJournalOperationAccess?,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.insert(table_name, key, body)
    Some(original) => {
      if !physical_equal(database, original.reads.database) {
        return Err(@sqlite.Collision)
      }
      (original.insert)(table_name, key, body)
    }
  }
}

///|
fn apply_client_journal_mutation(
  database : @sqlite.Database,
  mutation : @host.ClientJournalPhysicalMutation,
  access : NativeClientJournalOperationAccess?,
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
  access : NativeClientJournalOperationAccess?,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.remove_exact(table_name, key, revision, body)
    Some(original) => {
      if !physical_equal(database, original.reads.database) {
        return Err(@sqlite.Collision)
      }
      (original.remove_exact)(table_name, key, revision, body)
    }
  }
}

///|
// Read the existing exact reservation through the same physical SQL route.
// Absence cannot create, reserve, release or acknowledge another holding.
fn read_client_journal_capacity(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  access : NativeClientJournalOperationAccess?,
) -> Result[@sqlite.NativeCapacityUsage, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.read_capacity(table_name, key)
    Some(original) if physical_equal(database, original.reads.database) =>
      (original.read_capacity)(table_name, key)
    _ => Err(@sqlite.Collision)
  }
}

///|
fn install_journal_read_evidence_schema(
  database : @sqlite.Database,
  max_inspect_rows : Int64,
  access : NativeClientJournalOperationAccess?,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.install_client_read_evidence_schema(max_inspect_rows)
    Some(original) if physical_equal(database, original.reads.database) =>
      (original.install_read_evidence_schema)(max_inspect_rows)
    _ => Err(@sqlite.Collision)
  }
}

///|
fn read_client_journal_evidence_usage(
  database : @sqlite.Database,
  request_wire : String,
  max_entries : Int64,
  max_bytes : Int64,
  access : NativeClientJournalOperationAccess?,
) -> Result[(Int64, Int64), @sqlite.NativeSqliteIssue] {
  match access {
    None =>
      database.client_read_evidence_usage(request_wire, max_entries, max_bytes)
    Some(original) if physical_equal(database, original.reads.database) =>
      (original.read_evidence_usage)(request_wire, max_entries, max_bytes)
    _ => Err(@sqlite.Collision)
  }
}

///|
// The same entered Read pays every emission of its original submitted row,
// including admission and saved-state CAS. Without an operation, keep the
// legacy finite codec; a foreign Database cannot lend this reservation.
fn submitted_encode_construction(
  database : @sqlite.Database,
  access : NativeClientJournalOperationAccess?,
) -> ((Int32, Int32, Int32) -> Result[Unit, @host.ClientJournalEncodingIssue])? {
  access.bind(original => {
    if physical_equal(database, original.reads.database) {
      original.before_construction
    } else {
      Some((_, _, _) => Err(@host.ClientJournalEncodingIssue::Encoding))
    }
  })
}

///|
fn local_publication_store_route(
  operations : NativeClientJournalOperationAccess?,
) -> @publication_store.NativePublicationStoreRoute {
  match operations {
    Some(access) => access.publication_route
    None => EnterPublicationStore
  }
}
