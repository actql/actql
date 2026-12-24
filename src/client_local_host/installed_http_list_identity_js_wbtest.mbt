///|
#cfg(target="js")
async test "a workspace observation spends the original Source allowance before any list send" {
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
    1,
    3,
  ).unwrap()
  let identity_path = "/identity"
  let list_path = "/v1/entries"
  let number = @contract.primitive(NumberType, nullable=false)
  let base = fixture_declared_http_list().list
  let list = {
    ..base,
    columns: [
      @list.column("id", NumberType, ["id"], nullable=false),
      @list.column("key", StringType, ["key"], nullable=false),
    ],
    unique_key: Some("key"),
  }
  for
    (workspace, max_requests, identity_bytes) in [
      ("same", 2, 5),
      ("other", 2, 5),
      ("same", 1, 5),
      ("same", 2, 4),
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
    let limits = {
      ..installed_json_source_reader_policy(0, 0).unwrap().limits,
      identity_bytes,
      page_rows: 1,
      page_size: 1,
      target_bytes: 64,
    }
    let projected : InstalledProjectedHttpRead = {
      columns: ["id"],
      column_contract: _ => Some(number),
      limits,
      bounds: installed_projected_read_bounds(limits, 2),
    }
    let sent = []
    let identity_body = b"{\"team\":\"same\",\"user\":\"actor\"}"
    let page_body = b"{\"entries\":[{\"id\":1,\"key\":\"one\"}],\"more\":false,\"cursor\":null}"
    let before = @resources.ledger_usage(ledger).transferred_bytes
    let captured = capture_installed_http_source(
      OriginalWholeRead(read, original, acquisition, source),
      ledger,
      "original-workspace-http-source",
      {
        page: { max_bytes: 128, max_nodes: 64, max_depth: 8, max_rows: 1, },
        max_rows: 1,
        max_pages: 1,
        max_responses: max_requests,
        transfer_bytes: 256L,
        execution_bytes: 2048L,
      },
      installed_http_identity_list_codec(projected, {
        identity: workspace,
        request: { operation: "identity", path: identity_path, body: b"{}", },
        list,
        observe: (workspace, _, identity) => {
          identity("team").bind(observed => {
            identity("user").map(_ => observed == workspace)
          })
        },
      }).unwrap(),
      request => {
        let identity = request.operation == "identity"
        Some({
          operation: request.operation,
          verb: if identity {
            Post
          } else {
            Get
          },
          path: request.path,
          headers: [],
          response_headers: [],
          body: request.body,
          max_request_bytes: if identity {
            2
          } else {
            0
          },
          max_response_bytes: 128,
        })
      },
      (request, ordinal, enter, charge) => {
        guard enter() else { return Err("original read refused entry") }
        sent.push((ordinal, request.path, request.verb.name(), request.body))
        let body = if ordinal == 0 { identity_body } else { page_body }
        guard charge(body) is Ok(receipt) else {
          return Err("original read refused response accounting")
        }
        Ok(
          (
            {
              response: {
                response: { accepted: true, status: 200, headers: [], body, },
                use_cid: "workspace-observation-\{ordinal}",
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
    let identity_send = (0, identity_path, "POST", b"{}")
    let expected_bytes = if workspace == "other" {
      assert_true(captured is Err(Codec(IdentityMismatch)))
      assert_eq(sent, [identity_send])
      identity_body.length()
    } else if max_requests == 1 {
      assert_true(captured is Err(RequestLimit))
      assert_eq(sent, [identity_send])
      identity_body.length()
    } else if identity_bytes == 4 {
      assert_true(captured is Err(Codec(ResponseCapacity)))
      assert_eq(sent, [identity_send])
      identity_body.length()
    } else {
      guard captured is Ok(capture) else { fail("expected the admitted page") }
      let result = @row_source_host.row_capture_original_read(capture).unwrap()
      assert_eq(@execution.supplied_relation_read_row_count(result), 1)
      assert_eq(sent, [
        identity_send,
        (1, list_path + "?page_size=1", "GET", b""),
      ])
      identity_body.length() + page_body.length()
    }
    assert_eq(
      @resources.ledger_usage(ledger).transferred_bytes - before,
      expected_bytes.to_int64(),
    )
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}
