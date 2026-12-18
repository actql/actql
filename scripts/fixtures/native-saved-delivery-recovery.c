#include <moonbit.h>
#include <sqlite3.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

/* These wrappers are present only in the relinked test executable. */
int32_t __real_sqlite_exec(sqlite3 *, moonbit_bytes_t);
int32_t __real_sqlite_bind_text(sqlite3_stmt *, int32_t, moonbit_bytes_t);
int32_t __real_sqlite_step(sqlite3_stmt *);
int32_t __real_sqlite_extended_errcode(sqlite3 *);
void __real_sqlite_finalize(sqlite3_stmt *);
int64_t __real_sqlite_column_int64(sqlite3_stmt *, int32_t);
void *recovery_real_writer(void *, unsigned char *, int32_t, int64_t);
int32_t recovery_real_write(void *, unsigned char *, int32_t, int32_t);

enum record_probe {
  IGNORE_RECORD,
  PUBLICATION_INSERT,
  DELIVERY_TERMINAL,
  PUBLICATION_RESULT,
  PUBLICATION_HEAD,
  DELIVERY_READ
};

static sqlite3 *publication_database;
static sqlite3 *delivery_database;
static bool publication_commit_injected;
static bool publication_commit_refused;
static bool delivery_commit_injected;
static bool publication_lookup;
static bool delivery_lookup_rejected;
static sqlite3_stmt *observed_statement;
static enum record_probe observed_record;
static uintptr_t result_writer;

static void observation(const char *event, int32_t value) {
  fprintf(stderr, "ACTQL_TEST_SAVED_DELIVERY %s %d\n", event, value);
}

static bool same_bytes(moonbit_bytes_t bytes, const char *text) {
  size_t length = strlen(text);
  return (size_t)Moonbit_array_length(bytes) == length &&
      memcmp(bytes, text, length) == 0;
}

static enum record_probe match_record(sqlite3_stmt *statement, moonbit_bytes_t scope) {
  sqlite3 *database = sqlite3_db_handle(statement);
  const char *sql = sqlite3_sql(statement);
  if (sql == NULL) return IGNORE_RECORD;
  if (getenv("ACTQL_TEST_PUBLICATION_COMMIT") != NULL &&
      !publication_commit_injected && strncmp(sql, "INSERT INTO actql_records", 25) == 0 &&
      same_bytes(scope, "public_index")) return PUBLICATION_INSERT;
  if (result_writer != 0 && !delivery_commit_injected &&
      strncmp(sql, "UPDATE actql_records", 20) == 0 &&
      same_bytes(scope, "delivery_record_head")) return DELIVERY_TERMINAL;
  if (strncmp(sql, "SELECT ", 7) != 0) return IGNORE_RECORD;
  if (database == publication_database && publication_lookup) {
    if (same_bytes(scope, "committed_result")) return PUBLICATION_RESULT;
    if (same_bytes(scope, "public_index")) return PUBLICATION_HEAD;
  }
  const char *mode = getenv("ACTQL_TEST_SAVED_DELIVERY_MODE");
  if (database == delivery_database && delivery_commit_injected &&
      mode != NULL && strcmp(mode, "foreign") == 0 &&
      same_bytes(scope, "delivery_record_head")) return DELIVERY_READ;
  return IGNORE_RECORD;
}

int32_t __wrap_sqlite_bind_text(sqlite3_stmt *statement, int32_t index, moonbit_bytes_t bytes) {
  if (index == 1) {
    observed_statement = statement;
    observed_record = match_record(statement, bytes);
  }
  return __real_sqlite_bind_text(statement, index, bytes);
}

int32_t __wrap_sqlite_step(sqlite3_stmt *statement) {
  int32_t reply = __real_sqlite_step(statement);
  if (statement != observed_statement) return reply;
  sqlite3 *database = sqlite3_db_handle(statement);
  if (reply == SQLITE_DONE && sqlite3_changes(database) == 1) {
    if (observed_record == PUBLICATION_INSERT) {
      publication_database = database;
      observation("publication-insert", reply);
    } else if (observed_record == DELIVERY_TERMINAL) {
      const char *path = getenv("ACTQL_TEST_SAVED_DELIVERY_FILE");
      struct stat output;
      if (path != NULL && stat(path, &output) == 0 && S_ISREG(output.st_mode))
        delivery_database = database;
    }
  } else if (reply == SQLITE_ROW) {
    if (observed_record == PUBLICATION_RESULT) observation("publication-result", reply);
    if (observed_record == PUBLICATION_HEAD) observation("publication-head", reply);
  }
  return reply;
}

void __wrap_sqlite_finalize(sqlite3_stmt *statement) {
  if (statement == observed_statement) observed_statement = NULL;
  __real_sqlite_finalize(statement);
}

int64_t __wrap_sqlite_column_int64(sqlite3_stmt *statement, int32_t column) {
  int64_t value = __real_sqlite_column_int64(statement, column);
  if (statement == observed_statement && observed_record == DELIVERY_READ && value == 1) {
    const char *name = sqlite3_column_name(statement, column);
    if (name != NULL && strcmp(name, "revision") == 0) {
      observed_record = IGNORE_RECORD;
      observation("foreign-revision", 2);
      return 2;
    }
  }
  return value;
}

int32_t __wrap_sqlite_extended_errcode(sqlite3 *database) {
  if (database == publication_database && publication_commit_refused) return SQLITE_BUSY;
  return __real_sqlite_extended_errcode(database);
}

int32_t __wrap_sqlite_exec(sqlite3 *database, moonbit_bytes_t sql) {
  bool commit = same_bytes(sql, "COMMIT");
  bool begin = same_bytes(sql, "BEGIN");
  bool rollback = same_bytes(sql, "ROLLBACK");
  if (database == delivery_database && begin && !delivery_lookup_rejected) {
    delivery_lookup_rejected = true;
    observation("lookup-start", SQLITE_IOERR);
    return SQLITE_IOERR;
  }
  if (database == publication_database && commit && !publication_commit_injected) {
    publication_commit_injected = true;
    if (strcmp(getenv("ACTQL_TEST_PUBLICATION_COMMIT"), "before") == 0) {
      publication_commit_refused = true;
      observation("publication-commit", SQLITE_BUSY);
      observation("publication-autocommit", sqlite3_get_autocommit(database));
      return SQLITE_BUSY;
    }
    int32_t reply = __real_sqlite_exec(database, sql);
    reply = reply == SQLITE_OK ? SQLITE_IOERR : reply;
    observation("publication-commit", reply);
    return reply;
  }
  int32_t reply = __real_sqlite_exec(database, sql);
  if (database == delivery_database && commit) {
    if (!delivery_commit_injected) {
      delivery_commit_injected = true;
      reply = reply == SQLITE_OK ? SQLITE_IOERR : reply;
    }
    observation("commit", reply);
  }
  if (database == delivery_database && begin) observation("lookup-start", reply);
  if (database == publication_database) {
    if (commit) observation("publication-commit", reply);
    if (begin) {
      publication_lookup = reply == SQLITE_OK;
      observation("publication-lookup-start", reply);
    }
    if (rollback) {
      observation(publication_lookup ? "publication-lookup-stop" : "publication-rollback", reply);
      publication_lookup = false;
      publication_commit_refused = false;
    }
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
