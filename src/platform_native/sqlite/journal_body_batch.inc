/* One SELECT and one SQLite statement lifetime per selected batch. All
 * identifiers belong to the installed schema. Only placeholders are assembled
 * at run time, and actual selector data never enters the SQL text. */
enum { ACTQL_JOURNAL_BATCH_SLOTS = 32 };

static bool actql_batch_sql_append(char *sql, size_t size, size_t *used,
                                  const char *fragment) {
  size_t bytes = strlen(fragment);
  if (bytes >= size - *used) return false;
  memcpy(sql + *used, fragment, bytes + 1);
  *used += bytes;
  return true;
}

static bool actql_batch_sql_values(char *sql, size_t size, size_t *used,
                                  int count, bool targets) {
  if (count == 0)
    return actql_batch_sql_append(sql, size, used, "SELECT NULL,NULL,NULL,NULL WHERE 0");
  if (!actql_batch_sql_append(sql, size, used, "VALUES ")) return false;
  for (int i = 0; i < count; i++) {
    char row[24];
    int length = targets ? snprintf(row, sizeof(row), "%s(%d,?,?,?)", i ? "," : "", i)
                        : snprintf(row, sizeof(row), "%s(?,?,?,?)", i ? "," : "");
    if (length < 0 || (size_t)length >= sizeof(row) ||
        !actql_batch_sql_append(sql, size, used, row)) return false;
  }
  return true;
}

int32_t actql_native_sqlite_journal_batch_prepare(
    actql_native_sqlite_database *database, int32_t targets, int32_t guards,
    int64_t maximum, int64_t base_bytes, int64_t slot_bytes) {
  if (database == NULL || database->database == NULL || !database->opened ||
      !actql_database_library_available(database->library)) return 5;
  if (database->transaction_fenced || database->lookup_generation != 0 ||
      database->record_read_in_use || database->journal_batch_statement != NULL) return 3;
  if (targets < 0 || targets > ACTQL_JOURNAL_BATCH_SLOTS ||
      guards < 0 || guards > ACTQL_JOURNAL_BATCH_SLOTS || maximum < 0 ||
      base_bytes < 0 || base_bytes > INT32_MAX || slot_bytes < 0 || slot_bytes > INT32_MAX)
    return 4;
  static const char tail[] =
    "),matched(ok) AS MATERIALIZED (SELECT NOT EXISTS ("
    "SELECT 1 FROM guards g LEFT JOIN main.actql_records r "
    "ON r.namespace=g.ns AND r.record_key=g.k "
    "WHERE r.revision IS NOT g.rev OR typeof(r.revision)<>'integer' "
    "OR typeof(r.body)<>'blob' OR r.body IS NOT g.body)),"
    "raw AS MATERIALIZED (SELECT w.ord,w.ns,w.k,w.cap,r.revision AS rev,"
    "length(r.body) AS extent,typeof(r.body) AS storage,typeof(r.revision) AS rev_storage, "
    "r.record_key IS NOT NULL AS present "
    "FROM wanted w LEFT JOIN main.actql_records r ON r.namespace=w.ns AND r.record_key=w.k),"
    "observed AS MATERIALIZED (SELECT raw.*, CASE "
    "WHEN NOT present THEN 1 "
    "WHEN rev_storage<>'integer' OR rev<0 OR storage<>'blob' OR extent>2147483647 THEN 7 "
    "WHEN extent>cap THEN 4 ELSE 0 END AS status FROM raw),"
    "terminal(ord) AS (SELECT min(ord) FROM observed WHERE status NOT IN (0,1)),"
    "prefix AS MATERIALIZED (SELECT o.* FROM observed o CROSS JOIN terminal t "
    "WHERE t.ord IS NULL OR o.ord<=t.ord),"
    "geometry(n) AS MATERIALIZED (SELECT ?+coalesce(sum(?+CASE WHEN status=0 "
    "THEN extent+length(CAST(k AS BLOB)) ELSE 0 END),0) FROM prefix),"
    "admitted(ok,n) AS MATERIALIZED (SELECT matched.ok,geometry.n FROM matched CROSS JOIN geometry) "
    "SELECT a.ok,a.n,coalesce(p.ord,-1),p.status,p.rev,p.extent,"
    "CASE WHEN p.status=0 THEN r.body END "
    "FROM admitted a LEFT JOIN prefix p ON a.ok AND a.n<=? "
    "LEFT JOIN main.actql_records r ON p.status=0 AND r.namespace=p.ns AND r.record_key=p.k "
    "ORDER BY p.ord";
  char sql[4096] = "";
  size_t used = 0;
  if (!actql_batch_sql_append(sql, sizeof(sql), &used, "WITH wanted(ord,ns,k,cap) AS (") ||
      !actql_batch_sql_values(sql, sizeof(sql), &used, targets, true) ||
      !actql_batch_sql_append(sql, sizeof(sql), &used, "),guards(ns,k,rev,body) AS (") ||
      !actql_batch_sql_values(sql, sizeof(sql), &used, guards, false) ||
      !actql_batch_sql_append(sql, sizeof(sql), &used, tail)) return 4;
  actql_clear_result(database);
  sqlite3_stmt *statement = NULL;
  int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_QUERY, database->library->prepare_v2)(
      database->database, sql, -1, &statement, NULL);
  const int last = targets * 3 + guards * 4;
  if (code == SQLITE_OK) code = database->library->bind_int64(statement, last + 1, base_bytes);
  if (code == SQLITE_OK) code = database->library->bind_int64(statement, last + 2, slot_bytes);
  if (code == SQLITE_OK) code = database->library->bind_int64(statement, last + 3, maximum);
  if (code != SQLITE_OK) {
    actql_database_error(database, "prepare bounded journal batch failed");
    if (statement != NULL) database->library->finalize(statement);
    return actql_operation_code(code);
  }
  database->journal_batch_statement = statement;
  database->journal_batch_row_ready = false;
  return 0;
}

/* SQLite calls this after finalize or any failed non-NULL blob bind. */
static void actql_release_batch_bound_body(void *body) {
  moonbit_decref(body);
}

int32_t actql_native_sqlite_journal_batch_bind(
    actql_native_sqlite_database *database, int32_t first,
    moonbit_bytes_t ns, int32_t ns_length, moonbit_bytes_t key, int32_t key_length,
    int64_t value, moonbit_bytes_t exact, int32_t exact_length) {
  if (database == NULL || database->journal_batch_statement == NULL) return 5;
  if (first < 1 || first > ACTQL_JOURNAL_BATCH_SLOTS * 7 ||
      ns_length < 1 || ns_length > 512 || key_length < 1 || key_length > 512 ||
      value < 0 || exact_length < -1) return 4;
  sqlite3_stmt *statement = database->journal_batch_statement;
  int result = actql_bind_key(database, statement, first, ns, ns_length,
      first + 1, key, key_length);
  if (result != 0) return result;
  int code = database->library->bind_int64(statement, first + 2, value);
  if (code == SQLITE_OK && exact_length >= 0) {
    if (exact == NULL) return 4;
    /* Keep the admitted original alive for SQLite without a second copy. */
    moonbit_incref(exact);
    code = database->library->bind_blob(statement, first + 3, exact, exact_length,
        actql_release_batch_bound_body);
  }
  if (code == SQLITE_OK) return 0;
  actql_database_error(database, "bind original journal batch selector failed");
  return actql_operation_code(code);
}

int32_t actql_native_sqlite_journal_batch_step(actql_native_sqlite_database *database) {
  if (database == NULL || database->journal_batch_statement == NULL) return 5;
  const int code = ACTQL_NATIVE_TIMED_CALL(ACTQL_NATIVE_COUNT_SQL_STEP, database->library->step)(
      database->journal_batch_statement);
  database->journal_batch_row_ready = code == SQLITE_ROW;
  if (code == SQLITE_ROW) return 0;
  if (code == SQLITE_DONE) return 1;
  actql_database_error(database, "read bounded original journal batch failed");
  return actql_operation_code(code);
}

int64_t actql_native_sqlite_journal_batch_field(
    actql_native_sqlite_database *database, int32_t column) {
  if (database == NULL || !database->journal_batch_row_ready || column < 0 || column > 5) return -1;
  return database->library->column_int64(database->journal_batch_statement, column);
}

moonbit_bytes_t actql_native_sqlite_journal_batch_body(actql_native_sqlite_database *database) {
  if (database == NULL || !database->journal_batch_row_ready ||
      actql_native_sqlite_journal_batch_field(database, 2) < 0 ||
      actql_native_sqlite_journal_batch_field(database, 3) != 0) return actql_copy_bytes(NULL, 0);
  sqlite3_stmt *statement = database->journal_batch_statement;
  const void *bytes = database->library->column_blob(statement, 6);
  const int length = database->library->column_bytes(statement, 6);
  if (length <= 0 || bytes == NULL ||
      length != actql_native_sqlite_journal_batch_field(database, 5)) return actql_copy_bytes(NULL, 0);
  return actql_copy_bytes(bytes, length);
}

int32_t actql_native_sqlite_journal_batch_finish(actql_native_sqlite_database *database) {
  if (database == NULL || database->journal_batch_statement == NULL) return 5;
  sqlite3_stmt *statement = database->journal_batch_statement;
  database->journal_batch_statement = NULL;
  database->journal_batch_row_ready = false;
  const int code = database->library->finalize(statement);
  if (code == SQLITE_OK) return 0;
  actql_database_error(database, "finalize original journal batch failed");
  return actql_operation_code(code);
}
