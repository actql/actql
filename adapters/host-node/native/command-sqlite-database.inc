extern void *actql_native_sqlite_open_owned_shared_journal(
    void *, moonbit_bytes_t, int32_t, uint64_t, uint64_t, int64_t, int64_t,
    int32_t, int32_t);
extern int32_t actql_native_sqlite_database_ready(void *);
extern int32_t actql_native_sqlite_close_checked(void *);
extern bool actql_native_sqlite_shared_profile_observe(
    void *, moonbit_bytes_t, moonbit_bytes_t);
extern bool actql_native_sqlite_shared_profile_exec(void *, moonbit_bytes_t);
extern void actql_native_sqlite_shared_profile_finish(void *, bool, bool);
extern int32_t actql_native_sqlite_database_borrow_result_body(
    void *, const uint8_t **, int32_t *);

static bool read_uint64(napi_env env, napi_value value, uint64_t *out) {
    bool exact = false;
    return napi_get_value_bigint_uint64(env, value, out, &exact) == napi_ok && exact;
}

static backing_handle *sqlite_database_arguments(
    napi_env env, napi_callback_info info, size_t count, napi_value *args,
    void **owner) {
    if (!read_arguments(env, info, count, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, owner)) return NULL;
    return get_handle(env, args[1], HANDLE_SQLITE_DATABASE);
}

static bool enter_sqlite_database(backing_handle *database, void *owner) {
    return database->original && database->component_owner == owner &&
        actql_node_command_component_owner_enter(owner);
}

static bool read_sql_text(napi_env env, napi_value argument, command_byte_view *out) {
    return read_command_bytes(env, argument, INT32_MAX, out) &&
        ((const uint8_t *)out->data)[out->length - 1] == 0;
}

static napi_value sqlite_open_journal(napi_env env, napi_callback_info info) {
    napi_value args[9];
    void *owner;
    backing_handle *library;
    command_byte_view path;
    uint64_t device, inode;
    int64_t maximum, wal;
    bool existing;
    int32_t busy_timeout;
    if (!read_arguments(env, info, 9, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, &owner) ||
        !(library = get_handle(env, args[1], HANDLE_SQLITE_LIBRARY)) ||
        !library->original || library->component_owner != owner ||
        !read_command_bytes(env, args[2], 4096, &path) ||
        !read_uint64(env, args[3], &device) || !read_uint64(env, args[4], &inode) ||
        !read_int64(env, args[5], &maximum) || !read_int64(env, args[6], &wal) ||
        napi_get_value_bool(env, args[7], &existing) != napi_ok ||
        napi_get_value_int32(env, args[8], &busy_timeout) != napi_ok)
        return invalid_argument(env);

    backing_handle *database;
    napi_value result = prepare_handle(env, HANDLE_SQLITE_DATABASE, &database);
    if (!result || !retain_sqlite_shell(env, database, result, args[0], owner))
        return NULL;
    if (actql_node_command_component_owner_enter(owner)) {
        if (actql_node_command_component_owner_retain(owner)) {
            moonbit_bytes_t bytes = copy_command_bytes(path);
            database->original = actql_native_sqlite_open_owned_shared_journal(
                library->original, bytes, path.length, device, inode,
                maximum, wal, existing, busy_timeout);
            moonbit_decref(bytes);
            if (!database->original) actql_node_command_component_owner_release(owner);
        }
        actql_node_command_component_owner_leave(owner);
    }
    if (!database->original) release_sqlite_shell(env, database);
    return result;
}

static napi_value sqlite_database_ready(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *owner;
    backing_handle *database = sqlite_database_arguments(env, info, 2, args, &owner);
    if (!database) return invalid_argument(env);
    if (!database->original) return return_status(env, 0);
    if (!enter_sqlite_database(database, owner)) return return_status(env, -1);
    int32_t ready = actql_native_sqlite_database_ready(database->original);
    actql_node_command_component_owner_leave(owner);
    return return_status(env, ready ? 1 : -1);
}

static napi_value sqlite_close_database(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *owner;
    backing_handle *database = sqlite_database_arguments(env, info, 2, args, &owner);
    if (!database) return invalid_argument(env);
    if (!database->original) return return_status(env, 1);
    if (!enter_sqlite_database(database, owner)) return return_status(env, 0);
    int32_t closed = actql_native_sqlite_close_checked(database->original);
    if (closed) {
        moonbit_decref(database->original);
        database->original = NULL;
        actql_node_command_component_owner_release(owner);
    }
    actql_node_command_component_owner_leave(owner);
    if (closed) release_sqlite_shell(env, database);
    return return_status(env, closed);
}

static napi_value sqlite_profile_observe(napi_env env, napi_callback_info info) {
    napi_value args[4];
    command_byte_view sql, expected;
    void *owner;
    backing_handle *database = sqlite_database_arguments(env, info, 4, args, &owner);
    if (!database || !read_sql_text(env, args[2], &sql) ||
        !read_sql_text(env, args[3], &expected)) return invalid_argument(env);
    if (!enter_sqlite_database(database, owner)) return return_status(env, 0);
    moonbit_bytes_t sql_bytes = copy_command_bytes(sql);
    moonbit_bytes_t expected_bytes = copy_command_bytes(expected);
    bool observed = actql_native_sqlite_shared_profile_observe(
        database->original, sql_bytes, expected_bytes);
    moonbit_decref(expected_bytes);
    moonbit_decref(sql_bytes);
    actql_node_command_component_owner_leave(owner);
    return return_status(env, observed);
}

static napi_value sqlite_profile_exec(napi_env env, napi_callback_info info) {
    napi_value args[3];
    command_byte_view sql;
    void *owner;
    backing_handle *database = sqlite_database_arguments(env, info, 3, args, &owner);
    if (!database || !read_sql_text(env, args[2], &sql))
        return invalid_argument(env);
    if (!enter_sqlite_database(database, owner)) return return_status(env, 0);
    moonbit_bytes_t bytes = copy_command_bytes(sql);
    bool executed = actql_native_sqlite_shared_profile_exec(database->original, bytes);
    moonbit_decref(bytes);
    actql_node_command_component_owner_leave(owner);
    return return_status(env, executed);
}

static napi_value sqlite_profile_finish(napi_env env, napi_callback_info info) {
    napi_value args[4];
    void *owner;
    bool admitted, fresh;
    backing_handle *database = sqlite_database_arguments(env, info, 4, args, &owner);
    if (!database || napi_get_value_bool(env, args[2], &admitted) != napi_ok ||
        napi_get_value_bool(env, args[3], &fresh) != napi_ok)
        return invalid_argument(env);
    if (!enter_sqlite_database(database, owner)) return return_status(env, 0);
    actql_native_sqlite_shared_profile_finish(database->original, admitted, fresh);
    actql_node_command_component_owner_leave(owner);
    return return_status(env, 1);
}

static napi_value sqlite_read_body(napi_env env, napi_callback_info info) {
    napi_value args[2], buffer, result = NULL;
    void *owner, *destination;
    const uint8_t *body;
    int32_t length;
    backing_handle *database = sqlite_database_arguments(env, info, 2, args, &owner);
    if (!database || !enter_sqlite_database(database, owner)) return invalid_argument(env);
    bool observed = actql_native_sqlite_database_borrow_result_body(
        database->original, &body, &length);
    if (!observed) {
        (void)napi_get_null(env, &result);
    } else if (napi_create_arraybuffer(env, (size_t)length, &destination, &buffer) == napi_ok) {
        if (length) memcpy(destination, body, (size_t)length);
        if (napi_create_typedarray(env, napi_uint8_array, (size_t)length, buffer, 0, &result) != napi_ok)
            result = NULL;
    }
    actql_node_command_component_owner_leave(owner);
    return result;
}
