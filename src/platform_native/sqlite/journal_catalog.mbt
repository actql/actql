///|
/// Only the legacy provider installs its extension in the existing bootstrap
/// Write. The fixed Journal installs its names with the combined catalog.
pub fn Database::install_legacy_submitted_name_schema(self : Database) -> Bool {
  match self {
    Legacy(database) if legacy_submission_name_install is Some(install) =>
      install(database)
    _ => false
  }
}

///|
/// Observe the original catalog's exact trigger definitions.
pub fn Database::submitted_name_schema(self : Database) -> Int32 {
  match self {
    Pinned(journal) =>
      (journal.connection.observe_schema)(@host.SubmittedNameSchema).unwrap_or(
        -1,
      )
    Legacy(database) if legacy_submission_name_schema is Some(observe) =>
      observe(database)
    _ => -1
  }
}

///|
/// Observe the actual original index count in the caller's bounded audit.
pub fn Database::submitted_name_census(self : Database) -> Int64 {
  match self {
    Pinned(journal) =>
      (journal.connection.submitted_name_census)().unwrap_or(-1L)
    Legacy(database) if legacy_submission_name_census is Some(observe) =>
      observe(database)
    _ => -1L
  }
}

///|
/// Install the generated catalog and zero ordinary usage row in the original
/// initial Write. The caller still owns installation seed rows and COMMIT.
pub fn Database::initialize_local_journal_catalog(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.catalog_initialize)()
  }
  self.legacy_initialize_local_journal_catalog()
}

///|
/// Observe the generated catalog and the actual ordinary reservation count in
/// the caller's original Read after its first SQLite data-version observation.
pub fn Database::read_local_journal_catalog(
  self : Database,
) -> Result[Int64, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.catalog_read)()
  }
  self.legacy_read_local_journal_catalog()
}

///|
/// Compare the complete singleton within the canonical catalog Read. The
/// known body stays borrowed and no retained body escapes from SQLite.
pub fn Database::match_local_journal_singleton(
  self : Database,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[Bool, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.match_exact_rows)([
      { namespace_name, row: { key, revision, body, }, },
    ])
  }
  self.legacy_match_local_journal_singleton(namespace_name, key, revision, body)
}

///|
/// Zero is absent and one is the exact supported physical index. Neither is
/// request admission, authority, available capacity or a transaction ACK.
pub fn Database::client_read_evidence_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_schema)(@host.ReadEvidenceSchema)
  }
  self.legacy_client_read_evidence_schema()
}

///|
/// Explicit caller-owned maintenance transaction only. The complete table
/// work bound is separate from supplied memory and typed Journal admission.
pub fn Database::install_client_read_evidence_schema(
  self : Database,
  max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(_) {
    return Err(Physical("the combined Journal indexes belong to its catalog"))
  }
  self.legacy_install_client_read_evidence_schema(max_inspect_rows)
}

///|
/// Bounded selected-request (entries, body bytes) in the same active caller
/// transaction. Copies no body and changes no reservation, row or transaction.
/// The coordinator admits the exact physical schema once at the relevant
/// operation entry; no intervening external callback or schema change is valid.
/// The exact request wire comes from its existing identity Owner; this lookup
/// does not authenticate it or infer a fresh holding from a missing index.
pub fn Database::client_read_evidence_usage(
  self : Database,
  request_wire : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_evidence_usage)(false, request_wire, {
      rows: max_entries,
      body_bytes: max_body_bytes,
    }).map(value => (value.rows, value.body_bytes))
  }
  self.legacy_client_read_evidence_usage(
    request_wire, max_entries, max_body_bytes,
  )
}

///|
/// Count only extent metadata for the original logical Request scope inside
/// the current bound Publication transaction. The caller chooses capacity and ACK.
pub fn Database::publication_read_evidence_scope_usage(
  self : Database,
  scope_cid : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_evidence_usage)(true, scope_cid, {
      rows: max_entries,
      body_bytes: max_body_bytes,
    }).map(value => (value.rows, value.body_bytes))
  }
  self.legacy_publication_read_evidence_scope_usage(
    scope_cid, max_entries, max_body_bytes,
  )
}

///|
/// Inspect the physical Run-definition uniqueness format on this Database.
/// Zero is legacy absence; one is the exact supported index. Neither grants
/// authority, validates a Run body or acknowledges a transaction.
pub fn Database::client_run_definition_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_schema)(@host.RunDefinitionSchema)
  }
  self.legacy_client_run_definition_schema()
}

///|
/// Install only in the caller's existing transaction after its authorization
/// and row admission. The streaming whole-table work bound supplies no heap,
/// authority, durable quota or COMMIT acknowledgement.
pub fn Database::install_client_run_definition_schema(
  self : Database,
  max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(_) {
    return Err(Physical("the combined Journal indexes belong to its catalog"))
  }
  self.legacy_install_client_run_definition_schema(max_inspect_rows)
}

///|
/// Bounded locator in this caller's existing transaction and already admitted
/// exact physical definition index. The Journal must read/authenticate the
/// target Run before classifying a collision. None authenticates no absence
/// outside this snapshot. No body, schema scan, mutation or ACK is produced.
pub fn Database::client_run_definition_key(
  self : Database,
  definition_cid : String,
) -> Result[String?, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(definition_cid)) else {
      return Err(InvalidName)
    }
    return (journal.connection.find_run_definition_key)(definition_cid)
  }
  self.legacy_client_run_definition_key(definition_cid)
}

///|
pub fn Database::sample_append_position(
  self : Self,
  run : String,
  cid : String,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  guard self is Pinned(journal) &&
    !journal.fenced &&
    valid_name(@utf8.encode(run)) &&
    valid_name(@utf8.encode(cid)) else {
    return Err(InvalidName)
  }
  (journal.connection.sample_append_position)(run, cid)
}

///|
pub fn Database::sample_port_keys(
  self : Self,
  run : String,
  cid : String,
) -> Result[Array[String], NativeSqliteIssue] {
  guard self is Pinned(journal) &&
    !journal.fenced &&
    valid_name(@utf8.encode(run)) &&
    valid_name(@utf8.encode(cid)) else {
    return Err(InvalidName)
  }
  (journal.connection.sample_port_keys)(run, cid)
}
