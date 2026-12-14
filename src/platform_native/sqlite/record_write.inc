/* Execute one caller-selected statement and return its physical replies.
 * The caller supplies the original scope, slots and admitted values. */
void actql_native_sqlite_record_write(
    actql_native_sqlite_database *database, moonbit_bytes_t sql, int32_t sql_length,
    moonbit_bytes_t ns, int32_t ns_length, moonbit_bytes_t key, int32_t key_length,
    moonbit_bytes_t body, int32_t body_length, int32_t body_slot,
    int64_t revision, int32_t revision_slot, bool observe_insert_fault,
    int64_t *reply) {
  sqlite3_stmt *statement = NULL;
  actql_native_sqlite_library *library = database->library;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, (const char *)sql, sql_length, &statement, NULL);
  if (code == SQLITE_OK)
    code = library->bind_text(statement, 1, (const char *)ns, ns_length, SQLITE_TRANSIENT);
  if (code == SQLITE_OK)
    code = library->bind_text(statement, 2, (const char *)key, key_length, SQLITE_TRANSIENT);
  if (code == SQLITE_OK && revision_slot != 0 && revision_slot < body_slot)
    code = library->bind_int64(statement, revision_slot, revision);
  if (code == SQLITE_OK)
    code = library->bind_blob(statement, body_slot, body, body_length, SQLITE_TRANSIENT);
  if (code == SQLITE_OK && revision_slot > body_slot)
    code = library->bind_int64(statement, revision_slot, revision);

  int fault = 0;
  if (code == SQLITE_OK && observe_insert_fault) {
    fault = database->test_index_insert_reply;
    database->test_index_insert_reply = 0;
  }
  const bool stepped = code == SQLITE_OK && fault != ACTQL_INDEX_REPLY_BEFORE;
  if (stepped) code = actql_step_journal_write(database, statement);
  const int64_t changed = code == SQLITE_DONE ? library->changes64(database->database) : 0;
  const bool failed = stepped ? code != SQLITE_DONE : code != SQLITE_OK;
  if (failed) actql_database_error(database, "journal write failed");
  const int finished = statement == NULL ? SQLITE_OK : library->finalize(statement);
  if (!failed && finished != SQLITE_OK) actql_database_error(database, "finalize journal write failed");
  reply[0] = code;
  reply[1] = finished;
  reply[2] = changed;
  reply[3] = stepped;
  reply[4] = fault;
}

void actql_native_sqlite_record_write_clear_result(actql_native_sqlite_database *database) {
  actql_clear_result(database);
}

int64_t actql_native_sqlite_record_write_lookup_generation(actql_native_sqlite_database *database) {
  return database->lookup_generation;
}

bool actql_native_sqlite_record_write_autocommit(actql_native_sqlite_database *database) {
  return database->library->get_autocommit(database->database) != 0;
}
