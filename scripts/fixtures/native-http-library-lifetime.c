/* Actual existing Owner + loader reference tests. The dynamic test module
 * performs no HTTP/TLS/resolver work; no case is whole Host stop evidence. */
#ifdef ACTQL_HTTP_SCOPED_LIFETIME_TEST
#define ACTQL_NATIVE_COMMAND_STANDARD_MEMORY
#endif
#include "../../src/platform_native/http_client/http_client_stub.c"
#ifdef ACTQL_HTTP_SCOPED_LIFETIME_TEST
#include "../../src/platform_native/host_bootstrap/bootstrap_stub.c"
#endif
#include <assert.h>
#include <stdio.h>
#include <sys/wait.h>
#include <pthread.h>
_Noreturn void moonbit_panic(void) { abort(); }
static moonbit_bytes_t bytes(const char *text) {
  size_t n = strlen(text); moonbit_bytes_t b = moonbit_make_bytes_raw((int32_t)n); memcpy(b, text, n); return b;
}
static actql_native_http_client *child(actql_native_http_library *library) {
  moonbit_bytes_t ca = bytes("/unused/ca"), cert = bytes("/unused/cert"), key = bytes("/unused/key");
  actql_native_http_client *client = actql_native_http_create_client(library,
    ca, 10, cert, 12, key, 11, 32, 10, 20);
  moonbit_decref(ca); moonbit_decref(cert); moonbit_decref(key); return client;
}
static void during_request(void *data) {
  actql_native_http_client *client = data;
  assert(actql_native_http_library_close_checked(client->library) == -2);
  assert(actql_native_http_client_close_checked(client) != 0);
  const char *target = "https://example.invalid/overlap";
  moonbit_bytes_t url = bytes(target), body = bytes("{}");
  assert(actql_native_http_client_post_json(client, url, (int32_t)strlen(target), body, 2, NULL, 0, 0) == 3);
  moonbit_decref(url); moonbit_decref(body);
  assert(client->ca_path != NULL && !client->closed && client->holder_counted);
}
static atomic_int release_waiters;
static atomic_bool release_start;
static void *concurrent_failed_release(void *value) {
  atomic_fetch_add(&release_waiters, 1);
  while (!atomic_load(&release_start)) {}
  return (void *)(intptr_t)actql_native_http_retire_failed_library(value);
}
#ifdef ACTQL_HTTP_SCOPED_LIFETIME_TEST
extern void *actql_native_filesystem_acquire_current_root(moonbit_bytes_t, int32_t, int32_t);
extern void *actql_native_filesystem_acquisition_root(void *);
extern int32_t actql_native_filesystem_root_ready(void *);
extern int32_t actql_native_filesystem_root_read_available(void *);
extern int32_t actql_native_filesystem_root_close_dispatch(void *);
extern void *actql_native_crypto_component_load(moonbit_bytes_t, int32_t, int64_t, int32_t);
extern bool actql_native_crypto_component_ready(void *);
extern int32_t actql_native_crypto_component_close(void *);
#ifdef ACTQL_SQLITE_NATIVE_READ_CUSTODY
extern void *actql_native_sqlite_load_current_component(moonbit_bytes_t, int32_t, int32_t, int64_t);
extern int32_t actql_native_sqlite_library_close_checked(void *);
extern int32_t actql_native_sqlite_library_ready(void *);
#endif

typedef struct {
  actql_bootstrap_backing *root;
  actql_bootstrap_extent *extent[2];
  actql_bootstrap_region *loan[2];
  actql_bootstrap_view *view[2];
  actql_bootstrap_domain *domain[2];
} original_read_fixture;

static const int64_t original_read_domain_bytes = 4 * 1024 * 1024;

static original_read_fixture prepare_original_reads(void) {
  const unsigned char recipe[32] = {1};
  original_read_fixture fixture = {0};
  actql_bootstrap_backing *root = actql_bootstrap_acquire(
    3 * original_read_domain_bytes, 1, recipe);
  fixture.root = root;
  assert(actql_bootstrap_claim(root, 1, recipe) == 0);
  assert(actql_bootstrap_enter_scope(root) == 0);
  for (size_t i = 0; i < 2; ++i) {
    fixture.extent[i] = actql_bootstrap_allocate_in_process_domain(root, original_read_domain_bytes);
    fixture.loan[i] = actql_bootstrap_lend_region_in_process(
      root, fixture.extent[i], 0, original_read_domain_bytes, 1);
    fixture.view[i] = actql_bootstrap_view_region_in_process(
      root, fixture.extent[i], fixture.loan[i], 0, original_read_domain_bytes);
    fixture.domain[i] = actql_bootstrap_acquire_domain(fixture.view[i]);
    assert(actql_bootstrap_transfer_domain(fixture.domain[i]) == 0);
  }
  assert(actql_bootstrap_leave_scope(root) == 0);
  for (size_t i = 0; i < 2; ++i) {
    actql_bootstrap_domain *domain = fixture.domain[i];
    assert(Moonbit_rc_count(Moonbit_object_header(domain)) == 2);
    assert(actql_bootstrap_prepare_read_context(domain) == 0);
    assert(Moonbit_rc_count(Moonbit_object_header(domain)) == 3);
  }
  return fixture;
}

static void retire_original_reads(original_read_fixture *fixture) {
  actql_bootstrap_backing *root = fixture->root;
  for (size_t i = 0; i < 2; ++i) {
    actql_bootstrap_domain *domain = fixture->domain[i];
    assert(actql_bootstrap_close_read_context(domain) == 0);
    assert(Moonbit_rc_count(Moonbit_object_header(domain)) == 2);
    assert(actql_bootstrap_close_read_context(domain) == 0);
    assert(Moonbit_rc_count(Moonbit_object_header(domain)) == 2);
  }
  assert(actql_bootstrap_enter_scope(root) == 0);
  for (size_t i = 0; i < 2; ++i) {
    actql_bootstrap_domain *domain = fixture->domain[i];
    actql_bootstrap_view *view = fixture->view[i];
    actql_bootstrap_extent *extent = fixture->extent[i];
    actql_bootstrap_region *loan = fixture->loan[i];
    assert(actql_bootstrap_close_domain(view, domain) == 0);
    assert(Moonbit_rc_count(Moonbit_object_header(domain)) == 1);
    assert(actql_bootstrap_close_region_view(root, extent, loan, view) == 0);
    assert(actql_bootstrap_return_region(root, extent, loan) == 0);
    assert(actql_bootstrap_retire(root, extent) == 0);
    moonbit_decref(domain); moonbit_decref(view);
    moonbit_decref(loan); moonbit_decref(extent);
  }
  assert(actql_bootstrap_leave_scope(root) == 0);
  assert(actql_bootstrap_close(root) == 0);
  moonbit_decref(root);
}

static void original_file_read_custody(const char *directory) {
  original_read_fixture fixture = prepare_original_reads();
  actql_bootstrap_domain *original = fixture.domain[0];
  actql_bootstrap_domain *other = fixture.domain[1];
  assert(actql_bootstrap_enter_read_context(original) == ACTQL_OWNED_OK);
  moonbit_bytes_t path = bytes(directory);
  void *acquisition = actql_native_filesystem_acquire_current_root(
    path, (int32_t)strlen(directory), 256);
  void *file = actql_native_filesystem_acquisition_root(acquisition);
  moonbit_decref(acquisition);
  moonbit_decref(path);
  assert(actql_native_filesystem_root_ready(file));
  assert(actql_native_filesystem_root_read_available(file));

  pid_t child_process = fork();
  assert(child_process >= 0);
  if (child_process == 0) {
    assert(actql_bootstrap_enter_read_context(original) == ACTQL_OWNED_INVALID);
    assert(!actql_native_filesystem_root_read_available(file));
    assert(actql_native_filesystem_root_close_dispatch(file) == -1);
    _exit(0);
  }
  int status = 0;
  assert(waitpid(child_process, &status, 0) == child_process);
  assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
  assert(actql_native_filesystem_root_read_available(file));

  assert(actql_bootstrap_leave_read_context(original) == ACTQL_OWNED_OK);
  assert(actql_bootstrap_enter_read_context(other) == ACTQL_OWNED_OK);
  assert(!actql_native_filesystem_root_read_available(file));
  assert(actql_native_filesystem_root_close_dispatch(file) == -1);
  assert(actql_bootstrap_leave_read_context(other) == ACTQL_OWNED_OK);

  assert(actql_bootstrap_close_read_context(original) == ACTQL_OWNED_BUSY);
  int64_t snapshot[16] = {0};
  assert(actql_bootstrap_read_cleanup_snapshot(original, snapshot, 16) == ACTQL_OWNED_OK);
  assert(snapshot[0] == 2); // The bootstrap Read and its original File Root.
  assert(actql_bootstrap_enter_read_context(original) == ACTQL_OWNED_OK);
  assert(actql_native_filesystem_root_ready(file));
  assert(actql_native_filesystem_root_read_available(file));
  assert(actql_native_filesystem_root_close_dispatch(file) == 0);
  moonbit_decref(file);
  assert(actql_bootstrap_leave_read_context(original) == ACTQL_OWNED_OK);
  retire_original_reads(&fixture);
}

static void original_read_identity(const char *image) {
  original_read_fixture fixture = prepare_original_reads();
  actql_bootstrap_domain **domain = fixture.domain;
  assert(actql_bootstrap_enter_read_context(domain[0]) == 0);
  void *retained_buffer = actql_native_read_buffer_allocate(17);
  assert(retained_buffer != NULL);
  const char *last_slash = strrchr(image, '/');
  assert(last_slash && last_slash > image);
  moonbit_bytes_t path = bytes(image);
  void *root_acquisition = actql_native_filesystem_acquire_current_root(
    path, (int32_t)(last_slash - image), 256);
  void *file_root = actql_native_filesystem_acquisition_root(root_acquisition);
  assert(actql_native_filesystem_root_ready(file_root));
  moonbit_decref(root_acquisition);
  const char *crypto_image = getenv("ACTQL_TEST_NATIVE_CRYPTO_COMMAND_COMPONENT");
  const int64_t crypto_heap = 2 * 1024 * 1024;
  const int64_t allocation_overhead = (int64_t)sizeof(native_read_buffer);
  void *crypto;
  if (crypto_image) {
    moonbit_bytes_t crypto_path = bytes(crypto_image);
    int64_t before[5] = {0}, live[5] = {0};
    assert(actql_bootstrap_domain_inventory(domain[0], before, 5) == 0);
    crypto = actql_native_crypto_component_load(
      crypto_path, (int32_t)strlen(crypto_image), crypto_heap, 256);
    assert(crypto && actql_native_crypto_component_ready(crypto));
    assert(actql_bootstrap_domain_inventory(domain[0], live, 5) == 0);
    assert(live[3] == before[3] + crypto_heap + allocation_overhead);
    moonbit_decref(crypto_path);
  } else {
    crypto = actql_native_crypto_component_load(path, (int32_t)strlen(image), 4096, 256);
    assert(crypto && !actql_native_crypto_component_ready(crypto));
  }
#ifdef ACTQL_SQLITE_NATIVE_READ_CUSTODY
  const char *sqlite_image = getenv("ACTQL_TEST_NATIVE_SQLITE_COMMAND_COMPONENT");
  const int64_t heap_bytes = 64 * 1024;
  int64_t sqlite_before[5] = {0}, sqlite_live[5] = {0};
  assert(actql_bootstrap_domain_inventory(domain[0], sqlite_before, 5) == 0);
  void *sqlite;
  if (sqlite_image) {
    moonbit_bytes_t sqlite_path = bytes(sqlite_image);
    int32_t length = (int32_t)strlen(sqlite_image);
    void *refused = actql_native_sqlite_load_current_component(sqlite_path, length, 256, original_read_domain_bytes);
    assert(refused && !actql_native_sqlite_library_ready(refused));
    assert(actql_native_sqlite_library_close_checked(refused));
    moonbit_decref(refused);
    sqlite = actql_native_sqlite_load_current_component(sqlite_path, length, 256, heap_bytes);
    assert(sqlite && actql_native_sqlite_library_ready(sqlite));
    moonbit_decref(sqlite_path);
    assert(actql_bootstrap_domain_inventory(domain[0], sqlite_live, 5) == 0);
    assert(sqlite_live[3] == sqlite_before[3] + heap_bytes + allocation_overhead);
  } else {
    // The HTTP image has no SQLite bind. This failed loader reference still
    // belongs to the Read that attempted it and needs explicit retirement.
    sqlite = actql_native_sqlite_load_current_component(path, (int32_t)strlen(image), 256, 4096);
    assert(sqlite && !actql_native_sqlite_library_ready(sqlite));
  }
#endif
  actql_native_http_library *library = actql_native_http_load_library_with_custody(path, (int32_t)strlen(image), 256, NULL);
  assert(actql_native_http_library_ready(library));
  actql_native_http_client *client = child(library);
  assert(actql_native_http_client_ready(client));
  assert(actql_bootstrap_leave_read_context(domain[0]) == 0);
  assert(actql_bootstrap_enter_read_context(domain[1]) == 0);
  assert(actql_native_filesystem_root_close_dispatch(file_root) == -1);
  assert(!actql_native_crypto_component_ready(crypto));
  assert(actql_native_crypto_component_close(crypto) == 2);
#ifdef ACTQL_SQLITE_NATIVE_READ_CUSTODY
  assert(!actql_native_sqlite_library_ready(sqlite));
  assert(!actql_native_sqlite_library_close_checked(sqlite));
#endif
  assert(actql_native_filesystem_root_ready(file_root));
  assert(!actql_native_http_library_ready(library));
  const char *target = "https://example.invalid/fixture";
  moonbit_bytes_t url = bytes(target), body = bytes("{}");
  assert(actql_native_http_client_post_json(client, url, (int32_t)strlen(target), body, 2, NULL, 0, 0) == 3);
  assert(actql_native_http_client_stop_bearer_post(client) == -1);
  assert(actql_bootstrap_leave_read_context(domain[1]) == 0);
  assert(actql_bootstrap_enter_read_context(domain[0]) == 0);
  assert(actql_native_http_library_ready(library));
  assert(actql_native_http_client_post_json(client, url, (int32_t)strlen(target), body, 2, NULL, 0, 0) == 0);
  moonbit_decref(url); moonbit_decref(body);
  assert(actql_native_http_client_close_checked(client) == 0);
  assert(actql_bootstrap_leave_read_context(domain[0]) == 0);
  assert(actql_native_http_library_close_checked(library) == -3);
  assert(actql_bootstrap_close_read_context(domain[0]) == ACTQL_OWNED_BUSY);
  assert(Moonbit_rc_count(Moonbit_object_header(domain[0])) == 3);
  int64_t snapshot[16] = {0};
  assert(actql_bootstrap_read_cleanup_snapshot(domain[0], snapshot, 16) == 0);
#ifdef ACTQL_SQLITE_NATIVE_READ_CUSTODY
  assert(snapshot[0] == 5); // Bootstrap Read, File Root, and three component references.
#else
  assert(snapshot[0] == 4); // Bootstrap Read, File Root, HTTP Library, and Crypto component.
#endif
  // Reenter the same original for cleanup. The pending close must retain the
  // old Library while refusing to acquire a replacement loader reference.
  assert(actql_bootstrap_enter_read_context(domain[0]) == 0);
  actql_native_http_library *replacement = actql_native_http_load_library_with_custody(
    path, (int32_t)strlen(image), 256, NULL);
  assert(!actql_native_http_library_ready(replacement) && !replacement->dynamic_library);
  assert(actql_native_http_retire_failed_library(replacement) == 0);
  moonbit_decref(replacement); moonbit_decref(path);
  assert(actql_bootstrap_leave_read_context(domain[0]) == 0);
  assert(actql_native_http_library_close_checked(library) == 0);
  memset(snapshot, 0, sizeof(snapshot));
  assert(actql_bootstrap_read_cleanup_snapshot(domain[0], snapshot, 16) == 0);
#ifdef ACTQL_SQLITE_NATIVE_READ_CUSTODY
  assert(snapshot[0] == 4);
#else
  assert(snapshot[0] == 3);
#endif
  assert(actql_bootstrap_close_read_context(domain[0]) == ACTQL_OWNED_BUSY);
  assert(actql_bootstrap_enter_read_context(domain[0]) == 0);
  int64_t crypto_close_before[5] = {0}, crypto_close_after[5] = {0};
  assert(actql_bootstrap_domain_inventory(domain[0], crypto_close_before, 5) == 0);
  assert(actql_native_crypto_component_close(crypto) == 0);
  assert(actql_native_crypto_component_close(crypto) == 0);
  if (crypto_image) {
    assert(actql_bootstrap_domain_inventory(domain[0], crypto_close_after, 5) == 0);
    assert(crypto_close_before[3] - crypto_close_after[3] == crypto_heap + allocation_overhead);
  }
  moonbit_decref(crypto);
#ifdef ACTQL_SQLITE_NATIVE_READ_CUSTODY
  int64_t sqlite_close_before[5] = {0}, sqlite_close_after[5] = {0};
  assert(actql_bootstrap_domain_inventory(domain[0], sqlite_close_before, 5) == 0);
  assert(actql_native_sqlite_library_close_checked(sqlite));
  assert(actql_native_sqlite_library_close_checked(sqlite));
  if (sqlite_image) {
    assert(actql_bootstrap_domain_inventory(domain[0], sqlite_close_after, 5) == 0);
    assert(sqlite_close_before[3] - sqlite_close_after[3] == heap_bytes + allocation_overhead);
  }
  moonbit_decref(sqlite);
#endif
  assert(actql_native_filesystem_root_close_dispatch(file_root) == 0);
  moonbit_decref(file_root);
  assert(actql_bootstrap_leave_read_context(domain[0]) == 0);
  memset(snapshot, 0, sizeof(snapshot));
  assert(actql_bootstrap_read_cleanup_snapshot(domain[0], snapshot, 16) == 0);
  assert(snapshot[0] == 1);
  assert(snapshot[2] == 1 && snapshot[3] == 1);
  assert(actql_bootstrap_close_read_context(domain[0]) == ACTQL_OWNED_BUSY);
  actql_native_read_buffer_free(retained_buffer);
  moonbit_decref(client); moonbit_decref(library);
  retire_original_reads(&fixture);
}
#endif

int main(int argc, char **argv) {
  assert(argc == 3);
#ifdef ACTQL_HTTP_SCOPED_LIFETIME_TEST
  if (!strcmp(argv[2], "file-original-read")) {
    original_file_read_custody(argv[1]);
    puts("PASS file-original-read");
    return 0;
  }
  if (!strcmp(argv[2], "scoped-original-read")) {
    original_read_identity(argv[1]);
    puts("PASS scoped-original-read");
    return 0;
  }
#endif
  void *observer = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL); assert(observer);
  int (*initialized)(void) = dlsym(observer, "fixture_initialized");
  int (*cleaned)(void) = dlsym(observer, "fixture_cleaned");
  void (*callback)(void (*)(void *), void *) = dlsym(observer, "fixture_callback");
  assert(initialized && cleaned && callback);
  moonbit_bytes_t path = bytes(argv[1]);
  actql_native_http_library *library = actql_native_http_load_library_with_custody(path, (int32_t)strlen(argv[1]), 256, NULL);
  moonbit_decref(path);
  if (!strcmp(argv[2], "foreign-failed-finalizer")) {
    assert(!actql_native_http_library_ready(library));
    assert(library->load_failed && !library->init_attempted && library->dynamic_library);
    pid_t forked = fork(); assert(forked >= 0);
    if (forked == 0) {
      void *original = library->dynamic_library;
      actql_native_http_library_finalize(library);
      assert(library->dynamic_library == original && !library->load_close_unknown);
      assert(initialized() == 0 && cleaned() == 0);
      _exit(0);
    }
    int status = 0; assert(waitpid(forked, &status, 0) == forked);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    assert(library->dynamic_library && !library->load_close_unknown);
    assert(actql_native_http_retire_failed_library(library) == 0);
    moonbit_decref(library); assert(dlclose(observer) == 0);
    puts("PASS foreign-failed-finalizer; no caller or Runtime ACK");
    return 0;
  }
  if (!strcmp(argv[2], "concurrent-failed-load")) {
    assert(!actql_native_http_library_ready(library));
    assert(library->load_failed && !library->init_attempted && library->dynamic_library);
    atomic_init(&release_waiters, 0); atomic_init(&release_start, false);
    pthread_t first, second;
    assert(pthread_create(&first, NULL, concurrent_failed_release, library) == 0);
    assert(pthread_create(&second, NULL, concurrent_failed_release, library) == 0);
    while (atomic_load(&release_waiters) != 2) {}
    atomic_store(&release_start, true);
    void *a, *b; assert(pthread_join(first, &a) == 0); assert(pthread_join(second, &b) == 0);
    assert((intptr_t)a == 0 && (intptr_t)b == 0);
    assert(library->dynamic_library == NULL && !library->load_close_unknown);
    assert(initialized() == 0 && cleaned() == 0);
    assert(actql_native_http_retire_failed_library(library) == 0);
    moonbit_decref(library); assert(dlclose(observer) == 0);
    puts("PASS concurrent-failed-load; same original release, no init or Runtime ACK");
    return 0;
  }
  assert(actql_native_http_library_ready(library)); assert(initialized() == 1);
  if (!strcmp(argv[2], "no-ssl")) {
    assert(!library->tls_owned && !library->tls_backend_pending);
    assert(actql_native_http_library_close_checked(library) == 0);
    assert(cleaned() == 1 && library->released && !library->dynamic_library);
    assert(actql_native_http_library_close_checked(library) == 0 && cleaned() == 1);
  } else if (!strcmp(argv[2], "ssl-pending") || !strcmp(argv[2], "unknown-pending")) {
    assert(!library->tls_owned && library->tls_backend_pending);
    void *original = library->dynamic_library;
    assert(actql_native_http_library_close_checked(library) == -3);
    int expected_cleanup = !strcmp(argv[2], "ssl-pending") ? 1 : 0;
    assert(cleaned() == expected_cleanup && library->init_owned == !expected_cleanup);
    assert(!library->released && library->dynamic_library == original);
    assert(actql_native_http_library_close_checked(library) == -3 && cleaned() == expected_cleanup);
    assert(library->dynamic_library == original);
  } else if (!strcmp(argv[2], "tls-ack-retry")) {
    int (*attempts)(void) = dlsym(observer, "fixture_tls_release_attempts");
    assert(attempts && attempts() == 0);
    assert(library->tls_owned && library->tls_backend_pending);
    void *image = library->dynamic_library;
    const actql_http_component_tls_api *original_tls = library->tls_api;
    assert(actql_native_http_library_close_checked(library) == -3);
    assert(cleaned() == 1 && attempts() == 1);
    assert(library->tls_owned && library->tls_backend_pending && !library->released);
    assert(library->dynamic_library == image && library->tls_api == original_tls);
    assert(actql_native_http_library_close_checked(library) == 0);
    assert(cleaned() == 1 && attempts() == 2);
    assert(!library->tls_owned && !library->tls_backend_pending && library->released);
    assert(!library->dynamic_library);
    assert(actql_native_http_library_close_checked(library) == 0 && attempts() == 2);
  } else if (!strcmp(argv[2], "ready-child")) {
    actql_native_http_client *client = child(library); assert(actql_native_http_client_ready(client));
    assert(actql_native_http_test_live_children(library) == 1);
    assert(actql_native_http_library_close_checked(library) == -2);
    assert(cleaned() == 0 && !actql_native_http_library_ready(library));
    assert(actql_native_http_client_close_checked(client) == 0);
    assert(actql_native_http_client_close_checked(client) == 0);
    assert(actql_native_http_test_live_children(library) == 0);
    assert(actql_native_http_library_close_checked(library) == 0 && cleaned() == 1);
    assert(actql_native_http_library_close_checked(library) == 0 && cleaned() == 1);
    moonbit_decref(client);
  } else if (!strcmp(argv[2], "failed-child")) {
    actql_native_http_test_fail_constructor_path(library, 2);
    actql_native_http_client *client = child(library); assert(!actql_native_http_client_ready(client));
    assert(client->constructor_failed && actql_native_http_test_live_children(library) == 1);
    assert(actql_native_http_library_close_checked(library) == -2);
    actql_native_http_test_fail_constructor_retirement(client, 1, 1);
    assert(actql_native_http_retire_failed_client(library, client) == -1);
    assert(actql_native_http_test_live_children(library) == 1 && client->ca_path != NULL);
    assert(actql_native_http_retire_failed_client(library, client) == -2);
    assert(actql_native_http_test_live_children(library) == 1 && client->ca_path == NULL);
    assert(actql_native_http_library_close_checked(library) == -2);
    assert(actql_native_http_retire_failed_client(library, client) == 0);
    assert(actql_native_http_retire_failed_client(library, client) == 0);
    assert(actql_native_http_test_live_children(library) == 0);
    assert(actql_native_http_library_close_checked(library) == 0 && cleaned() == 1);
    moonbit_decref(client);
  } else if (!strcmp(argv[2], "inflight")) {
    actql_native_http_client *client = child(library); assert(actql_native_http_client_ready(client));
    callback(during_request, client);
    moonbit_bytes_t url = bytes("https://example.invalid/fixture"), body = bytes("{}");
    assert(actql_native_http_client_post_json(client, url, (int32_t)strlen("https://example.invalid/fixture"), body, 2, NULL, 0, 0) == 2);
    moonbit_decref(url); moonbit_decref(body);
    assert(actql_native_http_client_close_checked(client) == 0);
    assert(actql_native_http_test_live_children(library) == 0);
    void *original_module = library->dynamic_library;
    assert(actql_native_http_library_close_checked(library) == -3);
    assert(cleaned() == 1 && !library->init_owned);
    assert(library->dynamic_library == original_module && !library->released);
    assert(!actql_native_http_library_ready(library));
    assert(actql_native_http_library_close_checked(library) == -3 && cleaned() == 1);
    assert(library->dynamic_library == original_module && !library->released);
    moonbit_decref(client);
  } else if (!strcmp(argv[2], "foreign-process")) {
    actql_native_http_client *client = child(library); assert(actql_native_http_client_ready(client));
    pid_t forked = fork(); assert(forked >= 0);
    if (forked == 0) {
      assert(actql_native_http_library_close_checked(library) != 0);
      assert(actql_native_http_client_close_checked(client) != 0);
      assert(!actql_native_http_client_close(client));
      _exit(0);
    }
    int status = 0; assert(waitpid(forked, &status, 0) == forked);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    assert(actql_native_http_test_live_children(library) == 1 && cleaned() == 0);
    assert(actql_native_http_client_close_checked(client) == 0);
    assert(actql_native_http_library_close_checked(library) == 0 && cleaned() == 1);
    moonbit_decref(client);
  } else if (!strcmp(argv[2], "lost-release")) {
    assert(actql_native_http_test_lose_ready_library_close(library) == 0);
    assert(cleaned() == 1 && !actql_native_http_library_ready(library));
    assert(actql_native_http_library_close_checked(library) == -3);
    assert(actql_native_http_library_close_checked(library) == -3 && cleaned() == 1);
  } else abort();
  moonbit_decref(library);
  assert(dlclose(observer) == 0);
  printf("PASS %s; owned references only, no Runtime/physical-stop ACK\n", argv[2]);
}
