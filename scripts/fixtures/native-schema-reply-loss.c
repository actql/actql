/* Test dependency only. All unmodified entry points resolve to system SQLite.
 * Exercise the actual schema COMMIT and retain the same live handle when its
 * immediate close and first explicit cleanup attempt fail. */
#include <dlfcn.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

typedef struct sqlite3 sqlite3;
typedef int (*sqlite_exec_handler)(void *, int, char **, char **);
extern int sqlite3_get_autocommit(sqlite3 *);

enum {
  SQLITE_OK = 0,
  SQLITE_IOERR = 10,
  SQLITE_IOERR_CLOSE = SQLITE_IOERR | (16 << 8)
};

static bool schema_commit_seen;
static sqlite3 *original_database;
static unsigned original_close_refusals;

static void *sqlite_symbol(const char *symbol) {
#ifdef __APPLE__
  const char *image = "/usr/lib/libsqlite3.dylib";
#else
  const char *image = "libsqlite3.so.0";
#endif
  static void *library;
  if (library == NULL) library = dlopen(image, RTLD_NOW | RTLD_LOCAL);
  if (library == NULL) abort();
  void *target = dlsym(library, symbol);
  if (target == NULL) abort();
  return target;
}

int sqlite3_exec(sqlite3 *database, const char *sql,
                 sqlite_exec_handler callback, void *context, char **error) {
  int (*original)(sqlite3 *, const char *, sqlite_exec_handler, void *, char **) =
    sqlite_symbol("sqlite3_exec");
  const bool committing_schema = strcmp(sql, "PRAGMA user_version=3;COMMIT;") == 0;
  if (committing_schema && schema_commit_seen) abort();
  const int result = original(database, sql, callback, context, error);
  if (!committing_schema || result != SQLITE_OK) return result;
  if (!sqlite3_get_autocommit(database)) abort();
  schema_commit_seen = true;
  original_database = database;
  original_close_refusals = 2;
  return SQLITE_IOERR;
}

int sqlite3_close_v2(sqlite3 *database) {
  int (*original)(sqlite3 *) = sqlite_symbol("sqlite3_close_v2");
  if (database == original_database && original_close_refusals > 0) {
    original_close_refusals--;
    return SQLITE_IOERR_CLOSE;
  }
  const int result = original(database);
  if (database == original_database && result == SQLITE_OK) {
    original_database = NULL;
  }
  return result;
}
