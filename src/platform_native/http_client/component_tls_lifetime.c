#include "component_tls_lifetime.h"

#include <openssl/crypto.h>
#include <openssl/ssl.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>
#include <unistd.h>

#if !defined(OPENSSL_NO_PINSHARED) || !defined(OPENSSL_NO_ATEXIT)
#error This private component requires explicit unloadable OpenSSL construction
#endif

// These are references to this image's private static TLS dependency. They
// grant no execution or budget. Every admitted Library balances exactly one
// reference after all of its actual easy/Client cleanup has returned.
static atomic_flag lifecycle = ATOMIC_FLAG_INIT;
static size_t references;
static bool stopped;
static bool initialization_failed;
static _Atomic(pid_t) original_process;
static const void *original_read;

static bool current_process(void) {
  pid_t process = getpid(), expected = 0;
  atomic_compare_exchange_strong_explicit(&original_process, &expected, process,
    memory_order_acq_rel, memory_order_acquire);
  return atomic_load_explicit(&original_process, memory_order_acquire) == process;
}

static void lock(void) {
  while (atomic_flag_test_and_set_explicit(&lifecycle, memory_order_acquire)) {}
}

static void unlock(void) {
  atomic_flag_clear_explicit(&lifecycle, memory_order_release);
}

static int acquire(const void *read) {
  // Refuse an inherited image before touching a possibly inherited lock.
  if (!current_process()) return -1;
  lock();
  if (stopped || initialization_failed || references == SIZE_MAX) { unlock(); return -1; }
  if (references == 0) {
    original_read = read;
    // Publish the original acquired reference BEFORE fallible TLS work. Curl's
    // selected backend does not propagate OPENSSL_init_ssl failure itself.
    references = 1;
    uint64_t flags = OPENSSL_INIT_NO_ATEXIT | OPENSSL_INIT_NO_LOAD_CONFIG;
#ifdef OPENSSL_INIT_ENGINE_ALL_BUILTIN
    flags |= OPENSSL_INIT_ENGINE_ALL_BUILTIN;
#endif
    if (OPENSSL_init_ssl(flags, NULL) != 1) {
      initialization_failed = true;
      unlock();
      return 1;
    }
    unlock();
    return 0;
  } else if (original_read != read) {
    unlock();
    return -1;
  }
  references++;
  unlock();
  return 0;
}

static void cleanup_thread(void) {
  if (current_process()) OPENSSL_thread_stop();
}

static int release(void) {
  if (!current_process()) return -1;
  lock();
  if (references == 0) { unlock(); return -1; }
  if (references > 1) {
    OPENSSL_thread_stop();
    references--;
  } else {
    // No other admitted Library, request thread or private resolver worker
    // remains. This image cannot be reinitialized after OPENSSL_cleanup; a
    // fresh load must really unload/reload it, rather than reset private flags.
    if (!stopped) {
      OPENSSL_thread_stop();
      OPENSSL_cleanup();
      stopped = true;
    }
    original_read = NULL;
    references = 0;
  }
  unlock();
  return 0;
}

// curl's selected export rule keeps curl_* symbols. This deliberately named
// private extension exposes only same-image cleanup functions, never a TLS
// object or an execution/permission handle to the caller.
__attribute__((visibility("default")))
const actql_http_component_tls_api *curl_actql_native_tls_api_v4(void) {
  static const actql_http_component_tls_api api = {
    4, sizeof(actql_http_component_tls_api), acquire, cleanup_thread, release
  };
  return &api;
}

// Called by OpenSSL during the current connection's handshake. Keep the
// original chain verification and add the adopted leaf certificate pin.
static int verify_peer_pin(X509_STORE_CTX *store, void *expected) {
  if (X509_verify_cert(store) != 1) return 0;
  X509 *leaf = X509_STORE_CTX_get0_cert(store);
  unsigned char digest[EVP_MAX_MD_SIZE];
  unsigned int length = 0;
  if (!leaf || X509_digest(leaf, EVP_sha256(), digest, &length) != 1 ||
      length != 32 || CRYPTO_memcmp(digest, expected, 32) != 0) {
    X509_STORE_CTX_set_error(store, X509_V_ERR_APPLICATION_VERIFICATION);
    return 0;
  }
  return 1;
}

// This callback and the SSL_CTX both belong to this component's OpenSSL.
// libcurl retains hostname verification before any HTTP request is sent.
__attribute__((visibility("default")))
int curl_actql_native_configure_peer_pin_v1(void *easy, void *context, void *expected) {
  (void)easy;
  SSL_CTX *tls = context;
  SSL_CTX_set_verify(tls, SSL_VERIFY_PEER, NULL);
  SSL_CTX_set_cert_verify_callback(tls, verify_peer_pin, expected);
  return 0; // CURLE_OK
}
