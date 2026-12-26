///|
#cfg(target="native")
#borrow(library)
extern "C" fn transfer_fixture_has_tls_cleanup(library : @http.Library) -> Bool = "actql_native_http_test_has_tls_cleanup"

///|
#cfg(target="native")
test "a short Store destination refuses before progress and keeps its original use across restart" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) else {
    return
  }
  let library = @http.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY").unwrap(),
  ).unwrap()
  let client = library
    .create_client(
      ca,
      @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT").unwrap(),
      @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY").unwrap(),
      4096L,
      2000,
      5000,
    )
    .unwrap()
  let sqlite = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let scratch = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_root(
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT").unwrap(),
  ).unwrap()
  let path = scratch + "/store-short-destination.sqlite"
  let request = native_transfer_request([b"larger"], @transfer.TransferStore)
  let name = destination_object_name(request, 0).unwrap()
  let staging = destination_staging_name(request, "download-a", 0).unwrap()
  // Neither refusal needs a remote response.
  for use_id in ["download-a", "download-b"] {
    let journal = @journal.open_journal(sqlite, path, 1048576L, 8, 4096, 1024L).unwrap()
    let outcome = receive_durable_store_transfer(
      journal, client, root, "https://127.0.0.1:1", request, use_id, 5L, 1L,
    )
    if use_id == "download-a" {
      assert_true(outcome is Err(Durable(Physical(@sqlite.CapacityExceeded))))
    } else {
      assert_true(outcome is Err(Durable(StateCollision)))
    }
    let usage = journal.destination_capacity_usage().unwrap()
    assert_eq(usage.reserved_bytes, 0L)
    assert_eq(usage.reserved_objects, 0L)
    assert_eq(@transfer.record_revision(journal.require(request).unwrap()), 0)
    assert_true(root.inspect_generation(staging).unwrap() is None)
    assert_true(root.inspect_generation(name).unwrap() is None)
    assert_true(journal.close())
  }
  root.close().unwrap()
  client.close_checked().unwrap()
  // A system libcurl may lack the same-image TLS retirement port.
  let has_tls_cleanup = transfer_fixture_has_tls_cleanup(library)
  if has_tls_cleanup {
    library.close_checked().unwrap()
  } else {
    assert_true(library.close_checked() is Err(Transport(_)))
  }
}
