/* Borrow a statement on this connection. Its selected SQL and returned
 * values are interpreted by the caller. Only the ordinary projection uses
 * the existing per-connection statement cache. */
int32_t actql_native_sqlite_record_cursor_open(
    actql_native_sqlite_database *database, moonbit_bytes_t sql, int32_t sql_length,
    int32_t cache_slot) {
  if (database == NULL || !database->opened ||
      !actql_database_library_available(database->library)) return 5;
  if (database->record_read_in_use || database->record_cursor_active != NULL) {
    actql_replace_error_for(database->library, &database->error,
      database->diagnostic_ceiling, "journal read statement is already in use");
    return -1;
  }
  actql_clear_result(database);
  sqlite3_stmt **cache = NULL;
  if (database->library->reset != NULL && database->library->clear_bindings != NULL) {
    if (cache_slot == 1) cache = &database->record_read_statement;
    if (cache_slot == 2) cache = &database->record_scan_statement;
  }
  sqlite3_stmt *statement = cache == NULL ? NULL : *cache;
  if (statement == NULL) {
    int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, database->library->prepare_v2)(
      database->database, (const char *)sql, sql_length, &statement, NULL);
    if (code != SQLITE_OK) {
      actql_database_error(database, "prepare journal read failed");
      if (statement != NULL) database->library->finalize(statement);
      return actql_operation_code(code);
    }
  }
  if (cache != NULL) *cache = statement;
  database->record_cursor_cache = cache;
  database->record_read_in_use = true;
  database->record_cursor_active = statement;
  return 0;
}

int32_t actql_native_sqlite_record_cursor_bind_text(
    actql_native_sqlite_database *database, int32_t slot, moonbit_bytes_t bytes, int32_t length) {
  int code = database->library->bind_text(database->record_cursor_active,
    slot, (const char *)bytes, length, SQLITE_TRANSIENT);
  if (code == SQLITE_OK) return 0;
  actql_database_error(database, "bind journal read cursor failed");
  return actql_operation_code(code);
}

int32_t actql_native_sqlite_record_cursor_step(actql_native_sqlite_database *database) {
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, database->library->step)(
    database->record_cursor_active);
  if (code == SQLITE_ROW) return 0;
  if (code == SQLITE_DONE) return 1;
  actql_database_error(database, "read journal record failed");
  return actql_operation_code(code);
}

int64_t actql_native_sqlite_record_cursor_integer(
    actql_native_sqlite_database *database, int32_t column) {
  return database->library->column_int64(database->record_cursor_active, column);
}

int32_t actql_native_sqlite_record_cursor_extent(
    actql_native_sqlite_database *database, int32_t column) {
  return database->library->column_bytes(database->record_cursor_active, column);
}

int64_t actql_native_sqlite_record_cursor_body_limit(actql_native_sqlite_database *database) {
  return database->max_body_bytes;
}

bool actql_native_sqlite_record_cursor_test_refusal(actql_native_sqlite_database *database) {
  return database != NULL && database->test_name_scan_refusal;
}

/* Copy only the columns requested by the caller from this same original
 * statement. A metadata observation supplies no body column. */
int32_t actql_native_sqlite_record_cursor_copy(
    actql_native_sqlite_database *database, int32_t key_length,
    int32_t body_column, int32_t body_length) {
  sqlite3_stmt *statement = database->record_cursor_active;
  const void *key = key_length > 0 ? database->library->column_blob(statement, 0) : NULL;
  const void *body = body_length > 0 ? database->library->column_blob(statement, body_column) : NULL;
  unsigned char *key_copy = key == NULL ? NULL :
    actql_adapter_allocate(database->library, (size_t)key_length);
  unsigned char *body_copy = body == NULL ? NULL :
    actql_adapter_allocate(database->library, (size_t)body_length);
  if ((key_length > 0 && key_copy == NULL) || (body_length > 0 && body_copy == NULL)) {
    actql_adapter_free(database->library, key_copy);
    actql_adapter_free(database->library, body_copy);
    actql_replace_error_for(database->library, &database->error, database->diagnostic_ceiling,
      "journal readback allocation failed");
    return -1;
  }
  if (key_copy != NULL) memcpy(key_copy, key, (size_t)key_length);
  if (body_copy != NULL) memcpy(body_copy, body, (size_t)body_length);
  database->result_key = key_copy;
  database->result_key_length = key_length > 0 ? key_length : 0;
  database->result_body = body_copy;
  database->result_body_length = body_length > 0 ? body_length : 0;
  return 0;
}

bool actql_native_sqlite_record_cursor_cached(actql_native_sqlite_database *database) {
  return database->record_cursor_cache != NULL;
}

int32_t actql_native_sqlite_record_cursor_finish(actql_native_sqlite_database *database) {
  sqlite3_stmt *statement = database->record_cursor_active;
  bool cached = actql_native_sqlite_record_cursor_cached(database);
  int code;
  if (cached) {
    int reset = database->library->reset(statement);
    int clear = database->library->clear_bindings(statement);
    code = reset != SQLITE_OK ? reset : clear;
    if (code != SQLITE_OK) {
      *database->record_cursor_cache = NULL;
      database->library->finalize(statement);
    }
  } else {
    code = database->library->finalize(statement);
  }
  database->record_cursor_active = NULL;
  database->record_cursor_cache = NULL;
  database->record_read_in_use = false;
  if (code == SQLITE_OK) return 0;
  actql_database_error(database, cached ? "reset journal read failed" : "finalize journal read failed");
  return actql_operation_code(code);
}
