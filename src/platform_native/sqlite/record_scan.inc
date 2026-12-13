/* Borrow a statement on this connection. Its selected SQL and returned
 * values are interpreted by the caller. Only the ordinary projection uses
 * the existing per-connection statement cache. */
int32_t actql_native_sqlite_record_scan_open(
    actql_native_sqlite_database *database, moonbit_bytes_t sql, int32_t sql_length,
    bool reuse) {
  if (database == NULL || !database->opened ||
      !actql_database_library_available(database->library)) return 5;
  if (database->record_read_in_use || database->record_scan_active != NULL) {
    actql_replace_error_for(database->library, &database->error,
      database->diagnostic_ceiling, "journal scan statement is already in use");
    return -1;
  }
  actql_clear_result(database);
  reuse = reuse && database->library->reset != NULL && database->library->clear_bindings != NULL;
  sqlite3_stmt *statement = reuse ? database->record_scan_statement : NULL;
  if (statement == NULL) {
    int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, database->library->prepare_v2)(
      database->database, (const char *)sql, sql_length, &statement, NULL);
    if (code != SQLITE_OK) {
      actql_database_error(database, "prepare journal scan failed");
      if (statement != NULL) database->library->finalize(statement);
      return actql_operation_code(code);
    }
  }
  if (reuse) database->record_scan_statement = statement;
  database->record_read_in_use = true;
  database->record_scan_active = statement;
  return 0;
}

int32_t actql_native_sqlite_record_scan_bind_text(
    actql_native_sqlite_database *database, int32_t slot, moonbit_bytes_t bytes, int32_t length) {
  int code = database->library->bind_text(database->record_scan_active,
    slot, (const char *)bytes, length, SQLITE_TRANSIENT);
  if (code == SQLITE_OK) return 0;
  actql_database_error(database, "bind journal scan cursor failed");
  return actql_operation_code(code);
}

int32_t actql_native_sqlite_record_scan_step(actql_native_sqlite_database *database) {
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, database->library->step)(
    database->record_scan_active);
  if (code == SQLITE_ROW) return 0;
  if (code == SQLITE_DONE) return 1;
  actql_database_error(database, "scan journal records failed");
  return actql_operation_code(code);
}

int64_t actql_native_sqlite_record_scan_integer(
    actql_native_sqlite_database *database, int32_t column) {
  return database->library->column_int64(database->record_scan_active, column);
}

int32_t actql_native_sqlite_record_scan_extent(
    actql_native_sqlite_database *database, int32_t column) {
  return database->library->column_bytes(database->record_scan_active, column);
}

int64_t actql_native_sqlite_record_scan_body_limit(actql_native_sqlite_database *database) {
  return database->max_body_bytes;
}

bool actql_native_sqlite_record_scan_test_refusal(actql_native_sqlite_database *database) {
  return database != NULL && database->test_name_scan_refusal;
}

/* Copy only the columns requested by the caller from this same original
 * statement. A metadata observation supplies no body column. */
int32_t actql_native_sqlite_record_scan_copy(
    actql_native_sqlite_database *database, int32_t key_length, int32_t body_length) {
  sqlite3_stmt *statement = database->record_scan_active;
  const void *key = database->library->column_blob(statement, 0);
  const void *body = body_length > 0 ? database->library->column_blob(statement, 2) : NULL;
  unsigned char *key_copy = key == NULL ? NULL :
    actql_adapter_allocate(database->library, (size_t)key_length);
  unsigned char *body_copy = body == NULL ? NULL :
    actql_adapter_allocate(database->library, (size_t)body_length);
  if (key_copy == NULL || (body_length > 0 && body_copy == NULL)) {
    actql_adapter_free(database->library, key_copy);
    actql_adapter_free(database->library, body_copy);
    actql_replace_error_for(database->library, &database->error, database->diagnostic_ceiling,
      "journal scan allocation failed");
    return -1;
  }
  memcpy(key_copy, key, (size_t)key_length);
  if (body_copy != NULL) memcpy(body_copy, body, (size_t)body_length);
  database->result_key = key_copy;
  database->result_key_length = key_length;
  database->result_body = body_copy;
  database->result_body_length = body_length > 0 ? body_length : 0;
  return 0;
}

bool actql_native_sqlite_record_scan_cached(actql_native_sqlite_database *database) {
  return database->record_scan_active == database->record_scan_statement;
}

int32_t actql_native_sqlite_record_scan_finish(actql_native_sqlite_database *database) {
  sqlite3_stmt *statement = database->record_scan_active;
  bool cached = actql_native_sqlite_record_scan_cached(database);
  int code;
  if (cached) {
    int reset = database->library->reset(statement);
    int clear = database->library->clear_bindings(statement);
    code = reset != SQLITE_OK ? reset : clear;
    if (code != SQLITE_OK) {
      database->record_scan_statement = NULL;
      database->library->finalize(statement);
    }
  } else {
    code = database->library->finalize(statement);
  }
  database->record_scan_active = NULL;
  database->record_read_in_use = false;
  if (code == SQLITE_OK) return 0;
  actql_database_error(database, cached ? "reset journal scan failed" : "finalize journal scan failed");
  return actql_operation_code(code);
}
