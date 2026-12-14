#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

/* These wrappers link only into the test executable. Each real function is
 * the same original CLI implementation, compiled under a private name. */
int32_t recovery_real_commit(void *);
int32_t recovery_real_lookup_start(void *, int64_t);
int32_t recovery_real_lookup_stop(void *, int64_t);
void recovery_real_record_write(void *, unsigned char *, int32_t,
    unsigned char *, int32_t, unsigned char *, int32_t, unsigned char *,
    int32_t, int32_t, int64_t, int32_t, bool, int64_t *);
void recovery_real_fence(void *);
void actql_native_sqlite_test_fail_commit_after(void *, int32_t, int32_t);
int32_t recovery_real_cursor_open(void *, unsigned char *, int32_t, int32_t);
int32_t recovery_real_cursor_bind(void *, int32_t, unsigned char *, int32_t);
int64_t recovery_real_cursor_column(void *, int32_t);
int32_t recovery_real_cursor_copy(void *, int32_t, int32_t, int32_t);
int32_t recovery_real_cursor_finish(void *);
void *recovery_real_writer(void *, unsigned char *, int32_t, int64_t);
int32_t recovery_real_write(void *, unsigned char *, int32_t, int32_t);
void actql_native_sqlite_test_fail_commit_reply(void *, int32_t);
void actql_native_sqlite_test_lookup_fault(void *, int32_t);

static void *terminal_database;
static void *publication_database;
static int publication_lookup;
static uintptr_t result_writer;
static void *point_database;
static const char *publication_point;
static int32_t point_copy;
static int foreign_revision;

static void observation(const char *event, int32_t value) {
  fprintf(stderr, "ACTQL_TEST_SAVED_DELIVERY %s %d\n", event, value);
}

static int is_scope(const unsigned char *scope, int32_t length, const char *name) {
  return (size_t)length == strlen(name) && memcmp(scope, name, (size_t)length) == 0;
}

void actql_native_sqlite_record_write(
    void *database, unsigned char *sql, int32_t sql_length,
    unsigned char *scope, int32_t scope_length, unsigned char *key, int32_t key_length,
    unsigned char *body, int32_t body_length, int32_t body_slot, int64_t revision,
    int32_t revision_slot, bool observe_insert_fault, int64_t *reply) {
  recovery_real_record_write(database, sql, sql_length, scope, scope_length,
    key, key_length, body, body_length, body_slot, revision, revision_slot, observe_insert_fault, reply);
  const char *mode = getenv("ACTQL_TEST_PUBLICATION_COMMIT");
  if (revision_slot == 0 && mode != NULL && is_scope(scope, scope_length, "public_index") &&
      reply[0] == 101 && reply[1] == 0 && reply[2] == 1 && reply[4] == 0) {
    if (publication_database == NULL) {
      publication_database = database;
      actql_native_sqlite_test_fail_commit_after(database, 0, strcmp(mode, "after") == 0);
    }
    observation("publication-insert", 0);
  }
}

void actql_native_sqlite_database_fence_original_store(void *database) {
  recovery_real_fence(database);
  if (database == publication_database) observation("publication-fence", 1);
}

int32_t actql_native_sqlite_database_commit(void *database) {
  const char *output = getenv("ACTQL_TEST_SAVED_DELIVERY_FILE");
  struct stat actual;
  if (output != NULL && terminal_database == NULL && result_writer != 0 &&
      stat(output, &actual) == 0 && S_ISREG(actual.st_mode)) {
    terminal_database = database;
    actql_native_sqlite_test_fail_commit_reply(database, 1);
    actql_native_sqlite_test_lookup_fault(database, 6);
  }
  int32_t reply = recovery_real_commit(database);
  if (terminal_database != NULL) observation("commit", reply);
  if (database == publication_database) observation("publication-commit", reply);
  return reply;
}

int32_t actql_native_sqlite_lookup_start(void *database, int64_t generation) {
  int32_t reply = recovery_real_lookup_start(database, generation);
  if (terminal_database == database) observation("lookup-start", reply);
  if (publication_database == database) {
    publication_lookup = reply == 0;
    observation("publication-lookup-start", reply);
  }
  return reply;
}

int32_t actql_native_sqlite_lookup_stop(void *database, int64_t generation) {
  int32_t reply = recovery_real_lookup_stop(database, generation);
  if (publication_database == database) {
    publication_lookup = 0;
    observation("publication-lookup-stop", reply);
  }
  return reply;
}

int32_t actql_native_sqlite_record_cursor_open(
    void *database, unsigned char *sql, int32_t length, int32_t cache_slot) {
  int32_t reply = recovery_real_cursor_open(database, sql, length, cache_slot);
  if (reply == 0 && cache_slot == 1) {
    point_database = database;
    publication_point = NULL;
    point_copy = -1;
    foreign_revision = 0;
  }
  return reply;
}

int32_t actql_native_sqlite_record_cursor_bind_text(
    void *database, int32_t slot, unsigned char *bytes, int32_t length) {
  int32_t reply = recovery_real_cursor_bind(database, slot, bytes, length);
  if (reply == 0 && point_database == database && slot == 1) {
    if (publication_database == database && publication_lookup) {
      if (is_scope(bytes, length, "committed_result")) publication_point = "publication-result";
      if (is_scope(bytes, length, "public_index")) publication_point = "publication-head";
    }
    const char *mode = getenv("ACTQL_TEST_SAVED_DELIVERY_MODE");
    foreign_revision = terminal_database == database &&
      mode != NULL && strcmp(mode, "foreign") == 0 &&
      is_scope(bytes, length, "delivery_record_head");
  }
  return reply;
}

int64_t actql_native_sqlite_record_cursor_integer(void *database, int32_t column) {
  int64_t value = recovery_real_cursor_column(database, column);
  if (database == point_database && foreign_revision && column == 0) {
    foreign_revision = 0;
    if (value == 1) {
      observation("foreign-revision", 2);
      return 2;
    }
  }
  return value;
}

int32_t actql_native_sqlite_record_cursor_copy(
    void *database, int32_t key_bytes, int32_t body_column, int32_t body_bytes) {
  int32_t reply = recovery_real_cursor_copy(database, key_bytes, body_column, body_bytes);
  if (database == point_database) point_copy = reply;
  return reply;
}

int32_t actql_native_sqlite_record_cursor_finish(void *database) {
  int32_t reply = recovery_real_cursor_finish(database);
  if (database == point_database) {
    if (publication_point != NULL) observation(publication_point, reply == 0 ? point_copy : reply);
    point_database = NULL;
    publication_point = NULL;
    foreign_revision = 0;
  }
  return reply;
}

void *actql_native_filesystem_create_writer(void *root, unsigned char *name,
                                           int32_t length, int64_t limit) {
  void *writer = recovery_real_writer(root, name, length, limit);
  if ((uintptr_t)writer == result_writer) result_writer = 0;
  static const char prefix[] = ".actql-result-";
  if (getenv("ACTQL_TEST_SAVED_DELIVERY_FILE") != NULL &&
      length > (int32_t)(sizeof(prefix) - 1) &&
      memcmp(name, prefix, sizeof(prefix) - 1) == 0) {
    result_writer = (uintptr_t)writer;
    observation("writer", 1);
  }
  return writer;
}

int32_t actql_native_filesystem_write_staging_once(void *writer,
                                                   unsigned char *bytes,
                                                   int32_t offset,
                                                   int32_t length) {
  int32_t written = recovery_real_write(writer, bytes, offset, length);
  if (written > 0 && result_writer != 0 && (uintptr_t)writer == result_writer)
    observation("body-bytes", written);
  return written;
}
