static bool actql_local_catalog_scope(actql_native_sqlite_database *database) {
  return database != NULL && database->opened && database->database != NULL &&
    actql_database_library_available(database->library) &&
    !database->transaction_fenced && database->lookup_generation == 0 &&
    !database->record_read_in_use && database->journal_batch_statement == NULL &&
    !database->library->get_autocommit(database->database);
}

static bool actql_local_journal_catalog_scope(actql_native_sqlite_database *database) {
  return actql_local_catalog_scope(database) && database->store_operation == NULL &&
    (database->journal_shared_wal != NULL || database->journal_inspection_observer != NULL);
}

static bool actql_local_publication_catalog_scope(actql_native_sqlite_database *database) {
  return actql_local_catalog_scope(database) && database->journal_shared_wal != NULL &&
    database->store_operation != NULL && database->store_operation->bound_database == database &&
    database->store_operation->sql_ready;
}

static bool actql_catalog_matches_column(actql_native_sqlite_library *library,
    sqlite3_stmt *statement, int column, const char *expected) {
  const void *actual = library->column_blob(statement, column);
  int length = library->column_bytes(statement, column);
  return actual != NULL && length == (int)strlen(expected) &&
    memcmp(actual, expected, (size_t)length) == 0;
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_catalog_prepare(
    actql_native_sqlite_database *database, moonbit_bytes_t sql) {
  sqlite3_stmt *statement = NULL;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, database->library->prepare_v2)(
    database->database, (const char *)sql, -1, &statement, NULL);
  if (code == SQLITE_OK) database->journal_batch_statement = statement;
  else if (statement != NULL) database->library->finalize(statement);
  return code;
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_catalog_step(actql_native_sqlite_database *database) {
  return ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, database->library->step)(
    database->journal_batch_statement);
}

MOONBIT_FFI_EXPORT bool actql_native_sqlite_catalog_column_matches(
    actql_native_sqlite_database *database, int32_t column, moonbit_bytes_t expected) {
  return actql_catalog_matches_column(database->library, database->journal_batch_statement,
    column, (const char *)expected);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_catalog_finalize(actql_native_sqlite_database *database) {
  sqlite3_stmt *statement = database->journal_batch_statement;
  database->journal_batch_statement = NULL;
  return database->library->finalize(statement);
}

static int actql_local_journal_store_usage(actql_native_sqlite_database *database, bool first) {
  sqlite3_stmt *statement = NULL;
  actql_native_sqlite_library *library = database->library;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, first ? ACTQL_LOCAL_SQLITE_INSERT_STORE_USAGE : ACTQL_LOCAL_SQLITE_READ_STORE_USAGE,
    -1, &statement, NULL);
  if (code == SQLITE_OK) code = library->bind_int64(statement, 1, 1);
  if (first) {
    if (code == SQLITE_OK) code = library->bind_int64(statement, 2, 0);
    if (code == SQLITE_OK) code = library->bind_blob(statement, 3, NULL, 0, SQLITE_STATIC);
    if (code == SQLITE_OK) code = library->bind_blob(statement, 4, NULL, 0, SQLITE_STATIC);
  }
  if (code == SQLITE_OK)
    code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement);

  int64_t reservations = 0;
  if (first) {
    if (code == SQLITE_DONE)
      code = library->changes64(database->database) == 1 ? SQLITE_OK : SQLITE_MISMATCH;
  } else if (code == SQLITE_ROW) {
    reservations = library->column_int64(statement, 0);
    if (reservations < 0 || library->column_blob(statement, 1) != NULL ||
        library->column_blob(statement, 2) != NULL) {
      code = SQLITE_MISMATCH;
    } else {
      code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement);
      if (code == SQLITE_DONE) code = SQLITE_OK;
      else if (code == SQLITE_ROW) code = SQLITE_MISMATCH;
    }
  } else if (code == SQLITE_DONE) {
    code = SQLITE_MISMATCH;
  }
  if (statement != NULL) {
    int finalize = library->finalize(statement);
    if (code == SQLITE_OK) code = finalize;
  }
  if (code == SQLITE_OK) database->result_reservation_count = reservations;
  return code;
}

static int32_t actql_catalog_profile_result(actql_native_sqlite_database *database, int code, bool publication) {
  if (code == SQLITE_OK) return 0;
  if (code == SQLITE_MISMATCH)
    actql_replace_error_for(database->library, &database->error, database->diagnostic_ceiling,
      publication ? "canonical Publication catalog or usage row differs" :
        "canonical Journal catalog or usage row differs");
  else if (database->error == NULL) actql_database_error(database, publication ?
    "canonical Publication catalog was refused" : "canonical Journal catalog was refused");
  return actql_operation_code(code);
}

static int32_t actql_catalog_result(actql_native_sqlite_database *database, int code) {
  return actql_catalog_profile_result(database, code, database->store_operation != NULL);
}

MOONBIT_FFI_EXPORT bool actql_native_sqlite_catalog_begin(
    actql_native_sqlite_database *database, int32_t role, bool first) {
  bool current;
  if (role == 0) current = actql_local_journal_catalog_scope(database);
  else if (role == 1) current = actql_local_publication_catalog_scope(database);
  else current = actql_local_catalog_scope(database) &&
    database->journal_inspection_observer != NULL && database->store_operation == NULL &&
    database->journal_shared_wal == NULL;
  if (!current || (first && (!database->journal_catalog_initial_write ||
      !database->journal_immediate_transaction))) return false;
  if (first) database->journal_catalog_initial_write = false;
  actql_clear_result(database);
  return true;
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_catalog_application_id(
    actql_native_sqlite_database *database, moonbit_bytes_t expected) {
  return actql_pragma_text_result(database, "PRAGMA main.application_id", (const char *)expected);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_catalog_exec(
    actql_native_sqlite_database *database, moonbit_bytes_t sql) {
  return actql_exec(database, (const char *)sql);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_catalog_finish(
    actql_native_sqlite_database *database, int32_t code, bool first, int32_t role) {
  if (code == SQLITE_OK) code = actql_local_journal_store_usage(database, first);
  if (code == SQLITE_OK && !first && role != 1 && database->journal_inspection_observer != NULL &&
      database->journal_inspection_observer(database->database) != ACTQL_SQLITE_COMPONENT_OK)
    code = SQLITE_MISMATCH;
  if (role == 0 && code == SQLITE_OK) database->journal_catalog_observed = true;
  return actql_catalog_profile_result(database, code, role != 0);
}

/* Compare the same complete singleton in the caller's catalog Read. SQLite
 * lends the bounded body until finalize; the adapter returns only match. */
MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_match_local_journal_singleton(
    actql_native_sqlite_database *database,
    moonbit_bytes_t namespace_name, int32_t namespace_bytes,
    moonbit_bytes_t key, int32_t key_bytes, int64_t revision,
    moonbit_bytes_t body, int32_t body_bytes) {
  if (!actql_local_journal_catalog_scope(database) &&
      !(actql_local_publication_catalog_scope(database) && database->journal_catalog_observed)) return 5;
  if (namespace_bytes <= 0 || namespace_bytes > 512 || key_bytes <= 0 ||
      key_bytes > 512 || revision < 0 || body_bytes <= 0 || body_bytes > 8192 ||
      body_bytes > database->max_body_bytes) return 4;

  actql_clear_result(database);
  actql_native_sqlite_library *library = database->library;
  sqlite3_stmt *statement = NULL;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, ACTQL_LOCAL_SQLITE_COPY_EXACT_SINGLETON_RECORD, -1, &statement, NULL);
  if (code == SQLITE_OK) code = library->bind_text(statement, 1,
    (const char *)namespace_name, namespace_bytes, SQLITE_STATIC);
  if (code == SQLITE_OK) code = library->bind_text(statement, 2,
    (const char *)key, key_bytes, SQLITE_STATIC);
  if (code == SQLITE_OK) code = library->bind_int64(statement, 3, revision);
  if (code == SQLITE_OK) code = library->bind_int64(statement, 4, body_bytes);
  if (code == SQLITE_OK)
    code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement);
  bool matched = false;
  if (code == SQLITE_ROW) {
    const void *actual = library->column_blob(statement, 0);
    matched = actual != NULL && library->column_bytes(statement, 0) == body_bytes &&
      memcmp(actual, body, (size_t)body_bytes) == 0;
    code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement);
  }
  if (code == SQLITE_DONE) code = SQLITE_OK;
  else if (code == SQLITE_ROW) code = SQLITE_MISMATCH;
  if (statement != NULL) {
    int finalize = library->finalize(statement);
    if (code == SQLITE_OK) code = finalize;
  }
  if (code != SQLITE_OK) return actql_catalog_result(database, code);
  return matched ? 0 : 1;
}
