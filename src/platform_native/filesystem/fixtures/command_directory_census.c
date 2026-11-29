/* Matching-provider physical primitive cases. Direct calls to the private
 * bounded implementation do not admit a command bootstrap or normal profile. */
#define _DARWIN_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>
#include "owned_capacity.h"
#include "scoped_read.h"

static bool union_selection, other_filesystem, malformed, unsupported;
static unsigned bulk_calls;
static void (*during_bulk)(void);
static int observe_fstatfs(int fd, struct statfs *value) {
  int result = fstatfs(fd, value);
  if (result == 0 && union_selection) value->f_flags |= MNT_UNION;
  if (result == 0 && other_filesystem) {
    memset(value->f_fstypename, 0, sizeof(value->f_fstypename));
    memcpy(value->f_fstypename, "unselected", sizeof("unselected"));
  }
  return result;
}
static int observe_bulk(int fd, void *attributes, void *buffer,
    size_t bytes, uint64_t options) {
  bulk_calls++;
  assert(bytes == 65536);
  if (during_bulk) during_bulk();
  if (unsupported) {errno = ENOTSUP; return -1;}
  int result = getattrlistbulk(fd, attributes, buffer, bytes, options);
  if (result > 0 && malformed) memset(buffer, 0, sizeof(uint32_t));
  return result;
}
#define fstatfs(...) observe_fstatfs(__VA_ARGS__)
#define getattrlistbulk(...) observe_bulk(__VA_ARGS__)
#include "../filesystem_stub.c"
#undef getattrlistbulk
#undef fstatfs
#include "../../host_bootstrap/command_platform_unavailable.h"

actql_read_context *actql_bootstrap_current_read_context(void) { return NULL; }

static const unsigned char recipe[32] = {17};
static actql_native_filesystem_root *active_root;
static void refuse_parent_close(void) {
  int original = active_root->fd;
  assert(actql_native_filesystem_root_close(active_root) == -1);
  assert(active_root->fd == original && fcntl(original, F_GETFD) >= 0);
}
static void file_at(const char *directory, const char *name) {
  char path[4097];
  assert(snprintf(path, sizeof(path), "%s/%s", directory, name) > 0);
  int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
  assert(fd >= 0 && write(fd, "original", 8) == 8 && close(fd) == 0);
}

static const char *changing_directory;
static void add_directory_entry(void) {
  during_bulk = NULL;
  file_at(changing_directory, "appeared.jsonl");
}

static void check_inventory(actql_native_filesystem_root *root,
    const char *mode) {
  enum {total = 101, entry_bytes = sizeof("finput-000.jsonl"),
    extent = total * entry_bytes};
  int32_t stamp = actql_native_filesystem_command_directory_inventory_stamp_bytes();
  moonbit_bytes_t output = moonbit_make_bytes_raw(extent + stamp);
  assert(output);
  int32_t capacity = !strcmp(mode, "inventory-byte-short") ? extent - 1 : extent;
  int32_t count = (!strcmp(mode, "inventory-entry-short") ||
    !strcmp(mode, "inventory-short-close-unknown")) ? total - 1 : total;
  if (!strcmp(mode, "inventory-stale")) {
    during_bulk = add_directory_entry;
    capacity = sizeof("fappeared.jsonl") + extent;
    moonbit_decref(output);
    output = moonbit_make_bytes_raw(capacity + stamp);
    count++;
  }
  int32_t result;
  if (!strcmp(mode, "inventory-unavailable")) {
    assert(actql_native_filesystem_command_directory_inventory_workspace(root) == 0);
    assert(actql_native_filesystem_command_directory_inventory(root, output,
      capacity, count) == -6 && bulk_calls == 0);
    moonbit_decref(output);
    return;
  }
  if (!strcmp(mode, "inventory-close-unknown") ||
      !strcmp(mode, "inventory-short-close-unknown"))
    root->test_census_close_failures = 1;
  result = actql_command_directory_inventory_bounded(root, output, capacity, count);
  if (!strcmp(mode, "inventory-stale")) assert(result == -5);
  else if (!strcmp(mode, "inventory-close-unknown")) assert(result == -3);
  else if (capacity != extent || count != total) assert(result == -2);
  else {
    assert(actql_command_directory_inventory_current(root, output) == 0);
    bool seen[total] = {false};
    assert(result == extent);
    for (int offset = 0; offset < result; offset += entry_bytes) {
      char expected[entry_bytes];
      int index = -1;
      const char *entry = (const char *)output + stamp + offset;
      assert(entry[entry_bytes - 1] == '\0');
      assert(sscanf(entry, "finput-%3d.jsonl", &index) == 1);
      assert(index >= 0 && index < total && !seen[index]);
      assert(snprintf(expected, sizeof(expected), "finput-%03d.jsonl", index) == entry_bytes - 1);
      assert(memcmp(expected, entry, entry_bytes) == 0);
      seen[index] = true;
    }
    for (int index = 0; index < total; index++) assert(seen[index]);
    if (!strcmp(mode, "inventory-after-change")) {
      unsigned before = bulk_calls;
      file_at(changing_directory, "after-capture.jsonl");
      assert(actql_command_directory_inventory_current(root, output) == -5);
      assert(bulk_calls == before && !root->census_descriptor_acquired);
    }
  }
  moonbit_decref(output);
}

int main(int argc, char **argv) {
  assert(argc == 3);
  const char *mode = argv[1], *directory = argv[2];
  assert(mkdir(directory, 0700) == 0);
  bool inventory = !strncmp(mode, "inventory-", sizeof("inventory-") - 1);
  if (inventory) {
    changing_directory = directory;
    for (int i = 0; i < 101; i++) {
      char name[32];
      assert(snprintf(name, sizeof(name), "input-%03d.jsonl", i * 57 % 101) > 0);
      file_at(directory, name);
    }
  } else {
    file_at(directory, "LICENSE");
    char child[4097];
    assert(snprintf(child, sizeof(child), "%s/bin", directory) > 0);
    assert(mkdir(child, 0700) == 0);
  }
  if (!strcmp(mode, "extra")) file_at(directory, "extra");
  union_selection = !strcmp(mode, "union");
  other_filesystem = !strcmp(mode, "filesystem");
  malformed = !strcmp(mode, "malformed");
  unsupported = !strcmp(mode, "unsupported");
  actql_owned_capacity *lease = NULL;
  actql_read_context *context = NULL;
  assert(actql_native_owned_acquire(64 * (size_t)sysconf(_SC_PAGESIZE),
    1, recipe, &lease) == 0);
  assert(actql_native_owned_transfer(lease, 1, recipe) == 0);
  assert(actql_native_owned_enter(lease) == 0);
  assert(actql_read_context_create(lease, &context) == 0);
  assert(actql_read_context_retain(context) == 0);
  assert(actql_read_context_enter(context) == 0);
  actql_native_filesystem_root *root = NULL;
  assert(actql_native_filesystem_scoped_open_root(context,
    (moonbit_bytes_t)directory, (int32_t)strlen(directory), 128, &root) == 0);
  assert(root && root->fd >= 0);
  if (!strcmp(mode, "active-parent-close")) {
    active_root = root;
    during_bulk = refuse_parent_close;
  }
  if (!strcmp(mode, "close-unknown")) root->test_census_close_failures = 1;
  const unsigned char expected[] = "fLICENSE\0dbin\0";
  moonbit_bytes_t frame = moonbit_make_bytes_raw(sizeof(expected) - 1);
  memcpy(frame, expected, sizeof(expected) - 1);
  int result;
  if (inventory) {
    check_inventory(root, mode);
  } else if (!strcmp(mode, "unavailable")) {
    result = actql_native_filesystem_command_directory_census(
      root, frame, sizeof(expected) - 1, 2);
    assert(result == -1 && bulk_calls == 0);
  } else {
    result = actql_command_directory_census_bounded(
      root, frame, sizeof(expected) - 1, 2);
    if (union_selection || other_filesystem)
      assert(result == -1 && bulk_calls == 0);
    else if (malformed || unsupported) assert(result == -1 && bulk_calls == 1);
    else if (!strcmp(mode, "extra")) assert(result == 1 && bulk_calls == 1);
    else if (!strcmp(mode, "close-unknown")) assert(result == 3);
    else {
      assert((!strcmp(mode, "exact") || !strcmp(mode, "active-parent-close")) &&
        result == 0 && bulk_calls > 0);
      unsigned before = bulk_calls;
      assert(actql_command_directory_census_bounded(
        root, frame, sizeof(expected) - 1, 2) == 0);
      assert(bulk_calls > before);
    }
  }
  if (!strcmp(mode, "close-unknown") || !strcmp(mode, "inventory-close-unknown") ||
      !strcmp(mode, "inventory-short-close-unknown")) {
    assert(root->census_cleanup_unconfirmed && root->census_descriptor_acquired &&
      root->census_descriptor_close_consumed);
    int reused = open("/dev/null", O_RDONLY);
    assert(reused == root->census_descriptor);
    unsigned before = bulk_calls;
    assert(actql_command_directory_census_bounded(
      root, frame, sizeof(expected) - 1, 2) == 3 && bulk_calls == before);
    int32_t physical = 0;
    assert(actql_native_filesystem_scoped_root_close(root, &physical) == 0);
    assert(physical == -1 && root->read_context_user);
    assert(fcntl(reused, F_GETFD) >= 0 && close(reused) == 0);
    assert(actql_read_context_leave(context) == 0);
    assert(actql_native_owned_leave(lease) == 0);
    assert(actql_read_context_release_after_owner_ack(context) == 0);
    assert(actql_read_context_try_close(&context) == ACTQL_OWNED_BUSY);
    /* This original remains deliberately unacknowledged. Test-process exit
     * is not its Read/backing cleanup ACK and cannot turn it into a retry. */
    printf("{\"case\":\"%s\",\"passed\":true,\"originalsClosed\":false,"
      "\"unknownRetained\":true,\"bulkCalls\":%u,"
      "\"commandBootstrap\":false,\"installed\":false}\n", mode, bulk_calls);
    return 0;
  }
  assert(!root->census_descriptor_acquired && !root->census_cleanup_unconfirmed);
  int32_t physical = -1;
  assert(actql_native_filesystem_scoped_root_close(root, &physical) == 0);
  assert(physical == 0 && !root->read_context_user);
  moonbit_decref(root); moonbit_decref(frame);
  assert(actql_read_context_leave(context) == 0);
  assert(actql_native_owned_leave(lease) == 0);
  assert(actql_read_context_release_after_owner_ack(context) == 0);
  assert(actql_read_context_try_close(&context) == 0);
  assert(actql_native_owned_try_close(&lease) == 0);
  printf("{\"case\":\"%s\",\"passed\":true,\"originalsClosed\":true,"
    "\"bulkCalls\":%u,\"commandBootstrap\":false,\"installed\":false}\n",
    mode, bulk_calls);
  return 0;
}
