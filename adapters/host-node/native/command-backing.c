/* N-API transport for the existing in-process command backing. The Host
 * owns the originals and calls these synchronous physical operations. */
#include <node_api.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "moonbit.h"
#include <stdlib.h>

#include "../../../src/platform_native/host_bootstrap/command_backing_abi.h"

typedef enum {
    HANDLE_BACKING, HANDLE_EXTENT, HANDLE_LOAN, HANDLE_VIEW, HANDLE_DOMAIN,
    HANDLE_PROJECTION
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
    , HANDLE_COMPONENT_OWNER, HANDLE_COMPONENT_MEMBER, HANDLE_SQLITE_LIBRARY,
    HANDLE_ROOT_ACQUISITION, HANDLE_ROOT, HANDLE_FILE_WITNESS, HANDLE_SQLITE_DATABASE
#endif
} backing_handle_kind;

typedef struct {
    void *original;
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
    backing_handle_kind kind;
    napi_ref component_owner_ref;
    napi_ref retained;
    void *component_owner;
#endif
} backing_handle;

static const napi_type_tag handle_tags[] = {
    { UINT64_C(0x19e1e25024704e61), UINT64_C(0xb7a38f4c00cb0d58) },
    { UINT64_C(0xc765a34b5d6b466e), UINT64_C(0x9fd8edb718112643) },
    { UINT64_C(0x1444ae25eb4b4ba8), UINT64_C(0x89b241f304dcf584) },
    { UINT64_C(0x31fa9360f4664a89), UINT64_C(0x8e06d71dde1c3bba) },
    { UINT64_C(0x79b3bdeff9e84c8f), UINT64_C(0xb117297f42fdafb3) },
    { UINT64_C(0x665d181782644981), UINT64_C(0xab010ac5a40f1a44) },
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
    { UINT64_C(0x5c6764382504491f), UINT64_C(0xa39747bdddf99ca0) },
    { UINT64_C(0xcd8211aba27e47d3), UINT64_C(0xaa76a19f43b6cb1d) },
    { UINT64_C(0xea03ff1bbb1746a8), UINT64_C(0x948f73ee06bbf7aa) },
    { UINT64_C(0xb61f2473c1bc495a), UINT64_C(0xa0833f355c96dc85) },
    { UINT64_C(0x649ba8f28517493b), UINT64_C(0x85c8fe73cf668842) },
    { UINT64_C(0x9ca5f950ad30411c), UINT64_C(0x80107d0d0e6f49d3) },
    { UINT64_C(0x87e835845c194067), UINT64_C(0xa099f25b8eaf89f4) },
#endif
};

#ifdef ACTQL_NODE_SELECTED_COMPONENTS
#include "command-component-owner.h"
#endif

static napi_value invalid_argument(napi_env env) {
    napi_throw_type_error(env, NULL, "Invalid command backing argument");
    return NULL;
}

static bool read_arguments(napi_env env, napi_callback_info info, size_t count,
                           napi_value *arguments) {
    size_t received = count;
    return napi_get_cb_info(env, info, &received, arguments, NULL, NULL) == napi_ok &&
           received == count;
}

static bool read_int64(napi_env env, napi_value value, int64_t *out) {
    bool exact = false;
    return napi_get_value_bigint_int64(env, value, out, &exact) == napi_ok && exact;
}

static bool read_recipe(napi_env env, napi_value value, const unsigned char **out) {
    napi_typedarray_type kind;
    size_t length;
    void *bytes;
    if (napi_get_typedarray_info(env, value, &kind, &length, &bytes, NULL, NULL) != napi_ok ||
        kind != napi_uint8_array || length != 32 || !bytes) return false;
    *out = bytes;
    return true;
}

static backing_handle *get_handle(napi_env env, napi_value value,
                                  backing_handle_kind kind) {
    bool matches = false;
    void *payload = NULL;
    if (napi_check_object_type_tag(env, value, &handle_tags[kind], &matches) != napi_ok ||
        !matches || napi_unwrap(env, value, &payload) != napi_ok) return NULL;
    return payload;
}

static bool read_handle(napi_env env, napi_value value, backing_handle_kind kind,
                        void **out) {
    backing_handle *handle = get_handle(env, value, kind);
    if (!handle) return false;
    *out = handle->original;
    return *out != NULL;
}

static void drop_reference(napi_env env, void *payload, void *hint) {
    (void)env;
    (void)hint;
    backing_handle *handle = payload;
    /* Drop only the wrapper reference. Physical ownership is acknowledged
     * separately by the original C operation. */
    if (handle->original) {
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
        if (handle->kind == HANDLE_COMPONENT_OWNER) {
            /* Close only an owner with every attempted module release already
             * acknowledged. A missing acknowledgment retains the original. */
            (void)actql_node_command_component_owner_close(handle->original);
        } else
#endif
            moonbit_decref(handle->original);
    }
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
    if (handle->component_owner_ref)
        (void)napi_delete_reference(env, handle->component_owner_ref);
#endif
    free(handle);
}

static napi_value prepare_handle(napi_env env, backing_handle_kind kind,
                                 backing_handle **out) {
    napi_value value;
    if (napi_create_object(env, &value) != napi_ok ||
        napi_type_tag_object(env, value, &handle_tags[kind]) != napi_ok) return NULL;
    backing_handle *handle = malloc(sizeof(*handle));
    if (!handle) {
        napi_throw_error(env, NULL, "Could not allocate command backing handle");
        return NULL;
    }
    handle->original = NULL;
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
    handle->kind = kind;
    handle->component_owner_ref = NULL;
    handle->retained = NULL;
    handle->component_owner = NULL;
#endif
    if (napi_wrap(env, value, handle, drop_reference, NULL, NULL) != napi_ok) {
        free(handle);
        return NULL;
    }
    *out = handle;
    return value;
}

static napi_value return_status(napi_env env, int32_t status) {
    napi_value value;
    return napi_create_int32(env, status, &value) == napi_ok ? value : NULL;
}

static napi_value return_int64(napi_env env, int64_t value) {
    napi_value result;
    return napi_create_bigint_int64(env, value, &result) == napi_ok ? result : NULL;
}

/* Direct calls for unary operations all use the same opaque handle tagging. */
#define HANDLE_OPERATION(name, kind, operation, pack) \
    static napi_value name(napi_env env, napi_callback_info info) { \
        napi_value args[1]; \
        void *original; \
        if (!read_arguments(env, info, 1, args) || \
            !read_handle(env, args[0], kind, &original)) return invalid_argument(env); \
        return pack(env, operation(original)); \
    }

HANDLE_OPERATION(backing_status, HANDLE_BACKING, actql_bootstrap_status, return_status)
HANDLE_OPERATION(backing_control_bytes, HANDLE_BACKING, actql_bootstrap_control_bytes, return_int64)
HANDLE_OPERATION(backing_enter, HANDLE_BACKING, actql_bootstrap_enter_scope, return_status)
HANDLE_OPERATION(backing_leave, HANDLE_BACKING, actql_bootstrap_leave_scope, return_status)
HANDLE_OPERATION(backing_close, HANDLE_BACKING, actql_bootstrap_close, return_status)
HANDLE_OPERATION(extent_status, HANDLE_EXTENT, actql_bootstrap_extent_status, return_status)
HANDLE_OPERATION(loan_status, HANDLE_LOAN, actql_bootstrap_region_status, return_status)
HANDLE_OPERATION(view_status, HANDLE_VIEW, actql_bootstrap_view_status, return_status)
HANDLE_OPERATION(projection_status, HANDLE_PROJECTION, actql_bootstrap_projection_status, return_status)
HANDLE_OPERATION(domain_status, HANDLE_DOMAIN, actql_bootstrap_domain_status, return_status)
HANDLE_OPERATION(domain_transfer, HANDLE_DOMAIN, actql_bootstrap_transfer_domain, return_status)
HANDLE_OPERATION(domain_enter, HANDLE_DOMAIN, actql_bootstrap_enter_domain, return_status)
HANDLE_OPERATION(domain_leave, HANDLE_DOMAIN, actql_bootstrap_leave_domain, return_status)
HANDLE_OPERATION(read_status, HANDLE_DOMAIN, actql_bootstrap_read_context_status, return_status)
HANDLE_OPERATION(read_prepare_unbounded, HANDLE_DOMAIN, actql_bootstrap_prepare_read_context, return_status)
HANDLE_OPERATION(read_entered, HANDLE_DOMAIN, actql_bootstrap_read_context_entered, return_status)
HANDLE_OPERATION(read_unentered, HANDLE_DOMAIN, actql_bootstrap_read_context_unentered, return_status)
HANDLE_OPERATION(read_enter, HANDLE_DOMAIN, actql_bootstrap_enter_read_context, return_status)
HANDLE_OPERATION(read_leave, HANDLE_DOMAIN, actql_bootstrap_leave_read_context, return_status)
HANDLE_OPERATION(read_scope, HANDLE_DOMAIN, actql_bootstrap_read_context_scope, return_status)
HANDLE_OPERATION(read_cleanup_scope, HANDLE_DOMAIN, actql_bootstrap_read_context_cleanup_scope, return_status)
HANDLE_OPERATION(read_cleanup_thread, HANDLE_DOMAIN, actql_bootstrap_read_cleanup_thread_current, return_status)
HANDLE_OPERATION(read_finish_failed_entry, HANDLE_DOMAIN, actql_bootstrap_finish_failed_read_entry_cleanup, return_status)
HANDLE_OPERATION(read_close, HANDLE_DOMAIN, actql_bootstrap_close_read_context, return_status)
HANDLE_OPERATION(root_control_enter, HANDLE_BACKING, actql_bootstrap_enter_root_control, return_status)
HANDLE_OPERATION(root_control_leave, HANDLE_BACKING, actql_bootstrap_leave_root_control, return_status)
HANDLE_OPERATION(root_control_close, HANDLE_BACKING, actql_bootstrap_close_root_control, return_status)
HANDLE_OPERATION(root_control_maximum, HANDLE_BACKING, actql_bootstrap_root_control_basis_maximum, return_int64)
HANDLE_OPERATION(root_control_generation, HANDLE_BACKING, actql_bootstrap_root_control_generation, return_int64)

#undef HANDLE_OPERATION

#define HANDLE_INT64_OPERATION(name, kind, operation, pack) \
    static napi_value name(napi_env env, napi_callback_info info) { \
        napi_value args[2]; \
        void *original; \
        int64_t requested; \
        if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], kind, &original) || \
            !read_int64(env, args[1], &requested)) return invalid_argument(env); \
        return pack(env, operation(original, requested)); \
    }

HANDLE_INT64_OPERATION(backing_rounded_bytes, HANDLE_BACKING, actql_bootstrap_rounded_bytes, return_int64)
HANDLE_INT64_OPERATION(root_control_available, HANDLE_BACKING, actql_bootstrap_root_control_available, return_status)
HANDLE_INT64_OPERATION(root_control_finish, HANDLE_BACKING, actql_bootstrap_finish_root_control_cohort, return_int64)

#undef HANDLE_INT64_OPERATION

#define CONTROL_OPERATION(name, operation) \
    static napi_value name(napi_env env, napi_callback_info info) { \
        napi_value args[3]; \
        void *backing; \
        int64_t maximum, requests; \
        if (!read_arguments(env, info, 3, args) || \
            !read_handle(env, args[0], HANDLE_BACKING, &backing) || \
            !read_int64(env, args[1], &maximum) || !read_int64(env, args[2], &requests)) \
            return invalid_argument(env); \
        return return_status(env, operation(backing, maximum, requests)); \
    }

CONTROL_OPERATION(root_control_prepare, actql_bootstrap_prepare_root_control)
CONTROL_OPERATION(root_control_extend, actql_bootstrap_extend_root_control)

#undef CONTROL_OPERATION

static napi_value root_control_quote(napi_env env, napi_callback_info info) {
    napi_value args[4];
    void *backing;
    int64_t maximum, requests;
    int32_t include_context;
    if (!read_arguments(env, info, 4, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_int64(env, args[1], &maximum) || !read_int64(env, args[2], &requests) ||
        napi_get_value_int32(env, args[3], &include_context) != napi_ok) return invalid_argument(env);
    return return_int64(env, actql_bootstrap_root_control_quote(backing, maximum, requests, include_context));
}

static napi_value root_control_scope(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *backing, *domain;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_DOMAIN, &domain)) return invalid_argument(env);
    return return_status(env, actql_bootstrap_request_control_scope(backing, domain));
}

static napi_value backing_control_needed(napi_env env, napi_callback_info info) {
    napi_value args[1];
    int64_t bytes;
    if (!read_arguments(env, info, 1, args) || !read_int64(env, args[0], &bytes))
        return invalid_argument(env);
    return return_int64(env, actql_bootstrap_command_backing_control_necessary_bytes(bytes));
}

static napi_value page_bytes(napi_env env, napi_callback_info info) {
    (void)info;
    return return_int64(env, actql_bootstrap_page_bytes());
}

static napi_value read_context_bytes(napi_env env, napi_callback_info info) {
    (void)info;
    return return_int64(env, actql_bootstrap_read_context_layout_bytes());
}

static napi_value copy_buffer_header_bytes(napi_env env, napi_callback_info info) {
    (void)info;
    return return_int64(env, actql_bootstrap_managed_value_layout(0));
}

static napi_value backing_open(napi_env env, napi_callback_info info) {
    napi_value args[3];
    int64_t bytes, generation;
    const unsigned char *recipe;
    if (!read_arguments(env, info, 3, args) || !read_int64(env, args[0], &bytes) ||
        !read_int64(env, args[1], &generation) || !read_recipe(env, args[2], &recipe))
        return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_BACKING, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_acquire(bytes, generation, recipe);
    return value;
}

static napi_value backing_open_fd(napi_env env, napi_callback_info info) {
    napi_value args[4];
    int32_t fd;
    int64_t bytes, generation;
    const unsigned char *recipe;
    if (!read_arguments(env, info, 4, args) || napi_get_value_int32(env, args[0], &fd) != napi_ok ||
        !read_int64(env, args[1], &bytes) || !read_int64(env, args[2], &generation) ||
        !read_recipe(env, args[3], &recipe)) return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_BACKING, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_acquire_fd(fd, bytes, generation, recipe);
    return value;
}

static napi_value backing_claim(napi_env env, napi_callback_info info) {
    napi_value args[3];
    void *backing;
    int64_t generation;
    const unsigned char *recipe;
    if (!read_arguments(env, info, 3, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_int64(env, args[1], &generation) || !read_recipe(env, args[2], &recipe))
        return invalid_argument(env);
    return return_status(env, actql_bootstrap_claim(backing, generation, recipe));
}

static napi_value extent_open(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *backing;
    int64_t bytes;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_int64(env, args[1], &bytes)) return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_EXTENT, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_allocate_in_process_domain(backing, bytes);
    return value;
}

static napi_value extent_allocate(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *backing;
    int64_t bytes;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_int64(env, args[1], &bytes)) return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_EXTENT, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_allocate(backing, bytes);
    return value;
}

static napi_value extent_close(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *backing, *extent;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent)) return invalid_argument(env);
    return return_status(env, actql_bootstrap_retire(backing, extent));
}

static napi_value loan_acquire(napi_env env, napi_callback_info info, bool in_process) {
    napi_value args[5];
    void *backing, *extent;
    int64_t offset, length;
    bool writable;
    if (!read_arguments(env, info, 5, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent) || !read_int64(env, args[2], &offset) ||
        !read_int64(env, args[3], &length) || napi_get_value_bool(env, args[4], &writable) != napi_ok)
        return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_LOAN, &handle);
    if (!value) return NULL;
    handle->original = in_process
        ? actql_bootstrap_lend_region_in_process(backing, extent, offset, length, writable)
        : actql_bootstrap_lend_region(backing, extent, offset, length, writable);
    return value;
}

static napi_value loan_open(napi_env env, napi_callback_info info) {
    return loan_acquire(env, info, true);
}

static napi_value loan_open_transport(napi_env env, napi_callback_info info) {
    return loan_acquire(env, info, false);
}

static napi_value loan_close(napi_env env, napi_callback_info info) {
    napi_value args[3];
    void *backing, *extent, *loan;
    if (!read_arguments(env, info, 3, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent) || !read_handle(env, args[2], HANDLE_LOAN, &loan))
        return invalid_argument(env);
    return return_status(env, actql_bootstrap_return_region(backing, extent, loan));
}

static napi_value view_open(napi_env env, napi_callback_info info) {
    napi_value args[5];
    void *backing, *extent, *loan;
    int64_t offset, length;
    if (!read_arguments(env, info, 5, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent) || !read_handle(env, args[2], HANDLE_LOAN, &loan) ||
        !read_int64(env, args[3], &offset) || !read_int64(env, args[4], &length))
        return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_VIEW, &handle);
    if (!value) return NULL;
    handle->original =
        actql_bootstrap_view_region_in_process(backing, extent, loan, offset, length);
    return value;
}

static napi_value view_map(napi_env env, napi_callback_info info) {
    napi_value args[6];
    void *backing, *extent, *loan;
    int32_t fd;
    int64_t offset, length;
    if (!read_arguments(env, info, 6, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent) || !read_handle(env, args[2], HANDLE_LOAN, &loan) ||
        napi_get_value_int32(env, args[3], &fd) != napi_ok || !read_int64(env, args[4], &offset) ||
        !read_int64(env, args[5], &length)) return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_VIEW, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_map_region(backing, extent, loan, fd, offset, length);
    return value;
}

static napi_value projection_open(napi_env env, napi_callback_info info) {
    napi_value args[3];
    void *backing, *extent, *loan;
    if (!read_arguments(env, info, 3, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent) || !read_handle(env, args[2], HANDLE_LOAN, &loan))
        return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_PROJECTION, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_project_region(backing, extent, loan);
    return value;
}

static napi_value projection_scalar(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *projection;
    int32_t ordinal;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_PROJECTION, &projection) ||
        napi_get_value_int32(env, args[1], &ordinal) != napi_ok) return invalid_argument(env);
    return return_int64(env, actql_bootstrap_projection_scalar(projection, ordinal));
}

static napi_value projection_recipe(napi_env env, napi_callback_info info) {
    napi_value args[1], buffer, result;
    void *projection, *target;
    if (!read_arguments(env, info, 1, args) || !read_handle(env, args[0], HANDLE_PROJECTION, &projection))
        return invalid_argument(env);
    moonbit_bytes_t source = actql_bootstrap_projection_recipe(projection);
    size_t length = Moonbit_array_length(source);
    napi_status status = napi_create_arraybuffer(env, length, &target, &buffer);
    if (status == napi_ok && length != 0) memcpy(target, source, length);
    moonbit_decref(source);
    if (status != napi_ok) return NULL;
    return napi_create_typedarray(env, napi_uint8_array, length, buffer, 0, &result) == napi_ok
        ? result : NULL;
}

static napi_value view_close(napi_env env, napi_callback_info info) {
    napi_value args[4];
    void *backing, *extent, *loan, *view;
    if (!read_arguments(env, info, 4, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_EXTENT, &extent) || !read_handle(env, args[2], HANDLE_LOAN, &loan) ||
        !read_handle(env, args[3], HANDLE_VIEW, &view)) return invalid_argument(env);
    return return_status(env, actql_bootstrap_close_region_view(backing, extent, loan, view));
}

static napi_value domain_open(napi_env env, napi_callback_info info) {
    napi_value args[1];
    void *view;
    if (!read_arguments(env, info, 1, args) || !read_handle(env, args[0], HANDLE_VIEW, &view))
        return invalid_argument(env);
    backing_handle *handle;
    napi_value value = prepare_handle(env, HANDLE_DOMAIN, &handle);
    if (!value) return NULL;
    handle->original = actql_bootstrap_acquire_domain(view);
    return value;
}

static napi_value domain_close(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *view, *domain;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_VIEW, &view) ||
        !read_handle(env, args[1], HANDLE_DOMAIN, &domain)) return invalid_argument(env);
    return return_status(env, actql_bootstrap_close_domain(view, domain));
}

static napi_value read_prepare(napi_env env, napi_callback_info info) {
    napi_value args[2];
    void *domain;
    int64_t bytes;
    if (!read_arguments(env, info, 2, args) || !read_handle(env, args[0], HANDLE_DOMAIN, &domain) ||
        !read_int64(env, args[1], &bytes)) return invalid_argument(env);
    return return_status(env, actql_bootstrap_prepare_bounded_read_context(domain, bytes));
}

static napi_value read_working_status(napi_env env, napi_callback_info info) {
    napi_value args[3];
    void *backing, *domain;
    int64_t bytes;
    if (!read_arguments(env, info, 3, args) || !read_handle(env, args[0], HANDLE_BACKING, &backing) ||
        !read_handle(env, args[1], HANDLE_DOMAIN, &domain) || !read_int64(env, args[2], &bytes))
        return invalid_argument(env);
    return return_status(env, actql_bootstrap_checked_read_working_status(backing, domain, bytes));
}

static napi_value read_supported(napi_env env, napi_callback_info info) {
    (void)info;
    return return_status(env, actql_bootstrap_read_supported());
}

static napi_value control_scope_clear(napi_env env, napi_callback_info info) {
    (void)info;
    return return_status(env, actql_bootstrap_control_scope_clear());
}

static bool inventory_arguments(napi_env env, napi_callback_info info, backing_handle_kind kind,
                                int32_t expected, void **handle, napi_value *output, int64_t *values) {
    napi_value args[3];
    int32_t count;
    uint32_t length;
    if (!read_arguments(env, info, 3, args) || !read_handle(env, args[0], kind, handle) ||
        napi_get_value_int32(env, args[2], &count) != napi_ok || count != expected ||
        napi_get_array_length(env, args[1], &length) != napi_ok || length != (uint32_t)count)
        return false;
    for (int32_t index = 0; index < count; index++) {
        napi_value value;
        if (napi_get_element(env, args[1], (uint32_t)index, &value) != napi_ok ||
            !read_int64(env, value, &values[index])) return false;
    }
    *output = args[1];
    return true;
}

static napi_value return_inventory(napi_env env, napi_value output, const int64_t *values,
                                   int32_t count, int32_t status) {
    if (status == 0) {
        for (int32_t index = 0; index < count; index++) {
            napi_value value = return_int64(env, values[index]);
            if (!value || napi_set_element(env, output, (uint32_t)index, value) != napi_ok)
                return NULL;
        }
    }
    return return_status(env, status);
}

#define INVENTORY_OPERATION(name, kind, count, operation) \
    static napi_value name(napi_env env, napi_callback_info info) { \
        napi_value output; \
        void *handle; \
        int64_t values[count]; \
        if (!inventory_arguments(env, info, kind, count, &handle, &output, values)) \
            return invalid_argument(env); \
        int32_t status = operation(handle, values, count); \
        return return_inventory(env, output, values, count, status); \
    }

INVENTORY_OPERATION(domain_inventory, HANDLE_DOMAIN, 5, actql_bootstrap_domain_inventory)
INVENTORY_OPERATION(extent_work, HANDLE_BACKING, 5, actql_bootstrap_extent_work)
INVENTORY_OPERATION(read_cleanup_snapshot, HANDLE_DOMAIN, 16, actql_bootstrap_read_cleanup_snapshot)

#undef INVENTORY_OPERATION

#ifdef ACTQL_NODE_SELECTED_COMPONENTS
#include "command-component-files.inc"
#include "command-sqlite-library.inc"
#include "command-sqlite-database.inc"
#endif

#define OPERATION(name) {#name, NULL, name, NULL, NULL, NULL, napi_default, NULL}

NAPI_MODULE_INIT() {
    const napi_property_descriptor operations[] = {
        OPERATION(backing_open), OPERATION(backing_status), OPERATION(backing_control_bytes),
        OPERATION(backing_claim), OPERATION(backing_enter), OPERATION(backing_leave),
        OPERATION(backing_close), OPERATION(extent_open), OPERATION(extent_status),
        OPERATION(extent_close), OPERATION(loan_open), OPERATION(loan_status),
        OPERATION(loan_close), OPERATION(view_open), OPERATION(view_status),
        OPERATION(view_close), OPERATION(domain_open), OPERATION(domain_status),
        OPERATION(domain_transfer), OPERATION(domain_enter), OPERATION(domain_leave),
        OPERATION(domain_close), OPERATION(read_prepare), OPERATION(read_status),
        OPERATION(read_prepare_unbounded), OPERATION(read_entered), OPERATION(read_unentered),
        OPERATION(read_enter), OPERATION(read_leave), OPERATION(read_scope), OPERATION(read_close),
        OPERATION(read_working_status), OPERATION(read_supported), OPERATION(control_scope_clear),
        OPERATION(read_cleanup_scope), OPERATION(read_cleanup_thread), OPERATION(read_finish_failed_entry),
        OPERATION(domain_inventory), OPERATION(extent_work), OPERATION(read_cleanup_snapshot),
        OPERATION(backing_rounded_bytes), OPERATION(backing_control_needed),
        OPERATION(page_bytes), OPERATION(read_context_bytes), OPERATION(copy_buffer_header_bytes),
        OPERATION(backing_open_fd),
        OPERATION(extent_allocate), OPERATION(loan_open_transport), OPERATION(view_map),
        OPERATION(projection_open), OPERATION(projection_status), OPERATION(projection_scalar),
        OPERATION(projection_recipe), OPERATION(root_control_enter), OPERATION(root_control_leave),
        OPERATION(root_control_close), OPERATION(root_control_maximum), OPERATION(root_control_generation),
        OPERATION(root_control_available), OPERATION(root_control_finish), OPERATION(root_control_prepare),
        OPERATION(root_control_extend), OPERATION(root_control_quote), OPERATION(root_control_scope),
#ifdef ACTQL_NODE_SELECTED_COMPONENTS
        OPERATION(component_owner_open), OPERATION(component_owner_close),
        OPERATION(component_owner_status),
        OPERATION(sqlite_load_component), OPERATION(sqlite_library_status),
        OPERATION(sqlite_library_close),
        OPERATION(component_root_acquire), OPERATION(component_root_acquisition_status),
        OPERATION(component_root_take_original), OPERATION(component_root_close),
        OPERATION(component_file_observe), OPERATION(component_file_kind),
        OPERATION(component_file_release), OPERATION(component_member_observe),
        OPERATION(component_member_bind), OPERATION(component_member_release),
        OPERATION(component_member_runtime_current),
        OPERATION(sqlite_open_journal), OPERATION(sqlite_database_ready),
        OPERATION(sqlite_close_database),
        OPERATION(sqlite_profile_observe), OPERATION(sqlite_profile_exec),
        OPERATION(sqlite_profile_finish), OPERATION(sqlite_read_body),
#endif
    };
    if (napi_define_properties(env, exports, sizeof(operations) / sizeof(operations[0]),
                               operations) != napi_ok) return NULL;
    return exports;
}
