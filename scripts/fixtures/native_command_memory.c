#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#include "command_memory.inc"

void moonbit_panic(void) { abort(); }

static void requires_original_domain(actql_owned_capacity *root,
    actql_owned_extent_loan *loan, actql_owned_extent_view *view) {
    actql_owned_extent_loan copied_loan = *loan;
    copied_loan.original = &copied_loan;
    actql_owned_extent_view rejected = {0};
    assert(actql_native_owned_view_in_process_domain(&copied_loan, &rejected) == ACTQL_OWNED_INVALID);
    loan->extent.generation++;
    assert(actql_native_owned_view_in_process_domain(loan, view) == ACTQL_OWNED_INVALID);
    loan->extent.generation--;
    assert(actql_native_owned_view_in_process_domain(loan, view) == ACTQL_OWNED_OK);
    actql_owned_extent_view copied_view = *view;
    copied_view.original = &copied_view;
    actql_owned_capacity *refused = NULL;
    assert(actql_native_owned_acquire_extent_domain(&copied_view, &refused) == ACTQL_OWNED_INVALID);
    view->extent.recipe[0] ^= 1;
    assert(actql_native_owned_acquire_extent_domain(view, &refused) == ACTQL_OWNED_INVALID);
    view->extent.recipe[0] ^= 1;
    assert(actql_native_owned_return_extent(loan) == ACTQL_OWNED_BUSY);
    assert(actql_native_owned_leave(root) == ACTQL_OWNED_OK);
}

static void requires_original_read(actql_owned_capacity *domain, actql_read_context *read,
    actql_read_context *foreign) {
    assert(actql_read_context_enter(read) == ACTQL_OWNED_OK);
    assert(actql_read_context_enter(foreign) == ACTQL_OWNED_INVALID);
    assert(actql_read_context_current() == read);
    size_t before = domain->ceiling - domain->used - sizeof(command_memory_allocation);
    assert(actql_native_owned_checked_read_working_status(domain, before) == ACTQL_OWNED_OK);
    void *memory = actql_native_private_scoped_allocate(37);
    assert(memory != NULL);
    size_t after = before - 37 - sizeof(command_memory_allocation);
    assert(actql_native_owned_checked_read_working_status(domain, before) == ACTQL_OWNED_EXHAUSTED);
    assert(actql_native_owned_checked_read_working_status(domain, after + 1) == ACTQL_OWNED_EXHAUSTED);
    assert(actql_native_private_scoped_allocate(after + 1) == NULL);
    assert(actql_native_owned_checked_read_working_status(domain, after) == ACTQL_OWNED_OK);
    void *remaining = actql_native_private_scoped_allocate(after);
    assert(remaining != NULL);
    assert(actql_native_private_scoped_free(remaining) == ACTQL_OWNED_OK);
    assert(actql_native_owned_checked_read_working_status(domain, after) == ACTQL_OWNED_OK);
    assert(actql_native_private_scoped_contains_allocation(read, domain, memory, 37) == ACTQL_OWNED_OK);
    assert(actql_native_private_scoped_contains_allocation(read, domain, memory, 38) == ACTQL_OWNED_INVALID);
    assert(actql_native_private_scoped_contains_allocation(read, domain, (char *)memory + 1, 36) == ACTQL_OWNED_INVALID);
    assert(actql_native_private_scoped_contains_allocation(foreign, domain, memory, 37) == ACTQL_OWNED_INVALID);
    assert(actql_native_owned_retire(domain, memory) == ACTQL_OWNED_INVALID);
    assert(actql_read_context_release_after_owner_ack(read) == ACTQL_OWNED_OK);
    assert(actql_read_context_try_close(&read) == ACTQL_OWNED_BUSY);
    assert(actql_read_context_leave(read) == ACTQL_OWNED_OK);
    assert(actql_read_context_try_close(&read) == ACTQL_OWNED_BUSY);
    assert(actql_read_context_enter(read) == ACTQL_OWNED_INVALID);
    assert(actql_read_context_enter_cleanup(read) == ACTQL_OWNED_OK);
    assert(actql_native_private_scoped_allocate(37) == NULL);
    assert(actql_native_private_scoped_free(memory) == ACTQL_OWNED_OK);
    assert(actql_read_context_leave(read) == ACTQL_OWNED_OK);
    assert(actql_read_context_try_close(&read) == ACTQL_OWNED_OK);
}

static void rejects_fork(actql_owned_capacity *domain, actql_read_context *read) {
    pid_t child = fork();
    assert(child >= 0);
    if (!child) {
        assert(actql_native_owned_current() == NULL);
        assert(actql_read_context_current() == NULL);
        assert(actql_native_owned_enter(domain) == ACTQL_OWNED_INVALID);
        assert(actql_read_context_enter(read) == ACTQL_OWNED_INVALID);
        _exit(0);
    }
    int status;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

static void bounds_files_outside_read(void) {
    assert(actql_native_private_scoped_allocate(64) == NULL);
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    const size_t count = ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS;
#else
    const size_t count = 4;
#endif
    void *files[count];
    for (size_t index = 0; index < count; index++) {
        files[index] = actql_native_file_scoped_allocate(32);
        assert(files[index]);
    }
#if defined(ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS)
    assert(actql_native_file_scoped_allocate(32) == NULL);
#endif
    assert(actql_native_private_scoped_free(files[0]) == ACTQL_OWNED_INVALID);
    for (size_t index = 0; index < count; index++) actql_native_file_scoped_free(files[index]);
}

int main(void) {
    bounds_files_outside_read();
    uint64_t page = (uint64_t)sysconf(_SC_PAGESIZE);
    assert(page && page < 1 << 20);
    unsigned char recipe[32] = {1};
    actql_owned_capacity *root = NULL, *domain = NULL;
    assert(actql_native_owned_acquire(32 * page, 19, recipe, &root) == ACTQL_OWNED_OK);
    assert(actql_native_owned_transfer(root, 20, recipe) == ACTQL_OWNED_INVALID);
    assert(actql_native_owned_transfer(root, 19, recipe) == ACTQL_OWNED_OK);
    assert(actql_native_owned_enter(root) == ACTQL_OWNED_OK);
    void *allocation = NULL;
    assert(actql_native_owned_allocate_in_process_domain(root, 8 * page, &allocation) == ACTQL_OWNED_OK);
    actql_owned_extent_loan loan = {0};
    assert(actql_native_owned_lend_in_process_domain(root, allocation, 8 * page, &loan) == ACTQL_OWNED_OK);
    actql_owned_extent_view view = {0};
    requires_original_domain(root, &loan, &view);
    assert(actql_native_owned_acquire_extent_domain(&view, &domain) == ACTQL_OWNED_OK);
    assert(actql_native_owned_transfer_original_domain(domain) == ACTQL_OWNED_OK);
    assert(actql_native_owned_enter(domain) == ACTQL_OWNED_OK);
    assert(actql_native_owned_enter(root) == ACTQL_OWNED_INVALID);
    assert(actql_native_owned_bound_allocations(domain, 3 * page) == ACTQL_OWNED_OK);
    assert(actql_native_owned_bound_allocations(domain, 8 * page) == ACTQL_OWNED_INVALID);
    void *overflow = NULL;
    assert(actql_native_owned_allocate(domain, 3 * page, 1, &overflow) == ACTQL_OWNED_EXHAUSTED);
    assert(overflow == NULL);
    actql_read_context *first = NULL, *second = NULL;
    assert(actql_read_context_create(domain, &first) == ACTQL_OWNED_OK);
    assert(actql_read_context_create(domain, &second) == ACTQL_OWNED_OK);
    assert(actql_read_context_retain(first) == ACTQL_OWNED_OK);
    assert(actql_read_context_retain(second) == ACTQL_OWNED_OK);
    rejects_fork(domain, first);
    requires_original_read(domain, first, second);
    assert(actql_read_context_release_after_owner_ack(second) == ACTQL_OWNED_OK);
    assert(actql_read_context_try_close(&second) == ACTQL_OWNED_OK);
    assert(actql_native_owned_close_extent_domain(&view, &domain) == ACTQL_OWNED_BUSY);
    assert(actql_native_owned_close_extent_view(&view) == ACTQL_OWNED_BUSY);
    assert(actql_native_owned_leave(domain) == ACTQL_OWNED_OK);
    assert(actql_native_owned_close_extent_domain(&view, &domain) == ACTQL_OWNED_OK);
    assert(actql_native_owned_close_extent_view(&view) == ACTQL_OWNED_OK);
    assert(actql_native_owned_return_extent(&loan) == ACTQL_OWNED_OK);
    assert(actql_native_owned_retire(root, allocation) == ACTQL_OWNED_OK);
    assert(actql_native_owned_try_close(&root) == ACTQL_OWNED_OK);
}
