///|
#external
type SqliteStoreWrites

///|
#export_name("clientPrepareNodeSqliteStoreWrites")
pub fn client_prepare_node_sqlite_store_writes(
  database : SqliteDatabase,
  points : SqlitePointBindings,
) -> SqliteStoreWrites {
  let insert = sqlite_prepare_record(database, INSERT_STORE_RECORD)
  let replace = sqlite_prepare_record(database, REPLACE_STORE_RECORD)
  let insert_if_absent = sqlite_prepare_record(
    database,
    INSERT_STORE_RECORD_IF_ABSENT,
  )
  let remove = sqlite_prepare_record(database, REMOVE_EXACT_STORE_RECORD)
  sqlite_store_writes(
    current => {
      sqlite_bind_record_write(
        points, current, insert, replace, insert_if_absent, remove,
      )
    },
    (namespace_name, key, body) => {
      let mutation : @batch.RecordMutation = InsertRecord
      sqlite_store_mutation_revision(
        mutation,
        sqlite_insert_record(insert, namespace_name, key, body),
      )
    },
    (namespace_name, key, revision, body) => {
      let mutation : @batch.RecordMutation = ReplaceRecord(revision)
      sqlite_store_mutation_revision(
        mutation,
        sqlite_change_record(replace, namespace_name, key, revision, body),
      )
    },
    (namespace_name, key, revision, body) => {
      let mutation : @batch.RecordMutation = RemoveRecord(revision)
      ignore(
        sqlite_store_mutation_revision(
          mutation,
          sqlite_change_record(remove, namespace_name, key, revision, body),
        ),
      )
    },
  )
}

///|
#external
type SqliteStoreMetadata

///|
#external
priv type SqliteEvidenceUsage

///|
#export_name("clientPrepareNodeSqliteStoreMetadata")
pub fn client_prepare_node_sqlite_store_metadata(
  database : SqliteDatabase,
  points : SqlitePointBindings,
  publication : Bool,
) -> SqliteStoreMetadata {
  let claim = sqlite_prepare_record(database, READ_STORE_CLAIM)
  sqlite_read_integer_columns(claim)
  let last_claim = sqlite_prepare_record(database, READ_LAST_STORE_CLAIM)
  sqlite_read_integer_columns(last_claim)
  let insert_claim = sqlite_prepare_record(database, INSERT_STORE_CLAIM)
  let definition = Ref(None)
  let evidence = Ref(None)
  sqlite_store_metadata(
    (scope, cid) => {
      let statement = match definition.val {
        Some(value) => value
        None => {
          let value = sqlite_prepare_record(
            database,
            @batch.READ_RUN_DEFINITION_OWNER,
          )
          sqlite_read_integer_columns(value)
          definition.val = Some(value)
          value
        }
      }
      let row = sqlite_store_get_one(statement, cid)
      guard !sqlite_row_missing(row) else { return sqlite_no_observed_header() }
      let key = sqlite_header_key(row)
      guard sqlite_value_is_text(key) else {
        return sqlite_invalid_observed_header()
      }
      sqlite_remember_definition(points, scope, sqlite_text_value(key), row)
    },
    (namespace_name, key) => {
      sqlite_selected_ordinal(sqlite_point_header(claim, namespace_name, key))
    },
    namespace_name => {
      sqlite_selected_ordinal(sqlite_store_get_one(last_claim, namespace_name))
    },
    (namespace_name, key, ordinal) => {
      let mutation : @batch.RecordMutation = InsertRecord
      ignore(
        sqlite_store_mutation_revision(
          mutation,
          sqlite_affected_row_count(
            sqlite_insert_store_claim(
              insert_claim, namespace_name, key, ordinal,
            ),
          ),
        ),
      )
    },
    (scope, rows, bytes) => {
      guard publication else { return sqlite_publication_scope_required() }
      guard sqlite_evidence_operands_present(scope, rows, bytes) &&
        scope != "" &&
        rows > 0L &&
        bytes > 0L &&
        rows < 0x7fff_ffff_ffff_ffffL else {
        return sqlite_evidence_usage_unavailable()
      }
      let statement = match evidence.val {
        Some(value) => value
        None => {
          let value = sqlite_prepare_record(
            database,
            @batch.READ_JOURNAL_EVIDENCE_FOR_SCOPE,
          )
          sqlite_read_integer_columns(value)
          sqlite_enable_row_arrays(value)
          evidence.val = Some(value)
          value
        }
      }
      let selected = sqlite_publication_evidence_rows(
        statement,
        scope,
        rows + 1L,
      )
      let mut total = sqlite_zero_evidence_bytes()
      for row in selected {
        guard sqlite_array_one_column(row) else {
          return sqlite_evidence_usage_unavailable()
        }
        let field = sqlite_array_first(row)
        guard sqlite_value_is_integer(field) && sqlite_integer_value(field) > 0L else {
          return sqlite_evidence_usage_unavailable()
        }
        total = sqlite_accumulate_evidence_bytes(
          total,
          sqlite_integer_value(field),
        )
      }
      sqlite_evidence_usage(selected.length().to_int64(), total)
    },
  )
}

///|
fn sqlite_selected_ordinal(row : SqliteRow) -> SqliteValue {
  if sqlite_row_missing(row) {
    return sqlite_absent_ordinal()
  }
  let ordinal = sqlite_store_ordinal(row)
  guard sqlite_value_is_integer(ordinal) && sqlite_integer_value(ordinal) >= 0L else {
    return sqlite_ordinal_unavailable()
  }
  ordinal
}

///|
extern "js" fn sqlite_store_writes(
  bind_loan : (() -> NodeSqliteLoanIdentity) -> SqliteRecordWriteLoan,
  insert : (String, String, Bytes) -> Int64,
  replace : (String, String, Int64, Bytes) -> Int64,
  remove : (String, String, Int64, Bytes) -> Unit,
) -> SqliteStoreWrites = "(bindLoan, insert, replace, remove) => ({bindLoan, insert, replace, remove})"

///|
extern "js" fn sqlite_bind_record_write(
  points : SqlitePointBindings,
  current : () -> NodeSqliteLoanIdentity,
  insert : SqliteStatement,
  replace : SqliteStatement,
  insert_if_absent : SqliteStatement,
  remove : SqliteStatement,
) -> SqliteRecordWriteLoan = "(points, current, insert, replace, insertIfAbsent, remove) => points.bindWrite(current, insert, replace, insertIfAbsent, remove)"

///|
extern "js" fn sqlite_store_metadata(
  observe_definition : (NodeSqliteLoanIdentity, String) -> SqliteObservedHeader,
  claim : (String, String) -> SqliteValue,
  last_claim : (String) -> SqliteValue,
  insert_claim : (String, String, Int64) -> Unit,
  read_evidence : (String, Int64, Int64) -> SqliteEvidenceUsage,
) -> SqliteStoreMetadata = "(observeDefinition, claim, lastClaim, insertClaim, readEvidence) => ({observeDefinition, claim, lastClaim, insertClaim, readEvidence})"

///|
extern "js" fn sqlite_store_get_one(
  statement : SqliteStatement,
  key : String,
) -> SqliteRow = "(statement, key) => statement.get(key)"

///|
extern "js" fn sqlite_store_ordinal(row : SqliteRow) -> SqliteValue = "(row) => row.ordinal"

///|
extern "js" fn sqlite_absent_ordinal() -> SqliteValue = "() => undefined"

///|
extern "js" fn sqlite_no_observed_header() -> SqliteObservedHeader = "() => undefined"

///|
extern "js" fn sqlite_remember_definition(
  points : SqlitePointBindings,
  scope : NodeSqliteLoanIdentity,
  key : String,
  row : SqliteRow,
) -> SqliteObservedHeader = "(points, scope, key, row) => points.remember(scope, 'client_runs', key, row.revision, row['length(body)'])"

///|
fn sqlite_store_mutation_revision(
  mutation : @batch.RecordMutation,
  changes : Int64,
) -> Int64 {
  match mutation.changed_rows(changes) {
    Ok(_) => mutation.acknowledged_revision()
    Err(_) => sqlite_store_write_not_applied()
  }
}

///|
extern "js" fn sqlite_store_write_not_applied() -> Int64 =
  #|() => { throw new Error('LocalSqliteRecordWriteNotApplied'); }

///|
extern "js" fn sqlite_ordinal_unavailable() -> SqliteValue =
  #|() => { throw new Error('LocalSqliteUsageUnavailable'); }

///|
extern "js" fn sqlite_evidence_usage_unavailable() -> SqliteEvidenceUsage =
  #|() => { throw new Error('LocalSqliteUsageUnavailable'); }

///|
extern "js" fn sqlite_publication_scope_required() -> SqliteEvidenceUsage =
  #|() => { throw new Error('LocalSqlitePublicationScopeRequired'); }

///|
extern "js" fn sqlite_insert_store_claim(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  ordinal : Int64,
) -> SqliteValue = "(statement, namespaceName, key, ordinal) => statement.run(namespaceName, key, ordinal).changes"

///|
extern "js" fn sqlite_evidence_operands_present(
  scope : String,
  rows : Int64,
  bytes : Int64,
) -> Bool = "(scope, rows, bytes) => typeof scope === 'string' && typeof rows === 'bigint' && typeof bytes === 'bigint'"

///|
extern "js" fn sqlite_enable_row_arrays(statement : SqliteStatement) -> Unit = "(statement) => { statement.setReturnArrays(true); }"

///|
extern "js" fn sqlite_publication_evidence_rows(
  statement : SqliteStatement,
  scope : String,
  rows : Int64,
) -> FixedArray[SqliteRow] = "(statement, scope, rows) => statement.all(scope, rows)"

///|
extern "js" fn sqlite_array_one_column(row : SqliteRow) -> Bool = "(row) => Array.isArray(row) && row.length === 1"

///|
extern "js" fn sqlite_array_first(row : SqliteRow) -> SqliteValue = "(row) => row[0]"

///|
extern "js" fn sqlite_evidence_usage(
  rows : Int64,
  body_bytes : SqliteUnboundedBytes,
) -> SqliteEvidenceUsage = "(rows, bodyBytes) => ({rows, bodyBytes})"

///|
#external
priv type SqliteUnboundedBytes

///|
extern "js" fn sqlite_zero_evidence_bytes() -> SqliteUnboundedBytes = "() => 0n"

///|
extern "js" fn sqlite_accumulate_evidence_bytes(
  prior : SqliteUnboundedBytes,
  length : Int64,
) -> SqliteUnboundedBytes = "(prior, length) => prior + length"

///|
#external
type SqlitePhysicalStatements

///|
/// The existing Publication owner chooses the operation and lends this exact
/// physical connection. The bridge only executes the requested statements.
#export_name("clientBindSqlitePhysicalStatements")
pub fn client_bind_sqlite_physical_statements(
  database : SqliteDatabase,
) -> SqlitePhysicalStatements {
  sqlite_physical_statements(database)
}

///|
extern "js" fn sqlite_physical_statements(
  database : SqliteDatabase,
) -> SqlitePhysicalStatements =
  #|(database) => ({
  #|  prepare(sql) {
  #|    const statement = database.prepare(sql);
  #|    return {
  #|      get: (...args) => statement.get(...args),
  #|      run: (...args) => statement.run(...args),
  #|      all: (...args) => statement.all(...args),
  #|    };
  #|  },
  #|  exec: (sql) => database.exec(sql),
  #|})

///|
#external
type SqlitePublicationRecoveryRead

///|
#export_name("clientReadSqlitePublicationRecovery")
pub fn client_read_sqlite_publication_recovery(
  read : SqlitePublicationRecoveryRead,
) -> Int32 {
  let marker = sqlite_read_physical_recovery(
    read,
    READ_PHYSICAL_OBJECT_RECOVERY,
  )
  if sqlite_connection_integer_matches(
      marker,
      SEALED_PHYSICAL_OBJECT_RECOVERY.to_string(),
    ) {
    0
  } else if sqlite_connection_integer_matches(
      marker,
      UNSEALED_PHYSICAL_OBJECT_RECOVERY.to_string(),
    ) {
    1
  } else {
    -1
  }
}

///|
extern "js" fn sqlite_read_physical_recovery(
  read : SqlitePublicationRecoveryRead,
  sql : String,
) -> SqliteValue = "(read, sql) => read(sql)"
