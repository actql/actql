///|
#cfg(target="js")
async test "closing a Source during credential resolution holds the original read and prevents the send" {
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
    1,
    3,
  ).unwrap()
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
  let before = @resources.ledger_usage(ledger)
  let credential : @http.OAuthRefresh[String, Unit] = @http.OAuthRefresh::new()
  let entered = @async.Cond()
  let release = @async.Cond()
  let resolutions = Ref(0)
  let returned = Ref(false)
  let finished = Ref(false)
  let sent : Array[String] = []
  let exchange : InstalledHttpSourceExchange[String] = async fn(
    request,
    _,
    enter,
    _,
  ) noraise {
    let token = credential.resolve(30000.0, () => Ok(0.0), async fn() noraise {
      resolutions.val += 1
      entered.broadcast()
      release.wait()
      Ok("fixture-token")
    })
    returned.val = true
    guard token is Ok("fixture-token") else { return Err("credential failure") }
    guard enter() else { return Err("send refused") }
    sent.push(request.path)
    Err("unexpected send")
  }
  @async.with_task_group(group => {
    let capture = group.spawn(() => {
      defer {
        finished.val = true
        entered.broadcast()
      }
      capture_installed_http_source(
        OriginalWholeRead(read, original, acquisition, source),
        ledger,
        "pending-source-credential",
        {
          page: { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
          max_rows: 3,
          max_pages: 1,
          max_responses: 1,
          transfer_bytes: 128L,
          execution_bytes: 2048L,
        },
        Pages({
          request: (_, _) => {
            Ok(Some({ operation: "read", path: "/read", body: b"", }))
          },
          retire: None,
          response_capacity: None,
          quota_refusal: None,
          consume: (_, _, _) => Err("unexpected decode"),
        }),
        request => {
          Some({
            operation: request.operation,
            path: request.path,
            verb: Get,
            body: request.body,
            headers: [],
            response_headers: [],
            max_request_bytes: 0,
            max_response_bytes: 128,
          })
        },
        exchange,
        () => returned.val,
        // The Account stays current. Closing the original read must fence entry.
        () => true,
        _ => Err("unexpected retry"),
        () => true,
      )
    })
    while resolutions.val == 0 && !finished.val {
      entered.wait()
    }
    defer release.broadcast()
    assert_eq(resolutions.val, 1)
    let held = read.run.unwrap()
    let pending = @resources.ledger_usage(ledger)
    assert_true(
      retire_installed_source_read(read)
      is Err(Acquisition(Evidence(UnverifiedTransport))),
    )
    assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
    assert_true(read.run is Some(same) && physical_equal(same, held))
    assert_true(pending.live_reservations > 0)
    assert_eq(
      @resources.ledger_usage(ledger).live_reservations,
      pending.live_reservations,
    )
    assert_false(finished.val)
    assert_false(returned.val)
    assert_eq(sent, [])
    release.broadcast()
    assert_true(capture.wait() is Err(Exchange("send refused")))
    assert_true(returned.val)
    assert_true(read.run is Some(same) && physical_equal(same, held))
    assert_true(@row_source_host.capture_row_run(held) is Err(InvalidState))
    assert_eq(resolutions.val, 1)
    assert_eq(sent, [])
  })
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_false(@resources.ledger_usage_has_pending_resources(after))
}
