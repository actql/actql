///|
test "Gmail driver selects original list and get occurrences" {
  let read = gmail_prepare_thread_read(
    "operator@example.com", 8192, 1024, 16, 100, 128, 128, 20, 100, 100, 1024, 8,
    100, 4096, 3, 20,
  ).unwrap()
  let list = next_thread(read, "operator@example.com", 0, 23).unwrap().unwrap()
  assert_true(gmail_thread_request_matches(read, list))
  assert_eq(@catalog.gmail_thread_request_mailbox(list), "operator@example.com")
  assert_eq(@catalog.gmail_thread_request_ordinal(list), 0)
  assert_true(@catalog.gmail_thread_request_is_list(list))
  assert_true(@catalog.gmail_thread_request_page_token(list) is None)
  assert_true(@catalog.gmail_thread_request_target_id(list) is None)
  ignore(
    @catalog.accept_gmail_thread_list(
      read, list, b"{\"threads\":[{\"id\":\"exact/+\"}]}",
    ).unwrap(),
  )
  let get = next_thread(read, "operator@example.com", 1, 23).unwrap().unwrap()
  assert_eq(@catalog.gmail_thread_request_mailbox(get), "operator@example.com")
  assert_eq(@catalog.gmail_thread_request_ordinal(get), 1)
  assert_true(!@catalog.gmail_thread_request_is_list(get))
  assert_true(@catalog.gmail_thread_request_page_token(get) is None)
  assert_eq(@catalog.gmail_thread_request_target_id(get), Some("exact/+"))
  let thread = @catalog.accept_gmail_thread(
    read, get, b"{\"id\":\"exact/+\",\"messages\":[]}",
  ).unwrap()
  assert_true(@catalog.gmail_thread_projection_matches_request(thread, get))
  assert_eq(
    @catalog.gmail_thread_rows_wire_view(
      thread,
      ["subject", "message_count"],
      1024,
      20,
      8,
    ).unwrap(),
    (
      #|[{"subject":null,"message_count":"0"}]
    ),
  )
  assert_true(next_thread(read, "operator@example.com", 2, 23).unwrap() is None)
  assert_true(@catalog.gmail_thread_read_completed(read))
  gmail_close_thread_read(read)
  assert_true(!gmail_thread_request_matches(read, get))
}
