#ifndef ACTQL_HTTP_COMPONENT_TLS_LIFETIME_H
#define ACTQL_HTTP_COMPONENT_TLS_LIFETIME_H

#include <stdint.h>

// Private physical-component ABI, not a Host, permission or public curl API.
// The installed Library retains the original table and its loader reference.
typedef struct {
  uint32_t abi;
  uint32_t bytes;
  // -1: no reference acquired; 0: initialized; 1: original failed initializer
  // retained for release. A partial acquisition is never a ready Library.
  int (*acquire)(const void *original_read);
  void (*cleanup_thread)(void);
  int (*release)(void);
} actql_http_component_tls_api;

typedef const actql_http_component_tls_api *(*actql_http_component_tls_api_fn)(void);

// libcurl calls this hook with the current private OpenSSL context.
typedef int (*actql_http_component_tls_pin_fn)(void *, void *, void *);

#endif
