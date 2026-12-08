#ifndef ACTQL_PRIVATE_SCOPED_READ_H
#define ACTQL_PRIVATE_SCOPED_READ_H
/* Transitional component declarations for the stock command compiler.
 * The separate legacy source fixtures obtain their own declarations. */
#include <stddef.h>
#include "owned_capacity.h"
/* Physical custody only. The existing Core supplier must first validate the
 * original same-Ledger loan and backing borrow. DATA cannot issue this loan. */
typedef struct actql_read_context actql_read_context;
int actql_read_context_create(actql_owned_capacity *, actql_read_context **);
int actql_read_context_retain(actql_read_context *);
/* Closed issuer only: debit the original control claim first, then activate
 * this cohort's managed slabs before entering any constructor. Partial pages
 * stay on the same context. This is neither a public size knob nor a new pool. */
int actql_read_context_prepare_managed(actql_read_context *, size_t, size_t);
/* Finish/cancel this original cohort outside its Read. Pending retirement is
 * retained until a retry obtains the actual ACK. Live aliases stay owned. */
int actql_read_context_finish_managed(actql_read_context *, uint64_t);
int actql_read_context_release_after_owner_ack(actql_read_context *);
int actql_read_context_enter(actql_read_context *);
/* Original stopped read-use only; no fresh user or read permission. */
int actql_read_context_enter_cleanup(actql_read_context *);
int actql_read_context_leave(actql_read_context *);
int actql_read_context_try_close(actql_read_context **);
/* Metadata-only constructor-thread snapshot. Exactly16 zero slots: users,
 * active, live generic extents/pages, private pages/blocks/requested/capacity,
 * pending extents/pages, min/max private request, closing, calling-thread
 * Read/owned membership, and actual context payload bytes. No ACK or grant. */
int actql_read_context_cleanup_thread_current(actql_read_context *);
int actql_read_context_cleanup_snapshot(actql_read_context *, uint64_t *, size_t);
/* Same-provider physical observations. A NULL valid-pointer projection is
 * not proof that the raw TLS frame is empty. The full clear observation checks
 * raw read/depth plus original owned/depth under the existing process guard. */
actql_read_context *actql_read_context_current(void);
int actql_read_context_control_scope_clear(void);
/* Existing managed allocations retain their original free route after leave.
 * These are private runtime hooks, not user-facing allocation operations. */
void *actql_native_moon_scoped_allocate(size_t);
void actql_native_moon_scoped_free(void *);
void *actql_native_file_scoped_allocate(size_t);
void *actql_native_file_scoped_callocate(size_t, size_t);
void actql_native_file_scoped_free(void *);
/* Fallible native C storage in the SAME current Read. Never a managed Moon
 * object, generic protectable File extent, or stock-allocation fallback. Free
 * follows original provenance after leave; physical failure stays pending. */
void *actql_native_private_scoped_allocate(size_t);
void *actql_native_private_scoped_callocate(size_t, size_t);
int actql_native_private_scoped_free(void *);
int actql_native_private_scoped_contains_allocation(actql_read_context *,
    actql_owned_capacity *, const void *, size_t);
#endif
