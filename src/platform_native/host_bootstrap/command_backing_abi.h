#ifndef ACTQL_COMMAND_BACKING_ABI_H
#define ACTQL_COMMAND_BACKING_ABI_H

#include <stdint.h>
#include "moonbit.h"

/* Private physical ABI shared by the native bootstrap and Node transport. */
typedef struct actql_bootstrap_backing actql_bootstrap_backing;
typedef struct actql_bootstrap_extent actql_bootstrap_extent;
typedef struct actql_bootstrap_region actql_bootstrap_region;
typedef struct actql_bootstrap_view actql_bootstrap_view;
typedef struct actql_bootstrap_domain actql_bootstrap_domain;
typedef struct actql_bootstrap_projection actql_bootstrap_projection;

void *actql_bootstrap_acquire(int64_t bytes,
    int64_t generation,
    const unsigned char *recipe);

int32_t actql_bootstrap_status(actql_bootstrap_backing *record);

int64_t actql_bootstrap_control_bytes(actql_bootstrap_backing *record);

int32_t actql_bootstrap_claim(actql_bootstrap_backing *record,
    int64_t generation,
    const unsigned char *recipe);

void *actql_bootstrap_allocate_in_process_domain(
    actql_bootstrap_backing *record, int64_t bytes);

int32_t actql_bootstrap_extent_status(actql_bootstrap_extent *extent);

int32_t actql_bootstrap_retire(actql_bootstrap_backing *record,
    actql_bootstrap_extent *extent);

int32_t actql_bootstrap_close(actql_bootstrap_backing *record);

int32_t actql_bootstrap_enter_scope(actql_bootstrap_backing *record);

int32_t actql_bootstrap_leave_scope(actql_bootstrap_backing *record);

void *actql_bootstrap_lend_region_in_process(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    int64_t offset, int64_t length, int32_t writable);

int32_t actql_bootstrap_region_status(actql_bootstrap_region *record);

int32_t actql_bootstrap_return_region(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    actql_bootstrap_region *record);

void *actql_bootstrap_view_region_in_process(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    actql_bootstrap_region *loan, int64_t payload_offset, int64_t payload_length);

int32_t actql_bootstrap_view_status(actql_bootstrap_view *record);

int32_t actql_bootstrap_close_region_view(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    actql_bootstrap_region *loan, actql_bootstrap_view *record);

void *actql_bootstrap_acquire_domain(actql_bootstrap_view *view);

int32_t actql_bootstrap_domain_status(actql_bootstrap_domain *record);

int32_t actql_bootstrap_transfer_domain(actql_bootstrap_domain *record);

int32_t actql_bootstrap_enter_domain(actql_bootstrap_domain *record);

int32_t actql_bootstrap_leave_domain(actql_bootstrap_domain *record);

int32_t actql_bootstrap_close_domain(
    actql_bootstrap_view *view, actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_context_status(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_context_scope(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_prepare_bounded_read_context(
    actql_bootstrap_domain *record, int64_t ceiling);

int32_t actql_bootstrap_enter_read_context(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_leave_read_context(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_close_read_context(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_checked_read_working_status(
    actql_bootstrap_backing *root, actql_bootstrap_domain *domain, int64_t bytes);

int32_t actql_bootstrap_control_scope_clear(void);

int32_t actql_bootstrap_domain_inventory(
    actql_bootstrap_domain *record, int64_t *output, int32_t count);

int32_t actql_bootstrap_extent_work(
    actql_bootstrap_backing *record, int64_t *output, int32_t count);

int32_t actql_bootstrap_finish_failed_read_entry_cleanup(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_prepare_read_context(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_cleanup_snapshot(
    actql_bootstrap_domain *record, int64_t *output, int32_t count);

int32_t actql_bootstrap_read_cleanup_thread_current(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_context_cleanup_scope(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_context_entered(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_context_unentered(
    actql_bootstrap_domain *record);

int32_t actql_bootstrap_read_supported(void);

void *actql_bootstrap_acquire_fd(int32_t fd, int64_t bytes,
    int64_t generation,
    const unsigned char *recipe);

void *actql_bootstrap_allocate(actql_bootstrap_backing *record,
    int64_t bytes);

int32_t actql_bootstrap_close_root_control(
    actql_bootstrap_backing *record);

int64_t actql_bootstrap_command_backing_control_necessary_bytes(
    int64_t bytes);

int32_t actql_bootstrap_enter_root_control(
    actql_bootstrap_backing *record);

int32_t actql_bootstrap_extend_root_control(
    actql_bootstrap_backing *record, int64_t maximum, int64_t requests);

int64_t actql_bootstrap_finish_root_control_cohort(
    actql_bootstrap_backing *record, int64_t generation);

int32_t actql_bootstrap_leave_root_control(
    actql_bootstrap_backing *record);

void *actql_bootstrap_lend_region(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    int64_t offset, int64_t length, int32_t writable);

void *actql_bootstrap_map_region(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    actql_bootstrap_region *loan, int32_t fd, int64_t payload_offset, int64_t payload_length);

int64_t actql_bootstrap_page_bytes(void);

int32_t actql_bootstrap_prepare_root_control(
    actql_bootstrap_backing *record, int64_t maximum, int64_t requests);

void *actql_bootstrap_project_region(
    actql_bootstrap_backing *owner, actql_bootstrap_extent *extent,
    actql_bootstrap_region *loan);

moonbit_bytes_t actql_bootstrap_projection_recipe(
    actql_bootstrap_projection *record);

int64_t actql_bootstrap_projection_scalar(
    actql_bootstrap_projection *record, int32_t ordinal);

int32_t actql_bootstrap_projection_status(actql_bootstrap_projection *record);

int64_t actql_bootstrap_read_context_layout_bytes(void);

int32_t actql_bootstrap_request_control_scope(
    actql_bootstrap_backing *record, actql_bootstrap_domain *domain);

int32_t actql_bootstrap_root_control_available(
    actql_bootstrap_backing *record, int64_t bytes);

int64_t actql_bootstrap_root_control_basis_maximum(
    actql_bootstrap_backing *record);

int64_t actql_bootstrap_root_control_generation(
    actql_bootstrap_backing *record);

int64_t actql_bootstrap_root_control_quote(
    actql_bootstrap_backing *record, int64_t maximum_request, int64_t requests,
    int32_t include_context);

int64_t actql_bootstrap_rounded_bytes(actql_bootstrap_backing *record,
    int64_t bytes);

int64_t actql_bootstrap_managed_value_layout(int32_t field);

#endif
