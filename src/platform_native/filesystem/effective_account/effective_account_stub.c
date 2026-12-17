#define _DARWIN_C_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "moonbit.h"

#include <pwd.h>
#include <stdint.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>

int32_t actql_native_filesystem_effective_account_name(
    moonbit_bytes_t destination, int32_t capacity) {
  if (capacity <= 0 || capacity != Moonbit_array_length(destination)) return -1;
  struct passwd account, *selected = NULL;
  char scratch[16384];
  uid_t user = geteuid();
  if (getpwuid_r(user, &account, scratch, sizeof(scratch), &selected) != 0 ||
      !selected || selected->pw_uid != user || !selected->pw_name) return -1;
  size_t length = strnlen(selected->pw_name, (size_t)capacity + 1);
  if (length == 0 || length > (size_t)capacity) return -1;
  memcpy(destination, selected->pw_name, length);
  return (int32_t)length;
}
