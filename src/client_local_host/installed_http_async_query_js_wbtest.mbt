///|
#cfg(target="js")
async test "asynchronous HTTP query keeps its original submit and handle through the adopted RowRun" {
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    1,
    3,
  ).unwrap()
  for
    (statuses, empty_tail, refused_write, refusal) in [
      ([429], true, false, ""),
      ([202, 429], true, false, ""),
      ([202], true, false, ""),
      ([200, 200], true, false, ""),
      ([200, 200], false, false, ""),
      ([200], true, true, ""),
      ([200], true, false, "completed submit"),
      ([200, 200], true, false, "completed page"),
      ([202, 200], true, false, "foreign completion"),
      ([200, 200], true, false, "foreign result page"),
      ([200, 200], true, false, "foreign projected handle"),
      ([200, 200], true, false, "lost result page"),
      ([202, 200], true, false, "lost observation"),
      ([200], true, false, "unverified completion"),
      ([200], true, false, "lost acceptance write"),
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
    let records = []
    let sent = []
    let decoded = Ref(0)
    let quoted = Ref(0)
    let gzip_calls = Ref(0)
    let transferred_before = @resources.ledger_usage(ledger).transferred_bytes
    let result = capture_installed_http_source(
      OriginalWholeRead(read, original, acquisition, source),
      ledger,
      "async-query-original",
      {
        page: { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
        max_rows: 1,
        max_pages: 2,
        max_responses: statuses.length(),
        transfer_bytes: 1024L,
        execution_bytes: 2048L,
      },
      AsyncQuery(
        {
          ordered: None,
          request: (phase, handle, _) => {
            let path = match (phase, handle) {
              (SubmitQuery, None) => "/statements"
              (PollQuery, Some("original")) => "/statements/original"
              (ReadQueryPage("1"), Some("original")) =>
                "/statements/original?partition=1"
              _ => return Err("foreign phase or handle")
            }
            Ok({
              operation: "read",
              path,
              body: if phase is SubmitQuery {
                b"exact submit"
              } else {
                b""
              },
            })
          },
          consume: (phase, _, reply, _) => {
            guard quoted.val == decoded.val + 1 &&
              reply.receipt.response.body == b"original" &&
              (if phase is SubmitQuery && reply.receipt.response.status == 200 {
                reply.body() == b"decoded"
              } else {
                reply.body() == b"original"
              }) else {
              return Err("the response changed its raw charge or decoded body")
            }
            decoded.val += 1
            if reply.receipt.response.status == 202 {
              return Ok(
                Projected({
                  handle: "original",
                  progress: JobRunning,
                  response: installed_http_source_consumed(Observation),
                }),
              )
            }
            let first = phase is SubmitQuery
            match (refusal, first) {
              ("completed submit" | "lost acceptance write", true) =>
                return Ok(CompletedRefusal("original", "row capacity"))
              ("completed page", false) => return Err("row capacity")
              ("foreign completion", false)
              | ("foreign projected handle", false) =>
                return Ok(CompletedRefusal("foreign", "row capacity"))
              ("foreign result page", false) => return Ok(OriginalMismatch)
              ("unverified completion", true) => return Err("row capacity")
              _ => ()
            }
            let has_row = first || !empty_tail
            let next = if first { Some("1") } else { None }
            Ok(
              Projected({
                handle: "original",
                progress: PageAccepted(next),
                response: {
                  projection: Rows({
                    rows_wire: if has_row {
                      "[{\"id\":1}]"
                    } else {
                      "[]"
                    },
                    row_count: if has_row {
                      1
                    } else {
                      0
                    },
                    row_keys: Some(if has_row { ["1"] } else { [] }),
                    position: if first {
                      EmptyTail("1")
                    } else {
                      Done
                    },
                  }),
                  observed_rows: if has_row {
                    1
                  } else {
                    0
                  },
                },
              }),
            )
          },
        },
        observation => {
          match observation {
            BeforeSend(request) if request.body == b"exact submit" &&
              records.is_empty() => records.push("submit")
            Accepted("original", "receipt-0") => records.push("accepted")
            Refused(429, "receipt-0") => records.push("refused")
            _ => return false
          }
          !refused_write &&
          !(refusal == "lost acceptance write" && observation is Accepted(_, _))
        },
        (_, reply) => {
          guard reply.receipt.response.body == b"original" else {
            return Err("the response quote lost the original receipt")
          }
          quoted.val += 1
          Ok(@execution.execution_capacity(0L, 0L).unwrap())
        },
      ),
      material => {
        Some({
          operation: material.operation,
          verb: if material.path == "/statements" {
            Post
          } else {
            Get
          },
          path: material.path,
          headers: [],
          response_headers: [],
          body: material.body,
          max_request_bytes: 128,
          max_response_bytes: 128,
        })
      },
      (request, ordinal, enter, charge) => {
        guard enter() else { return Err("physical port not entered") }
        sent.push(request.path)
        if ordinal == 1 &&
          (refusal == "lost result page" || refusal == "lost observation") {
          return Err("lost response")
        }
        let status = statuses[ordinal]
        let body = b"original"
        Ok(
          (
            {
              response: {
                response: {
                  accepted: status != 429,
                  status,
                  headers: if status == 429 || (status == 200 && ordinal == 0) {
                    [("content-encoding", "gzip")]
                  } else {
                    []
                  },
                  body,
                },
                use_cid: "receipt-\{ordinal}",
              },
              retry_after: if status == 429 {
                Some({ name: "retry-after", value: "0", occurrences: 1, })
              } else {
                None
              },
              observed_at_ms: 1000L,
              authorised_until_ms: 2000L,
            },
            charge(body).unwrap(),
          ),
        )
      },
      () => true,
      () => true,
      _ => Err("unexpected retry or poll wait"),
      () => true,
      gzip=(wire, maximum) => {
        guard wire == b"original" &&
          maximum == 128 &&
          @resources.ledger_usage(ledger).transferred_bytes ==
          transferred_before + wire.length().to_int64() else {
          return Err(InvalidResponse)
        }
        gzip_calls.val += 1
        Ok(b"decoded")
      },
    )
    if sent.is_empty() && !refused_write {
      match result {
        Err(Row(Physical(issue)) | Read(Acquisition(Physical(issue)))) =>
          fail(@debug.to_string(issue))
        Err(Codec(issue) | Exchange(issue)) => fail(issue)
        Err(ForeignResponse) =>
          fail("the original query selected a foreign request")
        _ => fail("the original RowRun refused the first request")
      }
    }
    if refused_write {
      assert_true(result is Err(AsyncQueryOriginalUnavailable))
      assert_eq(records, ["submit"])
      assert_eq(sent, [])
    } else if refusal != "" {
      assert_eq(sent.length(), statuses.length())
      assert_eq(sent[0], "/statements")
      if statuses.length() == 2 {
        assert_eq(
          sent[1],
          if statuses[0] == 202 {
            "/statements/original"
          } else {
            "/statements/original?partition=1"
          },
        )
      }
      if refusal == "unverified completion" {
        assert_eq(records, ["submit"])
      } else {
        assert_eq(records, ["submit", "accepted"])
      }
      match refusal {
        "completed submit" | "completed page" =>
          assert_true(result is Err(Codec("row capacity")))
        "lost acceptance write" =>
          assert_true(result is Err(AsyncQueryOriginalUnavailable))
        "lost result page" =>
          assert_true(result is Err(Exchange("lost response")))
        _ => assert_true(result is Err(AsyncQueryUnknown))
      }
    } else if statuses[0] == 429 {
      assert_true(result is Err(HttpStatus(429)))
      assert_eq(records, ["submit", "refused"])
      assert_eq(sent, ["/statements"])
      assert_eq(decoded.val, 0)
    } else if statuses[0] == 202 {
      assert_true(result is Err(AsyncQueryUnknown))
      assert_eq(records, ["submit", "accepted"])
      assert_eq(decoded.val, 1)
      assert_eq(
        sent,
        if statuses.length() == 1 {
          ["/statements"]
        } else {
          ["/statements", "/statements/original"]
        },
      )
    } else {
      assert_eq(sent, ["/statements", "/statements/original?partition=1"])
      assert_eq(records, ["submit", "accepted"])
      if empty_tail {
        assert_true(result is Ok(_))
      } else {
        assert_true(result is Err(RowLimit))
      }
    }
    assert_eq(quoted.val, decoded.val)
    assert_eq(
      gzip_calls.val,
      if statuses[0] == 200 && !refused_write {
        1
      } else {
        0
      },
    )
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}
