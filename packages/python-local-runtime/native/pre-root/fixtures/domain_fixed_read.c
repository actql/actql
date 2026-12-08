/* Fixed backing keeps the original mapping and cleanup custody. */
#include <errno.h>
#include <stdio.h>
#include <sys/mman.h>
static int fail_protect, unmaps;

static int observed_protect(void *address, size_t length, int protection) {
    if (fail_protect && protection == PROT_NONE) {
        fail_protect--;
        errno = EIO;
        return -1;
    }
    return mprotect(address, length, protection);
}

static int observed_unmap(void *address, size_t length) {
    unmaps++;
    return munmap(address, length);
}

#define mprotect observed_protect
#define munmap observed_unmap
#include "../owned_capacity.c"
#undef mprotect
#undef munmap

static int passed;
#define CHECK(name, condition) do { \
    if (!(condition)) { fprintf(stderr, "fixed Read failed: %s\n", name); return 1; } \
    passed++; \
} while (0)

int main(void) {
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    unsigned char recipe[32] = {23};
    actql_owned_capacity *parent = NULL, *domain = NULL, *foreign = NULL;
    actql_owned_extent_loan parent_loan = {0}, foreign_loan = {0};
    actql_owned_extent_view view = {0}, foreign_view = {0};
    void *storage = NULL, *foreign_storage = NULL;
    CHECK("fixed original supplier",
        actql_native_owned_acquire(48 * page, 4, recipe, &parent) == 0 &&
        actql_native_owned_transfer(parent, 4, recipe) == 0 &&
        actql_native_owned_enter(parent) == 0 &&
        actql_native_owned_allocate_in_process_domain(parent, 24 * page, &storage) == 0 &&
        actql_native_owned_lend_in_process_domain(parent, storage, 24 * page, &parent_loan) == 0 &&
        actql_native_owned_view_in_process_domain(&parent_loan, &view) == 0 &&
        actql_native_owned_acquire_extent_domain(&view, &domain) == 0 &&
        actql_native_owned_leave(parent) == 0);
    CHECK("physical placement unavailable outside its scope",
        actql_native_owned_checked_read_working_status(domain, page) == -1);
    CHECK("equal recipe can belong to a distinct supplier",
        actql_native_owned_acquire(12 * page, 4, recipe, &foreign) == 0 &&
        actql_native_owned_transfer(foreign, 4, recipe) == 0 &&
        actql_native_owned_enter(foreign) == 0 &&
        actql_native_owned_allocate_in_process_domain(foreign, 8 * page, &foreign_storage) == 0 &&
        actql_native_owned_lend_in_process_domain(foreign, foreign_storage, 8 * page, &foreign_loan) == 0 &&
        actql_native_owned_view_in_process_domain(&foreign_loan, &foreign_view) == 0 &&
        actql_native_owned_checked_read_working_status(domain, page) == -1 &&
        actql_native_owned_leave(foreign) == 0);
    CHECK("bind and enter one original fixed ceiling",
        actql_native_owned_transfer_original_domain(domain) == 0 &&
        actql_native_owned_enter(domain) == 0 &&
        actql_native_owned_bound_allocations(domain, 17 * page) == 0 &&
        actql_native_owned_bound_allocations(domain, 24 * page) != 0);
    actql_owned_extent_view copied = view;
    CHECK("copied or foreign view cannot identify the active domain",
        actql_native_owned_domain_matches_view(domain, &view, getpid()) == 0 &&
        actql_native_owned_domain_matches_view(domain, &copied, getpid()) != 0 &&
        actql_native_owned_domain_matches_view(domain, &foreign_view, getpid()) != 0);
    size_t payload = (17 - domain->control_pages) * page;
    CHECK("the initial fixed limit is exact",
        actql_native_owned_checked_read_working_status(domain, payload) == 0 &&
        actql_native_owned_checked_read_working_status(domain, payload + 1) == -1);
    void *first = NULL, *second = NULL, *refused = NULL;
    CHECK("hold two allocations under the same ceiling",
        actql_native_owned_allocate(domain, page, page, &first) == 0 &&
        actql_native_owned_allocate(domain, payload - page, page, &second) == 0 &&
        ((unsigned char *)second)[payload - page - 1] == 0);
    ((unsigned char *)first)[0] = 41;
    ((unsigned char *)second)[payload - page - 1] = 63;
    uint64_t before[16] = {0}, after[16] = {0};
    CHECK("limit refusal leaves retained payload and inventory unchanged",
        actql_native_owned_inventory(domain, before, 16) == 0 &&
        actql_native_owned_checked_read_working_status(domain, 1) == -1 &&
        actql_native_owned_allocate(domain, page, page, &refused) == ACTQL_OWNED_EXHAUSTED &&
        refused == NULL && actql_native_owned_inventory(domain, after, 16) == 0 &&
        memcmp(before, after, sizeof(before)) == 0 && ((unsigned char *)first)[0] == 41);
    CHECK("exact span excludes control, beyond-end and other mappings",
        actql_native_owned_contains_live_span(domain, first, page) == 0 &&
        actql_native_owned_contains_live_span(domain, second, payload - page) == 0 &&
        actql_native_owned_contains_live_span(domain, second, payload - page + 1) != 0 &&
        actql_native_owned_contains_live_span(domain, storage, 1) != 0 &&
        actql_native_owned_contains_live_span(domain, foreign_storage, 1) != 0);
    CHECK("live caller pins its original view and parent extent",
        actql_native_owned_close_extent_domain(&view, &domain) == ACTQL_OWNED_BUSY &&
        actql_native_owned_close_extent_view(&view) == ACTQL_OWNED_BUSY &&
        actql_native_owned_return_extent(&parent_loan) == ACTQL_OWNED_BUSY &&
        actql_native_owned_retire(parent, storage) == ACTQL_OWNED_BUSY && !domain->closing);
    actql_owned_extent_loan first_loan = {0}, second_loan = {0};
    actql_owned_extent_view first_alias = {0}, second_alias = {0};
    CHECK("two retained borrowers pin their separate allocations",
        actql_native_owned_lend_in_process_extent_range(domain, first, 0, page, true, &first_loan) == 0 &&
        actql_native_owned_view_in_process_extent(&first_loan, 0, page, &first_alias) == 0 &&
        actql_native_owned_lend_in_process_extent_range(domain, second, 0, page, true, &second_loan) == 0 &&
        actql_native_owned_view_in_process_extent(&second_loan, 0, page, &second_alias) == 0 &&
        actql_native_owned_retire(domain, first) == ACTQL_OWNED_BUSY &&
        actql_native_owned_retire(domain, second) == ACTQL_OWNED_BUSY);
    CHECK("first real acknowledgement returns only its own allocation",
        actql_native_owned_close_extent_view(&first_alias) == 0 &&
        actql_native_owned_return_extent(&first_loan) == 0 &&
        actql_native_owned_retire(domain, first) == 0 &&
        actql_native_owned_retire(domain, second) == ACTQL_OWNED_BUSY &&
        actql_native_owned_checked_read_working_status(domain, page) == 0);
    CHECK("second alias still points to the original span",
        actql_native_owned_contains_live_span(domain, second, payload - page) == 0 &&
        ((unsigned char *)second)[payload - page - 1] == 63 &&
        actql_native_owned_close_extent_view(&second_alias) == 0 &&
        actql_native_owned_return_extent(&second_loan) == 0);
    fail_protect = 1;
    CHECK("failed protection retains its original cleanup receipt",
        actql_native_owned_retire(domain, second) == ACTQL_OWNED_PHYSICAL_FAILURE &&
        actql_native_owned_leave(domain) == 0);
    fail_protect = 1;
    actql_owned_capacity *identity = domain;
    CHECK("failed cleanup cannot return the original loan",
        actql_native_owned_close_extent_domain(&view, &domain) == ACTQL_OWNED_PHYSICAL_FAILURE &&
        domain == identity && view.domain_live && unmaps == 0);
    CHECK("retry retains the same mapping through domain acknowledgement",
        actql_native_owned_close_extent_domain(&view, &domain) == 0 && domain == NULL &&
        !view.domain_live && !parent_loan.returned && unmaps == 0);
    CHECK("view acknowledgement still precedes the parent loan",
        actql_native_owned_return_extent(&parent_loan) == ACTQL_OWNED_BUSY &&
        actql_native_owned_close_extent_view(&view) == 0 &&
        actql_native_owned_return_extent(&parent_loan) == 0);
    CHECK("parent extent retires separately",
        actql_native_owned_retire(parent, storage) == 0 && unmaps == 0);
    CHECK("original parent unmaps the fixed backing once",
        actql_native_owned_try_close(&parent) == 0 && parent == NULL && unmaps == 1);
    CHECK("foreign read was retained independently",
        actql_native_owned_close_extent_view(&foreign_view) == 0 &&
        actql_native_owned_return_extent(&foreign_loan) == 0 &&
        actql_native_owned_retire(foreign, foreign_storage) == 0 &&
        actql_native_owned_try_close(&foreign) == 0 && foreign == NULL && unmaps == 2);
    printf("{\"native_domain_fixed_read_cases\":%d,\"passed\":%d}\n", passed, passed);
    return 0;
}
