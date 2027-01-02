///|
#cfg(target="js")
async test "installed HTTP Source refuses a continuation after authority loss or page exhaustion" {
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    1,
    3,
  ).unwrap()
  for
    (revoke_on_cursor, page_limit, has_continuation) in [
      (false, 1, false),
      (false, 2, true),
      (true, 2, true),
      (false, 1, true),
    ] {
    let plan = effect_operation_source_plan_fixture(
      whole_inputs=true,
      provider=Some(provider),
    )
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (declaration, _) = plan.whole_sources[0].unwrap()
    let (read, original, acquisition, source) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    ).unwrap()
    let current = Ref(true)
    let transport_returned = Ref(false)
    let requests : Array[(String?, Int64)] = []
    let sent : Array[String] = []
    let receipts : Array[String] = []
    let body = b"page"
    let before = @resources.ledger_usage(ledger)
    let result = capture_installed_http_source(
      OriginalWholeRead(read, original, acquisition, source),
      ledger,
      "admit-original-continuation",
      {
        page: { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
        max_rows: 3,
        max_pages: page_limit,
        max_responses: 2,
        transfer_bytes: 256L,
        execution_bytes: 2048L,
      },
      Pages({
        request: (cursor, remaining) => {
          requests.push((cursor, remaining))
          let path = match cursor {
            None => "/read"
            Some("second") => {
              // The continuation exists only after the first page's rows
              // entered the original RowRun. Revoke before physical entry.
              current.val = !revoke_on_cursor
              "/read?cursor=second"
            }
            _ => return Err("unexpected cursor")
          }
          Ok(Some({ operation: "read", path, body: b"", }))
        },
        retire: None,
        quota_refusal: None,
        response_capacity: None,
        consume: (request, reply, _) => {
          let (key, position) = match request.path {
            "/read" =>
              ("first", if has_continuation { Cursor("second") } else { Done })
            "/read?cursor=second" => ("second", Done)
            _ => return Err("unexpected response path")
          }
          guard reply.receipt.use_cid == key && reply.body() == body else {
            return Err("foreign response receipt")
          }
          receipts.push(key)
          Ok(
            installed_http_source_consumed(
              Rows({
                rows_wire: "[{\"id\":\{receipts.length()}}]",
                row_count: 1,
                row_keys: Some([key]),
                position,
              }),
            ),
          )
        },
      }),
      request => {
        Some({
          operation: request.operation,
          verb: Get,
          path: request.path,
          headers: [],
          response_headers: [],
          body: request.body,
          max_request_bytes: 0,
          max_response_bytes: 128,
        })
      },
      (request, ordinal, enter, charge) => {
        guard enter() else { return Err("physical use refused") }
        sent.push(request.path)
        guard charge(body) is Ok(used) else {
          return Err("response charge refused")
        }
        let key = if ordinal == 0 { "first" } else { "second" }
        if ordinal == 1 || !has_continuation {
          transport_returned.val = true
        }
        Ok(
          (
            {
              response: {
                response: { accepted: true, status: 200, headers: [], body, },
                use_cid: key,
              },
              retry_after: None,
              observed_at_ms: 1L,
              authorised_until_ms: 99L,
            },
            used,
          ),
        )
      },
      () => transport_returned.val,
      () => current.val,
      _ => Err("unexpected retry"),
      () => true,
    )

    if page_limit == 1 && has_continuation {
      assert_true(result is Err(PageLimit))
    }
    if page_limit == 1 {
      assert_eq(requests, [(None, 3L)])
    } else {
      assert_eq(requests, [(None, 3L), (Some("second"), 2L)])
      if revoke_on_cursor {
        assert_true(result is Err(Exchange("physical use refused")))
        assert_false(current.val)
      }
    }
    if revoke_on_cursor || (page_limit == 1 && has_continuation) {
      assert_eq(sent, ["/read"])
      assert_eq(receipts, ["first"])
      let held = read.run.unwrap()
      assert_true(@row_source_host.capture_row_run(held) is Err(InvalidState))
      assert_true(retire_installed_source_read(read) is Err(_))
      assert_true(read.run is Some(same) && physical_equal(same, held))
    } else {
      if has_continuation {
        assert_eq(sent, ["/read", "/read?cursor=second"])
        assert_eq(receipts, ["first", "second"])
      } else {
        assert_eq(sent, ["/read"])
        assert_eq(receipts, ["first"])
      }
      guard result is Ok(captured) else {
        fail("The original permitted continuation did not complete")
      }
      let rows = @row_source_host.row_capture_original_read(captured).unwrap()
      assert_eq(
        @execution.supplied_relation_read_row_count(rows),
        if has_continuation {
          2
        } else {
          1
        },
      )
    }
    transport_returned.val = true
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.live_reservations, 0)
    assert_eq(after.attempts, before.attempts + 1)
    assert_eq(
      after.transferred_bytes - before.transferred_bytes,
      sent.length().to_int64() * body.length().to_int64(),
    )
  }
}

///|
#cfg(target="js")
async test "HTTP and File refuse the completed rows after original authority is lost" {
  let page : @row_source_host.RowPageLimits = {
    max_bytes: 128,
    max_nodes: 1000,
    max_depth: 20,
    max_rows: 3,
  }
  let body = b"[{\"id\":1}]"
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    1,
    3,
  ).unwrap()
  let final_reservations = []
  for http in [true, false] {
    let plan = effect_operation_source_plan_fixture(
      whole_inputs=true,
      provider=Some(provider),
    )
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (declaration, _) = plan.whole_sources[0].unwrap()
    let (read, original, acquisition, source) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    ).unwrap()
    let selected = OriginalWholeRead(read, original, acquisition, source)
    let sent = Ref(0)
    let returned = Ref(false)
    let checks_since_yield = Ref(0)
    let tracking = Ref(false)
    let refused_at_delivery = Ref(0)
    let yield_turn : async () -> Bool noraise = () => {
      tracking.val = true
      checks_since_yield.val = 0
      true
    }
    // This single ordinary page cannot yield during provider pagination.
    // Once the residual first yields, every incomplete advance yields before
    // the next current check. Only the final advance reaches a second check
    // without a yield. Revoke the same authority at that exact boundary.
    let current = () => {
      if !tracking.val {
        return true
      }
      checks_since_yield.val += 1
      if checks_since_yield.val == 1 {
        return true
      }
      refused_at_delivery.val += 1
      false
    }
    let before = @resources.ledger_usage(ledger)
    if http {
      let result = capture_installed_http_source(
        selected,
        ledger,
        "completed-http-current",
        {
          page,
          max_rows: 3,
          max_pages: 1,
          max_responses: 1,
          transfer_bytes: body.length().to_int64(),
          execution_bytes: 2048L,
        },
        Pages({
          request: (_, _) => {
            Ok(Some({ operation: "read", path: "/source", body: b"", }))
          },
          retire: None,
          quota_refusal: None,
          response_capacity: None,
          consume: (_, reply, _) => {
            guard reply.receipt.use_cid == "source" && reply.body() == body else {
              return Err("foreign HTTP receipt")
            }
            Ok(
              installed_http_source_consumed(
                Rows({
                  rows_wire: "[{\"id\":1}]",
                  row_count: 1,
                  row_keys: Some(["1"]),
                  position: Done,
                }),
              ),
            )
          },
        }),
        request => {
          Some({
            operation: request.operation,
            verb: Get,
            path: request.path,
            headers: [],
            response_headers: [],
            body: request.body,
            max_request_bytes: 0,
            max_response_bytes: 128,
          })
        },
        (_, _, enter, charge) => {
          guard enter() else { return Err("HTTP denied") }
          sent.val += 1
          guard charge(body) is Ok(ticket) else {
            return Err("HTTP bytes uncharged")
          }
          returned.val = true
          Ok(
            (
              {
                response: {
                  response: { accepted: true, status: 200, headers: [], body, },
                  use_cid: "source",
                },
                retry_after: None,
                observed_at_ms: 1L,
                authorised_until_ms: 20L,
              },
              ticket,
            ),
          )
        },
        () => returned.val,
        current,
        _ => Err("HTTP retried"),
        yield_turn,
      )
      assert_true(result is Err(SourceNotCurrent))
    } else {
      let run = start_installed_original_source_rows(
        selected,
        ledger,
        "completed-file-current",
        _ => returned.val,
        body.length().to_int64(),
        2048L,
        response_capacity=false,
      ).unwrap()
      @row_source_host.begin_row_run_with_page_limits(run, page, 3).unwrap()
      let borrow = borrow_installed_original_source_rows(selected, run).unwrap()
      @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
        returned.val
      }).unwrap()
      let response = @row_source_host.new_file_row_response(
        borrow,
        body.length(),
      )
      @row_source_host.begin_file_row_response(response).unwrap()
      sent.val += 1
      returned.val = true
      let ticket = @row_source_host.accept_file_row_response(response, body).unwrap()
      assert_eq(
        @row_source_host.accept_charged_row_run_page(run, ticket, body).unwrap(),
        1,
      )
      @row_source_host.finish_row_run(run).unwrap()
      let result = capture_installed_received_rows(
        selected,
        run,
        current,
        yield_turn,
        ReturnWorkspace(borrow),
      )
      assert_true(result is Err(NotCurrent))
    }
    assert_eq(refused_at_delivery.val, 1)
    assert_eq(sent.val, 1)
    assert_true(read.capture is None)
    assert_true(returned.val)
    retire_installed_source_read(read).unwrap()
    assert_true(read.run is None)
    retire_installed_managed_run(owner).unwrap()
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.attempts, before.attempts + 1)
    assert_eq(
      after.transferred_bytes,
      before.transferred_bytes + body.length().to_int64(),
    )
    assert_eq(after.live_reservations, 0)
    assert_eq(after.holdings, 0)
    assert_eq(sent.val, 1)
    final_reservations.push(
      (after.reserved_retention_bytes, after.reserved_execution_bytes),
    )
  }
  assert_eq(final_reservations, [(0L, 0L), (0L, 0L)])
}

///|
#cfg(target="js")
async test "a refused received input drains its own rows and keeps a pending response with the original Read" {
  let rows = 257
  let limits = installed_row_input_policy(rows, 8192, 4096, 20, rows)
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    1,
    3,
  ).unwrap()
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    provider=Some(provider),
    whole_policy=Some(limits),
  )
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (declaration, _) = plan.whole_sources[0].unwrap()
  let (read, original, acquisition, source) = begin_installed_effect_managed_whole_source_read(
    owner,
    plan.prepared,
    plan.request,
    declaration,
    0,
  ).unwrap()
  let selected = OriginalWholeRead(read, original, acquisition, source)
  let body = @utf8.encode(
    "[" +
    Array::makei(rows, i => "{\"id\":" + i.to_string() + "}").join(",") +
    "]",
  )
  let before = @resources.ledger_usage(ledger)
  let run = start_installed_original_source_rows(
    selected,
    ledger,
    "refused-file",
    _ => true,
    body.length().to_int64(),
    8192L,
    response_capacity=false,
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(run, limits.page, rows).unwrap()
  let borrow = borrow_installed_original_source_rows(selected, run).unwrap()
  let returned = Ref(false)
  @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
    returned.val
  }).unwrap()
  let response = @row_source_host.new_file_row_response(borrow, body.length())
  @row_source_host.begin_file_row_response(response).unwrap()
  let ticket = @row_source_host.accept_file_row_response(response, body).unwrap()
  assert_eq(
    @row_source_host.accept_charged_row_run_page(run, ticket, body).unwrap(),
    rows,
  )
  @row_source_host.finish_row_run(run).unwrap()
  // Refuse the final handoff after validation. This is not a duplicate key.
  let result = capture_installed_received_rows(
    SourceOccurrenceMismatch,
    run,
    () => true,
    () => true,
    ReturnWorkspace(borrow),
  )
  assert_true(result is Err(Read(ForeignOriginal)))
  assert_true(@row_source_host.row_capture_cleanup_is_local(run))
  assert_true(read.capture is None)
  assert_true(
    retire_installed_source_read(read)
    is Err(Acquisition(Evidence(UnverifiedTransport))),
  )
  assert_true(read.run is Some(actual) && physical_equal(actual, run))
  assert_true(@resources.ledger_usage(ledger).live_reservations > 0)
  returned.val = true
  retire_installed_source_read(read).unwrap()
  assert_true(read.run is None)
  retire_installed_managed_run(owner).unwrap()
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.attempts, before.attempts + 1)
  assert_eq(
    after.transferred_bytes,
    before.transferred_bytes + body.length().to_int64(),
  )
  assert_eq(after.live_reservations, 0)
  assert_eq(after.holdings, 0)
  assert_eq(
    (after.reserved_retention_bytes, after.reserved_execution_bytes),
    (0L, 0L),
  )
}
