/* The stock command keeps these original scope and capacity records inside
 * existing Native receivers. No managed payload or component allocation is
 * serviced here. */
#include "../../../packages/python-local-runtime/native/pre-root/owned_region.h"
#include <pthread.h>
#include <stdlib.h>

typedef struct actql_read_context actql_read_context;
extern void moonbit_panic(void);

typedef struct command_memory_allocation {
    actql_owned_capacity *owner;
    actql_owned_extent_loan *loan;
    actql_owned_extent_view *view;
    size_t bytes;
} command_memory_allocation;

struct actql_owned_capacity {
    actql_owned_capacity *original;
    command_memory_allocation *extent;
    actql_owned_extent_view *view;
    size_t limit, ceiling, used, peak, page_size, active, readers, children;
    uint64_t generation;
    unsigned char recipe[32];
    uint64_t work[5];
    bool work_overflow, transferred, closing, bound;
};

static _Atomic pid_t command_memory_process;
static pthread_mutex_t command_memory_mutex = PTHREAD_MUTEX_INITIALIZER;
static _Thread_local actql_owned_capacity *command_memory_owner;
static _Thread_local size_t command_memory_owner_depth;
static bool command_read_scope_active(void);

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
    return owner && owner->original == owner;
}

static bool command_owner_entered(const actql_owned_capacity *owner) {
    return command_memory_owner_depth != 0 && command_memory_owner == owner;
}

static bool current_command_owner(const actql_owned_capacity *owner) {
    return command_owner_entered(owner) && owner->transferred && !owner->closing;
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

static bool initialize_command_owner(actql_owned_capacity *owner, size_t limit, size_t page,
    uint64_t generation, const unsigned char recipe[32]) {
    size_t control = command_round(sizeof(actql_owned_capacity), page);
    if (owner->original || !control || control >= limit || (limit % page) != 0) return false;
    owner->original = owner;
    owner->limit = owner->ceiling = limit;
    owner->page_size = page;
    owner->used = owner->peak = control;
    owner->generation = generation;
    memcpy(owner->recipe, recipe, sizeof(owner->recipe));
    return true;
}

static int close_command_owner(actql_owned_capacity **slot) {
    actql_owned_capacity *owner = *slot;
    if (!known_command_owner(owner)) return ACTQL_OWNED_INVALID;
    if (owner->active) return ACTQL_OWNED_BUSY;
    owner->closing = true;
    if (owner->readers || owner->children) return ACTQL_OWNED_BUSY;
    owner->original = NULL;
    *slot = NULL;
    return ACTQL_OWNED_OK;
}

static int command_backing_acquire(actql_owned_capacity *storage, size_t limit,
    uint64_t generation, const unsigned char recipe[32], actql_owned_capacity **out) {
    long page = sysconf(_SC_PAGESIZE);
    if (!out || *out || !recipe || !generation || page <= 0 ||
        limit > PTRDIFF_MAX || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    if (initialize_command_owner(storage, limit, (size_t)page, generation, recipe)) *out = storage;
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_PHYSICAL_FAILURE;
}

static int command_owner_claim(actql_owned_capacity *owner, uint64_t generation,
    const unsigned char recipe[32]) {
    if (!recipe || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && !owner->view && !owner->closing &&
        !owner->transferred && owner->generation == generation &&
        memcmp(owner->recipe, recipe, sizeof(owner->recipe)) == 0;
    if (valid) owner->transferred = true;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_owner_enter(actql_owned_capacity *owner) {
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

static int command_owner_leave(actql_owned_capacity *owner) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_owner_entered(owner) &&
        owner->active && (!command_read_scope_active() || command_memory_owner_depth > 1);
    if (valid) {
        if (!--command_memory_owner_depth) command_memory_owner = NULL;
        owner->active--;
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static actql_owned_capacity *command_owner_current(void) {
    if (atomic_load(&command_memory_process) != getpid()) return NULL;
    return command_memory_owner;
}

static int command_owner_scope_clear(void) {
    pid_t process = atomic_load(&command_memory_process);
    return (process == 0 || process == getpid()) && !command_memory_owner && !command_memory_owner_depth;
}

static int command_owner_close(actql_owned_capacity **slot) {
    if (!slot) return ACTQL_OWNED_INVALID;
    if (!*slot) return ACTQL_OWNED_OK;
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = known_command_owner(*slot) && !(*slot)->view
        ? close_command_owner(slot) : ACTQL_OWNED_INVALID;
    unlock_command_memory();
    return status;
}

static bool command_memory_can_charge(const actql_owned_capacity *owner, size_t charged) {
    return owner->used <= owner->ceiling && charged <= owner->ceiling - owner->used;
}

static int command_extent_reserve(command_memory_allocation *storage,
    actql_owned_capacity *owner, size_t bytes, void **out) {
    if (!out || *out || !bytes || bytes > PTRDIFF_MAX || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && current_command_owner(owner) &&
        !owner->view && !storage->bytes && bytes % owner->page_size == 0) {
        if (!command_memory_can_charge(owner, bytes)) {
            status = ACTQL_OWNED_EXHAUSTED;
        } else {
            *storage = (command_memory_allocation){ .owner = owner, .bytes = bytes };
            owner->children++;
            owner->used += bytes;
            if (owner->used > owner->peak) owner->peak = owner->used;
            *out = storage;
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

static int command_extent_retire(actql_owned_capacity *owner, command_memory_allocation *extent) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && extent->owner == owner && owner->children) {
        if (extent->loan) {
            status = ACTQL_OWNED_BUSY;
        } else {
            owner->children--;
            owner->used -= extent->bytes;
            *extent = (command_memory_allocation){0};
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

static int command_owner_bound(actql_owned_capacity *owner, size_t bytes) {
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

static int command_owner_rounded_bytes(actql_owned_capacity *owner, size_t bytes, uint64_t *out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    size_t rounded = known_command_owner(owner) && owner->transferred &&
        !owner->closing ? command_round(bytes, owner->page_size) : 0;
    if (rounded && rounded <= owner->limit) *out = rounded;
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_owner_capacity_bytes(actql_owned_capacity *owner, uint64_t *out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    if (known_command_owner(owner)) *out = owner->limit;
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_owner_control_bytes(actql_owned_capacity *owner, uint64_t *out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    if (known_command_owner(owner)) *out = command_round(sizeof(*owner), owner->page_size);
    unlock_command_memory();
    return *out ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_owner_work(actql_owned_capacity *owner, uint64_t *out, size_t count) {
    if (!out || count != 5 || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_owner_entered(owner) && !owner->work_overflow;
    for (size_t i = 0; valid && i < count; i++) valid = out[i] == 0;
    if (valid) memcpy(out, owner->work, sizeof(owner->work));
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_owner_inventory(actql_owned_capacity *owner, uint64_t *out, size_t count) {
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

static int command_extent_lend(actql_owned_capacity *owner,
    command_memory_allocation *extent, size_t bytes, actql_owned_extent_loan *loan) {
    if (!loan || loan->original || !lock_command_memory())
        return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (known_command_owner(owner) && current_command_owner(owner) && !owner->view) {
        if (extent->owner == owner && extent->bytes == bytes && !extent->loan) {
            *loan = (actql_owned_extent_loan){ .original = loan, .owner = owner,
                .extent = { .generation = owner->generation, .capacity = owner->limit,
                    .length = bytes, .writable = true },
                .local_process = getpid(), .domain_storage = true };
            memcpy(loan->extent.recipe, owner->recipe, sizeof(owner->recipe));
            extent->loan = loan;
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

static bool command_loan_current(const command_memory_allocation *item,
                                 const actql_owned_extent_loan *loan) {
    if (!loan || loan->original != loan || loan->local_process != getpid() ||
        loan->returned || !loan->domain_storage || !item ||
        item->owner != loan->owner || item->loan != loan || !known_command_owner(loan->owner))
        return false;
    const actql_owned_extent_reference *extent = &loan->extent;
    if (extent->generation != loan->owner->generation || extent->capacity != loan->owner->limit ||
        extent->device || extent->inode || extent->offset || !extent->writable ||
        memcmp(extent->recipe, loan->owner->recipe, sizeof(extent->recipe)) != 0)
        return false;
    return item->bytes == extent->length;
}

static int command_view_open(command_memory_allocation *extent,
    actql_owned_extent_loan *loan, actql_owned_extent_view *view) {
    if (!view || view->original || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = command_loan_current(extent, loan) && !loan->local_view_attempted;
    if (valid) {
        extent->view = view;
        loan->local_view_attempted = loan->local_view_live = true;
        *view = (actql_owned_extent_view){ .original = view, .extent = loan->extent,
            .payload_length = loan->extent.length, .payload_bound = true,
            .domain_storage = true, .local_loan = loan };
    }
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static bool command_view_current(const command_memory_allocation *item,
                                 const actql_owned_extent_view *view) {
    if (!view || view->original != view || !view->payload_bound) return false;
    if (!command_loan_current(item, view->local_loan) || item->view != view) return false;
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

static int command_domain_acquire(actql_owned_capacity *storage, command_memory_allocation *extent,
    actql_owned_extent_view *view, actql_owned_capacity **out) {
    if (!out || *out || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_view_current(extent, view) && !view->domain_attempted) {
        view->domain_attempted = true;
        if (initialize_command_owner(storage, view->payload_length,
            view->local_loan->owner->page_size, view->extent.generation, view->extent.recipe)) {
            storage->view = view;
            storage->extent = extent;
            *out = storage;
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
        command_view_current(owner->extent, view) && view->domain_live;
}

static int command_domain_claim(actql_owned_capacity *owner) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = known_command_owner(owner) && command_domain_current(owner, owner->view) &&
        !owner->transferred && !owner->closing;
    if (valid) owner->transferred = true;
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_domain_matches_view(actql_owned_capacity *owner,
    const actql_owned_extent_view *view, int64_t process) {
    if (process != getpid() || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    bool valid = command_domain_current(owner, view);
    unlock_command_memory();
    return valid ? ACTQL_OWNED_OK : ACTQL_OWNED_INVALID;
}

static int command_domain_close(command_memory_allocation *extent,
    actql_owned_extent_view *view, actql_owned_capacity **slot) {
    if (!slot || !lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_view_current(extent, view)) {
        if (!*slot && !view->domain_live) status = ACTQL_OWNED_OK;
        else if (*slot && (*slot)->extent == extent && command_domain_current(*slot, view)) {
            status = close_command_owner(slot);
            if (status == ACTQL_OWNED_OK) view->domain_live = false;
        }
    }
    unlock_command_memory();
    return status;
}

static int command_view_close(command_memory_allocation *extent, actql_owned_extent_view *view) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_view_current(extent, view)) {
        if (view->domain_live) status = ACTQL_OWNED_BUSY;
        else {
            extent->view = NULL;
            view->local_loan->local_view_live = false;
            *view = (actql_owned_extent_view){0};
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}

static int command_extent_return(command_memory_allocation *extent, actql_owned_extent_loan *loan) {
    if (!lock_command_memory()) return ACTQL_OWNED_INVALID;
    int status = ACTQL_OWNED_INVALID;
    if (command_loan_current(extent, loan)) {
        status = ACTQL_OWNED_BUSY;
        if (!extent->view && !loan->local_view_live) {
            extent->loan = NULL;
            loan->returned = true;
            status = ACTQL_OWNED_OK;
        }
    }
    unlock_command_memory();
    return status;
}
