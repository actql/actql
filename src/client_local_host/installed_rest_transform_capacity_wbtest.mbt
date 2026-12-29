///|
#cfg(target="js")
async test "a REST transform funds its actual second parser on the charged Reader before admitting rows" {
  let base = fixture_declared_http_list()
  let definition = {
    ..base,
    max_page_size: Some(1),
    list: {
      ..base.list,
      resource: "records",
      columns: [
        @list.column("id", NumberType, ["id"], nullable=false),
        @list.column("key", StringType, ["key"], nullable=false),
      ],
      unique_key: Some("key"),
    },
  }
  let first = b"{\"entries\":[{\"key\":\"one\"}],\"more\":true,\"cursor\":\"opaque/+\"}"
  let last = b"{\"entries\":[{\"key\":\"two\"}],\"more\":false,\"cursor\":null}"
  for exhausted in [false, true] {
    let (parent, owner, plan, declaration) = pure_provider_capture_fixture(
      runtime_admission=true,
    )
    let ledger = parent.ledger
    let limits = @resources.ledger_limits(ledger)
    let blocked = Ref(None)
    let decoded = []
    let source = admit_installed_declared_http_list(
      {
        profile: installed_http_source_profile(
          funded_value_cursor("{\"connectorId\":\"pure-provider\"}"),
        ),
        origin: "https://service.example",
        site_fields: Map([]),
        files: Map([]),
        project_store_command: None,
        fund: (_, _) => true,
      },
      definition,
      (),
      transform=Some(rows => {
        decoded.push(rows)
        if exhausted {
          // Only the original page and return buffers fit. Even a malformed
          // return must not enter the parser without the second reservation.
          let used = @resources.ledger_usage(ledger)
          blocked.val = Some(
            @resources.reserve_capacity(
              ledger,
              0L,
              limits.execution_bytes - used.reserved_execution_bytes,
            ).unwrap(),
          )
          Some("[")
        } else if decoded.length() == 1 {
          Some("[{\"id\":1,\"key\":\"one\"}]")
        } else {
          Some("[{\"id\":2,\"key\":\"two\"}]")
        }
      }),
    ).unwrap()
    let selected = begin_installed_original_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    ).unwrap()
    guard selected is OriginalQueryRead(read, _, _, _) &&
      source.reader is Pages(open) else {
      fail("expected a selected provider page read")
    }
    let codec = open(
      installed_http_source_read_selection(
        selected, "pure-provider", "original",
      ),
    ).unwrap()
    let sent = []
    let before = @resources.ledger_usage(ledger)
    let result = capture_installed_http_source(
      selected,
      ledger,
      "rest-transform",
      {
        page: { max_bytes: 128, max_nodes: 64, max_depth: 8, max_rows: 1, },
        max_rows: 2,
        max_pages: 2,
        max_responses: 2,
        transfer_bytes: 4096L,
        execution_bytes: 2048L,
      },
      Pages(codec),
      request => {
        Some({
          operation: request.operation,
          verb: Get,
          path: request.path,
          body: request.body,
          headers: [],
          response_headers: [],
          max_request_bytes: 0,
          max_response_bytes: 128,
        })
      },
      (request, ordinal, enter, charge) => {
        guard enter() else { return Err("entry refused") }
        sent.push(request.path)
        let body = if ordinal == 0 { first } else { last }
        guard charge(body) is Ok(used) else { return Err("charge refused") }
        Ok(
          (
            {
              response: {
                response: { accepted: true, status: 200, headers: [], body, },
                use_cid: ordinal.to_string(),
              },
              retry_after: None,
              observed_at_ms: 1L,
              authorised_until_ms: 99L,
            },
            used,
          ),
        )
      },
      () => true,
      () => true,
      _ => Err("unexpected retry"),
      () => true,
    )
    let transferred = @resources.ledger_usage(ledger).transferred_bytes -
      before.transferred_bytes
    if exhausted {
      assert_true(
        result
        is Err(
          Row(
            PhysicalCapacity(
              {
                dimension: ExecutionLimit,
                requested: 15360L,
                available: 0L,
                ..
              },
            ),
          ),
        ),
      )
      assert_eq(decoded, ["[{\"key\":\"one\"}]"])
      assert_eq(sent, ["/v1/entries?page_size=1"])
      assert_eq(transferred, first.length().to_int64())
      @resources.settle_capacity(ledger, blocked.val.unwrap()).unwrap()
    } else {
      let rows = @row_source_host.row_capture_source(result.unwrap()).unwrap()
      assert_eq(@query.captured_source_row_count(rows), Some(2))
      assert_eq(decoded, ["[{\"key\":\"one\"}]", "[{\"key\":\"two\"}]"])
      assert_eq(sent, [
        "/v1/entries?page_size=1", "/v1/entries?page_size=1&start_cursor=opaque%2F%2B",
      ])
      assert_eq(transferred, (first.length() + last.length()).to_int64())
    }
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}
