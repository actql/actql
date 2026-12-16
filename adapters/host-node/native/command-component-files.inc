extern void *actql_native_filesystem_acquire_current_root(
    moonbit_bytes_t, int32_t, int32_t);
extern int32_t actql_native_filesystem_acquisition_status(void *);
extern int32_t actql_native_filesystem_acquisition_has_original(void *);
extern void *actql_native_filesystem_acquisition_root(void *);
extern int32_t actql_native_filesystem_root_close_dispatch(void *);
extern void *actql_native_filesystem_observe_file(
    void *, moonbit_bytes_t, int32_t);
extern int32_t actql_native_filesystem_observed_file_kind(void *);
extern void *actql_native_filesystem_observed_component_member(
    void *, void *, moonbit_bytes_t, int32_t, int32_t,
    moonbit_bytes_t, moonbit_bytes_t, moonbit_bytes_t);
extern int32_t actql_native_filesystem_bind_component_runtime(
    void *, const void *);
extern int32_t actql_native_filesystem_component_runtime_read_current(
    const void *, void *);

typedef struct {
    const void *data;
    int32_t length;
} command_byte_view;

static bool read_command_bytes(napi_env env, napi_value value, size_t maximum,
                               command_byte_view *out) {
    napi_typedarray_type kind;
    void *data;
    size_t length;
    if (napi_get_typedarray_info(env, value, &kind, &length, &data, NULL, NULL) != napi_ok ||
        kind != napi_uint8_array || !data || length == 0 || length > maximum)
        return false;
    *out = (command_byte_view){data, (int32_t)length};
    return true;
}

static moonbit_bytes_t copy_command_bytes(command_byte_view selected) {
    moonbit_bytes_t bytes = moonbit_make_bytes(selected.length, 0);
    memcpy(bytes, selected.data, (size_t)selected.length);
    return bytes;
}

static napi_value component_root_acquire(napi_env env, napi_callback_info info) {
    napi_value args[2];
    command_byte_view path;
    int32_t ceiling;
    if (!read_arguments(env, info, 2, args) ||
        !read_command_bytes(env, args[0], 4096, &path) ||
        napi_get_value_int32(env, args[1], &ceiling) != napi_ok)
        return invalid_argument(env);
    backing_handle *acquisition;
    napi_value result = prepare_handle(env, HANDLE_ROOT_ACQUISITION, &acquisition);
    if (!result) return NULL;
    moonbit_bytes_t bytes = copy_command_bytes(path);
    acquisition->original = actql_native_filesystem_acquire_current_root(
        bytes, path.length, ceiling);
    moonbit_decref(bytes);
    return result;
}

static napi_value component_root_acquisition_status(
    napi_env env, napi_callback_info info) {
    napi_value args[1];
    void *acquisition;
    if (!read_arguments(env, info, 1, args) ||
        !read_handle(env, args[0], HANDLE_ROOT_ACQUISITION, &acquisition))
        return invalid_argument(env);
    return return_status(env, actql_native_filesystem_acquisition_status(acquisition));
}

static void release_component_handle(napi_env env, backing_handle *handle) {
    if (handle->original) {
        moonbit_decref(handle->original);
        handle->original = NULL;
    }
    if (handle->component_owner_ref) {
        (void)napi_delete_reference(env, handle->component_owner_ref);
        handle->component_owner_ref = NULL;
    }
}

static napi_value component_root_take_original(napi_env env, napi_callback_info info) {
    napi_value args[1], empty;
    backing_handle *acquisition;
    if (!read_arguments(env, info, 1, args) ||
        !(acquisition = get_handle(env, args[0], HANDLE_ROOT_ACQUISITION)) ||
        !acquisition->original)
        return invalid_argument(env);
    if (!actql_native_filesystem_acquisition_has_original(acquisition->original)) {
        release_component_handle(env, acquisition);
        return napi_get_null(env, &empty) == napi_ok ? empty : NULL;
    }
    backing_handle *root;
    napi_value result = prepare_handle(env, HANDLE_ROOT, &root);
    if (!result) return NULL;
    root->original = actql_native_filesystem_acquisition_root(acquisition->original);
    release_component_handle(env, acquisition);
    return result;
}

static napi_value component_root_close(napi_env env, napi_callback_info info) {
    napi_value args[1];
    backing_handle *root;
    if (!read_arguments(env, info, 1, args) ||
        !(root = get_handle(env, args[0], HANDLE_ROOT))) return invalid_argument(env);
    if (!root->original) return return_status(env, 0);
    int32_t status = actql_native_filesystem_root_close_dispatch(root->original);
    if (status == 0) release_component_handle(env, root);
    return return_status(env, status);
}

static napi_value component_file_observe(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *root;
    command_byte_view name;
    if (!read_arguments(env, info, 2, args) ||
        !read_handle(env, args[0], HANDLE_ROOT, &root) ||
        !read_command_bytes(env, args[1], 128, &name)) return invalid_argument(env);
    backing_handle *stat;
    napi_value result = prepare_handle(env, HANDLE_FILE_WITNESS, &stat);
    if (!result) return NULL;
    moonbit_bytes_t bytes = copy_command_bytes(name);
    stat->original = actql_native_filesystem_observe_file(root, bytes, name.length);
    moonbit_decref(bytes);
    return result;
}

static napi_value component_file_kind(napi_env env, napi_callback_info info) {
    napi_value args[1];
    void *stat;
    if (!read_arguments(env, info, 1, args) ||
        !read_handle(env, args[0], HANDLE_FILE_WITNESS, &stat))
        return invalid_argument(env);
    return return_status(env, actql_native_filesystem_observed_file_kind(stat));
}

static napi_value component_member_observe(napi_env env, napi_callback_info info) {
    napi_value args[7];
    void *root, *stat;
    command_byte_view name, source, manifest, digest;
    int32_t kind;
    if (!read_arguments(env, info, 7, args) ||
        !read_handle(env, args[0], HANDLE_ROOT, &root) ||
        !read_handle(env, args[1], HANDLE_FILE_WITNESS, &stat) ||
        !read_command_bytes(env, args[2], 128, &name) ||
        napi_get_value_int32(env, args[3], &kind) != napi_ok ||
        !read_command_bytes(env, args[4], 40, &source) ||
        !read_command_bytes(env, args[5], 64, &manifest) ||
        !read_command_bytes(env, args[6], 64, &digest))
        return invalid_argument(env);
    backing_handle *member;
    napi_value result = prepare_handle(env, HANDLE_COMPONENT_MEMBER, &member);
    if (!result) return NULL;
    moonbit_bytes_t name_bytes = copy_command_bytes(name);
    moonbit_bytes_t source_bytes = copy_command_bytes(source);
    moonbit_bytes_t manifest_bytes = copy_command_bytes(manifest);
    moonbit_bytes_t digest_bytes = copy_command_bytes(digest);
    member->original = actql_native_filesystem_observed_component_member(
        root, stat, name_bytes, name.length, kind, source_bytes, manifest_bytes, digest_bytes);
    moonbit_decref(digest_bytes);
    moonbit_decref(manifest_bytes);
    moonbit_decref(source_bytes);
    moonbit_decref(name_bytes);
    return result;
}

static napi_value component_member_bind(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *owner;
    backing_handle *member;
    if (!read_arguments(env, info, 2, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, &owner) ||
        !(member = get_handle(env, args[1], HANDLE_COMPONENT_MEMBER)) ||
        !member->original) return invalid_argument(env);
    if (member->component_owner_ref) return return_status(env, 0);
    if (napi_create_reference(env, args[0], 1, &member->component_owner_ref) != napi_ok)
        return NULL;
    int32_t bound = actql_native_filesystem_bind_component_runtime(member->original, owner);
    if (!bound) {
        (void)napi_delete_reference(env, member->component_owner_ref);
        member->component_owner_ref = NULL;
    }
    return return_status(env, bound);
}

static bool component_member_belongs_to(napi_env env, backing_handle *member,
                                        napi_value owner) {
    napi_value original;
    bool equal;
    return member->component_owner_ref &&
        napi_get_reference_value(env, member->component_owner_ref, &original) == napi_ok &&
        napi_strict_equals(env, original, owner, &equal) == napi_ok && equal;
}

static napi_value component_member_runtime_current(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *owner;
    backing_handle *member;
    if (!read_arguments(env, info, 2, args) ||
        !read_handle(env, args[0], HANDLE_COMPONENT_OWNER, &owner) ||
        !(member = get_handle(env, args[1], HANDLE_COMPONENT_MEMBER)))
        return invalid_argument(env);
    return return_status(env, member->original &&
        component_member_belongs_to(env, member, args[0]) &&
        actql_native_filesystem_component_runtime_read_current(owner, member->original));
}

static napi_value component_file_release(napi_env env, napi_callback_info info) {
    napi_value args[1];
    backing_handle *file;
    if (!read_arguments(env, info, 1, args) ||
        !(file = get_handle(env, args[0], HANDLE_FILE_WITNESS)))
        return invalid_argument(env);
    release_component_handle(env, file);
    return return_status(env, 0);
}

static napi_value component_member_release(napi_env env, napi_callback_info info) {
    napi_value args[1];
    backing_handle *member;
    if (!read_arguments(env, info, 1, args) ||
        !(member = get_handle(env, args[0], HANDLE_COMPONENT_MEMBER)))
        return invalid_argument(env);
    release_component_handle(env, member);
    return return_status(env, 0);
}
