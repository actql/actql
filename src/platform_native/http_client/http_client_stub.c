#define _POSIX_C_SOURCE 200809L
#define _DARWIN_C_SOURCE
#define _GNU_SOURCE

#include "moonbit.h"
#include "../filesystem/private_file_projection.h"
#include "../filesystem/observed_component_member.h"
#include "component_tls_lifetime.h"
#include "../host_bootstrap/read_lifetime.h"

#include <dlfcn.h>
#include <fcntl.h>
#include <limits.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#ifndef O_NOFOLLOW
#define O_NOFOLLOW 0
#endif

typedef void CURL;
typedef void CURLM;
typedef int CURLcode;
typedef int CURLoption;
typedef int CURLINFO;
typedef int64_t curl_off_t;
typedef struct curl_slist curl_slist;
typedef struct curl_waitfd curl_waitfd;

typedef CURLcode (*actql_curl_global_init_fn)(long);
typedef void (*actql_curl_global_cleanup_fn)(void);
// Public curl_version_info_data prefix through CURLVERSION_ELEVENTH.
typedef struct {
  int age;
  const char *version;
  unsigned int version_num;
  const char *host;
  int features;
  const char *ssl_version;
  long ssl_version_num;
  const char *libz_version;
  const char *const *protocols;
  const char *ares;
  int ares_num;
  const char *libidn;
  int iconv_ver_num;
  const char *libssh_version;
  unsigned int brotli_ver_num;
  const char *brotli_version;
  unsigned int nghttp2_ver_num;
  const char *nghttp2_version;
  const char *quic_version;
  const char *cainfo;
  const char *capath;
  unsigned int zstd_ver_num;
  const char *zstd_version;
  const char *hyper_version;
  const char *gsasl_version;
  const char *const *feature_names;
} actql_curl_version_info;
typedef const actql_curl_version_info *(*actql_curl_version_info_fn)(int);
typedef const char *(*actql_curl_version_fn)(void);
typedef CURL *(*actql_curl_easy_init_fn)(void);
typedef CURLcode (*actql_curl_easy_setopt_fn)(CURL *, CURLoption, ...);
typedef CURLcode (*actql_curl_easy_perform_fn)(CURL *);
typedef CURLcode (*actql_curl_easy_getinfo_fn)(CURL *, CURLINFO, ...);
typedef void (*actql_curl_easy_cleanup_fn)(CURL *);
typedef const char *(*actql_curl_easy_strerror_fn)(CURLcode);
typedef curl_slist *(*actql_curl_slist_append_fn)(curl_slist *, const char *);
typedef void (*actql_curl_slist_free_all_fn)(curl_slist *);
typedef struct {
  int kind;
  CURL *easy;
  union {
    void *pointer;
    CURLcode result;
  } data;
} actql_curl_multi_message;

typedef struct {
  CURLM *(*init)(void);
  int (*add)(CURLM *, CURL *);
  int (*perform)(CURLM *, int *);
  int (*poll)(CURLM *, curl_waitfd *, unsigned int, int, int *);
  actql_curl_multi_message *(*info_read)(CURLM *, int *);
  int (*remove)(CURLM *, CURL *);
  int (*cleanup)(CURLM *);
} actql_curl_multi_api;

enum {
  ACTQL_CURLE_OK = 0,
  ACTQL_CURLE_WRITE_ERROR = 23,
  ACTQL_CURLE_OPERATION_TIMEDOUT = 28,
  ACTQL_CURLE_ABORTED_BY_CALLBACK = 42,
  ACTQL_CURLOPT_WRITEDATA = 10001,
  ACTQL_CURLOPT_URL = 10002,
  ACTQL_CURLOPT_PROXY = 10004,
  ACTQL_CURLOPT_ERRORBUFFER = 10010,
  ACTQL_CURLOPT_WRITEFUNCTION = 20011,
  ACTQL_CURLOPT_POSTFIELDS = 10015,
  ACTQL_CURLOPT_HTTPHEADER = 10023,
  ACTQL_CURLOPT_SSLCERT = 10025,
  ACTQL_CURLOPT_HEADERDATA = 10029,
  ACTQL_CURLOPT_NOPROGRESS = 43,
  ACTQL_CURLOPT_POST = 47,
  ACTQL_CURLOPT_FOLLOWLOCATION = 52,
  ACTQL_CURLOPT_XFERINFODATA = 10057,
  ACTQL_CURLOPT_SSL_VERIFYPEER = 64,
  ACTQL_CURLOPT_CAINFO = 10065,
  ACTQL_CURLOPT_SSL_VERIFYHOST = 81,
  ACTQL_CURLOPT_HTTP_VERSION = 84,
  ACTQL_CURLOPT_SSLKEY = 10087,
  ACTQL_CURLOPT_FRESH_CONNECT = 74,
  ACTQL_CURLOPT_FORBID_REUSE = 75,
  ACTQL_CURLOPT_SSL_CTX_FUNCTION = 20108,
  ACTQL_CURLOPT_SSL_CTX_DATA = 10109,
  ACTQL_CURLOPT_SSL_SESSIONID_CACHE = 150,
  ACTQL_CURLOPT_SSLCERT_BLOB = 40291,
  ACTQL_CURLOPT_SSLKEY_BLOB = 40292,
  ACTQL_CURLOPT_CAINFO_BLOB = 40309,
  ACTQL_CURLOPT_HEADERFUNCTION = 20079,
  ACTQL_CURLOPT_NOSIGNAL = 99,
  ACTQL_CURLOPT_POSTFIELDSIZE_LARGE = 30120,
  ACTQL_CURLOPT_CUSTOMREQUEST = 10036,
  ACTQL_CURLOPT_HTTPGET = 80,
  ACTQL_CURLOPT_TIMEOUT_MS = 155,
  ACTQL_CURLOPT_CONNECTTIMEOUT_MS = 156,
  ACTQL_CURLOPT_HTTP_CONTENT_DECODING = 158,
  ACTQL_CURLOPT_TRANSFER_ENCODING = 207,
  ACTQL_CURLOPT_XFERINFOFUNCTION = 20219,
  ACTQL_CURLOPT_DNS_SERVERS = 10211,
  ACTQL_CURLOPT_PROTOCOLS = 181,
  ACTQL_CURLOPT_REQUEST_TARGET = 10266,
  ACTQL_CURLOPT_QUICK_EXIT = 322,
  ACTQL_CURLINFO_RESPONSE_CODE = 0x200002,
  ACTQL_CURLINFO_SIZE_UPLOAD_T = 0x600007,
  ACTQL_CURLINFO_SIZE_DOWNLOAD_T = 0x600008,
  ACTQL_CURL_ERROR_SIZE = 256,
  ACTQL_CURL_HTTP_VERSION_1_1 = 2,
  ACTQL_CURL_GLOBAL_ALL = 3,
  ACTQL_CURL_VERSION_SSL = 1U << 2,
  ACTQL_CURL_VERSION_ASYNCHDNS = 1U << 7,
  ACTQL_CURL_VERSION_THREADSAFE = 1U << 30
};

enum {
  ACTQL_HTTP_INCREMENTAL_UNAVAILABLE = 7,
  ACTQL_HTTP_INCREMENTAL_PENDING = 8,
  // Incremental poll ABI: raw libcurl code or local event plus observed facts.
  ACTQL_HTTP_LOCAL_FAILURE = 0x100,
  ACTQL_HTTP_LOCAL_INTERRUPTED = 0x101,
  ACTQL_HTTP_LOCAL_EXPIRED = 0x102,
  ACTQL_HTTP_COMPLETION_OBSERVED = 0x10000,
  ACTQL_HTTP_RESPONSE_OVERFLOWED = 0x20000,
  ACTQL_CURLMSG_DONE = 1,
};

typedef struct {
  CURLM *multi;
  CURL *easy;
  curl_slist *headers;
  char *method;
  char *url;
  moonbit_bytes_t body;
  int64_t expires_at;
  pthread_t thread;
  char error_buffer[ACTQL_CURL_ERROR_SIZE];
  bool attached;
  bool done;
  bool retirement_unknown;
  int32_t completion_code;
} actql_native_http_transfer;

typedef int32_t (*actql_http_bearer_length_fn)(const unsigned char *, int32_t, bool);

typedef struct {
  void *dynamic_library;
  actql_http_bearer_length_fn bearer_length;
  char *error;
  int32_t diagnostic_ceiling;
  bool load_failed;
  bool init_attempted;
  bool load_close_unknown;
  atomic_flag lifecycle;
  size_t live_children;
  pid_t original_process;
  bool closing;
  bool released;
  size_t live_easy_handles;
  bool tls_backend_pending;
  bool tls_owned;
  bool failed_init_cleanup_confirmed;
  const actql_http_component_tls_api *tls_api;
  actql_http_component_tls_pin_fn configure_peer_pin;
  actql_native_read_lifetime *original_read;
  bool init_owned;
  bool cleanup_threadsafe;
  actql_curl_global_cleanup_fn global_cleanup;
  int32_t test_path_copy_failure_at;
  actql_curl_global_init_fn global_init;
  actql_curl_version_fn version;
  actql_curl_easy_init_fn easy_init;
  actql_curl_easy_setopt_fn easy_setopt;
  actql_curl_easy_perform_fn easy_perform;
  actql_curl_easy_getinfo_fn easy_getinfo;
  actql_curl_easy_cleanup_fn easy_cleanup;
  actql_curl_easy_strerror_fn easy_strerror;
  actql_curl_slist_append_fn slist_append;
  actql_curl_slist_free_all_fn slist_free_all;
  actql_curl_multi_api multi;
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  actql_native_command_platform_load *command_load;
  pthread_t command_thread;
#endif
} actql_native_http_library;

typedef enum {
  ACTQL_HTTP_AUTH_CONFIGURED,
  ACTQL_HTTP_AUTH_PROJECTED_BEARER,
  ACTQL_HTTP_AUTH_REQUEST_BEARER,
  ACTQL_HTTP_AUTH_ADOPTED_MTLS,
} actql_http_authentication;

typedef struct {
  actql_native_http_library *library;
  char *ca_path;
  char *certificate_path;
  char *key_path;
  char *bearer_path;
  char *error;
  int32_t diagnostic_ceiling;
  bool error_present;
  unsigned char *response;
  size_t response_length;
  size_t response_capacity;
  int64_t max_response_bytes;
  int32_t request_response_limit;
  long connect_timeout_ms;
  long operation_timeout_ms;
  long status;
  atomic_bool cancelled;
  atomic_bool closed;
  atomic_bool credential_close_unknown;
  atomic_flag lifecycle;
  bool holder_counted;
  bool capacity_exceeded;
  actql_native_http_transfer *transfer;
  bool incremental_started;
  actql_http_authentication authentication;
  bool constructor_failed;
  bool constructor_metadata_retired;
  int32_t test_retire_failures;
  int32_t test_retire_reply_losses;
  uint16_t test_dns_port;
} actql_native_http_client;

typedef void (*actql_http_header_feed)(void *, moonbit_bytes_t);

typedef struct {
  void *state;
  actql_http_header_feed feed;
} actql_http_header_capture;

static bool actql_http_read_current(actql_native_http_library *library) {
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  return library && actql_native_read_is_current(library->original_read);
#else
  return library != NULL;
#endif
}

static bool actql_http_release_read(actql_native_http_library *library) {
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (library->original_read) {
    if (!actql_native_read_release_after_ack(library->original_read)) return false;
    library->original_read = NULL;
  }
#else
  (void)library;
#endif
  return true;
}

static void actql_http_library_lock(actql_native_http_library *library) {
  while (atomic_flag_test_and_set_explicit(&library->lifecycle, memory_order_acquire)) {}
}
static void actql_http_library_unlock(actql_native_http_library *library) {
  atomic_flag_clear_explicit(&library->lifecycle, memory_order_release);
}
static bool actql_http_command_thread(actql_native_http_library *library) {
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  return !library->command_load || pthread_equal(library->command_thread, pthread_self());
#else
  (void)library;
  return true;
#endif
}

static bool actql_http_library_current(actql_native_http_library *library) {
  if (!library || library->original_process != getpid() || !library->dynamic_library ||
      library->load_failed || library->closing || library->released ||
      library->load_close_unknown || !actql_http_read_current(library))
    return false;
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (library->command_load)
    return actql_native_command_platform_load_current(library->command_load);
#endif
  return true;
}
static bool actql_http_retain_child(actql_native_http_library *library) {
  if (!library) return false;
  actql_http_library_lock(library);
  bool available = actql_http_library_current(library) && library->live_children != SIZE_MAX;
  if (available) library->live_children++;
  actql_http_library_unlock(library);
  return available;
}
static void actql_http_return_child(actql_native_http_client *client) {
  if (!client->holder_counted) return;
  actql_native_http_library *library = client->library;
  actql_http_library_lock(library);
  if (library->live_children == 0) abort();
  library->live_children--;
  client->holder_counted = false;
  actql_http_library_unlock(library);
}
static bool actql_http_begin_request(actql_native_http_client *client) {
  if (!client || atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire)) return false;
  actql_native_http_library *library = client->library;
  if (!library) { atomic_flag_clear_explicit(&client->lifecycle, memory_order_release); return false; }
  actql_http_library_lock(library);
  bool current = !client->closed && !client->constructor_failed &&
    !client->incremental_started &&
    !atomic_load_explicit(&client->credential_close_unknown, memory_order_relaxed) &&
    client->holder_counted && actql_http_library_current(library);
  actql_http_library_unlock(library);
  if (!current) atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  return current;
}
static void actql_http_end_request(actql_native_http_client *client) {
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
}
static bool actql_http_transport_entry(actql_native_http_client *client) {
  actql_native_http_library *library = client->library;
  actql_http_library_lock(library);
  bool current = actql_http_library_current(library);
  actql_http_library_unlock(library);
  return current;
}

static CURL *actql_http_create_easy(actql_native_http_client *client) {
  actql_native_http_library *library = client->library;
  actql_http_library_lock(library);
  bool current = actql_http_library_current(library) && library->live_easy_handles != SIZE_MAX;
  if (current) library->live_easy_handles++;
  actql_http_library_unlock(library);
  if (!current) return NULL;
  CURL *easy = library->easy_init();
  if (!easy) {
    actql_http_library_lock(library);
    library->live_easy_handles--;
    actql_http_library_unlock(library);
  }
  return easy;
}

static void actql_http_cleanup_easy(actql_native_http_client *client, CURL *easy) {
  actql_native_http_library *library = client->library;
  // Keep the original handle counted until cleanup actually returns. Requests
  // require QUICK_EXIT=0 below: their private easy-interface multi handle joins
  // its resolver workers instead of detaching them. Configuration alone, the
  // perform result, cancellation and global_cleanup are not this completion.
  library->easy_cleanup(easy);
  if (library->tls_api && library->tls_owned) library->tls_api->cleanup_thread();
  actql_http_library_lock(library);
  if (library->live_easy_handles == 0) abort();
  library->live_easy_handles--;
  actql_http_library_unlock(library);
}
// Called only after the module's own component cleanup permits unloading.
static bool actql_http_release_module(actql_native_http_library *library) {
  void *module = library->dynamic_library;
  if (module && dlclose(module) != 0) {
    library->load_close_unknown = true;
    return false;
  }
  library->dynamic_library = NULL;
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (library->command_load) {
    if (!actql_native_command_platform_module_released(library->command_load, module)) {
      library->load_close_unknown = true;
      return false;
    }
    library->command_load = NULL;
  }
#endif
  return true;
}

static int32_t actql_http_close_library(actql_native_http_library *library) {
  if (!library || library->original_process != getpid()) return -1;
  actql_http_library_lock(library);
  int32_t status = 0;
  if (!actql_http_command_thread(library)) status = -1;
  else if (library->load_close_unknown) status = -3;
  else if (library->released) status = 0;
  else if (library->load_failed || !library->dynamic_library) status = -1;
  else {
    library->closing = true;
    if (library->live_children != 0 || library->live_easy_handles != 0) status = -2;
    else if (!library->cleanup_threadsafe || !library->global_cleanup) status = -3;
    else {
      // All original Client holders and actual easy cleanup calls have now
      // retired. Balance only this successful init reference. Global cleanup
      // is not substituted for the preceding per-handle resolver teardown.
      if (library->init_owned) {
        library->global_cleanup();
        library->init_owned = false;
      }
      // The original TLS image balances its own Library references. Missing
      // backend cleanup remains pending even before the first transfer: TLS
      // initialization itself can own global and thread-local resources.
      if (library->tls_backend_pending) {
        if (!library->tls_owned || !library->tls_api || library->tls_api->release() != 0)
          status = -3;
        else {
          library->tls_owned = false;
          library->tls_backend_pending = false;
        }
      }
      if (status != 0) { /* Keep the same init/module custody on uncertainty. */ }
      else if (!actql_http_release_module(library)) status = -3;
      else library->released = true;
    }
  }
  if (status == 0 && library->released) {
    free(library->error);
    library->error = NULL;
    if (!actql_http_release_read(library)) status = -3;
  }
  actql_http_library_unlock(library);
  return status;
}

static bool actql_same_file_generation(
  const struct stat *left,
  const struct stat *right
) {
  if (left->st_dev != right->st_dev ||
      left->st_ino != right->st_ino ||
      left->st_mode != right->st_mode ||
      left->st_size != right->st_size) {
    return false;
  }
  return left->st_mtime == right->st_mtime &&
    left->st_ctime == right->st_ctime;
}

// An explicit installer ceiling is independent of row/response limits.
// Zero preserves legacy callers, never evidence of a funded numeric profile.
// Omitted detail is not a valid prefix and cannot erase the original failure.
static bool actql_diagnostic_length(
  const char *message, int32_t ceiling, size_t *length
) {
  if (message == NULL) return false;
  if (ceiling <= 0) { *length = strlen(message); return true; }
  for (size_t i = 0; i <= (size_t)ceiling; i++) {
    if (message[i] == '\0') { *length = i; return true; }
  }
  return false;
}

static void actql_replace_error(
  char **target, int32_t ceiling, const char *message
) {
  free(*target);
  *target = NULL;
  size_t length;
  if (!actql_diagnostic_length(message, ceiling, &length)) return;
  char *copy = malloc(length + 1);
  if (copy == NULL) return;
  memcpy(copy, message, length);
  copy[length] = '\0';
  *target = copy;
}

// The original error fact is distinct from fallible diagnostic storage.
static void actql_set_client_error(
  actql_native_http_client *client, const char *message
) {
  client->error_present = message != NULL;
  actql_replace_error(&client->error, client->diagnostic_ceiling, message);
}

static char *actql_copy_text(moonbit_bytes_t bytes, int32_t length) {
  if (length <= 0 || memchr(bytes, 0, (size_t)length) != NULL) return NULL;
  char *text = malloc((size_t)length + 1);
  if (text == NULL) return NULL;
  memcpy(text, bytes, (size_t)length);
  text[length] = '\0';
  return text;
}

static moonbit_bytes_t actql_copy_bytes(const void *source, size_t length) {
  if (length > INT32_MAX) length = INT32_MAX;
  moonbit_bytes_t bytes = moonbit_make_bytes_raw((int32_t)length);
  if (length > 0 && source != NULL) memcpy(bytes, source, length);
  return bytes;
}

static moonbit_bytes_t actql_copy_message(const char *text) {
  return actql_copy_bytes(text, text == NULL ? 0 : strlen(text));
}

// Source transfer accounts for the encoded body before this physical decode.
// Use zlib from the same admitted HTTP component and bound all members together.
MOONBIT_FFI_EXPORT moonbit_bytes_t actql_native_http_decode_gzip(
  actql_native_http_library *library, moonbit_bytes_t input, int32_t input_bytes,
  int32_t max_decoded_bytes, int32_t *status
) {
  *status = 0;
  if (!library || library->original_process != getpid() ||
      input_bytes <= 0 || max_decoded_bytes <= 0) {
    return actql_copy_bytes(NULL, 0);
  }
  actql_http_library_lock(library);
  if (!actql_http_command_thread(library) || library->closing ||
      !library->dynamic_library) {
    actql_http_library_unlock(library);
    return actql_copy_bytes(NULL, 0);
  }
  int (*init)(z_streamp, int, const char *, int) =
    dlsym(library->dynamic_library, "inflateInit2_");
  int (*decode)(z_streamp, int) = dlsym(library->dynamic_library, "inflate");
  int (*reset)(z_streamp, int) = dlsym(library->dynamic_library, "inflateReset2");
  int (*finish)(z_streamp) = dlsym(library->dynamic_library, "inflateEnd");
  unsigned char *decoded = NULL;
  if (!init || !decode || !reset || !finish ||
      !(decoded = malloc((size_t)max_decoded_bytes))) {
    actql_http_library_unlock(library);
    return actql_copy_bytes(NULL, 0);
  }
  z_stream stream = {0};
  size_t length = 0;
  unsigned char overflow;
  *status = 3;
  if (init(&stream, 16 + MAX_WBITS, ZLIB_VERSION, (int)sizeof(stream)) == Z_OK) {
    stream.next_in = input;
    stream.avail_in = (uInt)input_bytes;
    for (;;) {
      const size_t available = (size_t)max_decoded_bytes - length;
      stream.next_out = available ? decoded + length : &overflow;
      stream.avail_out = available ? (uInt)available : 1;
      const int result = decode(&stream, Z_NO_FLUSH);
      if (!available && stream.avail_out == 0) {
        *status = 2;
        break;
      }
      if (available) length += available - stream.avail_out;
      if (result == Z_OK && stream.avail_out == 0) continue;
      if (result != Z_STREAM_END) break;
      if (stream.avail_in == 0 || *stream.next_in == 0) {
        // As with the Node gzip implementation, a zero-padded body may
        // follow the last complete member. Other trailing data is invalid.
        while (stream.avail_in && *stream.next_in == 0) {
          ++stream.next_in;
          --stream.avail_in;
        }
        if (!stream.avail_in) *status = 1;
        break;
      }
      if (reset(&stream, 16 + MAX_WBITS) != Z_OK) break;
    }
    finish(&stream);
  }
  actql_http_library_unlock(library);
  moonbit_bytes_t response = *status == 1
    ? actql_copy_bytes(decoded, length) : actql_copy_bytes(NULL, 0);
  free(decoded);
  return response;
}

static moonbit_bytes_t actql_copy_diagnostic(const char *text, int32_t ceiling) {
  size_t length;
  if (!actql_diagnostic_length(text, ceiling, &length) || length > INT32_MAX)
    return actql_copy_bytes(NULL, 0);
  return actql_copy_bytes(text, length);
}

static bool actql_http_same_image(void *left, void *right);

static bool actql_load_symbol(
  actql_native_http_library *library,
  void **target,
  const char *name
) {
  dlerror();
  *target = dlsym(library->dynamic_library, name);
  const char *error = dlerror();
  if (error == NULL && *target != NULL) {
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
    if (library->command_load &&
        !actql_http_same_image(*target, (void *)library->global_init)) {
      actql_replace_error(&library->error, library->diagnostic_ceiling,
        "HTTP symbol differs from the selected image");
      return false;
    }
#endif
    return true;
  }
  actql_replace_error(&library->error, library->diagnostic_ceiling, error == NULL ? name : error);
  return false;
}

#define ACTQL_LOAD(library, field, symbol) \
  actql_load_symbol((library), (void **)&((library)->field), (symbol))

int32_t actql_native_http_retire_failed_library(actql_native_http_library *library);

static void actql_native_http_library_finalize(void *value) {
  actql_native_http_library *library = value;
  if (!library->load_failed) {
    // Explicit caller custody is required for pending retirement. Finalization
    // never invents global/loader/thread ACK or repeats an unknown close.
    (void)actql_http_close_library(library);
  } else {
    // Best effort only: use the same process fence and serialized failed
    // original as explicit cleanup. Finalization issues no caller ACK.
    (void)actql_native_http_retire_failed_library(library);
  }
  free(library->error);
  library->error = NULL;
}

static void actql_clear_response(actql_native_http_client *client) {
  free(client->response);
  client->response = NULL;
  client->response_length = 0;
  client->response_capacity = 0;
  client->status = 0;
  client->capacity_exceeded = false;
  actql_set_client_error(client, NULL);
}

static void actql_native_http_client_finalize(void *value) {
  actql_native_http_client *client = value;
  free(client->ca_path);
  free(client->certificate_path);
  free(client->key_path);
  free(client->bearer_path);
  free(client->error);
  free(client->response);
  client->ca_path = NULL;
  client->certificate_path = NULL;
  client->key_path = NULL;
  client->bearer_path = NULL;
  client->error = NULL;
  client->response = NULL;
  if (client->library != NULL) {
    // An unobserved descriptor close cannot be retried using its consumed
    // number. Finalization must not erase the Library's original obligation.
    if (!atomic_load_explicit(&client->credential_close_unknown, memory_order_relaxed))
      actql_http_return_child(client);
    moonbit_decref(client->library);
    client->library = NULL;
  }
}

static size_t actql_receive_response(
  char *bytes,
  size_t size,
  size_t count,
  void *context
) {
  actql_native_http_client *client = context;
  if (size != 0 && count > SIZE_MAX / size) return 0;
  size_t length = size * count;
  if (length == 0) return 0;
  size_t limit = client->request_response_limit > 0
    ? (size_t)client->request_response_limit : (size_t)client->max_response_bytes;
  if (client->response_length > limit ||
      length > limit - client->response_length) {
    client->capacity_exceeded = true;
    return 0;
  }
  size_t required = client->response_length + length;
  if (required > client->response_capacity) {
    size_t capacity = client->response_capacity == 0
      ? (limit < 4096
        ? limit
        : 4096)
      : client->response_capacity;
    while (capacity < required) {
      size_t next = capacity > SIZE_MAX / 2 ? required : capacity * 2;
      if (next > limit) {
        next = limit;
      }
      if (next <= capacity) {
        next = required;
      }
      capacity = next;
    }
    unsigned char *expanded = realloc(client->response, capacity);
    if (expanded == NULL) {
      actql_set_client_error(client, "HTTP response allocation failed");
      return 0;
    }
    client->response = expanded;
    client->response_capacity = capacity;
  }
  memcpy(client->response + client->response_length, bytes, length);
  client->response_length = required;
  return length;
}

static int actql_transfer_progress(
  void *context,
  curl_off_t download_total,
  curl_off_t download_now,
  curl_off_t upload_total,
  curl_off_t upload_now
) {
  (void)download_total;
  (void)download_now;
  (void)upload_total;
  (void)upload_now;
  actql_native_http_client *client = context;
  return atomic_load_explicit(&client->cancelled, memory_order_relaxed)
    ? 1
    : 0;
}

static bool actql_option(
  actql_native_http_client *client,
  CURL *curl,
  CURLcode code,
  const char *operation
) {
  (void)curl;
  if (code == ACTQL_CURLE_OK) return true;
  const char *detail = client->library->easy_strerror(code);
  actql_set_client_error(client, detail == NULL ? operation : detail);
  return false;
}

static bool actql_http_same_image(void *left, void *right) {
  Dl_info a, b;
  return dladdr(left, &a) != 0 && dladdr(right, &b) != 0 && a.dli_fbase == b.dli_fbase;
}

// Both ordinary resolver threads and c-ares advertise AsynchDNS. Hybrid
// builds also report a c-ares version, but use a worker for A/AAAA lookups.
static bool actql_http_uses_cares_for_addresses(const actql_curl_version_info *info) {
  if (!info || (info->features & ACTQL_CURL_VERSION_ASYNCHDNS) == 0 ||
      info->age < 1 || !info->ares || !info->ares[0] || info->ares_num <= 0)
    return false;
  if (info->version_num < 0x080c00) return true; // Before the hybrid resolver.
  if (info->age < 10 || !info->feature_names) return false;
  for (size_t i = 0; i < 128; ++i) {
    const char *feature = info->feature_names[i];
    if (!feature) return true;
    if (strcmp(feature, "asyn-rr") == 0) return false;
  }
  return false;
}

static void actql_http_load_incremental_port(actql_native_http_library *library) {
  actql_curl_multi_api port = {0};
#define ACTQL_MULTI(field) \
  do { \
    void *symbol = dlsym(library->dynamic_library, "curl_multi_" #field); \
    if (!symbol || !actql_http_same_image(symbol, (void *)library->global_init)) return; \
    *(void **)&port.field = symbol; \
  } while (0)
  ACTQL_MULTI(init);
  ACTQL_MULTI(perform);
  ACTQL_MULTI(poll);
  ACTQL_MULTI(info_read);
  ACTQL_MULTI(cleanup);
#undef ACTQL_MULTI
  void *add = dlsym(library->dynamic_library, "curl_multi_add_handle");
  void *remove = dlsym(library->dynamic_library, "curl_multi_remove_handle");
  if (!add || !remove || !actql_http_same_image(add, (void *)library->global_init) ||
      !actql_http_same_image(remove, (void *)library->global_init)) return;
  *(void **)&port.add = add;
  *(void **)&port.remove = remove;
  library->multi = port;
}

// The issue-only loader still owns its exact module reference on rejection.
// Losing that close observation must not let later failed cleanup return the
// parent Read. The consumed handle is never retried on uncertainty.
static void actql_http_close_rejected_loader_reference(
  actql_native_http_library *library
) {
  (void)actql_http_release_module(library);
}

static void *actql_native_http_load_library_impl(
  moonbit_bytes_t path,
  int32_t length,
  int32_t diagnostic_ceiling,
  bool retain_failed,
  bool select_model_member,
  actql_native_observed_component_member *member,
  actql_http_bearer_length_fn bearer_length
) {
  actql_native_http_library *library = moonbit_make_external_object(
    actql_native_http_library_finalize,
    sizeof(actql_native_http_library)
  );
  memset(library, 0, sizeof(*library));
  library->bearer_length = bearer_length;
  atomic_flag_clear(&library->lifecycle);
  library->original_process = getpid();
  library->diagnostic_ceiling = diagnostic_ceiling;
  library->load_failed = true;
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  library->original_read = actql_native_read_retain_current();
  if (!library->original_read) return library;
  if (select_model_member) {
    const char *original_path = actql_native_observed_component_member_path(member);
    if (original_path) {
      library->command_load = actql_native_command_platform_begin_load(
        actql_native_command_platform_current(), ACTQL_NATIVE_COMMAND_MODEL_HTTP_COMPONENT, member);
    }
    if (!library->command_load) {
      actql_replace_error(&library->error, library->diagnostic_ceiling, "Model HTTP command member unavailable");
      return library;
    }
    library->command_thread = pthread_self();
    path = (moonbit_bytes_t)original_path;
    length = (int32_t)strlen(original_path);
  }
#else
  (void)member;
  if (select_model_member) return library;
#endif
  char *path_text = actql_copy_text(path, length);
  if (path_text == NULL) {
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
    if (library->command_load)
      (void)actql_native_command_platform_observe_load(library->command_load, NULL);
#endif
    actql_replace_error(&library->error, library->diagnostic_ceiling, "HTTP library path is invalid");
    return library;
  }
  library->dynamic_library = dlopen(path_text, RTLD_NOW | RTLD_LOCAL);
  if (library->dynamic_library == NULL)
    actql_replace_error(&library->error, library->diagnostic_ceiling, dlerror());
  free(path_text);
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (library->command_load &&
      !actql_native_command_platform_observe_load(library->command_load, library->dynamic_library)) {
    if (library->dynamic_library)
      actql_replace_error(&library->error, library->diagnostic_ceiling, "Model HTTP member changed during load");
    return library;
  }
#endif
  if (library->dynamic_library == NULL) return library;
  if (!ACTQL_LOAD(library, global_init, "curl_global_init") ||
      !ACTQL_LOAD(library, version, "curl_version") ||
      !ACTQL_LOAD(library, easy_init, "curl_easy_init") ||
      !ACTQL_LOAD(library, easy_setopt, "curl_easy_setopt") ||
      !ACTQL_LOAD(library, easy_perform, "curl_easy_perform") ||
      !ACTQL_LOAD(library, easy_getinfo, "curl_easy_getinfo") ||
      !ACTQL_LOAD(library, easy_cleanup, "curl_easy_cleanup") ||
      !ACTQL_LOAD(library, easy_strerror, "curl_easy_strerror") ||
      !ACTQL_LOAD(library, slist_append, "curl_slist_append") ||
      !ACTQL_LOAD(library, slist_free_all, "curl_slist_free_all")) {
    if (!retain_failed) {
      actql_http_close_rejected_loader_reference(library);
    }
    return library;
  }
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (library->command_load) {
    Dl_info origin;
    if (!dladdr((void *)library->global_init, &origin) ||
        !actql_native_observed_component_member_image(member, origin.dli_fname) ||
        !actql_native_command_platform_load_current(library->command_load)) {
      actql_replace_error(&library->error, library->diagnostic_ceiling, "Model HTTP image differs from the original member");
      return library;
    }
    if (!ACTQL_LOAD(library, global_cleanup, "curl_global_cleanup")) return library;
  }
#endif
  actql_http_component_tls_api_fn tls_api = (actql_http_component_tls_api_fn)dlsym(
    library->dynamic_library, "curl_actql_native_tls_api_v4");
  if (tls_api) {
    if (!actql_http_same_image((void *)tls_api, (void *)library->global_init)) {
      actql_replace_error(&library->error, library->diagnostic_ceiling, "HTTP TLS component image differs");
      return library;
    }
    const actql_http_component_tls_api *api = tls_api();
    if (!api || api->abi != 4 || api->bytes != sizeof(*api) ||
        !api->acquire || !api->cleanup_thread || !api->release ||
        !actql_http_same_image((void *)api, (void *)tls_api) ||
        !actql_http_same_image((void *)api->acquire, (void *)tls_api) ||
        !actql_http_same_image((void *)api->cleanup_thread, (void *)tls_api) ||
        !actql_http_same_image((void *)api->release, (void *)tls_api)) {
      actql_replace_error(&library->error, library->diagnostic_ceiling, "HTTP TLS component acquisition refused");
      return library;
    }
    int acquisition = api->acquire(library->original_read);
    if (acquisition < 0) {
      actql_replace_error(&library->error, library->diagnostic_ceiling, "HTTP original Read binding refused");
      return library;
    }
    library->tls_api = api;
    library->tls_owned = true;
    if (acquisition != 0) {
      // The failed TLS constructor still owns the original reference and its
      // partial allocations. Only failed-custody retirement may release it.
      library->init_attempted = true;
      actql_replace_error(&library->error, library->diagnostic_ceiling, "HTTP TLS initialization failed");
      return library;
    }
  }
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (!library->tls_owned) {
    actql_replace_error(&library->error, library->diagnostic_ceiling, "HTTP component lacks original TLS retirement");
    return library;
  }
#endif
  if (library->tls_owned) {
    void *configure = dlsym(library->dynamic_library,
      "curl_actql_native_configure_peer_pin_v1");
    if (configure && actql_http_same_image(configure, (void *)library->global_init))
      library->configure_peer_pin = (actql_http_component_tls_pin_fn)configure;
  }
  library->init_attempted = true;
#if defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (library->command_load &&
      !actql_native_command_platform_load_current(library->command_load)) {
    actql_replace_error(&library->error, library->diagnostic_ceiling, "Model HTTP member changed during initialization");
    return library;
  }
#endif
  CURLcode code = library->global_init(ACTQL_CURL_GLOBAL_ALL);
  if (library->tls_owned) library->tls_api->cleanup_thread();
  if (code != ACTQL_CURLE_OK) {
    actql_replace_error(&library->error, library->diagnostic_ceiling, library->easy_strerror(code));
    if (library->tls_owned && library->tls_api->release() == 0) {
      library->tls_owned = false;
      library->failed_init_cleanup_confirmed = true;
    }
    if (!retain_failed && library->failed_init_cleanup_confirmed) {
      actql_http_close_rejected_loader_reference(library);
    }
  } else {
    library->load_failed = false;
    library->init_owned = true;
    if (!select_model_member)
      library->global_cleanup = (actql_curl_global_cleanup_fn)dlsym(library->dynamic_library, "curl_global_cleanup");
    actql_curl_version_info_fn version_info = (actql_curl_version_info_fn)dlsym(library->dynamic_library, "curl_version_info");
    bool selected_info = version_info &&
      actql_http_same_image((void *)version_info, (void *)library->global_init);
    const actql_curl_version_info *info =
      version_info && (!select_model_member || selected_info) ? version_info(0) : NULL;
    // An acquired TLS original always owes its own release. Unknown capability
    // or an SSL image without that original remains pending; a known no-SSL
    // image has no TLS backend to retire after its actual global cleanup.
    library->tls_backend_pending = library->tls_owned || !info ||
      (info->features & ACTQL_CURL_VERSION_SSL) != 0;
    library->cleanup_threadsafe = info && (info->features & ACTQL_CURL_VERSION_THREADSAFE) != 0;
    // No unresolved getaddrinfo thread may be joined by either timeout
    // completion or remove/cleanup on a bounded incremental poll.
    if (selected_info && actql_http_uses_cares_for_addresses(info))
      actql_http_load_incremental_port(library);
    if (select_model_member && (!library->cleanup_threadsafe || !library->multi.init ||
        !actql_http_library_current(library))) {
      library->load_failed = true;
      actql_replace_error(&library->error, library->diagnostic_ceiling, "Model HTTP image is unavailable");
    }
  }
  return library;
}


void *actql_native_http_load_library(
  moonbit_bytes_t path, int32_t length, int32_t diagnostic_ceiling,
  actql_http_bearer_length_fn bearer_length
) {
  return actql_native_http_load_library_impl(path, length, diagnostic_ceiling, false, false, NULL, bearer_length);
}

void *actql_native_http_load_library_with_custody(
  moonbit_bytes_t path, int32_t length, int32_t diagnostic_ceiling,
  actql_http_bearer_length_fn bearer_length
) {
  return actql_native_http_load_library_impl(path, length, diagnostic_ceiling, true, false, NULL, bearer_length);
}

void *actql_native_http_load_command_model_library_with_custody(
  actql_native_observed_component_member *member, int32_t diagnostic_ceiling,
  actql_http_bearer_length_fn bearer_length
) {
  return actql_native_http_load_library_impl(NULL, 0, diagnostic_ceiling, true, true, member, bearer_length);
}

// Only a rejected load, before successful runtime admission. This does not
// close a usable Library or infer resolver-thread/global-init retirement.
static int32_t actql_native_http_retire_failed_library_owned(actql_native_http_library *library) {
  if (library == NULL || library->original_process != getpid() || !library->load_failed ||
      !actql_http_command_thread(library)) return -1;
  if (library->load_close_unknown) return -2;
  if (library->dynamic_library != NULL) {
    if (library->init_owned) {
      if (!library->global_cleanup) return -2;
      library->global_cleanup();
      library->init_owned = false;
    }
    if (library->init_attempted && !library->failed_init_cleanup_confirmed &&
        library->tls_owned && library->tls_api->release() == 0) {
      library->tls_owned = false;
      library->failed_init_cleanup_confirmed = true;
    }
    if (library->init_attempted && !library->failed_init_cleanup_confirmed) return -2;
  }
  if (!actql_http_release_module(library)) return -2;
  free(library->error);
  library->error = NULL;
  return actql_http_release_read(library) ? 0 : -2;
}


// Serialize the SAME failed original with the ready lifetime path. A second
// cleanup observes the recorded result, never a concurrently consumed handle.
int32_t actql_native_http_retire_failed_library(actql_native_http_library *library) {
  if (!library || library->original_process != getpid()) return -1;
  actql_http_library_lock(library);
  int32_t result = actql_native_http_retire_failed_library_owned(library);
  actql_http_library_unlock(library);
  return result;
}

// Independent fault setup: actual unload, missing observation. Future calls
// must retain pending instead of reusing/reclosing the consumed handle.
int32_t actql_native_http_test_lose_failed_library_close(actql_native_http_library *library) {
  if (!library || library->original_process != getpid()) return -1;
  actql_http_library_lock(library);
  int32_t result = -1;
  if (library->load_failed && !library->init_attempted && library->dynamic_library && !library->load_close_unknown) {
    if (dlclose(library->dynamic_library) == 0) { library->load_close_unknown = true; result = 0; }
  }
  actql_http_library_unlock(library);
  return result;
}

int32_t actql_native_http_library_ready(
  actql_native_http_library *library
) {
  if (!library) return false;
  actql_http_library_lock(library);
  bool current = actql_http_library_current(library);
  actql_http_library_unlock(library);
  return current;
}

int32_t actql_native_http_library_close_checked(actql_native_http_library *library) {
  return actql_http_close_library(library);
}

int64_t actql_native_http_test_live_children(actql_native_http_library *library) {
  if (!library) return -1;
  actql_http_library_lock(library);
  int64_t count = library->live_children > INT64_MAX ? -1 : (int64_t)library->live_children;
  actql_http_library_unlock(library);
  return count;
}

// Test expectation DATA from this exact admitted image, not a cleanup result
// or permission to unload a different/system TLS backend.
int32_t actql_native_http_library_has_incremental_post(actql_native_http_library *library) {
  if (!library) return false;
  actql_http_library_lock(library);
  bool available = actql_http_library_current(library) && library->multi.init != NULL;
  actql_http_library_unlock(library);
  return available;
}

// Native white-box test only. The production configuration cannot override
// DNS. The selected c-ares image sends actual queries to this loopback peer.
void actql_native_http_test_dns_port(actql_native_http_client *client, int32_t port) {
  if (port <= 0 || port > UINT16_MAX || !actql_http_begin_request(client)) abort();
  client->test_dns_port = (uint16_t)port;
  actql_http_end_request(client);
}

int32_t actql_native_http_test_has_tls_cleanup(actql_native_http_library *library) {
  if (!library || library->original_process != getpid()) return false;
  actql_http_library_lock(library);
  bool available = actql_http_library_current(library) &&
    library->tls_owned && library->tls_api != NULL;
  actql_http_library_unlock(library);
  return available;
}

moonbit_bytes_t actql_native_http_library_error(actql_native_http_library *library) {
  return library == NULL ? actql_copy_bytes(NULL, 0) :
    actql_copy_diagnostic(library->error, library->diagnostic_ceiling);
}

moonbit_bytes_t actql_native_http_library_version(actql_native_http_library *library) {
  if (!library) return actql_copy_message("");
  actql_http_library_lock(library);
  moonbit_bytes_t result = actql_copy_message(actql_http_library_current(library) ? library->version() : "");
  actql_http_library_unlock(library);
  return result;
}

enum { ACTQL_BEARER_FILE_MAX_BYTES = 4096 };

// The common parser sees byte values, never a managed copy of the secret.
int32_t actql_native_http_bearer_byte(const unsigned char *bytes, int32_t index) {
  return bytes[index];
}

static int32_t actql_http_bearer_length(
  const actql_native_http_client *client, const unsigned char *bytes, size_t length, bool from_file
) {
  if (length > INT32_MAX || !client->library || !client->library->bearer_length) return -1;
  int32_t accepted = client->library->bearer_length(bytes, (int32_t)length, from_file);
  return accepted > 0 && (size_t)accepted <= length ? accepted : -1;
}

static void actql_clear_secret(void *buffer, size_t length) {
  volatile unsigned char *bytes = buffer;
  for (size_t index = 0; index < length; index++) bytes[index] = 0;
}

typedef struct {
  const char *line_prefix;
  size_t name_length;
  size_t prefix_length;
} actql_http_credential_header;

static actql_http_credential_header actql_http_borrow_credential_header(
  moonbit_bytes_t line, int32_t name_length, int32_t line_length
) {
  // The FFI passes signed lengths separately from the managed byte array.
  // Check them before retaining a prefix for memcmp, allocation or memcpy.
  if (line == NULL || name_length <= 0 || line_length <= name_length ||
      line_length - name_length < 2 || line_length > Moonbit_array_length(line)) {
    return (actql_http_credential_header){0};
  }
  return (actql_http_credential_header){
    (const char *)line, (size_t)name_length, (size_t)line_length
  };
}

static bool actql_borrow_secret_header(
  const actql_http_credential_header *header, const unsigned char *secret, size_t secret_length,
  char **authorization_out, size_t *authorization_length_out
) {
  size_t length = header->prefix_length + secret_length;
  char *authorization = malloc(length + 1);
  if (authorization == NULL) return false;
  memcpy(authorization, header->line_prefix, header->prefix_length);
  memcpy(authorization + header->prefix_length, secret, secret_length);
  authorization[length] = '\0';
  *authorization_out = authorization;
  *authorization_length_out = length;
  return true;
}

// Appends the value from the exact private file to the selected header prefix
// for one request. The checks apply to the opened descriptor: a regular file owned by
// this process's user, not readable or writable by group or others, the same
// file generation throughout, read within a fixed bound. A strict read also
// admits only an RFC 6750 b64token with at most one trailing newline. The
// secret is zeroed on every path and never enters an error message.
static bool actql_read_credential_header(actql_native_http_client *client,
  const char *path,
  actql_native_private_file_projection *projection,
  const actql_http_credential_header *header,
  size_t max_bytes,
  bool strict,
  char **authorization_out,
  size_t *authorization_length_out
) {
  *authorization_out = NULL;
  *authorization_length_out = 0;
  if ((path == NULL && projection == NULL) || max_bytes == 0) {
    return false;
  }
  struct stat expected_secret;
  bool secret_generation_valid =
    projection != NULL ||
    (lstat(path, &expected_secret) == 0 && S_ISREG(expected_secret.st_mode));
  int descriptor = -1;
  if (projection != NULL) {
    // A rejected generation may still have acquired the original descriptor.
    // Keep that partial on this same Client until its close is observed.
    secret_generation_valid = actql_native_private_file_projection_open_with_custody(
      projection, &descriptor
    );
  } else if (secret_generation_valid) {
    descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
  }
  if (descriptor < 0) return false;
  size_t secret_length = 0;
  struct stat opened_secret;
  bool secret_valid = secret_generation_valid && fstat(descriptor, &opened_secret) == 0 &&
    S_ISREG(opened_secret.st_mode) &&
    (projection != NULL
      ? actql_native_private_file_projection_matches(projection, descriptor)
      : actql_same_file_generation(&expected_secret, &opened_secret)) &&
    (opened_secret.st_mode & 077) == 0 &&
    (!strict || opened_secret.st_uid == geteuid()) && opened_secret.st_size > 0 &&
    (uintmax_t)opened_secret.st_size <= max_bytes &&
    (uintmax_t)opened_secret.st_size < SIZE_MAX;
  size_t physical_bytes = secret_valid ? (size_t)opened_secret.st_size : 0;
  size_t buffer_bytes = physical_bytes + 1;
  unsigned char *secret = secret_valid ? malloc(buffer_bytes) : NULL;
  unsigned char *verified_secret = secret_valid ? malloc(buffer_bytes) : NULL;
  secret_valid = secret != NULL && verified_secret != NULL;
  while (secret_valid && secret_length < buffer_bytes) {
    ssize_t count = read(
      descriptor,
      secret + secret_length,
      buffer_bytes - secret_length
    );
    if (count < 0) {
      secret_valid = false;
      break;
    }
    if (count == 0) break;
    secret_length += (size_t)count;
  }
  secret_valid = secret_valid && secret_length == physical_bytes;
  size_t verified_length = 0;
  if (secret_valid && lseek(descriptor, 0, SEEK_SET) < 0) {
    secret_valid = false;
  }
  while (secret_valid && verified_length < buffer_bytes) {
    ssize_t count = read(
      descriptor,
      verified_secret + verified_length,
      buffer_bytes - verified_length
    );
    if (count < 0) {
      secret_valid = false;
      break;
    }
    if (count == 0) break;
    verified_length += (size_t)count;
  }
  if (secret_valid &&
      (verified_length != secret_length ||
       memcmp(secret, verified_secret, secret_length) != 0)) {
    secret_valid = false;
  }
  if (verified_secret != NULL) {
    actql_clear_secret(verified_secret, buffer_bytes);
    free(verified_secret);
  }
  struct stat completed_secret;
  if (!secret_valid || fstat(descriptor, &completed_secret) != 0 ||
      !actql_same_file_generation(&opened_secret, &completed_secret) ||
      (projection != NULL &&
       !actql_native_private_file_projection_matches(projection, descriptor))) {
    secret_valid = false;
  }
  if (close(descriptor) != 0) {
    // Keep the same Client/Library pending. A later request or GC cannot
    // establish whether this original descriptor retired, nor retry its number.
    atomic_store_explicit(&client->credential_close_unknown, true, memory_order_relaxed);
    secret_valid = false;
  }
  if (secret_valid && strict) {
    int32_t accepted = actql_http_bearer_length(client, secret, secret_length, true);
    if (accepted < 0) {
      secret_valid = false;
    } else {
      secret_length = (size_t)accepted;
    }
  } else if (secret_valid) {
    while (secret_length > 0 &&
           (secret[secret_length - 1] == '\n' ||
            secret[secret_length - 1] == '\r')) {
      secret_length -= 1;
    }
    if (secret_length == 0 ||
        memchr(secret, 0, secret_length) != NULL ||
        memchr(secret, '\n', secret_length) != NULL ||
        memchr(secret, '\r', secret_length) != NULL) {
      secret_valid = false;
    }
  }
  bool result = secret_valid && actql_borrow_secret_header(
    header, secret, secret_length, authorization_out, authorization_length_out);
  if (secret != NULL) {
    actql_clear_secret(secret, buffer_bytes);
    free(secret);
  }
  return result;
}

static void actql_forget_authorization(char *authorization, size_t length) {
  if (authorization == NULL) return;
  actql_clear_secret(authorization, length);
  free(authorization);
}

static void actql_set_client_constructor_error(
  actql_native_http_client *client, const char *message
) {
  client->constructor_failed = true;
  actql_set_client_error(client, message);
}

static char *actql_copy_constructor_path(
  actql_native_http_library *library, moonbit_bytes_t bytes, int32_t length
) {
  if (library != NULL && library->test_path_copy_failure_at > 0 &&
      --library->test_path_copy_failure_at == 0) return NULL;
  return actql_copy_text(bytes, length);
}

void actql_native_http_test_fail_constructor_path(
  actql_native_http_library *library, int32_t occurrence
) {
  if (library != NULL) library->test_path_copy_failure_at = occurrence;
}

static actql_native_http_client *actql_http_new_client(
  actql_native_http_library *library, int64_t max_response_bytes,
  int32_t connect_timeout_ms, int32_t operation_timeout_ms
) {
  actql_native_http_client *client = moonbit_make_external_object(
    actql_native_http_client_finalize,
    sizeof(actql_native_http_client)
  );
  memset(client, 0, sizeof(*client));
  atomic_init(&client->cancelled, false);
  atomic_init(&client->closed, false);
  atomic_init(&client->credential_close_unknown, false);
  atomic_flag_clear(&client->lifecycle);
  client->library = library;
  client->holder_counted = actql_http_retain_child(library);
  client->diagnostic_ceiling = library == NULL ? 0 : library->diagnostic_ceiling;
  if (library != NULL) moonbit_incref(library);
  client->max_response_bytes = max_response_bytes;
  client->connect_timeout_ms = connect_timeout_ms;
  client->operation_timeout_ms = operation_timeout_ms;
  if (!client->holder_counted ||
      max_response_bytes < 0 || max_response_bytes > INT32_MAX ||
      connect_timeout_ms <= 0 || operation_timeout_ms < connect_timeout_ms) {
    actql_set_client_constructor_error(client, "invalid HTTP client configuration");
  }
  return client;
}

void *actql_native_http_create_client(
  actql_native_http_library *library,
  moonbit_bytes_t ca_path,
  int32_t ca_path_length,
  moonbit_bytes_t certificate_path,
  int32_t certificate_path_length,
  moonbit_bytes_t key_path,
  int32_t key_path_length,
  int64_t max_response_bytes,
  int32_t connect_timeout_ms,
  int32_t operation_timeout_ms
) {
  actql_native_http_client *client = actql_http_new_client(library,
    max_response_bytes, connect_timeout_ms, operation_timeout_ms);
  if (client->constructor_failed) return client;
  client->ca_path = actql_copy_constructor_path(library, ca_path, ca_path_length);
  client->certificate_path = actql_copy_constructor_path(
    library, certificate_path,
    certificate_path_length
  );
  client->key_path = actql_copy_constructor_path(library, key_path, key_path_length);
  if (client->ca_path == NULL || client->certificate_path == NULL ||
      client->key_path == NULL) {
    actql_set_client_constructor_error(client, "HTTP credential path allocation failed");
  }
  return client;
}

// A client authenticated by a client certificate, by a per-request bearer
// credential file, or by both. The server is always verified against the CA.
static void *actql_http_create_authenticated_client(
  actql_native_http_library *library,
  moonbit_bytes_t ca_path,
  int32_t ca_path_length,
  moonbit_bytes_t certificate_path,
  int32_t certificate_path_length,
  moonbit_bytes_t key_path,
  int32_t key_path_length,
  moonbit_bytes_t bearer_path,
  int32_t bearer_path_length,
  int64_t max_response_bytes,
  int32_t connect_timeout_ms,
  int32_t operation_timeout_ms,
  actql_http_authentication authentication
) {
  actql_native_http_client *client = actql_http_new_client(library,
    max_response_bytes, connect_timeout_ms, operation_timeout_ms);
  if (client->constructor_failed) return client;
  client->authentication = authentication;
  bool mutual = certificate_path_length > 0 || key_path_length > 0;
  bool bearer = bearer_path_length > 0;
  bool request_credential = authentication != ACTQL_HTTP_AUTH_CONFIGURED;
  if (request_credential == (mutual || bearer) ||
      (authentication == ACTQL_HTTP_AUTH_PROJECTED_BEARER && !library->multi.init) ||
      (mutual && (certificate_path_length <= 0 || key_path_length <= 0))) {
    actql_set_client_constructor_error(client, "invalid HTTP client configuration");
    return client;
  }
  if (ca_path_length > 0) {
    client->ca_path = actql_copy_constructor_path(library, ca_path, ca_path_length);
  }
  if (mutual) {
    client->certificate_path = actql_copy_constructor_path(
      library, certificate_path,
      certificate_path_length
    );
    client->key_path = actql_copy_constructor_path(library, key_path, key_path_length);
  }
  if (bearer) {
    client->bearer_path = actql_copy_constructor_path(library, bearer_path, bearer_path_length);
  }
  if ((ca_path_length > 0 && client->ca_path == NULL) ||
      (mutual && (client->certificate_path == NULL ||
        client->key_path == NULL)) ||
      (bearer && client->bearer_path == NULL)) {
    actql_set_client_constructor_error(client, "HTTP credential path allocation failed");
  }
  return client;
}

void *actql_native_http_create_authenticated_client(
  actql_native_http_library *library,
  moonbit_bytes_t ca_path,
  int32_t ca_path_length,
  moonbit_bytes_t certificate_path,
  int32_t certificate_path_length,
  moonbit_bytes_t key_path,
  int32_t key_path_length,
  moonbit_bytes_t bearer_path,
  int32_t bearer_path_length,
  int64_t max_response_bytes,
  int32_t connect_timeout_ms,
  int32_t operation_timeout_ms, bool request_bearer_only
) {
  return actql_http_create_authenticated_client(library, ca_path, ca_path_length,
    certificate_path, certificate_path_length, key_path, key_path_length,
    bearer_path, bearer_path_length, max_response_bytes, connect_timeout_ms,
    operation_timeout_ms, request_bearer_only ? ACTQL_HTTP_AUTH_REQUEST_BEARER :
      ACTQL_HTTP_AUTH_CONFIGURED);
}

// This constructor retains only the CA path. Authentication must arrive
// through the checked incremental POST with its original file projection.
void *actql_native_http_create_projected_bearer_client(
  actql_native_http_library *library, moonbit_bytes_t ca_path, int32_t ca_path_length,
  int64_t max_response_bytes, int32_t connect_timeout_ms, int32_t operation_timeout_ms
) {
  return actql_http_create_authenticated_client(library, ca_path, ca_path_length,
    NULL, 0, NULL, 0, NULL, 0, max_response_bytes, connect_timeout_ms,
    operation_timeout_ms, ACTQL_HTTP_AUTH_PROJECTED_BEARER);
}

int32_t actql_native_http_adopted_mtls_supported(actql_native_http_library *library) {
  return library && library->configure_peer_pin != NULL;
}

void *actql_native_http_create_adopted_mtls_client(
  actql_native_http_library *library, int64_t max_response_bytes,
  int32_t connect_timeout_ms, int32_t operation_timeout_ms
) {
  actql_native_http_client *client = actql_http_new_client(library,
    max_response_bytes, connect_timeout_ms, operation_timeout_ms);
  client->authentication = ACTQL_HTTP_AUTH_ADOPTED_MTLS;
  return client;
}

int32_t actql_native_http_client_ready(actql_native_http_client *client) {
  if (!client || !client->library) return false;
  actql_http_library_lock(client->library);
  bool current = actql_http_library_current(client->library);
  if (!current && !client->closed && !client->constructor_failed)
    actql_set_client_constructor_error(client, "original HTTP Library closing or unavailable");
  bool ready = current && client->holder_counted && !client->error_present && !client->closed &&
    !atomic_load_explicit(&client->credential_close_unknown, memory_order_relaxed);
  actql_http_library_unlock(client->library);
  return ready;
}

moonbit_bytes_t actql_native_http_client_error(actql_native_http_client *client) {
  if (!client || atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire))
    return actql_copy_bytes(NULL, 0);
  moonbit_bytes_t result = actql_copy_diagnostic(client->error, client->diagnostic_ceiling);
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  return result;
}

static int32_t actql_native_http_client_post_json_owned(
  actql_native_http_client *client,
  moonbit_bytes_t url,
  int32_t url_length,
  moonbit_bytes_t body,
  int32_t body_length,
  const actql_http_credential_header *credential_header
) {
  if (client == NULL || client->closed) return 3;
  if (client->authentication != ACTQL_HTTP_AUTH_CONFIGURED) return 6;
  if (atomic_load_explicit(&client->cancelled, memory_order_relaxed)) return 2;
  if (client->bearer_path != NULL &&
      (credential_header == NULL || credential_header->line_prefix == NULL)) return 6;
  actql_clear_response(client);
  char *url_text = actql_copy_text(url, url_length);
  if (url_text == NULL) {
    actql_set_client_error(client, "invalid HTTPS URL");
    return -1;
  }
  char *authorization = NULL;
  size_t authorization_length = 0;
  if (client->bearer_path != NULL &&
      !actql_read_credential_header(client,
        client->bearer_path,
        NULL,
        credential_header,
        ACTQL_BEARER_FILE_MAX_BYTES,
        true,
        &authorization,
        &authorization_length
      )) {
    free(url_text);
    actql_set_client_error(client, "bearer credential unavailable");
    return 5;
  }
  CURL *curl = actql_http_create_easy(client);
  if (curl == NULL) {
    actql_forget_authorization(authorization, authorization_length);
    free(url_text);
    actql_set_client_error(client, "initialize HTTP request failed");
    return -1;
  }
  char error_buffer[ACTQL_CURL_ERROR_SIZE];
  memset(error_buffer, 0, sizeof(error_buffer));
  curl_slist *headers = client->library->slist_append(
    NULL,
    "Content-Type: application/json"
  );
  bool configured = headers != NULL;
  if (configured) {
    curl_slist *next_headers = client->library->slist_append(
      headers,
      "Accept: application/json"
    );
    if (next_headers == NULL) {
      configured = false;
      actql_set_client_error(client, "HTTP header allocation failed");
    } else {
      headers = next_headers;
    }
  }
  if (configured && authorization != NULL) {
    curl_slist *next_headers = client->library->slist_append(
      headers,
      authorization
    );
    if (next_headers == NULL) {
      configured = false;
      actql_set_client_error(client, "HTTP header allocation failed");
    } else {
      headers = next_headers;
    }
  }
  actql_forget_authorization(authorization, authorization_length);
#define ACTQL_SET(option, value) \
  do { \
    if (configured && !actql_option( \
          client, curl, client->library->easy_setopt(curl, (option), (value)), \
          "configure HTTP request failed" \
        )) configured = false; \
  } while (0)
  ACTQL_SET(ACTQL_CURLOPT_URL, url_text);
  ACTQL_SET(ACTQL_CURLOPT_ERRORBUFFER, error_buffer);
  ACTQL_SET(ACTQL_CURLOPT_POST, 1L);
  ACTQL_SET(ACTQL_CURLOPT_POSTFIELDS, body);
  ACTQL_SET(ACTQL_CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)body_length);
  ACTQL_SET(ACTQL_CURLOPT_HTTPHEADER, headers);
  if (client->ca_path != NULL) {
    ACTQL_SET(ACTQL_CURLOPT_CAINFO, client->ca_path);
  }
  if (client->certificate_path != NULL) {
    ACTQL_SET(ACTQL_CURLOPT_SSLCERT, client->certificate_path);
    ACTQL_SET(ACTQL_CURLOPT_SSLKEY, client->key_path);
  }
  ACTQL_SET(ACTQL_CURLOPT_SSL_VERIFYPEER, 1L);
  ACTQL_SET(ACTQL_CURLOPT_SSL_VERIFYHOST, 2L);
  ACTQL_SET(ACTQL_CURLOPT_FOLLOWLOCATION, 0L);
  ACTQL_SET(ACTQL_CURLOPT_PROTOCOLS, 2L);
  ACTQL_SET(ACTQL_CURLOPT_NOSIGNAL, 1L);
  ACTQL_SET(ACTQL_CURLOPT_QUICK_EXIT, 0L);
  ACTQL_SET(ACTQL_CURLOPT_CONNECTTIMEOUT_MS, client->connect_timeout_ms);
  ACTQL_SET(ACTQL_CURLOPT_TIMEOUT_MS, client->operation_timeout_ms);
  ACTQL_SET(ACTQL_CURLOPT_WRITEFUNCTION, actql_receive_response);
  ACTQL_SET(ACTQL_CURLOPT_WRITEDATA, client);
  ACTQL_SET(ACTQL_CURLOPT_NOPROGRESS, 0L);
  ACTQL_SET(ACTQL_CURLOPT_XFERINFOFUNCTION, actql_transfer_progress);
  ACTQL_SET(ACTQL_CURLOPT_XFERINFODATA, client);
#undef ACTQL_SET
  if (configured && !actql_http_transport_entry(client)) configured = false;
  CURLcode code = configured
    ? client->library->easy_perform(curl)
    : ACTQL_CURLE_WRITE_ERROR;
  if (configured && code == ACTQL_CURLE_OK) {
    code = client->library->easy_getinfo(
      curl,
      ACTQL_CURLINFO_RESPONSE_CODE,
      &client->status
    );
  }
  if (code != ACTQL_CURLE_OK && !client->error_present &&
      !client->capacity_exceeded &&
      !atomic_load_explicit(&client->cancelled, memory_order_relaxed)) {
    const char *message = error_buffer[0] == '\0'
      ? client->library->easy_strerror(code)
      : error_buffer;
    actql_set_client_error(client, message);
  }
  client->library->slist_free_all(headers);
  actql_http_cleanup_easy(client, curl);
  free(url_text);
  if (client->capacity_exceeded) return 1;
  if (atomic_load_explicit(&client->cancelled, memory_order_relaxed) ||
      code == ACTQL_CURLE_ABORTED_BY_CALLBACK) return 2;
  return code == ACTQL_CURLE_OK ? 0 : -1;
}

static bool actql_http_header_name_byte(unsigned char value) {
  return (value >= 'a' && value <= 'z') ||
    (value >= '0' && value <= '9') || value == '-';
}

static curl_slist *actql_http_headers_from_block(
  actql_native_http_client *client,
  moonbit_bytes_t block,
  int32_t length,
  const actql_http_credential_header *credential_header,
  bool *valid
) {
  *valid = false;
  if (length < 0 || length > 32768) {
    actql_set_client_error(client, "invalid HTTP header block");
    return NULL;
  }
  curl_slist *headers = NULL;
  int32_t offset = 0;
  while (offset < length) {
    int32_t end = offset;
    while (end < length && block[end] != '\n') end += 1;
    if (end == length || end == offset) goto invalid;
    int32_t colon = offset;
    while (colon < end && block[colon] != ':') colon += 1;
    if (colon == offset || colon == end || colon + 1 >= end ||
        block[colon + 1] != ' ') goto invalid;
    for (int32_t index = offset; index < colon; index += 1) {
      if (!actql_http_header_name_byte(block[index])) goto invalid;
    }
    size_t name_length = (size_t)(colon - offset);
    if (credential_header != NULL &&
        ((name_length == sizeof("authorization") - 1 &&
          memcmp(block + offset, "authorization", name_length) == 0) ||
         (name_length == credential_header->name_length &&
          memcmp(block + offset, credential_header->line_prefix, name_length) == 0))) {
      goto invalid;
    }
    for (int32_t index = colon + 2; index < end; index += 1) {
      if (block[index] < 32 || block[index] > 126) goto invalid;
    }
    size_t line_length = (size_t)(end - offset);
    char *line = malloc(line_length + 1);
    if (line == NULL) {
      actql_set_client_error(client, "HTTP header allocation failed");
      client->library->slist_free_all(headers);
      return NULL;
    }
    memcpy(line, block + offset, line_length);
    line[line_length] = '\0';
    curl_slist *next = client->library->slist_append(headers, line);
    free(line);
    if (next == NULL) {
      actql_set_client_error(client, "HTTP header allocation failed");
      client->library->slist_free_all(headers);
      return NULL;
    }
    headers = next;
    offset = end + 1;
  }
  *valid = true;
  return headers;

invalid:
  actql_set_client_error(client, "invalid HTTP header block");
  client->library->slist_free_all(headers);
  return NULL;
}

static bool actql_http_realtime_milliseconds(int64_t *value) {
  struct timespec now;
  if (clock_gettime(CLOCK_REALTIME, &now) != 0 ||
      now.tv_sec < 0 || now.tv_sec > INT64_MAX / 1000) return false;
  int64_t seconds = now.tv_sec * 1000;
  int64_t fraction = now.tv_nsec / 1000000;
  if (seconds > INT64_MAX - fraction) return false;
  *value = seconds + fraction;
  return true;
}

static bool actql_http_credential_deadline_current(int64_t expires_at) {
  int64_t now;
  return expires_at > 0 && actql_http_realtime_milliseconds(&now) && now < expires_at;
}

typedef struct {
  actql_native_http_client *client;
  int64_t deadline;
  bool expired;
} actql_http_keyed_progress;

// Only this callback can attest that the Keyed deadline stopped this transfer.
// libcurl connect/operation timeouts and peer errors keep their original code.
static int actql_http_keyed_transfer_progress(
  void *context,
  curl_off_t download_total,
  curl_off_t download_now,
  curl_off_t upload_total,
  curl_off_t upload_now
) {
  actql_http_keyed_progress *progress = context;
  if (actql_transfer_progress(progress->client, download_total, download_now, upload_total, upload_now))
    return 1;
  int64_t now;
  if (progress->deadline > 0 && actql_http_realtime_milliseconds(&now) && now >= progress->deadline) {
    progress->expired = true;
    return 1;
  }
  return 0;
}

// One step of this Client's original transfer. The optional wait belongs to
// the outer driver; the Model's poll supplies zero. The finish message, not
// running == 0 by itself, establishes the observed transport result.
static void actql_http_advance_transfer(
  actql_native_http_client *client, int wait_milliseconds
) {
  actql_native_http_transfer *transfer = client->transfer;
  if (transfer->done) return;
  actql_native_http_library *library = client->library;
  bool cancelled = atomic_load_explicit(&client->cancelled, memory_order_relaxed);
  if (!cancelled && wait_milliseconds > 0 &&
      library->multi.poll(transfer->multi, NULL, 0, wait_milliseconds, NULL) != 0) {
    actql_set_client_error(client, "wait for original HTTP request failed");
    transfer->completion_code = ACTQL_HTTP_LOCAL_FAILURE;
    transfer->done = true;
    return;
  }
  if (atomic_load_explicit(&client->cancelled, memory_order_relaxed) ||
      !actql_http_transport_entry(client)) {
    transfer->completion_code = ACTQL_HTTP_LOCAL_INTERRUPTED;
    transfer->done = true;
    return;
  }
  if (!actql_http_credential_deadline_current(transfer->expires_at)) {
    transfer->completion_code = ACTQL_HTTP_LOCAL_EXPIRED;
    transfer->done = true;
    return;
  }
  int running = 0;
  if (library->multi.perform(transfer->multi, &running) != 0) {
    actql_set_client_error(client, "advance original HTTP request failed");
    transfer->completion_code = ACTQL_HTTP_LOCAL_FAILURE;
    transfer->done = true;
    return;
  }
  int queued = 0;
  actql_curl_multi_message *message = library->multi.info_read(transfer->multi, &queued);
  if (!message && running == 1) return;

  transfer->done = true;
  if (!message || message->kind != ACTQL_CURLMSG_DONE || message->easy != transfer->easy) {
    actql_set_client_error(client, "missing original HTTP completion");
    transfer->completion_code = ACTQL_HTTP_LOCAL_FAILURE;
    return;
  }
  CURLcode code = message->data.result;
  if (code == ACTQL_CURLE_OK)
    code = library->easy_getinfo(transfer->easy, ACTQL_CURLINFO_RESPONSE_CODE, &client->status);
  transfer->completion_code = code;
  if (code != ACTQL_CURLE_OK && !client->error_present)
    actql_set_client_error(client, transfer->error_buffer[0] ?
      transfer->error_buffer : library->easy_strerror(code));
}

static bool actql_http_retire_transfer(actql_native_http_client *client) {
  actql_native_http_transfer *transfer = client->transfer;
  actql_native_http_library *library = client->library;
  if (!transfer->done || transfer->retirement_unknown) return false;
  if ((transfer->attached && library->multi.remove(transfer->multi, transfer->easy) != 0) ||
      library->multi.cleanup(transfer->multi) != 0) {
    // The operation supplied no reliable retirement observation. Avoid using
    // a possibly consumed handle again and keep the same Client and Read.
    transfer->retirement_unknown = true;
    return false;
  }
  actql_http_cleanup_easy(client, transfer->easy);
  library->slist_free_all(transfer->headers);
  free(transfer->method);
  free(transfer->url);
  moonbit_decref(transfer->body);
  client->transfer = NULL;
  free(transfer);
  // The poll still borrows the actual Client on the caller's stack. Return
  // only its extra native custody reference, after the actual curl cleanup.
  moonbit_decref(client);
  return true;
}

// libcurl lends each physical line only for this call. Copy its bytes and
// pass them to the borrowed MoonBit capture before the callback returns.
static size_t actql_receive_header_line(
  char *bytes, size_t size, size_t count, void *context
) {
  if (count != 0 && size > INT32_MAX / count) return 0;
  actql_http_header_capture *capture = context;
  size_t length = size * count;
  moonbit_incref(capture->state);
  capture->feed(capture->state, actql_copy_bytes(bytes, length));
  return length;
}

// The synchronous easy handle borrows these existing PEM buffers until cleanup.
// This mirrors curl_blob (flags=0 is CURL_BLOB_NOCOPY).
typedef struct {
  void *data;
  size_t len;
  unsigned int flags;
} actql_http_pem_blob;

typedef struct {
  actql_http_pem_blob ca;
  actql_http_pem_blob certificate;
  actql_http_pem_blob key;
  unsigned char fingerprint[32];
} actql_http_adopted_mtls;

typedef bool (*actql_http_authorize_send)(void *);

typedef struct {
  void *state;
  actql_http_authorize_send authorize;
  int32_t max_secret_bytes;
  actql_http_pem_blob ca;
  bool direct_origin;
  bool keyed_deadline;
  const unsigned char *resolved_bearer;
  size_t resolved_bearer_length;
} actql_http_send_guard;

static int32_t actql_native_http_client_request_owned(
  actql_native_http_client *client,
  moonbit_bytes_t method,
  int32_t method_length,
  moonbit_bytes_t url,
  int32_t url_length,
  const char *request_target,
  moonbit_bytes_t headers_block,
  int32_t headers_length,
  moonbit_bytes_t body,
  int32_t body_length,
  const char *bearer_path,
  actql_native_private_file_projection *credential_projection,
  const actql_http_credential_header *credential_header,
  bool require_deadline,
  int64_t expires_at_milliseconds,
  actql_http_header_capture *capture,
  bool incremental,
  actql_http_adopted_mtls *adopted_mtls,
  const actql_http_send_guard *before_send
) {
  actql_native_http_library *library = client ? client->library : NULL;
  if (client == NULL || client->closed) return 3;
  if (client->authentication == ACTQL_HTTP_AUTH_PROJECTED_BEARER && (!incremental || !credential_projection)) return 6;
  if (client->authentication == ACTQL_HTTP_AUTH_REQUEST_BEARER && (!before_send || !credential_header ||
      (!before_send->resolved_bearer && !bearer_path))) return 6;
  if ((client->authentication == ACTQL_HTTP_AUTH_ADOPTED_MTLS) != (adopted_mtls != NULL)) return 6;
  if (atomic_load_explicit(&client->cancelled, memory_order_relaxed)) return 2;
  if (credential_header != NULL && credential_header->line_prefix == NULL) return 6;
  actql_clear_response(client);
  char *method_text = actql_copy_text(method, method_length);
  char *url_text = actql_copy_text(url, url_length);
  bool is_get = method_text != NULL && strcmp(method_text, "GET") == 0;
  bool is_post = method_text != NULL && strcmp(method_text, "POST") == 0;
  bool is_put = method_text != NULL && strcmp(method_text, "PUT") == 0;
  bool is_patch = method_text != NULL && strcmp(method_text, "PATCH") == 0;
  if (url_text == NULL || (!is_get && !is_post && !is_put && !is_patch) ||
      body_length < 0 || (is_get && body_length != 0) ||
      (credential_projection != NULL && (!require_deadline ||
        (incremental ? !is_post : !is_get)))) {
    free(method_text);
    free(url_text);
    actql_set_client_error(client, "invalid HTTPS request");
    return -1;
  }
  bool headers_valid = false;
  curl_slist *headers = actql_http_headers_from_block(
    client,
    headers_block,
    headers_length,
    credential_header,
    &headers_valid
  );
  if (!headers_valid) {
    free(method_text);
    free(url_text);
    return 6;
  }
  if (credential_header != NULL) {
    char *authorization = NULL;
    size_t authorization_length = 0;
    bool credential_ready = before_send && before_send->resolved_bearer
      ? actql_borrow_secret_header(credential_header, before_send->resolved_bearer,
          before_send->resolved_bearer_length, &authorization, &authorization_length)
      : actql_read_credential_header(client, bearer_path, credential_projection,
          credential_header, before_send ? before_send->max_secret_bytes :
            (require_deadline ? 8192 : ACTQL_BEARER_FILE_MAX_BYTES),
          credential_projection != NULL || !require_deadline,
          &authorization, &authorization_length);
    if (!credential_ready) {
      client->library->slist_free_all(headers);
      free(method_text);
      free(url_text);
      actql_set_client_error(client, "bearer credential unavailable");
      return 5;
    }
    curl_slist *next_headers = client->library->slist_append(
      headers,
      authorization
    );
    actql_forget_authorization(authorization, authorization_length);
    if (next_headers == NULL) {
      client->library->slist_free_all(headers);
      free(method_text);
      free(url_text);
      actql_set_client_error(client, "HTTP header allocation failed");
      return -1;
    }
    headers = next_headers;
  }
  if (require_deadline) {
    bool deadline_valid = actql_http_credential_deadline_current(
      expires_at_milliseconds
    );
    if (!deadline_valid) {
      client->library->slist_free_all(headers);
      free(method_text);
      free(url_text);
      actql_set_client_error(client, "credential deadline expired");
      return 4;
    }
  }
  CURL *curl = actql_http_create_easy(client);
  if (curl == NULL) {
    client->library->slist_free_all(headers);
    free(method_text);
    free(url_text);
    actql_set_client_error(client, "initialize HTTP request failed");
    return -1;
  }
  actql_native_http_transfer *transfer = incremental ?
    malloc(sizeof(actql_native_http_transfer)) : NULL;
  if (transfer) memset(transfer, 0, sizeof(*transfer));
  // Only the blocking Source call can borrow this stack-owned observation.
  bool keyed = !incremental && before_send && before_send->keyed_deadline;
  actql_http_keyed_progress progress = {.client = client};
  char sync_error[ACTQL_CURL_ERROR_SIZE] = {0};
  char *error_buffer = transfer ? transfer->error_buffer : sync_error;
  bool configured = !incremental || transfer != NULL;
#define ACTQL_SET(option, value) \
  do { \
    if (configured && !actql_option( \
          client, curl, client->library->easy_setopt(curl, (option), (value)), \
          "configure HTTP request failed" \
        )) configured = false; \
  } while (0)
  ACTQL_SET(ACTQL_CURLOPT_URL, url_text);
  if (request_target != NULL) {
    ACTQL_SET(ACTQL_CURLOPT_REQUEST_TARGET, request_target);
  }
  ACTQL_SET(ACTQL_CURLOPT_ERRORBUFFER, error_buffer);
  if (is_get) {
    ACTQL_SET(ACTQL_CURLOPT_HTTPGET, 1L);
  } else {
    if (is_post) ACTQL_SET(ACTQL_CURLOPT_POST, 1L);
    if (is_put || is_patch) ACTQL_SET(ACTQL_CURLOPT_CUSTOMREQUEST, method_text);
    ACTQL_SET(ACTQL_CURLOPT_POSTFIELDS, body);
    ACTQL_SET(ACTQL_CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)body_length);
  }
  if (incremental) {
    // One new HTTP/1.1 connection avoids pooled reuse and HTTP/2 stream
    // replacement. The installed destination does not use ambient proxies.
    ACTQL_SET(ACTQL_CURLOPT_HTTP_VERSION, (long)ACTQL_CURL_HTTP_VERSION_1_1);
    ACTQL_SET(ACTQL_CURLOPT_PROXY, "");
    // The write callback owns the HTTP body representation counted by curl.
    // Keep HTTP framing removal but do not decompress content before Raw.
    ACTQL_SET(ACTQL_CURLOPT_HTTP_CONTENT_DECODING, 0L);
    ACTQL_SET(ACTQL_CURLOPT_TRANSFER_ENCODING, 0L);
    if (client->test_dns_port) {
      char dns_server[sizeof("127.0.0.1:65535")];
      (void)snprintf(dns_server, sizeof(dns_server), "127.0.0.1:%u",
        (unsigned int)client->test_dns_port);
      // libcurl copies the option before this scope ends.
      ACTQL_SET(ACTQL_CURLOPT_DNS_SERVERS, dns_server);
    }
  }
  ACTQL_SET(ACTQL_CURLOPT_HTTPHEADER, headers);
  if (adopted_mtls) {
    // Verify the exact leaf on this handshake before sending HTTP. No proxy,
    // connection/session reuse or HTTP/2 stream replacement is permitted.
    ACTQL_SET(ACTQL_CURLOPT_PROXY, "");
    ACTQL_SET(ACTQL_CURLOPT_HTTP_VERSION, (long)ACTQL_CURL_HTTP_VERSION_1_1);
    ACTQL_SET(ACTQL_CURLOPT_FRESH_CONNECT, 1L);
    ACTQL_SET(ACTQL_CURLOPT_FORBID_REUSE, 1L);
    ACTQL_SET(ACTQL_CURLOPT_SSL_SESSIONID_CACHE, 0L);
    ACTQL_SET(ACTQL_CURLOPT_CAINFO_BLOB, &adopted_mtls->ca);
    ACTQL_SET(ACTQL_CURLOPT_SSLCERT_BLOB, &adopted_mtls->certificate);
    ACTQL_SET(ACTQL_CURLOPT_SSLKEY_BLOB, &adopted_mtls->key);
    ACTQL_SET(ACTQL_CURLOPT_SSL_CTX_FUNCTION, library->configure_peer_pin);
    ACTQL_SET(ACTQL_CURLOPT_SSL_CTX_DATA, adopted_mtls->fingerprint);
  } else {
    if (before_send && before_send->direct_origin) {
      ACTQL_SET(ACTQL_CURLOPT_PROXY, "");
    }
    if (before_send && before_send->ca.len != 0) {
      ACTQL_SET(ACTQL_CURLOPT_CAINFO_BLOB, &before_send->ca);
    } else if (client->ca_path != NULL) {
      ACTQL_SET(ACTQL_CURLOPT_CAINFO, client->ca_path);
    }
    if (client->certificate_path != NULL) {
      ACTQL_SET(ACTQL_CURLOPT_SSLCERT, client->certificate_path);
      ACTQL_SET(ACTQL_CURLOPT_SSLKEY, client->key_path);
    }
  }
  ACTQL_SET(ACTQL_CURLOPT_SSL_VERIFYPEER, 1L);
  ACTQL_SET(ACTQL_CURLOPT_SSL_VERIFYHOST, 2L);
  ACTQL_SET(ACTQL_CURLOPT_FOLLOWLOCATION, 0L);
  ACTQL_SET(ACTQL_CURLOPT_PROTOCOLS, 2L);
  ACTQL_SET(ACTQL_CURLOPT_NOSIGNAL, 1L);
  ACTQL_SET(ACTQL_CURLOPT_QUICK_EXIT, 0L);
  ACTQL_SET(ACTQL_CURLOPT_CONNECTTIMEOUT_MS, client->connect_timeout_ms);
  ACTQL_SET(ACTQL_CURLOPT_TIMEOUT_MS, client->operation_timeout_ms);
  ACTQL_SET(ACTQL_CURLOPT_WRITEFUNCTION, actql_receive_response);
  ACTQL_SET(ACTQL_CURLOPT_WRITEDATA, client);
  if (capture != NULL) {
    ACTQL_SET(ACTQL_CURLOPT_HEADERFUNCTION, actql_receive_header_line);
    ACTQL_SET(ACTQL_CURLOPT_HEADERDATA, capture);
  }
  ACTQL_SET(ACTQL_CURLOPT_NOPROGRESS, 0L);
  ACTQL_SET(ACTQL_CURLOPT_XFERINFOFUNCTION,
    keyed ? actql_http_keyed_transfer_progress : actql_transfer_progress);
  ACTQL_SET(ACTQL_CURLOPT_XFERINFODATA, keyed ? (void *)&progress : (void *)client);
#undef ACTQL_SET
  // Recheck the original installation after configuration, immediately before
  // entering transport. This never adopts a newly replaced credential file.
  if (configured && credential_projection != NULL) {
    int descriptor = -1;
    bool current_installation = actql_native_private_file_projection_open_with_custody(
      credential_projection, &descriptor
    );
    if (descriptor >= 0 && close(descriptor) != 0) {
      // This second original credential descriptor has the same physical
      // retirement duty as the earlier body reader. Refusing transport alone
      // cannot let Client/Library close acknowledge its unobserved close.
      atomic_store_explicit(&client->credential_close_unknown, true, memory_order_relaxed);
      current_installation = false;
    }
    bool current_deadline = actql_http_credential_deadline_current(
      expires_at_milliseconds
    );
    bool cancelled = atomic_load_explicit(&client->cancelled, memory_order_relaxed);
    if (!current_installation || !current_deadline || cancelled) {
      client->library->slist_free_all(headers);
      actql_http_cleanup_easy(client, curl);
      free(method_text);
      free(url_text);
      free(transfer);
      actql_set_client_error(client, !current_installation
        ? "bearer credential unavailable" : !current_deadline
        ? "credential deadline expired" : "HTTP request cancelled");
      return !current_installation ? 5 : !current_deadline ? 4 : 2;
    }
  }
  if (configured && before_send != NULL) {
    // The file and handle are ready. Lend current authority only for this
    // send, before libcurl can enter physical transport.
    moonbit_incref(before_send->state);
    if (!before_send->authorize(before_send->state)) {
      client->library->slist_free_all(headers);
      actql_http_cleanup_easy(client, curl);
      free(method_text);
      free(url_text);
      free(transfer);
      return 2;
    }
  }
  if (configured && !actql_http_transport_entry(client)) configured = false;
  if (incremental && configured) {
    transfer->multi = library->multi.init();
    if (transfer->multi) {
      transfer->easy = curl;
      transfer->headers = headers;
      transfer->method = method_text;
      transfer->url = url_text;
      transfer->body = body;
      transfer->expires_at = expires_at_milliseconds;
      transfer->thread = pthread_self();
      transfer->attached = library->multi.add(transfer->multi, curl) == 0;
      if (!transfer->attached) {
        actql_set_client_error(client, "attach original HTTP request failed");
        transfer->done = true;
        transfer->completion_code = ACTQL_HTTP_LOCAL_FAILURE;
      }
      moonbit_incref(body);
      moonbit_incref(client);
      client->transfer = transfer;
      client->incremental_started = true;
      actql_http_advance_transfer(client, 0);
      return 0;
    }
    actql_set_client_error(client, "initialize incremental HTTP request failed");
    configured = false;
  }
  if (configured && keyed) {
    int64_t now;
    if (actql_http_realtime_milliseconds(&now) &&
        (expires_at_milliseconds <= now ||
         expires_at_milliseconds - now < client->operation_timeout_ms)) {
      progress.deadline = expires_at_milliseconds;
    }
  }
  CURLcode code = configured
    ? client->library->easy_perform(curl)
    : ACTQL_CURLE_WRITE_ERROR;
  if (configured && code == ACTQL_CURLE_OK) {
    code = client->library->easy_getinfo(
      curl,
      ACTQL_CURLINFO_RESPONSE_CODE,
      &client->status
    );
  }
  if (code != ACTQL_CURLE_OK && !client->error_present &&
      !client->capacity_exceeded &&
      !atomic_load_explicit(&client->cancelled, memory_order_relaxed)) {
    const char *message = error_buffer[0] == '\0'
      ? client->library->easy_strerror(code)
      : error_buffer;
    actql_set_client_error(client, message);
  }
  client->library->slist_free_all(headers);
  actql_http_cleanup_easy(client, curl);
  free(method_text);
  free(url_text);
  free(transfer);
  if (client->capacity_exceeded) return 1;
  if (atomic_load_explicit(&client->cancelled, memory_order_relaxed)) return 2;
  if (code == ACTQL_CURLE_ABORTED_BY_CALLBACK) {
    return progress.expired ? 8 : 2;
  }
  return code == ACTQL_CURLE_OK ? 0 : -1;
}

int32_t actql_native_http_client_post_json(
  actql_native_http_client *client, moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t body, int32_t body_length,
  moonbit_bytes_t credential_line, int32_t credential_name_length,
  int32_t credential_line_length
) {
  if (!actql_http_begin_request(client)) return 3;
  actql_http_credential_header selected = actql_http_borrow_credential_header(
    credential_line, credential_name_length, credential_line_length);
  int32_t result = actql_native_http_client_post_json_owned(
    client, url, url_length, body, body_length, &selected);
  actql_http_end_request(client);
  return result;
}

int32_t actql_native_http_client_request(
  actql_native_http_client *client,
  moonbit_bytes_t method, int32_t method_length,
  moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t headers, int32_t headers_length,
  moonbit_bytes_t body, int32_t body_length,
  moonbit_bytes_t credential_line, int32_t credential_name_length,
  int32_t credential_line_length
) {
  if (!actql_http_begin_request(client)) return 3;
  actql_http_credential_header selected = actql_http_borrow_credential_header(
    credential_line, credential_name_length, credential_line_length);
  int32_t result = actql_native_http_client_request_owned(client, method, method_length,
    url, url_length, NULL, headers, headers_length, body, body_length, client->bearer_path, NULL,
    client->bearer_path ? &selected : NULL, false, 0, NULL, false, NULL, NULL);
  actql_http_end_request(client);
  return result;
}

static int actql_http_fingerprint_digit(unsigned char digit) {
  if (digit >= '0' && digit <= '9') return digit - '0';
  if (digit >= 'A' && digit <= 'F') return digit - 'A' + 10;
  return -1;
}

int32_t actql_native_http_client_request_adopted_mtls(
  actql_native_http_client *client,
  moonbit_bytes_t method, int32_t method_length,
  moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t headers, int32_t headers_length,
  moonbit_bytes_t body, int32_t body_length,
  moonbit_bytes_t ca, int32_t ca_length,
  moonbit_bytes_t certificate, int32_t certificate_length,
  moonbit_bytes_t key, int32_t key_length,
  moonbit_bytes_t pin, int32_t pin_length
) {
  if (ca_length <= 0 || certificate_length <= 0 || key_length <= 0 || pin_length != 95)
    return 6;
  actql_http_adopted_mtls original = {
    .ca = {ca, (size_t)ca_length, 0},
    .certificate = {certificate, (size_t)certificate_length, 0},
    .key = {key, (size_t)key_length, 0},
  };
  for (size_t i = 0; i < sizeof(original.fingerprint); ++i) {
    size_t offset = 3 * i;
    int high = actql_http_fingerprint_digit(pin[offset]);
    int low = actql_http_fingerprint_digit(pin[offset + 1]);
    if (high < 0 || low < 0 || (i != 0 && pin[offset - 1] != ':')) return 6;
    original.fingerprint[i] = (unsigned char)((high << 4) | low);
  }
  if (!actql_http_begin_request(client)) return 3;
  int32_t result = client->authentication == ACTQL_HTTP_AUTH_ADOPTED_MTLS &&
    client->library->configure_peer_pin ?
    actql_native_http_client_request_owned(client, method, method_length,
      url, url_length, NULL, headers, headers_length, body, body_length,
      NULL, NULL, NULL, false, 0, NULL, false, &original, NULL) : 6;
  actql_http_end_request(client);
  return result;
}

moonbit_bytes_t actql_native_http_read_credential_file(
  actql_native_http_client *client, moonbit_bytes_t input,
  int32_t length, int32_t max_secret_bytes
) {
  if (!actql_http_begin_request(client)) return actql_copy_bytes(NULL, 0);
  char *path = actql_copy_text(input, length);
  const actql_http_credential_header raw = {.line_prefix = ""};
  char *credential = NULL;
  size_t bytes = 0;
  if (max_secret_bytes > 0 && path)
    actql_read_credential_header(client, path, NULL, &raw, max_secret_bytes, false,
      &credential, &bytes);
  moonbit_bytes_t token = actql_copy_bytes(credential, bytes);
  actql_forget_authorization(credential, bytes);
  free(path);
  actql_http_end_request(client);
  return token;
}

void actql_native_http_clear_credential(moonbit_bytes_t bytes, int32_t length) {
  if (bytes && length > 0 && length <= Moonbit_array_length(bytes))
    actql_clear_secret(bytes, length);
}

bool actql_native_http_credential_file_returned(actql_native_http_client *client) {
  return client && !atomic_load_explicit(&client->credential_close_unknown, memory_order_relaxed);
}

static bool actql_http_visible_credential(const unsigned char *secret, size_t length) {
  if (length == 0) return false;
  for (size_t index = 0; index < length; ++index) {
    if (secret[index] < 0x21 || secret[index] > 0x7e) return false;
  }
  return true;
}

// Keep the flags at the MoonBit FFI's argument width. Darwin arm64 packs
// adjacent stack arguments according to their declared C sizes.
int32_t actql_native_http_client_request_with_bearer(
  actql_native_http_client *client,
  moonbit_bytes_t method, int32_t method_length,
  moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t target, int32_t target_length,
  moonbit_bytes_t headers, int32_t headers_length,
  moonbit_bytes_t body, int32_t body_length,
  moonbit_bytes_t operand, int32_t operand_length, int32_t material,
  int32_t max_secret_bytes, int32_t max_response_bytes,
  moonbit_bytes_t ca, int32_t ca_length, int32_t direct_origin,
  int64_t expires_at_milliseconds, int32_t keyed_deadline,
  int32_t capture_headers, void *header_state, actql_http_header_feed feed_header,
  moonbit_bytes_t credential_line, int32_t credential_name_length,
  int32_t credential_line_length,
  void *before_send, actql_http_authorize_send authorize_send
) {
  if (!actql_http_begin_request(client)) return 3;
  actql_http_credential_header selected = actql_http_borrow_credential_header(
    credential_line, credential_name_length, credential_line_length);
  actql_http_header_capture capture = {header_state, feed_header};
  actql_http_send_guard guard = {
    .state = before_send, .authorize = authorize_send, .max_secret_bytes = max_secret_bytes,
    .ca = {(void *)ca, ca_length > 0 ? (size_t)ca_length : 0, 0}, .direct_origin = direct_origin != 0,
    .keyed_deadline = keyed_deadline != 0,
  };
  if (!before_send || !authorize_send || max_secret_bytes <= 0 ||
      max_response_bytes < 0 || max_response_bytes > client->max_response_bytes ||
      client->authentication == ACTQL_HTTP_AUTH_PROJECTED_BEARER || (capture_headers && (!header_state || !feed_header))) {
    actql_http_end_request(client);
    return 6;
  }
  bool resolved = material != 0;
  if (resolved) {
    if (operand_length <= 0 || operand_length > max_secret_bytes ||
        operand_length > Moonbit_array_length(operand) ||
        !(material == 1 ? actql_http_bearer_length(client, operand, (size_t)operand_length, false) == operand_length :
          material == 2 && actql_http_visible_credential(operand, (size_t)operand_length))) {
      actql_http_end_request(client);
      return 5;
    }
    guard.resolved_bearer = operand;
    guard.resolved_bearer_length = (size_t)operand_length;
  }
  char *path = resolved ? NULL : actql_copy_text(operand, operand_length);
  char *request_target = target_length > 0 ? actql_copy_text(target, target_length) : NULL;
  client->request_response_limit = max_response_bytes;
  int32_t result = (resolved || path) && (target_length == 0 || request_target) ?
    actql_native_http_client_request_owned(client, method, method_length,
      url, url_length, request_target, headers, headers_length, body, body_length, path, NULL, &selected,
      true, expires_at_milliseconds, capture_headers ? &capture : NULL, false, NULL, &guard) : 6;
  client->request_response_limit = 0;
  free(request_target);
  free(path);
  actql_http_end_request(client);
  return result;
}

int32_t actql_native_http_client_start_bearer_post(
  actql_native_http_client *client,
  moonbit_bytes_t method, int32_t method_length,
  moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t headers, int32_t headers_length,
  moonbit_bytes_t body, int32_t body_length,
  moonbit_bytes_t secret_path, int32_t secret_path_length,
  int64_t expires_at_milliseconds,
  moonbit_bytes_t credential_line, int32_t credential_name_length,
  int32_t credential_line_length
) {
  if (!actql_http_begin_request(client)) return 3;
  actql_http_credential_header selected = actql_http_borrow_credential_header(
    credential_line, credential_name_length, credential_line_length);
  if (client->authentication == ACTQL_HTTP_AUTH_PROJECTED_BEARER) {
    actql_http_end_request(client);
    return 6;
  }
  actql_native_http_library *library = client->library;
  int32_t result = ACTQL_HTTP_INCREMENTAL_UNAVAILABLE;
  if (library->multi.init) {
    char *path = actql_copy_text(secret_path, secret_path_length);
    result = path ? actql_native_http_client_request_owned(client, method, method_length,
      url, url_length, NULL, headers, headers_length, body, body_length, path, NULL, &selected,
      true, expires_at_milliseconds, NULL, true, NULL, NULL) : 6;
    free(path);
  }
  actql_http_end_request(client);
  return result;
}

int32_t actql_native_http_client_start_projected_json_post(
  actql_native_http_client *client,
  moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t headers, int32_t headers_length,
  moonbit_bytes_t credential_line, int32_t credential_name_length,
  int32_t credential_line_length,
  moonbit_bytes_t body, int32_t body_length,
  actql_native_private_file_projection *projection, int64_t expires_at_milliseconds
) {
  if (!actql_http_begin_request(client)) return 3;
  int32_t result = ACTQL_HTTP_INCREMENTAL_UNAVAILABLE;
  if (client->library->multi.init) {
    // The prepared header bytes are borrowed only for setup. request_owned
    // keeps the exact managed body through transfer retirement.
    const char method[] = "POST";
    actql_http_credential_header selected = actql_http_borrow_credential_header(
      credential_line, credential_name_length, credential_line_length);
    result = projection ? actql_native_http_client_request_owned(client,
      (moonbit_bytes_t)method, sizeof(method) - 1, url, url_length, NULL,
      headers, headers_length, body, body_length, NULL, projection, &selected,
      true, expires_at_milliseconds, NULL, true, NULL, NULL) : 5;
  }
  actql_http_end_request(client);
  return result;
}

static int32_t actql_http_poll_bearer_post(
  actql_native_http_client *client, int32_t wait_milliseconds, int64_t *sizes
) {
  if (wait_milliseconds < 0 || wait_milliseconds > 50) return 6;
  if (!client || !client->library || client->library->original_process != getpid()) return 3;
  if (atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire))
    return ACTQL_HTTP_INCREMENTAL_PENDING;
  int32_t result = 3;
  actql_native_http_transfer *transfer = client->transfer;
  if (transfer) {
    result = ACTQL_HTTP_INCREMENTAL_PENDING;
    if (pthread_equal(transfer->thread, pthread_self()) && actql_http_read_current(client->library)) {
      actql_http_advance_transfer(client, wait_milliseconds);
      int32_t observed = transfer->completion_code;
      curl_off_t uploaded = -1;
      curl_off_t downloaded = -1;
      if (sizes && transfer->done && !transfer->retirement_unknown) {
        if (client->library->easy_getinfo(transfer->easy,
            ACTQL_CURLINFO_SIZE_UPLOAD_T, &uploaded) != ACTQL_CURLE_OK) uploaded = -1;
        if (client->library->easy_getinfo(transfer->easy,
            ACTQL_CURLINFO_SIZE_DOWNLOAD_T, &downloaded) != ACTQL_CURLE_OK) downloaded = -1;
      }
      if (actql_http_retire_transfer(client)) {
        result = ACTQL_HTTP_COMPLETION_OBSERVED | observed |
          (client->capacity_exceeded ? ACTQL_HTTP_RESPONSE_OVERFLOWED : 0);
        if (sizes) {
          sizes[0] = uploaded;
          sizes[1] = downloaded;
        }
      }
    }
  }
  actql_http_end_request(client);
  return result;
}

int32_t actql_native_http_client_poll_bearer_post(
  actql_native_http_client *client, int32_t wait_milliseconds
) {
  return actql_http_poll_bearer_post(client, wait_milliseconds, NULL);
}

int32_t actql_native_http_client_poll_measured_bearer_post(
  actql_native_http_client *client, int32_t wait_milliseconds, int64_t *sizes
) {
  sizes[0] = -1;
  sizes[1] = -1;
  return actql_http_poll_bearer_post(client, wait_milliseconds, sizes);
}

int32_t actql_native_http_client_get_local_preparation(
  actql_native_http_client *client,
  moonbit_bytes_t method, int32_t method_length,
  moonbit_bytes_t url, int32_t url_length,
  moonbit_bytes_t target, int32_t target_length,
  moonbit_bytes_t headers, int32_t headers_length,
  moonbit_bytes_t body, int32_t body_length,
  actql_native_private_file_projection *projection, int64_t expires_at_milliseconds,
  bool capture_headers, void *header_state, actql_http_header_feed feed_header,
  moonbit_bytes_t credential_line, int32_t credential_name_length,
  int32_t credential_line_length
) {
  if (!actql_http_begin_request(client)) return 3;
  actql_http_credential_header selected = actql_http_borrow_credential_header(
    credential_line, credential_name_length, credential_line_length);
  actql_http_header_capture capture = {header_state, feed_header};
  if (capture_headers && (!header_state || !feed_header)) {
    actql_http_end_request(client);
    return 6;
  }
  char *request_target = target_length > 0 ? actql_copy_text(target, target_length) : NULL;
  int32_t result = !projection ? 5 : (target_length == 0 || request_target) ?
    actql_native_http_client_request_owned(client, method, method_length,
      url, url_length, request_target, headers, headers_length, body, body_length, NULL, projection, &selected,
      true, expires_at_milliseconds, capture_headers ? &capture : NULL, false, NULL, NULL) : 6;
  free(request_target);
  actql_http_end_request(client);
  return result;
}

int32_t actql_native_http_client_uses_library(
  actql_native_http_client *client, actql_native_http_library *library
) {
  return client && library && client->library == library &&
    library->original_process == getpid();
}

int64_t actql_native_http_client_response_limit(actql_native_http_client *client) {
  if (client == NULL || client->library == NULL ||
      client->max_response_bytes < 0 || client->max_response_bytes > INT32_MAX) {
    return -2;
  }
  if (client->closed) return -1;
  if (atomic_load_explicit(&client->cancelled, memory_order_relaxed)) return -3;
  return client->max_response_bytes;
}

int32_t actql_native_http_client_status(actql_native_http_client *client) {
  if (!client || atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire)) return 0;
  int32_t result = client->status < 0 || client->status > INT32_MAX ? 0 : (int32_t)client->status;
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  return result;
}

moonbit_bytes_t actql_native_http_client_body(actql_native_http_client *client) {
  if (!client || atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire))
    return actql_copy_bytes(NULL, 0);
  moonbit_bytes_t result = actql_copy_bytes(client->response, client->response_length);
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  return result;
}

// Original physical cleanup may run in the captured Read's cleanup frame.
// It discards the transport without performing I/O or returning response data.
int32_t actql_native_http_client_stop_bearer_post(actql_native_http_client *client) {
  if (!client || !client->library || client->library->original_process != getpid() ||
      client->constructor_failed || !actql_http_read_current(client->library) ||
      atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire))
    return -1;
  int32_t status = 0;
  actql_native_http_transfer *transfer = client->transfer;
  if (transfer && (!pthread_equal(transfer->thread, pthread_self()) ||
                   transfer->retirement_unknown)) {
    status = -1;
  } else {
    atomic_store_explicit(&client->cancelled, true, memory_order_relaxed);
    if (transfer) {
      transfer->done = true;
      transfer->completion_code = ACTQL_HTTP_LOCAL_INTERRUPTED;
      if (!actql_http_retire_transfer(client)) status = -1;
    }
  }
  actql_http_end_request(client);
  return status;
}

int32_t actql_native_http_client_cancel(actql_native_http_client *client) {
  if (client == NULL || client->closed) return false;
  return !atomic_exchange_explicit(
    &client->cancelled,
    true,
    memory_order_relaxed
  );
}

int32_t actql_native_http_client_close(actql_native_http_client *client) {
  if (!client || !client->library || client->library->original_process != getpid() || client->constructor_failed) return false;
  atomic_store_explicit(&client->cancelled, true, memory_order_relaxed);
  if (atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire)) return false;
  if (client->transfer || atomic_load_explicit(&client->credential_close_unknown, memory_order_relaxed)) {
    atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
    return false;
  }
  bool closed = !client->closed;
  if (closed) {
    client->closed = true;
    free(client->ca_path); free(client->certificate_path); free(client->key_path); free(client->bearer_path);
    client->ca_path = NULL; client->certificate_path = NULL; client->key_path = NULL; client->bearer_path = NULL;
    actql_clear_response(client);
    actql_http_return_child(client);
  }
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  return closed;
}


int32_t actql_native_http_client_close_checked(actql_native_http_client *client) {
  if (!client || !client->library || client->library->original_process != getpid() || client->constructor_failed) return -1;
  atomic_store_explicit(&client->cancelled, true, memory_order_relaxed);
  if (atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire)) return -1;
  bool done = client->closed && !client->holder_counted;
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  if (done) return 0;
  return actql_native_http_client_close(client) ? 0 : -1;
}


// A rejected constructor cannot have started a request. Retire its actual
// buffers on the same Client. Keep the Library reference through caller/alias
// lifetime: this is not global libcurl or dynamic-module retirement evidence.
static int32_t actql_native_http_retire_failed_client_owned(
  actql_native_http_library *library, actql_native_http_client *client
) {
  if (client == NULL || client->library != library || !client->constructor_failed)
    return -1;
  client->closed = true;
  atomic_store_explicit(&client->cancelled, true, memory_order_relaxed);
  if (client->constructor_metadata_retired) { actql_http_return_child(client); return 0; }
  if (client->test_retire_failures > 0) {
    client->test_retire_failures -= 1;
    return -1;
  }
  free(client->ca_path);
  free(client->certificate_path);
  free(client->key_path);
  free(client->bearer_path);
  free(client->response);
  free(client->error);
  client->ca_path = NULL;
  client->certificate_path = NULL;
  client->key_path = NULL;
  client->bearer_path = NULL;
  client->response = NULL;
  client->response_length = 0;
  client->response_capacity = 0;
  client->error = NULL;
  client->constructor_metadata_retired = true;
  if (client->test_retire_reply_losses > 0) {
    client->test_retire_reply_losses -= 1;
    return -2;
  }
  actql_http_return_child(client);
  return 0;
}


int32_t actql_native_http_retire_failed_client(actql_native_http_library *library, actql_native_http_client *client) {
  if (!client || !library || library->original_process != getpid() ||
      atomic_flag_test_and_set_explicit(&client->lifecycle, memory_order_acquire)) return -1;
  int32_t result = actql_native_http_retire_failed_client_owned(library, client);
  atomic_flag_clear_explicit(&client->lifecycle, memory_order_release);
  return result;
}

// Actual own loader-reference retirement with lost observation, for the
// independent component control only. No later call may reuse that handle.
int32_t actql_native_http_test_lose_ready_library_close(actql_native_http_library *library) {
  if (!library || library->original_process != getpid()) return -1;
  if (actql_http_close_library(library) != 0) return -1;
  actql_http_library_lock(library);
  library->load_close_unknown = true;
  actql_http_library_unlock(library);
  return 0;
}

void actql_native_http_test_fail_constructor_retirement(
  actql_native_http_client *client, int32_t failures, int32_t reply_losses
) {
  if (client != NULL && client->constructor_failed) {
    client->test_retire_failures = failures;
    client->test_retire_reply_losses = reply_losses;
  }
}

int32_t actql_native_http_test_constructor_path_count(actql_native_http_client *client) {
  if (client == NULL) return -1;
  return (client->ca_path != NULL) + (client->certificate_path != NULL) +
    (client->key_path != NULL) + (client->bearer_path != NULL);
}
