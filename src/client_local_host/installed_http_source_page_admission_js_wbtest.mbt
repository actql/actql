///|
#cfg(target="js")
async test "installed HTTP Source refuses a continuation after authority loss or page exhaustion" {
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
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
