/* The caller supplies the statement and owns its selection and bounds. */
enum {
  ACTQL_BATCH_NO_STATEMENT = -2,
  ACTQL_BATCH_NO_BODY_BUFFER = -4,
};

int32_t actql_native_sqlite_journal_batch_prepare(
    actql_native_sqlite_database *database, moonbit_bytes_t sql, int32_t sql_length,
    int32_t first_geometry, int64_t base_bytes, int64_t slot_bytes, int64_t maximum) {
  if (database == NULL || database->database == NULL || !database->opened ||
      !actql_database_library_available(database->library)) return ACTQL_BATCH_NO_STATEMENT;
  if (database->transaction_fenced || database->lookup_generation != 0 ||
      database->record_read_in_use || database->journal_batch_statement != NULL) return SQLITE_BUSY;
  actql_clear_result(database);
  sqlite3_stmt *statement = NULL;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, database->library->prepare_v2)(
      database->database, (const char *)sql, sql_length, &statement, NULL);
  if (code == SQLITE_OK && first_geometry != 0) {
    code = database->library->bind_int64(statement, first_geometry, base_bytes);
    if (code == SQLITE_OK) code = database->library->bind_int64(statement, first_geometry + 1, slot_bytes);
    if (code == SQLITE_OK) code = database->library->bind_int64(statement, first_geometry + 2, maximum);
  }
  if (code != SQLITE_OK) {
    actql_database_error(database, "prepare bounded journal batch failed");
    if (statement != NULL) database->library->finalize(statement);
    return code;
  }
  database->journal_batch_statement = statement;
  database->journal_batch_row_ready = false;
  return SQLITE_OK;
}

/* SQLite calls this after finalize or any failed non-NULL blob bind. */
static void actql_release_batch_bound_body(void *body) {
  moonbit_decref(body);
}

int32_t actql_native_sqlite_journal_batch_bind(
    actql_native_sqlite_database *database, int32_t first,
    moonbit_bytes_t ns, int32_t ns_length, moonbit_bytes_t key, int32_t key_length,
    int64_t value, moonbit_bytes_t exact, int32_t exact_length) {
  if (database == NULL || database->journal_batch_statement == NULL) return ACTQL_BATCH_NO_STATEMENT;
  sqlite3_stmt *statement = database->journal_batch_statement;
  int code = database->library->bind_text(statement, first, (const char *)ns,
      ns_length, SQLITE_TRANSIENT);
  if (code == SQLITE_OK)
    code = database->library->bind_text(statement, first + 1, (const char *)key,
        key_length, SQLITE_TRANSIENT);
  if (code != SQLITE_OK) {
    actql_database_error(database, "bind journal key failed");
    return code;
  }
  code = database->library->bind_int64(statement, first + 2, value);
  if (code == SQLITE_OK && exact_length >= 0) {
    if (exact == NULL) return ACTQL_BATCH_NO_BODY_BUFFER;
    /* Keep the admitted original alive for SQLite without a second copy. */
    moonbit_incref(exact);
    code = database->library->bind_blob(statement, first + 3, exact, exact_length,
        actql_release_batch_bound_body);
  }
  if (code != SQLITE_OK)
    actql_database_error(database, "bind original journal batch selector failed");
  return code;
}

int32_t actql_native_sqlite_journal_batch_step(actql_native_sqlite_database *database) {
  if (database == NULL || database->journal_batch_statement == NULL) return ACTQL_BATCH_NO_STATEMENT;
  const int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, database->library->step)(
      database->journal_batch_statement);
  database->journal_batch_row_ready = code == SQLITE_ROW;
  if (code != SQLITE_ROW && code != SQLITE_DONE)
    actql_database_error(database, "read bounded original journal batch failed");
  return code;
}

int64_t actql_native_sqlite_journal_batch_field(
    actql_native_sqlite_database *database, int32_t column) {
  if (database == NULL || !database->journal_batch_row_ready || column < 0 || column > 5) return -1;
  return database->library->column_int64(database->journal_batch_statement, column);
}

moonbit_bytes_t actql_native_sqlite_journal_batch_body(actql_native_sqlite_database *database) {
  if (database == NULL || !database->journal_batch_row_ready) return actql_copy_bytes(NULL, 0);
  sqlite3_stmt *statement = database->journal_batch_statement;
  const void *bytes = database->library->column_blob(statement, 6);
  const int length = database->library->column_bytes(statement, 6);
  return bytes == NULL ? actql_copy_bytes(NULL, 0) : actql_copy_bytes(bytes, length);
}

int32_t actql_native_sqlite_journal_batch_finish(actql_native_sqlite_database *database) {
  if (database == NULL || database->journal_batch_statement == NULL) return ACTQL_BATCH_NO_STATEMENT;
  sqlite3_stmt *statement = database->journal_batch_statement;
  database->journal_batch_statement = NULL;
  database->journal_batch_row_ready = false;
  const int code = database->library->finalize(statement);
  if (code != SQLITE_OK) actql_database_error(database, "finalize original journal batch failed");
  return code;
}
