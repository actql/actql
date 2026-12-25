///|
let workspace_fixture_body = b"{\"team\":\"same\",\"user\":\"actor\"}"

///|
async fn capture_workspace_list_fixture(
  workspace : String,
  pages : Array[Bytes],
  max_rows : Int32,
  max_requests : Int32,
  identity_bytes~ : Int32 = 5,
  page_size~ : Int32 = 1,
  lose_current~ : Bool = false,
) -> (
  Result[Int32, InstalledHttpSourceIssue[InstalledHttpSourceCodecIssue, String]],
  Array[(Int32, String, String, Bytes)],
  Int64,
) {
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
    1,
    3,
  ).unwrap()
  let identity_path = "/identity"
  let base = fixture_declared_http_list().list
  let list = {
    ..base,
    columns: [
      @list.column("id", NumberType, ["id"], nullable=false),
      @list.column("key", StringType, ["key"], nullable=false),
    ],
    unique_key: Some("key"),
  }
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
    page_rows: page_size,
    page_size,
    target_bytes: 64,
  }
  let projected : InstalledProjectedHttpRead = {
    columns: ["id"],
    column_contract: index => {
      @row_source_host.row_input_acquisition_column_contract(acquisition, index)
    },
    limits,
    bounds: installed_projected_read_bounds(limits, 2),
  }
  let sent = []
  let identity_body = workspace_fixture_body
  let before = @resources.ledger_usage(ledger).transferred_bytes
  let original_codec = installed_http_identity_list_codec(projected, {
    identity: workspace,
    request: { operation: "identity", path: identity_path, body: b"{}", },
    list,
    observe: (workspace, _, identity) => {
      identity("team").bind(observed => {
        identity("user").map(_ => observed == workspace)
      })
    },
  }).unwrap()
  let current = Ref(true)
  let codec = {
    ..original_codec,
    consume: (request, reply, remaining) => {
      let page = (original_codec.consume)(request, reply, remaining)
      if lose_current && page is Ok({ projection: TypedRows(_), .. }) {
        current.val = false
      }
      page
    },
  }
  let captured = capture_installed_http_source(
    OriginalWholeRead(read, original, acquisition, source),
    ledger,
    "original-workspace-http-source",
    {
      page: {
        max_bytes: 128,
        max_nodes: 64,
        max_depth: 8,
        max_rows: page_size,
      },
      max_rows,
      max_pages: max_requests,
      max_responses: max_requests,
      transfer_bytes: 384L,
      execution_bytes: 2048L,
    },
    Pages(codec),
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
      let body = if ordinal == 0 { identity_body } else { pages[ordinal - 1] }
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
    () => current.val,
    _ => Ok(()),
    () => true,
  )
  let rows = captured.map(capture => {
    let result = @row_source_host.row_capture_original_read(capture).unwrap()
    @execution.supplied_relation_read_row_count(result)
  })
  let transferred = @resources.ledger_usage(ledger).transferred_bytes - before
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  (rows, sent, transferred)
}

///|
#cfg(target="js")
async test "a workspace observation spends the original Source allowance before any list send" {
  let page = b"{\"entries\":[{\"id\":1,\"key\":\"one\"}],\"more\":false,\"cursor\":null}"
  let identity = (0, "/identity", "POST", b"{}")
  for
    (workspace, max_requests, identity_bytes) in [
      ("same", 2, 5),
      ("other", 2, 5),
      ("same", 1, 5),
      ("same", 2, 4),
    ] {
    let (captured, sent, transferred) = capture_workspace_list_fixture(
      workspace,
      [page],
      1,
      max_requests,
      identity_bytes~,
    )
    let expected_bytes = if workspace == "other" {
      assert_true(captured is Err(Codec(IdentityMismatch)))
      assert_eq(sent, [identity])
      workspace_fixture_body.length()
    } else if max_requests == 1 {
      assert_true(captured is Err(RequestLimit))
      assert_eq(sent, [identity])
      workspace_fixture_body.length()
    } else if identity_bytes == 4 {
      assert_true(captured is Err(Codec(ResponseCapacity)))
      assert_eq(sent, [identity])
      workspace_fixture_body.length()
    } else {
      assert_true(captured is Ok(1))
      assert_eq(sent, [identity, (1, "/v1/entries?page_size=1", "GET", b"")])
      workspace_fixture_body.length() + page.length()
    }
    assert_eq(transferred, expected_bytes.to_int64())
  }
}

///|
#cfg(target="js")
async test "a workspace list spends remaining rows and retires refused responses on the same RowRun" {
  let head = b"{\"entries\":[{\"id\":1,\"key\":\"one\"},{\"id\":2,\"key\":\"two\"}],\"more\":true,\"cursor\":\"opaque /+\"}"
  let tail = b"{\"entries\":[{\"id\":3,\"key\":\"three\"}],\"more\":false,\"cursor\":null}"
  let oversized = b"{\"entries\":[{\"id\":3,\"key\":\"three\"},{\"id\":4,\"key\":\"four\"}],\"more\":false,\"cursor\":null}"
  let first = [
    (0, "/identity", "POST", b"{}"),
    (1, "/v1/entries?page_size=2", "GET", b""),
  ]
  let both = [
    ..first,
    (2, "/v1/entries?page_size=1&start_cursor=opaque%20%2F%2B", "GET", b""),
  ]
  let charged = (workspace_fixture_body.length() + head.length()).to_int64()
  let (result, sent, transferred) = capture_workspace_list_fixture(
    "same",
    [head, tail],
    3,
    3,
    page_size=2,
  )
  assert_true(result is Ok(3))
  assert_eq(sent, both)
  assert_eq(transferred, charged + tail.length().to_int64())

  let (result, sent, transferred) = capture_workspace_list_fixture(
    "same",
    [head],
    2,
    3,
    page_size=2,
  )
  assert_true(result is Err(RowLimit))
  assert_eq(sent, first)
  assert_eq(transferred, charged)

  let (result, sent, transferred) = capture_workspace_list_fixture(
    "same",
    [head, oversized],
    3,
    3,
    page_size=2,
  )
  assert_true(result is Err(Codec(ResponseCapacity)))
  assert_eq(sent, both)
  assert_eq(transferred, charged + oversized.length().to_int64())

  let (result, sent, transferred) = capture_workspace_list_fixture(
    "same",
    [head],
    3,
    3,
    page_size=2,
    lose_current=true,
  )
  assert_true(result is Err(SourceNotCurrent))
  assert_eq(sent, first)
  assert_eq(transferred, charged)
}
