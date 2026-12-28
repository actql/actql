#include "local_journal_shim_impl.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int32_t actql_project_file_source_failure_enabled(void) {
    const char *flag = getenv("ACTQL_TEST_PROJECT_FILE_SOURCE_FAILURE");
    return flag && strcmp(flag, "1") == 0;
}

void actql_project_file_source_failure_emit(const unsigned char *wire, int32_t size) {
    if (size <= 0) return;
    (void)fprintf(stderr, "%.*s\n", (int)size, (const char *)wire);
}

/* The Runtime owns the observed members. Only borrow its nominal record here;
 * do not read MoonBit layout or introduce a member-to-Runtime retention cycle. */
extern int32_t actql_native_filesystem_bind_component_runtime(void *, const void *);
int32_t actql_native_client_bind_component_runtime(void *runtime, void *member) {
  return actql_native_filesystem_bind_component_runtime(member, runtime);
}
