/* Seed test rows through the same physical port as the Native adapter. */
static inline void seed_record(actql_native_sqlite_database *db,
    moonbit_bytes_t namespace_bytes, int32_t namespace_length,
    moonbit_bytes_t key, int32_t key_length,
    moonbit_bytes_t body, int32_t body_length) {
    static const char sql[] = "INSERT INTO actql_records(namespace, record_key, revision, body) "
        "VALUES(?1, ?2, 0, ?3)";
    int64_t raw[5] = {0};
    actql_native_sqlite_record_write_clear_result(db);
    actql_native_sqlite_record_write(db, (moonbit_bytes_t)sql, sizeof(sql) - 1,
        namespace_bytes, namespace_length, key, key_length, body, body_length, 3,
        0, 0, false, raw);
    assert(raw[0] == SQLITE_DONE && raw[1] == SQLITE_OK && raw[2] == 1 && raw[3] == 1);
}
