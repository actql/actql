#include "read_lifetime.h"

/* Lives inside the original bootstrap receiver. The same word fences late
 * acquisition and counts component holders across threads. */
struct actql_native_read_lifetime {
    pid_t process;
    atomic_size_t state;
#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
    actql_owned_capacity *storage_owner;
    pthread_t constructor;
    size_t storage_charge;
    size_t buffer_count, buffer_pages;
#endif
};

#define ACTQL_NATIVE_READ_CLOSING (SIZE_MAX / 2 + 1)
#define ACTQL_NATIVE_READ_HOLDERS (ACTQL_NATIVE_READ_CLOSING - 1)

static _Thread_local actql_native_read_lifetime *active_native_read;
static _Thread_local size_t native_read_depth;

static void native_read_initialize(actql_native_read_lifetime *read) {
    read->process = getpid();
    atomic_init(&read->state, 0);
#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
    read->storage_owner = NULL;
    read->storage_charge = 0;
    read->buffer_count = 0;
    read->buffer_pages = 0;
#endif
}

static bool native_read_can_enter(const actql_native_read_lifetime *read) {
    return read->process == getpid() && native_read_depth < SIZE_MAX &&
        (active_native_read == NULL || active_native_read == read);
}

static void native_read_enter(actql_native_read_lifetime *read) {
    active_native_read = read;
    native_read_depth++;
}

static void native_read_leave(void) {
    if (--native_read_depth == 0) active_native_read = NULL;
}

bool actql_native_read_is_current(const actql_native_read_lifetime *read) {
    return read != NULL && active_native_read == read && read->process == getpid();
}

actql_native_read_lifetime *actql_native_read_current(void) {
    actql_native_read_lifetime *read = active_native_read;
    return actql_native_read_is_current(read) ? read : NULL;
}

actql_native_read_lifetime *actql_native_read_retain_current(void) {
    actql_native_read_lifetime *read = actql_native_read_current();
    if (!read) return NULL;
    size_t state = atomic_load(&read->state);
    do {
        if (state >= ACTQL_NATIVE_READ_HOLDERS) return NULL;
    } while (!atomic_compare_exchange_weak(&read->state, &state, state + 1));
    return read;
}

bool actql_native_read_release_after_ack(actql_native_read_lifetime *read) {
    if (read == NULL || read->process != getpid()) return false;
    size_t state = atomic_load(&read->state);
    do {
        if ((state & ACTQL_NATIVE_READ_HOLDERS) == 0) return false;
    } while (!atomic_compare_exchange_weak(&read->state, &state, state - 1));
    return true;
}

static size_t native_read_holders(const actql_native_read_lifetime *read) {
    return atomic_load(&read->state) & ACTQL_NATIVE_READ_HOLDERS;
}

static bool native_read_begin_close(actql_native_read_lifetime *read) {
    if (read->process != getpid() ||
        (atomic_fetch_or(&read->state, ACTQL_NATIVE_READ_CLOSING) & ACTQL_NATIVE_READ_HOLDERS) != 0)
        return false;
#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
    if (!lock_command_memory()) return false;
    bool empty = read->storage_charge == 0;
    unlock_command_memory();
    return empty;
#else
    return true;
#endif
}

#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
typedef union {
    max_align_t alignment;
    struct {
        actql_native_read_lifetime *read;
        size_t bytes;
        pid_t process;
    } original;
} native_read_buffer;

static bool command_read_scope_active(void) {
    return active_native_read != NULL;
}

static int native_read_attach_storage(actql_native_read_lifetime *read, actql_owned_capacity *owner) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (current_command_owner(owner) && !read->storage_owner && owner->readers < SIZE_MAX) {
        if (command_memory_can_charge(owner, sizeof(*read))) {
            read->storage_owner = owner;
            read->constructor = pthread_self();
            owner->readers++;
            owner->used += sizeof(*read);
            if (owner->used > owner->peak) owner->peak = owner->used;
            status = ACTQL_OWNED_OK;
        } else {
            status = ACTQL_OWNED_EXHAUSTED;
        }
    }
    unlock_command_memory();
    return status;
}

static int native_read_detach_storage(actql_native_read_lifetime *read) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    actql_owned_capacity *owner = read->storage_owner;
    if (!owner || !owner->readers || owner->used < sizeof(*read) || read->storage_charge) {
        unlock_command_memory();
        return ACTQL_OWNED_INVALID;
    }
    read->storage_owner = NULL;
    owner->readers--;
    owner->used -= sizeof(*read);
    unlock_command_memory();
    return ACTQL_OWNED_OK;
}

int actql_native_owned_checked_read_working_status(actql_owned_capacity *owner, size_t bytes) {
    size_t metadata = sizeof(native_read_buffer);
    if (!bytes || bytes > PTRDIFF_MAX - metadata || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    actql_native_read_lifetime *read = actql_native_read_current();
    if (known_command_owner(owner) && current_command_owner(owner) &&
        read && read->storage_owner == owner &&
        atomic_load(&read->state) != ACTQL_NATIVE_READ_CLOSING) {
        status = command_memory_can_charge(owner, metadata + bytes)
            ? ACTQL_OWNED_OK : ACTQL_OWNED_EXHAUSTED;
    }
    unlock_command_memory();
    return status;
}

static bool native_read_reserve_storage(actql_native_read_lifetime *read, size_t bytes,
                                        bool buffer) {
    size_t metadata = sizeof(native_read_buffer);
    if (!bytes || bytes > PTRDIFF_MAX - metadata ||
        !actql_native_read_is_current(read) || !lock_command_memory())
        return false;
    size_t charge = metadata + bytes;
    size_t state = atomic_load(&read->state);
    actql_owned_capacity *owner = read->storage_owner;
    bool reserved = owner && current_command_owner(owner) && state != ACTQL_NATIVE_READ_CLOSING &&
        command_memory_can_charge(owner, charge);
    if (reserved) {
        read->storage_charge += charge;
        owner->used += charge;
        if (buffer) {
            read->buffer_count++;
            read->buffer_pages += command_round(bytes, owner->page_size) / owner->page_size;
        }
        if (owner->used > owner->peak) owner->peak = owner->used;
        record_command_allocation_work(owner, 0, bytes, 0);
    }
    unlock_command_memory();
    return reserved;
}

bool actql_native_read_reserve_library_heap(actql_native_read_lifetime *read, size_t bytes) {
    return native_read_reserve_storage(read, bytes, false);
}

static bool native_read_return_storage(actql_native_read_lifetime *read, size_t bytes,
                                       bool buffer) {
    size_t metadata = sizeof(native_read_buffer);
    if (!bytes || bytes > PTRDIFF_MAX - metadata ||
        !read || read->process != getpid() || !lock_command_memory())
        return false;
    size_t charge = metadata + bytes;
    actql_owned_capacity *owner = read->storage_owner;
    size_t pages = owner && buffer ? command_round(bytes, owner->page_size) / owner->page_size : 0;
    bool returned = owner && read->storage_charge >= charge && owner->used >= charge &&
        (!buffer || (read->buffer_count != 0 && read->buffer_pages >= pages));
    if (returned) {
        read->storage_charge -= charge;
        owner->used -= charge;
        if (buffer) {
            read->buffer_count--;
            read->buffer_pages -= pages;
        }
        record_command_allocation_work(owner, 3, bytes, 0);
    }
    unlock_command_memory();
    return returned;
}

bool actql_native_read_return_library_heap(actql_native_read_lifetime *read, size_t bytes) {
    return actql_native_read_is_current(read) && native_read_return_storage(read, bytes, false);
}

static bool native_read_observe_buffers(const actql_native_read_lifetime *read, uint64_t *values) {
    if (!lock_command_memory()) return false;
    values[2] += read->buffer_count;
    values[3] += read->buffer_pages;
    unlock_command_memory();
    return true;
}

#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
static size_t detached_buffer_count;
_Static_assert(sizeof(detached_buffer_count) <= ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES,
    "Ordinary Linux File control ceiling");
#endif

static bool native_read_detached_buffer_acquire(void) {
    if (!lock_command_memory()) return false;
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    bool available = detached_buffer_count < ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS;
    if (available) detached_buffer_count++;
#else
    bool available = true;
#endif
    unlock_command_memory();
    return available;
}

static void native_read_detached_buffer_release(void) {
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    if (!lock_command_memory() || !detached_buffer_count) moonbit_panic();
    detached_buffer_count--;
    unlock_command_memory();
#endif
}

static void native_read_buffer_return_charge(actql_native_read_lifetime *read, size_t bytes) {
    if (read) {
        if (!native_read_return_storage(read, bytes, true)) moonbit_panic();
    } else {
        native_read_detached_buffer_release();
    }
}

void *actql_native_read_buffer_allocate(size_t bytes) {
    if (!bytes || bytes > PTRDIFF_MAX - sizeof(native_read_buffer)) return NULL;
    actql_native_read_lifetime *read = NULL;
    if (active_native_read) {
        read = actql_native_read_current();
        if (!native_read_reserve_storage(read, bytes, true)) return NULL;
    } else if (!native_read_detached_buffer_acquire()) {
        return NULL;
    }
    native_read_buffer *original = calloc(1, sizeof(*original) + bytes);
    if (!original) {
        native_read_buffer_return_charge(read, bytes);
        return NULL;
    }
    original->original.read = read;
    original->original.bytes = bytes;
    original->original.process = getpid();
    return original + 1;
}

void *actql_native_read_buffer_callocate(size_t count, size_t bytes) {
    if (!bytes || count > SIZE_MAX / bytes) return NULL;
    return actql_native_read_buffer_allocate(count * bytes);
}

void actql_native_read_buffer_free(void *buffer) {
    if (!buffer) return;
    native_read_buffer *original = (native_read_buffer *)buffer - 1;
    if (original->original.process != getpid()) moonbit_panic();
    actql_native_read_lifetime *read = original->original.read;
    size_t bytes = original->original.bytes;
    free(original);
    native_read_buffer_return_charge(read, bytes);
}
#endif
