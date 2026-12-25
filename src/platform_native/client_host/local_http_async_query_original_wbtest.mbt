///|
test "async HTTP Original stores one claim and accepts only its own bounded receipt" {
  let (database, cleanup) = open_test_backend_journal("async-query-original")
  defer cleanup()
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 3).unwrap()
  let operations = standalone_journal_access(database)
  let request : @connector_io.Request = {
    operation: "submit",
    verb: Post,
    path: "/query?request=original",
    headers: [],
    response_headers: [],
    body: b"private query text",
    max_request_bytes: 128,
    max_response_bytes: 128,
  }
  let original_key : NativeHttpAsyncQueryKey = {
    request_scope: "original-request",
    definition: "original-run",
    invocation: "original-read",
  }
  let foreign_read = { ..original_key, invocation: "foreign-read", }
  let foreign_run = { ..original_key, definition: "foreign-run", }
  let record = (key, prior, event) => {
    journal.transaction_with_reads(
      () => {
        retain_original_http_async_query(journal, operations, key, prior, event)
      },
      reads=Some(operations.reads),
    )
  }
  let cold = key => {
    observe_original_http_async_query(
      journal,
      standalone_journal_access(database),
      key,
    )
  }
  assert_true(cold(original_key) is Ok(None))
  let original = record(original_key, None, BeforeSend(request)).unwrap()
  let same = database
    .read(HTTP_ASYNC_QUERY_ORIGINALS, original_key.storage_key())
    .unwrap()
  assert_true(same.body == original.1)
  assert_false(@utf8.decode_lossy(same.body).contains("private query text"))
  assert_true(cold(original_key) is Ok(Some(SavedSubmit)))
  assert_true(cold(foreign_read) is Ok(None))
  assert_true(cold(foreign_run) is Ok(None))
  let changed = { ..request, path: "/query?request=replacement", }
  assert_true(record(original_key, None, BeforeSend(changed)) is Err(_))
  assert_true(
    record(
      foreign_read,
      Some(original),
      Accepted("foreign handle", "foreign receipt"),
    )
    is Err(_),
  )
  let accepted = record(
    original_key,
    Some(original),
    Accepted("original handle", "original receipt"),
  ).unwrap()
  assert_true(accepted.0 > original.0)
  assert_true(@utf8.decode_lossy(accepted.1).contains("original handle"))
  assert_true(cold(original_key) is Ok(Some(SavedAcceptance)))
  assert_true(
    record(original_key, Some(original), Refused(429, "old")) is Err(_),
  )
  assert_true(record(original_key, None, BeforeSend(request)) is Err(_))
  let before = database
    .read(HTTP_ASYNC_QUERY_ORIGINALS, original_key.storage_key())
    .unwrap()
  assert_true(before.body == accepted.1)
  let other = record(foreign_read, None, BeforeSend(request)).unwrap()
  ignore(record(foreign_read, Some(other), Refused(429, "refusal")).unwrap())
  assert_true(cold(foreign_read) is Ok(Some(SavedRefusal(429))))
  ignore(record(foreign_run, None, BeforeSend(request)).unwrap())
  assert_true(cold(foreign_run) is Ok(Some(SavedSubmit)))
  assert_true(
    record({ ..foreign_run, invocation: "extra", }, None, BeforeSend(request))
    is Err(_),
  )
  assert_eq(
    database.capacity_usage(HTTP_ASYNC_QUERY_ORIGINALS).unwrap().reserved_objects,
    3L,
  )
}
