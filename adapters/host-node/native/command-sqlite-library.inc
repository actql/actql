extern void *actql_native_sqlite_load_command_component(
    moonbit_bytes_t, int32_t, int32_t, int64_t,
    actql_native_observed_component_member *);
extern int32_t actql_native_sqlite_library_ready(void *);
extern int32_t actql_native_sqlite_library_close_checked(void *);

static bool retain_sqlite_shell(napi_env env, backing_handle *shell,
                                napi_value shell_value, napi_value owner_value,
                                void *owner) {
    if (napi_create_reference(env, owner_value, 1, &shell->component_owner_ref) != napi_ok)
        return false;
    if (napi_create_reference(env, shell_value, 1, &shell->retained) != napi_ok) {
        (void)napi_delete_reference(env, shell->component_owner_ref);
        shell->component_owner_ref = NULL;
        return false;
    }
    shell->component_owner = owner;
    return true;
}

static void release_sqlite_shell(napi_env env, backing_handle *shell) {
    (void)napi_delete_reference(env, shell->component_owner_ref);
    (void)napi_delete_reference(env, shell->retained);
    shell->component_owner_ref = NULL;
    shell->retained = NULL;
    shell->component_owner = NULL;
}

static napi_value component_owner_open(napi_env env, napi_callback_info info) {
    napi_value args[1];
    char scratch[4097];
    size_t length, copied;
    if (!read_arguments(env, info, 1, args) ||
        napi_get_value_string_utf8(env, args[0], NULL, 0, &length) != napi_ok ||
        length == 0 || length >= sizeof(scratch) ||
        napi_get_value_string_utf8(env, args[0], scratch, sizeof(scratch), &copied) != napi_ok ||
        copied != length || memchr(scratch, 0, length))
        return invalid_argument(env);
    backing_handle *handle;
    napi_value result = prepare_handle(env, HANDLE_COMPONENT_OWNER, &handle);
    if (!result) return NULL;
    handle->original = actql_node_command_component_owner_create(scratch);
    if (!handle->original) {
        napi_throw_error(env, NULL, "Could not allocate component owner");
        return NULL;
    }
    return result;
}

static napi_value component_owner_close(napi_env env, napi_callback_info info) {
    napi_value args[1];
    backing_handle *handle;
    if (!read_arguments(env, info, 1, args) ||
        !(handle = get_handle(env, args[0], HANDLE_COMPONENT_OWNER)))
        return invalid_argument(env);
    if (handle->original &&
        !actql_node_command_component_owner_close(handle->original))
        return return_status(env, 0);
    handle->original = NULL;
    return return_status(env, 1);
}

static napi_value component_owner_status(napi_env env, napi_callback_info info) {
    napi_value args[1];
    backing_handle *owner;
    if (!read_arguments(env, info, 1, args) ||
        !(owner = get_handle(env, args[0], HANDLE_COMPONENT_OWNER)))
        return invalid_argument(env);
    return return_status(env, owner->original != NULL);
}

static napi_value sqlite_load_component(napi_env env, napi_callback_info info) {
    napi_value args[5];
    void *owner;
    backing_handle *member;
    command_byte_view path;
    int32_t ceiling;
    int64_t heap;
    if (!read_arguments(env, info, 5, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, &owner) ||
        !(member = get_handle(env, args[1], HANDLE_COMPONENT_MEMBER)) ||
        !member->original || !component_member_belongs_to(env, member, args[0]) ||
        !read_command_bytes(env, args[2], 4096, &path) ||
        napi_get_value_int32(env, args[3], &ceiling) != napi_ok ||
        !read_int64(env, args[4], &heap))
        return invalid_argument(env);

    backing_handle *library;
    napi_value result = prepare_handle(env, HANDLE_SQLITE_LIBRARY, &library);
    if (!result) return NULL;
    if (!retain_sqlite_shell(env, library, result, args[0], owner))
        return NULL;
    /* The pinned loader borrows path and the physically observed member.
     * It returns the same Library even when it has only partial custody. */
    if (actql_node_command_component_owner_enter(owner)) {
        if (actql_node_command_component_owner_retain(owner)) {
            moonbit_bytes_t encoded = copy_command_bytes(path);
            library->original = actql_native_sqlite_load_command_component(
                encoded, path.length, ceiling, heap, member->original);
            moonbit_decref(encoded);
            if (!library->original) actql_node_command_component_owner_release(owner);
        }
        actql_node_command_component_owner_leave(owner);
    }
    if (!library->original) release_sqlite_shell(env, library);
    return result;
}

static napi_value sqlite_library_status(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *owner;
    backing_handle *library;
    if (!read_arguments(env, info, 2, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, &owner) ||
        !(library = get_handle(env, args[1], HANDLE_SQLITE_LIBRARY)))
        return invalid_argument(env);
    if (!library->original) return return_status(env, 0);
    if (library->component_owner != owner ||
        !actql_node_command_component_owner_enter(owner)) return return_status(env, -1);
    int32_t ready = actql_native_sqlite_library_ready(library->original);
    actql_node_command_component_owner_leave(owner);
    return return_status(env, ready ? 1 : -1);
}

static napi_value sqlite_library_close(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *owner;
    backing_handle *library;
    if (!read_arguments(env, info, 2, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, &owner) ||
        !(library = get_handle(env, args[1], HANDLE_SQLITE_LIBRARY)))
        return invalid_argument(env);
    if (!library->original) return return_status(env, 1);
    if (library->component_owner != owner ||
        !actql_node_command_component_owner_enter(owner)) return return_status(env, 0);
    int32_t closed = actql_native_sqlite_library_close_checked(library->original);
    if (closed) {
        moonbit_decref(library->original);
        library->original = NULL;
        actql_node_command_component_owner_release(owner);
    }
    actql_node_command_component_owner_leave(owner);
    if (closed) release_sqlite_shell(env, library);
    return return_status(env, closed);
}
