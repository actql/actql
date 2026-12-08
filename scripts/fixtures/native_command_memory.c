#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define ACTQL_NATIVE_COMMAND_STANDARD_MEMORY
#include "command_scope.inc"
#include "read_lifetime.inc"

void moonbit_panic(void) { abort(); }

static void requires_original_domain(actql_owned_capacity *root, command_memory_allocation *extent,
    actql_owned_extent_loan *loan, actql_owned_extent_view *view) {
    actql_owned_extent_loan copied_loan = *loan;
    copied_loan.original = &copied_loan;
    actql_owned_extent_view rejected = {0};
    assert(command_view_open(extent, &copied_loan, &rejected) == ACTQL_OWNED_INVALID);
    loan->extent.generation++;
    assert(command_view_open(extent, loan, view) == ACTQL_OWNED_INVALID);
    loan->extent.generation--;
    assert(command_view_open(extent, loan, view) == ACTQL_OWNED_OK);
    actql_owned_extent_view copied_view = *view;
    copied_view.original = &copied_view;
    actql_owned_capacity *refused = NULL;
    actql_owned_capacity unused_domain = {0};
    assert(command_domain_acquire(&unused_domain, extent, &copied_view, &refused) == ACTQL_OWNED_INVALID);
    view->extent.recipe[0] ^= 1;
    assert(command_domain_acquire(&unused_domain, extent, view, &refused) == ACTQL_OWNED_INVALID);
    view->extent.recipe[0] ^= 1;
    assert(command_extent_return(extent, loan) == ACTQL_OWNED_BUSY);
    assert(command_owner_leave(root) == ACTQL_OWNED_OK);
}

static void rejects_fork(actql_owned_capacity *domain, actql_native_read_lifetime *read) {
    pid_t child = fork();
    assert(child >= 0);
    if (!child) {
        assert(command_owner_current() == NULL);
        assert(actql_native_read_current() == NULL);
        assert(command_owner_enter(domain) == ACTQL_OWNED_INVALID);
        assert(!native_read_can_enter(read));
        _exit(0);
    }
    int status;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

static void requires_original_read(actql_owned_capacity *domain, actql_native_read_lifetime *original,
    actql_native_read_lifetime *foreign) {
    assert(native_read_can_enter(original));
    native_read_enter(original);
    assert(!native_read_can_enter(foreign));
    assert(actql_native_read_current() == original);
    assert(native_read_holders(original) == 0);
    assert(command_owner_leave(domain) == ACTQL_OWNED_INVALID);
    rejects_fork(domain, original);
    size_t before = domain->ceiling - domain->used - sizeof(native_read_buffer);
    assert(command_read_preflight(domain, before) == ACTQL_OWNED_OK);
    void *memory = actql_native_read_buffer_allocate(37);
    assert(memory != NULL);
    uint64_t inventory[16] = {0};
    assert(native_read_observe_buffers(original, inventory));
    assert(inventory[2] == 1 && inventory[3] == 1);
    uint64_t work[5] = {0}, capacity[16] = {0};
    assert(command_owner_work(domain, work, 5) == ACTQL_OWNED_OK);
    assert(work[0] == 1 && work[1] == 37 && work[3] == 0);
    assert(command_owner_inventory(domain, capacity, 16) == ACTQL_OWNED_OK);
    assert(capacity[3] == domain->used && capacity[4] >= capacity[3]);
    size_t after = before - 37 - sizeof(native_read_buffer);
    assert(command_read_preflight(domain, before) == ACTQL_OWNED_EXHAUSTED);
    assert(command_read_preflight(domain, after + 1) == ACTQL_OWNED_EXHAUSTED);
    assert(actql_native_read_buffer_allocate(after + 1) == NULL);
    assert(command_read_preflight(domain, after) == ACTQL_OWNED_OK);
    void *remaining = actql_native_read_buffer_allocate(after);
    assert(remaining != NULL);
    actql_native_read_buffer_free(remaining);
    assert(command_read_preflight(domain, after) == ACTQL_OWNED_OK);
    native_read_leave();
    assert(!native_read_begin_close(original));
    assert(native_read_can_enter(original));
    native_read_enter(original);
    assert(actql_native_read_buffer_allocate(37) == NULL);
    native_read_leave();
    actql_native_read_buffer_free(memory);
    assert(native_read_begin_close(original));
    assert(native_read_detach_storage(original) == ACTQL_OWNED_OK);
}

static void bounds_files_outside_read(void) {
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    const size_t count = ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS;
#else
    const size_t count = 4;
#endif
    void *files[count];
    for (size_t index = 0; index < count; index++) {
        files[index] = actql_native_read_buffer_callocate(32, 1);
        assert(files[index]);
    }
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    assert(actql_native_read_buffer_allocate(32) == NULL);
#endif
    for (size_t index = 0; index < count; index++) actql_native_read_buffer_free(files[index]);
}

int main(void) {
    assert(command_owner_scope_clear() == 1);
    bounds_files_outside_read();
    uint64_t page = (uint64_t)sysconf(_SC_PAGESIZE);
    assert(page && page < 1 << 20);
    unsigned char recipe[32] = {1};
    actql_owned_capacity root_storage = {0}, domain_storage = {0};
    actql_owned_capacity *root = NULL, *domain = NULL;
    assert(command_backing_acquire(&root_storage, 32 * page, 19, recipe, &root) == ACTQL_OWNED_OK);
    assert(command_owner_claim(root, 20, recipe) == ACTQL_OWNED_INVALID);
    assert(command_owner_claim(root, 19, recipe) == ACTQL_OWNED_OK);
    uint64_t capacity = 0, control = 0, rounded = 0;
    assert(command_owner_capacity_bytes(root, &capacity) == ACTQL_OWNED_OK && capacity == 32 * page);
    assert(command_owner_control_bytes(root, &control) == ACTQL_OWNED_OK && control == page);
    assert(command_owner_rounded_bytes(root, 1, &rounded) == ACTQL_OWNED_OK && rounded == page);
    assert(command_owner_enter(root) == ACTQL_OWNED_OK);
    assert(command_owner_scope_clear() == 0);
    void *allocation = NULL;
    command_memory_allocation extent_storage = {0};
    assert(command_extent_reserve(&extent_storage, root, 8 * page, &allocation) == ACTQL_OWNED_OK);
    actql_owned_extent_loan loan = {0};
    assert(command_extent_lend(root, &extent_storage, 8 * page, &loan) == ACTQL_OWNED_OK);
    actql_owned_extent_view view = {0};
    requires_original_domain(root, &extent_storage, &loan, &view);
    assert(command_owner_close(&root) == ACTQL_OWNED_BUSY);
    assert(command_owner_enter(root) == ACTQL_OWNED_OK);
    assert(command_owner_leave(root) == ACTQL_OWNED_OK);
    assert(command_domain_acquire(&domain_storage, &extent_storage, &view, &domain) == ACTQL_OWNED_OK);
    assert(command_domain_matches_view(domain, &view, getpid()) == ACTQL_OWNED_OK);
    assert(command_domain_matches_view(domain, &view, (int64_t)getpid() + 1) == ACTQL_OWNED_INVALID);
    assert(command_domain_claim(domain) == ACTQL_OWNED_OK);
    assert(command_owner_enter(domain) == ACTQL_OWNED_OK);
    assert(command_owner_enter(root) == ACTQL_OWNED_INVALID);
    assert(command_owner_bound(domain, 3 * page) == ACTQL_OWNED_OK);
    assert(command_owner_bound(domain, 8 * page) == ACTQL_OWNED_INVALID);
    actql_native_read_lifetime first, second;
    native_read_initialize(&first);
    native_read_initialize(&second);
    assert(native_read_attach_storage(&first, domain) == ACTQL_OWNED_OK);
    assert(native_read_attach_storage(&second, domain) == ACTQL_OWNED_OK);
    assert(command_owner_leave(domain) == ACTQL_OWNED_OK);
    assert(command_domain_close(&extent_storage, &view, &domain) == ACTQL_OWNED_BUSY);
    assert(command_owner_enter(domain) == ACTQL_OWNED_OK);
    requires_original_read(domain, &first, &second);
    assert(native_read_begin_close(&second));
    assert(native_read_detach_storage(&second) == ACTQL_OWNED_OK);
    assert(command_domain_close(&extent_storage, &view, &domain) == ACTQL_OWNED_BUSY);
    assert(command_view_close(&extent_storage, &view) == ACTQL_OWNED_BUSY);
    assert(command_owner_leave(domain) == ACTQL_OWNED_OK);
    assert(command_domain_close(&extent_storage, &view, &domain) == ACTQL_OWNED_OK);
    assert(command_view_close(&extent_storage, &view) == ACTQL_OWNED_OK);
    assert(command_extent_return(&extent_storage, &loan) == ACTQL_OWNED_OK);
    assert(command_extent_retire(root, &extent_storage) == ACTQL_OWNED_OK);
    assert(command_owner_close(&root) == ACTQL_OWNED_OK);
}
