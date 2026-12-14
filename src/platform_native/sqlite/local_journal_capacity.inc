/* Canonical accounting uses only generated physical statements. The caller
 * selects every change and owns the original SQL transaction on failure. */
MOONBIT_FFI_EXPORT int64_t actql_native_sqlite_journal_reservation_limit(
    actql_native_sqlite_database *database) {
  return database != NULL && database->journal_shared_wal != NULL
    ? ACTQL_LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT : 0;
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_read_journal_namespace_usage(
    actql_native_sqlite_database *database, moonbit_bytes_t namespace_name,
    int32_t namespace_length) {
  if (actql_native_sqlite_journal_reservation_limit(database) == 0 ||
      !database->opened || !actql_database_library_available(database->library)) return 5;
  actql_clear_result(database);
  sqlite3_stmt *statement = NULL;
  actql_native_sqlite_library *library = database->library;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, ACTQL_LOCAL_SQLITE_READ_CAPACITY_USAGE, -1, &statement, NULL);
  if (code == SQLITE_OK) code = library->bind_text(statement, 1,
    (const char *)namespace_name, namespace_length, SQLITE_STATIC);
  int64_t count = 0, bytes = 0, objects = 0;
  if (code == SQLITE_OK) {
    code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement);
    if (code == SQLITE_ROW) {
      count = library->column_int64(statement, 0);
      bytes = library->column_int64(statement, 1);
      objects = library->column_int64(statement, 2);
      if (count <= 0 || bytes < 0 || objects < 0) code = SQLITE_MISMATCH;
      else code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement);
    }
    if (code == SQLITE_DONE) code = SQLITE_OK;
  }
  if (statement != NULL) {
    int finalized = library->finalize(statement);
    if (code == SQLITE_OK) code = finalized;
  }
  if (code != SQLITE_OK) return actql_catalog_result(database, code);
  database->result_reservation_count = count;
  database->result_capacity_bytes = bytes;
  database->result_capacity_objects = objects;
  return 0;
}

/* A scoped SQL operation can lend either canonical database. Check the
 * catalog role on the same owned Write before using shared accounting. */
static int32_t actql_canonical_capacity_usage_scope(actql_native_sqlite_database *database) {
  if (actql_native_sqlite_journal_reservation_limit(database) == 0) return 5;
  if (actql_local_journal_catalog_scope(database)) return 0;
  if (!actql_local_publication_catalog_scope(database) ||
      !database->journal_immediate_transaction) return 5;
  if (!database->canonical_capacity_role_current) {
    const char *application_id = database->journal_catalog_observed
      ? ACTQL_SQLITE_STRINGIFY(ACTQL_LOCAL_SQLITE_COMBINED_APPLICATION_ID)
      : ACTQL_SQLITE_STRINGIFY(ACTQL_LOCAL_SQLITE_PUBLICATION_APPLICATION_ID);
    int code = actql_pragma_text_result(database, "PRAGMA main.application_id", application_id);
    if (code != SQLITE_OK) return actql_catalog_profile_result(database, code,
        !database->journal_catalog_observed);
    database->canonical_capacity_role_current = true;
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_read_journal_capacity_store(
    actql_native_sqlite_database *database) {
  int32_t scope = actql_canonical_capacity_usage_scope(database);
  if (scope != 0) return scope;
  actql_clear_result(database);
  return actql_catalog_result(database, actql_local_journal_store_usage(database, false));
}

/* Named physical operation values correspond to the independent bindings
 * below. SQLite rows are matched exactly before replacing or deleting. */
static void actql_journal_usage_write_finish(actql_native_sqlite_database *database,
    sqlite3_stmt *statement, int code, int64_t *reply) {
  int64_t changes = 0;
  if (code == SQLITE_OK) {
    code = actql_step_journal_write(database, statement);
    if (code == SQLITE_DONE) changes = database->library->changes64(database->database);
  }
  const int finalized = statement == NULL ? SQLITE_OK : database->library->finalize(statement);
  if ((code != SQLITE_OK && code != SQLITE_DONE) || finalized != SQLITE_OK)
    actql_database_error(database, "canonical Journal usage write refused");
  reply[0] = code;
  reply[1] = finalized;
  reply[2] = changes;
}

static int32_t actql_write_journal_namespace_usage(
    actql_native_sqlite_database *database, const char *sql,
    moonbit_bytes_t namespace_name, int32_t namespace_length,
    const int64_t *arguments, int32_t argument_count, int64_t *reply) {
  int32_t scope = actql_canonical_capacity_usage_scope(database);
  if (scope != 0) return scope;
  actql_clear_result(database);
  actql_native_sqlite_library *library = database->library;
  sqlite3_stmt *statement = NULL;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, sql, -1, &statement, NULL);
  if (code == SQLITE_OK) code = library->bind_text(statement, 1,
    (const char *)namespace_name, namespace_length, SQLITE_STATIC);
  for (int32_t index = 0; code == SQLITE_OK && index < argument_count; index++)
    code = library->bind_int64(statement, index + 2, arguments[index]);
  actql_journal_usage_write_finish(database, statement, code, reply);
  return 0;
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_insert_journal_namespace_usage(
    actql_native_sqlite_database *database, moonbit_bytes_t namespace_name,
    int32_t namespace_length, const int64_t *next, int64_t *reply) {
  return actql_write_journal_namespace_usage(database, ACTQL_LOCAL_SQLITE_INSERT_CAPACITY_USAGE,
    namespace_name, namespace_length, next, 3, reply);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_replace_journal_namespace_usage(
    actql_native_sqlite_database *database, moonbit_bytes_t namespace_name,
    int32_t namespace_length, const int64_t *previous_and_next, int64_t *reply) {
  return actql_write_journal_namespace_usage(database, ACTQL_LOCAL_SQLITE_REPLACE_CAPACITY_USAGE,
    namespace_name, namespace_length, previous_and_next, 6, reply);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_remove_journal_namespace_usage(
    actql_native_sqlite_database *database, moonbit_bytes_t namespace_name,
    int32_t namespace_length, const int64_t *previous, int64_t *reply) {
  return actql_write_journal_namespace_usage(database, ACTQL_LOCAL_SQLITE_DELETE_CAPACITY_USAGE,
    namespace_name, namespace_length, previous, 3, reply);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_write_journal_capacity_store(
    actql_native_sqlite_database *database, int64_t previous, int64_t next, int64_t *reply) {
  int32_t scope = actql_canonical_capacity_usage_scope(database);
  if (scope != 0) return scope;
  actql_clear_result(database);
  actql_native_sqlite_library *library = database->library;
  sqlite3_stmt *statement = NULL;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, ACTQL_LOCAL_SQLITE_REPLACE_STORE_USAGE, -1, &statement, NULL);
  if (code == SQLITE_OK) code = library->bind_int64(statement, 1, 1);
  if (code == SQLITE_OK) code = library->bind_int64(statement, 2, previous);
  if (code == SQLITE_OK) code = library->bind_blob(statement, 3, NULL, 0, SQLITE_STATIC);
  if (code == SQLITE_OK) code = library->bind_blob(statement, 4, NULL, 0, SQLITE_STATIC);
  if (code == SQLITE_OK) code = library->bind_int64(statement, 5, next);
  if (code == SQLITE_OK) code = library->bind_blob(statement, 6, NULL, 0, SQLITE_STATIC);
  if (code == SQLITE_OK) code = library->bind_blob(statement, 7, NULL, 0, SQLITE_STATIC);
  actql_journal_usage_write_finish(database, statement, code, reply);
  return 0;
}
