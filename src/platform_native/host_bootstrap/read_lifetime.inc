#include "read_lifetime.h"

/* Lives inside the original bootstrap receiver. The same word fences late
 * acquisition and counts component holders across threads. */
struct actql_native_read_lifetime {
    pid_t process;
    atomic_size_t state;
#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
    size_t library_heap_bytes;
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
    read->library_heap_bytes = 0;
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
    return read->process == getpid() &&
        (atomic_fetch_or(&read->state, ACTQL_NATIVE_READ_CLOSING) & ACTQL_NATIVE_READ_HOLDERS) == 0;
}

#if defined(ACTQL_NATIVE_COMMAND_STANDARD_MEMORY)
bool actql_native_read_reserve_library_heap(actql_native_read_lifetime *read, size_t bytes) {
    size_t metadata = sizeof(command_memory_allocation);
    if (!bytes || bytes > PTRDIFF_MAX - metadata ||
        !actql_native_read_is_current(read) || !lock_command_memory())
        return false;
    actql_read_context *context = command_memory_read;
    size_t charge = metadata + bytes;
    bool reserved = context && current_command_read(context) && !context->closing &&
        command_memory_can_charge(context->owner, charge);
    if (reserved) {
        actql_owned_capacity *owner = context->owner;
        read->library_heap_bytes += charge;
        owner->used += charge;
        if (owner->used > owner->peak) owner->peak = owner->used;
        record_command_allocation_work(owner, 0, bytes, 0);
    }
    unlock_command_memory();
    return reserved;
}

bool actql_native_read_return_library_heap(actql_native_read_lifetime *read, size_t bytes) {
    size_t metadata = sizeof(command_memory_allocation);
    if (!bytes || bytes > PTRDIFF_MAX - metadata ||
        !actql_native_read_is_current(read) || !lock_command_memory())
        return false;
    actql_read_context *context = command_memory_read;
    size_t charge = metadata + bytes;
    bool returned = context && current_command_read(context) &&
        read->library_heap_bytes >= charge && context->owner->used >= charge;
    if (returned) {
        read->library_heap_bytes -= charge;
        context->owner->used -= charge;
        record_command_allocation_work(context->owner, 3, bytes, 0);
    }
    unlock_command_memory();
    return returned;
}
#endif
