/* The same selected SQLite and Read ports as the stock Native command. */
#define ACTQL_SCOPED_READ_ALLOCATOR
#define ACTQL_NATIVE_COMMAND_STANDARD_MEMORY
#define ACTQL_SQLITE_NATIVE_READ_CUSTODY
#include "../../../src/platform_native/sqlite/sqlite_stub.c"
#include "../../../src/platform_native/host_bootstrap/bootstrap_stub.c"
#include <assert.h>

typedef struct {
    actql_bootstrap_backing *backing;
    actql_bootstrap_extent *extent;
    actql_bootstrap_region *loan;
    actql_bootstrap_view *view;
    actql_bootstrap_domain *domain;
} test_read;

MOONBIT_FFI_EXPORT void *actql_test_commit_scope_prepare_read(void) {
    const unsigned char recipe[32] = {17};
    int64_t bytes = 64 * (int64_t)sysconf(_SC_PAGESIZE);
    test_read *read = moonbit_make_external_object(keep_physical_custody, sizeof(*read));
    read->backing = actql_bootstrap_acquire(2 * bytes, 1, recipe);
    assert(actql_bootstrap_claim(read->backing, 1, recipe) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_enter_scope(read->backing) == ACTQL_OWNED_OK);
    read->extent = actql_bootstrap_allocate_in_process_domain(read->backing, bytes);
    read->loan = actql_bootstrap_lend_region_in_process(read->backing, read->extent, 0, bytes, 1);
    read->view = actql_bootstrap_view_region_in_process(read->backing, read->extent, read->loan, 0, bytes);
    read->domain = actql_bootstrap_acquire_domain(read->view);
    assert(actql_bootstrap_transfer_domain(read->domain) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_leave_scope(read->backing) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_prepare_read_context(read->domain) == ACTQL_OWNED_OK);
    return read;
}

MOONBIT_FFI_EXPORT int32_t actql_test_commit_scope_enter_read(test_read *read) {
    return actql_bootstrap_enter_read_context(read->domain);
}

MOONBIT_FFI_EXPORT int32_t actql_test_commit_scope_leave_read(test_read *read) {
    return actql_bootstrap_leave_read_context(read->domain);
}

MOONBIT_FFI_EXPORT void actql_test_commit_scope_retire_read(test_read *read) {
    assert(actql_bootstrap_close_read_context(read->domain) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_enter_scope(read->backing) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_close_domain(read->view, read->domain) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_close_region_view(read->backing, read->extent, read->loan, read->view) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_return_region(read->backing, read->extent, read->loan) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_retire(read->backing, read->extent) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_leave_scope(read->backing) == ACTQL_OWNED_OK);
    assert(actql_bootstrap_close(read->backing) == ACTQL_OWNED_OK);
    moonbit_decref(read->domain);
    moonbit_decref(read->view);
    moonbit_decref(read->loan);
    moonbit_decref(read->extent);
    moonbit_decref(read->backing);
}
