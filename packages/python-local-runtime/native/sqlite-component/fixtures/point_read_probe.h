/* Observe one selected SQLite statement on the original connection. */
typedef struct {
    int status;
    int finished;
    int64_t revision;
    int32_t extent;
} point_read_observation;

static inline point_read_observation observe_point_read(
    actql_native_sqlite_database *database,
    moonbit_bytes_t scope, int32_t scope_length, moonbit_bytes_t key, int32_t key_length,
    int64_t copy_limit) {
    static const char sql[] = "SELECT revision, body FROM actql_records "
        "WHERE namespace = ?1 AND record_key = ?2";
    point_read_observation row = {0};
    row.status = actql_native_sqlite_record_cursor_open(database,
        (moonbit_bytes_t)sql, sizeof(sql) - 1, 1);
    if (row.status != 0) return row;
    row.status = actql_native_sqlite_record_cursor_bind_text(database, 1, scope, scope_length);
    if (row.status == 0)
        row.status = actql_native_sqlite_record_cursor_bind_text(database, 2, key, key_length);
    if (row.status == 0) row.status = actql_native_sqlite_record_cursor_step(database);
    if (row.status == 0) {
        row.revision = actql_native_sqlite_record_cursor_integer(database, 0);
        row.extent = actql_native_sqlite_record_cursor_extent(database, 1);
        if (row.extent >= 0 && row.extent <= copy_limit)
            row.status = actql_native_sqlite_record_cursor_copy(database, -1, 1, row.extent);
    }
    row.finished = actql_native_sqlite_record_cursor_finish(database);
    return row;
}
