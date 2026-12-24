///|
#cfg(target="js")
priv enum HttpSourceStopFixture {
  BeforeReceipt
  AfterReceipt
  AfterObservation
  AfterFundedObservation
  CapacityRefused
  AfterDelayedObservation
  ExpiredObservation
  RefusedStatus
  RetryAfterStatus
  DuplicateTypedKey
}

///|
#cfg(target="js")
async test "shared HTTP Source holds its real RowRun until the original transport stops" {
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
    1,
    3,
  ).unwrap()
  for
    scenario in [
      BeforeReceipt,
      AfterReceipt,
      AfterObservation,
      AfterFundedObservation,
      CapacityRefused,
      AfterDelayedObservation,
      ExpiredObservation,
      RefusedStatus,
      RetryAfterStatus,
      DuplicateTypedKey,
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
    let can_stop = Ref(false)
    let sent = []
    let delays : Array[Int64] = []
    let decoded = Ref(0)
    let quoted = Ref(0)
    let close_requests = Ref(0)
    let before = @resources.ledger_usage(ledger)
    let captured = capture_installed_http_source(
      OriginalWholeRead(read, original, acquisition, source),
      ledger,
      "stop-original-http-source",
      {
        page: { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
        max_rows: 3,
        max_pages: 2,
        max_responses: 2,
        transfer_bytes: 1024L,
        execution_bytes: 2048L,
      },
      {
        request: (_, _) => Ok({ operation: "read", path: "/read", body: b"", }),
        response_capacity: if scenario
          is (AfterFundedObservation | CapacityRefused | RefusedStatus) {
          Some((_, response) => {
            quoted.val += 1
            guard response.body() == b"page" &&
              @resources.ledger_usage(ledger).transferred_bytes ==
              before.transferred_bytes + 4L else {
              return Err("response quote had no transfer charge")
            }
            Ok(
              if scenario is CapacityRefused {
                @execution.execution_capacity(2147483648L, 2147483648L).unwrap()
              } else {
                provider
              },
            )
          })
        } else {
          None
        },
        consume: (_, _, _) => {
          decoded.val += 1
          match scenario {
            AfterObservation | AfterFundedObservation => Ok(Observation)
            AfterDelayedObservation => Ok(ObservationAfter(12L))
            ExpiredObservation => Ok(ObservationAfter(98L))
            DuplicateTypedKey if decoded.val == 1 =>
              Ok(
                Rows({
                  rows_wire: "[{\"id\":1}]",
                  row_count: 1,
                  row_keys: ["same-key"],
                  position: Cursor("second-page"),
                }),
              )
            DuplicateTypedKey =>
              Ok(
                TypedRows({
                  columns: ["id"],
                  rows: [[]],
                  row_keys: ["same-key"],
                  position: Done,
                }),
              )
            _ => Err("unexpected disclosure")
          }
        },
      },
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
        guard enter() else { return Err("unexpected refusal before send") }
        sent.push((ordinal, request.path))
        if scenario is BeforeReceipt ||
          (ordinal > 0 && !(scenario is DuplicateTypedKey)) {
          return Err("physical failure")
        }
        let body = b"page"
        guard charge(body) is Ok(receipt) else {
          return Err("unexpected transfer refusal")
        }
        if scenario is AfterReceipt {
          current.val = false
        }
        let status = match scenario {
          RefusedStatus => 401
          RetryAfterStatus => 429
          _ => 200
        }
        Ok(
          (
            {
              response: {
                response: {
                  accepted: status == 200,
                  status,
                  headers: [],
                  body,
                },
                use_cid: "original-receipt",
              },
              retry_after: if scenario is RetryAfterStatus {
                Some({ name: "retry-after", value: "0", occurrences: 1, })
              } else {
                None
              },
              observed_at_ms: 1L,
              authorised_until_ms: 99L,
            },
            receipt,
          ),
        )
      },
      () => {
        close_requests.val += 1
        can_stop.val
      },
      () => current.val,
      delay => {
        delays.push(delay)
        Ok(())
      },
      () => true,
    )
    match captured {
      Err(Row(Physical(RetentionLimit | ExecutionLimit))) if scenario
        is CapacityRefused => ()
      Err(HttpStatus(401)) if scenario is RefusedStatus => ()
      Err(DuplicateKey) if scenario is DuplicateTypedKey => ()
      Err(SourceNotCurrent) if scenario is (AfterReceipt | ExpiredObservation) =>
        ()
      Err(Exchange("physical failure")) if !(scenario
        is (AfterReceipt | ExpiredObservation)) => ()
      Err(Exchange(issue) | Codec(issue)) => fail(issue)
      Err(Row(Physical(issue))) | Err(Read(Acquisition(Physical(issue)))) =>
        fail(@debug.to_string(issue))
      Err(Read(ForeignOriginal)) => fail("foreign Source original")
      _ => fail("unexpected Source stop")
    }
    assert_eq(
      quoted.val,
      if scenario is (AfterFundedObservation | CapacityRefused) {
        1
      } else {
        0
      },
    )
    if scenario
      is (AfterObservation
      | AfterFundedObservation
      | AfterDelayedObservation
      | RetryAfterStatus
      | DuplicateTypedKey) {
      assert_eq(sent, [(0, "/read"), (1, "/read")])
      assert_eq(
        decoded.val,
        match scenario {
          RetryAfterStatus => 0
          DuplicateTypedKey => 2
          _ => 1
        },
      )
    } else {
      assert_eq(sent, [(0, "/read")])
      assert_eq(decoded.val, if scenario is ExpiredObservation { 1 } else { 0 })
    }
    assert_eq(
      delays,
      match scenario {
        AfterDelayedObservation => [12L]
        RetryAfterStatus => [0L]
        _ => []
      },
    )
    let run = read.run.unwrap()
    let spent = @resources.ledger_usage(ledger)
    assert_eq(spent.attempts, before.attempts + 1)
    assert_eq(
      spent.transferred_bytes - before.transferred_bytes,
      match scenario {
        BeforeReceipt => 0L
        DuplicateTypedKey => 8L
        _ => 4L
      },
    )
    assert_true(retire_installed_source_read(read) is Err(_))
    assert_true(close_requests.val > 0)
    assert_true(read.run is Some(held) && physical_equal(held, run))
    assert_true(@resources.ledger_usage(ledger).live_reservations > 0)
    can_stop.val = true
    retire_installed_source_read(read).unwrap()
    assert_true(read.run is None)
    retire_installed_managed_run(owner).unwrap()
    let retired = @resources.ledger_usage(ledger)
    assert_eq(retired.live_reservations, 0)
    assert_eq(retired.attempts, spent.attempts)
    assert_eq(retired.transferred_bytes, spent.transferred_bytes)
  }
}
