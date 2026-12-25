///|
test "async HTTP Original stores one claim and accepts only its own bounded receipt" {
  let (database, cleanup) = open_test_backend_journal("async-query-original")
  defer cleanup()
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 2).unwrap()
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
  let record = (key, prior, event) => {
    journal.transaction_with_reads(
      () => {
        retain_original_http_async_query(
          journal, operations, "run-definition", key, prior, event,
        )
      },
      reads=Some(operations.reads),
    )
  }
  let original = record("original-read", None, BeforeSend(request)).unwrap()
  let same = database.read(HTTP_ASYNC_QUERY_ORIGINALS, "original-read").unwrap()
  assert_true(same.body == original.1)
  assert_false(@utf8.decode_lossy(same.body).contains("private query text"))
  let changed = { ..request, path: "/query?request=replacement", }
  assert_true(record("original-read", None, BeforeSend(changed)) is Err(_))
  assert_true(
    record(
      "foreign-read",
      Some(original),
      Accepted("foreign handle", "foreign receipt"),
    )
    is Err(_),
  )
  let accepted = record(
    "original-read",
    Some(original),
    Accepted("original handle", "original receipt"),
  ).unwrap()
  assert_true(accepted.0 > original.0)
  assert_true(@utf8.decode_lossy(accepted.1).contains("original handle"))
  assert_true(
    record("original-read", Some(original), Refused(429, "old")) is Err(_),
  )
  assert_true(record("original-read", None, BeforeSend(request)) is Err(_))
  let before = database
    .read(HTTP_ASYNC_QUERY_ORIGINALS, "original-read")
    .unwrap()
  assert_true(before.body == accepted.1)
  let other = record("other-read", None, BeforeSend(request)).unwrap()
  ignore(record("other-read", Some(other), Refused(429, "refusal")).unwrap())
  assert_true(record("third-read", None, BeforeSend(request)) is Err(_))
  assert_eq(
    database.capacity_usage(HTTP_ASYNC_QUERY_ORIGINALS).unwrap().reserved_objects,
    2L,
  )
}
