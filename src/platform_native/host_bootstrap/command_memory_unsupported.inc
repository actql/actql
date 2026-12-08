/* Resident and Bundle retain the file-backed provider. Ordinary CLI owners
 * cannot be passed to those transport or arena-growth operations. */
#define UNAVAILABLE_COMMAND_MEMORY(name, args) \
    int name args { return ACTQL_OWNED_INVALID; }

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-parameter"
#endif
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_acquire_fd,
    (int fd, size_t bytes, uint64_t generation, const unsigned char recipe[32], actql_owned_capacity **out))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_lend_extent_range,
    (actql_owned_capacity *owner, void *allocation, size_t offset, size_t bytes, bool writable,
     actql_owned_extent_loan *loan))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_lend_in_process_extent_range,
    (actql_owned_capacity *owner, void *allocation, size_t offset, size_t bytes, bool writable,
     actql_owned_extent_loan *loan))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_view_in_process_extent,
    (actql_owned_extent_loan *loan, size_t offset, size_t bytes, actql_owned_extent_view *view))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_project_extent,
    (actql_owned_extent_loan *loan, actql_owned_extent_reference *out))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_map_extent_payload,
    (int fd, const actql_owned_extent_reference *extent, size_t offset, size_t bytes,
     actql_owned_extent_view *view))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_domain_unborrowed,
    (actql_owned_capacity *owner, const actql_owned_extent_view *view))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_domain_has_child,
    (actql_owned_capacity *owner, int64_t process, int64_t child))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_domain_returned,
    (actql_owned_capacity *owner, const actql_owned_extent_view *view))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_unmap_stopped_child_domain,
    (actql_owned_extent_view *view, actql_owned_capacity **owner))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_bound_working_allocations,
    (actql_owned_capacity *owner, size_t initial, size_t maximum))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_working_request_status,
    (actql_owned_capacity *owner, size_t bytes))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_grow,
    (actql_owned_capacity *owner, size_t expected, size_t additional, uint64_t *out))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_growth_control_bytes,
    (actql_owned_capacity *owner, size_t bytes, uint64_t *out))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_growth_for_payload_bytes,
    (actql_owned_capacity *owner, size_t bytes, uint64_t *out))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_prepare_domain_growth,
    (actql_owned_capacity *owner, actql_owned_extent_view *view))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_quote_domain_growth,
    (actql_owned_capacity *owner, size_t bytes, uint64_t *serial))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_quote_checked_read_growth,
    (actql_owned_capacity *owner, size_t bytes, uint64_t *serial))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_quote_checked_read_growth_covering,
    (actql_owned_capacity *owner, size_t bytes, size_t minimum, uint64_t *serial))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_domain_growth_scalar,
    (actql_owned_capacity *owner, uint64_t serial, unsigned field, uint64_t *out))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_acquire_domain_growth,
    (actql_owned_capacity *owner, uint64_t serial))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_finish_domain_growth,
    (actql_owned_capacity *owner, uint64_t serial))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_cancel_domain_growth_quote,
    (actql_owned_capacity *owner, uint64_t serial))
UNAVAILABLE_COMMAND_MEMORY(actql_native_owned_reconcile_domain_growth,
    (actql_owned_capacity *owner, actql_owned_extent_view *view, uint64_t serial, unsigned *outcome))
#if defined(__clang__)
#pragma clang diagnostic pop
#endif
#undef UNAVAILABLE_COMMAND_MEMORY

int actql_native_owned_domain_growth_eligible(actql_owned_capacity *owner,
    actql_owned_extent_view *view) {
    (void)owner;
    (void)view;
    return 0;
}

int actql_native_owned_checked_read_working_status(actql_owned_capacity *owner, size_t bytes) {
    if (!bytes || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    /* The caller has already checked the same logical Read limits. A
     * constructor needing C storage still takes and charges its own buffer. */
    bool valid = known_command_owner(owner) && current_command_owner(owner) &&
        command_memory_read && current_command_read(command_memory_read) &&
        bytes <= owner->ceiling;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}
