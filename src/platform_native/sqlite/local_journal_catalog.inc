/* The generated format supplies both exact catalogs and the shared usage SQL.
 * The original caller owns transaction selection and cleanup. */
typedef struct {
  const actql_local_sqlite_catalog_entry *entries;
  size_t count;
  const char *query;
  const char *application_id;
  const char *assign_application_id;
} actql_local_catalog_profile;

static const actql_local_sqlite_catalog_entry actql_combined_catalog[] = {
  ACTQL_LOCAL_SQLITE_COMBINED_CATALOG_ENTRIES
};
static const actql_local_catalog_profile actql_journal_catalog_profile = {
  actql_combined_catalog, ACTQL_LOCAL_SQLITE_COMBINED_CATALOG_COUNT,
  ACTQL_LOCAL_SQLITE_COMBINED_READ_CATALOG, ACTQL_SQLITE_STRINGIFY(ACTQL_LOCAL_SQLITE_COMBINED_APPLICATION_ID),
  "PRAGMA main.application_id=" ACTQL_SQLITE_STRINGIFY(ACTQL_LOCAL_SQLITE_COMBINED_APPLICATION_ID)
};
static const actql_local_catalog_profile actql_publication_catalog_profile = {
  actql_local_sqlite_publication_catalog, ACTQL_LOCAL_SQLITE_PUBLICATION_CATALOG_COUNT,
  ACTQL_LOCAL_SQLITE_PUBLICATION_READ_CATALOG,
  ACTQL_SQLITE_STRINGIFY(ACTQL_LOCAL_SQLITE_PUBLICATION_APPLICATION_ID),
  "PRAGMA main.application_id=" ACTQL_SQLITE_STRINGIFY(ACTQL_LOCAL_SQLITE_PUBLICATION_APPLICATION_ID)
};

static bool actql_local_catalog_scope(actql_native_sqlite_database *database) {
  return database != NULL && database->opened && database->database != NULL &&
    actql_database_library_available(database->library) &&
    !database->transaction_fenced && database->lookup_generation == 0 &&
    !database->record_read_in_use && database->journal_batch_statement == NULL &&
    !database->library->get_autocommit(database->database);
}

static bool actql_local_journal_catalog_scope(actql_native_sqlite_database *database) {
  return actql_local_catalog_scope(database) && database->store_operation == NULL &&
    !database->publication_catalog_bootstrap &&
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

static int actql_observe_local_catalog(actql_native_sqlite_database *database,
    const actql_local_catalog_profile *profile, bool empty) {
  sqlite3_stmt *statement = NULL;
  actql_native_sqlite_library *library = database->library;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, library->prepare_v2)(
    database->database, profile->query, -1, &statement, NULL);
  bool seen[ACTQL_LOCAL_SQLITE_COMBINED_CATALOG_COUNT >= ACTQL_LOCAL_SQLITE_PUBLICATION_CATALOG_COUNT
    ? ACTQL_LOCAL_SQLITE_COMBINED_CATALOG_COUNT : ACTQL_LOCAL_SQLITE_PUBLICATION_CATALOG_COUNT] = {false};
  size_t matches = 0;
  if (code == SQLITE_OK) {
    while ((code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, library->step)(statement)) == SQLITE_ROW) {
      if (empty) {
        code = SQLITE_MISMATCH;
        break;
      }
      size_t index;
      for (index = 0; index < profile->count; index++) {
        const actql_local_sqlite_catalog_entry *entry = &profile->entries[index];
        if (!seen[index] && actql_catalog_matches_column(library, statement, 1, entry->name) &&
            actql_catalog_matches_column(library, statement, 0, entry->kind) &&
            actql_catalog_matches_column(library, statement, 2, entry->table) &&
            actql_catalog_matches_column(library, statement, 3, entry->ddl)) break;
      }
      if (index == profile->count) {
        code = SQLITE_MISMATCH;
        break;
      }
      seen[index] = true;
      matches++;
    }
  }
  if (code == SQLITE_DONE)
    code = matches == (empty ? 0 : profile->count) ? SQLITE_OK : SQLITE_MISMATCH;
  if (statement != NULL) {
    int finalize = library->finalize(statement);
    if (code == SQLITE_OK) code = finalize;
  }
  return code;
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

static int actql_initialize_local_catalog(actql_native_sqlite_database *database,
    const actql_local_catalog_profile *profile) {
  database->journal_catalog_initial_write = false;
  actql_clear_result(database);
  int code = actql_pragma_text_result(database, "PRAGMA main.application_id", "0");
  if (code != SQLITE_OK) return code;
  code = actql_observe_local_catalog(database, profile, true);
  if (code != SQLITE_OK) return code;
  for (size_t index = 0; index < profile->count; index++) {
    code = actql_exec(database, profile->entries[index].ddl);
    if (code != SQLITE_OK) return code;
  }
  code = actql_exec(database, profile->assign_application_id);
  if (code == SQLITE_OK) code = actql_local_journal_store_usage(database, true);
  return code;
}

static int actql_read_local_catalog(actql_native_sqlite_database *database,
    const actql_local_catalog_profile *profile) {
  actql_clear_result(database);
  int code = actql_pragma_text_result(database, "PRAGMA main.application_id", profile->application_id);
  if (code == SQLITE_OK) code = actql_observe_local_catalog(database, profile, false);
  if (code == SQLITE_OK) code = actql_local_journal_store_usage(database, false);
  return code;
}

/* One body on the caller's already-issued initial Write. The same Write must
 * carry the original installation rows and choose COMMIT or rollback. */
MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_initialize_local_journal_catalog(
    actql_native_sqlite_database *database) {
  if (!actql_local_journal_catalog_scope(database) || !database->journal_catalog_initial_write ||
      !database->journal_immediate_transaction) return 5;
  int code = actql_initialize_local_catalog(database, &actql_journal_catalog_profile);
  if (code == SQLITE_OK) database->journal_catalog_observed = true;
  return actql_catalog_result(database, code);
}

/* Observe only within the caller's selected Read, after its first SQLite
 * data-version observation. Private inspection copies keep their heap WAL. */
MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_read_local_journal_catalog(
    actql_native_sqlite_database *database) {
  if (!actql_local_journal_catalog_scope(database)) return 5;
  int code = actql_read_local_catalog(database, &actql_journal_catalog_profile);
  if (code == SQLITE_OK && database->journal_inspection_observer != NULL &&
      database->journal_inspection_observer(database->database) != ACTQL_SQLITE_COMPONENT_OK)
    code = SQLITE_MISMATCH;
  if (code == SQLITE_OK) database->journal_catalog_observed = true;
  return actql_catalog_result(database, code);
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_initialize_local_publication_catalog(
    actql_native_sqlite_database *database) {
  bool adopting = actql_local_catalog_scope(database) && database->publication_catalog_bootstrap &&
    database->store_operation == NULL && database->journal_shared_wal != NULL;
  if ((!adopting && !actql_local_publication_catalog_scope(database)) ||
      !database->journal_catalog_initial_write || !database->journal_immediate_transaction) return 5;
  return actql_catalog_result(database, actql_initialize_local_catalog(database, &actql_publication_catalog_profile));
}

MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_read_local_publication_catalog(
    actql_native_sqlite_database *database) {
  if (!actql_local_publication_catalog_scope(database)) return 5;
  return actql_catalog_result(database, actql_read_local_catalog(database, &actql_publication_catalog_profile));
}

/* Validate only through the existing private read-only heap-index route.
 * The live AQLP store has an independent operation, stamp and catalog gate. */
MOONBIT_FFI_EXPORT int32_t actql_native_sqlite_inspect_local_publication_catalog(
    actql_native_sqlite_database *database) {
  if (!actql_local_catalog_scope(database) || database->journal_inspection_observer == NULL ||
      database->store_operation != NULL || database->journal_shared_wal != NULL) return 5;
  int code = actql_read_local_catalog(database, &actql_publication_catalog_profile);
  if (code == SQLITE_OK &&
      database->journal_inspection_observer(database->database) != ACTQL_SQLITE_COMPONENT_OK)
    code = SQLITE_MISMATCH;
  return actql_catalog_profile_result(database, code, true);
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
