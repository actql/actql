/* Ordinary CLI memory. The compiled component ABI still carries an opaque
 * process owner and Read context. Its byte limits do not reserve mappings.
 * Each C buffer is allocated independently and retained through actual free.
 * The MoonBit runtime allocates its own values in the standard runtime. */
#include "../../../packages/python-local-runtime/native/pre-root/owned_region.h"
#include <pthread.h>
#include <stdlib.h>

typedef struct actql_read_context actql_read_context;
extern void moonbit_panic(void);

enum command_memory_kind {
    COMMAND_DOMAIN, COMMAND_BUFFER, COMMAND_FILE, COMMAND_PRIVATE
};

typedef struct command_memory_allocation {
    struct command_memory_allocation *next;
    actql_read_context *read;
    actql_owned_extent_loan *loan;
    actql_owned_extent_view *view;
    size_t bytes;
    void *address;
    enum command_memory_kind kind;
} command_memory_allocation;

struct actql_owned_capacity {
    actql_owned_capacity *next;
    command_memory_allocation *allocations;
    actql_owned_extent_view *view;
    size_t limit, ceiling, used, peak, page_size, active, readers;
    uint64_t generation;
    unsigned char recipe[32];
    uint64_t work[5];
    bool work_overflow, transferred, closing, bound;
};

struct actql_read_context {
    actql_read_context *next;
    actql_owned_capacity *owner;
    pthread_t constructor;
    size_t users, active;
    bool closing;
};

static _Atomic pid_t command_memory_process;
static pthread_mutex_t command_memory_mutex = PTHREAD_MUTEX_INITIALIZER;
static actql_owned_capacity *command_memory_owners;
static actql_read_context *command_memory_reads;
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
static void *command_memory_detached_files[ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS];
_Static_assert(sizeof(command_memory_detached_files) <= ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES,
    "Ordinary Linux File control ceiling");
#else
static command_memory_allocation *command_memory_detached_files;
#endif
static _Thread_local actql_owned_capacity *command_memory_owner;
static _Thread_local actql_read_context *command_memory_read;
static _Thread_local size_t command_memory_owner_depth, command_memory_read_depth;

static bool lock_command_memory(void) {
    pid_t process = getpid();
    pid_t unselected = 0;
    atomic_compare_exchange_strong(&command_memory_process, &unselected, process);
    /* An inherited process must never touch a potentially inherited mutex. */
    return atomic_load(&command_memory_process) == process &&
        pthread_mutex_lock(&command_memory_mutex) == 0;
}

static void unlock_command_memory(void) {
    pthread_mutex_unlock(&command_memory_mutex);
}

static bool known_command_owner(const actql_owned_capacity *owner) {
    for (actql_owned_capacity *item = command_memory_owners; item; item = item->next)
        if (item == owner) return true;
    return false;
}

static bool known_command_read(const actql_read_context *read) {
    for (actql_read_context *item = command_memory_reads; item; item = item->next)
        if (item == read) return true;
    return false;
}

static bool command_owner_entered(const actql_owned_capacity *owner) {
    return command_memory_owner_depth != 0 && command_memory_owner == owner;
}

static bool current_command_owner(const actql_owned_capacity *owner) {
    return command_owner_entered(owner) && owner->transferred && !owner->closing;
}

static bool current_command_read(const actql_read_context *read) {
    return command_memory_read_depth != 0 && command_memory_read == read &&
        current_command_owner(read->owner);
}

static size_t command_round(size_t bytes, size_t unit) {
    if (!bytes || !unit || bytes > PTRDIFF_MAX - (unit - 1)) return 0;
    return (bytes + unit - 1) / unit * unit;
}

static void record_command_allocation_work(actql_owned_capacity *owner,
    size_t count_index, size_t storage_bytes, size_t zeroed_bytes) {
    if (owner->work[count_index] == UINT64_MAX ||
        owner->work[count_index + 1] > UINT64_MAX - storage_bytes ||
        owner->work[2] > UINT64_MAX - zeroed_bytes) {
        owner->work_overflow = true;
        return;
    }
    owner->work[count_index]++;
    owner->work[count_index + 1] += storage_bytes;
    owner->work[2] += zeroed_bytes;
}

static actql_owned_capacity *new_command_owner(size_t limit, size_t page,
    uint64_t generation, const unsigned char recipe[32]) {
    size_t control = command_round(sizeof(actql_owned_capacity), page);
    if (!control || control >= limit || (limit % page) != 0) return NULL;
    actql_owned_capacity *owner = calloc(1, sizeof(*owner));
    if (!owner) return NULL;
    owner->limit = owner->ceiling = limit;
    owner->page_size = page;
    owner->used = owner->peak = control;
    owner->generation = generation;
    memcpy(owner->recipe, recipe, sizeof(owner->recipe));
    owner->next = command_memory_owners;
    command_memory_owners = owner;
    return owner;
}

static int close_command_owner(actql_owned_capacity **slot) {
    actql_owned_capacity *owner = *slot;
    actql_owned_capacity **link = &command_memory_owners;
    while (*link && *link != owner) link = &(*link)->next;
    if (!*link) return ACTQL_OWNED_INVALID;
    if (owner->active) return ACTQL_OWNED_BUSY;
    owner->closing = true;
    if (owner->readers || owner->allocations) return ACTQL_OWNED_BUSY;
    *link = owner->next;
    *slot = NULL;
    free(owner);
    return ACTQL_OWNED_OK;
}

int actql_native_owned_acquire(size_t limit, uint64_t generation,
    const unsigned char recipe[32], actql_owned_capacity **out) {
    long page = sysconf(_SC_PAGESIZE);
    if (!out || *out || !recipe || !generation || page <= 0 ||
        limit > PTRDIFF_MAX || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    *out = new_command_owner(limit, (size_t)page, generation, recipe);
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_PHYSICAL_FAILURE;
}

int actql_native_owned_transfer(actql_owned_capacity *owner, uint64_t generation,
    const unsigned char recipe[32]) {
    if (!recipe || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && !owner->view && !owner->closing &&
        !owner->transferred && owner->generation == generation &&
        memcmp(owner->recipe, recipe, sizeof(owner->recipe)) == 0;
    if (valid) owner->transferred = true;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_enter(actql_owned_capacity *owner) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && owner->transferred &&
        !owner->closing && (!command_memory_owner || command_memory_owner == owner) &&
        command_memory_owner_depth < SIZE_MAX && owner->active < SIZE_MAX;
    if (valid) {
        command_memory_owner = owner;
        command_memory_owner_depth++;
        owner->active++;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_leave(actql_owned_capacity *owner) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_owner_entered(owner) &&
        owner->active && (!command_memory_read || command_memory_owner_depth > 1);
    if (valid) {
        if (!--command_memory_owner_depth) command_memory_owner = NULL;
        owner->active--;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

actql_owned_capacity *actql_native_owned_current(void) {
    if (atomic_load(&command_memory_process) != getpid()) return NULL;
    return command_memory_owner;
}

int actql_native_owned_control_scope_clear(void) {
    pid_t process = atomic_load(&command_memory_process);
    return (process == 0 || process == getpid()) && !command_memory_owner && !command_memory_owner_depth;
}

int actql_native_owned_try_close(actql_owned_capacity **slot) {
    if (!slot) return ACTQL_OWNED_INVALID;
    if (!*slot) return ACTQL_OWNED_OK;
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = known_command_owner(*slot) && !(*slot)->view
        ? close_command_owner(slot) : ACTQL_OWNED_INVALID;
    unlock_command_memory();
    return status;
}

static command_memory_allocation **find_command_allocation(
    command_memory_allocation **link, const void *address) {
    while (*link && (*link)->address != address) link = &(*link)->next;
    return link;
}

static bool command_memory_can_charge(const actql_owned_capacity *owner, size_t charged) {
    return owner->used <= owner->ceiling && charged <= owner->ceiling - owner->used;
}

static int allocate_command_memory(actql_owned_capacity *owner, actql_read_context *read,
    size_t bytes, size_t alignment, enum command_memory_kind kind, void **out) {
    if (!out || *out || !bytes || bytes > PTRDIFF_MAX ||
        (owner && !current_command_owner(owner))) return ACTQL_OWNED_INVALID;
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    if (!owner) return ACTQL_OWNED_INVALID;
#endif
    size_t charged = sizeof(command_memory_allocation);
    if (kind != COMMAND_DOMAIN) {
        if (bytes > PTRDIFF_MAX - charged) return ACTQL_OWNED_INVALID;
        charged += bytes;
    } else {
        charged = bytes; /* Logical child allowance, without payload storage. */
    }
    if (owner && !command_memory_can_charge(owner, charged))
        return ACTQL_OWNED_EXHAUSTED;
    command_memory_allocation *item = calloc(1, sizeof(*item));
    if (!item) return ACTQL_OWNED_PHYSICAL_FAILURE;
    void *address = item;
    if (alignment > _Alignof(max_align_t)) {
        address = NULL;
        if (posix_memalign(&address, alignment, bytes) == 0) memset(address, 0, bytes);
    } else if (kind != COMMAND_DOMAIN) {
        address = calloc(1, bytes);
    }
    if (!address) {
        free(item);
        return ACTQL_OWNED_PHYSICAL_FAILURE;
    }
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    command_memory_allocation **list = &owner->allocations;
#else
    command_memory_allocation **list = owner ? &owner->allocations : &command_memory_detached_files;
#endif
    *item = (command_memory_allocation){ .next = *list, .address = address, .bytes = bytes,
        .read = read, .kind = kind };
    *list = item;
    if (owner) {
        owner->used += charged;
        if (owner->used > owner->peak) owner->peak = owner->used;
        if (kind != COMMAND_DOMAIN)
            record_command_allocation_work(owner, 0, bytes,
                alignment > _Alignof(max_align_t) ? bytes : 0);
    }
    *out = address;
    return ACTQL_OWNED_OK;
}

static int retire_command_memory(command_memory_allocation **link, actql_owned_capacity *owner) {
    command_memory_allocation *item = *link;
    if (!item) return ACTQL_OWNED_INVALID;
    if (item->loan) return ACTQL_OWNED_BUSY;
    if (item->kind == COMMAND_BUFFER) {
        /* A retired component heap may contain data from partial setup. */
        volatile unsigned char *bytes = item->address;
        for (size_t index = 0; index < item->bytes; index++) bytes[index] = 0;
    }
    if (item->kind != COMMAND_DOMAIN) free(item->address);
    *link = item->next;
    size_t charged = item->kind == COMMAND_DOMAIN ? item->bytes : item->bytes + sizeof(*item);
    if (owner) {
        owner->used -= charged;
        if (item->kind != COMMAND_DOMAIN) record_command_allocation_work(owner, 3, item->bytes, 0);
    }
    free(item);
    return ACTQL_OWNED_OK;
}

int actql_native_owned_allocate(actql_owned_capacity *owner, size_t bytes,
    size_t alignment, void **out) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && alignment && (alignment & (alignment - 1)) == 0 &&
        alignment <= owner->page_size)
        status = allocate_command_memory(owner, NULL, bytes, alignment, COMMAND_BUFFER, out);
    unlock_command_memory();
    return status;
}

int actql_native_owned_allocate_in_process_domain(actql_owned_capacity *owner,
    size_t bytes, void **out) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = known_command_owner(owner) && !owner->view && bytes % owner->page_size == 0 ?
        allocate_command_memory(owner, NULL, bytes, 1, COMMAND_DOMAIN, out) : ACTQL_OWNED_INVALID;
    unlock_command_memory();
    return status;
}

int actql_native_owned_retire(actql_owned_capacity *owner, void *allocation) {
    if (!allocation || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner)) {
        command_memory_allocation **link = find_command_allocation(&owner->allocations, allocation);
        if (*link && (*link)->kind != COMMAND_PRIVATE) status = retire_command_memory(link, owner);
    }
    unlock_command_memory();
    return status;
}

int actql_native_owned_bound_allocations(actql_owned_capacity *owner, size_t bytes) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && current_command_owner(owner) && !owner->bound) {
        owner->bound = true;
        if (bytes >= owner->used && bytes <= owner->limit && bytes % owner->page_size == 0) {
            owner->ceiling = bytes;
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

int actql_native_owned_rounded_bytes(actql_owned_capacity *owner, size_t bytes, uint64_t *out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    size_t rounded = known_command_owner(owner) && owner->transferred &&
        !owner->closing ? command_round(bytes, owner->page_size) : 0;
    if (rounded && rounded <= owner->limit) *out = rounded;
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_capacity_bytes(actql_owned_capacity *owner, uint64_t *out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    if (known_command_owner(owner)) *out = owner->limit;
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_control_bytes(actql_owned_capacity *owner, uint64_t *out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    if (known_command_owner(owner)) *out = command_round(sizeof(*owner), owner->page_size);
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_extent_work(actql_owned_capacity *owner, uint64_t *out, size_t count) {
    if (!out || count != 5 || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_owner_entered(owner) && !owner->work_overflow;
    for (size_t i = 0; valid && i < count; i++) valid = out[i] == 0;
    if (valid) memcpy(out, owner->work, sizeof(owner->work));
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_inventory(actql_owned_capacity *owner, uint64_t *out, size_t count) {
    if (!out || count != 16 || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_owner_entered(owner);
    for (size_t i = 0; valid && i < count; i++) valid = out[i] == 0;
    if (valid) {
        out[0] = owner->limit;
        out[1] = owner->page_size;
        out[2] = command_round(sizeof(*owner), owner->page_size);
        out[3] = owner->used;
        out[4] = owner->peak;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_lend_in_process_domain(actql_owned_capacity *owner,
    void *original, size_t bytes, actql_owned_extent_loan *loan) {
    if (!loan || loan->original || !original || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && current_command_owner(owner) && !owner->view) {
        command_memory_allocation *item = *find_command_allocation(&owner->allocations, original);
        if (item && item->kind == COMMAND_DOMAIN && item->bytes == bytes && !item->loan) {
            *loan = (actql_owned_extent_loan){ .original = loan, .owner = owner,
                .extent = { .generation = owner->generation, .capacity = owner->limit,
                    .length = bytes, .writable = true },
                .local_process = getpid(), .domain_storage = true };
            memcpy(loan->extent.recipe, owner->recipe, sizeof(owner->recipe));
            item->loan = loan;
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

static command_memory_allocation *command_loan_allocation(const actql_owned_extent_loan *loan) {
    if (!loan || loan->original != loan || loan->local_process != getpid() ||
        loan->returned || !loan->domain_storage || !known_command_owner(loan->owner))
        return NULL;
    const actql_owned_extent_reference *extent = &loan->extent;
    if (extent->generation != loan->owner->generation || extent->capacity != loan->owner->limit ||
        extent->device || extent->inode || extent->offset || !extent->writable ||
        memcmp(extent->recipe, loan->owner->recipe, sizeof(extent->recipe)) != 0)
        return NULL;
    for (command_memory_allocation *item = loan->owner->allocations; item; item = item->next)
        if (item->loan == loan && item->kind == COMMAND_DOMAIN && item->bytes == extent->length)
            return item;
    return NULL;
}

int actql_native_owned_view_in_process_domain(actql_owned_extent_loan *loan,
    actql_owned_extent_view *view) {
    if (!view || view->original || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    command_memory_allocation *item = command_loan_allocation(loan);
    bool valid = item && !loan->local_view_attempted;
    if (valid) {
        item->view = view;
        loan->local_view_attempted = loan->local_view_live = true;
        *view = (actql_owned_extent_view){ .original = view, .extent = loan->extent,
            .payload_length = loan->extent.length, .payload_bound = true,
            .domain_storage = true, .local_loan = loan };
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static bool command_view_current(const actql_owned_extent_view *view) {
    if (!view || view->original != view || !view->payload_bound) return false;
    command_memory_allocation *item = command_loan_allocation(view->local_loan);
    if (!item || item->view != view) return false;
    const actql_owned_extent_reference *extent = &view->extent;
    const actql_owned_extent_reference *original = &view->local_loan->extent;
    return view->payload_offset == 0 &&
        view->payload_length == item->bytes && view->local_loan->local_view_live &&
        extent->device == original->device && extent->inode == original->inode &&
        extent->generation == original->generation && extent->capacity == original->capacity &&
        extent->offset == original->offset && extent->length == original->length &&
        extent->writable == original->writable &&
        memcmp(extent->recipe, original->recipe, sizeof(extent->recipe)) == 0;
}

int actql_native_owned_acquire_extent_domain(actql_owned_extent_view *view,
    actql_owned_capacity **out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_view_current(view) && !view->domain_attempted) {
        view->domain_attempted = true;
        *out = new_command_owner(view->payload_length, view->local_loan->owner->page_size,
            view->extent.generation, view->extent.recipe);
        if (*out) {
            (*out)->view = view;
            view->domain_live = true;
            status = ACTQL_OWNED_OK;
        } else {
            status = ACTQL_OWNED_PHYSICAL_FAILURE;
        }
    }
    unlock_command_memory();
    return status;
}

static bool command_domain_current(const actql_owned_capacity *owner,
    const actql_owned_extent_view *view) {
    return known_command_owner(owner) && owner->view == view &&
        command_view_current(view) && view->domain_live;
}

int actql_native_owned_transfer_original_domain(actql_owned_capacity *owner) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_domain_current(owner, owner->view) &&
        !owner->transferred && !owner->closing;
    if (valid) owner->transferred = true;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_domain_matches_view(actql_owned_capacity *owner,
    const actql_owned_extent_view *view, int64_t process) {
    if (process != getpid() || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = command_domain_current(owner, view);
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_native_owned_close_extent_domain(actql_owned_extent_view *view,
    actql_owned_capacity **slot) {
    if (!slot || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_view_current(view)) {
        if (!*slot && !view->domain_live) status = ACTQL_OWNED_OK;
        else if (command_domain_current(*slot, view)) {
            status = close_command_owner(slot);
            if (status == ACTQL_OWNED_OK) view->domain_live = false;
        }
    }
    unlock_command_memory();
    return status;
}

int actql_native_owned_close_extent_view(actql_owned_extent_view *view) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_view_current(view)) {
        if (view->domain_live) status = ACTQL_OWNED_BUSY;
        else {
            command_loan_allocation(view->local_loan)->view = NULL;
            view->local_loan->local_view_live = false;
            *view = (actql_owned_extent_view){0};
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

int actql_native_owned_return_extent(actql_owned_extent_loan *loan) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    command_memory_allocation *item = command_loan_allocation(loan);
    if (item) {
        status = ACTQL_OWNED_BUSY;
        if (!item->view && !loan->local_view_live) {
            item->loan = NULL;
            loan->returned = true;
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

int actql_read_context_create(actql_owned_capacity *owner, actql_read_context **slot) {
    if (!slot || *slot || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (!command_memory_read && known_command_owner(owner) && current_command_owner(owner)) {
        if (sizeof(actql_read_context) > owner->ceiling - owner->used || owner->readers == SIZE_MAX)
            status = ACTQL_OWNED_EXHAUSTED;
        else {
            actql_read_context *read = calloc(1, sizeof(*read));
            if (read) {
                read->owner = owner;
                read->constructor = pthread_self();
                read->next = command_memory_reads;
                command_memory_reads = read;
                owner->readers++;
                owner->used += sizeof(*read);
                if (owner->used > owner->peak) owner->peak = owner->used;
                *slot = read;
                status = ACTQL_OWNED_OK;
            } else status = ACTQL_OWNED_PHYSICAL_FAILURE;
        }
    }
    unlock_command_memory();
    return status;
}

int actql_read_context_retain(actql_read_context *read) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && !read->closing && !read->owner->closing &&
        read->users < SIZE_MAX;
    if (valid) read->users++;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_read_context_release_after_owner_ack(actql_read_context *read) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && read->users > 0;
    if (valid) read->users--;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int enter_command_read(actql_read_context *read, bool cleanup) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && current_command_owner(read->owner) &&
        (!command_memory_read || command_memory_read == read) &&
        ((!read->closing && read->users) ||
            (cleanup && read->closing && !read->users) ||
            (cleanup && !read->closing && command_memory_read == read)) &&
        command_memory_read_depth < SIZE_MAX && read->active < SIZE_MAX;
    if (valid) {
        command_memory_read = read;
        command_memory_read_depth++;
        read->active++;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_read_context_enter(actql_read_context *read) {
    return enter_command_read(read, false);
}

int actql_read_context_enter_cleanup(actql_read_context *read) {
    return enter_command_read(read, true);
}

int actql_read_context_leave(actql_read_context *read) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && command_memory_read == read &&
        command_memory_read_depth && read->active;
    if (valid) {
        if (!--command_memory_read_depth) command_memory_read = NULL;
        read->active--;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

actql_read_context *actql_read_context_current(void) {
    if (atomic_load(&command_memory_process) != getpid()) return NULL;
    actql_read_context *read = command_memory_read;
    return read && command_owner_entered(read->owner) ? read : NULL;
}

int actql_read_context_control_scope_clear(void) {
    return !command_memory_read && !command_memory_read_depth &&
        actql_native_owned_control_scope_clear();
}

int actql_read_context_try_close(actql_read_context **slot) {
    if (!slot) return ACTQL_OWNED_INVALID;
    if (!*slot) return ACTQL_OWNED_OK;
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_OK;
    actql_read_context *read = *slot;
    if (read) {
        actql_read_context **link = &command_memory_reads;
        while (*link && *link != read) link = &(*link)->next;
        if (!*link) status = ACTQL_OWNED_INVALID;
        else if (read->users || read->active) status = ACTQL_OWNED_BUSY;
        else {
            read->closing = true;
            actql_owned_capacity *owner = read->owner;
            for (command_memory_allocation *item = owner->allocations; item; item = item->next)
                if (item->read == read) { status = ACTQL_OWNED_BUSY; break; }
            if (status == ACTQL_OWNED_OK) {
                *link = read->next;
                owner->readers--;
                owner->used -= sizeof(*read);
                *slot = NULL;
                free(read);
            }
        }
    }
    unlock_command_memory();
    return status;
}

static void *allocate_command_file_outside_read(size_t bytes) {
    if (bytes > PTRDIFF_MAX) return NULL;
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    for (size_t index = 0; index < ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS; index++) {
        if (command_memory_detached_files[index]) continue;
        return command_memory_detached_files[index] = calloc(1, bytes);
    }
    return NULL;
#else
    void *value = NULL;
    allocate_command_memory(NULL, NULL, bytes ? bytes : 1, 1, COMMAND_FILE, &value);
    return value;
#endif
}

static int release_command_file_outside_read(void *address) {
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    for (size_t index = 0; index < ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS; index++) {
        if (command_memory_detached_files[index] != address) continue;
        free(address);
        command_memory_detached_files[index] = NULL;
        return ACTQL_OWNED_OK;
    }
    return ACTQL_OWNED_INVALID;
#else
    command_memory_allocation **link = find_command_allocation(&command_memory_detached_files, address);
    return retire_command_memory(link, NULL);
#endif
}

static void *command_read_allocate(size_t bytes, enum command_memory_kind kind) {
    if (!lock_command_memory()) return NULL;
    void *value = NULL;
    actql_read_context *read = command_memory_read;
    if (read && current_command_read(read) && !read->closing)
        allocate_command_memory(read->owner, read, bytes, 1, kind, &value);
    else if (!read && !command_memory_read_depth && kind == COMMAND_FILE)
        value = allocate_command_file_outside_read(bytes);
    unlock_command_memory();
    return value;
}

int actql_native_owned_checked_read_working_status(actql_owned_capacity *owner, size_t bytes) {
    size_t metadata = sizeof(command_memory_allocation);
    if (!bytes || bytes > PTRDIFF_MAX - metadata || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && current_command_owner(owner) &&
        command_memory_read && current_command_read(command_memory_read) &&
        !command_memory_read->closing) {
        status = command_memory_can_charge(owner, metadata + bytes)
            ? ACTQL_OWNED_OK : ACTQL_OWNED_EXHAUSTED;
    }
    unlock_command_memory();
    return status;
}

static int command_read_free(void *address, enum command_memory_kind kind) {
    if (!address) return ACTQL_OWNED_OK;
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    for (actql_owned_capacity *owner = command_memory_owners; owner; owner = owner->next) {
        command_memory_allocation **link = find_command_allocation(&owner->allocations, address);
        if (!*link) continue;
        if ((*link)->kind == kind) status = retire_command_memory(link, owner);
        goto done;
    }
    if (kind == COMMAND_FILE) status = release_command_file_outside_read(address);
done:
    unlock_command_memory();
    return status;
}

void *actql_native_file_scoped_allocate(size_t bytes) {
    return command_read_allocate(bytes, COMMAND_FILE);
}

void *actql_native_file_scoped_callocate(size_t count, size_t bytes) {
    return (!bytes || count <= SIZE_MAX / bytes) ? command_read_allocate(count * bytes, COMMAND_FILE) : NULL;
}

void actql_native_file_scoped_free(void *address) {
    if (command_read_free(address, COMMAND_FILE) != ACTQL_OWNED_OK) moonbit_panic();
}

void *actql_native_private_scoped_allocate(size_t bytes) {
    return command_read_allocate(bytes, COMMAND_PRIVATE);
}

void *actql_native_private_scoped_callocate(size_t count, size_t bytes) {
    return bytes && count <= SIZE_MAX / bytes ? command_read_allocate(count * bytes, COMMAND_PRIVATE) : NULL;
}

int actql_native_private_scoped_free(void *address) {
    return command_read_free(address, COMMAND_PRIVATE);
}

int actql_native_private_scoped_contains_allocation(actql_read_context *read,
    actql_owned_capacity *owner, const void *address, size_t bytes) {
    if (!address || !bytes || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && read->owner == owner && current_command_read(read);
    if (valid) {
        command_memory_allocation *item = *find_command_allocation(&owner->allocations, address);
        valid = item && item->read == read && item->kind == COMMAND_PRIVATE && bytes <= item->bytes;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_read_context_cleanup_thread_current(actql_read_context *read) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && pthread_equal(read->constructor, pthread_self());
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

int actql_read_context_cleanup_snapshot(actql_read_context *read, uint64_t *out, size_t count) {
    if (!out || count != 16 || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_read(read) && pthread_equal(read->constructor, pthread_self());
    for (size_t i = 0; valid && i < count; i++) valid = out[i] == 0;
    if (valid) {
        out[0] = read->users;
        out[1] = read->active;
        out[12] = read->closing;
        out[13] = command_memory_read == read;
        out[14] = command_memory_owner == read->owner;
        out[15] = sizeof(*read);
        for (command_memory_allocation *item = read->owner->allocations; item; item = item->next) {
            if (item->read != read) continue;
            size_t pages = command_round(item->bytes, read->owner->page_size) / read->owner->page_size;
            if (item->kind == COMMAND_FILE) {
                out[2]++;
                out[3] += pages;
            } else if (item->kind == COMMAND_PRIVATE) {
                out[4] += pages;
                out[5]++;
                out[6] += item->bytes;
                out[7] += item->bytes;
                if (!out[10] || out[10] > item->bytes) out[10] = item->bytes;
                if (out[11] < item->bytes) out[11] = item->bytes;
            }
        }
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}
