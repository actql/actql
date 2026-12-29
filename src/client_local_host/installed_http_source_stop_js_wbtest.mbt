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
  ProviderQuotaOn429
  ProviderQuotaOn403
  ProviderPlain403
  DuplicateTypedKey
  DuplicateOriginalKey
  DuplicateOriginalQueryKey
  MissingJsonKeys
  MissingTypedKeys
  ExhaustedQuotaAfterChild
  ExhaustedAllowanceAfterChild
}

///|
#cfg(target="js")
async test "shared HTTP Source materializes more than one hundred thousand cells on its original RowRun" {
  let rows_per_page = 20
  let pages = 50
  let width = 102
  let rows = rows_per_page * pages
  let page : @row_source_host.RowPageLimits = {
    max_bytes: 64000,
    max_nodes: 4096,
    max_depth: 10,
    max_rows: rows_per_page,
  }
  let policy = installed_materialized_row_input_policy(page)
  let transfer_bytes = (pages * page.max_bytes).to_int64()
  let limits = {
    ..policy,
    max_rows: rows,
    wire: { ..policy.wire, max_columns: width, },
  }
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    rows_per_page,
    width,
  ).unwrap()
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    provider=Some(provider),
    source_width=width,
    whole_policy=Some(limits),
    whole_transfer_bytes=Some(transfer_bytes),
  )
  let quote = prepared_installed_effect_managed_requirements(plan)
  let policy = client_local_resource_policy()
  quote[4] = policy.retained_bytes
  quote[5] = policy.execution_bytes
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan, quote,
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
  let first_id = ordinal => 200000 + ordinal * rows_per_page
  let page_body = ordinal => {
    let entries = Array::makei(rows_per_page, index => {
      let fields = Array::makei(width, column => {
        let name = if column == 0 {
          "id"
        } else {
          "field_" + column.to_string()
        }
        "\"\{name}\":\{first_id(ordinal) + index}"
      })
      "{" + fields.join(",") + "}"
    })
    @utf8.encode("[" + entries.join(",") + "]")
  }
  let pages_seen = Ref(0)
  let response_bytes = Ref(0L)
  let before = @resources.ledger_usage(ledger)
  let captured = capture_installed_http_source(
    OriginalWholeRead(read, original, acquisition, source),
    ledger,
    "materialized-http-source",
    {
      page,
      max_rows: rows,
      max_pages: pages,
      max_responses: pages,
      transfer_bytes,
      execution_bytes: page.max_bytes.to_int64(),
    },
    Pages({
      request: (_, _) => {
        Ok(Some({ operation: "read", path: "/read", body: b"", }))
      },
      retire: None,
      quota_refusal: None,
      response_capacity: None,
      consume: (_, response, _) => {
        let wire = @utf8.decode(response.body()) catch {
          _ => return Err("invalid fixture response")
        }
        let first = first_id(pages_seen.val)
        guard response.receipt.use_cid ==
          "large-original-response-\{pages_seen.val}" &&
          response.received_bytes == response_bytes.val &&
          response.received_responses == pages_seen.val + 1 else {
          return Err(
            "reader did not lend the original receipt and charged prefix",
          )
        }
        pages_seen.val += 1
        Ok(
          installed_http_source_consumed(
            Rows({
              rows_wire: wire,
              row_count: rows_per_page,
              row_keys: Some(
                Array::makei(rows_per_page, i => (first + i).to_string()),
              ),
              position: if pages_seen.val == pages {
                Done
              } else {
                Cursor(pages_seen.val.to_string())
              },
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
        max_response_bytes: page.max_bytes,
      })
    },
    (_, ordinal, enter, charge) => {
      guard ordinal == pages_seen.val && enter() else {
        return Err("unexpected HTTP request")
      }
      let body = page_body(ordinal)
      guard charge(body) is Ok(receipt) else {
        return Err("original HTTP response was not admitted")
      }
      response_bytes.val += body.length().to_int64()
      Ok(
        (
          {
            response: {
              response: { accepted: true, status: 200, headers: [], body, },
              use_cid: "large-original-response-\{ordinal}",
            },
            retry_after: None,
            observed_at_ms: 1L,
            authorised_until_ms: 99L,
          },
          receipt,
        ),
      )
    },
    () => true,
    () => true,
    _ => Ok(()),
    () => true,
  )
  let captured = match captured {
    Ok(value) => value
    Err(Codec(issue) | Exchange(issue)) => fail(issue)
    Err(
      Row(Physical(issue))
      | Read(Resource(issue))
      | Read(Acquisition(Physical(issue))),
    ) =>
      fail(
        "HTTP capture after \{pages_seen.val} pages: " + @debug.to_string(issue),
      )
    Err(Row(Source(_)) | Read(Acquisition(Source(_)))) =>
      fail("the original reader refused a row after \{pages_seen.val} pages")
    Err(_) =>
      fail("the original HTTP capture stopped after \{pages_seen.val} pages")
  }
  let original = @row_source_host.row_capture_original_read(captured).unwrap()
  assert_eq(@execution.supplied_relation_read_row_count(original), rows)
  assert_eq(pages_seen.val, pages)
  let spent = @resources.ledger_usage(ledger)
  assert_true(response_bytes.val > 1000000L)
  assert_eq(
    spent.transferred_bytes - before.transferred_bytes,
    response_bytes.val,
  )
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
#cfg(target="js")
async test "shared HTTP Source holds its real RowRun until the original transport stops" {
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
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
      ProviderQuotaOn429,
      ProviderQuotaOn403,
      ProviderPlain403,
      DuplicateTypedKey,
      DuplicateOriginalKey,
      DuplicateOriginalQueryKey,
      MissingJsonKeys,
      MissingTypedKeys,
      ExhaustedQuotaAfterChild,
      ExhaustedAllowanceAfterChild,
    ] {
    let declaration = if scenario
      is (DuplicateOriginalKey | DuplicateOriginalQueryKey) {
      let schema =
        #|{"id":{"nullable":false,"type":"number"}}
      Some(
        @row_source_host.generate_relation_row_declaration(
          "operation-source",
          "fixture",
          "fixture/0.1",
          [
            {
              resource: "r",
              resource_kind: "relation",
              schema_wire: schema,
              schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema)),
              request_schema_wire: None,
              facts_wire: Some(
                @row_source_host.relation_candidate_key_facts_wire(
                  ["id"],
                  128,
                  16,
                  8,
                ).unwrap(),
              ),
              acquisition_wire: None,
            },
          ],
          {
            max_bytes: 10000,
            max_nodes: 1000,
            max_depth: 32,
            max_views: 1,
            max_fields: 1,
          },
        ).unwrap(),
      )
    } else {
      None
    }
    let plan = effect_operation_source_plan_fixture(
      source_declaration=declaration,
      whole_inputs=!(scenario is DuplicateOriginalQueryKey),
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
    let (selected, read) = if scenario is DuplicateOriginalQueryKey {
      let (read, original, acquisition, capacity) = begin_installed_effect_managed_source_read(
        owner,
        plan.declarations[0],
        0,
      ).unwrap()
      (OriginalQueryRead(read, original, acquisition, capacity), read)
    } else {
      let (declaration, _) = plan.whole_sources[0].unwrap()
      let (read, original, acquisition, source) = begin_installed_effect_managed_whole_source_read(
        owner,
        plan.prepared,
        plan.request,
        declaration,
        0,
      ).unwrap()
      (OriginalWholeRead(read, original, acquisition, source), read)
    }
    let current = Ref(true)
    let can_stop = Ref(false)
    let sent = []
    let delays : Array[Int64] = []
    let decoded = Ref(0)
    let quoted = Ref(0)
    let close_requests = Ref(0)
    let before = @resources.ledger_usage(ledger)
    let captured = capture_installed_http_source(
      selected,
      ledger,
      "stop-original-http-source",
      {
        page: { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
        max_rows: 3,
        max_pages: 2,
        max_responses: if scenario is ExhaustedQuotaAfterChild {
          3
        } else {
          2
        },
        transfer_bytes: 1024L,
        execution_bytes: 2048L,
      },
      Pages({
        request: (_, _) => {
          Ok(Some({ operation: "read", path: "/read", body: b"", }))
        },
        retire: None,
        quota_refusal: if scenario
          is (ProviderQuotaOn429
          | ProviderQuotaOn403
          | ProviderPlain403
          | ExhaustedQuotaAfterChild) {
          Some((_, headers) => {
            if scenario is (ProviderQuotaOn429 | ProviderQuotaOn403) {
              QuotaRefused
            } else {
              QuotaRemaining(
                @http.observed_http_unsigned_header(
                  headers, "x-provider-remaining",
                ),
              )
            }
          })
        } else {
          None
        },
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
              } else if scenario is AfterFundedObservation {
                // The retained prefix can grow on a reply whose scratch fits
                // inside less than the already reserved execution peak.
                @execution.execution_capacity(
                  provider.retained_bytes + 1L,
                  provider.execution_bytes - 1L,
                ).unwrap()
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
          (match scenario {
            AfterObservation | AfterFundedObservation =>
              Ok(InstalledHttpSourceProjection::Observation)
            AfterDelayedObservation => Ok(ObservationAfter(12L))
            ExpiredObservation => Ok(ObservationAfter(98L))
            ExhaustedQuotaAfterChild | ExhaustedAllowanceAfterChild if decoded.val ==
              1 => Ok(ContinuePage)
            ExhaustedQuotaAfterChild | ExhaustedAllowanceAfterChild =>
              Ok(
                Rows({
                  rows_wire: "[{\"id\":1}]",
                  row_count: 1,
                  row_keys: Some(["first-row"]),
                  position: Cursor("unfetched"),
                }),
              )
            MissingJsonKeys =>
              Ok(
                Rows({
                  rows_wire: "[{\"id\":1}]",
                  row_count: 1,
                  row_keys: None,
                  position: Done,
                }),
              )
            MissingTypedKeys =>
              Ok(
                TypedRows({
                  columns: ["id"],
                  rows: [[]],
                  row_keys: None,
                  position: Done,
                }),
              )
            DuplicateOriginalKey | DuplicateOriginalQueryKey =>
              Ok(
                Rows({
                  rows_wire: "[{\"id\":1}]",
                  row_count: 1,
                  row_keys: Some(["physical-page-" + decoded.val.to_string()]),
                  position: if decoded.val == 1 {
                    Cursor("second-page")
                  } else {
                    Done
                  },
                }),
              )
            DuplicateTypedKey if decoded.val == 1 =>
              Ok(
                Rows({
                  rows_wire: "[{\"id\":1}]",
                  row_count: 1,
                  row_keys: Some(["same-key"]),
                  position: Cursor("second-page"),
                }),
              )
            DuplicateTypedKey =>
              Ok(
                TypedRows({
                  columns: ["id"],
                  rows: [[]],
                  row_keys: Some(["same-key"]),
                  position: Done,
                }),
              )
            _ => Err("unexpected disclosure")
          }).map(installed_http_source_consumed)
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
        guard enter() else { return Err("unexpected refusal before send") }
        sent.push((ordinal, request.path))
        if scenario is BeforeReceipt ||
          (
            ordinal > 0 &&
            !(scenario
            is (DuplicateTypedKey
            | DuplicateOriginalKey
            | DuplicateOriginalQueryKey
            | ExhaustedQuotaAfterChild
            | ExhaustedAllowanceAfterChild))
          ) {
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
          RetryAfterStatus | ProviderQuotaOn429 => 429
          ProviderQuotaOn403 | ProviderPlain403 => 403
          _ => 200
        }
        Ok(
          (
            {
              response: {
                response: {
                  accepted: status == 200,
                  status,
                  headers: if scenario is ExhaustedQuotaAfterChild {
                    [
                      (
                        "x-provider-remaining",
                        if ordinal == 0 {
                          "1"
                        } else {
                          "0"
                        },
                      ),
                    ]
                  } else if scenario is ProviderQuotaOn403 {
                    [("x-provider-remaining", "0")]
                  } else if scenario is ProviderQuotaOn429 {
                    [("retry-after", "0")]
                  } else {
                    []
                  },
                  body,
                },
                use_cid: "original-receipt",
              },
              retry_after: if scenario
                is (RetryAfterStatus | ProviderQuotaOn429) {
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
      keyless_resource?=if scenario is MissingTypedKeys {
        Some("different-resource")
      } else {
        None
      },
    )
    match captured {
      Err(Row(PhysicalCapacity(refusal))) if scenario is CapacityRefused => {
        let usage = @resources.ledger_usage(ledger)
        assert_true(refusal.dimension is RetentionLimit)
        assert_eq(refusal.requested, 2147483648L - provider.retained_bytes)
        assert_eq(
          refusal.available,
          @resources.ledger_limits(ledger).retained_bytes -
          usage.held_bytes -
          usage.reserved_retention_bytes,
        )
        assert_true(refusal.requested > refusal.available)
      }
      Err(HttpStatus(401)) if scenario is RefusedStatus => ()
      Err(ProviderQuotaExhausted) if scenario
        is (ProviderQuotaOn429 | ProviderQuotaOn403) => ()
      Err(HttpStatus(403)) if scenario is ProviderPlain403 => ()
      Err(DuplicateKey) if scenario is DuplicateTypedKey => ()
      Err(Row(InputKeys(DuplicateKey(0, 1)))) if scenario
        is DuplicateOriginalKey => ()
      Err(Row(Residual(Execution(InputKey(_, DuplicateKey(0, 1)))))) if scenario
        is DuplicateOriginalQueryKey => ()
      Err(ForeignResponse) if scenario is (MissingJsonKeys | MissingTypedKeys) =>
        ()
      Err(ProviderQuotaExhausted) if scenario is ExhaustedQuotaAfterChild => ()
      Err(RequestLimit) if scenario is ExhaustedAllowanceAfterChild => ()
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
      | DuplicateTypedKey
      | DuplicateOriginalKey
      | DuplicateOriginalQueryKey
      | ExhaustedQuotaAfterChild
      | ExhaustedAllowanceAfterChild) {
      assert_eq(sent, [(0, "/read"), (1, "/read")])
      assert_eq(
        decoded.val,
        match scenario {
          RetryAfterStatus => 0
          DuplicateTypedKey
          | DuplicateOriginalKey
          | DuplicateOriginalQueryKey
          | ExhaustedQuotaAfterChild
          | ExhaustedAllowanceAfterChild => 2
          _ => 1
        },
      )
    } else {
      assert_eq(sent, [(0, "/read")])
      assert_eq(
        decoded.val,
        if scenario is (ExpiredObservation | MissingJsonKeys | MissingTypedKeys) {
          1
        } else {
          0
        },
      )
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
        DuplicateTypedKey
        | DuplicateOriginalKey
        | DuplicateOriginalQueryKey
        | ExhaustedQuotaAfterChild
        | ExhaustedAllowanceAfterChild => 8L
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

///|
#cfg(target="js")
async test "original RowRun settles sequential continuations before sending siblings and returning to the list" {
  let paths = [
    "/list", "/verify-first", "/history", "/history?cursor=two", "/replies", "/replies?cursor=two",
    "/sibling", "/list?cursor=next",
  ]
  let request = path => InstalledHttpSourceRequest::{
    operation: "read",
    path,
    body: b"",
  }
  for
    (max_responses, too_many_observations, keyless) in [
      (8, false, false),
      (5, false, false),
      (8, true, false),
      (8, false, true),
    ] {
    let rows = (id : Int32, position : InstalledHttpSourcePosition) => {
      let value = if keyless { 1 } else { id }
      InstalledHttpSourceProjection::Rows({
        rows_wire: "[{\"id\":\{value}}]",
        row_count: 1,
        row_keys: if keyless {
          None
        } else {
          Some([id.to_string()])
        },
        position,
      })
    }
    let expected_exchanges = if too_many_observations {
      5
    } else {
      max_responses
    }
    let provider = installed_json_source_reader_capacity(
      source_reader_test_limits(),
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
    let sent = []
    let accepted = []
    let can_stop = Ref(false)
    let before = @resources.ledger_usage(ledger)
    let capture = capture_installed_http_source(
      OriginalWholeRead(read, original, acquisition, source),
      ledger,
      "continue-original-http-source",
      {
        page: { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
        max_rows: 3,
        max_pages: 2,
        max_responses,
        transfer_bytes: 1024L,
        execution_bytes: 2048L,
      },
      Pages({
        request: (cursor, _) => {
          Ok(
            Some(
              request(if cursor is Some("next") { paths[7] } else { paths[0] }),
            ),
          )
        },
        retire: None,
        quota_refusal: None,
        response_capacity: None,
        consume: (requested, reply, _) => {
          let ordinal = accepted.length()
          guard reply.receipt.use_cid == "original-\{ordinal}" &&
            reply.received_responses == ordinal + 1 &&
            requested.path == paths[ordinal] else {
            return Err("unexpected original response")
          }
          accepted.push(requested.path)
          let projection = match ordinal {
            0 =>
              Followups(
                [
                  { request: request(paths[1]), key: "first", },
                  { request: request(paths[6]), key: "sibling", },
                ],
                Cursor("next"),
              )
            1 => ContinueFollowup(request(paths[2]))
            2 => ContinueFollowup(request(paths[3]))
            3 => ContinueFollowup(request(paths[4]))
            4 => ContinueFollowup(request(paths[5]))
            5 => rows(1, Done)
            6 => rows(2, Done)
            7 => rows(3, Done)
            _ => return Err("unexpected extra response")
          }
          let observed = match ordinal {
            0 | 2 | 3 => 1
            4 if too_many_observations => 1
            _ => 0
          }
          Ok({ projection, observed_rows: observed, })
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
        guard ordinal == sent.length() &&
          sent.length() == accepted.length() &&
          enter() else {
          return Err("response was not settled before the next physical use")
        }
        sent.push(request.path)
        let body = b"page"
        guard charge(body) is Ok(response_charge) else {
          return Err("previous response still owns the RowRun")
        }
        if ordinal == paths.length() - 1 {
          can_stop.val = true
        }
        Ok(
          (
            {
              response: {
                response: { accepted: true, status: 200, headers: [], body, },
                use_cid: "original-\{ordinal}",
              },
              retry_after: None,
              observed_at_ms: 1L,
              authorised_until_ms: 99L,
            },
            response_charge,
          ),
        )
      },
      () => can_stop.val,
      () => true,
      _ => Err("unexpected retry"),
      () => true,
      keyless_resource?=if keyless {
        Some(
          @row_source_host.row_input_acquisition_target_resource(acquisition),
        )
      } else {
        None
      },
    )
    assert_eq(sent, paths[:expected_exchanges].to_owned())
    assert_eq(accepted, sent)
    let spent = @resources.ledger_usage(ledger)
    assert_eq(spent.attempts, before.attempts + 1)
    assert_eq(
      spent.transferred_bytes - before.transferred_bytes,
      expected_exchanges.to_int64() * 4L,
    )
    if expected_exchanges == paths.length() {
      guard capture is Ok(captured) else {
        fail("the original RowRun must capture after its final transport ACK")
      }
      let original_rows = @row_source_host.row_capture_original_read(captured).unwrap()
      assert_eq(@execution.supplied_relation_read_row_count(original_rows), 3)
    } else {
      if too_many_observations {
        assert_true(capture is Err(RowLimit))
      } else {
        assert_true(capture is Err(RequestLimit))
      }
      let held = read.run.unwrap()
      assert_true(retire_installed_source_read(read) is Err(_))
      assert_true(read.run is Some(run) && physical_equal(run, held))
    }
    can_stop.val = true
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "HTTP Query rows keep smaller depth and leave physical limits intact" {
  let ceiling = @row_source_host.query_row_page_max_depth
  let page : @row_source_host.RowPageLimits = {
    max_bytes: 4096,
    max_nodes: 512,
    max_depth: ceiling - 1,
    max_rows: 4,
  }
  assert_true(installed_http_query_row_page(page) == page)
  let envelope = { ..page, max_depth: ceiling + 1, }
  assert_true(
    installed_http_query_row_page(envelope) == { ..page, max_depth: ceiling, },
  )
  assert_eq(envelope.max_depth, ceiling + 1)
}
