///|
async test "registered HTTP receives empty continuation pages as one original File Listing" {
  installed_http_file_listing_duration_fixture(None)
}

///|
async test "registered HTTP File Listing retains its adopted overall duration refusal" {
  installed_http_file_listing_duration_fixture(Some(15000L))
}

///|
async test "registered HTTP File Listing reports its elapsed limit before physical send" {
  installed_http_file_listing_duration_fixture(
    Some(15000L),
    pre_send_delay=16000L,
  )
}

///|
async fn installed_http_file_listing_duration_fixture(
  listing_duration_ms : Int64?,
  pre_send_delay~ : Int64 = 0L,
) -> Unit {
  let acquisition = listing_report_acquisition_fixture(listing_duration_ms~)
  let declaration = @execution.execution_capacity(7L, 9L)
  let capture_capacity = @row_source_host.row_acquisition_listing_capacity(
    acquisition, declaration,
  ).unwrap()
  let page_scratch = 4096L
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 8L,
    retained_bytes: @execution.execution_capacity_retained_bytes(
      capture_capacity,
    ),
    execution_bytes: @execution.execution_capacity_execution_bytes(
      capture_capacity,
    ) +
    page_scratch,
  }).unwrap()
  let started = @row_source_host.start_accounted_listing_row_acquisition(
    acquisition,
    declaration,
    "shared-http-listing",
    _ => true,
    ledger,
    8L,
    page_scratch,
  )
  guard started is Ok(run) else {
    fail(
      "registered HTTP listing fixture could not reserve its checked capacity",
    )
  }
  let clock = Ref(0L)
  let listing : InstalledHttpFileListingReceiver = {
    issuer: @admitted.bind_reference_issuer((_, _) => false, _ => false),
    monotonic_ms: () => clock.val,
  }
  let page : @row_source_host.RowPageLimits = {
    max_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
    max_rows: 3,
  }
  @row_source_host.begin_row_run_with_page_limits(
    run,
    page,
    3,
    reference_issuer=Some(listing.issuer),
  ).unwrap()
  let response = @row_source_host.borrow_row_run_responses(run, acquisition).unwrap()
  let stopped = Ref(false)
  @row_source_host.bind_row_run_response_borrow_cleanup(response, () => {
    stopped.val
  }).unwrap()
  let sent = []
  let codec : InstalledHttpSourceCodec[String] = {
    request: (cursor, _) => {
      Ok(
        Some({
          operation: "test:list",
          path: cursor.map_or("/files", value => "/files?pageToken=" + value),
          body: b"",
        }),
      )
    },
    retire: None,
    quota_refusal: None,
    response_capacity: None,
    consume: (request, _, _) => {
      Ok(
        installed_http_source_consumed(
          FileListing({
            items: [],
            next_token: if request.path == "/files" {
              Some("opaque%2F")
            } else {
              None
            },
          }),
        ),
      )
    },
  }
  let to_request = (request : InstalledHttpSourceRequest) => {
    Some(@http.Request::{
      operation: request.operation,
      verb: Get,
      path: request.path,
      body: request.body,
      headers: [],
      response_headers: [],
      max_request_bytes: 4096,
      max_response_bytes: 4,
    })
  }
  let exchange : InstalledHttpSourceExchange[String] = (
    request,
    ordinal,
    enter,
    meter,
  ) => {
    clock.val += pre_send_delay
    guard enter() else { return Err("physical attempt refused") }
    sent.push(request.path)
    // Each physical exchange fits its own 30 s ceiling. Their elapsed
    // times accumulate on the original File Listing.
    clock.val += 16000L
    match meter(b"body") {
      Ok(charge) =>
        Ok(
          (
            {
              response: {
                use_cid: ordinal.to_string(),
                response: {
                  accepted: true,
                  status: 200,
                  headers: [],
                  body: b"body",
                },
              },
              retry_after: None,
              observed_at_ms: clock.val,
              authorised_until_ms: 60000L,
            },
            charge,
          ),
        )
      Err(_) => Err("physical charge refused")
    }
  }
  let original = drive_installed_http_source_pages(
    response,
    Pages(codec),
    to_request,
    exchange,
    {
      page,
      max_rows: 3,
      max_pages: 3,
      max_responses: 2,
      transfer_bytes: 8L,
      execution_bytes: page_scratch,
    },
    None,
    () => true,
    _ => Ok(()),
    true,
    Some(listing),
    () => true,
  )
  if listing_duration_ms is Some(_) {
    assert_true(original is Err(Row(Source(ListingLimit(ListingDuration)))))
    if pre_send_delay == 0L {
      assert_eq(sent, ["/files"])
      assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 4L)
    } else {
      assert_true(sent.is_empty())
      assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 0L)
    }
    stopped.val = true
    @row_source_host.close_accounted_row_run(run).unwrap()
    assert_false(
      @resources.ledger_usage_has_pending_resources(
        @resources.ledger_usage(ledger),
      ),
    )
    return
  }
  assert_true(original is Ok(_))
  assert_eq(clock.val, 32000L)
  assert_eq(sent, ["/files", "/files?pageToken=opaque%2F"])
  assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 8L)
  stopped.val = true
  @row_source_host.begin_row_capture(run).unwrap()
  for _ in 0..<64 {
    if @row_source_host.advance_row_capture(run, 64).unwrap().0 {
      break
    }
  }
  let captured = @row_source_host.capture_row_run(run).unwrap()
  assert_eq(
    @query.captured_source_row_count(
      @row_source_host.row_capture_source(captured).unwrap(),
    ),
    Some(0),
  )
  @row_source_host.close_accounted_row_run(run).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 1)
  assert_eq(usage.transferred_bytes, 8L)
  assert_false(@resources.ledger_usage_has_pending_resources(usage))
}
