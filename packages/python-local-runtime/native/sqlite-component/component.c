/* A dedicated translation unit: every upstream SQLite symbol has internal
 * linkage. No sqlite3_* symbol can resolve to the system/Python instance. */
#define _DARWIN_C_SOURCE
#define SQLITE_API static
#define SQLITE_EXTERN
#define SQLITE_OMIT_AUTOINIT 1
#define SQLITE_ZERO_MALLOC 1
#define SQLITE_ENABLE_MEMSYS5 1
#define SQLITE_OMIT_LOAD_EXTENSION 1
#define SQLITE_THREADSAFE 1
#include "sqlite3.c"
#include "component.h"
#include <limits.h>
#include "api.h"
#if defined(ACTQL_SQLITE_COMMAND_HEAP)
#include "read_lifetime.h"
typedef actql_native_read_lifetime component_read;
#else
#include "owned_capacity.h"
typedef actql_read_context component_read;
#endif
#include <dlfcn.h>
#include <pthread.h>
#include <stdalign.h>
#include <stdatomic.h>
#include <unistd.h>

#if !defined(ACTQL_SQLITE_COMMAND_HEAP)
/* Import the original provider for the separate legacy component build. */
extern actql_read_context *actql_bootstrap_current_read_context(void);
extern int actql_read_context_retain(actql_read_context *);
extern int actql_read_context_release_after_owner_ack(actql_read_context *);
extern void *actql_native_file_scoped_allocate(size_t);
extern void actql_native_file_scoped_free(void *);
#endif

/* One Library binding per component lifetime, never per Run or on reopen.
 * A nonblocking physical entry fence rejects competing/reentrant operations;
 * it does not schedule calls, retry requests or issue a new Library authority.
 * These fields do not reconstruct Host, Store, current authorization or grants. */
static component_read *component_context;
static _Atomic(pid_t) component_process;
static atomic_flag component_entry = ATOMIC_FLAG_INIT;
#if !defined(ACTQL_SQLITE_COMMAND_HEAP)
static actql_owned_capacity *component_lease;
#endif
static void *component_heap;
static int component_shutdown_ack;
static int component_attempted, component_ready, component_stopped;
static int component_retained;
static int component_api_borrowed;


/* SQLite's unix VFS deliberately logs and drops close(2) errors. The original
 * component must nevertheless retain each unconfirmed descriptor and its heap
 * backing. Reserve its carrier BEFORE open, and never retry an uncertain close
 * (including EINTR). These are original physical children, not resource credit.
 * The private unix system-call table belongs to this translation unit alone. */
typedef struct component_descriptor {
    struct component_descriptor *next;
    int descriptor;
    int close_consumed;
    int close_error;
} component_descriptor;
static component_descriptor *component_descriptors;
static sqlite3_mutex *component_descriptor_mutex;
static int component_descriptor_unknown;
static int component_close_descriptor(int fd);
static int component_shared_wal_open_conflict(int fd);

static int component_open_descriptor(const char *path, int flags, int mode) {
    component_descriptor *child = sqlite3_malloc(sizeof(*child));
    if (child == NULL) { errno = ENOMEM; return -1; }
    sqlite3_mutex_enter(component_descriptor_mutex);
    if (component_descriptor_unknown) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        sqlite3_free(child); errno = EIO; return -1;
    }
    int fd = posixOpen(path, flags, mode);
    int error = errno;
    int conflict = fd >= 0 && component_shared_wal_open_conflict(fd);
    if (fd >= 0) {
        *child = (component_descriptor){component_descriptors, fd, 0, 0};
        component_descriptors = child;
    }
    sqlite3_mutex_leave(component_descriptor_mutex);
    if (fd < 0) sqlite3_free(child);
    if (conflict) {
        if (component_close_descriptor(fd) == 0) errno = EBUSY;
        return -1;
    }
    errno = error;
    return fd;
}

static int component_close_descriptor(int fd) {
    sqlite3_mutex_enter(component_descriptor_mutex);
    component_descriptor **slot = &component_descriptors;
    while (*slot != NULL && (*slot)->descriptor != fd) slot = &(*slot)->next;
    component_descriptor *child = *slot;
    if (child == NULL || child->close_consumed) {
        component_descriptor_unknown = 1;
        sqlite3_mutex_leave(component_descriptor_mutex);
        errno = EIO; return -1;
    }
    child->close_consumed = 1;
    int result = close(fd);
    int error = errno;
    if (result == 0) *slot = child->next;
    else {
        child->close_error = error;
        component_descriptor_unknown = 1;
    }
    sqlite3_mutex_leave(component_descriptor_mutex);
    if (result == 0) sqlite3_free(child);
    errno = error;
    return result;
}

static int component_current(void) {
#if defined(ACTQL_SQLITE_COMMAND_HEAP)
    return component_process == getpid() &&
        actql_native_read_is_current(component_context);
#else
    return component_context != NULL && component_process == getpid() &&
        actql_bootstrap_current_read_context() == component_context &&
        actql_native_owned_current() == component_lease;
#endif
}

typedef struct component_shared_wal component_shared_wal;
typedef struct component_shared_map component_shared_map;
struct component_shared_map {
    component_shared_map *next;
    component_shared_wal *owner;
    void *address;
    size_t bytes;
    int unmap_unknown;
};

struct component_shared_wal {
    /* Leading method table, retained until checked physical close. */
    sqlite3_io_methods methods;
    const sqlite3_io_methods *original_methods;
    component_shared_wal *next;
    unixFile *file;
    uint64_t device;
    uint64_t inode;
    size_t bytes;
    size_t mapped;
    pthread_t map_thread;
    int map_active;
};

static component_shared_wal *component_shared_wals;
static component_shared_map *component_shared_maps;
/* The descriptor mutex protects the live xShmMap loan on each original WAL.
 * The VFS opens and extends SHM inside that call, so only its thread may
 * associate the resulting mmap with the selected database. */
static component_shared_wal *component_map_owner_locked(pthread_t thread) {
    for (component_shared_wal *owner = component_shared_wals; owner != NULL; owner = owner->next) {
        if (owner->map_active && pthread_equal(owner->map_thread, thread)) return owner;
    }
    return NULL;
}

/* Called with the descriptor mutex held. A second connection in this same
 * component must not share an inode and map under an unselected method table. */
static int component_shared_wal_open_conflict(int fd) {
    if (component_shared_wals == NULL) return 0;
    struct stat info;
    if (fstat(fd, &info) != 0) return 1;
    for (component_shared_wal *owner = component_shared_wals; owner != NULL; owner = owner->next) {
        if (owner->device == (uint64_t)info.st_dev && owner->inode == (uint64_t)info.st_ino)
            return 1;
    }
    return 0;
}

static void *component_map_shared_wal(void *address, size_t length, int protection,
                                      int flags, int fd, off_t offset) {
    sqlite3_mutex_enter(component_descriptor_mutex);
    component_shared_wal *owner = component_map_owner_locked(pthread_self());
    if (owner == NULL) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        return mmap(address, length, protection, flags, fd, offset);
    }
    if (owner->file->pShm == NULL || owner->file->pShm->pShmNode->hShm != fd || fd < 0) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        errno = EIO;
        return MAP_FAILED;
    }

    if (offset < 0 || (uint64_t)offset > owner->bytes ||
        length == 0 || length > owner->bytes - (size_t)offset ||
        length > owner->bytes - owner->mapped) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        errno = ENOMEM;
        return MAP_FAILED;
    }
    sqlite3_mutex_leave(component_descriptor_mutex);
    component_shared_map *child = sqlite3_malloc(sizeof(*child));
    if (child == NULL) {
        errno = ENOMEM;
        return MAP_FAILED;
    }
    void *result = mmap(address, length, protection, flags, fd, offset);
    int error = errno;
    if (result == MAP_FAILED) {
        sqlite3_free(child);
    } else {
        sqlite3_mutex_enter(component_descriptor_mutex);
        *child = (component_shared_map){component_shared_maps, owner, result, length, 0};
        component_shared_maps = child;
        owner->mapped += length;
        sqlite3_mutex_leave(component_descriptor_mutex);
    }
    errno = error;
    return result;
}

static int component_unmap_shared_wal(void *address, size_t length) {
    sqlite3_mutex_enter(component_descriptor_mutex);
    component_shared_map **slot = &component_shared_maps;
    while (*slot != NULL && (*slot)->address != address) slot = &(*slot)->next;
    component_shared_map *child = *slot;
    if (child == NULL) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        return munmap(address, length);
    }
    /* SQLite passes one WAL-index region to munmap, even when one native
     * mapping spans multiple regions. The tracked extent is page-aligned. */
    if (child->unmap_unknown || length != 32768) {
        child->unmap_unknown = 1;
        sqlite3_mutex_leave(component_descriptor_mutex);
        errno = EIO;
        return -1;
    }
    int result = munmap(address, child->bytes);
    int error = errno;
    if (result == 0) {
        *slot = child->next;
        child->owner->mapped -= child->bytes;
    } else {
        child->unmap_unknown = 1;
    }
    sqlite3_mutex_leave(component_descriptor_mutex);
    if (result == 0) sqlite3_free(child);
    errno = error;
    return result;
}

static int component_admit_shared_wal_map(sqlite3_file *file, int index, int size,
                                         int extend, void volatile **output) {
    *output = NULL;
    component_shared_wal *owner = (component_shared_wal *)file->pMethods;
    if (index < 0 || size != 32768) return SQLITE_IOERR_SHMMAP;
    sqlite3_int64 regions = unixShmRegionPerMap();
    sqlite3_int64 required = (((sqlite3_int64)index + regions) / regions) * regions * size;
    pthread_t thread = pthread_self();
    sqlite3_mutex_enter(component_descriptor_mutex);
    if (owner->file != (unixFile *)file || owner->map_active ||
        component_map_owner_locked(thread) != NULL) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        return SQLITE_IOERR_SHMMAP;
    }
    /* The original function can grow the sidecar before mmap. Reject here,
     * including SQLite's ordinary read probe requesting a mapping. */
    if (required > INT_MAX || (size_t)required > owner->bytes) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        return SQLITE_FULL;
    }
    owner->map_thread = thread;
    owner->map_active = 1;
    sqlite3_mutex_leave(component_descriptor_mutex);

    int result = owner->original_methods->xShmMap(file, index, size, extend, output);

    sqlite3_mutex_enter(component_descriptor_mutex);
    owner->map_active = 0;
    sqlite3_mutex_leave(component_descriptor_mutex);
    return result;
}

static int component_close_shared_wal_file(sqlite3_file *file) {
    component_shared_wal *owner = (component_shared_wal *)file->pMethods;
    int result = owner->original_methods->xClose(file);
    if (result == SQLITE_OK) {
        sqlite3_mutex_enter(component_descriptor_mutex);
        owner->file = NULL;
        sqlite3_mutex_leave(component_descriptor_mutex);
    }
    return result;
}

static int component_bind_shared_wal_impl(void *original, uint64_t device,
                                          uint64_t inode, size_t bytes,
                                          void **selected) {
    if (!component_ready || !component_current() || original == NULL || selected == NULL ||
        *selected != NULL || bytes == 0 || bytes > INT_MAX)
        return ACTQL_SQLITE_COMPONENT_INVALID;
    component_shared_wal *owner = sqlite3_malloc(sizeof(*owner));
    if (owner == NULL) return ACTQL_SQLITE_COMPONENT_FAILED;

    sqlite3 *database = original;
    sqlite3_file *io = NULL;
    sqlite3_mutex *mutex = sqlite3_db_mutex(database);
    if (mutex == NULL) {
        sqlite3_free(owner);
        return ACTQL_SQLITE_COMPONENT_INVALID;
    }
    sqlite3_mutex_enter(mutex);
    int result = sqlite3_file_control(database, "main", SQLITE_FCNTL_FILE_POINTER, &io);
    if (result == SQLITE_OK && (io == NULL || io->pMethods == NULL ||
        io->pMethods->xShmMap != unixShmMap || io->pMethods->xShmUnmap != unixShmUnmap))
        result = SQLITE_CANTOPEN;
    if (result == SQLITE_OK) {
        unixFile *file = (unixFile *)io;
        struct stat physical;
        unixEnterMutex();
        int separate = file->pInode != NULL && file->pInode->nRef == 1 &&
            file->pInode->pShmNode == NULL && file->pInode->pUnused == NULL;
        if (!separate || (file->ctrlFlags & UNIXFILE_EXCL) != 0 ||
            fstat(file->h, &physical) != 0 || !S_ISREG(physical.st_mode) ||
            (uint64_t)physical.st_dev != device || (uint64_t)physical.st_ino != inode) {
            result = SQLITE_CANTOPEN;
        } else {
            *owner = (component_shared_wal){.methods = *io->pMethods,
                .original_methods = io->pMethods, .file = file,
                .device = device, .inode = inode, .bytes = bytes};
            owner->methods.xClose = component_close_shared_wal_file;
            owner->methods.xShmMap = component_admit_shared_wal_map;
            sqlite3_mutex_enter(component_descriptor_mutex);
            for (component_descriptor *child = component_descriptors; child != NULL; child = child->next) {
                struct stat peer;
                if (child->descriptor != file->h && fstat(child->descriptor, &peer) == 0 &&
                    peer.st_dev == physical.st_dev && peer.st_ino == physical.st_ino) {
                    result = SQLITE_BUSY;
                    break;
                }
            }
            if (result == SQLITE_OK) {
                owner->next = component_shared_wals;
                component_shared_wals = owner;
                io->pMethods = &owner->methods;
                *selected = owner;
            }
            sqlite3_mutex_leave(component_descriptor_mutex);
        }
        unixLeaveMutex();
    }
    sqlite3_mutex_leave(mutex);
    if (result != SQLITE_OK) sqlite3_free(owner);
    return result == SQLITE_OK ? ACTQL_SQLITE_COMPONENT_OK : ACTQL_SQLITE_COMPONENT_FAILED;
}

static int component_retire_shared_wal_impl(void **selected) {
    if (!component_ready || !component_current() || selected == NULL || *selected == NULL)
        return ACTQL_SQLITE_COMPONENT_INVALID;
    sqlite3_mutex_enter(component_descriptor_mutex);
    component_shared_wal **slot = &component_shared_wals;
    while (*slot != NULL && *slot != *selected) slot = &(*slot)->next;
    component_shared_wal *owner = *slot;
    if (owner == NULL) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        return ACTQL_SQLITE_COMPONENT_INVALID;
    }
    if (owner->file != NULL || owner->map_active || owner->mapped != 0 || component_descriptor_unknown) {
        sqlite3_mutex_leave(component_descriptor_mutex);
        return ACTQL_SQLITE_COMPONENT_BUSY;
    }
    *slot = owner->next;
    *selected = NULL;
    sqlite3_mutex_leave(component_descriptor_mutex);
    sqlite3_free(owner);
    return ACTQL_SQLITE_COMPONENT_OK;
}

#if !defined(ACTQL_SQLITE_COMMAND_HEAP)
static int component_provider_origin(void) {
    Dl_info original, observed;
    if (!dladdr((void *)actql_bootstrap_current_read_context, &original)) return 0;
    void *entries[] = {(void *)actql_read_context_retain,
        (void *)actql_read_context_release_after_owner_ack,
        (void *)actql_native_file_scoped_allocate,
        (void *)actql_native_file_scoped_free,
        (void *)actql_native_owned_current, (void *)actql_native_owned_retire};
    for (size_t i = 0; i < sizeof(entries) / sizeof(entries[0]); i++) {
        if (!dladdr(entries[i], &observed) ||
            observed.dli_fbase != original.dli_fbase) return 0;
    }
    return 1;
}
#endif

static int component_bind_impl(component_read *original, size_t heap_bytes, void *heap) {
    if (component_attempted || original == NULL || heap_bytes < 4096 ||
        heap_bytes > INT_MAX) return ACTQL_SQLITE_COMPONENT_INVALID;
#if defined(ACTQL_SQLITE_COMMAND_HEAP)
    if (!actql_native_read_is_current(original) || heap == NULL ||
        (uintptr_t)heap % alignof(max_align_t) != 0 ||
        sqlite3GlobalConfig.isInit || sqlite3GlobalConfig.inProgress ||
        sqlite3GlobalConfig.isMallocInit) return ACTQL_SQLITE_COMPONENT_INVALID;
#else
    if (actql_native_owned_current() == NULL ||
        actql_bootstrap_current_read_context() != original ||
        !component_provider_origin()) return ACTQL_SQLITE_COMPONENT_INVALID;
#endif
    component_attempted = 1;
#if !defined(ACTQL_SQLITE_COMMAND_HEAP)
    /* Exact-source private globals; no call to initialize/shutdown/config on
     * another library. A previously initialized candidate is never rebound. */
    if (sqlite3GlobalConfig.isInit || sqlite3GlobalConfig.inProgress ||
        sqlite3GlobalConfig.isMallocInit) return ACTQL_SQLITE_COMPONENT_FAILED;
#endif
    component_context = original;
    component_process = getpid();
#if !defined(ACTQL_SQLITE_COMMAND_HEAP)
    if (actql_read_context_retain(original) != 0)
        return ACTQL_SQLITE_COMPONENT_FAILED;
    component_lease = actql_native_owned_current();
#endif
    component_retained = 1;
    /* Metadata, rounding and fragmentation stay inside this fixed heap.
     * A null heap MUST NOT reach CONFIG_HEAP: SQLite would restore defaults. */
#if defined(ACTQL_SQLITE_COMMAND_HEAP)
    component_heap = heap;
#else
    (void)heap;
    component_heap = actql_native_file_scoped_allocate(heap_bytes);
#endif
    if (component_heap == NULL) return ACTQL_SQLITE_COMPONENT_FAILED;
    if (sqlite3_config(SQLITE_CONFIG_HEAP, component_heap, (int)heap_bytes, 16) != SQLITE_OK ||
        sqlite3_initialize() != SQLITE_OK) return ACTQL_SQLITE_COMPONENT_FAILED;
    component_descriptor_mutex = sqlite3_mutex_alloc(SQLITE_MUTEX_STATIC_VFS3);
    if (component_descriptor_mutex == NULL ||
        unixSetSystemCall(NULL, "open", (sqlite3_syscall_ptr)component_open_descriptor) != SQLITE_OK ||
        unixSetSystemCall(NULL, "close", (sqlite3_syscall_ptr)component_close_descriptor) != SQLITE_OK ||
        unixSetSystemCall(NULL, "mmap", (sqlite3_syscall_ptr)component_map_shared_wal) != SQLITE_OK ||
        unixSetSystemCall(NULL, "munmap", (sqlite3_syscall_ptr)component_unmap_shared_wal) != SQLITE_OK)
        return ACTQL_SQLITE_COMPONENT_FAILED;
    component_ready = 1;
    return ACTQL_SQLITE_COMPONENT_OK;
}

static void *component_allocate_impl(size_t bytes) {
    if (!component_ready || !component_current() || bytes == 0 || bytes > INT_MAX)
        return NULL;
    return sqlite3_malloc((int)bytes);
}

static void *component_resize_impl(void *original, size_t bytes) {
    if (!component_ready || !component_current() || bytes > INT_MAX) return NULL;
    return sqlite3_realloc(original, (int)bytes);
}

static size_t component_size_impl(void *original) {
    if (!component_ready || component_process != getpid() || original == NULL)
        return 0;
    return (size_t)sqlite3_msize(original);
}

static int component_free_impl(void *original) {
    if (!component_retained || component_process != getpid())
        return ACTQL_SQLITE_COMPONENT_INVALID;
    sqlite3_free(original);
    return ACTQL_SQLITE_COMPONENT_OK;
}

static int component_close_impl(void) {
    if (component_stopped) return component_process == getpid()
        ? ACTQL_SQLITE_COMPONENT_OK : ACTQL_SQLITE_COMPONENT_INVALID;
    if (!component_retained || !component_current())
        return ACTQL_SQLITE_COMPONENT_INVALID;
    if (component_api_borrowed) return ACTQL_SQLITE_COMPONENT_BUSY;
    if (component_descriptors != NULL || component_descriptor_unknown || component_shared_wals != NULL)
        return ACTQL_SQLITE_COMPONENT_BUSY;
    /* Engine initialization may itself hold allocations. SQLite shutdown frees
     * those, but only after all caller buffers are gone (memory_used includes
     * both). The API-table borrow separately retains DB/statement custody. */
    if (sqlite3_memory_used() != 0) return ACTQL_SQLITE_COMPONENT_BUSY;
    component_ready = 0;
    if (!component_shutdown_ack) {
        if (sqlite3_shutdown() != SQLITE_OK) return ACTQL_SQLITE_COMPONENT_BUSY;
        component_shutdown_ack = 1;
    }
#if !defined(ACTQL_SQLITE_COMMAND_HEAP)
    if (component_heap != NULL) {
        /* Direct ACK from the SAME provider and original lease. Failed retire
         * keeps the original pointer/user; retry only this cleanup, never bind,
         * shutdown, allocate a replacement or claim an internal free credit. */
        if (actql_native_owned_retire(component_lease, component_heap) != ACTQL_OWNED_OK)
            return ACTQL_SQLITE_COMPONENT_FAILED;
        component_heap = NULL;
    }
    if (actql_read_context_release_after_owner_ack(component_context) != 0)
        return ACTQL_SQLITE_COMPONENT_FAILED;
#else
    /* The loader owns this heap and releases it only after this ACK. */
    component_heap = NULL;
#endif
    component_retained = 0;
    component_stopped = 1;
    return ACTQL_SQLITE_COMPONENT_OK;
}

static int component_descriptor_ack_impl(void *unused) {
    (void)unused;
    if (!component_retained || !component_current())
        return ACTQL_SQLITE_COMPONENT_INVALID;
    sqlite3_mutex_enter(component_descriptor_mutex);
    int confirmed = !component_descriptor_unknown;
    sqlite3_mutex_leave(component_descriptor_mutex);
    return confirmed ? ACTQL_SQLITE_COMPONENT_OK : ACTQL_SQLITE_COMPONENT_BUSY;
}

static int component_readonly_heap_wal_impl(void *original) {
    if (!component_ready || !component_current() || original == NULL)
        return ACTQL_SQLITE_COMPONENT_INVALID;
    sqlite3 *database = original;
    sqlite3_mutex *mutex = sqlite3_db_mutex(database);
    sqlite3_mutex_enter(mutex);
    Btree *tree = sqlite3DbNameToBtree(database, "main");
    Pager *pager = tree == NULL ? NULL : sqlite3BtreePager(tree);
    int ready = sqlite3_db_readonly(database, "main") == 1 && pager != NULL;
    if (ready && pager->pWal != NULL) {
        /* readonly_shm on an empty exclusively owned copy yields CANTINIT,
         * and the pinned WAL reader reconstructs its index in SQLite heap.
         * Successful reads reset exclusiveMode; bShmUnreliable retains that
         * actual route. Do not mistake NORMAL shared mappings for this path. */
        Wal *wal = pager->pWal;
        ready = wal->bShmUnreliable && (wal->readOnly & WAL_SHM_RDONLY) &&
            pager->fd->pMethods->xShmMap == unixShmMap;
        if (ready) {
            unixFile *file = (unixFile *)pager->fd;
            ready = file->pShm != NULL && file->pShm->pShmNode != NULL &&
                file->pShm->pShmNode->isReadonly &&
                file->pShm->pShmNode->isUnlocked &&
                file->pShm->pShmNode->nRegion == 0;
        }
    }
    sqlite3_mutex_leave(mutex);
    return ready ? ACTQL_SQLITE_COMPONENT_OK : ACTQL_SQLITE_COMPONENT_BUSY;
}

__attribute__((visibility("default")))
const char *actql_sqlite_component_source_id(void) { return SQLITE_SOURCE_ID; }

/* The existing Library Owner still supplies authority and lifetime. This fence
 * merely prevents two physical configure/close/allocator calls racing through
 * that port. Busy leaves the original buffer and cleanup responsibility intact. */
static int component_enter_call(void) {
    if (component_process != 0 && component_process != getpid())
        return ACTQL_SQLITE_COMPONENT_INVALID;
    return atomic_flag_test_and_set_explicit(&component_entry, memory_order_acquire)
        ? ACTQL_SQLITE_COMPONENT_BUSY : ACTQL_SQLITE_COMPONENT_OK;
}
static void component_leave_call(void) {
    atomic_flag_clear_explicit(&component_entry, memory_order_release);
}

#define COMPONENT_INT_ENTRY(name, params, args) \
    __attribute__((visibility("default"))) \
    int actql_sqlite_component_##name params { \
        int entered = component_enter_call(); \
        if (entered != 0) return entered; \
        int result = component_##name##_impl args; \
        component_leave_call(); \
        return result; \
    }
#define COMPONENT_VALUE_ENTRY(name, type, params, args, missing) \
    __attribute__((visibility("default"))) \
    type actql_sqlite_component_##name params { \
        if (component_enter_call() != 0) return missing; \
        type result = component_##name##_impl args; \
        component_leave_call(); \
        return result; \
    }
#if defined(ACTQL_SQLITE_COMMAND_HEAP)
static int component_bind_command_heap_impl(component_read *read, size_t bytes, void *heap) {
    return component_bind_impl(read, bytes, heap);
}
COMPONENT_INT_ENTRY(bind_command_heap, (component_read *read, size_t bytes, void *heap),
    (read, bytes, heap))
#else
COMPONENT_INT_ENTRY(bind, (actql_read_context *original, size_t heap_bytes),
    (original, heap_bytes, NULL))
#endif
COMPONENT_INT_ENTRY(free, (void *original), (original))
COMPONENT_INT_ENTRY(close, (void), ())
COMPONENT_INT_ENTRY(descriptor_ack, (void *unused), (unused))
COMPONENT_INT_ENTRY(bind_shared_wal,
    (void *database, uint64_t device, uint64_t inode, size_t bytes, void **selected),
    (database, device, inode, bytes, selected))
COMPONENT_INT_ENTRY(retire_shared_wal, (void **selected), (selected))
COMPONENT_INT_ENTRY(readonly_heap_wal, (void *database), (database))
COMPONENT_VALUE_ENTRY(allocate, void *, (size_t bytes), (bytes), NULL)
COMPONENT_VALUE_ENTRY(resize, void *, (void *original, size_t bytes), (original, bytes), NULL)
COMPONENT_VALUE_ENTRY(size, size_t, (void *original), (original), 0)

/* close_v2 can leave a zombie connection whose statements still use the module.
 * The selected physical-close port instead uses SQLite's checked close: BUSY
 * retains the same original DB until its own statements actually finalize. */
static const actql_sqlite_component_api component_api = {
    ACTQL_SQLITE_COMPONENT_ABI, sizeof(actql_sqlite_component_api), &component_api,
    component_allocate_impl,
    sqlite3_libversion, sqlite3_libversion_number, sqlite3_open_v2, sqlite3_close,
    sqlite3_errmsg, sqlite3_exec, sqlite3_free, sqlite3_prepare_v2,
    sqlite3_bind_text, sqlite3_bind_blob, sqlite3_bind_int64, sqlite3_step,
    sqlite3_column_int64, sqlite3_column_blob, sqlite3_column_bytes,
    sqlite3_finalize, sqlite3_changes64, sqlite3_busy_timeout, sqlite3_get_autocommit,
    sqlite3_reset, sqlite3_clear_bindings
};

__attribute__((visibility("default")))
const actql_sqlite_component_api *actql_sqlite_component_borrow_api(void) {
    if (component_enter_call() != 0) return NULL;
    const actql_sqlite_component_api *result = NULL;
    if (component_ready && component_current() && !component_api_borrowed) {
        component_api_borrowed = 1;
        result = &component_api;
    }
    component_leave_call();
    return result;
}

__attribute__((visibility("default")))
int actql_sqlite_component_release_api(const actql_sqlite_component_api *original) {
    int entered = component_enter_call();
    if (entered != 0) return entered;
    int result = ACTQL_SQLITE_COMPONENT_INVALID;
    if (original == &component_api && component_api_borrowed && component_current()) {
        component_api_borrowed = 0;
        result = ACTQL_SQLITE_COMPONENT_OK;
    }
    component_leave_call();
    return result;
}
