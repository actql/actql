///|
test "blocking bearer transport distinguishes the original keyed deadline from TLS failures" {
  let library = load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY").unwrap(),
  ).unwrap()
  let ca = @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA").unwrap()
  let cert = @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT").unwrap()
  let key = @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY").unwrap()
  let origin = @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL").unwrap()
  let long = library.create_client(ca, cert, key, 64L, 500, 5000).unwrap()
  let short = library.create_client(ca, cert, key, 64L, 500, 750).unwrap()
  let request = fn(client : Client, name, milliseconds) {
    client.request_with_bearer(
      Get,
      origin + "/blocking-keyed-deadline/" + name,
      [],
      b"",
      AcquiredHeaderValue(b"native-secret"),
      @env.now().reinterpret_as_int64() + milliseconds,
      keyed_deadline=true,
    )
  }
  assert_true(request(long, "expired", -1L) is Err(DeadlineExpired))
  assert_true(request(long, "keyed", 600L) is Err(KeyedRequestDeadline))
  assert_true(request(short, "ordinary", 4000L) is Err(Transport(_)))
  assert_true(request(long, "peer", 3500L) is Err(Transport(_)))
  assert_eq(request(long, "complete", 3500L).unwrap().body, b"complete")
  short.close_checked().unwrap()
  long.close_checked().unwrap()
  require_constructor_library_retirement(
    library,
    retirement_fixture_has_tls_cleanup(library),
  )
}
