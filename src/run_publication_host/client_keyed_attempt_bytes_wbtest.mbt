///|
test "keyed request bytes are bounded per attempt and the first refusal survives cleanup" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
    lookup_total_bytes=32768,
  )
  defer cleanup() |> ignore
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  // Both sends fit the per-attempt ceiling even though their sum exceeds it.
  observe_client_keyed_request_attempt(request, 4096L, 10L).unwrap()
  observe_client_keyed_request_attempt(request, 4096L, 11L).unwrap()
  assert_eq(client_keyed_lookup_usage(lookup.left), (1L, 2L, 8192L, 0L, 0L, 1L))
  assert_true(
    observe_client_keyed_request_attempt(request, 4097L, 12L)
    is Err(LookupLimit("request_bytes_per_attempt")),
  )
  let refused = (1L, 3L, 12289L, 0L, 0L, 2L)
  assert_eq(client_keyed_lookup_usage(lookup.left), refused)
  fail_client_keyed_request_io(request)
  assert_true(
    observe_client_keyed_request_attempt(request, 1L, 13L)
    is Err(LookupLimit("request_bytes_per_attempt")),
  )
  assert_true(
    finish_client_keyed_request_io(request, 14L)
    is Err(LookupLimit("request_bytes_per_attempt")),
  )
  assert_false(request.io_complete)
  assert_true(
    finish_client_keyed_lookup_input(lookup) is Err(Assembly("incomplete")),
  )
  assert_true(cleanup())
  assert_eq(client_keyed_lookup_usage(lookup.left), refused)
  assert_true(
    lookup.left.lookup_issue is Some(LookupLimit("request_bytes_per_attempt")),
  )
}
