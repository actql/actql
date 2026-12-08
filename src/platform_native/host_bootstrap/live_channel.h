/* Borrowed physical observations only. The managed original domain/ticket is
 * the authority. PID, descriptors, nonce and relative span DATA are not one.
 * No descriptor is opened, duplicated, sent, closed or inferred retired here. */
typedef struct actql_bootstrap_live_channel {
    struct actql_bootstrap_live_channel *original;
    actql_bootstrap_domain *domain;
    actql_owned_capacity *lease;
    pid_t process;
    pid_t child;
    int read_fd;
    int write_fd;
    dev_t read_device;
    ino_t read_inode;
    dev_t write_device;
    ino_t write_inode;
    int64_t nonce;
    size_t span_offset;
    size_t span_bytes;
    int status;
    bool child_binding_attempted;
    bool binding_attempted;
    bool bound;
    bool retired;
} actql_bootstrap_live_channel;

static bool original_live_pipe(int fd, int access, struct stat *out) {
    int flags = fcntl(fd, F_GETFL);
    return fd >= 0 && flags >= 0 && (flags & O_ACCMODE) == access &&
        fstat(fd, out) == 0 && S_ISFIFO(out->st_mode) && out->st_uid == geteuid();
}

static int original_live_channel_current(actql_bootstrap_live_channel *record) {
    if (record == NULL || record->original != record || record->process != getpid() ||
        record->retired || record->status != ACTQL_OWNED_OK)
        return ACTQL_OWNED_INVALID;
    if (record->domain == NULL || record->lease == NULL ||
        record->domain->lease != record->lease || record->domain->status != ACTQL_OWNED_OK ||
        record->domain->view == NULL || !record->domain->view->view.domain_live ||
        !record->domain->view->view.map_confirmed ||
        record->domain->view->view.mapping == NULL ||
        record->lease != (void *)((unsigned char *)record->domain->view->view.mapping +
            record->domain->view->view.payload_offset) ||
        actql_native_owned_domain_matches_view(record->lease,
            &record->domain->view->view, (int64_t)record->process) != ACTQL_OWNED_OK) {
        record->status = ACTQL_OWNED_INVALID;
        return ACTQL_OWNED_INVALID;
    }
    struct stat left, right;
    if (!original_live_pipe(record->read_fd, O_RDONLY, &left) ||
        !original_live_pipe(record->write_fd, O_WRONLY, &right) ||
        left.st_dev != record->read_device || left.st_ino != record->read_inode ||
        right.st_dev != record->write_device || right.st_ino != record->write_inode) {
        record->status = ACTQL_OWNED_INVALID;
        return ACTQL_OWNED_INVALID;
    }
    return ACTQL_OWNED_OK;
}

/* Capture the original already-created pipe pair before spawn. The caller
 * retains its separately funded process/FD/control custody. This creates no
 * child, launch grant, descriptor or VM observation. */
MOONBIT_FFI_EXPORT void *actql_bootstrap_prepare_live_channel(
    actql_bootstrap_domain *domain, int32_t read_fd, int32_t write_fd, int64_t nonce) {
    actql_bootstrap_live_channel *record = moonbit_make_external_object(
        keep_physical_custody, sizeof(*record));
    memset(record, 0, sizeof(*record));
    record->original = record;
    record->process = getpid();
    record->domain = domain;
    record->read_fd = read_fd;
    record->write_fd = write_fd;
    record->nonce = nonce;
    record->status = ACTQL_OWNED_INVALID;
    struct stat left, right;
    if (domain == NULL || domain->status != ACTQL_OWNED_OK || domain->lease == NULL ||
        nonce <= 0 || read_fd == write_fd ||
        !original_live_pipe(read_fd, O_RDONLY, &left) ||
        !original_live_pipe(write_fd, O_WRONLY, &right) ||
        (left.st_dev == right.st_dev && left.st_ino == right.st_ino))
        return record;
    record->lease = domain->lease;
    record->read_device = left.st_dev;
    record->read_inode = left.st_ino;
    record->write_device = right.st_dev;
    record->write_inode = right.st_ino;
    record->status = ACTQL_OWNED_OK;
    return record;
}

/* The original process caller binds its actual spawned child exactly once.
 * This is correlation, not proof of child stop, inherited mapping or VM use.
 * A failed attempt remains with the same record; it cannot select a new PID. */
MOONBIT_FFI_EXPORT int32_t actql_bootstrap_bind_live_child(
    actql_bootstrap_live_channel *record, int32_t child) {
    int status = original_live_channel_current(record);
    if (status != ACTQL_OWNED_OK) return status;
    if (record->child_binding_attempted) return ACTQL_OWNED_INVALID;
    record->child_binding_attempted = true;
    if (child <= 0 || (pid_t)child == getpid()) {
        record->status = ACTQL_OWNED_INVALID;
        return ACTQL_OWNED_INVALID;
    }
    record->child = (pid_t)child;
    return original_live_channel_current(record);
}

/* Preserve the existing post-spawn capture entry and its failure carrier. */
MOONBIT_FFI_EXPORT void *actql_bootstrap_capture_live_channel(
    actql_bootstrap_domain *domain, int32_t child, int32_t read_fd,
    int32_t write_fd, int64_t nonce) {
    actql_bootstrap_live_channel *record = actql_bootstrap_prepare_live_channel(
        domain, read_fd, write_fd, nonce);
    if (record->status == ACTQL_OWNED_OK)
        (void)actql_bootstrap_bind_live_child(record, child);
    return record;
}

MOONBIT_FFI_EXPORT int32_t actql_bootstrap_live_channel_status(
    actql_bootstrap_live_channel *record) {
    return original_live_channel_current(record);
}

/* Physical correspondence only, after the existing process Owner validated
 * its same-holder opaque endpoint borrow. These numbers issue no authority. */
MOONBIT_FFI_EXPORT int32_t actql_bootstrap_match_live_channel_descriptors(
    actql_bootstrap_live_channel *record, int32_t read_fd, int32_t write_fd) {
    int status = original_live_channel_current(record);
    if (status != ACTQL_OWNED_OK) return status;
    return record->read_fd == read_fd && record->write_fd == write_fd
        ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

/* Called only by the same private channel after the original child's Core
 * observation. This verifies physical correlation/bounds, not Guest identity
 * or an allocator-table grant. The trusted caller retains the actual frame. */
MOONBIT_FFI_EXPORT int32_t actql_bootstrap_bind_live_span(
    actql_bootstrap_live_channel *record, int64_t nonce, int64_t offset, int64_t bytes) {
    int status = original_live_channel_current(record);
    if (status != ACTQL_OWNED_OK) return status;
    if (record->binding_attempted) return ACTQL_OWNED_INVALID;
    record->binding_attempted = true;
#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
    (void)nonce; (void)offset; (void)bytes;
    return ACTQL_OWNED_INVALID;
#else
    if (!record->child_binding_attempted || record->child <= 0 ||
        nonce != record->nonce || offset <= 0 || bytes <= 0 ||
        (uint64_t)offset > SIZE_MAX || (uint64_t)bytes > SIZE_MAX ||
        (uint64_t)offset > record->domain->view->view.payload_length ||
        (uint64_t)bytes > record->domain->view->view.payload_length - (size_t)offset ||
        actql_native_owned_domain_has_child(record->lease,
            (int64_t)record->process, (int64_t)record->child) != ACTQL_OWNED_OK)
        return ACTQL_OWNED_INVALID;
    record->span_offset = (size_t)offset;
    record->span_bytes = (size_t)bytes;
    record->bound = true;
    return ACTQL_OWNED_OK;
#endif
}

MOONBIT_FFI_EXPORT int32_t actql_bootstrap_live_vm_current(
    actql_bootstrap_live_channel *record) {
    int status = original_live_channel_current(record);
    if (status != ACTQL_OWNED_OK) return status;
#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
    return ACTQL_OWNED_BUSY;
#else
    if (!record->child_binding_attempted || record->child <= 0 || !record->bound ||
        actql_native_owned_domain_has_child(record->lease,
            (int64_t)record->process, (int64_t)record->child) != ACTQL_OWNED_OK)
        return ACTQL_OWNED_BUSY;
    return ACTQL_OWNED_OK;
#endif
}

/* Immutable coverage of this same bound holding, not unused allocator space.
 * The Host component includes the original control prefix and every non-VM
 * byte. It is baseline reservation DATA only, not a suballocation grant for
 * another heap, process, descriptor or physical copy. */
MOONBIT_FFI_EXPORT int64_t actql_bootstrap_live_baseline_bytes(
    actql_bootstrap_live_channel *record, int32_t ordinal) {
    if (actql_bootstrap_live_vm_current(record) != ACTQL_OWNED_OK ||
        record->span_bytes > INT64_MAX || record->domain->view->view.payload_length > INT64_MAX ||
        record->span_bytes == 0 || record->span_bytes >= record->domain->view->view.payload_length)
        return -1;
    if (ordinal == 0) return (int64_t)record->span_bytes;
    if (ordinal == 1) return (int64_t)(record->domain->view->view.payload_length - record->span_bytes);
    return -1;
}

/* Metadata retirement AFTER the existing caller's separate physical ACKs.
 * This never closes a descriptor, stops a child or returns a resource loan. */
MOONBIT_FFI_EXPORT int32_t actql_bootstrap_retire_live_channel_metadata(
    actql_bootstrap_live_channel *record) {
    if (record == NULL || record->original != record || record->process != getpid())
        return ACTQL_OWNED_INVALID;
    record->retired = true;
    return ACTQL_OWNED_OK;
}
